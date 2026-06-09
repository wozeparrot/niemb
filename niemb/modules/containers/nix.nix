{ shared, merged }:
{
  lib,
  config,
  ...
}:

let
  image = "/run/niemb-image";
  persistent =
    !(lib.elem config.fileSystems.${shared}.fsType [
      "tmpfs"
      "ramfs"
    ]);
  clients = lib.remove "container@nix" (
    map (name: "container@${name}") (lib.attrNames config.containers)
  );
in
{
  config = lib.mkIf (config.niemb.enable && config.boot.enableContainers) {
    containers.nix = {
      ephemeral = true;
      autoStart = true;
      timeoutStartSec = lib.mkDefault "infinity";
      config = import ./nix-daemon.nix {
        inherit
          image
          merged
          shared
          persistent
          ;
      };
    };
    niemb.fullStore = true;
    niemb.storePaths = map (guest: guest.path) (lib.attrValues config.containers);
    niemb.systemd.audit.allow = [ "niemb-store.service" ];

    systemd.services =
      lib.genAttrs clients (_: {
        # wait for initialization only
        wants = [ "container@nix.service" ];
        after = [ "container@nix.service" ];
        serviceConfig.ExecCondition = "${config.systemd.package}/bin/systemctl is-active --quiet container@nix.service";
      })
      // {
        "niemb-store" = {
          description = "Mount the shared Nix store";
          unitConfig.RequiresMountsFor = [ shared ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            mkdir -p ${image}/nix/store ${merged} ${shared}/store ${shared}/work ${shared}/var/nix
            if ! mountpoint -q ${image}/nix/store; then
              mount --bind /nix/store ${image}/nix/store
              mount -o remount,bind,ro ${image}/nix/store
            fi
            if ! mountpoint -q ${merged}; then
              mount -t overlay overlay \
                -o lowerdir=${image}/nix/store,upperdir=${shared}/store,workdir=${shared}/work,index=off,metacopy=off,redirect_dir=nofollow,xino=off \
                ${merged}
            fi
          '';
        };
        "container@nix" = {
          requires = [ "niemb-store.service" ];
          after = [ "niemb-store.service" ];
          preStart = lib.mkForce ''
            declare root
            mkdir -p "$root/etc" "$root/usr/bin" "$root/var/lib" "$root/root"
            chmod 0700 "$root/root"
            touch "$root/etc/os-release"
            if [ -r /etc/resolv.conf ]; then
              cp /etc/resolv.conf "$root/etc/resolv.conf"
            else
              : > "$root/etc/resolv.conf"
            fi
            mkdir -p ${shared}/var/nix
          '';
          script = lib.mkForce "";
          serviceConfig.ExecStart = lib.concatStringsSep " " [
            "${config.systemd.package}/bin/systemd-nspawn"
            "--keep-unit"
            "--register=no"
            "--notify-ready=yes"
            "--kill-signal=SIGRTMIN+3"
            "--machine=nix"
            "--ephemeral"
            "--directory=\${root}"
            "--bind-ro=/nix/store"
            "--bind=${merged}"
            "--bind=${shared}"
            "--bind=${shared}/var/nix:/nix/var/nix"
            "--bind-ro=${image}/nix/store"
            "--bind-ro=/etc/niemb-store/state:/run/niemb-image/nix/var/nix"
            "--bind-ro=/etc/niemb-store/root:/run/niemb-image-root"
            "${config.containers.nix.path}/init"
          ];
          postStart = lib.mkForce ''
            container-exec nix nix-store --store daemon --query --hash ${config.containers.nix.path} >/dev/null
          '';
        };
      };
  };
}
