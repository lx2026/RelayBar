#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
jobs=()
[[ -n "${SWIFT_JOBS:-}" ]] && jobs=(--jobs "$SWIFT_JOBS")

test_package() {
  local package="$1"
  shift
  swift test --package-path "$ROOT/$package" ${jobs[@]+"${jobs[@]}"} -Xswiftc -warnings-as-errors "$@"
}

run_stage() {
  case "$1" in
    scripts) python3 -m unittest discover -s "$ROOT/scripts/tests" ;;
    # Transport fixtures share the loopback port space.
    transport) test_package Packages/RelayTransport --no-parallel ;;
    shared) test_package Packages/AppComposition ;;
    relaybar) test_package Apps/RelayBar ;;
    reader) test_package Apps/RelayBar --filter 'ReaderKitTests\.' ;;
    # WebKit, comment reads and the SSH desktop fixture share the main actor and have live deadlines.
    mobile-package) test_package Apps/RelayBarMobile --no-parallel ;;
    webkit)
      local mobile="$ROOT/Apps/RelayBarMobile"
      python3 "$mobile/Tests/WebFixtures/private_tls.py" swift run --package-path "$mobile" ${jobs[@]+"${jobs[@]}"} WebViewCheck
      ;;
    *) echo "Unknown test stage: $1" >&2; exit 2 ;;
  esac
}

# CI uses one stage per step. Keep the existing local shortcuts and their prerequisites.
case "${1:-all}" in
  all) stages=(scripts transport shared relaybar mobile-package webkit) ;;
  mobile) stages=(scripts mobile-package webkit) ;;
  relaybar|reader|shared|transport) stages=(scripts "$1") ;;
  parity) exec python3 "$ROOT/scripts/parity.py" ;;
  --stage) stages=("${2:?Specify one test stage}") ;;
  *) echo "Usage: $0 [all|relaybar|reader|shared|transport|mobile|parity|--stage NAME]" >&2; exit 2 ;;
esac
for stage in "${stages[@]}"; do
  run_stage "$stage"
done
