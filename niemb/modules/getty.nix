{
  lib,
  niembLib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.services.getty;
in
{
  config = lib.mkIf (config.niemb.enable && cfg.enable) {
    services.getty.loginProgram = lib.mkDefault "${pkgs.busybox}/bin/login";

    niemb.users = lib.mkIf (cfg.autologinUser != null) {
      ${cfg.autologinUser}.shell = lib.mkDefault "${pkgs.busybox}/bin/ash";
    };

    systemd.targets.getty.wantedBy = [ "multi-user.target" ];

    niemb.systemd.audit.allow = [
      "getty.target"
      "getty-pre.target"
      "getty@.service"
      "serial-getty@.service"
      "console-getty.service"
      "container-getty@.service"
    ];

    niemb.contents."/etc/issue" = niembLib.etc "issue";

    niemb.storePaths = [
      "${config.systemd.package}/lib/systemd/system-generators/systemd-getty-generator"
      (lib.getExe' pkgs.util-linux "agetty")
      cfg.loginProgram
      "${pkgs.dash}/bin/dash"
    ]
    ++ map (exec: lib.head (lib.splitString " " exec)) (
      lib.filter (exec: exec != "") config.systemd.services."getty@".serviceConfig.ExecStart
    );
  };
}
