{
  lib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.niemb.embboot;
  compressionArg = lib.optionalString (cfg.compression != "none") (
    " -z${cfg.compression}${
       lib.optionalString (cfg.compressionArgs != [ ]) ","
     }${lib.concatStringsSep "," cfg.compressionArgs}"
  );
  erofsRootFs =
    pkgs.runCommand "niemb-rootfs-erofs"
      {
        nativeBuildInputs = with pkgs; [
          cpio
          erofs-utils
        ];
      }
      ''
        mkdir root
        (cd root && cpio --quiet -id --no-preserve-owner --preserve-modification-time < ${config.system.build.niembRootFs}/rootfs.cpio)
        (cd root && find . -exec touch -h -d '@1' '{}' +)
        mkdir -p "$out"
        mkfs.erofs ${compressionArg} --all-root -C 4096 "$out/rootfs.erofs" root
      '';

  inputs = pkgs.writeText "embboot.json" (
    builtins.toJSON {
      inherit (config.networking) hostName;
      inherit (config.niemb) kernelFile;
      inherit (config.boot) kernelParams;
      kernel = "${config.system.build.kernel}";
      rootfs = "${erofsRootFs}/rootfs.erofs";
      deviceTree =
        if cfg.deviceTree == null then
          null
        else
          {
            name = baseNameOf cfg.deviceTree;
            source = "${cfg.deviceTree}";
          };
      extraFiles = builtins.mapAttrs (_: source: "${source}") cfg.extraFiles;
      firmware = map (f: {
        inherit (f) offset;
        name = baseNameOf f.source;
        source = "${f.source}";
      }) cfg.firmware;
    }
  );
in
{
  options.niemb.embboot = with lib; {
    compression = mkOption {
      type = types.enum [
        "none"
        "lz4"
        "lz4hc"
        "lzma"
        "deflate"
        "libdeflate"
        "zstd"
      ];
      default = "none";
    };
    compressionArgs = mkOption {
      type = types.listOf types.str;
      default = [ ];
    };

    extraFiles = mkOption {
      type = types.attrsOf types.path;
      default = { };
      description = "Additional files in the boot partition and raw directory.";
    };
    deviceTree = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Board DTB to include and select in the generated extlinux configuration.";
    };
    firmware = mkOption {
      default = [ ];
      description = "Firmware written at absolute byte offsets before the boot partition, also exported in raw/.";
      type = types.listOf (
        types.submodule {
          options = {
            source = mkOption {
              type = types.path;
              description = "Firmware file; its basename is used in raw/.";
            };
            offset = mkOption {
              type = types.ints.unsigned;
              description = "Absolute byte offset in the disk image.";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf config.niemb.enable {
    system.build.embboot =
      pkgs.runCommandLocal "embboot"
        {
          nativeBuildInputs = with pkgs; [
            python3
            genimage
            dosfstools
            mtools
          ];
        }
        ''
          python3 ${./embboot.py} ${inputs} "$out"
        '';
  };
}
