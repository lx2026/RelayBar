# Task 143 — Pin folders

The feature branch `codex/phase-1b-2b-sleeps-and-store-cleanup` and its upstream were both at `9ef58769` after fetch. The workspace already contained mobile, icon, shared VNC and documentation changes. The installed and published Mac builds were both 65.

## Mac and mobile checks on 2026-12-14

- The final `RELAYBAR_BUILT_APP=/Applications/RelayBar.app SWIFT_JOBS=4 ./scripts/test.sh relaybar` run passed the 22 script tests. RelayBar ran 484 tests with 39 skipped. ReaderKit ran 582 with 18 skipped. There were 1,009 passes and no failures across both Mac suites, including all five folder pin tests.
- Two additional tests exercised mounted controls. A sidebar action switched to Unpin Folder without moving the selection, Quick Open listed the shortcut first and unpinning restored Pin Folder. The remote Icons test caught a stale badge after unpinning. The grid now observes folder pin changes and the test verified the badge appeared and disappeared in place.
- After the grid fix, 12 interface and 76 reader tests passed with snapshots enabled and no skips. A separate run with the rebuilt signed bundle passed all 12 product, project and About checks and repeated the five folder tests successfully.
- Local tests covered the root menu, a subfolder shared by the sidebar and Icons, reopening by bookmark after nine newer folders, removal from history, search deduplication and Return on the start page. File pins stayed separate. The remote fixture covered a fresh reader, a missing catalog, reopening after clearing history, byte-distinct paths and removal of only the selected host’s pins.
- Reviewed the light and dark start page, Quick Open and Icons captures under `.build/143/pictures/`. The mounted windows showed Pinned Folders before Recent Files, a filled pin on each shortcut, the remote host beside the path, one shortcut for the matching folder and an amber pin beside the tile caption. These captures came from the tests.
- Five mobile Pinned Places and unpin tests passed on the Mac. No simulator or mobile app change was needed. `./scripts/test.sh parity` reported 36 of 36 fixture cases, 76 rows and no rows to fix. The separate VNC password follow-up remains open.

## Local installation

Build 66 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Installed interface

The installed interface check passed 185 rows. Fourteen were skipped and remain unproven.

### Skipped and unproven

The generated copy cannot drive the system menu bar popover. Four rows remain unproven.

- Show the popover from the status item.
- Open the file window from Remote Files… in the popover.
- Close the popover after Remote Files….
- Toggle the popover open and closed from the status item.

The copy has no configured host. Eight rows remain unproven.

- Add Path… opens a file’s folder or retains the error.
- Add Path… over an open remote folder.
- Back cancels opening a folder.
- ⌘Z undoes a remote delete.
- Download Folder… on a host folder row.
- Transfer percentage, byte count and video fetch cancellation.
- Remove from Recents and Dismiss for a failed folder.
- Expand and collapse a host with the arrow keys and show the note.

Two other rows remain unproven.

- A refused link shows a notice. The check cannot click inside the separate web process.
- Double-click a file with no preview. The generated folder has no such file.
