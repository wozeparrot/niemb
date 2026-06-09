{
  lib,
  niembLib,
  config,
  utils,
  ...
}:

let
  cfg = config.niemb;
  systemdCfg = config.systemd;

  niembBaseUpstreamUnits = [
    "basic.target"
    "final.target"
    "halt.target"
    "modprobe@.service"
    "multi-user.target"
    "paths.target"
    "poweroff.target"
    "reboot.target"
    "shutdown.target"
    "slices.target"
    "sockets.target"
    "sysinit.target"
    "timers.target"
    "umount.target"
    "systemd-halt.service"
    "systemd-poweroff.service"
    "systemd-reboot.service"
    "systemd-modules-load.service"
    "systemd-sysctl.service"
  ];

  requestedUpstreamUnits = systemdCfg.additionalUpstreamSystemUnits;

  upstreamUnitFiles = builtins.readDir "${systemdCfg.package}/example/systemd/system/";

  upstreamUnitNames = lib.unique (
    niembBaseUpstreamUnits
    ++ requestedUpstreamUnits
    ++ lib.filter (u: builtins.hasAttr u upstreamUnitFiles) cfg.systemd.audit.allow
  );

  producedUnitNames = lib.attrNames systemdCfg.units ++ upstreamUnitNames;

  shippedUnitNames = lib.filter (
    u: lib.elem u cfg.systemd.audit.allow && !lib.elem u cfg.systemd.audit.deny
  ) producedUnitNames;

  systemdUnits = utils.systemdUtils.lib.generateUnits {
    type = "initrd";
    units = lib.filterAttrs (n: _: lib.elem n shippedUnitNames) systemdCfg.units;
    upstreamUnits = lib.filter (u: lib.elem u shippedUnitNames) upstreamUnitNames;
    upstreamWants = [
      "sysinit.target.wants"
      "sockets.target.wants"
      "multi-user.target.wants"
      "timers.target.wants"
    ];
    packages = [ ];
    inherit (systemdCfg) package;
  };
in
{
  options.systemd.services = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { config, ... }:
        {
          config = lib.mkIf cfg.enable {
            enableDefaultPath = lib.mkDefault false;
            environment.PATH = lib.mkForce (
              lib.concatStringsSep ":" (
                lib.optional (config.path != [ ]) (lib.makeBinPath config.path)
                ++ [
                  "/bin"
                  "/sbin"
                ]
              )
            );
          };
        }
      )
    );
  };

  options.niemb.systemd = with lib; {
    audit = {
      allow = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = ''
          Units that may ship in the image.
        '';
      };
      deny = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Units known-excluded from the image. Last resort.";
      };
      produced = mkOption {
        type = types.listOf types.str;
        readOnly = true;
        description = "All units the configuration produces (for inspection: nix eval .#…config.niemb.systemd.audit.produced).";
      };
      shipped = mkOption {
        type = types.listOf types.str;
        readOnly = true;
        description = "Units that ship in the image.";
      };
    };

    unitPaths = mkOption {
      type = types.attrsOf (types.listOf types.path);
      default = { };
    };
  };

  config = lib.mkIf (cfg.enable) {
    niemb.systemd.audit.allow = niembBaseUpstreamUnits;
    niemb.systemd.unitPaths = lib.mapAttrs' (
      name: service: lib.nameValuePair "${name}.service" service.jobScripts
    ) systemdCfg.services;

    assertions = [
      {
        assertion = lib.all (
          u: lib.elem u cfg.systemd.audit.allow || lib.elem u cfg.systemd.audit.deny
        ) producedUnitNames;
        message =
          let
            unclassified = lib.filter (
              u: !lib.elem u cfg.systemd.audit.allow && !lib.elem u cfg.systemd.audit.deny
            ) producedUnitNames;
          in
          "niemb: unclassified units (add to niemb.systemd.audit.allow or niemb.systemd.audit.deny): "
          + lib.concatStringsSep ", " unclassified;
      }
    ];

    niemb.systemd.audit = {
      produced = producedUnitNames;
      shipped = shippedUnitNames;
    };

    niemb.contents = {
      "/etc/systemd/system".source = systemdUnits;
      "/etc/systemd/system.conf" = niembLib.etc "systemd/system.conf";
    };

    niemb.storePaths = [
      "${systemdCfg.package}/lib/systemd/systemd"
      "${systemdCfg.package}/lib/systemd/systemd-executor"
      "${systemdCfg.package}/lib/systemd/systemd-shutdown"
      "${systemdCfg.package}/lib/systemd/systemd-modules-load"
      "${systemdCfg.package}/lib/systemd/systemd-sysctl"
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (u: ps: lib.optionals (lib.elem u shippedUnitNames) ps) cfg.systemd.unitPaths
    );

    # systemd requires this even if no automounts are specified
    boot.initrd.availableKernelModules = [ "autofs" ];
  };
}
