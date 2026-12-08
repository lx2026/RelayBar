# Task 111 verification — The start page leads with the field

Branch `feat/start-page-layout`, 2026-12-08. Everything below was run off screen on the owner's Mac: no visible or key window, no app activation, no pointer or key events sent to the screen. Nothing was installed and the installed app was not started; the interface check was not run. The acceptance lines that need the installed app are open (see the end).

## What was built

| Work item | Where |
| --- | --- |
| 1. The field leads; no title | `StartPageView` (field at the top of a 600-point column, the same place whatever the page lists) |
| 2. Recent Files above Recent Folders, with the folder each file is in | `StartPage.content` (two files from each folder, newest folder first, up to eight) |
| 3. Where a folder lives follows its name; one list, newest first, both kinds among the first four | `QuickOpenRowView` (name, host tag, path on one line); `StartPage.ordered`, `StartPage.firstShown`; RelayBar's history keeps `openedAt` per folder and hands it over in `HostCatalog.opened` |
| 4. Unavailable folders dimmed and last | `StartPage.ordered`, `QuickOpenRow.unavailable` |
| 5. Recent Hosts say how many recent paths | `StartPage.content` ("1 recent path", "N recent paths", nothing with none) |
| 6. A bar at the bottom with Add Path…, Open Folder… and the key hints | `StartPageView` (fixed bar under a divider; the list scrolls above it) |
| 7. Contains before letters-in-order; letters-in-order only while fewer than five names contain the text | `SearchMatching.quickMatches` in `Packages/AppComposition`, used by the start page, the Open Quickly palette and the mobile app's File Search |
| 8. Sizes | Pictures at 960 × 640 and 1600 × 1000; nothing clipped, the list scrolls under the field |
| Palette over a folder | Same row view; folder rows from the start page's builder and order; same rule while typing |
| Mobile | iPhone Recent rows now show the folder a file is in after its name; File Search follows item 7. Items 4 and 5 have no mobile surface (recorded in `ux-parity.md`) |

## Tests

`./scripts/test.sh all` (warnings are errors), exit 0:

| Package | Result |
| --- | --- |
| scripts | 21 tests, OK |
| RelayTransport | 47 passed |
| AppComposition | MarkdownRenderingTests 57 (2 skipped), DocumentReviewTests 8, CompositionTests 86 (2 skipped); 0 failures |
| RelayBar | 385 (33 skipped), 0 failures |
| Reader | 377 (12 skipped), 0 failures |
| Mobile | MobileCoreTests 6 XCTest and 78 Swift Testing tests passed; WebViewCheck 11 PASS, 0 FAIL |

The skipped tests are the existing opt-in suites (live host, snapshots and similar), skipped as before.

`./scripts/test.sh parity`: 2 definitions outside AppComposition, 36/36 shared fixture cases, 40 ledger rows, 0 rows to fix. `git diff --check`: clean.

New or changed tests:

- `SearchMatchingTests.testLettersInOrderGiveWayToNamesThatContainTheText`: typing "note", "Insurance quote estimate.pdf" (letters only scattered) ranks after "notes.md"; with five names containing "note" it is left out; a path-only match always stays.
- `FileSearchTests.lettersInOrderGiveWayToNamesThatContainTheText` (mobile): the same case through File Search.
- `QuickOpenTests.testPaletteListsNamesThatContainTheTextBeforeScatteredLetters`: the same case in the palette over a folder.
- `StartPageTests.testTypingPutsNamesThatContainTheTextFirst`: the same case on the start page, across files and folders.
- `StartPageTests.testFoldersAreOneListNewestFirstWithBothKindsShown`, `testRecentFilesComeFromEveryFolderNewestFirst`, `testOrderLimitsMatchingAndSections`: order, the first four, host counts, each row's place and its VoiceOver label.
- `StartPageTests.testKeyboardMovesThroughFilesFoldersAndHosts`: in the mounted page, ↓ to the last row (a host) and ↩ opens Add Path… for that host, whose ↩ opens a folder on it; then ↓ past the files to the first folder and ↩ opens it. Keys go through the field's own key handling, as AppKit's field editor sends them; no event reaches the screen.
- `StartPageTests.testStartPagePictures`: also checks that the bar's top edge (read from the picture's pixels) and the field's place are the same in every picture of one size: as opened, all shown, typing with matches and with none.
- `RemoteFilesTests.testRecentLocationsPersistDeduplicateAndStayBounded`: RelayBar keeps when each folder was opened, newest first, across a reload.

## Pictures

Made with `READER_SNAPSHOT_DIR=<repo>/.build/task-111/pictures swift test --package-path Apps/Reader --filter StartPageTests`, in windows placed off screen. They stay under `.build/task-111/pictures/` and are not committed. Each is in light and dark:

- `start-111-many-{960x640,1600x1000}`: six folders on this Mac (one unavailable), four on two hosts, three hosts, files remembered in most folders.
- `start-111-show-all-…`: the same with all recent folders shown; the unavailable folder is last and dimmed.
- `start-111-typing-note-…`: "note"; names that contain it first, then two letters-in-order matches (fewer than five names contain it).
- `start-111-no-matches-…`: "zzqq".
- `start-111-few-…`: one folder on this Mac with one file, one host folder, one host.
- `start-111-none-…`: first run, nothing remembered.
- `start-111-palette-…`: the Open Quickly palette over a folder.

Looked at by me: the field and the bar sit at the same place in every picture of a size; text is not clipped; long paths are shortened in the middle. One fault was found and fixed: once the list scrolled, its column sat 8 points left of the field because the scroller took room; the scroller is now the overlay kind, as elsewhere in the reader.

## Departures from the mock

- File places are full paths (`~/Downloads/relaybar-comment-test`), as folder rows show theirs, rather than the mock's "Downloads / relaybar-comment-test".
- Names are in the regular weight, not bold, so the emphasised letters of a match stay visible.
- The bar's buttons line up with the column rather than with the window's edge.
- The mock shows five folders before Show All; four are shown, as before, since the spec names no change.

## Not proven here

- Anything in the installed app: the interface check's pictures, the signature and Gatekeeper, and the owner's look at the pictures (the spec's first and third acceptance lines).
- Real keys and a real pointer. The keyboard line was exercised through the field's key handling in a window off screen, not with key events from the keyboard; clicking a row was not exercised.
- VoiceOver. Each row's label (name, host, place) is tested in the model and set on the row. SwiftUI builds no accessibility tree off screen without an assistive client, so the order VoiceOver reads and full keyboard access with Tab are unproven.
