{
  lib,
  niembLib,
  config,
  ...
}:

let
  cfg = config.niemb;
  units = [
    "systemd-journald.service"
    "systemd-journald.socket"
    "systemd-journald-dev-log.socket"
    "systemd-journal-flush.service"
  ];
in
{
  options.niemb.journald.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
  };

  config = lib.mkIf cfg.enable {
    niemb.systemd.audit.allow = lib.optionals cfg.journald.enable units;
    niemb.systemd.audit.deny = lib.optionals (!cfg.journald.enable) units;

    niemb.systemd.unitPaths."systemd-journald.service" = [
      "${config.systemd.package}/lib/systemd/systemd-journald"
    ];

    niemb.contents."/etc/systemd/journald.conf" = lib.mkIf cfg.journald.enable (niembLib.etc "systemd/journald.conf");
  };
}
