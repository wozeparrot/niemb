{
  lib,
  config,
  pkgs,
  ...
}:

let
  unsupportedPrefixes = [
    "x-systemd.makefs"
    "x-systemd.growfs"
    "x-systemd.validate"
  ];

  unsupported =
    option: lib.any (name: option == name || lib.hasPrefix "${name}=" option) unsupportedPrefixes;

  invalidDeviceBound =
    fs:
    let
      values = map (lib.removePrefix "x-systemd.device-bound=") (
        lib.filter (lib.hasPrefix "x-systemd.device-bound=") fs.options
      );
    in
    values != [ ]
    && !(lib.elem (lib.last values) [
      "yes"
      "true"
      "on"
      "1"
    ]);

  fstab = pkgs.writeText "niemb-fstab" (
    lib.replaceStrings
      [ ",x-initrd.mount" "x-initrd.mount," "x-initrd.mount" "=/sysroot/" ]
      [ "" "" "" "=/" ]
      config.environment.etc.fstab.text
  );

  fstabGenerator = pkgs.writeShellScript "systemd-fstab-generator" ''
    set -eu
    ${lib.optionalString config.boot.initrd.checkJournalingFS ''
      export PATH=${lib.makeBinPath ([ pkgs.util-linux ] ++ config.system.fsPackages)}:/bin:/sbin
    ''}
    exec ${config.systemd.package}/lib/systemd/system-generators/systemd-fstab-generator "$@"
  '';
in
{
  config = lib.mkIf config.niemb.enable {
    boot.initrd.checkJournalingFS = lib.mkDefault false;

    niemb = {
      contents."/etc/fstab".source = fstab;
      storePaths = [
        pkgs.niembMount
        fstabGenerator
        "${config.systemd.package}/lib/systemd/system-generators/systemd-fstab-generator"
      ]
      ++ lib.optionals config.boot.initrd.checkJournalingFS (
        [
          "${config.systemd.package}/lib/systemd/systemd-fsck"
          pkgs.util-linux
        ]
        ++ config.system.fsPackages
      );
      symlinks."/etc/systemd/system-generators/systemd-fstab-generator" = "${fstabGenerator}";

      systemd.audit.allow = [
        "local-fs-pre.target"
        "local-fs.target"
        "blockdev@.target"
        "systemd-remount-fs.service"
      ]
      ++ lib.optionals config.boot.initrd.checkJournalingFS [ "systemd-fsck@.service" ];
      systemd.audit.deny = lib.optionals (!config.boot.initrd.checkJournalingFS) [
        "systemd-fsck@.service"
      ];
      systemd.unitPaths."systemd-remount-fs.service" = [
        "${config.systemd.package}/lib/systemd/systemd-remount-fs"
      ];
    };

    assertions = [
      {
        assertion = config.swapDevices == [ ];
        message = "niemb does not support swapDevices.";
      }
    ]
    ++ lib.concatMap (fs: [
      {
        assertion = lib.all (option: !unsupported option) fs.options;
        message = "niemb: ${fs.mountPoint} uses unsupported formatting, resizing, or validation options.";
      }
      {
        assertion = !invalidDeviceBound fs;
        message = "niemb: ${fs.mountPoint}: x-systemd.device-bound only supports enabling device binding with BusyBox.";
      }
    ]) (lib.attrValues config.fileSystems);
  };
}
