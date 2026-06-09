{ runQemuTest, pkgs }:

let
  inherit (pkgs) lib;

  disk =
    pkgs.runCommand "niemb-filesystems-test.img"
      {
        nativeBuildInputs = [ pkgs.e2fsprogs ];
      }
      ''
        truncate -s 32M "$out"
        mkfs.ext4 -q -F -L niemb-test "$out"
      '';

  configuration = fsck: {
    imports = [ ../examples/minimal/system.nix ];

    boot.initrd = {
      checkJournalingFS = fsck;
      kernelModules = [ "ext4" ];
    };

    niemb.systemd.audit.allow = [ "niemb-test-files.target" ];

    fileSystems = {
      "/mnt/data" = {
        device = "/dev/vda";
        fsType = "ext4";
        options = [
          "noauto"
          "x-systemd.device-bound"
          "x-systemd.device-timeout=30s"
          "x-systemd.mount-timeout=30s"
          "x-systemd.rw-only"
          "x-systemd.graceful-option=errors=remount-ro"
        ];
      };
      "/mnt/nested" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [ "mode=0755" ];
      };
      "/mnt/nested/child" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [ "mode=0755" ];
        depends = [ "/mnt/nested" ];
      };
      "/mnt/automount" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [
          "noauto"
          "x-systemd.automount"
          "x-systemd.idle-timeout=1min"
        ];
      };
      "/mnt/custom" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [
          "noauto"
          "x-systemd.wanted-by=niemb-test-files.target"
        ];
      };
    };

    systemd.targets.niemb-test-files.wantedBy = [ "multi-user.target" ];
  };

  testScript =
    fsck:
    pkgs.writeShellScript "niemb-filesystems-test${lib.optionalString fsck "-fsck"}" ''
      set -eux

      fail() {
        echo "filesystem test: $*" >&2
        exit 1
      }

      systemctl is-active --quiet local-fs.target
      systemctl is-active --quiet niemb-test-files.target

      if systemctl is-active --quiet mnt-data.mount; then
        fail "noauto ext4 mount was activated automatically"
      fi
      test "$(systemctl show mnt-data.mount -p BindsTo --value)" = dev-vda.device
      systemctl start mnt-data.mount
      systemctl is-active --quiet mnt-data.mount
      mountpoint -q /mnt/data
      printf 'niemb-data\n' > /mnt/data/write-test
      test "$(cat /mnt/data/write-test)" = niemb-data
      test "$(systemctl show mnt-data.mount -p ReadWriteOnly --value)" = yes

      systemctl cat mnt-data.mount dev-vda.device blockdev@dev-vda.target > /tmp/filesystem-units
      grep -q '^Options=.*x-systemd.device-bound' /tmp/filesystem-units
      grep -q '^Options=.*x-systemd.graceful-option=errors=remount-ro' /tmp/filesystem-units

      options=$(systemctl show mnt-data.mount -p Options --value)
      case "$options" in
        *errors=remount-ro*) ;;
        *) fail "graceful option was not applied: Options=$options" ;;
      esac
      case "$options" in
        *x-systemd.*) fail "dependency option leaked into mount options: Options=$options" ;;
      esac
      grep -q 'TimeoutSec=30s' /tmp/filesystem-units
      grep -q 'JobRunningTimeoutSec=30s' /tmp/filesystem-units

      systemctl is-active --quiet mnt-nested.mount
      systemctl is-active --quiet mnt-nested-child.mount
      mountpoint -q /mnt/nested
      mountpoint -q /mnt/nested/child
      printf 'parent\n' > /mnt/nested/parent-test
      printf 'child\n' > /mnt/nested/child/child-test
      test "$(cat /mnt/nested/parent-test)" = parent
      test "$(cat /mnt/nested/child/child-test)" = child

      systemctl is-active --quiet mnt-custom.mount
      mountpoint -q /mnt/custom

      systemctl is-active --quiet mnt-automount.automount
      if systemctl is-active --quiet mnt-automount.mount; then
        fail "automount was activated before its path was accessed"
      fi
      printf 'activated\n' > /mnt/automount/automount-test
      systemctl is-active --quiet mnt-automount.mount
      mountpoint -q /mnt/automount
      test "$(cat /mnt/automount/automount-test)" = activated

      ${
        if fsck then
          ''
            systemctl is-active --quiet systemd-fsck@dev-vda.service
            journalctl -b -u systemd-fsck@dev-vda.service --no-pager > /tmp/fsck.log
            cat /tmp/fsck.log
            grep -q 'File System Check on /dev/vda' /tmp/fsck.log
            grep -q ': clean,' /tmp/fsck.log
            if grep -q 'fsck failed' /tmp/fsck.log; then
              fail "fsck reported failure"
            fi
          ''
        else
          ''
            load_state=$(systemctl show systemd-fsck@dev-vda.service -p LoadState --value)
            test "$load_state" = not-found
          ''
      }

      failed=$(systemctl --failed --no-legend --no-pager)
      if [ -n "$failed" ]; then
        echo "$failed" >&2
        exit 1
      fi
    '';

  testAfter = [
    "local-fs.target"
    "niemb-test-files.target"
    "mnt-nested.mount"
    "mnt-nested-child.mount"
    "mnt-custom.mount"
    "mnt-automount.automount"
  ];
in
{
  filesystems = runQemuTest {
    name = "filesystems";
    configuration = configuration false;
    testScript = testScript false;
    after = testAfter;
    inherit disk;
  };

  filesystems-fsck = runQemuTest {
    name = "filesystems-fsck";
    configuration = configuration true;
    testScript = testScript true;
    after = testAfter;
    inherit disk;
  };
}
