# Task 094: Quick Open, and a search field that draws correctly

Status: Active
Depends on: Tasks 090, 091 and 093

## Outcome

Command-O opens one palette for going anywhere: type a few letters of a file's name to jump to it in the library on show, local or on a linked host, or pick a recent folder or choose a new one. The library search field draws its glyph and its text side by side in the installed app.

## Cause

- In the installed build the library search field draws its placeholder underneath the magnifier glyph. It is an unbezelled `NSSearchField`, whose text area is not reliably inset for its own search button; the off-screen snapshots did not show the fault.
- Command-O presents a sheet that can only choose a folder. Jumping to a file by name means opening the library search, which is built for words and content and keeps a results list, not for a quick jump.

## Delivery Boundary

Included: `Apps/Frame`; one fuzzy rule added to the shared matcher in `Packages/AppComposition`; one additive bridge operation for a host's file names in RelayBar's broker and helper, behind the capability list; the system specs, the ledger and build numbers as needed.

Excluded: creating files from the palette; searching headings, text or commands from it (Command-Shift-F remains the text search); opening in a second window; a names index kept on disk; the mobile app, whose File Search keeps its present rule.

## Work

1. **Search fields.** The library search field and the find bar's field are one component: a plain text field with Frame's own magnifier glyph before it and its own clear button after it, laid out by Frame and not by a search-field cell. The glyph, placeholder, typed text and clear button never overlap, focused or not, in light and dark, at the library column's narrowest width. The identifiers the typing guard uses, the focus requests, Escape and Down Arrow behave as now.
2. **The palette.** Command-O (File ▸ Open Quickly…, and Open… in the root row's menu) shows a panel over the window, centred near the top, about 560 points wide: a field with the placeholder "Open a file or folder", a list, and one line of key hints. It replaces the folder-chooser sheet. File ▸ Open Folder… (Command-Shift-O) goes straight to the macOS folder panel.
3. **Empty field.** Recent files of the library on show, newest first, up to ten. Then Folders: recent local folders and the remote folders RelayBar offers, with their existing unavailable, loading and error states and Remove from Recents. Then two actions, Choose Folder… and Browse in RelayBar…. With no library open only Folders and the actions appear.
4. **Typing.** Files of the library on show whose name or path matches, then folders of the library, then recent and remote folders whose name matches. Matching extends the shared rule: the query is split on spaces, case and diacritics are folded, and every part must appear in the name or path either as typed or as its letters in order (so `rpmd` finds `report.md`). Order: the shared rule's four tiers for parts found as typed, then letters in order within the name, then within the path; inside a tier recent files first, then shorter names, then newer files. The matched letters are emphasised. Up to 50 rows per section; the list scrolls.
5. **Keys and pointer.** The first row starts selected. Up and Down move, Return or a click opens, Escape or a click outside closes, and the focus returns to where it was. A file opens in Files mode by the route a search result takes, so a folder never listed is fine; a folder becomes the folder on show; a recent or remote folder opens as a library. The field is its own kind for the typing guard: nothing typed in it reaches a single-key shortcut, and closing it leaves the focus where Backspace deletes nothing.
6. **Recent files.** Frame remembers the last twenty files shown in each library, local or remote, in its preferences, and drops a library's list with the library. A recent file that no longer exists is left out.
7. **Names on this Mac.** The palette uses Task 090's scan, starting it when the palette first opens. Rows appear as the scan delivers folders, with a line "Indexing… N files" until it finishes and the scan's limit and skipped-folder notices after. Matching runs off the main actor.
8. **Names on a host.** A new read-only operation, announced in the capability list, returns every file and folder path under the library root in one bounded helper run: no symlinks, dot names, managed Archive, companions or skipped folders; at most 3,000 folders and 20,000 files, within the helper's time and output limits, with a notice when it stopped early. Frame fetches it when the palette first opens on a host library, keeps it for the session, fetches it again when it is five minutes old or after Refresh, and matches locally. Folders already listed are matched at once while it loads ("Indexing host…"). With a RelayBar that lacks the operation the palette matches listed folders only and says "Update RelayBar to find files in every folder".
9. **Tests and records.** Shared fixture cases for the fuzzy tiers and the emphasised ranges. Palette tests for each section, the order, the keys, opening each kind of row, the typing guard, recents and a missing recent file, the scan line, and 100,000 names without holding the main actor. Helper and broker tests for the names operation's bounds, skips and refusals, and wire tests against a peer without it. Frame tests for the host index, its refresh and the older-peer line. Geometry tests for the search fields in both appearances and at the narrowest column. Snapshots of the palette (empty, typing, no matches, indexing, host) and of both fields, looked at in light and dark. Update the Frame, composition and security system specs, the ledger and the unreleased notes.

## Acceptance

- In the installed app the library search field shows the glyph, then "Search", with no overlap, in light and dark, focused and not.
- Command-O, a few letters of a file three folders down that was never expanded, Return: the file is on show, in a local library and in one on a linked host.
- With an empty field the palette lists the files last read in this library and the recent and remote folders; choosing a folder opens it; Choose Folder… opens the macOS panel.
- `rpmd` finds `report.md`, ranked below a file whose name contains `rpmd` as typed.
- Typing every single-key shortcut in the palette, closing it and pressing Backspace changes no file.
- A host library larger than the limits still finds files within them and says the index is incomplete.
- Frame from this task with a RelayBar from before it browses, searches and comments as before and shows the update line in the palette.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean.

## Manual evidence

The search field's drawing and the palette's focus behaviour are checked by the owner in the installed app, because the fault did not show in off-screen snapshots.
