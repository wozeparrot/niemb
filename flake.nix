{
  description = "niemb";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      nixpkgs,
      ...
    }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];

      niembOverlay = final: prev: {
        niembMount = final.callPackage ./niemb/mount.nix { };

        # use busybox mount instead of util-linux
        systemd = prev.systemd.overrideAttrs (old: {
          mesonFlags = old.mesonFlags ++ [
            "-Dmount-path=${final.niembMount}"
            "-Dumount-path=${final.busybox}/bin/umount"
          ];
        });
        # nixos-container is not supported
        nixos-container = prev.lib.makeOverridable (
          { ... }:
          prev.writeShellScriptBin "nixos-container" ''
            echo "nixos-container: not supported on niemb images" >&2
            exit 1
          ''
        ) { };
      };

      niembSystem =
        {
          system ? "x86_64-linux",
          pkgs ? nixpkgs.legacyPackages.${system},
          config,
        }:
        nixpkgs.lib.nixos.evalModules {
          modules = [
            nixpkgs.nixosModules.readOnlyPkgs
            { nixpkgs.pkgs = pkgs.extend niembOverlay; }
            ./niemb/list.nix
            config
          ];
        };

      examples = pkgs: {
        examples-shell = niembSystem {
          inherit pkgs;
          config = ./examples/shell/system.nix;
        };
        examples-minimal = niembSystem {
          inherit pkgs;
          config = ./examples/minimal/system.nix;
        };
        examples-container = niembSystem {
          inherit pkgs;
          config = ./examples/container/system.nix;
        };
      };
    in
    {
      lib.niembSystem = niembSystem;

      checks.x86_64-linux = import ./tests {
        inherit niembSystem;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };

      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              erofs-utils
            ];
          };
        }
      );

      nixosConfigurations = examples nixpkgs.legacyPackages.x86_64-linux;
    };
}
