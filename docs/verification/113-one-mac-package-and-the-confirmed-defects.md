# Task 113 verification — One Mac package, and the confirmed defects

Branch `refactor/one-mac-package`, made from `5641ba5`, 2026-12-08. Everything below ran off screen on the owner's Mac: no visible or key window, no app activation, no Dock icon, no pointer or key events. Nothing was installed, notarized or published, no version or build number changed, and the installed app was not started; the interface check was not run. The acceptance lines that need the installed app are open (last section).

## Commits

| Commit | Work item |
| --- | --- |
| `79bf644` | Root cause of a mobile test failure met on the first full run: a video download cancelled during a read passed on the transport's own cancelled error instead of `CancellationError` |
| `b093ff2` | 1. The confirmed defects |
| `ab19a63` | 3. The fold |
| `3ed41a1` | 4. The separate reader app's records to `history/reader` |
| `504b1b8`, `42eea0d` | 5. AppComposition at macOS 14, then the macOS 13 colour tracking removed |
| `9d1f8c8` | 6. Test helpers |
| `5ac7910` | 7. Code nothing calls |
| this record | — |

## 1. Defects

Each test below was run with the fix taken out and failed, then passed with it (`.build/task-113/item1-fails-before.txt`):

| Defect | Test that fails without the fix |
| --- | --- |
| Paper Appearance said "standard macOS colours" | `HousePaletteTests.testPaperAppearanceIsOnByDefaultAndStoredLikeAnyPlugin` (text now "Turn it off for standard system colours.") |
| `CommentsFile.path(for:)` split on the character "/" | `CommentsFileTests.testTheFileLivesInTheReservedFolderBesideTheDocument` (a name starting with U+0301); mobile `PathBytesTests.pathsSplitOnTheSlashByteBeforeACombiningMark` |
| Mobile review paths split on the character | `ReviewWriteTests.reviewPathsSplitOnTheSlashByte` (SFTPReview); `PathBytesTests` (DocumentScheme, the reader's asset folder) |
| The details rail read companions it never shows | `AssetTests.testDetailsRailReadsOnlyTheShownCompanionFromAHostWithoutAHelper` (reads only `photo.sidecar`) |
| Two listings per file deleted on a host without Python | `NoPythonHostTests.testDeleteRemovesEachGroupAndReportsAFolderOnItsOwn` (one `stat` for a lone file) |
| The mobile runtime kept a removed host's ports | `JSONAndHostRemovalTests.removingASavedHostLeavesNothingBehind`; `FeatureRuntimeTests.testForgettingARealmsPortsKeepsEveryOtherPort` uses the new `forgetPorts(realm:)` and cannot run without it |
| The broker regrouped a listing for every preview | `RemoteFileBrokerTests.testAListingsCompanionsAreWorkedOutOnce` reads a count the fix adds, so it cannot run without it |

No cheap test: the tunnel's control path now uses the file session's own limit (the forwarded-socket limit of 103 stays), since the real path is short of either limit; the mobile app applying the palette once; and the TransportAdapter name check, since an SFTP name never holds a "/".

## 3. The fold

Proven in Xcode on a throwaway branch before the fold commit: the project's local package reference with `relativePath = .` resolves `Apps/RelayBar/Package.swift`, whose executable product has the app's name; the unsigned Release build (`xcodebuild -project Apps/RelayBar/RelayBar.xcodeproj -scheme RelayBar -configuration Release -destination generic/platform=macOS CODE_SIGNING_ALLOWED=NO build`) succeeded, the package's executable was not built into the app, and the app's file list matched the one before.

Compiler settings of `ReaderKit`, `ReaderViews` and `ReaderKitTests`, read from the package's build description before and after: the same in every setting except the package's own name (`SWIFT_PACKAGE_NAME` reader → relaybar, six places) and the test resources' bundle name (`Reader_ReaderKitTests` → `RelayBar_ReaderKitTests`, two places), which `Bundle.module` follows. Each target keeps Swift 5 without strict concurrency; RelayBar's targets keep theirs.

Shared state between the two test targets, now in one package: three snapshot tests changed the scroller setting in the process's argument domain and left it; each now puts it back in its teardown.

## 6. Test helpers

- One loopback OpenSSH server, `OpenSSHFixture` in RelayTransport's new `OpenSSHTestServer` library (no app links it), used by the transport and mobile tests. It is the copy that waits on termination handlers; the mobile copy's `waitUntilExit()` is gone. Its stop keeps the mobile copy's three-second wait, kill and report. Each package keeps its own server settings (the mobile tests pass `forwarding: false`). Both packages' tests pass with it.
- The reader's tests use the shared `QuietWindow` through a subclass that adds only the reader's stage timings. All 139 pictures the reader's snapshot tests write (`READER_SNAPSHOT_DIR`) were compared with the pictures from two runs with the reader's own window: 94 byte-identical and 45 pixel-identical (the two earlier runs differ from each other in the same way, byte but not pixel). 399 tests passed in 184 s against 183 s before.
- One wait helper per kind, each call naming its own limit: `waitUntil` (true or false) and `assertEventually` (asserts) in `RelayBarTests`, eleven copies before; `waitUntil` (fails and throws) in `ReaderKitTests`, which twelve per-file waits now call with their own messages, limits and intervals. Iteration counts became the same time (for example 300 × 50 ms → 15 s).
- Nine private lock boxes became `OSAllocatedUnfairLock` at their call sites.
- A crash met on one run of the reader's tests, "Attempted to read an unowned reference", came from the search test harness: the engine could call back after a test let go of it. Its callbacks now hold it weakly, as the store's own do. The first run with the shared window stopped for ten minutes at the start of `FolderOpeningTests` and was ended by hand; its log was lost to the next run, so whether it was the same crash is not proven. It did not come back in the later runs listed below.

## 7. Code nothing calls

Each candidate was checked by removing it and building every target.

| Candidate | Result |
| --- | --- |
| Purge of the separate reader app's old preview cache at start | Removed (no data carries over from the beta) |
| `RemoteFolderIndex.Node.count` | Removed: written, never read |
| `RemoteFileEntry.id` | Removed with its `Identifiable`: nothing reads it |
| `RemoteLocation.key` | Test-only: moved to `RelayBarTests/RemoteTestSupport.swift` |
| `RemoteFileBroker.companions(for:entries:)` (test-only since item 1) | Moved to `RemoteTestSupport.swift` |
| `startHosts` | Test-only: moved to `ReaderKitTests/StoreTestSupport.swift`; `ReaderHostTests` waits on the same condition through `startPageShowsRemote` and `remoteHosts` |
| `ReaderShutdown.request(reply:)` | Test-only: moved to `ShutdownTestSupport.swift`; `task` and `start()` became internal for it |
| `treeFiles`, `folderChoices`, `selectedByteCount`, `selectedMemberCount` | Test-only: moved to `StoreTestSupport.swift` |
| `RemoteFolderIndex.rows` and `Row` | Test-only: moved to `RemoteFolderIndexTestSupport.swift` |
| Upload phases | Left: the app reads only the bytes, but the phases are how the tests see that a copy is staged and moved into place, which the service still does |
| `RemoteScanSnapshot.photos` | Left: no app reader, but eight assertions about the scan's limits read it; changing them to `files` would change what they assert |

No assertion was removed by items 6 and 7.

## 8. The broker compares remote paths by byte

Branch `fix/broker-paths-by-byte`, made from `c7e7c8d`. One helper beside `PathBytes` in DocumentReview: `isPath(inside:)` (the path's bytes begin with the root's and a `/` — the root `/` is its own prefix — something follows, and no part of what follows is `.` or `..`), `isSamePath(_:)` (byte equality) and `PathKey` (a dictionary key that keeps two spellings apart). Every check below goes through it, except `RemoteFileRules.validPath`, whose package cannot see DocumentReview and which already split on the byte; its first byte is now read the same way.

| Check | Before (by character) | Now (by byte) |
| --- | --- | --- |
| Document statistics, `RemoteFileBroker.documentStats` and the reader's own `RelayRemoteClient.documentStats` | `hasPrefix(root + "/")`: refused a mark name directly in the root; took a root in the other spelling; took the root's own prefix (`/a/b/`, or `/` under `/`) | `isPath(inside:)` |
| Archive, `change(.archive)` | the same `hasPrefix` | `isPath(inside:)`; the listed entry is found by byte name and path (`members`) |
| Delete with the helper, `delete` | entry found by `==` (either spelling), then `hasPrefix` | entry found by byte path, then `isPath(inside:)` |
| Delete without Python, `sftpDelete` | the same, and the SFTP entry looked up in a `String`-keyed dictionary that joins two spellings | the same as with the helper; the SFTP entries and a listing's companions are keyed by `PathKey` |
| Comments, `comments` | `hasPrefix` and longer than the prefix | `isPath(inside:)` (the root's own prefix was refused before and still is) |
| A name at the host root, `RemoteFileRules.validPath` and `RemotePath.validationMessage` | `hasPrefix("/")`: refused `/` followed by a mark | the first byte is `/` |
| Listed entries for fetch, download, upload and a reopened library (`listed`, `members`, `fetch`, `openLibrary`) | `==` | `isSamePath` |
| SFTP `ls -la` reading, `SFTPListingParser` | fields split at Unicode white space (a space and a mark after it are one character, so a relative name starting with a mark joined the time); absolute names matched and cut by character; the "no `/` in a name" rule by `String.contains`, which misses a `/` before a mark (a host could list `../`+mark and the path left the folder); a stat's reply matched by `==` | fields split at ASCII spaces and tabs; names matched and cut by byte; `containsPathByte("/")`; `isSamePath` |
| `prepareOriginal`'s name against the path's last part | `==` | `isSamePath` |
| The reader's search hits, `RemoteReview.searchLibrary` | `hasPrefix`, name `==` last part, folder cut by character count | `isPath(inside:)`, `isSamePath`, folder cut by byte count |
| The reader's folder tree, `RemoteFolderIndex.contains` | `==` or `hasPrefix` | `isSamePath` or `isPath(inside:)` |

Looked at and left: `Set(targets.map(\.path))` in `delete` refuses two targets that are spellings of one name as duplicates (stricter than by byte; kept); `AssetCompanionNames.groups`, shared with the mobile app, matches companions by character, so a companion spelled in the other form of its media file's stem is grouped with it, and two media files whose names differ only in spelling share a key there (name matching, not containment; left for its own change); `deletingLastPathComponent`, `lastPathComponent` and `pathExtension` on `NSString` work on UTF-16 and split at every `/`, so they are safe; the reader's `LibraryStore`, `QuickOpen`, `StartPage` and `LibrarySearch` prefix checks shape what is shown, not what is read, written or deleted; `SSHArgumentPolicy`, `SSHCommandParser` and the socket paths are local. An empty part and a trailing slash below the root were never refused by these checks (only `validPath`'s `.` and `..` were) and still are not; the host answers them as before.

Each test was run with the old checks put back (only the additive helper kept) and failed, then passed with the change:

| Test | Without the change |
| --- | --- |
| `DocumentReviewTests.PathBytesTests` (5): the helper, and against the old character check over 3,000 built paths it accepts nothing the old one refused but a mark name, and nothing with a `.` or `..` part | new helper, no before |
| `CompositionTests.RemotePathValidationTests.testANameAtTheHostRootThatStartsWithACombiningMarkIsValid` | failed |
| `BrokerPathBytesTests` (6): statistics, archive, helper delete, comments, fetch and download, and the reader's own statistics, search and comments, each with a mark name directly in the folder and in a subfolder (taken), the other spelling of the root and of a listed name, `..` and `.` parts with `../` followed by a mark, the sibling `/a/bc` under `/a/b`, the root itself and `/a/b/` (refused) | all 6 failed, 28 assertions |
| `NoPythonPathBytesTests` (1): on disk, without Python: a mark name in the folder and in a subfolder deleted; `/docsx/keep.txt` under `/docs`, and a file in a decomposed folder under the precomposed root, refused and still on disk | failed: the mark name was refused |
| `SFTPListingPathBytesTests` (4): absolute listing with a mark name, a name holding `/`+mark skipped, another folder's or spelling's listing malformed, a root name, a stat under its own spelling only | all 4 failed, 6 assertions |
| `LiveLoopbackTests.testLiveDeleteTakesAMarkNameAndLeavesFilesOutsideTheFolder`, real OpenSSH on 127.0.0.1 (`scripts/verify-live-loopback.py`), with the helper and with an `ssh` that has no Python: the mark name deleted, `bc/keep.md` under `b` and the decomposed folder's file under the precomposed root refused and left on disk | failed: the mark name was refused |

With the change the live run passed 9 of 9 (`test_exit_code` 0). `./scripts/test.sh all` (warnings are errors) passed: RelayTransport 47; AppComposition Markdown 59 (2 skipped), DocumentReview 13, CompositionTests 90 (2); RelayBarTests 412 (35); ReaderKitTests 401 (13); RelayBarMobile 6 and 84. `./scripts/test.sh parity`: 46 rows, 0 to fix. `git diff --check` clean. Nothing was installed or run on screen; the installed app's `--check-remote-files` with such a name is not done here.

The mobile app already splits and compares these paths by byte (`SFTPReview`, `DocumentScheme`, the reader's asset folder) and needs no change for this item. Seen there and not changed, as outside this item: `SFTPClient`'s directory reading in RelayTransport refuses a name with `/` through `String.contains`, which misses a `/` before a combining mark; and the mobile `FileSearch` filters by `hasPrefix`.

## Counts

Same commands before (`5641ba5`) and after: Swift lines of tracked files, split on a `/Tests/` path segment; assertions are occurrences of `XCTAssert…(` and `#expect(`; test functions are `func test…(` and `@Test` in each package's `Tests` folder.

| | Before | After |
| --- | ---: | ---: |
| Production Swift lines | 58,632 | 58,715 |
| Test Swift lines | 36,884 | 36,616 |
| Assertions | 5,748 | 5,764 |
| Test functions | 1,087 | 1,092 |

The production count includes the 172-line `OpenSSHFixture`, which moved from a `Tests` folder to the test-support library's `Sources` folder; counted as test code, production is 58,543 (−89) and tests 36,788 (−96).

Test functions: five new (`testAListingsCompanionsAreWorkedOutOnce`, `testDetailsRailReadsOnlyTheShownCompanionFromAHostWithoutAHelper`, `testForgettingARealmsPortsKeepsEveryOtherPort`, `pathsSplitOnTheSlashByteBeforeACombiningMark`, `reviewPathsSplitOnTheSlashByte`), and `testWithoutObservationATrackedViewRedrawsInPlace` became `testColoursReadThroughValuesAndDefaultsRedrawInPlace`, since the macOS 13 path it tested is gone. None vanished otherwise.

Assertions, by file, where the count changed (+16 in all):

| Change | File | Why |
| ---: | --- | --- |
| +2 | `AssetTests` | Item 1: the details rail's group and sidecar; two assertions on `ImageMetadata.companions` went with that property, replaced by assertions on what the rail shows |
| +1 | `CommentsFileTests` | Item 1 |
| +2 | `NoPythonHostTests` | Item 1; one assertion on `details.companions` went with that property, replaced by the sidecar text and the listing count |
| +2 | `RemoteFileBrokerTests` | Item 1 |
| +3 | `FeatureRuntimeTests` | Item 1 |
| +1, +5, +3 | mobile `JSONAndHostRemovalTests`, `PathBytesTests`, `ReviewWriteTests` | Item 1 |
| −2, −1, +1 | `RemoteFilesTests`, `SettingsWindowTests`, `Waiting.swift` | Item 6: three copies of the asserting wait became one |
| −1 | `CommentsPageTests` | Item 6: its wait's `XCTAssertTrue` is now the shared wait's `XCTFail` on the same condition |

## App bundle

Unsigned Release build through Xcode before the first commit and after the last: `find RelayBar.app -type f | sort` gives the same 72 files (`.build/task-113/bundle-files-before.txt`, `bundle-files-final.txt`). Both builds print only the system's App Intents metadata note.

## Test results

`./scripts/test.sh all` (warnings are errors) passed after every commit. Counts per package, as run (tests executed, skipped):

| Package and target | Before the fold | Final |
| --- | --- | --- |
| RelayTransport (Swift Testing) | 47 | 47 |
| AppComposition: CompositionTests, HouseStyle, Markdown (XCTest) | 59 (2), 8, 89 (2) | 59 (2), 8, 89 (2) |
| RelayBar: RelayBarTests | 398 (34) | 398 (34) |
| RelayBar: ReaderKitTests (in the reader's own package before the fold) | 399 (13) | 399 (13) |
| RelayBarMobile (XCTest, Swift Testing) | 6, 84 | 6, 84 |

On the finished code (`5ac7910`): `./scripts/test.sh all` passed twice in a row with the counts above and no failures; `./scripts/test.sh parity` passed (46 ledger rows, 0 to fix, 36 of 36 shared fixture cases); `RelayBarTests` alone passed (398, 34 skipped) and `ReaderKitTests` alone passed (399, 13 skipped); the reader's tests with `READER_SNAPSHOT_DIR` set passed (399, 2 skipped); the unsigned Release build succeeded. `git diff --check` is clean. The skipped tests are the opt-in live, snapshot and measurement suites, unproven here except the reader's snapshots.

## Open

- Install and the Local install checks, the interface check on the installed app, and the Paper Appearance pictures with Settings, the popover and the Plugins window open: not done here, by instruction.
- What a person could notice from this branch: the Paper Appearance wording on every platform; on a host without Python, deleting a lone file whose listing fails now reports that the file was not deleted, from one check instead of two; the details rail gives the sidecar its full character budget even when earlier companions in the folder were large.

## Review after the build

A second reader went through the production changes of this task without running anything. It found nothing a person could do before that is lost, and no delete or containment check that became weaker: every part a byte split yields is a part, or a piece of a part, of the character split, so every `.`, `..`, empty or reserved part caught before is still caught. Three things it did find:

- RelayBar's broker still compared remote paths by character (the comments, document statistics, archive and delete checks, and the rule for a name at the host root), so the combining-mark fix reached RelayBar only for local files and for remote files in subfolders. Work item 8 closes it (section 8).
- The mobile changes for names that start with a combining mark were missing from the list of what a person can notice; the spec now names them.
- A video download cancelled by the app going to the background now always shows the system's own cancelled wording, where it sometimes showed the transport's.

Not exercised by the review or the build: colours changing with Settings, the popover and the Plugins window open in the running app.
