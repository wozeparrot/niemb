{
  lib,
  niembLib,
  config,
  ...
}:

{
  config = lib.mkIf (config.niemb.enable && config.systemd.network.enable) {
    boot.initrd.kernelModules = [ "af_packet" ];

    niemb.systemd.unitPaths =
      let
        systemd = config.systemd.package;
      in
      {
        "systemd-networkd.service" = [ "${systemd}/lib/systemd/systemd-networkd" ];
        "systemd-networkd-wait-online.service" = [ "${systemd}/lib/systemd/systemd-networkd-wait-online" ];
      };

    niemb.systemd.audit.allow = [
      "systemd-networkd.service"
      "systemd-networkd.socket"
      "systemd-networkd-wait-online.service"
      "systemd-networkd-varlink.socket"
      "systemd-networkd-resolve-hook.socket"
    ];

    niemb.systemd.audit.deny = [
      "systemd-networkd-wait-online@.service"
      "systemd-networkd-varlink-metrics.socket"
      "systemd-networkd-persistent-storage.service"
    ];

    niemb.contents = {
      "/etc/systemd/networkd.conf" = niembLib.etc "systemd/networkd.conf";
    }
    // lib.mapAttrs' (n: v: lib.nameValuePair "/etc/${n}" (niembLib.etc n)) (
      lib.filterAttrs (n: _: lib.hasPrefix "systemd/network/" n) config.environment.etc
    );
  };
}
