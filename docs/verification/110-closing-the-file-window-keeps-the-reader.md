# Task 110 verification — Closing the file window keeps the reader

Branch `fix/close-keeps-reader`, 2026-12-08. Everything below was run off screen on the owner's Mac: every window was a quiet one far outside the screens, never key; no app was activated, no Dock icon was shown and no pointer or key event reached the screen. Nothing was installed or notarized, the installed app was not started and `--check-interface` was not run. The acceptance lines that need the installed app are still open (see the last section).

## What closing does now

Closing the window (⌘W, the red button, File ▸ Close) calls `RelayBarComposition.readerWindowClosed()`: the window and its views go, RelayBar leaves the Dock and its menu bar goes, as before, and the reader's session, store, features and broker stay mounted until RelayBar quits. Quitting calls `endReader()`, the shutdown the window's closing used to start. The separate reader app's window and app delegate at `5193d0c` were the reference: closing its library window left the app, its store and its work running, and opening the app again returned to the selected file.

## Work items and their evidence

| Work | What was built | Evidence |
| --- | --- | --- |
| 1 Close hides | `readerWindowClosed()` replaces the shutdown on close; `readerWindowOpen` tracks the window; `reopenReader()` needs an open window | `ClosingTheFileWindowTests.testClosingKeepsTheReaderAndRemoteFilesReturnsToTheFolderAsItWasLeft` (policy `.accessory`, menu removed, same session, reader node still mounted); `ReaderHostTests.testTheReaderWindowFollowsTheRulesAndTunnelsKeepRunning` |
| 2 Kept while closed | Nothing is released but the window's views; the store keeps everything | the same test compares folder, selected file, view mode, Select mode and its checked files, Source, find text and find bar, library search text and the undo count before closing, while closed, on the start page and after returning; `testACommentBeingWrittenComesBackAsItWas` keeps an unsaved comment's text |
| 3 Work goes on | Nothing is cancelled on close. A notice waits while the window is closed or the start page covers the folder (`isWindowShown`, `startNoticeTimer`); video pauses (`PlaybackController.pause()`), the page's own media pauses, remote documents are not polled, the full-screen viewer ends | `testAnExportFinishesWhileClosedAndItsNoticeWaits` (closed the moment the export starts; the copy is byte-identical; the notice is still there after its time has passed twice over, and goes only after the folder is on show); `testAPendingRemoteDeleteReachesTheHostWhileClosed`; `ReaderHostTests.testClosingTheWindowKeepsTheSessionAndEndingTheReaderStopsItsWork` (a held remote listing is not cancelled by the close, and is by ending the reader); `RedesignTests.testClosingTheWindowPausesPlaybackAndKeepsThePlayer` |
| 4 Coming back | `showStartPageKeepingLibrary()` puts the start page over the kept folder (`startPageCoversLibrary`); the folder is first in the list by the existing "last on show" rule; choosing it or one of its recent files returns to it as it was left; anything else opens as before. While the start page covers the folder, its menus and keys act on nothing behind it | `testClosingKeepsTheReaderAndRemoteFilesReturnsToTheFolderAsItWasLeft` (first row is the folder; Find, Search Library, Delete, Undo, Export, Refresh and Contact Sheet are off; Open Quickly focuses the field; opening the row changes nothing it had); `testAnotherFolderFromTheStartPageReplacesTheKeptOne`; `testACommentBeingWrittenComesBackAsItWas` |
| 5 Quit | `stop()` calls `endReader()` whether the window is open or closed; Quit RelayBar's question while a tunnel runs is unchanged | `testQuittingWithTheWindowClosedShutsTheReaderDown`; `ReaderHostTests.testQuitShutsTheReaderDownFirstThenRelayBarWithinTheDeadlinesAndRepliesOnce`; `testQuitFromTheMenuAsksOnceOnlyWhileATunnelRuns` |
| 6 Rows | `reader-behaviours.md` rows 1.5, 1.6, 3.7, 8.4, 9.12, 12.3, 12.6, 13.18, 15.6, 19.10 and 20.4 and the counts; the interface check gains point `closed` with: closing leaves no Dock icon; Remote Files… shows the start page with the folder first; Return opens it as it was left; close and reopen and see Source still chosen; close, reopen and undo a Trash with ⌘Z; close during an export and see it finish; its notice on return | `InterfaceCheckTests.testTheClosedWindowRowsJudgeWhatTheReaderKeeps` runs the rows' judgements on the reader driven off screen. The rows themselves were not run |
| 7 Memory | Measured; nothing large left to release (below) | `ClosedWindowFootprintTests` |
| 8 Specs | `reader.md` (new "Closing the window" section), `application-shell.md`, `composition.md`, `process-lifecycle.md`, `security-boundaries.md`, `verification.md`, `ux-parity.md` | this change |

## Memory

`RELAYBAR_FOOTPRINT_SECONDS=60 swift test --package-path Apps/RelayBar --filter ClosedWindowFootprintTests`. The test writes 5,000 files to a temporary folder (4,000 Markdown notes, 1,000 PNG pictures of 256 × 256), opens them in the reader with its window off screen, shows a note in the viewer and then the contact sheet, closes the window and reads the test process's physical footprint (`task_vm_info.phys_footprint`, Activity Monitor's Memory column) every second for 60 seconds. The folder is removed afterwards. The figure was steady from the fifth second, so 60 seconds stood in for the spec's ten minutes.

| | Before (`ae33df8`, closing ended the reader) | After (this branch, the reader kept) |
| --- | ---: | ---: |
| Before the reader opened | 12 MB | 12 MB |
| Window open, 5,000 files listed | 71 MB | 71 MB |
| Window closed, 1 s | 40 MB | 42 MB |
| Window closed, 60 s (last ten seconds) | 39 MB (39–39) | 42 MB (42–42) |

Keeping the reader costs about 3 MB in the process. The window's views, with the contact sheet's drawn thumbnails, already go with the window, which is most of the 29 MB the open window adds, so nothing else was released. Not measured: WebKit draws documents in its own process, which stays alive with the kept web view and is not in these figures; and the test process is not the app (it carries XCTest).

## Tests changed

- `ReaderHostTests.testTheReaderMountedAndUnmountedFiftyTimesLeavesNothingBehind`: closing the window now keeps the reader, so each round checks that it is kept and then ends it with `endReader()`, as quitting does.
- `ReaderHostTests.testTheReaderWindowFollowsTheRulesAndTunnelsKeepRunning`: after ⌘W the reader is the same session and the window is closed; it is ended with `endReader()`.
- `ReaderHostTests.testOpeningRelayBarAgainOpensTheClosedReaderOnItsStartPage`: opening RelayBar again after the window closed brings back the same reader in a new window on its start page, not a new reader.
- `ReaderHostTests.testEachWayOfAskingForTheFileWindowIsLogged`: closes the window instead of ending the reader before the second reopen.
- `ReaderHostTests.testClosingTheReaderEndsItsSessionAndStopsItsWork`, now `testClosingTheWindowKeepsTheSessionAndEndingTheReaderStopsItsWork`: the transfer goes on and the broker stays while the window is closed; ending the reader stops it.
- `ReaderHostTests.testReaderSettingsChangeWhileTheReaderIsClosedAndOpen` and `PluginsWindowSnapshotTests`: call `endReader()` where they called `closeReader()`.

## Checks

- `./scripts/test.sh all` (warnings are errors), exit 0: RelayTransport 57 tests, 2 skipped; AppComposition 86, 2 skipped; RelayBar 394, 34 skipped; reader 378, 12 skipped; mobile 6 XCTest and 47 Swift Testing tests; no failures. RelayBar and the reader were run again after the last code change, with the same counts and no failures. The skips are the existing opt-in tests (snapshots, live hosts, measurements) and `ClosedWindowFootprintTests` without its variable.
- `./scripts/test.sh parity`: 40 ledger rows, 0 rows to fix.
- `git diff --check`: clean.
- New tests: `ClosingTheFileWindowTests` (7), `InterfaceCheckTests.testTheClosedWindowRowsJudgeWhatTheReaderKeeps`, `RedesignTests.testClosingTheWindowPausesPlaybackAndKeepsThePlayer`, and the opt-in `ClosedWindowFootprintTests`.

## Open

- Every acceptance line that needs the installed app: the interface check's `closed` rows and "closing the window leaves no Dock icon" have not been run, so no row of `reader-behaviours.md` is proven by them. No key, click, menu or screen claim above is proven; each comes from code run off screen.
- Pausing a document page's own sound or video (`pauseAllMediaPlayback`) has no test.
- The memory figure with the window closed for ten minutes, and in the installed app rather than a test process.
