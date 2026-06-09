{ niembSystem, pkgs }:

let
  runQemuTest = import ./qemu.nix { inherit niembSystem pkgs; };
in
(import ./filesystems.nix { inherit runQemuTest pkgs; })
// {
  containers = import ./containers.nix { inherit runQemuTest pkgs; };
}
