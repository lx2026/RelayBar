#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Share one optional compiler job limit across package tests and the mobile WebKit check.
jobs=()
[[ -n "${SWIFT_JOBS:-}" ]] && jobs=(--jobs "$SWIFT_JOBS")
# The reader's targets are part of RelayBar's package: `relaybar` runs both of its test targets, `reader` only the reader's.
filter=()
case "${1:-all}" in
  relaybar) packages=(Apps/RelayBar) ;;
  reader) packages=(Apps/RelayBar); filter=(--filter 'ReaderKitTests\.') ;;
  parity) exec python3 "$ROOT/scripts/parity.py" ;;
  shared) packages=(Packages/AppComposition) ;;
  mobile) packages=(Apps/RelayBarMobile) ;;
  transport) packages=(Packages/RelayTransport) ;;
  all) packages=(Packages/RelayTransport Packages/AppComposition Apps/RelayBar Apps/RelayBarMobile) ;;
  *) echo "Usage: $0 [all|relaybar|reader|shared|transport|mobile|parity]" >&2; exit 2 ;;
esac
python3 -m unittest discover -s "$ROOT/scripts/tests"
for package in "${packages[@]}"; do
  # The transport tests bind chosen port numbers on the one loopback port space, so they run one at a time.
  serial=()
  [[ "$package" == Packages/RelayTransport ]] && serial=(--no-parallel)
  swift test --package-path "$ROOT/$package" ${jobs[@]+"${jobs[@]}"} -Xswiftc -warnings-as-errors ${serial[@]+"${serial[@]}"} ${filter[@]+"${filter[@]}"}
  if [[ "$package" == Apps/RelayBarMobile ]]; then
    python3 "$ROOT/$package/Tests/WebFixtures/private_tls.py" swift run --package-path "$ROOT/$package" ${jobs[@]+"${jobs[@]}"} WebViewCheck
  fi
done
