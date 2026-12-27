{
  lib,
  config,
  utils,
  pkgs,
  ...
}:

let
  cfg = config.niemb;
  systemdCfg = config.systemd;

  rootInit = pkgs.writeShellApplication {
    name = "niemb-root-init";
    runtimeInputs = [ pkgs.busybox ];
    bashOptions = [ ];
    text = ''
      fail() {
        echo "niemb: $*" >&2
        exit 1
      }

      rootType=$(stat -f -c %t /) || fail "could not identify root filesystem"
      case "$rootType" in
        1021994|858458f6) # tmpfs/ramfs
          ;;
        e0f5e1e2) # erofs
          mount -t tmpfs -o mode=0755 tmpfs /run || fail "could not mount /run"
          mkdir -p /run/rootfs/upper /run/rootfs/work /run/rootfs/merged || fail "could not create overlay directories"
          mount -t overlay overlay -o lowerdir=/,upperdir=/run/rootfs/upper,workdir=/run/rootfs/work /run/rootfs/merged || fail "could not mount root overlay"
          cd /run/rootfs/merged || fail "could not enter root overlay"
          pivot_root . rom || fail "could not pivot into root overlay"
          cd / || fail "could not enter new root"
          ;;
        *)
          fail "unsupported root filesystem: $rootType"
          ;;
      esac

      exec ${systemdCfg.package}/lib/systemd/systemd "$@"
    '';
  };

  storeInputs = lib.filter (c: c.enable) (cfg.storePaths ++ lib.attrValues cfg.contents);

  niembRootFs =
    let
      symlinks =
        lib.mapAttrsToList (target: source: { inherit target source; }) cfg.symlinks
        ++ lib.filter (c: c.target != null) storeInputs;
      symlinkBuilder = lib.concatMapStringsSep "\n" (link: ''
        mkdir -p root${lib.escapeShellArg (dirOf link.target)}
        ln -s ${lib.escapeShellArg link.source} root${lib.escapeShellArg link.target}
      '') symlinks;
      storeBuilder =
        if cfg.fullStore then
          let
            roots = pkgs.writeText "niemb-store-roots" (builtins.toJSON (map (c: c.source) storeInputs));
            closure = pkgs.closureInfo { rootPaths = [ roots ]; };
          in
          ''
            mkdir -p root/nix/store/.links root/etc/niemb-store
            while read -r path; do
              cp -a "$path" root/nix/store/
            done < ${closure}/store-paths

            export NIX_STATE_DIR=$PWD/root/etc/niemb-store/state NIX_LOG_DIR=$TMPDIR/log
            nix-store --option build-users-group "" --load-db < ${closure}/registration
            # Nix records the current time; normalize it for reproducible images.
            sqlite3 "$NIX_STATE_DIR/db/db.sqlite" 'UPDATE ValidPaths SET registrationTime = 1; VACUUM;'
            echo ${roots} > root/etc/niemb-store/root
            ${symlinkBuilder}
          ''
        else
          ''
            make-initrd-ng "$contentsPath" ./root
          '';
    in
    pkgs.runCommand "niemb-rootfs"
      {
        nativeBuildInputs = [
          pkgs.cpio
        ]
        ++ (
          if cfg.fullStore then
            [
              pkgs.buildPackages.nix
              pkgs.buildPackages.sqlite
            ]
          else
            [ pkgs.makeInitrdNGTool ]
        );

        passAsFile = [ "contents" ];
        contents = builtins.toJSON {
          contents = map (c: { inherit (c) source target dlopen; }) storeInputs;
          symlinks = cfg.symlinks;
        };

        assertionsChecked = lib.boolToString (
          lib.asserts.checkAssertWarn config.assertions config.warnings true
        );
      }
      ''
        mkdir -p "$out"
        cd "$out"
        mkdir -p root/{etc,proc,sys,dev,tmp,run,var/empty,rom,root}
        touch root/etc/machine-id
        ${storeBuilder}
        (cd root && find . -exec touch -h -d '@1' '{}' +)

        (cd root && find . -print0 | sort -z | cpio --quiet -o -H newc -R +0:+0 --reproducible --null > "$out/rootfs.cpio")
      '';
in
{
  imports = [
    ./images/netboot.nix
    ./images/embboot.nix
  ];

  options.niemb = with lib; {
    fullStore = mkEnableOption "whether keep full /nix/store in the image.";

    kernelFile = mkOption {
      type = types.str;
      readOnly = true;
      description = "Kernel filename shared by the boot image builders.";
    };

    contents = mkOption {
      type = utils.systemdUtils.types.initrdContents;
      default = { };
    };

    symlinks = mkOption {
      type = types.attrsOf types.str;
      default = { };
    };

    storePaths = mkOption {
      type = utils.systemdUtils.types.initrdStorePath;
      default = [ ];
    };
  };

  config = lib.mkIf (cfg.enable) {
    niemb = {
      kernelFile = config.boot.kernelPackages.kernel.target;

      symlinks."/init" = lib.getExe rootInit;

      storePaths = [ rootInit ];
    };

    system.build = {
      inherit niembRootFs;
    };
  };
}
