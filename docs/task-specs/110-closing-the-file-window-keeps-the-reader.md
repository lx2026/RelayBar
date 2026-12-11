# Task 110 — Closing the file window keeps the reader

Status: Proposed

## Outcome

Closing the file window hides it. The reader keeps running until RelayBar quits, as the separate reader app did after its window closed, so nothing a person had in the window is lost by closing it. The owner chose this on 2026-12-08; it replaces the part of [Task 099](archive/099-reader-inside-relaybar.md) that ended the reader when its window closed.

## Delivery Boundary

Included: what ⌘W, the red button and File ▸ Close do; what is kept while the window is closed; how the window comes back; quitting.

Excluded: keeping RelayBar in the Dock while the window is closed, and changing what Remote Files… shows. The mobile app has no window to close and is unchanged.

## Work

1. **Close hides.** The window goes and RelayBar leaves the Dock, as now. The reader session is not ended.
2. **Kept while closed.** The folder on show and the file selected in it, Rendered or Source for each document, the find and library search text, Select mode's selection, the Trash undo history, and unsaved text in a comment editor.
3. **Work goes on.** An export, upload, download, folder scan or pending remote delete that was running finishes while the window is closed; its notice is there when the window comes back. Video and audio pause.
4. **Coming back.** Remote Files… shows the start page with the folder that was on show first in its list, as at `5193d0c`; opening that folder returns to it as it was left. While a file operation runs or a comment is being written, the window comes back as it was, as now.
5. **Quit.** Quitting RelayBar ends the reader by the shutdown it has today, whether the window is open or closed.
6. **Rows.** The rows of `docs/system-specs/shared/reader-behaviours.md` this settles are updated, and each gets a row in the interface check ([Task 107](107-the-app-checks-its-own-interface.md)): close during an export and see it finish; close and reopen and see Source still chosen; close, reopen and undo a Trash with ⌘Z.

## Acceptance

- In the installed app, by the interface check: the three rows of Work 6 pass, and closing the window leaves no Dock icon.
- Memory: with the window closed for ten minutes on a library of 5,000 files, RelayBar's footprint is recorded in the verification record beside the figure before this task.
- `docs/system-specs/modules/reader.md` says what closing does.
