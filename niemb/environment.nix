{
  lib,
  niembLib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.niemb;

  localeSettings = {
    LANG = config.i18n.defaultLocale;
  }
  // config.i18n.extraLocaleSettings;
  builtInLocales = [
    "C"
    "POSIX"
    "C.UTF-8"
    "C.utf8"
  ];

  pkgsEnv = pkgs.buildEnv {
    name = "niemb-pkgs";
    ignoreCollisions = true;
    pathsToLink = [
      "/bin"
      "/sbin"
    ];
    paths = cfg.packages;
    postBuild = ''
      find $out/sbin -maxdepth 1 -type l -print0 | xargs --null cp --no-dereference --no-clobber -t $out/bin/
    '';
  };
in
{
  options.niemb.packages = lib.mkOption {
    type = lib.types.listOf lib.types.package;
    default = [ ];
  };

  config = lib.mkIf (cfg.enable) {
    i18n.defaultLocale = lib.mkDefault "C.UTF-8";
    i18n.glibcLocales = lib.mkForce null;
    environment.sessionVariables.LOCALE_ARCHIVE = lib.mkForce null;

    # default packages
    niemb.packages = [
      config.systemd.package
      pkgs.kmod
      pkgs.busybox
    ];

    niemb.contents = {
      "/bin".source = "${pkgsEnv}/bin";
      "/sbin".source = "${pkgsEnv}/bin";
      "/etc/os-release" = niembLib.etc "os-release";
      "/etc/hostname".text = config.networking.hostName;
      "/etc/locale.conf" = niembLib.etc "locale.conf";
      "/etc/profile".text = lib.concatMapAttrsStringSep "\n" (
        name: value: "export ${name}=${lib.escapeShellArg value}"
      ) config.environment.variables;
    };

    niemb.symlinks."/var/run" = "/run";

    niemb.storePaths = [
      pkgs.runtimeShell
      "${pkgs.bashNonInteractive}/bin"
    ];

    # prevent systemd from pulling a bunch of stuff in
    systemd.managerEnvironment.PATH = lib.mkForce "/bin:/sbin";
    systemd.settings.Manager.DefaultEnvironment = lib.mkDefault "PATH=/bin:/sbin";
    systemd.globalEnvironment.TZDIR = lib.mkForce null;
    systemd.globalEnvironment.LOCALE_ARCHIVE = lib.mkForce null;

    systemd.targets.multi-user.aliases = [ "default.target" ];

    # niemb provides boot management
    boot.initrd.enable = false;
    boot.initrd.allowMissingModules = true;
    boot.loader.grub.enable = false;

    # disable a bunch of stuff
    services.getty.enable = lib.mkDefault false;
    services.logind.enable = false;
    systemd.enableEmergencyMode = false;
    systemd.coredump.enable = false;
    systemd.oomd.enable = false;
    services.timesyncd.enable = false;
    systemd.tpm2.enable = false;
    console.enable = false;
    services.logrotate.enable = false;
    services.dbus.enable = lib.mkForce false;
    environment.stub-ld.enable = false;

    # disable unused networking stuff
    networking.firewall.enable = false;
    networking.useDHCP = false;
    services.fstrim.enable = false;
    services.nscd.enable = false;
    system.nssModules = lib.mkForce [ ];
    networking.resolvconf.enable = false;

    # no nix in the built images
    nix.enable = false;

    assertions = [
      {
        assertion = lib.all (locale: lib.elem locale builtInLocales) (
          lib.attrValues (removeAttrs localeSettings [ "LANGUAGE" ])
          ++ lib.attrValues (
            lib.filterAttrs (name: _: name == "LANG" || lib.hasPrefix "LC_" name) config.environment.variables
          )
        );
        message = "niemb only supports the built-in locales: ${lib.concatStringsSep ", " builtInLocales}. Locale archives are not supported.";
      }
      {
        assertion = config.i18n.extraLocales == [ ];
        message = "niemb: leave i18n.extraLocales empty; built-in locales do not need installation.";
      }
    ];
  };
}
