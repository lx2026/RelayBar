# Task 149 — Screen window

On 2026-12-14 the feature branch matched its upstream at `9ef58769` after fetch. The local Mac had 2.0.0 build 70. The stable feed listed build 65 and the latest beta tag listed build 63. Build 71 keeps the release version unchanged.

## Implementation checks

- The final 52 focused checks passed with compiler warnings treated as errors. Coverage included the grouped menu with stopped profiles, a row opening the correct Mac, no external launch on selection, credential fields, route invalidation, the provider catalog, optional providers and a third sample viewer.
- With two real offscreen windows on the Mac, Files could close while Screen kept the query and a DCV draft, or Screen could close while Files kept its reader commands. Only closing the last window dropped Dock presence. A saved custom forward returned after closing Screen and SSH remained stopped.
- All 36 shared viewer tests passed. The parity report covered 36 of 36 fixture cases across 78 rows. Tasks 137 and 147 own the two known differences. No unassigned gaps remain.
- Reviewed the Mac window and footer at native size in both appearances. A first pass had a low-contrast search prompt and a centered login picker. The revised pictures show a readable prompt, aligned fields, a single Screen shortcut and separate Keep Awake and Quit controls. Pictures remain in `.build/149/pictures/`.
- The build used an isolated source tree with all 68 Mac and shared changes checked against the workspace by SHA-256 before packaging. Mobile changes and the separate icon generation script were excluded. The subsequent checks of native controls and shortcut removal changed only the test file. All application sources still match the packaged snapshot.

The full Mac run passed 22 script tests. RelayBar ran 502 tests with 40 skipped and the reader ran 583 tests with 18 skipped. No tests failed. One of the 58 skipped checks needed the installed app path. The focused run with `RELAYBAR_BUILT_APP=/Applications/RelayBar.app` passed all three product-name checks and all six Screen window tests. In particular, entering a different username in the actual offscreen Mac field, opening Files and returning to Screen kept the same field, username, search and selection while SSH stayed stopped. Removing a saved custom desktop left its SSH rule intact. A native click test initially looked for the next control before layout settled. After waiting for layout it clicked Add Desktop, Amazon DCV, Save and Open. Save made no external request. Open handed off the expected HTTPS URL exactly once through a test launcher and left the same window open. `git diff --check` passed.

## Local installation

Build 71 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Installed interface check

The installed app ran `--check-interface --pictures .build/interface-check/71` after the normal idle gate and exited 0. All five Screen and DCV rows passed. The check recorded 190 passes, no failures and 14 unproven rows.

- The status item could not be driven from the isolated copy. Showing the popover, opening the file window from Remote Files, dismissing the popover after that action and toggling the popover from the status item remain unproven.
- With no host configured in the copy, eight actions remain unproven. These are Add Path for a file or its error, Add Path over a host folder, Back during open, undoing a remote delete, Download Folder, video progress and cancellation, removing or dismissing a failed recent folder, and expanding or collapsing a host with the arrow keys and checking its note.
- The refused-link notice and double-clicking a file without a preview remain unproven. The former requires a web view click and the latter needs a different fixture.

## Manual checks

Actual Mac account authentication and an EC2 session remain for the owner. Automated tests used fixtures and captured the client URL locally.
