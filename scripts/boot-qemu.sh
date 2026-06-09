#!/usr/bin/env bash

set -euo pipefail

output="${1:-result}"

if [ -f "$output/niemb.img" ] && [ -d "$output/raw" ]; then
  boot=embboot
  raw="$output/raw"
elif [ -f "$output/initrd" ]; then
  boot=netboot
  raw="$output"
else
  echo "no embboot or netboot output found in $output" >&2
  echo "expected embboot: niemb.img and raw/; netboot: initrd and a kernel" >&2
  exit 1
fi

if [ -f "$raw/bzImage" ]; then
  qemu=qemu-system-x86_64
  kernel="$raw/bzImage"
  machine=pc
  cpu=max
  memory=4G
  console=ttyS0
  block_device=virtio-blk-pci
  net_device=virtio-net-pci
elif [ -f "$raw/zImage" ]; then
  qemu=qemu-system-arm
  kernel="$raw/zImage"
  machine=virt
  cpu=cortex-a15
  memory=512M
  console=ttyAMA0
  block_device=virtio-blk-device
  net_device=virtio-net-device
elif [ -f "$raw/Image" ]; then
  qemu=qemu-system-aarch64
  kernel="$raw/Image"
  machine=virt
  cpu=max
  memory=1G
  console=ttyAMA0
  block_device=virtio-blk-device
  net_device=virtio-net-device
else
  echo "no bzImage, zImage or Image in $raw" >&2
  exit 1
fi

boot_args=()
if [ "$boot" = embboot ]; then
  boot_args+=(
    -drive "file=$output/niemb.img,format=raw,if=none,id=hd,readonly=on"
    -device "$block_device,drive=hd"
  )
  append="console=$console root=/dev/vda2 rootwait rootfstype=erofs init=/init ro loglevel=7"
else
  boot_args+=(-initrd "$output/initrd")
  append="console=$console rdinit=/init ro loglevel=7"
fi

exec "$qemu" -M "$machine" -cpu "$cpu" -m "$memory" -nographic -no-reboot -kernel "$kernel" "${boot_args[@]}" -append "$append" -netdev user,id=net0 -device "$net_device,netdev=net0"
