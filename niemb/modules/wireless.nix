{
  lib,
  niembLib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.networking.wireless;
  services =
    if cfg.interfaces == [ ] then
      [ "wpa_supplicant" ]
    else
      map (interface: "wpa_supplicant-${interface}") cfg.interfaces;
in
{
  config = lib.mkIf (config.niemb.enable && cfg.enable) {
    networking.wireless = {
      dbusControlled = lib.mkDefault false;
      extraConfig = lib.mkAfter ''
        ctrl_interface=/run/wpa_supplicant/control
      '';
    };

    systemd.services = lib.genAttrs services (_: {
      serviceConfig.User = lib.mkForce "root";
      serviceConfig.Group = lib.mkForce "root";
      serviceConfig.RuntimeDirectory = [ "wpa_supplicant/client" ];
      serviceConfig.BindReadOnlyPaths = lib.mkIf cfg.enableHardening (
        [
          "/bin"
          "/sbin"
        ]
        ++ lib.optional config.niemb.journald.enable "/run/systemd/journal/dev-log:/dev/log"
      );
    });

    assertions = [
      {
        assertion = !cfg.dbusControlled && !cfg.userControlled && !cfg.allowAuxiliaryImperativeNetworks;
        message = "niemb wireless uses root's wpa_cli for runtime connections; D-Bus, group access, and saved imperative networks are not supported.";
      }
    ];

    boot.initrd.kernelModules = [ "af_packet" ];
    boot.initrd.extraFirmwarePaths = [
      "regulatory.db"
      "regulatory.db.p7s"
    ];

    niemb.packages = [
      pkgs.wpa_supplicant
    ]
    ++ lib.optional (cfg.interfaces == [ ]) (
      pkgs.runCommand "wpa-autodetect-tools" { } ''
        mkdir -p $out/bin
        ln -s ${pkgs.coreutils}/bin/stdbuf $out/bin/stdbuf
      ''
    );
    niemb.systemd.audit.allow = map (name: "${name}.service") services;
    niemb.contents."/etc/wpa_supplicant/nixos.conf" = niembLib.etc "wpa_supplicant/nixos.conf";

    niemb.storePaths = lib.optionals (cfg.interfaces == [ ]) [
      "${pkgs.coreutils}/libexec/coreutils/libstdbuf.so"
    ];
  };
}
