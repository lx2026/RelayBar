# Task 109 verification — The file window does what the Remote Files window did

Branch `fix/remote-files-window-parity`, 2026-12-08. Everything below ran off screen on the owner's Mac: no visible or key window, no app activation, no pointer or key events sent to the screen. Hosts are the repository's fixtures; no live host was used. Nothing was installed, notarized or published, the installed app was not started and the interface check was not run. Every acceptance line that needs the installed app is therefore still open.

The reference is the Remote Files window at commit `5193d0c` (`RemoteFilesModel`, `RemoteFilesView`).

## Items

| Item | What proves it | Unproven |
|---|---|---|
| 1 A path to a file opens its folder with the file on show | `RemoteFilesWindowParityTests.testAddPathToAFileOpensItsFolderWithTheFileOnShow` (the folder is listed once) | The interface check names it as needing a host. The old window listed only that file; the spec's folder-with-the-file is followed |
| 2 Add Path… keeps a failed try | `testAddPathKeepsWhatIsOnShowUntilThePathOpensAndReturnsTheReason`; `StartPageTests.testAddPathSheetKeepsAFailedTryWithItsReason` drives the real sheet; picture `add-path-error` | Spinner while connecting is seen only in code; needs a host in the check |
| 3 Add Path… over a folder | `testAddPathOpensOverAFolderOnShowFromTheFileMenu` (File ▸ Add Path… enabled over a folder; folder kept) | The sidebar folder menu's item has no test of its own; needs a host in the check |
| 4 Back and ⌘[ | `testBackStepsThroughTheFoldersOpenedThenToTheStartPage`, `testBackWhileAFolderIsBeingReadCancelsIt`; check row "⌘[ goes back to the folder before", judged by `InterfaceCheckTests.testTheRemoteFilesWindowRowsJudgeWhatTheFileWindowShows`; pictures `folder-header`, `tree-and-back` | Back cancelling a read needs a host in the check |
| 5 Row menu and accessibility actions; delete announced | `testARowOffersOpenExportOrDownloadAndDeleteAsMenuAndAccessibilityActions`; check row "a file row offers Open, Export, Move to Trash", its judgement tested on the real tree | Download Folder… on a host row needs a host in the check; a real right-click was not made |
| 6 ⌘↓ and double-click with no preview | `testCommandDownOpensTheRowAndAFileWithNoPreviewOffersExport`; check row "⌘↓ opens the folder row", its judgement tested with a key event handed to the tree directly | The double click is not in the check: the check's folder has no file without a preview |
| 7 ⌘Z undoes a remote delete | `testCommandZUndoesARemoteDeleteWhileItsNoticeIsUp` | Needs a host in the check |
| 8 Reveal in Finder after an export | `RemoteTransferTests` reveal assertions; check row "its notice offers Reveal in Finder", judgement tested | — beyond the check not being run |
| 9 Percentage and bytes; video fetch Cancel | `testCopiesAndFetchesSayTheirPercentageAndBytes`, `testAVideoBeingFetchedCanBeCancelled`, `TransferSnapshotTests`; pictures `video-fetch`, `reader-100-strip-*` | Needs a host in the check; the video picture has no progress line because the fixture reports none |
| 10 A failed folder: Remove from Recents, Dismiss; 75 s | `testAFolderThatFailsOffersRemoveFromRecentsAndDismiss`, `testDismissOnTheFirstFolderThatFailsGoesToTheStartPage`, `testAnUnavailableFolderOfThisMacCanBeRemovedFromRecents`, `testAListingGivesUpAfterSeventyFiveSecondsWhileOtherJobsWaitLonger`; picture `folder-failed` | Needs a host in the check |
| 11 Size and date in the tree; path in the header | `testTheTreeShowsDateAndSizeWhenWideAndTheHeaderShowsThePath`; check rows "the folder header shows the folder's path" and "a file row gives its date and size", judgements tested; pictures `tree-row-420`, `tree-row-220`, `folder-header` | In the default sidebar width the date and size are left out (the row says so); the check reports which |
| 12 Host rows expand; Clear Recent Locations…; the note | `StartPageTests.testAHostExpandsToItsRecentPathsWithRightAndLeft`; picture `host-expanded` | A click or Return on a host still opens Add Path… (see Conflicts); the check has no hosts |
| 13 The popover hint | `PopoverPresentationTests.testRemoteFilesHelpAndHintReadAsBeforeTheStartPage`; check row "Remote Files… has its hint", judgement tested | Whether SwiftUI reports the hint as accessibility help is not known until the check runs |
| 14 Plugins window minimise; a plugin selected before the window opens | `PluginTests.testAReaderPluginIsSelectedOnTheMapBeforeTheFileWindowOpens`, the Plugins style-mask assertion; check row "Plugins can be minimised", judgement tested on the real window | The map selection is not in the check |
| 15 512 MiB video limit | `ReaderSessionTests` (a 600 MiB take is refused), `ReaderTransferTests` `originalLimit` assertions | Nothing a person sees until a large video is played from a host |
| 16 A refused link's notice | `testARefusedLinkSaysWhyInTheRemoteFilesWindowsWords`, `testALinkToAFileThatIsNotThereShowsANotice` | A click inside the web view is not in the check |

## Interface check rows added

`InterfaceCheckDriver` gained, at point `opened`, "Remote Files… has its hint"; at `settings`, "Plugins can be minimised"; at `export`, "its notice offers Reveal in Finder"; and a `files` point after `returned` with "the folder header shows the folder's path", "a file row gives its date and size", "a file row offers Open, Export, Move to Trash", "⌘↓ opens the folder row" and "⌘[ goes back to the folder before". It names ten more rows as skipped and unproven, because they need a host or a click inside the web view. `InterfaceCheckTests.testTheRemoteFilesWindowRowsJudgeWhatTheFileWindowShows` runs each new judgement off screen before and after its step. The check itself was not run.

## Conflicts

- Item 12 against the start page of Task 111: in the Remote Files window a click or Return on a host expanded it; on the start page a click or Return on a host opens Add Path… for it, which the start page's tests rely on. Both are kept: the host expands with its chevron or →, and a click or Return still opens Add Path…. Rows 20.13, 20.14 and 20.18 stay Different.

## Old window behaviour the spec did not list

- The old window could delete any file; the reader deletes only documents and media, so a row's menu offers no delete for other files.
- An expanded host in the old window left out paths already shown and offered Show All Paths…; the start page lists all of a host's paths.
- Rows 20.50 (⌘[ from a file back to the list with the row selected) and 20.51 (← and → stepping only between previewable files) are outside the Work items and stay Different.
- Row 20.6: ⌃⌘S toggled the sidebar; the reader has no such key.

## Pictures

Made with `READER_SNAPSHOT_DIR=.build/task-109/pictures`, light and dark, not committed: `task-109-add-path-error`, `task-109-folder-failed`, `task-109-folder-header`, `task-109-host-expanded`, `task-109-tree-and-back`, `task-109-tree-row-420`, `task-109-tree-row-220`, `task-109-video-fetch`, and `reader-100-strip-*` for the transfer strip. Looking at them found one fault, fixed in `1712b1c`: the last letter of a tree row's date and size was clipped. The standalone tree-row pictures draw on no window background, so the dark ones show pale text on white; that is the picture, not the app.

## Runs

`./scripts/test.sh all` (warnings are errors), 2026-12-08, exit 0, no failures:

| Suite | Tests | Skipped |
|---|---:|---:|
| `scripts/tests` (Python) | 21 | 0 |
| Packages/RelayTransport (Swift Testing) | 47 | 0 |
| Packages/AppComposition: MarkdownRenderingTests, DocumentReviewTests, CompositionTests | 57 + 8 + 86 = 151 | 4 |
| Apps/RelayBar: RelayBarTests | 397 | 34 |
| Apps/Reader: ReaderKitTests | 398 | 13 |
| Apps/RelayBarMobile: MobileCoreTests (XCTest) and Swift Testing | 6 + 78 = 84 | 0 |
| Apps/RelayBarMobile: WebViewCheck | 11 checks passed | 0 |

The skipped tests are the opt-in ones (live host, footprint, pictures); none was skipped for this task. The pictures were made separately with `READER_SNAPSHOT_DIR` set (`RemoteFilesWindowParityTests`, the two `StartPageTests` above and `TransferSnapshotTests`, all passing). `InterfaceCheckTests` passed three runs in a row.

`./scripts/test.sh parity`: 2 definitions, 36/36 fixture cases, 0 rows to fix. `git diff --check`: clean.

The first full run failed one Python test: `test_parity` allowed only `Same` and `Different on purpose`, though AGENTS.md lets a row rest at `RelayBar only` while an active task closes it. The test now checks that rule: such a row must link a task spec that is directly in `docs/task-specs/`. The three `RelayBar only` rows name [Task 117](../task-specs/117-the-mobile-app-gets-what-task-109-brought-to-relaybar.md).
