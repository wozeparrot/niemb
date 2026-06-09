{
  lib,
  config,
  ...
}:

let
  cfg = config.niemb;
in
{
  imports = [
    ./systemd.nix
    ./image.nix
    ./environment.nix
    ./kernel.nix
    ./base-suppressions.nix
    ./modules/filesystems.nix
    ./modules/users.nix
    ./modules/tmpfiles.nix
    ./modules/udev.nix
    ./modules/networkd.nix
    ./modules/wireless.nix
    ./modules/resolved.nix
    ./modules/getty.nix
    ./modules/journald.nix
    ./modules/containers.nix
  ];

  options.niemb.enable = lib.mkEnableOption "niemb, a nixos embedded environment";

  config = lib.mkIf (cfg.enable) {
    _module.args.niembLib = {
      etc = name: {
        source = config.environment.etc.${name}.source;
      };
    };
    assertions = [
      {
        assertion = config.system.stateVersion == config.system.nixos.release;
        message = ''
          niemb images are stateless, system.stateVersion must be the current release (${config.system.nixos.release}), not ${config.system.stateVersion}.
        '';
      }
    ];
  };
}
