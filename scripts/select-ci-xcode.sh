#!/usr/bin/env bash
set -euo pipefail

# A runner image may lag the Xcode toolset manifest. Allow one known predecessor
# only in the hosted workflow. Local verification stays on the release compiler.
hosted=false
apps=/Applications
if [[ "$#" -gt 0 ]]; then
  if [[ "$1" != --hosted || "$#" -gt 2 ]]; then
    echo "Usage: $0 [--hosted [applications-directory]]" >&2
    exit 2
  fi
  hosted=true
  if [[ "$#" -eq 2 ]]; then apps="$2"; fi
fi

candidates=(
  "$apps/Xcode_27.3.app/Contents/Developer"
  "$apps/Xcode_27.3_Release_Candidate.app/Contents/Developer"
  "$apps/Xcode.app/Contents/Developer"
)
if $hosted; then
  candidates+=("$apps/Xcode_27.2.app/Contents/Developer")
elif [[ -n "${DEVELOPER_DIR:-}" ]]; then
  candidates=("$DEVELOPER_DIR")
fi

for candidate in "${candidates[@]}"; do
  [[ -d "$candidate/Platforms/MacOSX.platform" ]] || continue
  export DEVELOPER_DIR="$candidate"
  echo "Inspecting $candidate"
  xcode="$(xcodebuild -version)" || continue
  swift="$(xcrun swift --version)" || continue
  printf '%s\n%s\n' "$xcode" "$swift"
  if [[ "$xcode" == $'Xcode 27.3\nBuild version 27C47' && "$swift" =~ Swift\ version\ 6\.4\.4([[:space:]]|$) ]]; then
    selected="Xcode 27.3 (27C47), Apple Swift 6.4.4"
  elif $hosted && [[ "$xcode" == $'Xcode 27.2\nBuild version 27B52' && "$swift" =~ Swift\ version\ 6\.4\.2([[:space:]]|$) ]]; then
    selected="Xcode 27.2 (27B52), Apple Swift 6.4.2"
    echo "::notice::Hosted compatibility run with $selected. Releases use Xcode 27.3 and Swift 6.4.4."
  else
    continue
  fi
  if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "DEVELOPER_DIR=$candidate" >> "$GITHUB_ENV"
  fi
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "**Compiler** $selected" >> "$GITHUB_STEP_SUMMARY"
  fi
  echo "Selected $selected"
  exit 0
done

expected="Xcode 27.3 (27C47) with Swift 6.4.4"
if $hosted; then expected+=" or Xcode 27.2 (27B52) with Swift 6.4.2"; fi
echo "::error::No matching toolchain. Expected $expected." >&2
exit 1
