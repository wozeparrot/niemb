{ lib, pkgs }:

pkgs.writeShellScriptBin "container-exec" ''
  set -eu

  if [ $# -lt 1 ]; then
    echo "usage: $0 CONTAINER [COMMAND...]" >&2
    exit 1
  fi
  name=$1
  shift

  pid=$(systemctl show "container@$name.service" -p MainPID --value)
  if [ -z "$pid" ] || [ "$pid" = 0 ]; then
    echo "container-exec: container '$name' not running" >&2
    exit 1
  fi

  leader=$(pgrep -P "$pid" -o || true)
  if [ -z "$leader" ]; then
    echo "container-exec: no container init under pid $pid" >&2
    exit 1
  fi

  if [ $# -eq 0 ]; then
    set -- /bin/sh -l
  fi
  set -- -- "$@"
  if [ "$(readlink /proc/self/ns/user)" != "$(readlink /proc/$leader/ns/user)" ]; then
    set -- -U "$@"
  fi
  export PATH=/run/current-system/sw/bin:/bin:/sbin
  exec ${lib.getExe' pkgs.busybox "nsenter"} -t "$leader" -m -u -i -n -p -r -w "$@"
''
