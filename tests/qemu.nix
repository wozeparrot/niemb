{ niembSystem, pkgs }:

{
  name,
  configuration,
  testScript,
  after ? [ ],
  path ? [ ],
  disk ? null,
  memory ? "2G",
  timeout ? 300,
  buildEmbboot ? false,
}:

let
  inherit (pkgs) lib;

  testSystem = niembSystem {
    inherit pkgs;
    config = {
      imports = [ configuration ];

      niemb = {
        systemd.audit.allow = [ "niemb-test.service" ];
        storePaths = [ testScript ];
      };

      systemd.services.niemb-test = {
        description = "niemb integration test";
        wantedBy = [ "multi-user.target" ];
        inherit after path;
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "infinity";
          StandardOutput = "journal+console";
          StandardError = "journal+console";
        };
        script = ''
          set +e
          ${testScript}
          status=$?
          set -e

          if [ "$status" -eq 0 ]; then
            echo NIEMB_TEST_PASS
          else
            echo "NIEMB_TEST_FAIL: $status"
            systemctl --failed --no-pager || true
            journalctl -b --no-pager -n 120 || true
          fi
          sync
          /bin/busybox poweroff -f
          sleep infinity
        '';
      };
    };
  };
in
pkgs.runCommand "niemb-test-${name}"
  (
    {
      nativeBuildInputs = [ pkgs.qemu_kvm ];
      requiredSystemFeatures = [ "kvm" ];
      qemuTimeout = toString timeout;

      passthru = {
        inherit testSystem;
      };
    }
    // lib.optionalAttrs buildEmbboot {
      inherit (testSystem.config.system.build) embboot;
    }
  )
  ''
    ${lib.optionalString (disk != null) ''
      cp --reflink=auto ${disk} "$TMPDIR/data.img"
      chmod u+w "$TMPDIR/data.img"
    ''}

    qemu_args=(
      -machine pc,accel=kvm
      -cpu host
      -m ${memory}
      -display none
      -serial stdio
      -monitor none
      -no-reboot
      -kernel ${testSystem.config.system.build.netboot}/bzImage
      -initrd ${testSystem.config.system.build.netboot}/initrd
      -append 'console=ttyS0 rdinit=/init ro loglevel=7'
      -nic none
    )
    ${lib.optionalString (disk != null) ''
      qemu_args+=(
        -drive "file=$TMPDIR/data.img,format=raw,if=none,id=data"
        -device virtio-blk-pci,drive=data
      )
    ''}

    set +e
    timeout --kill-after=10s "$qemuTimeout" qemu-system-x86_64 "''${qemu_args[@]}" > serial.log 2>&1
    status=$?
    set -e

    cat serial.log
    if [ "$status" -ne 0 ]; then
      echo "QEMU exited with status $status" >&2
      exit 1
    fi
    if ! grep -a -q NIEMB_TEST_PASS serial.log; then
      echo "Guest test did not report success" >&2
      exit 1
    fi

    mkdir "$out"
    cp serial.log "$out/serial.log"
  ''
