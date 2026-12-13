# Task 132 — RelayBar 2.0.0 Beta 9

Status: In progress. [Public download verified](../verification/132-relaybar-2.0.0-beta-9.md). The installed interface run is pending.

## Outcome

Publish one verified Mac download from the current feature branch, with Keep Awake, the VNC viewer and reader improvements.

## Delivery Boundary

Manual GitHub prerelease only. Stable 1.6.0, Sparkle, Homebrew and mobile distribution stay unchanged. Shared and mobile source changes are included in the commit.

## Work

Review the source and distribution files for credentials and personal data. Test, sign, notarize, staple and install the universal app. Tag the tested source. Publish the ZIP, download it anonymously and update the beta links on the feature branch.

## Acceptance

- Tests and local installation checks pass. Record skipped interface checks and distribution audit results.
- The public prerelease points to the tested commit and its single ZIP matches the local archive. GitHub still lists 1.6.0 as stable.
