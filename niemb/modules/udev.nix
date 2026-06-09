{
  lib,
  niembLib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.niemb;

  # nixpkgs's services.udev null-symlinks 80-drivers.rules when boot.hardwareScan = false
  niembBaseUdevRuleNames = [
    "60-cdrom_id"
    "60-persistent-storage"
    "75-net-description"
    "80-net-setup-link"
  ]
  ++ lib.optional config.boot.hardwareScan "80-drivers";
  niembBaseUdevRules = pkgs.runCommand "niemb-base-udev-rules" { } ''
    mkdir -p $out/etc/udev/rules.d
    for f in ${lib.concatStringsSep " " niembBaseUdevRuleNames}; do
      ln -s ${config.systemd.package}/lib/udev/rules.d/$f.rules $out/etc/udev/rules.d
    done
  '';

  niembExtraUdevRules = pkgs.writeTextFile {
    name = "niemb-extra-udev-rules";
    text = cfg.udev.rules;
    destination = "/etc/udev/rules.d/99-local.rules";
  };
in
{
  options.niemb.udev = {
    rules = lib.mkOption {
      type = lib.types.lines;
      default = "";
    };

    packages = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      apply = map lib.getBin;
    };
  };

  config = lib.mkIf (cfg.enable && config.services.udev.enable) {
    services.udev.packages = lib.mkForce (
      [ niembBaseUdevRules ]
      ++ lib.optional (cfg.udev.rules != "") niembExtraUdevRules
      ++ cfg.udev.packages
    );
    services.udev.path = lib.mkForce [ cfg.contents."/bin".source ];

    niemb.systemd.audit.allow = [
      "systemd-udevd.service"
      "systemd-udevd-control.socket"
      "systemd-udevd-kernel.socket"
      "systemd-udev-trigger.service"
      "systemd-udev-settle.service"
    ];

    niemb.systemd.unitPaths."systemd-udevd.service" =
      let
        systemd = config.systemd.package;
      in
      [
        "${systemd}/lib/systemd/systemd-udevd"
        "${systemd}/lib/udev/ata_id"
        "${systemd}/lib/udev/cdrom_id"
        "${systemd}/lib/udev/dmi_memory_id"
        "${systemd}/lib/udev/fido_id"
        "${systemd}/lib/udev/iocost"
        "${systemd}/lib/udev/mtd_probe"
        "${systemd}/lib/udev/scsi_id"
        "${systemd}/lib/udev/v4l_id"
        "${systemd}/lib/udev/rules.d"
      ];

    niemb.contents."/etc/udev/rules.d" = niembLib.etc "udev/rules.d";
  };
}
