{
  image,
  merged,
  shared,
  persistent,
}:
{
  lib,
  config,
  pkgs,
  ...
}:

let
  remount = pkgs.writeShellScript "niemb-store-remount" ''
    export LIBMOUNT_FORCE_MOUNT2=always
    exec ${pkgs.util-linux}/bin/mount -o remount "$1"
  '';
  store =
    "local-overlay://?lower-store=local%3Froot%3D${image}%26read-only%3Dtrue"
    + "&upper-layer=${shared}/store&keep-upper-copies=${lib.boolToString persistent}"
    + "&remount-hook=${remount}";
in
{
  system.stateVersion = lib.mkDefault config.system.nixos.release;

  nix = {
    enable = true;
    daemon.enable = false;
    package = lib.mkDefault (
      (pkgs.nix.overrideScope (
        _: prev: {
          nix-store = prev.nix-store.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./nix-keep-upper-copies.patch ];
          });
        }
      )).overrideAttrs
        {
          # these fail due to seccomp under qemu
          doCheck = false;
        }
    );
    settings.experimental-features = [
      "local-overlay-store"
      "read-only-local-store"
    ];
  };

  # nix needs procfs without nspawn masking
  boot.postBootCommands = "${pkgs.util-linux}/bin/mount -t proc proc /proc";

  systemd = {
    packages = [ config.nix.package ];
    tmpfiles.packages = [ config.nix.package ];

    services.niemb-store-init = {
      description = "Initialize the shared Nix store";
      unitConfig.DefaultDependencies = false;
      after = [ "systemd-tmpfiles-setup.service" ];
      before = [
        "nix-daemon.socket"
        "nix-daemon.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = "infinity";
      };
      script = ''
        root=$(cat /run/niemb-image-root)
      ''
      + lib.optionalString persistent ''
        ${lib.getExe' config.nix.package "nix"} \
          --extra-experimental-features 'nix-command read-only-local-store' \
          --option build-users-group "" \
          copy --from 'local?root=/run/niemb-image&read-only=true' \
          --to 'local?real=${merged}' --no-check-sigs "$root"
      ''
      + ''
        mkdir -p /nix/var/nix/gcroots
        rm -rf /nix/var/nix/gcroots/niemb
        ln -s "$root" /nix/var/nix/gcroots/niemb
      '';
    };

    sockets.nix-daemon = {
      wantedBy = [ "sockets.target" ];
      requires = [ "niemb-store-init.service" ];
      after = [ "niemb-store-init.service" ];
    };

    services.nix-daemon = {
      requires = [ "niemb-store-init.service" ];
      after = [ "niemb-store-init.service" ];
      path = [
        config.nix.package
        config.programs.ssh.package
      ];
      environment = {
        CURL_CA_BUNDLE = config.security.pki.caBundle;
      }
      // config.networking.proxy.envVars;
      restartTriggers = [ config.environment.etc."nix/nix.conf".source ];
      stopIfChanged = false;
      serviceConfig = {
        BindPaths = [ "${merged}:/nix/store" ];
        ExecStart = lib.mkForce [
          ""
          "${config.nix.package}/bin/nix-daemon --daemon --store ${lib.replaceStrings [ "%" ] [ "%%" ] store}"
        ];
        CPUSchedulingPolicy = config.nix.daemonCPUSchedPolicy;
        IOSchedulingClass = config.nix.daemonIOSchedClass;
        IOSchedulingPriority = config.nix.daemonIOSchedPriority;
      };
    };
  };
}
