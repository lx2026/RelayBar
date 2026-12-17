# Task 150 — Screen readability

On 2026-12-14 the feature branch matched its upstream at `9ef58769` after fetch. Build 72 keeps version 2.0.0. The installed app was build 71, the stable feed listed 65 and the latest beta listed 63.

## Code and behavior

- The Xcode project includes the window beside the reader and the provider contracts under Plugins. The menu uses `ScreenMenu` throughout. Both built-in provider types still use static plugin parts.
- The menu and saved desktop list use the same `ServerViewer.suggests` rule. The workspace keeps each source with its provider. Tests cover an empty list, duplicate IDs, an unknown selection and an attempted switch during a session.
- All 51 focused Mac tests passed with warnings treated as errors. They include Xcode source membership, saved and custom desktops, window focus and draft preservation. The Mac sign-in field retained its contents across a switch to Files. The DCV test captured the URL with a test launcher.
- All ten matching PNGs in `.build/150/pictures/` were byte-for-byte identical to build 71 in `.build/149/pictures/`. They cover the menu, profiles, Mac User form, addresses and tunnel form in light and dark appearances.
- The parity check covered 36 of 36 fixture cases and 78 rows. The existing Mac User and VNC password follow-ups remain with Tasks 147 and 137. This Mac-only change adds no parity gap.

The full Mac run passed 22 script tests. RelayBar ran 504 tests with 40 skipped and ReaderKit ran 583 with 18 skipped. No tests failed. A second run with `RELAYBAR_BUILT_APP=/Applications/RelayBar.app` passed all 23 focused checks, including the product-name test skipped without an app path. The Xcode and packaging property lists passed validation. `git diff --check` passed.

Live Mac authentication and an EC2 session remain manual checks for the owner.

## Local installation

Build 72 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Installed interface check

The installed app ran `--check-interface --pictures .build/interface-check/72` after the normal idle gate and exited 0. All five Screen and DCV rows passed. The check recorded 190 passes, no failures and 14 unproven rows.

- The status item could not be driven from the isolated copy. Showing the popover, opening the file window from Remote Files, dismissing the popover after that action and toggling the popover from the status item remain unproven.
- With no host configured in the copy, eight actions remain unproven. These are Add Path for a file or its error, Add Path over a host folder, Back during open, undoing a remote delete, Download Folder, video progress and cancellation, removing or dismissing a failed recent folder, and expanding or collapsing a host with the arrow keys and checking its note.
- The refused-link notice and double-clicking a file without a preview remain unproven. The former requires a web view click and the latter needs a different fixture.
