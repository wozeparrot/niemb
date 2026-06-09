{ runQemuTest, pkgs }:

runQemuTest {
  name = "containers";
  memory = "4G";
  timeout = 600;
  buildEmbboot = true;

  configuration = {
    imports = [ ../examples/container/system.nix ];
  };

  after = [
    "niemb-store.service"
    "container@nix.service"
    "container@demo.service"
  ];

  testScript = pkgs.writeShellScript "niemb-containers-test" ''
    set -eux

    systemctl is-active --quiet niemb-store.service
    systemctl is-active --quiet container@nix.service
    systemctl is-active --quiet container@demo.service

    test "$(container-exec demo hello)" = "Hello, world!"
    container-exec nix sh -lc 'test "$NIX_REMOTE" = daemon'
    container-exec demo sh -lc 'test "$NIX_REMOTE" = daemon'

    nix_hash=$(container-exec nix nix-store --store daemon --query --hash ${pkgs.hello})
    demo_hash=$(container-exec demo nix-store --store daemon --query --hash ${pkgs.hello})
    case "$nix_hash:$demo_hash" in
      sha256:*:sha256:*) ;;
      *) echo "invalid shared-daemon hashes: $nix_hash $demo_hash" >&2; exit 1 ;;
    esac
    test "$nix_hash" = "$demo_hash"

    failed=$(systemctl --failed --no-legend --no-pager)
    if [ -n "$failed" ]; then
      echo "$failed" >&2
      exit 1
    fi
  '';
}
