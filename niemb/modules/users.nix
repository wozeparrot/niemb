{
  lib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.niemb;
in
{
  options.niemb = with lib; {
    users = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, ... }:
          {
            options = {
              uid = mkOption {
                type = types.int;
                defaultText = literalExpression "config.users.users.\${name}.uid";
                default = config.users.users.${name}.uid;
              };
              group = mkOption {
                type = types.singleLineStr;
                defaultText = literalExpression "config.users.users.\${name}.group";
                default = config.users.users.${name}.group;
              };
              home = mkOption {
                type = types.passwdEntry types.path;
                default = config.users.users.${name}.home;
                defaultText = literalExpression "config.users.users.\${name}.home";
              };
              shell = mkOption {
                type = types.passwdEntry types.path;
                default = "${pkgs.busybox}/bin/nologin";
              };
            };
          }
        )
      );
      default = { };
    };
    groups = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, ... }:
          {
            options.gid = mkOption {
              type = types.int;
              defaultText = literalExpression "config.users.groups.\${name}.gid";
              default = config.users.groups.${name}.gid;
            };
          }
        )
      );
      default = { };
    };
  };

  config = lib.mkIf (cfg.enable) {
    assertions = lib.mapAttrsToList (name: user: {
      assertion = builtins.hasAttr user.group cfg.groups;
      message = "niemb: user '${name}' needs primary group '${user.group}' with a fixed GID.";
    }) cfg.users;

    niemb = {
      users = lib.mapAttrs (_: _: { }) (
        lib.filterAttrs (_: user: user.enable && user.uid != null) config.users.users
      );

      groups = lib.mapAttrs (_: _: { }) (
        lib.filterAttrs (_: group: group.gid != null) config.users.groups
      );

      contents = {
        "/etc/shadow".text = "root:*:::::::";
        "/etc/passwd".text = ''
          ${lib.concatStringsSep "\n" (
            lib.mapAttrsToList (
              n:
              {
                uid,
                group,
                shell,
                home,
              }:
              let
                g = cfg.groups.${group};
              in
              "${n}:x:${toString uid}:${toString g.gid}::${home}:${shell}"
            ) cfg.users
          )}
        '';
        "/etc/group".text = ''
          ${lib.concatStringsSep "\n" (lib.mapAttrsToList (n: { gid }: "${n}:x:${toString gid}:") cfg.groups)}
        '';
        "/etc/shells".text =
          lib.concatStringsSep "\n" (lib.unique (lib.mapAttrsToList (_: u: u.shell) cfg.users)) + "\n";
      };
    };
  };
}
