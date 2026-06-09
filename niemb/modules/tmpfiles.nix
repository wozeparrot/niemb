{
  lib,
  config,
  pkgs,
  ...
}:
{
  config = lib.mkIf (config.niemb.enable) {
    # copying instead of symlinking avoids pulling in package closures
    niemb.contents."/usr/lib/tmpfiles.d".source = pkgs.runCommand "niemb-tmpfiles.d" { } ''
      mkdir -p $out
      for pkg in ${toString config.systemd.tmpfiles.packages}; do
        for f in "$pkg"/lib/tmpfiles.d/*.conf; do
          if [ -f "$f" ]; then cp -f "$f" $out/; fi
        done
      done
    '';

    niemb.systemd.audit.allow = [ "systemd-tmpfiles-setup.service" ];

    niemb.systemd.unitPaths."systemd-tmpfiles-setup.service" = [
      "${config.systemd.package}/bin/systemd-tmpfiles"
    ];
  };
}
