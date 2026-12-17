# Task 144 — Connect to the first host

After fetch, `codex/phase-1b-2b-sleeps-and-store-cleanup` and its upstream were at `9ef58769` with no divergence. The local Mac had 2.0.0 (66) with folder pins. The published version was 2.0.0 (65). The feature build includes folder pins and excludes unrelated mobile, icon and shared VNC edits.

## First connection on 2026-12-14

- `RELAYBAR_BUILT_APP=/Applications/RelayBar.app SWIFT_JOBS=4 ./scripts/test.sh relaybar` passed 22 script tests. RelayBar ran 489 tests with 39 skipped. ReaderKit ran 583 tests with 18 skipped. The two Swift suites had 1,015 passes and no failures. A separate five-test run included two additional broker tests and passed without skips. It verified rejection of duplicate entries, removal during a listing and preservation of the SSH target and port from a forwarding profile.
- In an offscreen window the two first-use actions had equal size and distinct targets. The driver located Browse Remote Files… by its accessible label and delivered one mouse click to the window. The reader action fired once and the footer contained no second Remote Files… button.
- The mounted reader started with focus in the SSH field and no sheet. Typing made zero calls. A rejected address stayed in the field with focus for retry. Filtering the aliases, pressing Down and pressing Return opened the chosen home folder. The fixture would fail on a second listing.
- The broker tests verified a single home lookup and listing, a saved display name after a successful connection, reuse of a typed host and a configured alias, and an inline path overriding the start folder. Invalid input, a removed alias, failed listing and cancellation left no new host or recent path.
- Reviewed the empty popover, initial host field, alias suggestions and inline retry in light and dark appearances under `.build/144/pictures/`. The field and actions fit at 960 × 640. With history the reader retains the recent rows, folder pins and separate path picker.
- Five mobile tests passed on the Mac for address parsing, user names and ports, first connection controls, account isolation and unsuccessful sign-in. No simulator was created. `./scripts/test.sh parity` reported 36 of 36 fixtures, 76 rows and zero rows to fix. The outstanding VNC password work belongs to Task 137.
- The opt-in live SSH test passed separately, including the before and after directory comparison and the check that the log omits the home path.

The final app source, build settings and packaging matched the corresponding SHA-256 entries in the 40-file build manifest. Two test files gained extra checks after staging. The production files did not change.

## Local installation

Build 67 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Installed interface

The installed executable ran `--check-interface --pictures .build/interface-check/67` after 303 idle seconds. It finished in 67 seconds with exit 0, 186 passes, zero failures and 14 unproven rows. The installed copy focused the host field, opened the local folder panel with ⇧⌘O and focused Open Quickly with ⌘O. The first-use picture showed an insertion point in the empty address field with the optional fields collapsed and the local folder action visible. The pictures stay under `.build/`.

### Unproven rows

The isolated app could not show the system popover. The four unproven actions were showing the popover from the status item, opening the reader from the popover, closing the popover after opening the reader, and toggling the popover open and closed. The offscreen button test and the installed reader focus check exercised the two ends of that interaction separately.

The generated home had no SSH host. Eight actions remain unproven in this on-screen run.

- Open a file’s parent through Add Path… or keep the error visible.
- Show Add Path… over an open host folder.
- Cancel an opening folder with Back.
- Undo a remote delete with ⌘Z.
- Use Download Folder… on a host folder row.
- Show transfer percentage and bytes and cancel a video fetch.
- Use Remove from Recents and Dismiss on a failed folder.
- Expand or collapse a host with the arrow keys and show its note.

Two more actions remain unproven, showing a notice for a refused link inside the separate web process and double-clicking a file without a preview. The generated library lacked such a file.
