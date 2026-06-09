{
  lib,
  niembLib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.niemb;

  structuredConfigLines =
    let
      intermediate =
        (lib.evalModules {
          modules = map (p: { settings = p.structuredExtraConfig or { }; }) config.boot.kernelPatches ++ [
            "${pkgs.path}/nixos/modules/system/boot/kernel_config.nix"
          ];
        }).config.intermediateNixConfig;
      renderLine =
        line:
        let
          tokens = lib.splitString " " line;
          name = lib.head tokens;
          value = lib.concatStringsSep " " (lib.tail tokens);
        in
        lib.optional (value != "") {
          line = "CONFIG_${lib.removeSuffix "?" name}=${value}";
          isOptional = lib.hasSuffix "?" name;
        };
    in
    lib.concatLists (map renderLine (lib.splitString "\n" intermediate));

  mandatoryConfig = pkgs.writeText "kernel-patches.config" (
    lib.concatStrings (map (l: l.line + "\n") (lib.filter (l: !l.isOptional) structuredConfigLines))
  );
  optionalConfig = pkgs.writeText "kernel-patches-optional.config" (
    lib.concatStrings (map (l: l.line + "\n") (lib.filter (l: l.isOptional) structuredConfigLines))
  );

  kernel = config.boot.kernelPackages.kernel;

  mergedConfigfile = pkgs.runCommand "kernel-config-merged" { } ''
    cat ${kernel.configfile} ${mandatoryConfig} > $out
    while read -r line; do
      sym="''${line%%=*}"
      if ! grep -qE "^(# ''${sym} is not set|''${sym}=)" ${kernel.configfile}; then
        echo "$line" >> $out
      fi
    done < ${optionalConfig}
  '';

  mergedKernel = kernel.override { configfile = mergedConfigfile; };

  modulesClosure = pkgs.makeModulesClosure {
    rootModules =
      config.boot.initrd.availableKernelModules
      ++ config.boot.initrd.kernelModules
      ++ config.boot.kernelModules;
    kernel = config.system.modulesTree;
    firmware = config.hardware.firmware;
    allowMissing = config.boot.initrd.allowMissingModules;
    inherit (config.boot.initrd) extraFirmwarePaths;
  };
in
{
  config = lib.mkIf (cfg.enable) {
    boot.kernelPatches = [
      {
        name = "niemb-kernel-config";
        patch = null;
        structuredExtraConfig = with lib.kernel; {
          EROFS_FS = yes;
          EROFS_FS_ZIP = yes;

          OVERLAY_FS = yes;
          TMPFS_XATTR = yes;

          # TODO: this is not always needed
          VIRTIO = yes;
          VIRTIO_PCI = yes;
          VIRTIO_BLK = yes;
        };
      }
    ];

    assertions = [
      {
        assertion = !(kernel ? structuredExtraConfig) || (toString mergedKernel == toString kernel);
        message = ''
          niemb: kernel changed when no change expected!
        '';
      }
    ];

    system.build.kernel = lib.mkForce mergedKernel;
    system.build.niembKernelConfig = mergedConfigfile;
    system.modulesTree = lib.mkForce (
      [ (lib.getOutput "modules" mergedKernel) ] ++ config.boot.extraModulePackages
    );

    niemb.contents =
      lib.optionalAttrs (config.environment.etc ? "sysctl.d/60-nixos.conf") {
        "/etc/sysctl.d/60-nixos.conf" = niembLib.etc "sysctl.d/60-nixos.conf";
      }
      // lib.optionalAttrs (config.environment.etc ? "modprobe.d/nixos.conf") {
        "/etc/modprobe.d/nixos.conf" = niembLib.etc "modprobe.d/nixos.conf";
      }
      // lib.optionalAttrs (with config.system.build.kernel.config; isSet "MODULES" -> isYes "MODULES") {
        "/lib".source = "${modulesClosure}/lib";

        "/etc/modules-load.d/nixos.conf".text = lib.concatStringsSep "\n" (
          config.boot.initrd.kernelModules ++ config.boot.kernelModules
        );

        "/etc/modprobe.d/systemd.conf".source = "${config.systemd.package}/lib/modprobe.d/systemd.conf";
        "/etc/modprobe.d/ubuntu.conf".source = "${pkgs.kmod-blacklist-ubuntu}/modprobe.conf";
        "/etc/modprobe.d/debian.conf".source = pkgs.kmod-debian-aliases;
      };
  };
}
