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
  systemd.network.enable = true;
  services.resolved.enable = true;

  services.getty = {
    enable = true;
    autologinUser = "root";
  };

  # *** kernel config

  boot.initrd.includeDefaultModules = lib.mkDefault false;
  boot.initrd.kernelModules = [ ];
  boot.initrd.availableKernelModules = [ ];
  boot.blacklistedKernelModules = [ ];
  boot.kernel.sysctl = { };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # *** system config

  niemb.packages = with pkgs; [
    busybox
    fastfetch
    git
    python3
    llvmPackages_latest.clang
    zig
    file
    btop
    (pkgs.writeShellScriptBin "zig-cc" ''
      exec ${pkgs.zig}/bin/zig cc $@
    '')
  ];
  niemb.storePaths = with pkgs; [
    git
    fastfetch-unwrapped
    python3
    llvmPackages_latest.clang
    llvmPackages_latest.clang-unwrapped
    binutils
    binutils-unwrapped
    file
    btop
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
        DHCP = "yes";
      };
    };
  };

  niemb.contents = {
    "/etc/ssl/certs/ca-certificates.crt".source = config.security.pki.caBundle;

    "/usr/share/terminfo/t/tmux".source = "${pkgs.tmux.terminfo}/share/terminfo/t/tmux";
    "/usr/share/terminfo/x/xterm-kitty".source = "${pkgs.kitty.terminfo}/share/terminfo/x/xterm-kitty";
    "/usr/share/terminfo/x/xterm-256color".source = "${pkgs.ncurses}/share/terminfo/x/xterm-256color";
    "/usr/share/terminfo/v/vt220".source = "${pkgs.ncurses}/share/terminfo/v/vt220";
  };

  networking.hostName = "shell";

  # stateless so just set to latest
  system.stateVersion = config.system.nixos.release;
}
