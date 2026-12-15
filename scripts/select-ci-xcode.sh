#!/usr/bin/env bash
set -euo pipefail

# GitHub ships 27C47 under both the release-candidate name and a versioned link.
# The compiler and build ID are authoritative, including for local verification.
candidates=(
  /Applications/Xcode_27.3.app/Contents/Developer
  /Applications/Xcode_27.3_Release_Candidate.app/Contents/Developer
  /Applications/Xcode.app/Contents/Developer
)
if [[ -n "${DEVELOPER_DIR:-}" ]]; then candidates=("$DEVELOPER_DIR"); fi

for candidate in "${candidates[@]}"; do
  [[ -d "$candidate/Platforms/MacOSX.platform" ]] || continue
  export DEVELOPER_DIR="$candidate"
  echo "Inspecting $candidate"
  xcode="$(xcodebuild -version)" || continue
  swift="$(xcrun swift --version)" || continue
  printf '%s\n%s\n' "$xcode" "$swift"
  [[ "$xcode" == $'Xcode 27.3\nBuild version 27C47' ]] || continue
  [[ "$swift" =~ Swift\ version\ 6\.4\.4([[:space:]]|$) ]] || continue
  if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "DEVELOPER_DIR=$candidate" >> "$GITHUB_ENV"
  fi
  echo "Selected Xcode 27.3 (27C47), Apple Swift 6.4.4"
  exit 0
done

echo "::error::Xcode 27.3 (27C47) with Swift 6.4.4 is missing. Check the xcode-27 runner image." >&2
exit 1
