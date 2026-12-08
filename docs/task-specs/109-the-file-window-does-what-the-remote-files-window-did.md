# Task 109 — The file window does what the Remote Files window did

Status: Proposed

## Outcome

Everything a person could do with a host's files in the Remote Files window RelayBar had at commit `5193d0c` can be done in the file window, and each is proven in the installed app. [Task 100](100-one-file-window.md) said so and removed the window; the row-by-row comparison for [Task 108](108-nothing-the-separate-reader-did-is-lost.md) found nine things missing and more that lost a step.

## Delivery Boundary

Included: the rows of area 20 and area 13 of `docs/system-specs/shared/reader-behaviours.md` marked `Missing`, and those marked `Different` where a person lost something they could do. A row of the interface check ([Task 107](107-the-app-checks-its-own-interface.md)) for each.

Excluded: bringing the old window back; a second way to do what the file window already does well. Where the separate reader and the Remote Files window differed at `5193d0c` in words or keys only, the reader's stays and the row is `Chosen` with this task as its reason: "Retry", "Done" in Select mode, "No files in this folder", "Reading folder…", Escape in Select mode, Space and Return in the folder tree, the sidebar toggle's words.

The lost shortcuts and the app not becoming active belong to Task 107.

## Work

Use labels the app already has. Each item works for local folders too where it makes sense there.

1. **A file's path in Add Path….** A path that names a file opens its folder with that file on show.
2. **Add Path… keeps a failed try.** While it connects the sheet shows progress; on failure it stays open with the host and path as typed and the error in the sheet.
3. **Add Path… while a folder is open.** File ▸ Add Path… and the folder header's menu open the same sheet without first closing the folder on show.
4. **Back.** A Back button and ⌘[ step through the folders opened in this window; Back during an opening cancels it.
5. **A row's menu.** Right-click on a file or folder row: Open, Export Exact Copy… or Download Folder…, Move to Trash or Delete, as the selection allows. The same actions are accessibility actions on the row, and a delete is announced to VoiceOver.
6. **Open with the keyboard.** ⌘↓ opens the selected folder row. A double click on a file with no preview offers Export Exact Copy….
7. **Undo a remote delete with ⌘Z** while its Undo notice is up.
8. **After an export.** The notice has Reveal in Finder.
9. **Progress.** An upload, a download and a large document or video being fetched show a percentage and bytes where the size is known, and a video being fetched can be cancelled.
10. **A folder that fails to open.** Remove from Recents and a way to dismiss sit beside Retry. A host that does not answer gives up after 75 seconds, as before.
11. **Sizes, dates and the path.** The folder tree shows each file's size and modified date when the column is wide enough, and the folder header shows the path of the folder on show.
12. **Hosts on the start page.** A host row says how many recent paths it has and expands to them; Right and Left expand and collapse it. Clear Recent Locations… is reachable whenever there is a recent location. The note "Recent paths stay on this Mac. RelayBar connects only after you open one." returns.
13. **The popover button's VoiceOver hint** reads as [Task 099](archive/099-reader-inside-relaybar.md) said it would.
14. **The Plugins window** can be minimised, and selects a plugin on its map whether or not the file window is open.

The mobile app: before building, record for each item whether the mobile app has the same surface and does the same thing, in `docs/system-specs/shared/ux-parity.md`. Deliver the item in the mobile app in this task where it lacks it, or write the follow-up task spec in the same change and name it in the row.

## Decided by the owner on 2026-12-08

- No Download button on every row; the row menu of item 5 replaces it. That row is `Chosen`.
- **15. The largest video played from a host** is 512 MiB again, as before Task 100.
- **16. A link the file window will not open** shows a short notice saying so.

## Acceptance

- Each Work item is done by hand-equivalent events in the installed app through the interface check, on a generated library and a test host, and passes.
- No row of area 13 or 20 in `reader-behaviours.md` is `Missing`, `Different` or `Unproven`.
- `./scripts/test.sh parity` reports 0 rows to fix.
