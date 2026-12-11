# Task 100 verification

The task was delivered in three packages: upload, download, delete with Undo, hosts and JSON in the reader (commit `9843080`, with the shared JSON rule in `436f97a`); the reader on a host without Python 3 (commit `b4536ae`); and the removal of the Remote Files window with the records (this change). Nothing was notarized, installed or published by the packages.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| Each ability in items 1 to 6 works in the installed app on a live host. | Item 1, upload: `RemoteTransferTests` in the reader (`testUploadPutsTheFileInTheFolderOnShowThenSelectsIt`, `testUploadOverAFileOfTheSameNameAsksFirstAndNeverReplacesAFolder`, `testCancelStopsTheTransferAndSaysSo`, `testAFailedUploadStaysInTheStripWithRetry`) and `ReaderTransferTests` in RelayBar against the real service (`testUploadAddsAFileReportsItsBytesAndRefusesANameThatIsTakenUntilReplacing`, `testUploadIntoAFolderRelayBarHasNotListedListsItOnceFirst`, `testCancellingAnUploadStopsItAndAFailedOneCanBeSentAgain`). Item 2, download: `testDownloadFolderCopiesTheFolderOnShowWithNoTotal`, `testExportExactCopyCopiesAFileOverTheViewingLimit`, `testDownloadCopiesAFileAndAFolderWithTheRealServiceAndNoTotalForAFolder`, `testCancellingADownloadLeavesNoPartialFile`, `testExportExactCopyTakesAFileOverTheViewingLimitBySize`. Item 3, no Python 3: `NoPythonHostTests` (eleven tests: SFTP listing remembered per session, the 10,000-entry limit, originals for documents and images, upload, download, delete with Undo, the notice once with the helper's controls disabled, the shell's own words for a missing Python, a helper failure that stays an error, SFTP failing too, and the snapshots) and `LiveLoopbackTests.testLiveHostWithoutPythonListsFetchesAndDeletesOverSFTP`. Item 4, hosts and history: `testOpeningAFolderIsRecordedOncePerOpen`, `testAddSSHHostAndRemoveSavedHostGoThroughRelayBar`, `testAddSSHHostChecksAsTheWindowDoesAndASavedHostCanBeRemoved`, `testOpeningAFolderIsRecordedInRelayBarsHistory`; removing RelayBar's recent folders, which the window could do: `StartPageTests.testRemoteRecentsCanBeRemovedOneAtATimeOrCleared` (the folder and the files remembered in it go, a catalog read again does not bring it back, clearing leaves saved hosts and this Mac's folders) and `ReaderTransferTests.testRemoveFromRecentsAndClearRecentLocationsChangeRelayBarsHistoryForGood` (through the in-process session; a catalog made again from the same defaults, as at RelayBar's next launch, has neither). Item 5, delete: `DeleteAndNavigationTests` (`testRemoteDeleteWaitsWithUndoThenSendsTheBatchAndPairOnce`, `testUndoDuringTheWaitRestoresEveryPendingItemAndDeletesNothing`, `testSecondDeleteJoinsThePendingSetAndRestartsTheWait`, `testLeavingTheLibraryDuringTheWaitDeletesNothing`, `testClosingTheReaderDuringTheWaitDeletesNothing`). Item 6, JSON: `JSONDocumentTests` (sorted keys and colour, the 2 MiB edge, invalid JSON as text, find counted once, snapshot) and `MarkdownRendererTests.testWholeJSONFileMatchesTheHighlighterInOnePass`. Snapshots: `TransferSnapshotTests.testStripAndUndoNotice` and `NoPythonHostTests.testWritesTheNoPythonHostSnapshots`, light and dark. The loopback host runs the live suite below. | Passed in tests and on the loopback host. The installed app is recorded under Installed app. |
| No Remote Files window exists in the code or the installed app; Remote Files… opens the start page. | The window's view, model, controller, feature node `remote.files` and its preview children are deleted (files listed under Removed). `ReaderHostTests.testRemoteFilesShowsTheStartPageAndLeavesWorkInProgressAlone` and `testOpeningRelayBarAgainOpensTheClosedReaderOnItsStartPage` pass, and the feature-id lists in `ReaderHostTests` have no `remote.files`. A byte search of the built `.build/RelayBar.app` for `RemoteFilesModel`, `RemoteFilesView`, `RemoteFilesWindowController`, `Upload and Download`, `Open in Viewer`, `MarkdownPreviewView`, `HTMLPreviewView`, `RemoteVideoPreview`, `RemotePreviewPlugin` and `remote.files` finds nothing. | Passed in the code and the built bundle; the installed app is recorded under Installed app. |
| Production code in RelayBar and the reader together is at least 4,000 lines smaller than before the task, and test code is smaller too. | See Line counts: production 37,049 → 31,817 (−5,232); tests 32,780 → 28,457 (−4,323). | Passed. |
| The suites, parity and `git diff --check` pass. | See Commands. | Passed. |

An older preference document that still holds `previews` loads without complaint and loses the key at the next save: `CompositionTests.testADocumentThatStillHoldsPreviewLimitsLoads`.

## Labels added or moved

No label was invented. Each one the reader gained came from the window or from RelayBar's own messages.

| Label | Where it is now | Origin | Package |
|---|---|---|---|
| Upload… | File menu, a remote folder's sidebar menu | Remote Files window | A |
| Download Folder… | File menu, a remote folder's sidebar menu | Remote Files window | A |
| Export Exact Copy… beside Retry where the reader stops at its viewing limit | Document view | The reader's existing command | A |
| Uploading, Uploaded, Downloading, Downloaded, Canceling, Canceled, Couldn’t upload, Couldn’t download (each with the file's name) | The reader's operation strip, with bytes, Cancel and Retry | Remote Files window's transfer strip | A |
| Choose a file to upload; Choose where to download … | Open and save panels | Remote Files window | A |
| Replace “…” on the remote server? with its two sentences on staging; Replace “…”? with its sentence on keeping the folder | Confirmations | Remote Files window's model | A |
| RelayBar will not replace a remote folder or symbolic link. | Upload error | RelayBar's remote file errors | A |
| Return to the original remote folder and choose Upload again. | Retry after the folder on show changed | Remote Files window's model | A |
| Add Host…, Add SSH Host, Add Host, Name · Optional, SSH host | Add Path… sheet and its host sheet | Remote Files window's Add SSH Host sheet | A |
| Remove Saved Host…, Remove this saved host?, Its recent paths are removed. Forwarding profiles and SSH config will not change., Remove Saved Host | A host row on the start page | Remote Files window | A |
| Deleting … with Undo | The reader's notice during the five-second wait | Remote Files window's delete wait; Undo is the reader's existing word | A |
| This host has no Python 3. Search covers names in loaded folders only. Comments, archive and thumbnails are unavailable. | One notice per host | New sentence, accepted with package B | B |
| Remove from Recents on a remote folder | Its context menu on the start page and in the palette | The window's recent folders; the reader's own word for its local recents | C |
| Clear Recent Locations…, Clear all recent remote paths?, Saved hosts, forwarding profiles, and SSH config will not change., Clear Recent Locations | A remote folder's context menu and its confirmation | Remote Files window's Recent Folders menu and confirmation | C |
| Upload and Download… | Removed from the start page | — | C |
| Open in Viewer | Removed with the window | — | C |

## Removed

RelayBar sources: `RemoteFilesView.swift` (2,356 lines), `RemoteFilesModel.swift` (2,039), `MarkdownPreview.swift` (527), `HTMLPreview.swift` (275), `RemotePreviewPlugins.swift` (161), `RemoteFilesWindowController.swift` (134), `RemoteVideoPreview.swift` (21). From the files that stay: the DEBUG preview arguments and window wiring in `RelayBarApp.swift` (−386), the preview-limit preferences and their accessors in `RelayBarComposition.swift` and `RelayPreferences.swift`, the Previews section of Settings' General pane (−102), the window-only preparation paths and upload variant in `SFTPRemoteFileService.swift` (−224 net), the picker sources, preview kinds and the window's error cases in `RemoteFile.swift` (−83), and the picker's catalog helpers in `RemoteServerCatalog.swift`; its `removeRecentLocation` and `clearRecentLocations` stay, now reached through the broker's `removeRecent` and `clearRecents`. The Xcode project no longer lists the seven files or links `MarkdownRendering` into the app target.

Reader sources: `ReaderHost`, `ReaderHostActions`, `LibraryStore.openRemoteFiles`, the start page's Upload and Download…, Quick Open's browse row, and `DocumentHTML.jsonLimit` (the JSON page reads `MarkdownRenderer.jsonByteLimit`).

Tests: `MarkdownPreviewTests.swift` (551), `HTMLPreviewTests.swift` (135), `PreviewPluginTests.swift` (109), `RemoteSidebarFocusNavigatorTests.swift` (68), `HTMLHTTPFixture.swift` (56); the window's classes, stubs and fixtures in `RemoteFilesTests.swift` (6,779 → 2,718 lines); the Task 021, 026 and 027 sections of `VisualSnapshotHarness.swift` (−1,477 net); the window cases in `CompositionTests`, `TunnelCompositionTests`, `ReaderHostTests`, `RemoteReplyContainmentTests` and `LiveLoopbackTests`. The 28 Obsidian-compatibility cases that tested the shared renderer moved from the RelayBar suite to `MarkdownRenderingTests/ObsidianCompatibilityTests.swift`.

Records: `modules/remote-files.md` folded into `modules/frame-viewer.md` (Remote file service); `modules/json-preview.md` and `modules/video-preview.md`, which described only the window, removed; `modules/markdown-preview.md` now describes the shared renderer alone.

## Line counts

Swift lines, counted over every `.swift` file under each folder.

| | Before (`7f331a9`) | After packages A and B (`073fa4c`) | Now |
|---|---:|---:|---:|
| `Apps/RelayBar/Sources` | 19,281 | 19,583 | 13,131 |
| `Apps/Frame/Sources` | 17,768 | 18,613 | 18,686 |
| Production, RelayBar and the reader | 37,049 | 38,196 | 31,817 |
| `Packages/AppComposition/Sources` | 9,478 | 9,617 | 9,617 |
| `Apps/RelayBar/Tests` | 18,601 | 19,411 | 12,753 |
| `Apps/Frame/Tests` | 11,105 | 11,718 | 11,749 |
| `Packages/AppComposition/Tests` | 3,074 | 3,120 | 3,955 |
| Tests, three trees | 32,780 | 34,249 | 28,457 |

Production code in RelayBar and the reader is 5,232 lines smaller than before the task; tests are 4,323 lines smaller.

## Commands

Run from the repository root on Apple silicon, with every window off screen.

| Command | Result |
|---|---|
| `./scripts/test.sh all` | Exit 0. Script tests 17; RelayTransport 47; AppComposition 87 (2 skipped); RelayBar 369 (32 skipped); reader 350 (10 skipped); mobile 5 XCTest and 76 Swift Testing; WebViewCheck 11 checks passed. |
| `FRAME_SNAPSHOT_DIR=… RELAYBAR_SNAPSHOT_DIR=… ./scripts/test.sh frame` | Exit 0. Script tests 17; reader 350 (1 skipped: an opt-in local measurement). 80 images. |
| `FRAME_SNAPSHOT_DIR=… RELAYBAR_SNAPSHOT_DIR=… RELAYBAR_BUILT_APP=.build/RelayBar.app ./scripts/test.sh relaybar` | Exit 0. Script tests 17; RelayBar 369 (21 skipped: live SSH, live helper and performance claims, all opt-in), including `ProductNameTests.testTheBuiltAppNamesNoFrame` on the built bundle. 69 images; the start page (Add Path… and Open Folder… only) and Settings › General (no Previews) looked at in light and dark. |
| `python3 scripts/verify-live-loopback.py` | Exit 0 three times in a row: 8 live tests on real OpenSSH, no system SSH configuration changed, fixture removed. The first run failed `testLiveUploadCancelledAtShutdownCleansStagingAndReapsMaster`: the rewritten test waited for the service's shutdown before the cancelled upload had finished cleaning up, and that cleanup opened a new SSH master. The broker does it in the other order (`retireServices`: begin the shutdown, wait for the cancelled jobs, then wait for the shutdown); the test and its archive neighbour now follow the broker. |
| `./scripts/test.sh parity` | 2 definitions outside AppComposition (4 before; the window's JSON and video limits are gone), 36/36 fixture cases, 0 rows to fix, no missing linked file. |
| `./scripts/build-app.sh` | Signed `.build/RelayBar.app`, 2.0.0 (38), `x86_64 arm64`, minimum macOS 14.0, strict signature verified. The first attempt failed because the Xcode project still listed the seven deleted sources; they and the app target's `MarkdownRendering` link are removed from it. |
| `git diff --check` | Clean. |

After Remove from Recents and Clear Recent Locations came back (this follow-up), run again: `FRAME_SNAPSHOT_DIR=… RELAYBAR_SNAPSHOT_DIR=… ./scripts/test.sh frame` exit 0, script tests 17, reader 351 (1 skipped), 80 images; `… RELAYBAR_BUILT_APP=.build/RelayBar.app ./scripts/test.sh relaybar` exit 0, script tests 17, RelayBar 370 (21 skipped) with the built-bundle scan, 69 images; `./scripts/test.sh parity` 2 definitions, 36/36, 0 rows to fix; `./scripts/build-app.sh` 2.0.0 (38), signed; `git diff --check` clean.

Before the follow-up, a recent row on the start page or in the palette could be removed only when it was a folder on this Mac (Remove from Recents). A remote folder from RelayBar's history had no way out except Remove Saved Host… on a saved host, which took all its folders; a folder of a host that was not saved had none. A remembered file under a folder still has no menu of its own and goes with its folder; a recent host is not removable, as in the window.

The mobile app has no such window. Its rows in the ledger are unchanged by this package; the JSON and host-removal follow-up is Task 102.

## Installed app

RelayBar 2.0.0 (39) was notarized, installed and launched on 2026-12-06; the whole installation is recorded in [Task 099's record](099-reader-inside-relaybar.md#installed-app).

For this task: the installed bundle declares no URL scheme and holds no Remote Files window; opening RelayBar again shows one ordinary window, the start page's. The saved host, the two recent hosts and the three recent locations the window used are still in RelayBar's preferences file.

Since build 40 the installed app is tested on a live host without a click ([Task 104](104-installed-check-without-clicks.md#installed-app)): on 2026-12-06 the installed copy listed a folder, uploaded a file, fetched it, downloaded it through the unlimited path and deleted it on a real host through the helper, with matching bytes at each step. Not covered by that check, and still the owner's to see in the window: the five seconds to undo a delete, a folder download, the coloured JSON, adding and removing a host, and a host without Python 3 (the live host has Python 3; that path ran against real SSH only in the loopback suite).
