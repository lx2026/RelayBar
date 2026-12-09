# Reader behaviours

What a person could do in the separate reader app at commit `5193d0c`, the last commit before the merge, and in the Remote Files window RelayBar had at that commit, with the state of each in RelayBar today. [Task 108](../../task-specs/108-nothing-the-separate-reader-did-is-lost.md) requires the list; [Task 107](../../task-specs/107-the-app-checks-its-own-interface.md) adds the interface check that proves each row. A row is one thing a person could do, with its first-inventory id (area.row) kept. Nothing is merged or dropped.

Measured on 2026-12-08 against the tree at commit `2d42cc1`. The first inventory read the tree at `5193d0c`, the second the current tree, and a join compared them row by row. Where the join found that a first-inventory row misdescribed the old code, the row carries the corrected wording. The list records behaviour a person could notice; it is not the specification of current behaviour (see the system specs for that).

## States and proof

| State | Meaning |
|---|---|
| Same | RelayBar does the same thing, in the same place. |
| Different | The thing exists but a person would notice a difference; the last column says what. |
| Missing | The thing no longer exists and no task chose that. |
| Chosen | The thing changed or went because a task decided it; the last column names the task. |
| Unclear | Reading the source does not settle it. |

Proof is `Unproven` unless the state was observed in the installed RelayBar 2.0.0 (41) with real pointer and key events. No row is yet proven by a row of the interface check. A state read only from source, or from code run in a window that is not shown, is `Unproven`. The rows that were observed, all on 2026-12-07:

- The main menu is replaced when the menu bar popover closes while the file window is open, so File, Edit, Media and their shortcuts are lost. Rows that depend on it read `Seen failing 2026-12-07 (menu replaced)`.
- After Remote Files… the window comes to the top but RelayBar does not become the active app. Rows that depend on it read `Seen failing 2026-12-07 (not active)`.
- With the menu intact and RelayBar active, ⌘O reached Open Quickly… (row 3.5).
- With the file window open the main menu reads RelayBar, File, Edit, View, Media, Window. It has no Help menu (row 3.32) and no Services item. View ▸ Enter Full Screen is present (row 3.30).

"Proven" in the counts means a row has an observation; "Unproven" means it has none.

[Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md) changed what closing the file window does: it hides the window and the reader keeps running until RelayBar quits. Rows 1.5, 1.6, 3.7, 8.4, 9.12, 12.3, 12.6, 13.18, 15.6, 19.10 and 20.4 were brought up to date from source on 2026-12-08; 8.4 and 9.12 moved from Different to Same and 20.4 from Same to Chosen. The interface check has rows for them (close during an export and see it finish; close and reopen and see Source still chosen; close, reopen and undo a Trash with ⌘Z; closing the window leaves no Dock icon), which have not been run yet, so the rows stay Unproven.

[Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md) made what loads or changes move instead of cutting ([Motion](motion.md)). Rows 5.2, 7.25, 8.1 and 8.22 became Chosen, and rows 4.22 and 11.15 say what moves now; their proof is unchanged.

[Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md) brought the Remote Files window's behaviours into the file window. Rows 2.7, 3.31, 8.17, 13.6, 13.14, 15.1, 15.6 and 36 rows of area 20 were brought up to date from source on 2026-12-08: the nine Missing rows of area 20 moved to Same or Chosen, as did the Different rows the task's Work items cover, and rows that differ only in the reader's words or keys moved to Chosen with Task 109 as the reason, as its Delivery Boundary says. Rows 20.13, 20.14 and 20.18 stay Different: a click or Return on a host row opens Add Path… on the start page, where the Remote Files window expanded the host. Rows 20.50 (⌘[ from a file back to the list) and 20.51 (← and → also stop at files with no preview) are outside the Work items and stay Different too. The interface check has rows for what can be shown on the check's own folder (Remote Files…'s hint, the Plugins window's minimise button, the folder header's path, a file row's date, size and actions, ⌘↓, ⌘[ and Reveal in Finder after an export) and names the rest, which need a host, as unproven. None has been run, so the rows stay Unproven.

[Task 116](../../task-specs/116-one-viewer-choice-and-notebooks-and-tables-on-the-mac.md) renders notebooks and tables in RelayBar as the mobile app does. Rows 8.32 and 8.33 were added for them, as Chosen; they were read from source and from pictures drawn off screen, not observed in the installed app, so they are Unproven.

[Task 118](../../task-specs/118-a-pdf-opens-in-the-reader.md) gives a PDF its own viewer in RelayBar and the mobile app. Row 8.7 moved from Same to Chosen; it was read from source, tests and pictures drawn off screen, not observed in the installed app, so it is Unproven. The review after the build (recorded in [its verification](../../verification/118-a-pdf-opens-in-the-reader.md)) brought back the details a PDF showed in the separate reader app's column, Type and File size among them, beside its outline; row 8.7's reason names them. Its other fixes add to the PDF's own viewer, which the separate reader app did not have, and change no row.

## Counts

| Area | Rows | Same | Different | Missing | Chosen | Unclear | Proven | Unproven |
|---|---|---|---|---|---|---|---|---|
| 1 App, launch, reopen and quit | 13 | 4 | 2 | 0 | 7 | 0 | 1 | 12 |
| 2 Windows | 10 | 6 | 2 | 0 | 2 | 0 | 1 | 9 |
| 3 Menu bar | 32 | 2 | 29 | 1 | 0 | 0 | 29 | 3 |
| 4 Start page and Open Quickly | 37 | 19 | 1 | 0 | 17 | 0 | 1 | 36 |
| 5 Sidebar and folders | 27 | 22 | 1 | 0 | 4 | 0 | 1 | 26 |
| 6 Contact sheet | 40 | 37 | 3 | 0 | 0 | 0 | 3 | 37 |
| 7 Viewer: images and video | 36 | 29 | 2 | 0 | 5 | 0 | 2 | 34 |
| 8 Documents: Markdown, HTML, JSON, text and others | 33 | 24 | 1 | 0 | 8 | 0 | 1 | 32 |
| 9 Find in a document | 14 | 11 | 3 | 0 | 0 | 0 | 3 | 11 |
| 10 Library search | 19 | 17 | 1 | 0 | 1 | 0 | 1 | 18 |
| 11 Comments | 29 | 20 | 3 | 0 | 6 | 0 | 3 | 26 |
| 12 Selection and file actions | 21 | 16 | 1 | 0 | 4 | 0 | 1 | 20 |
| 13 Remote folders | 22 | 13 | 2 | 0 | 7 | 0 | 2 | 20 |
| 14 Settings | 11 | 2 | 0 | 0 | 9 | 0 | 0 | 11 |
| 15 Plugins | 12 | 9 | 2 | 0 | 1 | 0 | 1 | 11 |
| 16 Drag and drop | 8 | 6 | 0 | 0 | 2 | 0 | 0 | 8 |
| 17 Pointer and trackpad | 14 | 12 | 0 | 0 | 2 | 0 | 0 | 14 |
| 18 Alerts, errors and progress | 19 | 11 | 0 | 0 | 8 | 0 | 0 | 19 |
| 19 Links between the two apps | 11 | 1 | 1 | 0 | 9 | 0 | 1 | 10 |
| 20 The earlier Remote Files window | 68 | 19 | 14 | 0 | 35 | 0 | 4 | 64 |
| Total | 476 | 280 | 68 | 1 | 127 | 0 | 55 | 421 |

## 1. App, launch, reopen and quit

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 1.1 | Launch the reader app; window with start page or last library | One window with a hidden title bar opens; with no library on show it shows the start page, otherwise the last library | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Launch shows the menu bar icon only, with no Dock icon or window; the reader opens from Remote Files… or by opening RelayBar again | Unproven |
| 1.2 | Overlay scroll bars everywhere, WebKit included | Scroll bars in every scroll view of the window are overlay scrollers whatever the system "Show scroll bars" setting; WebKit documents too | Same | The setting is now app-wide, so it also covers the popover | Unproven |
| 1.3 | Remote session storage starts; reader connects to the broker by itself | Remote session storage starts; the reader connects to RelayBar's broker automatically | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Remote locations load when the window opens; there is no connection to wait for or lose | Unproven |
| 1.4 | Dock click while the window is visible: Open Quickly over it | The Open Quickly palette appears over the library (start page field takes focus when no library is open) | Same | The window is also ordered front and restored if minimised; the Dock icon exists only while the window is open | Unproven |
| 1.5 | Dock click after the library window was closed: window returns, Open Quickly shown | The library window opens again and Open Quickly is presented | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No Dock icon after closing; opening RelayBar again opens the start page, not the palette. Since [Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md) the folder that was on show is kept behind the start page, listed first, and opening it returns to it as it was left | Unproven |
| 1.6 | Close the last window; app and Dock icon stay | The app keeps running (no terminate-after-last-window handler); Dock icon remains | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The Dock icon goes. Since [Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md) the reader keeps running with everything it had, as the earlier app did: a running export, upload, scan or remote delete finishes and its notice waits for the window; video and sound pause | Unproven |
| 1.7 | Quit (⌘Q): deferred, 10 s deadline | Quit is deferred: work is cancelled, the store shuts down and the workspace is blanked, then the app ends; a 10 s deadline forces the end | Different | Quit key lost after the popover closes; a "Quit RelayBar?" question when a tunnel runs; leaving can take up to 30 s, not 10 s | Seen failing 2026-12-07 (menu replaced) |
| 1.8 | Session storage cleared at terminate | Remote session storage is cleared | Same | — | Unproven |
| 1.9 | Open the reader’s URL that asks for its start page | The start page is shown (library closed to the start page) | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The URL does nothing; Remote Files… in the popover is the only way (19.3) | Unproven |
| 1.10 | Other reader URL: handoff from RelayBar | The handoff is validated and the named remote folder/file opens | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md), [Task 100](../../task-specs/100-one-file-window.md): No handoff exists; the folder opens inside the reader | Unproven |
| 1.11 | App becomes active: source availability re-checked | A library on a disconnected drive turns into the "unavailable" message; recent folders are re-checked; the start page re-checks that RelayBar is installed | Same | A window shown from the popover may not activate the app, so no re-check happens then | Unproven |
| 1.12 | Launch: last library, view mode, folder and selection restored | Library state restored: the last open library, its view mode, folder and selection, the folder outline visibility | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Opens on the start page, never on the last folder by itself; the last library is listed first and ↩ goes back to it | Unproven |
| 1.13 | Debug only: Verification menu | Opens the fixture library, switches appearance, or resizes the key window to 960×640 or 1280×800 | Different | Debug builds only; "Open Remote Verification Library" is gone; nothing in the release app | Unproven |

## 2. Windows

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 2.1 | Open the main window: 960×640 minimum, 1280×800 default, hidden title bar, lights centred | Window with a hidden title bar, minimum 960×640, default 1280×800; traffic lights centred in the 52-point top row | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The title reads RelayBar; the window position is remembered under a new name, so the first window uses the default size | Unproven |
| 2.2 | Drag an empty top-row area to move the window | The window moves | Same | — | Unproven |
| 2.3 | Double-click an empty top-row area: system title-bar setting | Does what the system's title-bar double-click setting says: Zoom (default), Minimize, or nothing | Same | — | Unproven |
| 2.4 | Drag the divider; width remembered | Library column resizes between 200 and 420 points (default 260); reader keeps at least 480; width is remembered; resize cursor over a 9-point handle | Chosen | [Task 106](../../task-specs/archive/106-remove-migration.md): A width saved by the separate reader app is not read; the first window uses 260 | Unproven |
| 2.5 | Hide/show the library column; controls move | Library column collapses; the window controls move to the start of the reader top row with the sidebar button and Files/Icons switch; in full screen only the two controls | Same | — | Unproven |
| 2.6 | Full screen; leaving it ends the full-screen viewer | Window goes full screen; leading controls adapt; leaving full screen by any means ends the full-screen viewer state | Same | — | Unproven |
| 2.7 | Plugins window: 900×540 minimum, 1180×720 default, from the app menu ▸ Plugins… | Separate window, minimum 900×540, default 1180×720, shows the plugin composer (area 15) | Different | With the reader closed ⌘W may not close it; reached with the reader closed only through Settings | Unproven |
| 2.8 | Settings window: 420×550 grouped form, from the app menu ▸ Settings… (⌘,) | Grouped form 420×550 (area 14) | Different | A taller single page (Launch at Login, updates, SSH retries, Plugins, About) titled "RelayBar Settings"; from the popover gear the app does not become active; ⌘, lost after the popover closes | Seen failing 2026-12-07 (menu replaced; not active) |
| 2.9 | While the app is closing the workspace is blank | The workspace content is removed from the window (blank) until terminate | Same | — | Unproven |
| 2.10 | Panel colour for the library column, paper for the reader | Library column on the panel colour, reader on the paper colour; follows light and dark appearance | Same | — | Unproven |

## 3. Menu bar

The reader’s menus existed whenever its window was open. In RelayBar they exist only while the reader window is open; with the window closed there is no reader menu, which [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md) chose and is not repeated per row.

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 3.1 | App menu ▸ About | Standard About panel | Different | Item and key are lost once the popover has closed with the window open; label reads "About RelayBar" | Seen failing 2026-12-07 (menu replaced) |
| 3.2 | App menu ▸ Settings… (⌘,) | Settings window opens (area 14) | Different | Item and key are lost once the popover has closed with the window open; opens "RelayBar Settings" (see 2.8) | Seen failing 2026-12-07 (menu replaced) |
| 3.3 | App menu ▸ Plugins… (after Settings…, no key) | Plugins window opens | Different | Item and key are lost once the popover has closed with the window open; with the reader closed Plugins is reached from Settings | Seen failing 2026-12-07 (menu replaced) |
| 3.4 | App menu ▸ Quit (⌘Q), deferred quit | Deferred quit (1.7) | Different | Item and key are lost once the popover has closed with the window open; a "Quit RelayBar?" question appears when a tunnel runs | Seen failing 2026-12-07 (menu replaced) |
| 3.5 | File ▸ Open Quickly… (⌘O): window forward, reopen if closed, palette or start field | Brings the main window forward (reopening it if closed) and presents Open Quickly: the palette over a library, or focuses the start page field when no library is open | Different | Item and key are lost once the popover has closed with the window open; whether it restores a minimised window is not known | Seen failing 2026-12-07 (menu replaced); with the menu intact and RelayBar active, ⌘O reached Open Quickly… (2026-12-07) |
| 3.6 | File ▸ Open Folder… (⇧⌘O) | Hides the palette and shows the system folder chooser (NSOpenPanel); the chosen folder opens as a library | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced); check rows passed in five stages and at once as the window opened, on a build of `fix/interface-check-finishes` (2026-12-08, not installed); the item is now offered before the library has started |
| 3.7 | File ▸ Close (⌘W) closes the key window | Closes the key window | Different | Item and key are lost once the popover has closed with the window open; ⌘W on the reader window also removes the Dock icon; the reader keeps running ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md)) | Seen failing 2026-12-07 (menu replaced) |
| 3.8 | Edit ▸ Undo {action} (⌘Z) | Undoes the last Move to Trash or other undoable file action; the title names it, for example "Undo Move to Trash" | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.9 | Edit ▸ Undo Typing (⌘Z) in the comment editor | Sends undo: to the comment editor | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.10 | Edit ▸ Redo Typing (⇧⌘Z), only while the comment editor has focus | Sends redo: to the comment editor | Different | Item and key are lost once the popover has closed with the window open; the hidden item may not fire on the first press | Unproven (menu seen replaced 2026-12-07; this key not pressed) |
| 3.11 | Edit ▸ Cut / Copy / Paste / Select All | Standard text actions in the focused text field or web view | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.12 | Edit ▸ Add Comment (⌥⌘M), only with Comments on | Begins adding a comment on the selected text/line of the displayed document (area 11) | Different | Item and key are lost once the popover has closed with the window open; the separator above hides only when the Edit menu opens | Seen failing 2026-12-07 (menu replaced) |
| 3.13 | Edit ▸ Find… (⌘F) | Opens the in-document find bar when a searchable document is on show, otherwise focuses the library search field | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.14 | Edit ▸ Find Next (⌘G) | Moves to the next match in the document | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.15 | Edit ▸ Find Previous (⇧⌘G) | Moves to the previous match | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.16 | Edit ▸ Search Library… (⇧⌘F) | Shows and focuses the library search field, showing the library column if it is hidden | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.17 | Edit has no system Find submenu, Spelling, Substitutions, Transformations or Speech | The system text-editing group is replaced by the four Find items | Same | — | Unproven |
| 3.18 | Media ▸ Previous File (← in viewer) | Shows the previous file in the list | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.19 | Media ▸ Next File (→ in viewer) | Shows the next file | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.20 | Media ▸ Pin and Next (F) / Unpin and Next (F) | Pins (or unpins) the selected file(s) and moves to the next; title flips to Unpin when every action file is pinned | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.21 | Media ▸ Contact Sheet (G in viewer) | Toggles between Files (one file) and Icons (contact sheet) | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.22 | Media ▸ Open Viewer (Return) | Opens the selected item in Files mode (from Icons) | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.23 | Media ▸ Full Screen Viewer (⌃⌘F) | Toggles the full-screen viewer: window full screen with focus mode (library column and details hidden) | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.24 | Media ▸ Play / Pause (Space in viewer) | Plays or pauses the video on show; title follows playback state | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.25 | Media ▸ Archive / Restore Selected Assets | Moves the action files (and companions) to Archive, or restores them when Archive is on show | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.26 | Media ▸ "{Move to Trash/Delete} N Assets" | Deletes the action files; the title carries the count | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.27 | Media ▸ Export Exact Copy… (⇧⌘E) | Exports byte-exact copies of the action files to a chosen folder | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.28 | View ▸ Parent Folder (⌘↑), remote library only | Opens the parent of the remote library root | Different | Item and key are lost once the popover has closed with the window open; the key may stay hidden after moving from a local to a remote folder | Unproven (menu seen replaced 2026-12-07; this key not pressed) |
| 3.29 | View ▸ Refresh Folder (⌘R) | Re-reads the folder on show (local rescan or remote relist) | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.30 | View ▸ Enter Full Screen (system item) | Standard full screen of the window | Same | — | Seen in the menu 2026-12-07; not pressed |
| 3.31 | Window ▸ Minimize, Zoom, window list, Bring All to Front | Standard window menu | Different | Item and key are lost once the popover has closed with the window open | Seen failing 2026-12-07 (menu replaced) |
| 3.32 | Help menu with search field | Standard Help menu (no help book) | Missing | No Help menu and no menu search field | Seen missing 2026-12-07 |

## 4. Start page and Open Quickly

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 4.1 | Start page when no library is on show: field focused, sections, action row | Start page: 600-point column with the field "Open a file or folder" (focused on appear), sections Recent Folders and Recent Hosts, and the action row | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The field leads at the top of the column; sections Recent Files, Recent Folders and Recent Hosts scroll under it; Add Path…, Open Folder… and the hints are in a bar at the bottom of the window. Every window opening starts on this page | Unproven |
| 4.2 | Title "Remote Files" when remote folders on and RelayBar installed | Large title "Remote Files" above the field | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): The title is gone; the field leads | Unproven |
| 4.3 | Empty field: four recent folders with two files each, six hosts | Up to 4 recent folders (local first, then catalog locations), each with up to 2 last-read files; then up to 6 hosts | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): Recent Files is its own section (two files from each folder, up to eight); folders on this Mac and on hosts are one list, newest first, with both kinds among the first four; hosts show their count of recent paths | Unproven |
| 4.4 | "Show All Recent Folders…" / "Show Less" | Expands to every recent folder / collapses back to four | Same | — | Unproven |
| 4.5 | Typing filters rows; "No matches"; "Open a folder to find files in every folder." | Rows filter over remembered files, folder names and host names; a non-matching folder stays as heading of matching files; "No matches"; hint "Open a folder to find files in every folder." | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): No file is listed under a folder heading; each section is best match first, and letters-in-order matches are listed only while fewer than five names contain the text | Unproven |
| 4.6 | Matched letters emphasised | The typed letters are drawn strongly emphasised in the title and detail | Same | — | Unproven |
| 4.7 | ↑ ↓ moves the selection | Moves the selection (accent-filled row) among enabled rows; the list scrolls to it | Same | — | Unproven |
| 4.8 | Return opens the selected row | Recent folder opens as a library; recent file opens its folder and shows the file; host row opens Add Path with that host chosen; toggle row expands or collapses | Same | — | Unproven |
| 4.9 | Escape clears the field | Clears the field | Same | — | Unproven |
| 4.10 | Click a row | Same as Return on that row | Same | — | Unproven |
| 4.11 | Initial selection: first file row | First file row is selected, else the first row; reset whenever the text or the recents change | Same | — | Unproven |
| 4.12 | Unavailable recent folder: "Unavailable · locate folder" | Row shows a question-mark folder icon and "Unavailable · locate folder"; opening it shows the unavailable message with Locate Folder… | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): The row is also dimmed and listed after the available folders | Unproven |
| 4.13 | Right-click recent folder ▸ Remove from Recents | Removes it from the recent list | Same | More items on remote rows | Unproven |
| 4.14 | Local recent rows disabled when no local folder can be opened | Recent folder and local recent file rows are dimmed and inert | Same | — | Unproven |
| 4.15 | Remote rows inert during a file operation | Remote rows are inert during a file operation | Same | — | Unproven |
| 4.16 | Status lines: "Loading remote locations…", error with Retry, "RelayBar isn't installed." | "Loading remote locations…", or the catalog error with a Retry button, and "RelayBar isn’t installed." | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The "isn’t installed" line cannot appear | Unproven |
| 4.17 | "Add Path…" button, disabled when no hosts | Opens the Add Remote Path sheet (4.34) with the first host | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Add Path… works with no host saved; Add Host… in its sheet adds the first | Unproven |
| 4.18 | "Open Folder…" button | System folder chooser; chosen folder opens as a library | Same | — | Unproven |
| 4.19 | "Browse in RelayBar…" link button | Asks RelayBar to show its remote browsing (area 19) | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The button is gone; the browsing it led to is the reader itself | Unproven |
| 4.20 | Hints "↑ ↓ Navigate" and "↩ Open" | Text "↑ ↓ Navigate" and "↩ Open" at the trailing end of the action row | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): The hints are at the trailing end of the bar at the bottom of the window, which does not move with the list | Unproven |
| 4.21 | Remote catalog loads when remote shown; RelayBar-installed check on activation | Remote catalog locations are (re)loaded when remote becomes shown; RelayBar-installed check repeats on app activation | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The catalog loads as before; there is no installed check | Unproven |
| 4.22 | Open Quickly palette: ⌘O, Dock click, the root row's Open… | Dimmed backdrop and a 560-point panel: focused field "Open a file or folder", rows by section, footer "↑ ↓ Navigate  ↩ Open  esc Close" | Different | ⌘O is lost after the popover closes with the window open; Dock click and the root row work as before Since [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md) the backdrop fades in and the panel fades in rising 6 points. | Seen failing 2026-12-07 (menu replaced) |
| 4.23 | Empty field: Recent files, Folders, Actions "Choose Folder…" and "Browse in RelayBar…" | Sections: Recent files (up to 10 in this library), Folders (recent local folders and remote locations), Actions "Choose Folder…" and "Browse in RelayBar…" | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): One action fewer in the palette | Unproven |
| 4.24 | Typing: Files, Folders, Libraries (≤50 each), ranking | Files (≤50), Folders (≤50, including the host index), Libraries (≤50); ranked by match tier, recency, name, date; "No matches" when none | Chosen | [Task 111](../../task-specs/111-the-start-page-leads-with-the-field.md): Letters-in-order matches are listed only while fewer than five names contain the text; libraries in the start page's order within a tier | Unproven |
| 4.25 | ↑ ↓, Return (waits for results), Escape | Moves the selection; Return opens the selected row (the first result once it arrives, if the typed text is not applied yet); Escape closes and returns focus | Same | — | Unproven |
| 4.26 | Click a palette row | File shows and clears library search; folder is selected; recent or remote location opens that library; Choose Folder… opens the chooser; Browse in RelayBar… opens RelayBar | Same | — | Unproven |
| 4.27 | Click the dimmed backdrop closes the palette | Closes the palette | Same | — | Unproven |
| 4.28 | Escape anywhere closes the palette | Closes the palette | Same | — | Unproven |
| 4.29 | Palette rows disabled: Browse inert unless RelayBar installed | "Browse in RelayBar…" inert unless RelayBar is installed and remote folders are on; recent folders and "Choose Folder…" inert when a local folder cannot be opened | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Only the removed row’s rule is gone | Unproven |
| 4.30 | Palette right-click recent ▸ Remove from Recents | Removes the recent | Same | More items on remote rows | Unproven |
| 4.31 | Palette status lines incl. "Update RelayBar to find files in every folder", "RelayBar isn't installed." | "Update RelayBar to find files in every folder", "Indexing host…", "Indexing… N files", notices, "Loading remote locations…", catalog error with Retry, "RelayBar isn’t installed." | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Two of the lines can no longer appear; the rest are the same | Unproven |
| 4.32 | Host name index fetched and refreshed every 5 minutes | For a remote library with the names capability the host's file names are fetched and refreshed every 5 minutes while the palette is open | Same | Same on a host with Python 3 | Unproven |
| 4.33 | Palette recomputes while the tree, scan or recents change | When the tree, scan, recents or remote locations change, rows are recomputed (every 150 ms while changing) | Same | — | Unproven |
| 4.34 | Add Remote Path sheet: note, host picker, path field with placeholder and hint, Cancel and Open | Title "Add Remote Path", note, Host picker, focused "Remote path" field (placeholder "/srv/app/output") with hint "Enter an absolute path beginning with /", Cancel and Open | Chosen | [Task 105](../../task-specs/105-choose-a-host-folder-by-browsing.md), [Task 100](../../task-specs/100-one-file-window.md): A different sheet: choose a folder from a list or type a path; the old note text is gone | Unproven |
| 4.35 | Open / Return opens that host's typed path | Closes the sheet and opens that host's path as a remote library | Chosen | [Task 105](../../task-specs/105-choose-a-host-folder-by-browsing.md): Typing a partial name and pressing ↩ opens the best-matching listed folder, not the literal text | Unproven |
| 4.36 | Cancel / Escape closes the sheet | Closes the sheet | Same | — | Unproven |
| 4.37 | Host picker; first host is chosen if the chosen one disappears | Chooses the host; if the chosen host disappears from the list the first host is chosen | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Same picker; with no host a text replaces the disabled picker | Unproven |

## 5. Sidebar and folders

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 5.1 | Look at the library column's top row | Room for the traffic lights, the Files/Icons switch, then the sidebar button at the trailing end; draggable empty area | Same | — | Unproven |
| 5.2 | Click the sidebar button (tooltip Hide/Show folders) | Hides or shows the library column; the state is remembered | Chosen | [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md): the column slides in or out over 0.24 s, at once with Reduce Motion. The divider width saved by the separate reader app is not read (2.4) | Unproven |
| 5.3 | Click "Files" in the switch | Switches to Files mode (one file in the reader) | Same | — | Unproven |
| 5.4 | Click "Icons" in the switch | Switches to Icons mode (contact sheet) | Same | — | Unproven |
| 5.5 | Narrow the column | Segment labels drop to icons only before the switch would truncate | Same | — | Unproven |
| 5.6 | Read the file tree | One outline of folders and files; root row semibold; kind icon per file; 26-point rows; accent rounded selection with white text even without focus; overlay scroller | Same | A remote delete waiting for its 5 s leaves the tree at once (5.11) | Unproven |
| 5.7 | Click a file row | Shows that file in Files mode | Same | — | Unproven |
| 5.8 | Click a folder row | Selects the folder: Icons mode shows that folder's files; Files mode shows the folder's files list (selection marks the folder) | Same | — | Unproven |
| 5.9 | Arrow keys in the tree | Native outline navigation: Up/Down move the selection (which opens each file/folder), Left/Right collapse/expand | Same | Keys reach the tree only once the app is active (7.12) | Unproven |
| 5.10 | Expand or collapse a folder | Folder rows load on expansion (remote folders list on demand); expansion remembered per library | Same | — | Unproven |
| 5.11 | Press Delete or ⌘Delete on a file row | Deletes that file (same as Move to Trash / Delete) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Remote: the row leaves the tree, the notice reads "Deleting {name}…" with Undo, and the host is asked after 5 s; local: same | Unproven |
| 5.12 | See the "N hidden items" row and click Show | Reveals the hidden (dot/skipped) items in that folder | Same | — | Unproven |
| 5.13 | Space, Return or keypad Enter on that row | Same as clicking Show | Same | — | Unproven |
| 5.14 | Click the root row's ellipsis (tooltip "Open, Refresh") | Menu: "Open…" (⌘O) → Open Quickly; "Parent Folder" (⌘↑, remote only, disabled at "/" or during a file operation); "Refresh" (⌘R, disabled when it cannot refresh) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Two more items in the menu of a remote folder; the tooltip does not mention them | Unproven |
| 5.15 | Watch the root row spinner during a scan | Small spinner beside the root row's actions while the library or its subfolders are scanning | Same | — | Unproven |
| 5.16 | See an amber pin on a pinned file's row | A small amber pin glyph at the row's trailing end | Same | — | Unproven |
| 5.17 | See the changed dot | 6-point accent dot at the row's trailing end (accessibility "Changed since last opened"); cleared when the file is displayed | Same | — | Unproven |
| 5.18 | See a folder with a read error | Row icon becomes an exclamation circle (described "Retry"); tooltip is the error; selecting it retries the listing | Same | — | Unproven |
| 5.19 | Hover a tree row | Tooltip with the row's path, plus the companion description (for example sidecar files paired with an image) | Same | — | Unproven |
| 5.20 | Move through files; the tree follows | Files mode marks the file on show; Icons mode or a folder selection marks the folder; the row is scrolled into view; Archive shows no selection | Same | — | Unproven |
| 5.21 | Type in the Search field above the tree | Typing replaces the tree with library search results (area 10) | Same | — | Unproven |
| 5.22 | Open the footer kind filter menu | Menu with a Kind picker, toggles "Hide Pinned Items" (disabled in Archive) and "Show Sidecar Files", and "Clear Filters"; the label turns ink while filters are on | Same | — | Unproven |
| 5.23 | Click Refresh in the footer, or press ⌘R | Re-reads the folder | Different | The button works; ⌘R is lost after the popover closes with the window open, and the tooltip still promises it | Seen failing 2026-12-07 (menu replaced) |
| 5.24 | Click the pin button in the footer | Toggles the pinned-only filter; amber and filled when on | Same | — | Unproven |
| 5.25 | Click the Archive button in the footer | Shows the library's Archive (archived items) or leaves it | Chosen | [Task 100](../../task-specs/100-one-file-window.md): On a host that cannot archive the button is greyed instead of doing nothing; local folders: same | Unproven |
| 5.26 | Look at the column with no library | Only the top row; the rest is empty panel | Same | — | Unproven |
| 5.27 | Sidecar files folded into their owner by default | Companion/sidecar files are folded into their owner unless "Show Sidecar Files" is on | Same | — | Unproven |

## 6. Contact sheet

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 6.1 | Enter Icons mode (switch, G, Media ▸ Contact Sheet) | Top row and a grid: subfolder tiles first, then files as thumbnails (images, video) or drawn pages (documents) with a kind chip; name under each tile | Different | The switch and G work; Media ▸ Contact Sheet is missing from the menu bar after the popover closes with the window open | Seen failing 2026-12-07 (menu replaced) |
| 6.2 | Read the title in the Icons row | "Search Results" while a search is typed, else the shown folder's name | Same | — | Unproven |
| 6.3 | Read the item count | "N items" (files + folder tiles); "N of M items" with filters; "N result(s)" / "N of M results" while searching | Same | — | Unproven |
| 6.4 | Click a kind chip | Sets the kind filter (same as the footer menu); the selected chip is filled ink; empty kinds are hidden except All and the selected one | Same | — | Unproven |
| 6.5 | Tick "Subfolders" | Includes files of all subfolders in the grid (recursive scan) or not | Same | — | Unproven |
| 6.6 | Click "Stop" beside the spinner | Stops the subfolder scan | Same | — | Unproven |
| 6.7 | Press Escape during a scan | Stops the scan | Same | — | Unproven |
| 6.8 | Click the exclamation button after an incomplete scan | Popover with the scan issue text (selectable) and a "Retry" button that refreshes | Same | — | Unproven |
| 6.9 | Click Select / Done | Enters or leaves Select mode: tiles show checkboxes; clicks then preview without replacing the selection | Same | — | Unproven |
| 6.10 | Drag the thumbnail size slider | Resizes tiles in 10-point steps within the allowed range; remembered; the top visible tile stays in view | Same | — | Unproven |
| 6.11 | See selection count and file actions | Selection count label and the File actions (pin, archive, trash, More) appear when there are action files | Same | — | Unproven |
| 6.12 | Click a file tile | Selects only that tile and makes it the file on show (accent pill behind its name) | Same | — | Unproven |
| 6.13 | Shift-click a tile | Extends a range selection from the anchor | Same | — | Unproven |
| 6.14 | ⌘-click a tile | Toggles that tile in the selection | Same | — | Unproven |
| 6.15 | Shift-⌘-click | Adds the range to the existing selection | Same | — | Unproven |
| 6.16 | Double-click a file tile | Opens it in Files mode; a multiple selection clicked on one of its members is kept | Same | — | Unproven |
| 6.17 | Click a folder tile | Focuses the tile (not selected) | Same | — | Unproven |
| 6.18 | Double-click a folder tile | Opens that folder (grid shows its contents; tree selects it) | Same | — | Unproven |
| 6.19 | Drag in empty grid space | Native rubber-band (marquee) selection of tiles | Same | — | Unproven |
| 6.20 | Click empty grid space | Deselects (native behaviour) | Same | — | Unproven |
| 6.21 | Arrow keys in the grid | Move the focused tile left/right/up/down by one or a row; the tile becomes the selection (in Select mode, preview only) | Same | Keys reach the grid only once the app is active (7.12) | Unproven |
| 6.22 | Shift-arrow | Extends the range selection | Same | — | Unproven |
| 6.23 | ⌘⇧-arrow | Toggles/adds range to the selection | Same | — | Unproven |
| 6.24 | Home, End, Page Up, Page Down | First tile / last tile / one screen up / one screen down | Same | — | Unproven |
| 6.25 | Return in the grid | Opens the focused file in Files mode, or opens the focused folder tile | Same | — | Unproven |
| 6.26 | G in the grid | Opens the focused file in Files mode (no action on a folder tile) | Same | — | Unproven |
| 6.27 | F in the grid | Pins/unpins the selection and moves on | Same | — | Unproven |
| 6.28 | ⌘A in the grid | Selects every file tile (not folders) | Different | Selects the same tiles; the file on show may jump to the first one | Seen failing 2026-12-07 (menu replaced) |
| 6.29 | ⇧⌘A in the grid | Clears the selection | Same | — | Unproven |
| 6.30 | Escape in the grid | Stops a running subfolder scan, leaves the full-screen viewer, ends focus mode, goes to Icons (it does not leave Select mode or clear search) | Same | — | Unproven |
| 6.31 | Space in the grid | Does nothing (no Quick Look) unless Select mode handles it through the window shortcut (toggles the current tile) | Same | — | Unproven |
| 6.32 | Click a tile's checkbox | Toggles that file in the selection | Same | — | Unproven |
| 6.33 | Read the tile badges | Amber pin when pinned; accent dot when changed since last opened; video duration chip; document kind chip; "{ }" chip for sidecars; "Companion"; placeholder glyph | Same | A host without Python 3 shows plain file glyphs | Unproven |
| 6.34 | Hover a tile | Tooltip listing the exported member paths and the companion description; folder tiles show their path | Same | — | Unproven |
| 6.35 | Use the hidden-items bar under the grid | Reveals hidden items in the folder | Same | — | Unproven |
| 6.36 | Scroll, leave, return | Remembered per folder/scope and restored on return; top tile kept in view when items change | Same | — | Unproven |
| 6.37 | Switch to Icons; press arrows without clicking | The arrow keys move the grid selection at once, unless a text control (search, find, comment) is being edited | Different | Arrow keys do nothing until the person clicks the window once (the app is not active) | Seen failing 2026-12-07 (not active) |
| 6.38 | See the empty-grid messages | Messages: "No files in this folder", "Archive is empty", "No matching files" + Show all files, "No results"/"Searching…" + Clear Search, "Scanning…", "Reading folder…", "Folder unavailable" + Retry | Same | — | Unproven |
| 6.39 | Use the grid during a file operation | Mouse and keys do nothing in the grid | Same | — | Unproven |
| 6.40 | Switch appearance; grid background changes | The grid background follows the paper colour of the active palette | Same | — | Unproven |

## 7. Viewer: images and video

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 7.1 | Show an image in Files mode | Top row: name (tooltip library / path), kind chip, Previous, "N of M", Next, file actions; below, the image fitted to the column and centred with the details rail | Same | — | Unproven |
| 7.2 | Which image formats show | JPEG, PNG always; BMP, GIF, HEIC, HEIF, TIFF, WebP when the "More Image Formats" plugin is on | Same | — | Unproven |
| 7.3 | Open a video | MP4, MOV, M4V play in the native AVKit player with floating controls, sized to the video's shape; no full-screen toggle in the player | Same | — | Unproven |
| 7.4 | Space on a video | Plays/pauses the video | Same | Keys reach the viewer only once the app is active (7.12) | Unproven |
| 7.5 | ← / → | Previous / next file in the list | Same | Keys reach the viewer only once the app is active (7.12) | Unproven |
| 7.6 | F anywhere not typing | Pin/unpin the action files and move to next | Same | — | Unproven |
| 7.7 | G with the viewer focused | Toggles to Icons mode | Same | — | Unproven |
| 7.8 | Escape with the viewer focused | Stops a running scan, leaves the full-screen viewer, ends focus mode, goes to Icons (it does not leave Select mode or clear search) | Same | — | Unproven |
| 7.9 | Delete or ⌘Delete (not typing) | Deletes the action files (Move to Trash locally; Delete on a remote library) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Remote: the file leaves the list, the notice reads "Deleting {name}…" with Undo, and the host acts after 5 s; local: same | Unproven |
| 7.10 | Space in Select mode | Toggles the file on show in the selection | Same | — | Unproven |
| 7.11 | Click the image | Gives the viewer the keyboard focus (video: AVKit keeps its controls) | Same | — | Unproven |
| 7.12 | Choose a file; the viewer takes the keyboard | The viewer takes ←/→, F, G and Space, unless the tree, the search results list or a text control has the keyboard | Different | After Remote Files…, ←/→, F, G and Space do nothing until one click in the window (the app is not active) | Seen failing 2026-12-07 (not active) |
| 7.13 | Hover or click Previous | Previous file | Same | — | Unproven |
| 7.14 | Hover or click Next | Next file | Same | — | Unproven |
| 7.15 | Read "N of M" | A position label "N of M" ("– of M" when the file on show is not in the list), in Files mode | Same | — | Unproven |
| 7.16 | Read the details rail | Generation and Embedded sections with copy buttons; Capture or Video values; Sidecar rows; a muted summary line; collapsed "File details" and "All metadata (N)" | Same | — | Unproven |
| 7.17 | Click the Generation copy button | Puts "Prompt: …", "Negative prompt: …" and "label: value" lines on the clipboard | Same | — | Unproven |
| 7.18 | Click a Sidecar row | Opens the companion file in Files mode (turns Show Sidecar Files on) | Same | — | Unproven |
| 7.19 | Expand "File details" / "All metadata" | Expand/collapse the value grids | Same | — | Unproven |
| 7.20 | Select text in the rail | Values, prompts and the summary are selectable for copying | Same | — | Unproven |
| 7.21 | More ▸ Hide / Show Details | Hides or shows the rail (for Markdown hides the outline) | Same | — | Unproven |
| 7.22 | More ▸ Original | Downloads and shows the full-resolution original instead of the preview | Same | — | Unproven |
| 7.23 | More ▸ Full Screen | Toggles the full-screen viewer (focus mode) | Same | — | Unproven |
| 7.24 | More ▸ Open in Default App | Opens the file in its default macOS app (local) | Same | — | Unproven |
| 7.25 | Wait for an image to load | Small spinner with the transfer message (remote) until the image arrives | Chosen | [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md): the image before stays on show until the next is decoded, then the new one fades in over it and the stage changes size with it; the spinner shows only if the image takes longer than 0.3 s | Unproven |
| 7.26 | An image fails | "Can’t display this image" with the reason; "Reveal in Finder" (local) or "Retry" (remote: reconnects and reloads) | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md), [Task 100](../../task-specs/100-one-file-window.md): Different wording in the over-limit message; no new button on an image | Unproven |
| 7.27 | The image preview closes (plugin off, connection lost) | Image is replaced by the failure message ("Preview disabled." or the link message) | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): New wording on a lost connection | Unproven |
| 7.28 | The selected file is gone | "File missing" with "Retry" (refresh) | Same | — | Unproven |
| 7.29 | Video preview off | "Video preview disabled" / "Enable video in Settings." | Same | — | Unproven |
| 7.30 | A video fails | "Video unavailable" with failure; "Reveal in Finder" (local) or "Retry" (remote, downloads the original) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): One extra button on an over-limit remote video | Unproven |
| 7.31 | Remote video before download | Poster image with "Play original" button (tooltip "Download original for playback") | Same | — | Unproven |
| 7.32 | Wait for a video | Spinner with transfer message or "Loading video…" | Same | — | Unproven |
| 7.33 | Change a video setting | Playback is prepared again when its settings change | Same | — | Unproven |
| 7.34 | Full-screen viewer (⌃⌘F, green button, Escape) | Window enters full screen with library column and rail hidden; ends when the window leaves full screen by any means, closes, or has not entered within three seconds | Different | ⌃⌘F is lost after the popover closes with the window open; More ▸ Full Screen and Escape still work | Seen failing 2026-12-07 (menu replaced); ⌃⌘F entered full screen and the window left it in five stages of the check on a build of `fix/interface-check-finishes` (2026-12-08, not installed) |
| 7.35 | Changed marker cleared on display | Displaying a file in Files mode records it as opened | Same | — | Unproven |
| 7.36 | Video poster tiles | Grid tiles of videos show a poster and duration chip (remote posters need ffmpeg on the host) | Same | — | Unproven |

## 8. Documents: Markdown, HTML, JSON, text and others

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 8.1 | Show a document; spinner "Loading document" until the page commits | One web view in the reader column; the previous page is hidden and a centred spinner ("Loading document") shows until the new page commits | Chosen | [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md): the page before stays on show, as a picture, until the next has been drawn, then the new page fades in over it; only after 0.3 s does the page before fade out and the spinner fade in, so a quick load shows no spinner | Unproven |
| 8.2 | Markdown rendered (GFM, code, math, tables, 680 pt column, heading ids) | Shared Markdown renderer: GFM, Obsidian compatibility, code highlighting, math, tables; on paper in a 680-point column; headings get ids | Same | — | Unproven |
| 8.3 | Code block "Copy" link | Copies the block's text to the clipboard; link shows a done state for 1.2 s | Same | — | Unproven |
| 8.4 | Rendered/Source switch; "choice holds for the app's life" | Source shows the Markdown or HTML file's own text monospaced and wrapped on the paper; the choice holds for the app's life | Same | — | Unproven |
| 8.5 | HTML rendered on a white card with scripts and styles, strict CSP | The page runs its own scripts and styles inside a white card with rounded top corners, from a per-library scheme with a strict content security policy | Same | — | Unproven |
| 8.6 | JSON, JSONL, CSV, TSV, code, text as plain `<pre>` | Shown as plain text in a `<pre>` on the paper | Chosen | [Task 100](../../task-specs/100-one-file-window.md): A .json shows re-indented, keys sorted and coloured; over 2 MiB or invalid it shows as its own text; Find and comments act on the pretty text (11.28) | Unproven |
| 8.7 | Unknown or binary file: "No text preview." (PDF included) | Listed with a doc icon; preview tries text; binary or non-UTF-8 gives "No text preview." in the error row | Chosen | [Task 118](../../task-specs/118-a-pdf-opens-in-the-reader.md): a PDF has its own viewer (pages, find, outline with its details, Type and File size among them, as the file had before, the "PDF" chip and per-kind switch); with PDF off in Settings it shows "No text preview." as before; other unknown or binary files are unchanged | Unproven |
| 8.8 | Document over 10 MiB or the limit: error, no page | Error "Document exceeds 10 MiB." / limit error; no page | Chosen | [Task 100](../../task-specs/100-one-file-window.md): A remote document over the limit has an extra button; local files: no change | Unproven |
| 8.9 | Empty file: "File is empty. Retry after saving." | Error "File is empty. Retry after saving." | Same | — | Unproven |
| 8.10 | Error row: message, Retry, Open in Default App | Retry reloads (local) or shows again (remote); Open in Default App opens externally (disabled when not possible) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): An extra button for over-limit remote files only | Unproven |
| 8.11 | Missing document: "File missing." | "File missing." in the error row | Same | — | Unproven |
| 8.12 | Web process crash: "Preview stopped. Retry." | "Preview stopped. Retry." | Same | — | Unproven |
| 8.13 | Blocked resource messages | "Some page content is unavailable." or "Some resources could not be loaded." | Same | — | Unproven |
| 8.14 | Preview disabled for the kind | "Preview is disabled. Enable it in Settings." | Same | — | Unproven |
| 8.15 | Click a link to another file of the library | Opens that document in the reader (tree reveals it); media targets are shown by the app | Same | — | Unproven |
| 8.16 | http, https, mailto links open outside | Opens in the default browser/mail app | Same | — | Unproven |
| 8.17 | Other link schemes do nothing | Nothing happens | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): A link the reader will not open shows a short notice saying so (decided by the owner) | Unproven |
| 8.18 | Backspace/swipe back ignored | Ignored (WebKit back-forward navigation disabled) | Same | — | Unproven |
| 8.19 | More ▸ Back / Forward | Moves through the documents shown (up to 256), restoring each one's scroll position | Same | — | Unproven |
| 8.20 | Document refreshes on change; remote polled every 3 s while the app is active | Local: reloads on folder change keeping scroll; remote: polled every 3 s while the app is active | Different | A remote document is not re-rendered while the app is not active; a click in the window activates it; local documents are unaffected | Seen failing 2026-12-07 (not active) |
| 8.21 | Mini spinner beside the kind chip while reloading | Mini spinner while the shown page reloads | Same | — | Unproven |
| 8.22 | "On this page" outline rail (≥2 headings, Show Details on, wide column) | Lists the rendered Markdown’s h2/h3 headings; the section being read is marked with an accent line and semibold; under it the file’s library path and modified time | Chosen | [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md): the rail keeps its headings while the next page loads and fades to the new ones, so it does not blink between files; it slides in or out with Show Details | Unproven |
| 8.23 | Click a heading in the outline | Scrolls the page so the heading is 16 points from the top; it stays marked until the reader scrolls again | Same | — | Unproven |
| 8.24 | Details rail for HTML and text after Show Details | Shown only after Show Details; Markdown uses the outline instead | Same | — | Unproven |
| 8.25 | Page context menu with "Add Comment" first | WebKit’s menu with the reader’s items at the top (Add Comment, see area 11) | Same | — | Unproven |
| 8.26 | Select and copy text | Standard selection; Command-C copies | Same | — | Unproven |
| 8.27 | Scroll; overlay scroll bars | Scroll wheel/trackpad/keyboard (Space, Page keys, arrows when the page has focus) scroll the page; overlay scroll bars | Same | — | Unproven |
| 8.28 | Paper colour follows appearance changes without reload | The page background is re-styled without reload | Same | — | Unproven |
| 8.29 | Search highlights; scroll to first passage; temporary Source | Query words are highlighted in a matching document; choosing a text result scrolls to the first passage; a match only in Markdown source shows Source for that document | Same | — | Unproven |
| 8.30 | Remote documents rendered on the Mac, resources through the bridge | Rendered on the Mac; page resources fetched through the bridge; each library under its own host | Same | — | Unproven |
| 8.31 | Media in pages: images load, audio/video need a click | Images load in Markdown pages; audio/video in pages require a user action to play | Same | — | Unproven |
| 8.32 | Open a notebook (`.ipynb`) | Shown as the file's own text, the JSON of its cells | Chosen | [Task 116](../../task-specs/116-one-viewer-choice-and-notebooks-and-tables-on-the-mac.md): With Notebook Preview and "Other files" on (both the default) a notebook of at most 2 MiB that the shared page accepts shows its cells and saved output rendered, as the mobile app shows it, with Rendered/Source, find and comments; with the plugin off, over 2 MiB, invalid, older than version 4 or of more than 2,048 cells it reads as text as before, with no error, and a double click offers Export Exact Copy… as before. A new comment on the rendered page records the line of its cell, line of code or output; a notebook with an open comment found only in its JSON opens in Source, for that file only (review of Task 116, finding C) | Unproven |
| 8.33 | Open a CSV or TSV file | Shown as plain text in a `<pre>` on the paper (8.6) | Chosen | [Task 116](../../task-specs/116-one-viewer-choice-and-notebooks-and-tables-on-the-mac.md): With Table Preview and "Text files" on (both the default) a table of at most 2 MiB that the shared page accepts shows as a table with a header row, as the mobile app shows it, with Rendered/Source, find and comments; with the plugin off, over 2 MiB when read (a host file that grows past it too), of more than 100,000 cells or with a malformed quoted cell it reads as text as before, up to the text limit, with no error. A new comment on a rendered cell records its line, on a repeated value, across cells or inside a quoted field; a table with an open comment found only in its text, such as one made in text view across cells, opens in Source, for that file only (review of Task 116, finding C) | Unproven |

## 9. Find in a document

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 9.1 | Edit ▸ Find… (⌘F) opens the find bar | Find bar opens below the top row: field "Find in document" (focused), match status, up/down chevrons, "Done" | Different | ⌘F and the Edit item are lost after the popover closes with the window open, until the window becomes key again | Seen failing 2026-12-07 (menu replaced); ⌘F passed in five stages of the check on a build of `fix/interface-check-finishes` (2026-12-08, not installed); in the full-screen viewer letters typed at once after ⌘F were all lost, now held for the field, not yet seen on screen |
| 9.2 | Shift-F opens Find | Opens Find in the document | Same | — | Unproven |
| 9.3 | Type: highlights, "N of M", 5,000 cap, case/diacritics | Highlights all matches (yellow) and the current one (orange); status shows "N of M" / count; ignores case and diacritics; up to 5,000 matches | Same | — | Unproven |
| 9.4 | Return in the field: next match | Next match (wraps) | Same | — | Unproven |
| 9.5 | Shift-Return or line break: previous match | Previous match (wraps) | Same | — | Unproven |
| 9.6 | Escape closes find, clears highlights | Closes find, clears highlights, focus returns to the document | Same | — | Unproven |
| 9.7 | Done button | Same as Escape | Same | — | Unproven |
| 9.8 | Up chevron, tooltip "Previous match (⇧⌘G)" | Previous match | Same | — | Unproven |
| 9.9 | Down chevron, tooltip "Next match (⌘G)" | Next match | Same | — | Unproven |
| 9.10 | Edit ▸ Find Next / Previous (⌘G, ⇧⌘G) | Next / previous match | Different | Same loss as 9.1; the chevron buttons still work | Seen failing 2026-12-07 (menu replaced) |
| 9.11 | x button empties the query, keeps focus | Empties the query and keeps focus in the field | Same | — | Unproven |
| 9.12 | Query kept across reloads and document changes | The find query is kept across reloads and navigation between documents | Same | — | Unproven |
| 9.13 | Find on an image, video or empty reader focuses library search | Focuses library search instead | Different | Same loss as 9.1; the result is the same once the menu is present | Seen failing 2026-12-07 (menu replaced) |
| 9.14 | No CSS highlights: native find | WebKit's native find provides next and previous | Same | — | Unproven |

## 10. Library search

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 10.1 | Type in "Search": results replace the tree; summary line; whole library; 200/400 ms | After 200 ms (400 ms remote) results replace the tree: a summary line ("N results", "Searching…", "No results") with notices, then rows over names, paths and text of Markdown and .txt files ≤2 MiB | Same | — | Unproven |
| 10.2 | Result rows, name before text, 200 cap line | Kind icon, name with query words semibold, muted folder path, snippet for a text match; name matches first, newest first; at most 200 with "Showing the first 200 of N." | Same | — | Unproven |
| 10.3 | Click a result: show file, keep query, highlight | Shows that file in Files mode, keeps the query and list, reveals its folder in the tree; documents highlight the words and scroll to the first passage | Same | — | Unproven |
| 10.4 | Down Arrow in field: focus results | Moves the focus into the results list (first row highlighted) | Same | — | Unproven |
| 10.5 | Arrows, Page, Home/End, Tab in the list | Move the highlight; Tab moves focus | Same | — | Unproven |
| 10.6 | Return or Enter opens the result | Opens the highlighted result | Same | — | Unproven |
| 10.7 | Up on first result returns to field | Focus moves back to the field (query kept) | Same | — | Unproven |
| 10.8 | Escape clears query, tree returns | Clears the query, brings the tree back with the file on show selected; focus stays in the empty field | Same | — | Unproven |
| 10.9 | Clear (x) | Empties the query (tree returns) and keeps focus in the field | Same | — | Unproven |
| 10.10 | Other keys in list ignored | Ignored (no single-key shortcut runs); Command-combinations pass through | Same | — | Unproven |
| 10.11 | Edit ▸ Search Library… (⇧⌘F) | Focuses the field; shows the library column if hidden; leaves the full-screen viewer | Different | Same loss as 9.1 | Seen failing 2026-12-07 (menu replaced) |
| 10.12 | Typing guard swallows a stray shortcut and refocuses search | If the search field loses focus on its own, a key that would run a shortcut is swallowed and the field takes focus back | Same | — | Unproven |
| 10.13 | Icons mode while searching: "Search Results", result count | Grid shows the result files under "Search Results" with "N results" and result kind chips; no folder tiles, hidden row or Subfolders | Same | — | Unproven |
| 10.14 | Filters narrow results | Kind and pinned filters apply to results; Clear Filters keeps the search | Same | — | Unproven |
| 10.15 | Previous/Next step through results; "– of N" | Step through the results; position reads "– of N" when the file on show is not a result | Same | — | Unproven |
| 10.16 | Summary notices incl. "Update RelayBar to search the whole library" | "Searched the first 10,000 folders.", "Not searched: N folders", "N folders could not be read.", "Stopped.", "Type another character…", "Update RelayBar to search the whole library" | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): A host can no longer be too old to search; nothing else changes | Unproven |
| 10.17 | Remote search: bounded host walk, up to 200 hits | Runs a bounded walk on the host (3,000 folders, 20,000 files, 64 MiB text, 23 s) returning up to 200 hits | Same | — | Unproven |
| 10.18 | Changing or closing the library clears query | Clears the library query and results | Same | — | Unproven |
| 10.19 | Empty results in Icons mode: "No results" + "Clear Search" | "No results" with "Clear Search" button | Same | — | Unproven |

## 11. Comments

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 11.1 | Select text: "Comment" capsule; "Selection too long to comment" | A "Comment" capsule button appears in the margin beside the selection's first line, or below the selection in a page too narrow for a margin; it never covers the selection or the line above; tooltip "Add a comment to the selected passage (⌥⌘M)" | Chosen | [Task 112](../../task-specs/112-a-comment-marks-the-words-selected.md): the separate reader app put it above the selection, over the line before | Unproven |
| 11.2 | Over 2,000 characters: disabled | Button reads "Selection too long to comment", disabled; tooltip "A passage can be at most 2,000 characters." | Same | — | Unproven |
| 11.3 | Click "Comment": editor popover | A small card in the same place as the button: the quote on one line, a focused field that grows from two lines to eight, "N of 10,000" near the limit, Cancel and Save. The passage shows its mark in place of the selection; a click on the page puts the card away and its text comes back with Comment on the same passage until Cancel or Save | Chosen | [Task 112](../../task-specs/112-a-comment-marks-the-words-selected.md): the separate reader app showed a popover over the text around the passage and lost the text on a click elsewhere | Unproven |
| 11.4 | Edit ▸ Add Comment (⌥⌘M) | Same as 11.3 | Different | Key lost as in 9.1; the right-click item and the capsule still work | Seen failing 2026-12-07 (menu replaced) |
| 11.5 | Right-click ▸ "Add Comment" | Same as 11.3; "Selection Too Long to Comment" disabled when too long | Same | — | Unproven |
| 11.6 | Return in field: new line | Inserts a new line (does not save) | Same | — | Unproven |
| 11.7 | ⌘Return or ⌘Enter saves | Saves the comment | Same | — | Unproven |
| 11.8 | Escape cancels | Cancels the draft | Same | — | Unproven |
| 11.9 | Tab types a tab | Types a tab character | Same | — | Unproven |
| 11.10 | ⌘Z / ⇧⌘Z undo typing in the field; Edit shows "Undo Typing" / "Redo Typing" | Undo / redo typing in the field only (own undo history); Edit menu shows Undo Typing / Redo Typing | Different | Typing undo works; the "Undo Typing" / "Redo Typing" titles are absent after the popover closes with the window open | Seen failing 2026-12-07 (menu replaced) |
| 11.11 | "Save" button; the comment is stored next to the file in the reader’s hidden comments folder | Saves the comment in the reader’s earlier hidden comments folder next to the file | Chosen | [Task 103](../../task-specs/archive/103-names-on-disk.md), [Task 106](../../task-specs/archive/106-remove-migration.md): Comments saved under the earlier folder name are not shown; files already moved by RelayBar 40 still open | Unproven |
| 11.12 | "Cancel" button | Closes without saving | Same | — | Unproven |
| 11.13 | Save failure: red message | Red message under the field (for example the unreadable message or the error) | Same | — | Unproven |
| 11.14 | Focus returns to document | Keyboard focus returns to the document | Same | — | Unproven |
| 11.15 | Marked passages amber, resolved not marked | Open comments' passages are highlighted amber with an underline (chosen one stronger) using CSS highlights; resolved ones are not marked. After Save the selection is cleared and the new mark shows in the chosen tint, then settles. A passage is found where it was recorded; one reworded, removed or no longer told apart from its twins reads "Passage changed" and no other occurrence is marked | Chosen | [Task 112](../../task-specs/112-a-comment-marks-the-words-selected.md): a fainter tint without an underline, the selection kept after Save, and a guess at another occurrence [Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md): the chosen tint after Save fades in and out. | Unproven |
| 11.16 | Click a marked passage opens the list at it | Opens the comments list at that comment | Same | — | Unproven |
| 11.17 | Comments button in the top row, count | Toggles the comments list popover; tooltip "Comments" | Same | — | Unproven |
| 11.18 | Comments list (360 pt, "Copy All", open, "Resolved (N)") | 360-point popover: "Comments" with Copy All; open comments (quote, body, time · Edited · line, "Passage changed", replies); "No open comments"; "Resolved (N)" disclosure | Same | — | Unproven |
| 11.19 | Click a row marks it and scrolls | Marks it chosen (fill) and scrolls the page to its passage | Same | — | Unproven |
| 11.20 | Resolve / Reopen | Sets the comment's status; resolved ones move under the disclosure | Same | — | Unproven |
| 11.21 | Row ▸ Edit | Turns the row into an editor with Cancel and Save (Save disabled when blank or too long) | Same | — | Unproven |
| 11.22 | Row ▸ Delete | Deletes the comment | Same | — | Unproven |
| 11.23 | "Resolved (N)" disclosure | Expands/collapses resolved comments | Same | — | Unproven |
| 11.24 | "Copy All" → "Copied" | Copies the open comments as Markdown (comments-file path, instructions, each comment with ID, lines, quote, body, replies) | Same | New comment files say "RelayBar" in their about line | Unproven |
| 11.25 | Unreadable comments file: row, red button, list text | Row above the document "Comments file can’t be read" (tooltip says the reader leaves it unchanged); comments button turns red; list explains; no adding or editing | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Same behaviour, new sentences | Unproven |
| 11.26 | Comments plugin off removes all comment UI and Edit ▸ Add Comment | Button, editor, list, menu items and marks are gone; Edit ▸ Add Comment is removed | Same | — | Unproven |
| 11.27 | External change to the comments file shows: local checked each second; remote with the 3-second stat while active | Local: checked once a second and on folder changes; remote: with the 3-second document stat while the app is active; marks and list update | Different | A comments file changed on a host is not noticed while the app is not active (see 8.20) | Seen failing 2026-12-07 (not active) |
| 11.28 | Comments in Source, JSON and text are marked | Comments can be added and are marked in Source, JSON and plain text as well as rendered Markdown and HTML | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Comments on a .json work; stored line numbers may be missing when the quote is not unique or the pretty text differs | Unproven |
| 11.29 | No editor for archive, companions, images, video | No comment editor | Same | — | Unproven |

## 12. Selection and file actions (pin, archive, trash, delete, undo, export)

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 12.1 | Pin button, "Pin and next (F)" | Pins or unpins the action files; with one file, moves to the next file that is still shown | Same | — | Unproven |
| 12.2 | Archive button, tooltips, strip, "Archived N" | Moves the files with all companions into the library’s managed Archive, or restores them; strip with progress; notice "Archived N" / "Restored N" | Same | — | Unproven |
| 12.3 | Trash button; local to Trash with "Undo"; remote deletes at once, no undo | Local: to the Trash with a strip and notice "Moved N to Trash" with Undo. Remote: deletes immediately, no confirmation, no undo; notice "N deleted" | Chosen | [Task 100](../../task-specs/100-one-file-window.md): A remote delete leaves the list at once and waits 5 s; the notice offers Undo; closing the window does not stop the wait, so the delete is sent ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md)); ⌘Z does not undo it | Unproven |
| 12.4 | Delete on a companion: explaining notice | A notice: "Companion files are managed with their image or video…" or "Archive and delete are available for images, videos, Markdown and HTML." | Same | — | Unproven |
| 12.5 | Notice "Undo" restores the last trash | Restores the last trashed group; strip "Restoring from Trash"; notice "Restored N"; restored files are selected | Same | — | Unproven |
| 12.6 | Edit ▸ Undo Trash N Assets (⌘Z) | Same as 12.5; title "Undo Trash N Assets" (or "Undo Trash") | Different | Key and Edit item lost as in 9.1; the notice’s Undo link works for 7 s | Seen failing 2026-12-07 (menu replaced) |
| 12.7 | Notice dismiss (x), timeout | Closes the notice; notices also time out | Same | — | Unproven |
| 12.8 | More menu contents | Menu: Export Exact Copy…, Original (remote images), Full Screen, Back, Forward, Open in Default App, Hide Details / Show Details | Same | — | Unproven |
| 12.9 | Export Exact Copy… of a local file | Save panel "Export", name prefilled; writes a byte-exact copy; notice "Exported exact copy to {name}"; only a file present when the panel returned may be replaced | Same | — | Unproven |
| 12.10 | Export with companions: folder chooser, replace alert | Folder chooser "Export" with "Includes N companion files." and "Export Here"; existing names raise "Replace exported files?"; notice "Exported to {folder}" | Same | — | Unproven |
| 12.11 | Export a remote file: download first, then the panel | Downloads the original first, then the same panel | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The panel comes first, then a progress strip with Cancel; files over the old 100 MiB limit now export | Unproven |
| 12.12 | Export failure alert "Could not export {name}: …" | Alert "Could not export {name}: {reason}" | Chosen | [Task 100](../../task-specs/100-one-file-window.md): A failed remote export shows in the bottom strip, not in an alert | Unproven |
| 12.13 | Select mode: Done, toggle, "N selected" | Done leaves Select mode; the toggle adds/removes the file on show; "N selected" label; actions reach every checked file | Same | — | Unproven |
| 12.14 | "N selected" label | Shown when actions reach more than, or other than, one file | Same | — | Unproven |
| 12.15 | Operation strip: progress, "{Title} X of Y", Cancel | Progress bar, "{Title} X of Y", "Cancel" (not for "Restoring from Trash" or remote "Deleting") | Same | — | Unproven |
| 12.16 | Partial failures sheet | Sheet listing each failed file’s path and reason under a summary ("N moved; M could not be moved." and similar), with Done (Return) | Same | — | Unproven |
| 12.17 | Archive view in the footer | Lists archived items; the Archive action reads Restore; "Archive is empty" when none | Same | — | Unproven |
| 12.18 | Remote archive / restore | Runs on the host (whole group into managed Archive folders; restore refuses collisions); notice "N archived" / "N restored" | Same | — | Unproven |
| 12.19 | Selection moves to the next file after removal | The next remaining file becomes the selection | Same | — | Unproven |
| 12.20 | Pins kept by root and path | Pins survive relaunch and relocating the folder with Locate Folder… | Chosen | Pins made in the separate reader app are not carried over; [Task 106](../../task-specs/archive/106-remove-migration.md) | Unproven |
| 12.21 | Actions disabled while scanning, exporting, in an operation, missing selection, palette open, no authority | Actions are disabled while scanning, exporting, during a file operation, with a missing selection, with the palette open, or with no remote authority | Same | — | Unproven |

## 13. Remote folders (hosts, paths, refresh, upload, download, errors)

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 13.1 | Turn on Settings ▸ Show remote folders; start page and palette gain catalog locations and hosts | Start page and palette gain RelayBar's catalog locations and hosts; handoffs are accepted | Same | No handoff to accept | Unproven |
| 13.2 | Open a remote location (start page, palette row, Add Path…, handoff) | The host folder opens as a library: tree rooted at the path, listing on demand through RelayBar's broker | Same | The handoff entry is gone | Unproven |
| 13.3 | View ▸ Parent Folder (⌘↑) or root menu ▸ Parent Folder | Reopens the library at the parent path | Different | ⌘↑ is lost after the popover closes with the window open; the menu item is unchanged | Seen failing 2026-12-07 (menu replaced) |
| 13.4 | Expand a remote folder in the tree | Lists that folder on the host | Same | — | Unproven |
| 13.5 | Refresh (⌘R, footer, root menu) on a remote library | Lists again, invalidates the host name index, restarts an active search | Different | ⌘R can be dead after the popover has been used; the footer button and the root menu still work | Seen failing 2026-12-07 (menu replaced) |
| 13.6 | Remote folder unavailable: message, "Open RelayBar" and "Retry"; 75 s timeout | Reader message "Remote folder unavailable" with the error, buttons "Open RelayBar" and "Retry" | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No Open RelayBar button; RelayBar is the app. A host that does not answer gives up after 75 s, and Remove from Recents and Dismiss sit beside Retry ([Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md)) | Unproven |
| 13.7 | "Open RelayBar" button launches RelayBar | Launches (verified) RelayBar; closes the palette | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No button; RelayBar is the app | Unproven |
| 13.8 | "Retry" on a remote error refreshes / reconnects | Refreshes / reconnects | Same | — | Unproven |
| 13.9 | Remote image preview: 512/2048 px derivatives, spinner with transfer message | 512- or 2048-pixel derivatives from the host; spinner with transfer message | Same | On a host without Python 3 tiles show file icons ([Task 100](../../task-specs/100-one-file-window.md)) | Unproven |
| 13.10 | More ▸ Original downloads the full original (≤ 100 MiB) | Downloads the full original (up to 100 MiB) and shows it | Same | — | Unproven |
| 13.11 | Remote video: poster, "Play original", downloads for AVKit | Poster with "Play original"; downloads the video for AVKit playback | Same | One extra button on failure | Unproven |
| 13.12 | Remote document rendered on the Mac, resources through the host, polled every 3 s | Rendered on the Mac, resources fetched through the bridge, polled every 3 s while active | Same | — | Unproven |
| 13.13 | Remote Subfolders scan, own limits, spinner and Stop | Checkbox Subfolders scans the host tree with its own limits; spinner and Stop | Same | — | Unproven |
| 13.14 | Remote Delete: immediate, no Undo | Immediate unlink of the file and companions on the host; no Trash, no confirmation, no Undo | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Delete waits 5 s and shows "Deleting {name}…" with Undo; ⌘Z undoes it while the notice is up ([Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md)) | Unproven |
| 13.15 | Remote Archive/Restore on the host | On the host | Same | — | Unproven |
| 13.16 | Add a comment to a remote document | The comment is written to the earlier reserved folder on the host | Chosen | [Task 106](../../task-specs/archive/106-remove-migration.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Comments go to the reserved .relaybar folder; a folder with comments under the earlier name shows none | Unproven |
| 13.17 | Remote library search (bounded walk, 200 hits) | See 10.17 | Same | — | Unproven |
| 13.18 | Connection lost: features withdrawn, previews close with the link message, reader looks for RelayBar every 3 s | Remote features are withdrawn at once; open previews close with the link message; the reader looks for RelayBar every three seconds | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): A stopped broker (quitting) ends the session; there is no "looking for RelayBar" state. Closing the window keeps the session ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md)) | Unproven |
| 13.19 | Symlinked home path retried once at the physical path | An explicitly opened library that fails through a symlink is retried once at the verified physical path | Same | — | Unproven |
| 13.20 | Upload not offered by the reader | Not offered by the reader (no upload control) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The reader uploads from the File menu and the root menu; not offered for a folder on this Mac | Unproven |
| 13.21 | Remote folders hidden but a handoff arrives: alert "Remote folders are hidden…" | Alert saying remote folders are hidden and to enable them in the reader’s Settings | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No alert; no handoff | Unproven |
| 13.22 | Remote "Open in Default App" downloads the original then opens it | Downloads the original, then opens it | Same | — | Unproven |

## 14. Settings

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 14.1 | "Show remote folders" switch | Turns remote catalog locations, hosts, Add Path…, Browse in RelayBar…, handoffs and remote search on or off; saved in preferences | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): Same switch and rule on RelayBar’s Settings page; with the reader closed the change is stored and applies at the next opening | Unproven |
| 14.2 | "Images" toggle | Enables/disables image previews (thumbnails and viewer) | Same | The switch sits at the right of the row | Unproven |
| 14.3 | "Images size limit" picker 1, 2, 5, 10 MiB | Largest image previewed; the picker offered 1, 2, 5 and 10 MiB although the stored default is 100 MiB | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): More choices (up to 100 MiB, the default); the format name and a "Size limit" column heading replace the label | Unproven |
| 14.4 | "Video" toggle, no limit | Enables/disables video playback and posters (no size limit picker) | Same | — | Unproven |
| 14.5 | "Markdown" toggle and limit (1, 2, 5, 10 MiB) | Enables Markdown rendering; limit on file size | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): Same toggle; the limit label is now a column heading | Unproven |
| 14.6 | "HTML" toggle and limit | Same for HTML | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): As 14.5 | Unproven |
| 14.7 | "Text files" toggle and limit | Same for text, JSON, JSONL, CSV, TSV and code files | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): As 14.5 | Unproven |
| 14.8 | "Other files" toggle and limit | Same for files of any other extension | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): As 14.5 | Unproven |
| 14.9 | A failed save shows in the app alert | An error from saving a setting is shown in the app alert | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The alert is titled RelayBar and shows in the Settings window | Unproven |
| 14.10 | Settings window 420×550 grouped form | 420×550 grouped form | Chosen | [Task 101](../../task-specs/archive/101-merge-cleanup.md): A larger single page | Unproven |
| 14.11 | Remembered state: sidebar, view mode, thumbnail width, Subfolders, kind filter, sidecars, recent folders, last library, recent files, split width | Sidebar shown/hidden, view mode, thumbnail width, Subfolders (local), kind filter, sidecar visibility, recent folders, last library, recent files per library, split width | Chosen | [Task 106](../../task-specs/archive/106-remove-migration.md): Everything but the last library and the split width still comes back (1.12, 2.4) | Unproven |

## 15. Plugins

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 15.1 | App menu ▸ Plugins… opens the Plugins window (four plugin rows, map, inspector) | Window with a "Plugins" column ("Switch optional features on or off…"), one row per plugin (icon, title, summary, switch), a feature map with legend and an inspector | Different | Opens from the RelayBar menu or Settings; four more rows (Reconnect on Wake, Website Labels and, since Task 116, Notebook Preview and Table Preview), another order, no ⌘W with the reader closed | Seen failing 2026-12-07 (menu replaced; not active) |
| 15.2 | Prompt Search switch (on by default) | "Lets search find images by the words in their prompts and notes." Off: images match by name only | Same | — | Unproven |
| 15.3 | Comments switch (on by default) | "Attach comments to passages of a document…" Off: comment button, editor, list, Add Comment menu item and marks disappear | Same | — | Unproven |
| 15.4 | Paper Appearance switch; summary "Uses the warm paper colours of RelayBar and the reader in this app…" | "Uses the warm paper colours of RelayBar and the reader in this app. Turn it off for standard macOS colours." Off: standard macOS colours | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Shorter summary; same effect. [Task 113](../../task-specs/113-one-mac-package-and-the-confirmed-defects.md): it now reads "Uses warm paper colours in this app. Turn it off for standard system colours." | Unproven |
| 15.5 | More Image Formats switch | "Preview BMP, GIF, HEIC, HEIF, TIFF and WebP images." | Same | — | Unproven |
| 15.6 | Click a plugin's icon, title or summary: selects its first feature and scrolls to it | Selects its first feature on the map and scrolls to it | Same | Also before the file window has first opened: the reader starts with its window closed | Unproven |
| 15.7 | Accessibility action "Show on Map" on a plugin row | Same as 15.6 | Same | — | Unproven |
| 15.8 | Plugin trouble line with "Retry" | Status mark with "{state}: {reason}" and "Retry" for a failed feature | Same | — | Unproven |
| 15.9 | Click a map node: highlight, inspector with id, phase, Needs, Offers, "Turning this off also unloads" | Neighbourhood highlighted, others dimmed; inspector shows id, phase, Needs, Offers, "Turning this off also unloads" and Retry for a failed node | Different | Map and inspector include RelayBar’s own features and prefixed ids for the reader’s | Unproven |
| 15.10 | Click empty map space clears the selection | Clears the selection ("Select a feature to see what it needs and offers.") | Same | — | Unproven |
| 15.11 | Scroll the map both ways | Scrolls horizontally and vertically | Same | — | Unproven |
| 15.12 | Plugin switch error line | Error line at the bottom of the list | Same | — | Unproven |

## 16. Drag and drop

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 16.1 | Drop a folder from Finder on the window | A dashed ink border (3 pt, inset 8 pt) is drawn while over the window; dropping opens the folder as a library | Same | — | Unproven |
| 16.2 | Drop a file on the window | The open fails and the alert "Could not open the folder: …" appears | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The alert is titled "RelayBar" | Unproven |
| 16.3 | Drag a tile, row or result out | Not supported (no drag source) | Same | — | Unproven |
| 16.4 | Drop a file on a document page | Navigation to a dropped file is cancelled (only the library's own scheme is allowed) | Same | — | Unproven |
| 16.5 | Drag the column divider | See 2.4 | Same | — | Unproven |
| 16.6 | Drag the window by a top row | See 2.2 | Same | — | Unproven |
| 16.7 | Finder "Open With" or Dock drop | Not supported: the reader declares no document types | Same | — | Unproven |
| 16.8 | Drops in the Remote Files window | No drop target (upload only through Upload…) | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The window is gone; Upload… is in the File and folder menus | Unproven |

## 17. Pointer and trackpad

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 17.1 | Hover an icon button | Faint rounded fill under the pointer; tooltip shows its help text | Same | — | Unproven |
| 17.2 | Hover a text button | Faint fill | Same | — | Unproven |
| 17.3 | Hover a Sidecar row | Fill deepens | Same | — | Unproven |
| 17.4 | Pointer over the column divider | Left-right resize cursor | Same | — | Unproven |
| 17.5 | Scroll | Scrolls with overlay scroll bars | Same | — | Unproven |
| 17.6 | Pinch | No zoom (no magnification gesture; web view magnification off) | Same | — | Unproven |
| 17.7 | Two-finger swipe on a document | No navigation | Same | — | Unproven |
| 17.8 | Mouse down resets the typing guard | Resets the typing guard (a later key is not taken as typing meant for a field that lost focus) | Same | — | Unproven |
| 17.9 | Right-click in tree, grid, results | No custom context menu (only the root row's actions button, the palette/start page recents and the page menu have menus) | Same | — | Unproven |
| 17.10 | Double-click a tile, folder tile, top row | See 6.16, 6.18, 2.3 | Same | — | Unproven |
| 17.11 | Click the image | Focuses the viewer (see 7.11) | Same | — | Unproven |
| 17.12 | Hover names, tiles, rows | Tooltips with paths (see 5.19, 6.34, 10.2) | Same | — | Unproven |
| 17.13 | Remote Files: click detail area | Removes keyboard focus from the sidebar | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The window is gone | Unproven |
| 17.14 | Remote Files: double-click a row | See 20.35, 20.28 | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The window is gone | Unproven |

## 18. Alerts, errors and progress

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 18.1 | Any reported error: alert titled with the reader’s name, message, OK | Alert titled with the reader’s name, the message and an "OK" button | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The title reads "RelayBar" | Unproven |
| 18.2 | Error texts reaching that alert | "Could not open the folder: …", "Could not save pin: …", "Could not load pins/folders: …", "Could not export {name}: …", hidden-remote-folders text, "Install RelayBar…", settings save errors | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Fewer messages, none about another app | Unproven |
| 18.3 | Library folder unavailable: "{name} is unavailable", "Reconnect the drive, or locate this folder to keep its pins.", Locate Folder… and its panel | "{name} is unavailable" / "Reconnect the drive, or locate this folder to keep its pins." with Locate Folder… (panel "Locate {name}", prompt "Use This Folder") | Same | — | Unproven |
| 18.4 | Open folder panel: "Choose a folder", "Choose Folder" | Title "Choose a folder", prompt "Choose Folder", folders only, one selection, aliases resolved | Same | — | Unproven |
| 18.5 | "Reading folder…"; Cancel after 5 s | "Reading folder…" spinner; after 5 seconds a "Cancel" button (tooltip "Go back to the folder shown before") returns to the previous library/folder, or to the start page | Same | — | Unproven |
| 18.6 | Folder read error: "Folder unavailable" + Retry | Empty-state "Folder unavailable" with the error and "Retry" | Same | — | Unproven |
| 18.7 | Toast: 2 lines, underlined action, dismiss, above the strip | Message (2 lines), optional underlined action ("Undo"), dismiss x; raised above the operation strip | Same | — | Unproven |
| 18.8 | File operation progress (12.15) | See 12.15 | Same | — | Unproven |
| 18.9 | Partial failure sheet (12.16) | See 12.16 | Same | — | Unproven |
| 18.10 | Export replace alert | "Replace exported files?" with the names, Replace / Cancel | Same | — | Unproven |
| 18.11 | Subfolder scan issue popover | See 6.8 (messages like "Stopped at 10,000 folders. Choose a smaller folder to continue.", "Skipped N folders (…). Choose one to include its files.") | Same | — | Unproven |
| 18.12 | Document errors (8.7 to 8.14) | See 8.7–8.14 | Chosen | [Task 100](../../task-specs/100-one-file-window.md): One extra button | Unproven |
| 18.13 | Image and video errors (7.26 to 7.30) | See 7.26–7.30 | Chosen | [Task 100](../../task-specs/100-one-file-window.md): One extra button on an over-limit remote video | Unproven |
| 18.14 | Start page and palette catalog errors | Error line with "Retry"; "Loading remote locations…"; "RelayBar isn’t installed." | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The state cannot occur | Unproven |
| 18.15 | Comments errors (11.13, 11.25) | See 11.13, 11.25 | Same | — | Unproven |
| 18.16 | Shortcuts suppressed while an alert, sheet or modal is up | The window key monitor passes keys through when a sheet is attached, a modal window runs, the failure sheet or the error alert is showing | Same | — | Unproven |
| 18.17 | RelayBar’s "Open in …" alerts when the separate reader is missing or too old | Alerts: the viewer app is not installed, needs an update, "This remote path cannot be opened…", "The local viewer bridge is unavailable." (OK) | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The alerts cannot occur; there is no second app | Unproven |
| 18.18 | First "Open in …" from RelayBar: consent alert to let the reader reach remote folders | Alert asking to allow the viewer to see, comment on, archive and delete remote files, with "Allow & Open" and "Not Now" | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No consent step | Unproven |
| 18.19 | RelayBar Remote Files strips and errors (20.42 to 20.48, 20.55, 20.56) | See 20.42–20.48, 20.55, 20.56 | Chosen | [Task 100](../../task-specs/100-one-file-window.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): See area 20 | Unproven |

## 19. Links between the two apps (URL scheme, handoff)

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 19.1 | RelayBar "Open in …" from the Remote Files toolbar or preview | RelayBar verifies the reader, asks permission once, stores a one-use 60-second handoff and opens it by URL; the reader opens that host folder with the named files selected | Chosen | [Task 100](../../task-specs/100-one-file-window.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): There is no second app; the reader is where remote folders open | Unproven |
| 19.2 | Expired or reused handoff error | Error "This handoff expired. Choose Open in … in RelayBar again." in the reader’s alert | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The error cannot occur | Unproven |
| 19.3 | Popover Remote Files…: reader comes forward on its start page, field focused, kept on the document during file operations, export or comment edit | Sends a start-page URL; the reader goes to its start page with the field focused (stays on the document during a file operation, export or comment edit) | Different | The window may not come in front of the active app (the app is not made active); no installed reader or access grant is needed | Seen failing 2026-12-07 (not active) |
| 19.4 | Reader "Browse in RelayBar…" opens RelayBar's Remote Files window | Opens `relaybar://remote-files` with a verified RelayBar (an older RelayBar without the scheme is just launched); RelayBar opens its Remote Files window; palette closes | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md), [Task 100](../../task-specs/100-one-file-window.md): Gone; the reader is the browser | Unproven |
| 19.5 | Reader "Open RelayBar" on a remote error | Launches RelayBar | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Only Retry is offered | Unproven |
| 19.6 | Reader reads RelayBar's catalog and never changes its history | Recent locations and hosts come from RelayBar's catalog over the bridge; the reader never changes RelayBar's history | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The reader now writes to the history (opens, Remove from Recents, Clear Recent Locations…) | Unproven |
| 19.7 | RelayBar Settings ▸ Revoke the reader’s access | Revokes the reader’s access: connected sessions are told and closed; the row disappears | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No access row and no revoke | Unproven |
| 19.8 | RelayBar Plugins ▸ "Open in …" switch | Opens remote folders in the reader through RelayBar; on by default only if the reader was installed at launch; off removes the buttons, the access row and the bridge | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The switch is gone | Unproven |
| 19.9 | RelayBar quits or revokes while the reader browses | The reader withdraws remote features at once and looks for RelayBar every three seconds | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The reader cannot outlive RelayBar; there is no "looking for RelayBar" state | Unproven |
| 19.10 | Reader quits: RelayBar cancels that session's jobs, removes transfer folders | RelayBar cancels that session's jobs and removes their transfer folders | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The reader ends only when RelayBar quits, which stops its remote jobs; closing the window does not ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md)) | Unproven |
| 19.11 | Paper Appearance plugin shared, same title and summary | The same plugin title and summary in both apps | Same | Shown once, in the one Plugins window | Unproven |

## 20. The earlier Remote Files window of RelayBar

| id | What a person does | What happens | State | What differs today, or the task that chose it | Proof |
|---|---|---|---|---|---|
| 20.1 | Popover "Remote Files…": tooltip "Open the Remote Files window"; opens the window or the reader’s start page | Opens or focuses the Remote Files window; when a verified, allowed reader is installed, asks it for its start page instead (the window on failure) | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): The VoiceOver hint reads "Opens the Remote Files window" again; the tooltip keeps "Open a folder on a saved SSH server"; it opens the reader on its start page | Unproven |
| 20.2 | URL `relaybar://remote-files` opens the window | Opens the Remote Files window, after startup if this launched RelayBar | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Opening the URL does nothing | Unproven |
| 20.3 | One 920×600 window, min 760×440, same window reused, deminiaturised, app activated | One titled, closable, miniaturizable, resizable window, 920×600, minimum 760×440; reopening brings the same window forward and activates RelayBar | Chosen | [Task 100](../../task-specs/100-one-file-window.md): One reader window, larger; it comes forward but may not take focus from another app | Seen failing 2026-12-07 (not active) |
| 20.4 | Close the window cancels listing, preview and transfer; ends SSH session and cache | Cancels listing, preview and transfer work; ends the SSH session and cache | Chosen | [Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md): Closing the file window keeps its listings, transfers and SSH session, which run on; quitting ends them | Unproven |
| 20.5 | Entering preview grows the window to at least 980×640 | Window grows to at least 980×640 keeping its centre | Chosen | [Task 100](../../task-specs/100-one-file-window.md): No resize on opening a file | Unproven |
| 20.6 | Sidebar toggle button and ⌃⌘S; tooltip "Hide location sidebar" / "Show location sidebar" | Hides or shows the leading "Locations" sidebar (animated) | Different | The button exists with other words ("Hide folders"); no ⌃⌘S | Unproven |
| 20.7 | Sidebar header "Locations" with Add Path… (plus), always at hand | Opens the Add Remote Path sheet | Same | File ▸ Add Path… and the folder header's menu open Add Path… over the folder on show, which stays until the path opens | Unproven |
| 20.8 | RECENT FOLDERS: up to 6 of 16, folder name, path truncated from the start, SSH host if several, active root filled, workspace-root dot | Up to six (of 16 stored) host + path pairs: folder name, path (cut from the start), SSH host when several; active root filled; workspace-root dot | Different | Four folders (this Mac and hosts together, newest first) before Show All…; the files last read are in Recent Files above them; the last folder open is listed first, not highlighted | Unproven |
| 20.9 | Click a recent folder (or Return) connects and opens it | Connects and opens that folder | Same | — | Unproven |
| 20.10 | Right-click a recent folder ▸ Open / Remove from Recents | Opens it / removes it from recents | Different | The menu has no Open (a click opens); Remove from Recents works on the row | Unproven |
| 20.11 | "Show All Recent Folders…" / "Show Less" when more than six | Shows every stored recent or six | Different | Appears from the fifth folder, not the seventh | Unproven |
| 20.12 | Recent Folders "…" menu ▸ Clear Recent Locations… with confirmation | Confirmation "Clear all recent remote paths?" with "Saved hosts, forwarding profiles, and SSH config will not change." and buttons Clear Recent Locations / Cancel | Same | The same confirmation, from a right-click on a host row, a remote recent row or Show All, whenever a recent location is listed | Unproven |
| 20.13 | RECENT HOSTS: up to 8 recent hosts, rows with SSH host and "N recent path(s)", click expands or opens Add Path | Click: expands/collapses its extra paths; with none, opens Add Path with that host chosen | Different | Up to six hosts of every kind with "N recent paths"; the chevron or → expands a host and ← collapses it, but a click or Return opens Add Path…; no SSH host line | Unproven |
| 20.14 | Host row nested path rows, "Show All Paths…" / "Show Less" | Open a nested path; show all or fewer | Different | An expanded host lists all its recent paths under it, including those also in Recent Folders; no Show All Paths… | Unproven |
| 20.15 | Right-click a host ▸ Add Path… / Remove Saved Host… (confirmation "Remove this saved host?") | Opens Add Path with the host chosen; Remove asks "Remove this saved host?" (its recent paths are removed; profiles and SSH config are not changed) | Same | — | Unproven |
| 20.16 | Up/Down with sidebar focus moves focus, never connects | Move keyboard focus between sidebar items (no connection) | Different | Arrows move the row selection of the start page; the sidebar no longer exists | Unproven |
| 20.17 | Right/Left on a focused host expands/collapses it | Expand / collapse the host | Same | — | Unproven |
| 20.18 | Return/Enter on a focused sidebar item activates it | Activates it (open location, preview sibling, expand host or open Add Path, toggle Show All) | Different | Same idea on the start page's selected row; Return on a host row opens Add Path… instead of expanding it (→ expands) | Unproven |
| 20.19 | Sidebar footer note "Recent paths stay on this Mac. RelayBar connects only after you open one." | "Recent paths stay on this Mac. RelayBar connects only after you open one." | Same | Under the hosts while nothing is typed | Unproven |
| 20.20 | Welcome detail "Choose a remote location", "Open a remote folder", Add Path… | Title "Choose a remote location", disabled Refresh and Upload…, "Open a remote folder", a note that RelayBar will not connect until a location is opened, "Add Path…" | Chosen | [Task 100](../../task-specs/100-one-file-window.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): The start page (title "Remote Files", field, Add Path…, Open Folder…) replaces it | Unproven |
| 20.21 | Add Remote Path sheet: host picker grouped by source with caption, validation message, error line and spinner, stays open on failure | Host picker grouped by source (recents, saved hosts, profiles, SSH config) or "No SSH hosts available", Add Host…, path field with validation, error line, Cancel and Open with spinner; closes on success, stays on failure | Same | Open shows a spinner and Cancel waits while it connects; on failure the sheet stays with the host and path as typed and the error under them | Unproven |
| 20.22 | Add Host… ▸ Add SSH Host sheet | "Name · Optional", "SSH host" (Return adds), a note about the OpenSSH config, error text, Cancel / Add Host | Same | — | Unproven |
| 20.23 | Path that names a supported file opens the preview with that file selected | Opens the preview with that file selected | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): The file's folder opens with the file on show; the earlier window listed only that file | Unproven |
| 20.24 | Back button / ⌘[ through folder history; from the first folder returns to welcome; cancels an opening | Back through folder history, reselecting the folder left; from the first folder returns to welcome; while opening cancels the open | Same | Back in the folder header and the folder column, and View ▸ Back (⌘[); from the first folder it shows the start page | Unproven |
| 20.25 | Toolbar shows the current path (truncated from the start, full path in tooltip) | The toolbar shows the current path, cut from the start; the tooltip shows the full path | Same | The folder header shows the path when there is room; hover for it otherwise | Unproven |
| 20.26 | Toolbar "Open in …" hands folder and selection to the separate reader | Hands the folder and the selected (or checked) entries to the reader | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md), [Task 100](../../task-specs/100-one-file-window.md): No such button; the reader is already the viewer | Unproven |
| 20.27 | Toolbar Refresh / ⌘R "Refresh folder", spinner while refreshing | Lists the folder again bypassing the cache | Different | The button is in the folder column footer; ⌘R can be dead (see 13.5) | Seen failing 2026-12-07 (menu replaced) |
| 20.28 | "Select" enters selection mode: checkmarks, Cancel, "N Selected", "Delete N" | Enters selection mode: clicks toggle checkmarks on files; toolbar shows Cancel, "N Selected", "Delete N" | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "Done" for "Cancel"; Select / Done in both modes (the reader's words) | Unproven |
| 20.29 | Selection mode Cancel or Escape leaves it | Leaves selection mode without changes | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): Escape does not leave Select mode (the reader's keys) | Unproven |
| 20.30 | "Delete N": 5-second pending strip, deletes one by one, stops at first failure | Starts a five-second pending deletion strip, then deletes the files one by one, stopping at the first failure | Chosen | [Task 100](../../task-specs/100-one-file-window.md): A notice with Undo and one batch; no per-file strip and no stop at the first failure | Unproven |
| 20.31 | Toolbar "Upload…" (tooltip "Upload a file"): open panel, replace alert, strip | Open panel "Choose a file to upload" (one regular file); existing name asks "Replace “name” on the remote server?" (Replace / Cancel); upload strip shows progress | Different | Same dialogs; reached from the File menu or the root-row menu, with no toolbar button | Seen failing 2026-12-07 (menu replaced) |
| 20.32 | Narrow window: toolbar buttons icon-only | Back, Refresh, Select, Upload show icons only | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The earlier toolbar is gone | Unproven |
| 20.33 | File list rows: icon, name, modified text, size; folders first, newest first; "N hidden items" with Show | Icon (folder, kind symbol, link), name, modified text, size; folders first, newest first; hidden dot names counted in a final "N hidden items" row with "Show" | Same | The date and size show beside the name when the column has room; VoiceOver reads them on every row | Unproven |
| 20.34 | Click a row selects it; its inline Download button ("Download file"/"Download folder") | Selects it; the selected row shows an inline Download button (tooltip "Download file" / "Download folder") | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): No per-row Download button; the row's right-click menu and accessibility actions replace it (decided by the owner) | Unproven |
| 20.35 | Double-click a row: folder opens, previewable file previews, other file downloads | Folder: opens it; previewable file: preview; other file: download | Same | A file with no preview offers Export Exact Copy… | Unproven |
| 20.36 | Return / Enter in the list activates the selected row | Activates the selected row | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): Return activates a file in the Icons grid, not in the tree (the reader's keys) | Unproven |
| 20.37 | ⌘↓ in the list activates the selected row | Activates the selected row | Same | — | Unproven |
| 20.38 | Space previews the selected previewable file | Previews the selected previewable file | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): Space no longer previews (the reader's keys) | Unproven |
| 20.39 | ⌘Delete deletes the selected file after the Undo window | Starts deletion of the selected file (or the checked files in selection mode) after the Undo window | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Delete also works without ⌘; the wait is 5 s with Undo in the notice | Unproven |
| 20.40 | Escape in the browser leaves selection mode, else goes back | Leaves selection mode, else goes back | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): Escape does neither; Back and ⌘[ go back (the reader's keys) | Unproven |
| 20.41 | Row context menu: Open / Preview / Download… / Delete | As named | Same | Open, Export Exact Copy… or Download Folder…, then Move to Trash or Delete | Unproven |
| 20.42 | Download a file: save panel "Download {name}"/prompt "Download"; strip; "Downloaded {name}" with Reveal in Finder; failure "Try Again"/"Dismiss"; "Canceled {name}" | Save panel "Download {name}"; strip with progress and Cancel; "Downloaded {name}" with Reveal in Finder; failure "Try Again" / "Dismiss"; "Canceled {name}" | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): Other panel words and "Retry" (the reader's words); the notice has Reveal in Finder | Unproven |
| 20.43 | Download a folder: panel "Choose where to download {name}", replace alert, recursive | Directory chooser "Choose where to download {name}"; an existing folder asks "Replace “name”?" with Replace / Cancel; recursive download | Same | Download Folder… is also on a folder row's menu | Seen failing 2026-12-07 (menu replaced) |
| 20.44 | Upload strip: "Uploading {name}" with percentage and bytes, Cancel / "Canceling…"; "Uploaded"; "Couldn’t upload" with Try Again, Dismiss; "Canceled" with Dismiss | "Uploading {name}" with percentage and bytes, Cancel; "Uploaded"; "Couldn’t upload" with Try Again and Dismiss; "Canceled" with Dismiss | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "Retry" for "Try Again"; success and cancel are notices (the reader's words); the strip shows the percentage and bytes | Unproven |
| 20.45 | Pending deletion strip: "Will delete {name}", countdown "Undo available for Ns", "Undo" (⌘Z), "Deleting…", result with Dismiss/Refresh | "Will delete {name}", countdown "Undo available for Ns", Undo (⌘Z); then "Deleting…"; result with Dismiss, or Refresh when the outcome is unknown | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): One notice with Undo and ⌘Z for 5 s, no countdown or "Deleting…" state | Unproven |
| 20.46 | Load error strip: message, "Try Again", "Remove from Recents", dismiss | Error message, "Try Again", "Remove from Recents" (when a recent failed), dismiss (x) | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "Retry" (the reader's word), with Remove from Recents and Dismiss beside it | Unproven |
| 20.47 | Empty folder: "This folder is empty" | "This folder is empty" | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "No files in this folder" (the reader's words) | Unproven |
| 20.48 | Opening a folder: "Opening folder…" spinner, Back cancels | "Opening folder…" spinner; rows and Refresh disabled; Back cancels | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "Reading folder…" (the reader's words); Back cancels it | Unproven |
| 20.49 | Preview workspace: toolbar with "All Files", name and "kind · size", open-in-reader, Download, Delete; sidebar "IN THIS FOLDER" | Toolbar: sidebar toggle, "All Files" (⌘[), name and "kind · size", open-in-reader button, Download, Delete; sidebar "IN THIS FOLDER" with previewable siblings | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The reader’s viewer replaces it | Unproven |
| 20.50 | "All Files", Escape or ⌘[ returns to the browser with the row selected | Returns to the browser with the previewed row selected | Different | Escape goes to the Icons grid, not to a list; no button, no ⌘[ | Unproven |
| 20.51 | ← / → in preview: previous / next previewable sibling | Previous / next previewable sibling | Different | Same keys; they also step over files that have no preview | Unproven |
| 20.52 | Click a sibling in "IN THIS FOLDER" previews it | Previews it | Same | — | Unproven |
| 20.53 | ⌘Delete in preview: delete after Undo window, next image shown | Deletes the previewed file after the Undo window; image preview then shows the next image | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The next file shows at once; deletion follows after 5 s unless Undo is pressed | Unproven |
| 20.54 | Preview "Download" button | Downloads the previewed file | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): The download is Export Exact Copy… in the More menu and the row menu (the reader's words) | Unproven |
| 20.55 | Preview loading: progress bar or spinner, message, bytes and percentage, Cancel for video | Progress bar or spinner, message ("Loading preview…", "Retrieving video…"), bytes and percentage, "Cancel" (video) | Same | A spinner with the message, percentage and bytes; Cancel while a video is fetched | Unproven |
| 20.56 | Preview error: icon, message, "Try Again" | exclamation icon, message, "Try Again" | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): "Retry" and other titles (the reader's words) | Unproven |
| 20.57 | Image preview: stage colour, fitted, never enlarged, shadow; 100 MiB | On the stage colour, fitted, never enlarged beyond its size, shadow; PNG/JPEG plus More Image Formats; 100 MiB limit | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The look of the viewer differs | Unproven |
| 20.58 | Video preview: inline AVPlayerView with full-screen button, never autoplays, 512 MiB | Inline AVPlayerView with play, scrub, volume, time and a full-screen button; never autoplays; 512 MiB limit | Chosen | [Task 100](../../task-specs/100-one-file-window.md), [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): Floating controls; no full-screen button on the player (Media ▸ Full Screen Viewer); the limit is 512 MiB again ([Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md)) | Unproven |
| 20.59 | Markdown preview: shared renderer, Copy with tick, tables, math; images as placeholders; 10 MiB | Shared renderer in a web view: selectable, code Copy, tables, math, callouts; images as placeholders; relative links explained; http/https/mailto open externally; 10 MiB limit | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Relative images show; same Copy | Unproven |
| 20.60 | HTML preview: web view, relative resources over SSH on demand, online resources allowed | Ephemeral web view with relative resources fetched over SSH on demand; online resources allowed; HTML focus keeps its own keys | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The reader’s HTML view, with the same family of limits (128 paths, 64 MiB) | Unproven |
| 20.61 | JSON preview: pretty-printed, key/string/number colours, find bar | Pretty-printed, syntax-coloured, read-only, selectable, soft-wrapped monospaced text with a find bar; 2 MiB limit | Chosen | [Task 100](../../task-specs/100-one-file-window.md): Highlighter colours; find through the reader’s Find… | Unproven |
| 20.62 | ⌘C / ⌘A in a Markdown preview | Copy / select all text in the page | Different | Works while the menu is installed; may be dead after the popover has been used (not tried) | Unproven (menu seen replaced 2026-12-07; this key not pressed) |
| 20.63 | The open-in-reader plugin is switched while the window is open: buttons appear or go | The open-in-reader buttons appear or disappear without reopening | Chosen | [Task 099](../../task-specs/archive/099-reader-inside-relaybar.md): No such plugin | Unproven |
| 20.64 | Accessibility actions on rows: Open/Preview/Download, Download Folder, Delete, Select/Deselect | Open/Preview/Download, Download Folder, Delete; Select/Deselect in selection mode | Same | Open, Export Exact Copy… or Download Folder…, and Move to Trash or Delete; a row is selected as any outline row is | Unproven |
| 20.65 | Deletion announced to VoiceOver | Successful advancement after deletion is announced to VoiceOver | Same | "Deleted {name}." or "Deleted N files.", and "Deletion undone. No files were deleted." | Unproven |
| 20.66 | Click a wiki, tag, footnote, relative or disallowed link: alert "Wiki Link Not Opened" etc. | An alert explains it: "Wiki Link Not Opened", footnote text, "Tag Not Opened", "Remote Link Not Opened", "Link Not Opened", each with OK | Chosen | [Task 109](../../task-specs/109-the-file-window-does-what-the-remote-files-window-did.md): A short notice says why the link was not opened (decided by the owner) | Unproven |
| 20.67 | Right-click in a Markdown preview: menu without navigating, window-opening, download or copy-link items | Page menu without items that navigate, open windows, download or copy links; Look Up, Translate, Search, Speech, Share remain | Different | WebKit’s own menu, link items included, shows with Add Comment on top; navigation is still cancelled | Unproven |
| 20.68 | HTML preview error row with "Retry" above the page | Error text with "Retry" above the page | Chosen | [Task 100](../../task-specs/100-one-file-window.md): The reader’s error row | Unproven |

## Missing

- 3.32 Help menu with search field: No Help menu and no menu search field.

## Different, a capability lost

- 1.7 Quit (⌘Q): deferred, 10 s deadline: Quit key lost after the popover closes; a "Quit RelayBar?" question when a tunnel runs; leaving can take up to 30 s, not 10 s
- 1.13 Debug only: Verification menu: Debug builds only; "Open Remote Verification Library" is gone; nothing in the release app
- 2.7 Plugins window: 900×540 minimum, 1180×720 default, from the app menu ▸ Plugins…: With the reader closed ⌘W may not close it; reached with the reader closed only through Settings
- 2.8 Settings window: 420×550 grouped form, from the app menu ▸ Settings… (⌘,): A taller single page (Launch at Login, updates, SSH retries, Plugins, About) titled "RelayBar Settings"; from the popover gear the app does not become active; ⌘, lost after the popover closes
- 3.1 App menu ▸ About: Item and key are lost once the popover has closed with the window open; label reads "About RelayBar"
- 3.2 App menu ▸ Settings… (⌘,): Item and key are lost once the popover has closed with the window open; opens "RelayBar Settings" (see 2.8)
- 3.3 App menu ▸ Plugins… (after Settings…, no key): Item and key are lost once the popover has closed with the window open; with the reader closed Plugins is reached from Settings
- 3.4 App menu ▸ Quit (⌘Q), deferred quit: Item and key are lost once the popover has closed with the window open; a "Quit RelayBar?" question appears when a tunnel runs
- 3.5 File ▸ Open Quickly… (⌘O): window forward, reopen if closed, palette or start field: Item and key are lost once the popover has closed with the window open; whether it restores a minimised window is not known
- 3.6 File ▸ Open Folder… (⇧⌘O): Item and key are lost once the popover has closed with the window open
- 3.7 File ▸ Close (⌘W) closes the key window: Item and key are lost once the popover has closed with the window open; ⌘W on the reader window also removes the Dock icon; the reader keeps running ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md))
- 3.8 Edit ▸ Undo {action} (⌘Z): Item and key are lost once the popover has closed with the window open
- 3.9 Edit ▸ Undo Typing (⌘Z) in the comment editor: Item and key are lost once the popover has closed with the window open
- 3.10 Edit ▸ Redo Typing (⇧⌘Z), only while the comment editor has focus: Item and key are lost once the popover has closed with the window open; the hidden item may not fire on the first press
- 3.11 Edit ▸ Cut / Copy / Paste / Select All: Item and key are lost once the popover has closed with the window open
- 3.12 Edit ▸ Add Comment (⌥⌘M), only with Comments on: Item and key are lost once the popover has closed with the window open; the separator above hides only when the Edit menu opens
- 3.13 Edit ▸ Find… (⌘F): Item and key are lost once the popover has closed with the window open
- 3.14 Edit ▸ Find Next (⌘G): Item and key are lost once the popover has closed with the window open
- 3.15 Edit ▸ Find Previous (⇧⌘G): Item and key are lost once the popover has closed with the window open
- 3.16 Edit ▸ Search Library… (⇧⌘F): Item and key are lost once the popover has closed with the window open
- 3.18 Media ▸ Previous File (← in viewer): Item and key are lost once the popover has closed with the window open
- 3.19 Media ▸ Next File (→ in viewer): Item and key are lost once the popover has closed with the window open
- 3.20 Media ▸ Pin and Next (F) / Unpin and Next (F): Item and key are lost once the popover has closed with the window open
- 3.21 Media ▸ Contact Sheet (G in viewer): Item and key are lost once the popover has closed with the window open
- 3.22 Media ▸ Open Viewer (Return): Item and key are lost once the popover has closed with the window open
- 3.23 Media ▸ Full Screen Viewer (⌃⌘F): Item and key are lost once the popover has closed with the window open
- 3.24 Media ▸ Play / Pause (Space in viewer): Item and key are lost once the popover has closed with the window open
- 3.25 Media ▸ Archive / Restore Selected Assets: Item and key are lost once the popover has closed with the window open
- 3.26 Media ▸ "{Move to Trash/Delete} N Assets": Item and key are lost once the popover has closed with the window open
- 3.27 Media ▸ Export Exact Copy… (⇧⌘E): Item and key are lost once the popover has closed with the window open
- 3.28 View ▸ Parent Folder (⌘↑), remote library only: Item and key are lost once the popover has closed with the window open; the key may stay hidden after moving from a local to a remote folder
- 3.29 View ▸ Refresh Folder (⌘R): Item and key are lost once the popover has closed with the window open
- 3.31 Window ▸ Minimize, Zoom, window list, Bring All to Front: Item and key are lost once the popover has closed with the window open
- 4.22 Open Quickly palette: ⌘O, Dock click, the root row's Open…: ⌘O is lost after the popover closes with the window open; Dock click and the root row work as before
- 5.23 Click Refresh in the footer, or press ⌘R: The button works; ⌘R is lost after the popover closes with the window open, and the tooltip still promises it
- 6.1 Enter Icons mode (switch, G, Media ▸ Contact Sheet): The switch and G work; Media ▸ Contact Sheet is missing from the menu bar after the popover closes with the window open
- 6.28 ⌘A in the grid: Selects the same tiles; the file on show may jump to the first one
- 6.37 Switch to Icons; press arrows without clicking: Arrow keys do nothing until the person clicks the window once (the app is not active)
- 7.12 Choose a file; the viewer takes the keyboard: After Remote Files…, ←/→, F, G and Space do nothing until one click in the window (the app is not active)
- 7.34 Full-screen viewer (⌃⌘F, green button, Escape): ⌃⌘F is lost after the popover closes with the window open; More ▸ Full Screen and Escape still work
- 8.20 Document refreshes on change; remote polled every 3 s while the app is active: A remote document is not re-rendered while the app is not active; a click in the window activates it; local documents are unaffected
- 9.1 Edit ▸ Find… (⌘F) opens the find bar: ⌘F and the Edit item are lost after the popover closes with the window open, until the window becomes key again
- 9.10 Edit ▸ Find Next / Previous (⌘G, ⇧⌘G): Same loss as 9.1; the chevron buttons still work
- 9.13 Find on an image, video or empty reader focuses library search: Same loss as 9.1; the result is the same once the menu is present
- 10.11 Edit ▸ Search Library… (⇧⌘F): Same loss as 9.1
- 11.4 Edit ▸ Add Comment (⌥⌘M): Key lost as in 9.1; the right-click item and the capsule still work
- 11.10 ⌘Z / ⇧⌘Z undo typing in the field; Edit shows "Undo Typing" / "Redo Typing": Typing undo works; the "Undo Typing" / "Redo Typing" titles are absent after the popover closes with the window open
- 11.27 External change to the comments file shows: local checked each second; remote with the 3-second stat while active: A comments file changed on a host is not noticed while the app is not active (see 8.20)
- 12.6 Edit ▸ Undo Trash N Assets (⌘Z): Key and Edit item lost as in 9.1; the notice’s Undo link works for 7 s
- 13.3 View ▸ Parent Folder (⌘↑) or root menu ▸ Parent Folder: ⌘↑ is lost after the popover closes with the window open; the menu item is unchanged
- 13.5 Refresh (⌘R, footer, root menu) on a remote library: ⌘R can be dead after the popover has been used; the footer button and the root menu still work
- 15.1 App menu ▸ Plugins… opens the Plugins window (four plugin rows, map, inspector): Opens from the RelayBar menu or Settings; two more rows (Reconnect on Wake, Website Labels), another order, no ⌘W with the reader closed
- 19.3 Popover Remote Files…: reader comes forward on its start page, field focused, kept on the document during file operations, export or comment edit: The window may not come in front of the active app (the app is not made active); no installed reader or access grant is needed
- 20.6 Sidebar toggle button and ⌃⌘S; tooltip "Hide location sidebar" / "Show location sidebar": The button exists with other words ("Hide folders"); no ⌃⌘S
- 20.13 RECENT HOSTS: up to 8 recent hosts, rows with SSH host and "N recent path(s)", click expands or opens Add Path: Up to six hosts of every kind with "N recent paths"; the chevron or → expands a host and ← collapses it, but a click or Return opens Add Path…; no SSH host line
- 20.27 Toolbar Refresh / ⌘R "Refresh folder", spinner while refreshing: The button is in the folder column footer; ⌘R can be dead (see 13.5)
- 20.50 "All Files", Escape or ⌘[ returns to the browser with the row selected: Escape goes to the Icons grid, not to a list; no button, no ⌘[
- 20.51 ← / → in preview: previous / next previewable sibling: Same keys; they also step over files that have no preview
- 20.62 ⌘C / ⌘A in a Markdown preview: Works while the menu is installed; may be dead after the popover has been used (not tried)

## Different, wording or placement only

- 15.9 Click a map node: highlight, inspector with id, phase, Needs, Offers, "Turning this off also unloads": Map and inspector include RelayBar’s own features and prefixed ids for the reader’s
- 20.8 RECENT FOLDERS: up to 6 of 16, folder name, path truncated from the start, SSH host if several, active root filled, workspace-root dot: Four folders (this Mac and hosts together, newest first) before Show All…; the files last read are in Recent Files above them; the last folder open is listed first, not highlighted
- 20.10 Right-click a recent folder ▸ Open / Remove from Recents: The menu has no Open (a click opens); Remove from Recents works on the row
- 20.11 "Show All Recent Folders…" / "Show Less" when more than six: Appears from the fifth folder, not the seventh
- 20.14 Host row nested path rows, "Show All Paths…" / "Show Less": An expanded host lists all its recent paths under it, including those also in Recent Folders; no Show All Paths…
- 20.16 Up/Down with sidebar focus moves focus, never connects: Arrows move the row selection of the start page; the sidebar no longer exists
- 20.18 Return/Enter on a focused sidebar item activates it: Same idea on the start page's selected row; Return on a host row opens Add Path… instead of expanding it (→ expands)
- 20.31 Toolbar "Upload…" (tooltip "Upload a file"): open panel, replace alert, strip: Same dialogs; reached from the File menu or the root-row menu, with no toolbar button
- 20.67 Right-click in a Markdown preview: menu without navigating, window-opening, download or copy-link items: WebKit’s own menu, link items included, shows with Add Comment on top; navigation is still cancelled
