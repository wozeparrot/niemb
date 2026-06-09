{
  config,
  lib,
  pkgs,
  ...
}:
{
  # *** niemb config

  niemb.enable = true;
  niemb.embboot.compression = "zstd";
  systemd.package = pkgs.systemd.override {
    withAcl = false;
    withAnalyze = true;
    withApparmor = false;
    withAudit = false;
    withBootloader = false;
    withCoredump = false;
    withCryptsetup = false;
    withDocumentation = false;
    withFido2 = false;
    withFirstboot = false;
    withHomed = false;
    withHostnamed = false;
    withImportd = false;
    withLibBPF = false;
    withLocaled = false;
    withLogind = false;
    withMachined = false;
    withNspawn = false;
    withOomd = false;
    withOpenSSL = false;
    withPam = false;
    withPasswordQuality = false;
    withPolkit = false;
    withPortabled = false;
    withQrencode = false;
    withRemote = false;
    withRepart = false;
    withSelinux = false;
    withShellCompletions = false;
    withSysupdate = false;
    withTimedated = false;
    withTimesyncd = false;
    withTpm2Tss = false;
    withUkify = false;
    withUserDb = false;
    withVConsole = false;
    withVmspawn = false;
  };
  # niemb.journald.enable = false;
  systemd.network.enable = true;
  services.resolved.enable = true;

  services.getty = {
    enable = true;
    autologinUser = "root";
  };

  # *** kernel config

  boot.hardwareScan = false;

  boot.initrd.includeDefaultModules = lib.mkDefault false;
  boot.initrd.kernelModules = [ ];
  boot.initrd.availableKernelModules = [ ];
  boot.blacklistedKernelModules = [ ];
  boot.kernel.sysctl = { };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # *** system config

  niemb.packages = with pkgs; [
    busybox
  ];
  niemb.storePaths = with pkgs; [
  ];

  systemd.network.networks = {
    "20-ethernet-default-dhcp" = {
      matchConfig = {
        Name = [
          "en*"
          "eth*"
        ];
      };
      networkConfig = {
        DHCP = "ipv4";
        IPv6AcceptRA = false;
        LinkLocalAddressing = "no";
      };
    };
  };

  networking.hostName = "minimal";

  # stateless so just set to latest
  system.stateVersion = config.system.nixos.release;
}
