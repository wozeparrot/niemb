{ writeScript, busybox }:

writeScript "niemb-mount" ''
  #!${busybox}/bin/ash
  set -eu

  # systemd consumes x-systemd.* options while loading mount units, busybox mount does not.
  marker=__niemb_end_of_mount_args__
  set -- "$@" "$marker"
  while [ "$1" != "$marker" ]; do
    argument=$1
    shift
    if [ "$argument" != -o ]; then
      set -- "$@" "$argument"
      continue
    fi

    if [ "$1" = "$marker" ]; then
      echo "mount: -o requires an argument" >&2
      exit 1
    fi
    options=$1
    shift
    options=$(printf '%s\n' "$options" | ${busybox}/bin/sed \
      -e 's/x-systemd\.[^,]*,//g' \
      -e 's/,x-systemd\.[^,]*$//g' \
      -e 's/^x-systemd\.[^,]*$//g')
    if [ -n "$options" ]; then
      set -- "$@" -o "$options"
    fi
  done
  shift

  exec ${busybox}/bin/mount "$@"
''
