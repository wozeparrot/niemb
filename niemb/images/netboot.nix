{
  lib,
  config,
  pkgs,
  ...
}:

let
  inherit (config.niemb) kernelFile;

  kernelName = config.boot.kernelPackages.kernel.name or "kernel";
  niembRamdisk =
    (pkgs.makeInitrdNG {
      name = "initrd-${kernelName}";
      inherit (config.boot.initrd) compressor compressorArgs;
      contents = [ ];
    }).overrideAttrs
      {
        buildCommand = ''
          mkdir "$out"
          eval -- $compress < ${config.system.build.niembRootFs}/rootfs.cpio > "$out/initrd"
          ln -s initrd "$out/initrd$extension"
        '';
      };
in
{
  config = lib.mkIf (config.niemb.enable) {
    system.build.netboot = pkgs.runCommandLocal "netboot" { } ''
      mkdir -p $out
      ln -s ${config.system.build.kernel}/${kernelFile} $out/${kernelFile}
      ln -s ${niembRamdisk}/initrd $out/initrd
    '';
  };
}
