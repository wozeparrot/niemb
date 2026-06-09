{
  lib,
  niembLib,
  config,
  ...
}:

{
  config = lib.mkIf (config.niemb.enable && config.services.resolved.enable) {
    niemb.systemd.unitPaths."systemd-resolved.service" = [
      "${config.systemd.package}/lib/systemd/systemd-resolved"
    ];

    niemb.systemd.audit.allow = [
      "systemd-resolved.service"
      "systemd-resolved-varlink.socket"
      "systemd-resolved-monitor.socket"
    ];

    niemb.contents."/etc/systemd/resolved.conf" = niembLib.etc "systemd/resolved.conf";

    niemb.symlinks."/etc/resolv.conf" = "/run/systemd/resolve/stub-resolv.conf";
  };
}
