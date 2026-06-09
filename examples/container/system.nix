{ config, pkgs, ... }:
{
  niemb.enable = true;
  boot.enableContainers = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  services.getty = {
    enable = true;
    autologinUser = "root";
  };

  containers.demo = {
    ephemeral = true;
    autoStart = true;
    privateUsers = "no";
    config = { config, pkgs, ... }: {
      environment.systemPackages = [ pkgs.hello ];
      networking.hostName = "demo";
      system.stateVersion = config.system.nixos.release;
    };
  };

  networking.hostName = "container-example";
  system.stateVersion = config.system.nixos.release;
}
