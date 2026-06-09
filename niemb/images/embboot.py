import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from uuid import NAMESPACE_URL, uuid5

MiB = 1024 * 1024
EPOCH = 315532800  # FAT timestamps start in 1980.

def align_up(size, alignment=MiB):
  return (size + alignment - 1) // alignment * alignment

def validate_config(cfg):
  firmware = cfg["firmware"]
  if len({f["name"] for f in firmware}) != len(firmware):
    raise ValueError("firmware source basenames must be unique")
  if any(
    p == "rw" or p.startswith(("root=", "rootfstype=", "init="))
    for p in cfg["kernelParams"]
  ):
    raise ValueError("embboot generates root=, rootfstype=, init= and a read-only root")

def validate_artifact_path(name, names):
  valid_chars = re.fullmatch(r"[A-Za-z0-9._/+@-]+", name) is not None
  valid_parts = all(p not in ("", ".", "..") for p in name.split("/"))
  if not (valid_chars and valid_parts):
    raise ValueError(f"Invalid artifact path: {name!r}")
  collides = any(
    name == n or name.startswith(n + "/") or n.startswith(name + "/")
    for n in names
  )
  if collides:
    raise ValueError(f"Artifact paths collide: {name}")

def render_extlinux(cfg, dtb, root_id):
  fdt = f'    fdt /{dtb["name"]}' if dtb else ""
  return (
    f'default niemb\ntimeout 1\nprompt 0\n\nlabel niemb\n'
    f'    kernel /{cfg["kernelFile"]}\n{fdt}\n'
    f'    append {" ".join(cfg["kernelParams"])} root=PARTUUID={root_id} '
    'rootfstype=erofs rootwait init=/init ro\n'
  )

def stage_artifacts(cfg, out, root_id):
  raw, tree = out / "raw", Path("boot-tree")
  raw.mkdir(parents=True)
  tree.mkdir()
  names, boot_names = set(), set()

  def add(name, *, source=None, text=None, boot=False):
    if (source is None) == (text is None):
      raise ValueError("exactly one of source and text is required")
    validate_artifact_path(name, names)
    names.add(name)
    target = raw / name
    target.parent.mkdir(parents=True, exist_ok=True)
    if source is not None:
      target.symlink_to(source)
    else:
      target.write_text(text)
    if boot:
      dest = tree / name
      dest.parent.mkdir(parents=True, exist_ok=True)
      if target.is_dir():
        shutil.copytree(target, dest)
      else:
        shutil.copyfile(target, dest)
        shutil.copymode(target, dest)
      boot_names.add(name.split("/")[0])

  # One staging pass creates raw artifacts and the boot filesystem's contents.
  add(
    cfg["kernelFile"], source=f'{cfg["kernel"]}/{cfg["kernelFile"]}', boot=True
  )
  dtb = cfg["deviceTree"]
  if dtb:
    add(dtb["name"], source=dtb["source"], boot=True)
  add(
    "extlinux/extlinux.conf", text=render_extlinux(cfg, dtb, root_id), boot=True
  )
  for name, source in sorted(cfg["extraFiles"].items()):
    add(name, source=source, boot=True)
  for f in cfg["firmware"]:
    add(f["name"], source=f["source"])
  add("rootfs.erofs", source=cfg["rootfs"])
  return tree, boot_names

def normalize_tree(tree):
  for path in [tree, *tree.rglob("*")]:
    mode = path.stat().st_mode
    path.chmod(mode | 0o600 | (0o100 if path.is_dir() or mode & 0o111 else 0))
    os.utime(path, (EPOCH, EPOCH))

def boot_partition_size(tree):
  blocks = subprocess.check_output(["du", "-s", "-B", "4096", str(tree)])
  content = int(blocks.split()[0]) * 4096
  # Filesystem metadata/allocation overhead, plus FAT32's minimum cluster count.
  return align_up(max(33 * MiB, content + content // 50 + MiB))

def render_genimage_config(
  cfg, tree, boot_names, disk_id, root_id, boot_id, boot_offset, size
):
  quote = json.dumps
  files = "\n".join(
    f'file {quote(n)} {{ image = {quote(str(tree / n))} }}' for n in sorted(boot_names)
  )
  blobs = "\n".join(
    f"""partition "firmware-{i}" {{
        in-partition-table = false
        image = {quote(f['source'])}
        offset = {f['offset']}
    }}"""
    for i, f in enumerate(cfg["firmware"])
  )
  rootfs = cfg["rootfs"]
  return f"""
      image "boot.img" {{
        size = {size}
        vfat {{
          label = "NIEMB_BOOT"
          extraargs = "-F 32 -s 1 --invariant -i {disk_id.hex[:8]}"
          {files}
        }}
      }}
      image "niemb.img" {{
        hdimage {{
          partition-table-type = "gpt"
          disk-uuid = "{disk_id}"
          align = {MiB}
          fill = true
        }}
        {blobs}
        partition "boot" {{
          image = "boot.img"
          offset = {boot_offset}
          partition-type-uuid = F
          partition-uuid = "{boot_id}"
          bootable = true
        }}
        partition "root" {{
          image = {quote(rootfs)}
          partition-type-uuid = L
          partition-uuid = "{root_id}"
        }}
      }}
    """


def run_genimage(out):
  subprocess.run(
    [
      "genimage",
      "--config", "genimage.cfg",
      "--rootpath", "boot-tree",
      "--inputpath", ".",
      "--outputpath", "images",
      "--tmppath", "genimage-tmp",
    ],
    check=True,
    env=os.environ | {"TZ": "UTC"},
  )
  shutil.move("images/niemb.img", out / "niemb.img")

def build(cfg, out):
  validate_config(cfg)
  rootfs = Path(cfg["rootfs"])
  firmware = cfg["firmware"]
  disk_id = uuid5(
    NAMESPACE_URL, f'niemb:{cfg["hostName"]}:{cfg["kernel"]}:{rootfs.parent}'
  )
  root_id, boot_id = uuid5(disk_id, "root"), uuid5(disk_id, "boot")
  firmware_end = max(
    (f["offset"] + Path(f["source"]).stat().st_size for f in firmware), default=0
  )
  boot_offset = max(MiB, align_up(firmware_end))

  tree, boot_names = stage_artifacts(cfg, out, root_id)
  normalize_tree(tree)
  size = boot_partition_size(tree)
  config = render_genimage_config(
    cfg, tree, boot_names, disk_id, root_id, boot_id, boot_offset, size
  )
  Path("genimage.cfg").write_text(config)
  run_genimage(out)

def main():
  build(json.loads(Path(sys.argv[1]).read_text()), Path(sys.argv[2]))

if __name__ == "__main__":
  main()
