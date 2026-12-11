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
| `917cf42` | 8. The broker compares remote paths by byte |
| the commit that adds section 9 | 9. The mobile app and the transport compare names and paths by byte |
| `2855df6` to `7bfea7c`, and the commit that adds section 10 | 10. The remaining cuts by character, and sftp's locale |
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

## 9. The mobile app and the transport compare names and paths by byte

Branch `fix/mobile-paths-by-byte`, made from `0c9a2b8`. RelayBar already behaves this way after item 8; the one shared change below (companion grouping) also reaches RelayBar's delete and archive. The mobile app uses DocumentReview's `isSamePath`, `isPath(inside:)`, `hasPathPrefix`, `pathParts` and `PathKey`. RelayTransport sits below AppComposition and cannot import them, so its check is a byte test of its own; AssetGrouping does not depend on DocumentReview, so it compares `utf8` directly rather than add that dependency.

| Check | Before (by character) | Now (by byte) |
| --- | --- | --- |
| A listed name, `SFTPClient.list` (transport, used by the mobile app only) | `String.contains("/")`, which misses a `/` followed by a combining mark, so a host could list `../`+mark or `a/`+mark+`b`; `.` and `..` by `!=` | `acceptsListedName`: no `/` byte, not the bytes `.` or `..`, not empty, at most 4,096 bytes, no control character (unchanged) |
| A browsed folder joining a place, `NameIndex.observed` | `folder == root \|\| folder.hasPrefix(root + "/")`: refused a folder whose name starts with a mark directly in the place; took a folder in another spelling of the place's path; its parts split by character | `isSamePath` or `isPath(inside:)`, parts by byte; a part that starts with `.` is still refused as before |
| The folder resolving to itself, and the rebuilt path matching it, in `observed` | `==` | `isSamePath` |
| A pinned place resolving to itself, `canList` | `==`: a place that is a link to another spelling of its path was listed | `isSamePath` |
| A document resolving to itself before its text is read, `indexBodies` | `==`: a document that is a link to another spelling was read | `isSamePath` |
| Which place's cache keeps a document's text | `hasPrefix(root + "/")` | `isPath(inside:)` |
| Depth of a folder below its place, `apply` | `split(separator: "/")` by character, which under-counts a `/`+mark | `pathParts()` |
| Subtrees of a folder the host no longer lists, `apply` | `hasPrefix` and a character split | `hasPathPrefix` and a byte split |
| A hit's path relative to its place, `prepareNames` | cut by the root's character count, which ate a leading mark | cut by its byte count |
| Companion grouping, `AssetCompanionNames.groups` (both apps; RelayBar's delete and archive take a picture's group as its members) | `Set<String>` and `String` keys: a sidecar in another spelling of the picture's name was its companion, and two pictures whose names differ only in spelling shared one group, so deleting one deleted the other's sidecar | names still matched as characters, then the match must be the owner's own bytes; an owner with another spelling among the owners gets no companions; `validArchiveMembers` follows |
| A row hidden as a companion in the mobile folder list, `groupedRows` | `Set<String>`: a file in another spelling of a companion was hidden | `PathKey` |

No check takes anything it refused before except a name that starts with a combining mark inside the place: every new condition is the old one and a byte condition, or splits at more places than before. The few that refuse more than the character check did, beyond another spelling: a browsed folder spelled as its place plus a trailing `/` no longer joins the place (it never names a folder of its own); a `/`+mark part now counts toward the depth limit.

Looked at and left:

| Where | Why |
| --- | --- |
| `TransportAdapter.swift:82-84`, the mobile listing | Already a byte check for `/` (item 1); `[".", ".."].contains(name)` is equal by byte, since nothing else is canonically equal to `.` or `..`. |
| `SFTPClient.swift` `realpath`, `home`, `remove`; `SFTPPacket.swift:86` `pathPacket`; `SFTPFileFingerprint` | Bytes already: the first byte is `/`, the fingerprint's path is `Data` compared with `==`. |
| `Reader.swift:205-220` `AssetFolder`, `DocumentScheme.swift:54-62`, `SFTPReview.swift:14` | By byte since item 1. `case "."`/`case ".."` and `contains("..")` on a byte-split part are equal by byte for the same reason as above. |
| `HostPaths.swift:70` `ReaderLink.open` | The character cut only shapes the notice's text; what opens is the link's own path through `stat` and `resolve`, and the reserved-name checks are by part. |
| `HostPaths.swift:58`, a link to the page itself | `==` on paths decides only whether a link is a jump within the page. |
| `Places.swift:80-93` completion, `HostWorkspace.swift` input parsing, `Registries.swift:119-179`, `Stores.swift:264` | The person's own typing, not names from the host; `Stores.swift:264` is a host name. |
| `FileSearch.swift:173` `pins.filter { $0 != home }`; `FileSearch.swift:465` `$0.name == name`; the index's `[String: …]` keys (`trees`, `tree.folders`, `candidates`, `bodies`) and `pending.contains(folder)` | Two folders whose names differ only in spelling share one entry in the index, so a hit may name the wrong one of two folders that look the same; both are inside the place, nothing is written or deleted from a hit, and the cache on disk is `[String: …]` JSON. Keying the index by bytes changes its stored format; left for its own change. |
| `MobileUI` (`FolderScreen.swift:16-17`, `PadWorkspace.swift:218,277`, the `path ==` matches for pins, history and visits) | Shape what is shown or which saved reading position is used; nothing is read, written or deleted on their say. Another builder is changing these views. |
| `ServiceAddress.swift`, `ServiceApproval.swift`, `GateRequest.swift`, `SOCKSProxy.swift`, `GateRegistry.swift`, `Configuration.swift` | Web addresses and host names, not remote file paths. |
| `AssetCompanionNames.groups`'s `lastPathComponent.hasPrefix(".")` and the sort by `base == owner` | A hidden-name rule kept as both apps' listings apply it; the sort only orders a group. |

The mobile app has no `find` or `grep` parser: File Search walks SFTP listings. Comments file locations are by byte since item 1.

Each test was run with the old code put back and failed, then passed with the change:

| Test | Without the change |
| --- | --- |
| `RelayTransportTests.aListedNameIsCheckedOnItsBytes`: an in-process SFTP server lists `../`+mark, `a/`+mark+`b`, `/`+mark, `.`, `..`, an empty name, a control character and a 4,097-byte name (all dropped) and a name starting with a mark, `.`+mark, `..`+mark and both spellings of `é.md` (each delivered as sent) | failed, 2 issues: the first two refused names were delivered |
| `CompositionTests.PreviewPolicyTests.testCompanionsGroupByTheOwnersOwnBytes` | failed, 3 issues |
| `RelayBarTests.BrokerPathBytesTests.testHelperDeleteTakesOnlyTheCompanionsSpelledAsThePicture`: the delete sent to the helper for `é.jpg` holds its own sidecar and not `e`+mark`.jpg.json`; a picture whose name starts with a mark takes its sidecar | failed: the other spelling's sidecar was in the delete |
| `MobileCoreTests.aFolderOpenedInAPlaceIsTakenIntoItsSearchByItsBytes`: a folder starting with a mark directly in the place is searched; the other spelling of a place, `..` with and without a mark after its `/`, `..`+mark as a folder and the sibling `/notesx` are not | failed, 2 issues: the mark folder was not searched, the other spelling's file was |
| `MobileCoreTests.aPlaceOrADocumentThatResolvesToTheOtherSpellingIsNotRead` | failed, 2 issues: both were read |
| `MobileCoreTests.aFileSpelledAsAnotherFormOfACompanionStaysInTheList` | failed: the other spelling's sidecar was hidden as a companion |
| `MobileCoreTests.aMarkNameIsListedSearchedOpenedAndDeletedAndAFileOutsideIsLeftOnDisk`, real OpenSSH on 127.0.0.1: a file starting with a mark is listed, found by File Search, opened and deleted; a folder starting with a mark is walked; `docsx/keep.md` beside the place is never found and stays on disk | passed before too: it shows the case working end to end and the file outside left alone, not a fault |

The first `./scripts/test.sh all` hung for 16 minutes in `ReaderKitTests.FolderOpeningTests.testReadingFolderOffersCancelOnlyAfterItHasLasted`, which this item does not touch: a sample showed the test body on a cooperative thread drawing its view (`cacheDisplay`, `FolderOpeningTests.swift:638`) while the main thread was blocked in `XCTWaiter`, so the drawing never returned. Two other test runs from other branches were going at the same time. The process was stopped and the whole run repeated; the cause is not fixed here and is open.

The repeated `./scripts/test.sh all` (warnings are errors) passed: RelayTransport 48; AppComposition Markdown 59 (2 skipped), DocumentReview 13, CompositionTests 91 (2); RelayBarTests 413 (35); ReaderKitTests 401 (13); RelayBarMobile 6 and 88; WebViewCheck. `./scripts/test.sh parity`: 46 rows, 0 to fix, 36 of 36 shared fixture cases. The mobile app built for the iOS SDK (`generic/platform=iOS`, Debug, `CODE_SIGNING_ALLOWED=NO`). `git diff --check` clean. Nothing was installed, notarized or run on screen; no build number changed. Not exercised: the mobile app on a device or simulator, and a real host listing a name with `/` before a combining mark (no file system can hold one; the in-process SFTP server stands in for the host).

The shared companion fixtures (`CompanionGroupingFixtures`) gained no two-spelling case: the reader's scanner runs them against files on this Mac, whose file system cannot hold both spellings in one folder.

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

## Review of item 8, and three more cuts by character

A second reader went through item 8's commit as a security review, without running anything. The path checks are sound: the only input they accept that the old checks refused is a name that joins onto the "/" before it. It found two faults in reader code the commit did not touch, both from cutting the root off a path by character count, and they are fixed with one shared cut by byte (`droppingPathPrefix` in `PathBytes.swift`):

- **A trap item 8 made reachable.** `DocumentResources.refresh` cut the root off each statistics reply by character and built a dictionary that traps on a repeated key. A page that loads `x.png` and a file named by a combining mark and then `x.png` gave two replies that both became `x.png`. Before item 8 the request was refused earlier; after it, the page would have ended RelayBar each time it was opened. The replies are now cut by byte and filled in one by one.
- **The wrong file, older than this task.** `LibraryStore.documentPath` cut by character, so choosing a remote file whose name starts with a combining mark opened its namesake without the mark and saved comments to that file's comments file. It now cuts by byte.
- **A reply in another spelling.** `RelayRemoteClient.documentStats` matched replies to requests by character; it now matches by byte, and a reply in the other Unicode spelling is refused.

Tests: `testStatisticsKeepAFileWhoseNameStartsWithACombiningMarkApart` (the refresh with both files, the document path under a folder and under `/`, the other spelling refused) and `testCuttingARootOffKeepsALeadingCombiningMark`. The trap was not run against the old code, since it ends the test process; the old cut is shown to give `x.png` for both names.

Left for work item 10: the same cut by character where a path is shown or matched but nothing is opened, written or deleted from it (Open Quickly, library search results, the start page, the search matcher), in the local folder index and scanner, and the mobile search index, which is keyed by character.

Not settled: whether `sftp`, started from a RelayBar launched from the Dock with no `LANG`, prints non-ASCII names as octal escapes, in which case the listing half of item 8 only takes effect under a UTF-8 locale.

## 10. The remaining cuts by character, and sftp's locale

Branch `fix/remaining-path-cuts`, made from `660ba57`. Every new check is the old one by byte, or by byte and else by character as before on this Mac; nothing below accepts what it refused except a name that starts with a combining mark, and nothing reaches a file other than the one chosen.

### Cuts and keys changed

| Where | Before (by character) | Now | What a person got wrong |
| --- | --- | --- | --- |
| The scanner's relative path, `FileScanner.relativePath` | the root cut off by character; a path not starting with it by character fell back to the bare name | `localPathRemainder` (by byte, else by character) | A file in a folder whose name starts with a mark, directly in the opened folder, took its namesake's relative path and identity: `◌́d/x.md` became `x.md`, so one of the two was not listed, and opening, comments and archive went to `x.md`'s path (archive refused it). The task's report placed the fault on a file directly in the folder; the test shows that one was right by accident (the fallback is its bare name) and the folder case was wrong. |
| The folder tree's parts, `FolderTreeBuilder.build` | `split(separator: "/")` | `pathParts()` | A mark folder below another folder showed as one wrongly named node |
| A path under the library, `AssetPaths.below` (listing one folder at a time, archive, restore) | `hasPrefix(root + "/")` | `localPathRemainder != nil` | A file directly in the folder whose name starts with a mark could not be archived, and a folder whose name starts with one could not be listed on its own |
| The archive's own folder, `ArchiveService.load` and `restore` | `hasPrefix(folder + "/")` | the same | Restoring such a file moved nothing, then removed its record, leaving it stranded in `Archive/` |
| The folder tree's change events, `LocalFolderIndex.changed` (now `relative`) | the root cut off by character | the same | Changes to such a file or folder were ignored |
| Access and search reads, `ReaderLocalAccess.contains`, `ReaderFileFeatures.readSearchBatch` | `hasPrefix` | the same | Such a file was read for search through a temporary root of its own, or not at all |
| Open Quickly, `QuickOpen.swift:199-229` | root `hasPrefix`/`dropFirst`, parts by character, `seen` and the folder cache keyed by `String` | `hasPathPrefix`, `droppingPathPrefix`, `pathParts`, `PathKey` | A host file or folder starting with a mark directly in the library was not offered |
| Library search's folder, `FileListSearch.folder` | `==`, `hasPrefix`, `dropFirst`, parts by character | `isSamePath`, byte helpers | A host folder starting with a mark was not searched, and its files' folder was not shown |
| The start page's remembered files, `StartPage.content` | `hasPrefix`/`dropFirst` | byte helpers | A remembered host file starting with a mark, or in such a folder, was left off the page |
| The matcher, `SearchMatching.Candidate.below` | `hasPrefix`/`dropFirst` on the folded path | by byte; the emphasis map is dropped (letters emphasised from the folded path) only when the cut splits a character | When folding keeps a mark after the root's `/` (U+093F does; U+0301 folds away), the root stayed in the matched path |
| The file list's folder filters, `LibraryStore.listed` and `subfolderSkips`, `PhotoQuery.visiblePhotos`, `LibraryScan.install`, `applyScanRefresh`; the filter cache | `==`, `hasPrefix`, parts by character, `lastIndex(of: "/")`, `[String: Bool]` | byte helpers, the byte `/`, `PathKey` | With Subfolders on, a folder starting with a mark was left out, and a skipped folder above one was missed |
| The walk to a remembered host file's folder, `LibraryStore.openSearchFile` (was 1476) | `dropFirst(ancestor.count).split(separator: "/")` | `droppingPathPrefix(ancestor).pathParts()` | The folders above it were listed under wrong names |
| Typed and remembered path normalising, `LibraryStore` (opening a remote path), `RemoteFolderIndex.normalize` | parts by character | `pathParts()` | `//` followed by a mark was kept |
| A recent file's path, `ReaderLibraryFeatures.existingFiles` | `hasPrefix("/")`, `..` by character | by byte | `../` followed by a mark was not refused (stricter now) |
| The remote tree's cached listings and loads in flight, `RemoteFolderIndex` `cache`, `flights`, `remove` | keyed by `String` | `PathKey` | Two host folders whose names differ only in spelling shared one listing: the second showed the first's files, and deleting a file from one hid its namesake in the other |
| Mobile File Search, `NameIndex` (`trees`, `tree.folders`, `candidates`, `bodies`, `checkedRoots`, `dirty`, `known`/`retained`/`removed`, the pending checks, the hit, title and recency maps, the empty-query recents) | `String` keys and `==` | `PathKey` and `isSamePath` | Two folders whose names differ only in spelling shared one entry: one folder's names and text stood for both, and a hit could open the other |
| Mobile labels: `displayPath` (folder titles under Home), `ReaderLink.open`'s notice, the iPad's place list and the place that holds the page | `hasPrefix`/`dropFirst`, `==` | byte helpers | A folder starting with a mark under Home was shown by its full path |

The mobile index's saved checkpoints (`Tree` as JSON, the text as a property list) were keyed by path, which a decoder joins; they now hold lists. They are a cache of what the host lists: a checkpoint in the earlier shape does not decode and the place is walked and read again, as for any unreadable checkpoint. Nothing a person made is in them.

The other app: the mobile app has no folder on the device, so the local items have no surface there; its File Search took the search, Open Quickly and start-page share of this item (above), and its folder titles and link notice the label share. RelayBar's remote tree is the counterpart of the mobile index fix.

### Looked at and left

| Where | Why |
| --- | --- |
| `QuickOpen.swift:163, 202` `history[…]`, `:208` `indexed`/`relisted`, `:216`, `:229` `files.skipped`; `LibrarySearch.swift:635` `skipped.contains(ancestor)` | Sets and maps keyed by `String` that only rank or filter what is offered; two spellings share one entry, so one folder's state ranks or hides the other's rows. Nothing is opened from them. |
| `RemoteFolderIndex.nodes`, `expanded`, `loading` | The tree's shape, shared with the sidebar and the local tree. Two sibling host folders whose names differ only in spelling share one node: both rows expand together and show one subfolder list. A file row still opens its own path, and listings are now apart (above). Changing the published keys is a wider change to the views. |
| `DocumentResources.swift:24-27`, `VideoMetadataReader.swift:25`, `FolderSidebar.swift:171`, `LibraryStore.swift:79` `folderBaselines`, mobile `galleryRows` | Display caches by path: an image a document loads, a video's details, a sidebar row, a new-files badge. With two spellings in one folder on a host, one's picture or badge can stand for the other's; nothing is written. |
| `LibraryStore+Transfers.swift:167` | An upload whose name matches an existing name by character is treated as already there: stricter. |
| `LocalFolderIndex.results`, `LibraryScan.folders`, `FileScanner` `folderDates`, `AssetExporter.existing`, `ReaderLocalAccess.remembered`/`retiredPaths` | Paths on this Mac, whose file systems cannot hold two spellings of one name in one folder. |
| `RemoteFileBroker.swift:419, 439` | `file.path.hasPrefix("/")` on a local file URL: refuses a mark name at `/` itself, stricter. |
| `RemoteFile.swift:395-398` (the `pwd` line), `:496-499` (the listing's line filter) | Parsing sftp's own lines; the cut is of a fixed ASCII prefix that ends in a space. |
| `DocumentCache.swift:42` (mobile) | Keyed by a SHA-256 of the encoded key, which keeps the path's bytes. |
| `DemoHost.swift:52` | The demo host's own fixed files. |
| `SSHCommandParser`, `SSHArgumentPolicy`, `RemoteFile.swift:322-328`, `RemoteFileSSHSession.swift:110, 132`, `TunnelProfileRuntime.swift:847`, `RelayBarComposition.swift:303`, `MobilePluginsWorkspace.swift:89, 122`, `MobilePluginDetail.swift:39`, `Places.swift`, `HostWorkspace.swift`, `Registries.swift`, `ServiceAddress`, `ServiceApproval`, `GateRequest`, `SOCKSProxy`, `Configuration`, Markdown, `ImageDetails`, `CommentLines`, `SearchTextMatch` | SSH arguments, local temporary folder names, feature ids, typed input, web addresses and text, not paths on a host. |
| `PathBytes.swift`, `FileSearch.swift` (mobile) remaining `hasPrefix(".")`, `SkippedFolders`, `FolderListing.swift:18`, `AssetCompanionNames.swift:50` | Name rules applied to one part; a `.` is one byte. |

### sftp's locale on a host without Python

Checked first by hand with the system `sftp` against a loopback sshd, then in the app's own listing. With no `LANG` or `LC_*`, `sftp` printed `caf\303\251.md`, `\314\201x.md`, `\346\226\207\346\233\270.md` and `\360\237\230\200.md`; a name with a space was printed as is, and a backslash in a name was printed as itself, so the escapes cannot be decoded exactly. The `pwd` line was escaped the same way. `LC_CTYPE=UTF-8`, `LC_CTYPE=C.UTF-8`, `LC_CTYPE=en_US.UTF-8` and `LANG=en_US.UTF-8` each gave the names as they are; `LC_ALL=C` overrides any of them. So every non-ASCII name on a host without Python was garbled in a RelayBar opened from the Dock or Finder.

Fix: the `sftp` child is started with `LC_CTYPE=C.UTF-8` when the first of `LC_ALL`, `LC_CTYPE`, `LANG` that is set does not name UTF-8, and then without `LC_ALL`; nothing else is set. `C.UTF-8` rather than `UTF-8`: macOS's `ssh_config` has `SendEnv LANG LC_*`, so the value can reach the host, where `UTF-8` is not a locale name and makes a shell warn. The `ssh` that runs the Python helper keeps RelayBar's environment: `ssh` passes the host's output through untouched, and the helper prints names as JSON with `\u` escapes; RelayBar runs no `find`, `ls` or `grep` on a host. The mobile app speaks SFTP itself (`SFTPClient`), whose names are the bytes of the protocol's reply, so the question does not arise there.

`SFTPLocaleTests` (2) checks the environment rule and that the child gets exactly the environment given. `LiveLoopbackTests.testLiveListingWithoutALocaleKeepsNamesInEveryScript`, real OpenSSH on 127.0.0.1 through `scripts/verify-live-loopback.py`, removes `LANG` and every `LC_*` from the test process, creates `café.md` (precomposed, with `open(2)`, since Foundation's file URLs decompose), `文書.md`, `😀.md`, `◌́x.md`, `with space.md` and `back\slash.md`, and lists the folder without Python (sftp) and with the helper: both lists are the names on disk. With the fix switched off the sftp listing held the escapes and the test failed; with it the live run passed 10 of 10 (`test_exit_code` 0). The OpenSSH fixture in RelayTransport was not used: RelayBar's package does not depend on RelayTransport, and that fixture forces `internal-sftp`, so it cannot run the helper; the live harness is RelayBar's own loopback server.

### Tests

Each was run against the code before the change and failed, then passed:

| Test | Without the change |
| --- | --- |
| `ReaderKitTests.LocalPathBytesTests` (4): a real temporary folder with `x.md`, `◌́x.md`, `d/x.md` and `◌́d/x.md`; the scan, one folder at a time, change events, archive and restore, comments and Trash each on the one chosen, with the namesake untouched | 10 failures: three files for four, a shared identity, `◌́d/x.md` named `x.md`, the mark file refused by `AssetPaths.below`; restore stranded the file (found while fixing) |
| `ReaderKitTests.SearchPathBytesTests` (5): library search finds and opens a host file in a mark folder; Open Quickly lists and opens a host file and folder starting with a mark; the start page; the matcher with U+093F; two host folders spelled differently keep their own listings | each failed: the mark folder unsearched, Open Quickly offered `x.md` alone, the start page empty, the root kept in the matched path, the second folder served the first's listing |
| `MobileCoreTests.twoFoldersSpelledDifferentlyAreIndexedSearchedAndSavedApart`: indexed, each document's own text, and read back from the saved checkpoint | 4 issues |
| `MobileCoreTests.aFolderShownUnderHomeKeepsANameThatStartsWithAMark` | new; the old cut gives the full path |
| `RelayBarTests.SFTPLocaleTests` (2), `LiveLoopbackTests.testLiveListingWithoutALocaleKeepsNamesInEveryScript` | above |

APFS keeps `x.md` and `◌́x.md` as two names but cannot hold two canonically equivalent spellings in one folder, so no test on this Mac's disk holds both spellings of one name; the host-side cases use test doubles.

`./scripts/test.sh all` (warnings are errors) passed: RelayTransport 48; AppComposition Markdown 59 (2 skipped), DocumentReview 14, CompositionTests 101 (2); RelayBarTests 416 (36); ReaderKitTests 416 (14); RelayBarMobile 6 and 90. The live loopback run passed 10 of 10. `./scripts/test.sh parity`: 48 rows, 0 to fix, 36 of 36 shared fixture cases. The mobile app built for the iOS SDK (`generic/platform=iOS`, Debug, `CODE_SIGNING_ALLOWED=NO`). `git diff --check` clean. Everything ran off screen; no build number changed.

Not exercised: the installed app (nothing was installed, by instruction), the mobile app on a device or simulator, and a Linux host receiving `LC_CTYPE=C.UTF-8` through `SendEnv`.

## A wait that left the main actor

Three full test runs on 2026-12-08 hung in `FolderOpeningTests.testReadingFolderOffersCancelOnlyAfterItHasLasted`. A sample of the hung process showed the test's condition drawing a view (`cacheDisplay`) on a background thread while the main thread waited. The cause was item 6's shared `waitUntil` in the reader's tests: it takes a suspending condition, and a wrapper that hands on a plain `() -> Bool` value has it turned into a suspending closure with no actor, which runs on a background thread. Nine wrappers handed their conditions on this way, so their conditions read main-actor state from another thread. A second `waitUntil` that takes a condition that does not suspend now runs it in the caller's isolation, and the test asserts it draws on the main thread. The reader's 402 tests then passed in one run.

## Review of item 10

Branch `fix/item-10-review`, made from `d8a9c60`, one commit per finding. The review read the code and ran nothing; each finding was checked first with a test.

### 1. Open Quickly listed two spellings of one host path and opened the first

The reading held, in both apps. A host folder holding `café.md` precomposed and decomposed gave two Open Quickly rows with one id (`SearchPathBytesTests.testOpenQuicklyOffersOneRowForTwoSpellingsOfANameAndOpensTheOneItShows` failed: 2 rows, 2 files for 1), and mobile File Search gave two hits with ids that compare equal, for the names and for the two folders, and two recent files for two visits (`twoFoldersSpelledDifferentlyAreIndexedSearchedAndSavedApart`, 4 issues; `recentFilesOfferOneHitForTwoSpellingsOfAPath`, 1).

Fix: Open Quickly's `seen` set and mobile File Search's best-hit map and recent-files set are keyed by `String` again, so two paths that compare equal as characters give one row, the first listed on the Mac and the better ranked on mobile, as before item 10. The byte keys underneath stay: the remote tree's listings, the folder filter cache in Open Quickly, and the mobile index's places, folders, names, text, titles and recency. Tests: every row's and hit's id is its own; the one row's destination is the first listed path, and `openQuickRow`, which both Return and a click call, selects the file at that path (Return finds the row by the palette's selection, which now names one row only). The palette view itself was not driven. The mobile test's earlier expectation that both spellings give a hit was the behaviour this finding removes; it now expects one hit, and each document's own text is still found under its own path, also after reading the checkpoint back.

Open, not changed here: a file's identity is still a `String` (`PhotoItem.ID`, `FileRow.id`, `NameHit.id`), compared as characters. On a host folder holding both spellings of a name, from reading the code and not exercised:

| App | File list | Open Quickly | Search |
| --- | --- | --- | --- |
| RelayBar | Both files are listed, under one id. Selecting, previewing, Trash and comments find a loaded file by id (`LibraryStore.selectFile`, `photo(withID:)`, `byID`), so with the first loaded, choosing the second can act on the first. | One row, the first listed; it opens that file (tested). | Library search offers one, the first met (`difference` skips an id already present). |
| Mobile | Both rows are listed under one id (`FileRow.id` is the name); how SwiftUI draws two rows with one id is not defined. | File Search (⌘O) offers one hit, the better ranked; it opens the path it shows (tested). | The same index: one hit per path as characters; each document's text is indexed apart. |

Making these byte-exact touches the views' identities in both apps; it needs a task of its own.

### 2. Local folder filters compared by byte while the maps around them compare by character

The reading held for route (a). On a real temporary folder with `Cafe` + U+0301 and `か` + U+3099 `く` made in decomposed form (with `mkdir(2)` and `open(2)`, since Foundation's paths choose a spelling of their own), Icons with Subfolders on: showing the folder by its composed spelling (`selectFolder`) or opening `Café/alpha.md` through a Markdown link left out the files below it, where before item 10 they were listed (`LocalSpellingTests` tree and link tests failed on `d8a9c60` and passed on `660ba57`). The scan's dropping of a gone folder also missed a folder whose change named it in the other spelling (`testTheScanIndexDropsAGoneFolderNamedInTheOtherSpelling`: 2 folders kept for 0, and its skipped folder kept).

Not reproduced: Open Quickly listing the folder twice (one row before and after the fix), and route (b) end to end: with a real deletion below a folder only the scan listed, the change events named the folder as the disk spells it, so the folder and its files left the list and search on `d8a9c60` too. The fix to the index is kept because it is the behaviour before item 10. A folder opened through a link and then deleted kept its files in the list for 15 s, for an ASCII folder as well and on `660ba57` too; not investigated, as it does not depend on spelling.

Fix: one helper beside `localPathRemainder`, `isSameFolder(_:onThisMac:)` and `hasFolderPrefix(_:onThisMac:)`: by byte or else by character on this Mac, by byte only on a host. Used by `LibraryStore.listed` (the folder on show, the folders below it, hidden files), `subfolderSkips`, `applyScanRefresh`, `LibraryScanIndex.install` and `PhotoQuery.visiblePhotos` (a new `onThisMac` argument, given `!isRemote` by its five callers). Nothing on a host changes. Tests (`LocalSpellingTests`, 5): the two routes for each folder in both spellings list the folder's files and its subfolder's, and search finds them; Open Quickly lists each folder once after it was reached in the other spelling; deleting each folder, and an ASCII one, takes its files out of the list and search; the scan index drops a gone folder in the other spelling with what is below it.

The other app: the mobile app has no folder on the device, so this has no surface there.

### 3. `LC_CTYPE=C.UTF-8` reaches the host

Half the reading held. Checked on the loopback server, whose port 2223 accepts `LANG` and `LC_*`, records what each session is given, and prints bash's warning, with a client configuration that sends them as macOS's `ssh_config` does:

- The value reaches the host, through the control master: RelayBar's five sessions on that port ran over one connection, the master's, which was started with no `LANG` or `LC_*`, and the host recorded `LC_CTYPE=C.UTF-8`.
- It cannot be held back from the command line: `ssh -G -F /etc/ssh/ssh_config -o SendEnv=-LC_CTYPE` (and `-o 'SendEnv=-LC_*'`) still prints `sendenv LANG` and `sendenv LC_*`, since `ssh` reads its command line before the configuration files and a removal only acts on what is already listed. So part (1) was not done.
- Where the reading was wrong: OpenSSH's `sshd` discards a subsystem's standard error. With the host's command printing the warning, `sftp` asking for the `sftp` subsystem showed none of it (`testLiveOpenSSHDiscardsTheHostShellsWarningForTheSFTPSubsystem`), so on an OpenSSH host the classifiers already saw what they saw before item 10. The helper's `ssh`, whose command's standard error is passed on, keeps RelayBar's environment and is not given the value.

Fix, for a server that passes a subsystem's standard error on: `SFTPRemoteFileService.withoutLocaleWarnings` removes, from every child's standard error as it is read and before anything classifies it, a line that is bash's `setlocale` warning about `LC_*` or `LANG` (`bash`, `-bash` or a path ending in `/bash`, optionally `line N:`, with or without the reason) and nothing else; `friendlyMessage`, `isExplicitDeleteRejection`, `lacksPython` and the broker's `sftpStats` (through `friendlyMessage`) read the result. Tests: `SFTPLocaleTests.testAShellLocaleWarningLeavesEveryClassificationAsItWas`, three forms of the warning before, after and with `\r\n` around a timeout, a lost connection, a real "not found", a permission error and a missing stat, gives each classifier's result without the warning, and the warning alone leaves a failed delete "outcome unknown"; the same test shows that unfiltered, the warning turned a timeout into "The remote path wasn’t found." and any failed delete into a rejection. `testOnlyBashLocaleWarningsAreRemoved`: zsh's line, a non-locale variable, a line without the reason's parentheses, other warnings and sftp's own lines stay. `LiveLoopbackTests.testLiveHostShellLocaleWarningLeavesListingAndFailuresAsBefore`, port 2223 with sftp-server run as a command so the warning comes back (checked on `sftp`'s standard error): names in Latin composed and decomposed, kana composed and decomposed, CJK, emoji, a leading mark and a space are listed as on disk; a missing path and a delete of a file removed after listing give the same errors as on port 2222, which receives no locale. That live test does not tell the filter apart (both errors say "not found" with or without the warning); the unit tests do.

The other app: the mobile app speaks SFTP itself and runs no `sftp`, so this has no surface there.

### Checks

`./scripts/test.sh all` (warnings are errors) passed: scripts 21; RelayTransport 48; AppComposition Markdown 59 (2 skipped), DocumentReview 14, CompositionTests 101 (2); RelayBarTests 420 (38, the live tests among them); ReaderKitTests 422 (14); RelayBarMobile 6 and 91. The live loopback run (`scripts/verify-live-loopback.py`) passed 12 of 12 (`test_exit_code` 0). `./scripts/test.sh parity`: 48 rows, 0 to fix, 36 of 36 shared fixture cases. The mobile app built for the iOS SDK (`generic/platform=iOS`, Debug, `CODE_SIGNING_ALLOWED=NO`). `git diff --check` clean. Everything ran off screen; no build number changed, nothing was installed.

Not exercised: the Open Quickly palette's keys and clicks (the store's `openQuickRow` was), the mobile hit list on a device or simulator, a real Linux host, and a server other than OpenSSH that passes a subsystem's standard error on (stood in for by the fixture).
