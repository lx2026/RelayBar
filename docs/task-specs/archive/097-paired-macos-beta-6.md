# Task 097 — Paired macOS Beta 6

Status: Complete

## Outcome

Publish signed and notarized Frame 2.0.0 (34) and RelayBar 2.0.0 (35) as manual-download GitHub prereleases.

## Delivery Boundary

Frame targets Apple silicon on macOS 14 and newer. RelayBar targets Apple silicon and Intel on macOS 13 and newer. Mobile distribution and stable update channels are outside this release.

## Work

Freeze the tested source, notarize each app, verify the extracted archives and publish Frame first. Update the project’s beta download links and record archive hashes and notarization receipts.

## Acceptance

- The automated suite, parity checks and disposable OpenSSH tests pass.
- Both downloaded app bundles pass strict signature, staple and Gatekeeper checks. Their architectures and debug symbols match.
- Each public download matches its verified ZIP byte for byte and both annotated tags point to the release source. The release notes identify the compatible pair and the cold-search timing on a large library.

[Release verification](../../verification/097-paired-macos-beta-6.md)
