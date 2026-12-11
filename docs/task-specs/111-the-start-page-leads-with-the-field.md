# Task 111 — The start page leads with the field

Status: Proposed

## Outcome

The start page behind Remote Files… is easier to read and to use: the field first, what was opened last under it, where each thing lives beside its name, and the buttons where they stay put. The owner saw the mock on 2026-12-08 and called it an improvement.

## Delivery Boundary

Included: the layout, order and wording of the start page, and the order of matches while typing. The Open Quickly palette over a folder takes the same rows and the same order of matches.

Excluded: new sections, new labels and new actions. Every label on the page is one RelayBar already has. What a host row opens to is [Task 109](109-the-file-window-does-what-the-remote-files-window-did.md) item 12; this task draws it.

## Work

1. **The field leads.** The "Remote Files" heading goes. The field sits at the top of the column, at the same place whatever the page lists.
2. **Recent Files** is its own section above Recent Folders, as in the palette, with the folder each file is in after its name. No file hangs under a folder row.
3. **Where a folder lives** follows its name on the same line, in the secondary colour; a folder on a host carries the host's name before its path. Folders on this Mac and on hosts are in one list, newest first, and the first rows shown include both kinds when both exist.
4. **Unavailable folders** are dimmed and listed after the available ones.
5. **Recent Hosts** rows say how many recent paths the host has.
6. **A bar at the bottom of the window** holds Add Path…, Open Folder… and the key hints. It does not move when the list changes length, while typing, or with no match.
7. **While typing**, a name that contains the typed text comes before one that only has its letters in order, and letters-in-order matches are listed only when fewer than five names contain the text. "No matches" keeps the bar and the hint where they were.
8. **Sizes.** The column is laid out for the smallest window (960 × 640) and the largest; nothing is clipped and the list scrolls inside the column, under the field.

The mobile app: its Places screen and find-by-name list the same things. Record in `docs/system-specs/shared/ux-parity.md` which of items 2 to 5 and 7 it already does; deliver the rest there in this task, or write the follow-up task spec in the same change and name it in the row.

## Acceptance

- Pictures of the start page from the installed app, taken by the interface check ([Task 107](107-the-app-checks-its-own-interface.md)): as opened, while typing with matches, with no match, with all recent folders shown, at the smallest and a large window, in light and dark. The bar is at the same place in every picture of one size.
- With the keyboard alone: type, move with the arrows through files, folders and hosts, open with Return.
- The owner has looked at the pictures.
