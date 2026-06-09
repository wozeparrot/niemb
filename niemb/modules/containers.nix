{
  lib,
  config,
  pkgs,
  ...
}:

let
  enabled = config.niemb.enable && config.boot.enableContainers;
  shared = "/var/lib/niemb/nix";
  merged = "/run/niemb-store";
  storage = config.fileSystems.${shared};
  instances = map (name: "container@${name}") (lib.attrNames config.containers);
  containerExec = pkgs.callPackage ./containers/exec.nix { };
  launcherPackages = [
    pkgs.iproute2
    pkgs.busybox
    config.systemd.package
    containerExec
  ];
in
{
  imports = [ (import ./containers/nix.nix { inherit shared merged; }) ];

  options.containers = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        config = lib.mkIf enabled {
          extraFlags = [
            "--register=no"
            "--bind=${merged}:/nix/store"
            "--bind=${shared}/var/nix:/nix/var/nix"
          ];
          # client containers use the shared daemon in container@nix
          config = {
            nix.daemon.enable = lib.mkDefault false;
            environment.variables.NIX_REMOTE = lib.mkDefault "daemon";
          };
        };
      }
    );
  };

  config = lib.mkMerge [
    (lib.mkIf config.niemb.enable {
      boot.enableContainers = lib.mkDefault false;
      assertions = [
        {
          assertion = config.boot.enableContainers || config.containers == { };
          message = "niemb: set boot.enableContainers = true to use containers.";
        }
      ];
    })
    (lib.mkIf enabled {
      boot.kernelPatches = [
        {
          name = "niemb-containers-config";
          patch = null;
          structuredExtraConfig = with lib.kernel; {
            # hard requirements
            SYSVIPC = yes;
            IPC_NS = yes;
            # networking options
            VETH = yes;
            BRIDGE = yes;
            MACVLAN = yes;
            TUN = yes;
            # privateUsers
            USER_NS = yes;
            # cgroup v2 controllers for the delegated inner systemd
            MEMCG = yes;
            CGROUP_PIDS = yes;
            CGROUP_CPUACCT = yes;
            CPUSETS = yes;
          };
        }
      ];

      niemb.systemd.audit.allow = [
        "machines.target"
        "machine.slice"
      ]
      ++ map (name: "${name}.service") instances;
      niemb.systemd.audit.deny = [ "container@.service" ];

      niemb.packages = [ containerExec ];

      niemb.contents =
        lib.optionalAttrs (!config.services.resolved.enable) {
          "/etc/resolv.conf".text = "";
        }
        // lib.mapAttrs' (
          n: _:
          lib.nameValuePair "/etc/nixos-containers/${n}.conf" {
            text = config.environment.etc."nixos-containers/${n}.conf".text;
          }
        ) config.containers;

      assertions = [
        {
          assertion = lib.all (c: c.ephemeral) (lib.attrValues config.containers);
          message = "niemb containers are ephemeral only.";
        }
        {
          assertion = lib.all (c: c.flake == null) (lib.attrValues config.containers);
          message = "flake containers need nix at runtime; niemb images have no nix.";
        }
        {
          assertion = config.systemd.package.withNspawn or true;
          message = "containers need systemd built withNspawn";
        }
        {
          assertion = lib.all (guest: guest.privateUsers == "no") (lib.attrValues config.containers);
          message = "niemb shared Nix currently requires containers.privateUsers = \"no\".";
        }
      ];

      fileSystems.${shared} = {
        fsType = lib.mkDefault "tmpfs";
        options = lib.mkIf (storage.fsType == "tmpfs") (
          lib.mkDefault [
            "mode=0755"
            "size=100%"
          ]
        );
      };
      systemd.services = lib.genAttrs instances (_: {
        path = lib.mkForce launcherPackages;
        # avoid recursive nspawn mounts
        environment.root = lib.mkForce "/run/nixos-containers/%i/rootfs";
        unitConfig.RequiresMountsFor = [ shared ];
        # upstream reload uses nixos-container
        serviceConfig.ExecReload = lib.mkForce "";
      });
    })
  ];
}
