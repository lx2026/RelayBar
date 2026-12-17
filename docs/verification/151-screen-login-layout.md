# Task 151 — Organize Screen sign-in

On 2026-12-15 the feature branch matched its upstream at `9ef58769`. The owner approved sharing the two original fixture screenshots for a visual review. Project source stayed local. The review identified three issues in the original form. The saved state repeated the Keychain choice, the input fields looked like static text and Forget drew more attention than Connect.

## Layout and behavior

- The first form has a checked Save in Keychain option. A saved login has a key symbol, Saved in Keychain and a secondary Forget button in the same space. Editing it reveals Update in Keychain. Clearing Update makes the next successful login a one-time replacement. The previous password remains available.
- The initial resizing test showed that the hosted view had reduced the minimum from 650 × 460 to 223 × 129 points. Resizing could also clear the saved state when the secure field reported an unchanged empty value. The window and root view now share the intended minimum. The field ignores that unchanged value.
- The focused run checked both forms at the default and minimum sizes. Native controls for the username, password and Connect fit in the minimum window. The saved account remained selected. Light and dark pictures are under `.build/151/pictures/`. The Mac User and VNC Password fields share the same layout.
- All 38 shared viewer tests passed, including the one-time replacement case. The parity check covered 36 of 36 fixtures across 78 rows. [Task 147](../task-specs/147-mobile-mac-user.md) covers the corresponding mobile login states and one-time replacement.

## Local installation

Build 75 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Installed interface check

The installed app ran `--check-interface --pictures .build/interface-check/75` after the normal idle gate and exited 0. It recorded 192 passes, no failures and 14 unproven rows. All five Screen checks and both DCV checks passed. Screen opened with a stopped forward, showed the sign-in and save controls, preserved the search, recalled the fixture username and removed that login through Forget without starting SSH.

- The isolated copy could not drive the status item. Showing the popover, opening the file window from Remote Files, dismissing the popover after that action and toggling it from the status item remain unproven.
- With no file host configured in the copy, eight actions remain unproven. These are Add Path for a file or its error, Add Path over a host folder, Back during open, undoing a remote delete, Download Folder, video progress and cancellation, removing or dismissing a failed recent folder, and expanding or collapsing a host with the arrow keys and checking its note.
- The refused-link notice and double-clicking a file without a preview remain unproven. The first requires a web view click and the second needs a different fixture.

The first two runs showed an extra Studio sample in the sidebar. The diagnostic copy’s cached preferences still held exactly one generated `viewer.invalid` profile from the interrupted test. After clearing only that test entry, the final run showed one Studio row. The owner’s domain was untouched. All three runs exited 0 with the same 192 passes and 14 unproven rows. Pictures for the final pass are under `.build/interface-check/75-clean/`.
