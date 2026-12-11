# Task 099 verification

The task was delivered in three packages: the reader as libraries under one runtime (commit `25eac19`), remote files in process with one Settings and one Plugins window (commit `137397b`), and the carry-over, the removal of Frame's packaging, the security boundary and the records (this change). Nothing was committed, notarized, installed or published by the third package.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| `/Applications` has RelayBar and no Frame; RelayBar is notarized, universal, needs macOS 14 and runs its saved tunnels. | The bundle `./scripts/build-app.sh` makes is signed with the Developer ID certificate, `lipo -archs` reports `x86_64 arm64`, `LSMinimumSystemVersion` is `14.0` and the build is 2.0.0 (37). `ReaderHostTests.testTheReaderWindowFollowsTheRulesAndTunnelsKeepRunning` keeps tunnels running through the reader's opening and closing. | Notarization, the install and Frame's removal from `/Applications` are recorded under Installed app. |
| Remote Files… opens the start page inside RelayBar; a recent local file and a recent remote file open in the reader with the tree revealed. | `ReaderHostTests.testRemoteFilesShowsTheStartPageAndLeavesWorkInProgressAlone`, the start-page suite in `FrameKitTests` (local and linked files opened from the page end in Files mode with their folders expanded). | Passed in tests; the real click is the owner's. |
| No Dock icon with the reader closed; with it open a Dock icon and a menu bar holding every reader command; ⌘W returns to the menu bar; tunnels keep running. Opening RelayBar again opens the closed reader on its start page. | `ReaderHostTests.testLaunchOpensNoWindowAndRequestsNothing`, `testOpeningRelayBarAgainOpensTheClosedReaderOnItsStartPage`, `testOpeningRelayBarAgainBringsTheOpenReaderForward`, `testTheReaderWindowFollowsTheRulesAndTunnelsKeepRunning`, `testEveryReaderCommandIsInTheMainMenuWithItsShortcut`, `testQuitFromTheMenuAsksOnceOnlyWhileATunnelRuns`, `testQuitShutsTheReaderDownFirstThenRelayBarWithinTheDeadlinesAndRepliesOnce`. Tests see the shell's requests; the process under test keeps its own activation policy. | Passed in tests; focus, Dock and menu bar are the owner's to look at. |
| After the first launch the reader lists the same recent folders, favourites, opened marks and settings Frame had, and comments show; Frame's own files are unchanged. | `ReaderCarryOverTests` (six tests) and `CatalogRelocationTests` (three), below. Comments live beside the documents (`.frame/comments/`), not in Frame's stores, so nothing has to be carried for them. | Passed on fixtures; real data is proved only by the installed app's log, under Installed app. |
| No socket, consent prompt, pairing message or URL scheme remains, and the scan finds no "Frame". | Removed in `137397b` with their tests. RelayBar's Info.plist has no `CFBundleURLTypes`. `ProductNameTests` scans both source trees, every Info.plist in the repository and, with `RELAYBAR_BUILT_APP` set, the built bundle: 148 entries, 7 Info.plist files and 36 string tables, no finding. | Passed. |
| One Plugins window lists the six plugins; one Settings window holds both apps' settings. | `PluginTests.testOneCatalogOfSixPluginsWithOneStoredChoiceEach`, `ReaderHostTests.testReaderPluginsSwitchClosedAndOpen`, `testReaderSettingsChangeWhileTheReaderIsClosedAndOpen`, `SettingsWindowTests`, and the Plugins and start-page snapshots in light and dark. | Passed. |
| Upload and Download… opens the Remote Files window, which uploads, downloads and deletes as before. | `ReaderHostTests.testUploadAndDownloadOpensTheRemoteFilesWindow`, `testOpenInViewerOpensTheReaderAtTheFolderWithTheSelection`, the unchanged `RemoteFilesTests`. | Passed in tests; live-host use is the owner's. |
| `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, `git diff --check` is clean. | See Commands. | Passed. |

## Carrying data over

`ReaderCarryOver` runs in the app delegate before RelayBar's composition is made, in this order: preferences, plugins, defaults, catalog. The old catalog's place comes from the old code: `FrameCatalogStore.open()` made `ModelContainer(for: schema)` with no URL, so SwiftData used its default store, `Library/Application Support/default.store`, in the app group's container, because the sandboxed app had the `39HYFR5Z65.FrameRelay` group.

No folder the person chose is looked at during the carry-over: the catalog is copied with every bookmark as it was and only counted. The earlier app's bookmarks do not resolve in the catalog's own form, so `FrameCatalogStore.resolve` finds each folder the first time the reader lists or opens it, from that bookmark (resolved without a security scope, then from its record of its path), and the catalog remakes the bookmark in its own form. A place the carry-over cannot read is not taken for one with nothing in it: only `lstat`'s "no such file" means none; any other failure fails the part.

The fixtures are laid out as the old containers were and built with the reader's own schema. Their bookmarks are made in a form the catalog's own does not resolve, as the earlier app's are not in RelayBar.

- `testEveryPartIsCarriedOnceWithRelayBarChoicesWinningAndTheOriginalsUntouched`: three roots (one readable, one whose folder moved away, one whose bookmark is not a bookmark), favourites on a local and a remote root, two opened files, two baselines, a preference document with recent files, a last library, display and preview overrides and four plugin overrides, and old defaults with reader keys and others. The carry-over runs with every root folder moved out of place, and every root keeps its identifier and its bookmark byte for byte. RelayBar's own stored `comments` choice wins; the other three fill. Four of the five reader keys in the old defaults are copied (RelayBar already had `showsMediaInfo`; window and panel keys are not reader keys). `frame` and `frameViewer.readAccess.v1` are gone. A second launch does nothing; a launch that lost its record of what was done finds every destination and keeps it. The four log lines are compared exactly and contain no fixture name or path.
- `testDestinationsThatExistAreNeverReplaced`.
- `testTheCatalogIsFoundInTheAppContainerSecondAndNothingIsCopiedWithoutEither`.
- `testAFailedPartLeavesNoDestinationIsReportedOnceAndIsRetried`: a broken preference document, a broken defaults file, a RelayBar preference document from a newer version and a store that is not SQLite fail all four parts; no destination and no temporary file is left, the message comes once, a second failing launch says nothing, and after mending every part is carried and nothing runs twice.
- `testAnUnreadableSourceFailsItsPartsAndIsCarriedOnceReadable`: the old app's `Library` folder is made unreadable (mode 000). Preferences, plugins and defaults fail with `NSPOSIXErrorDomain` 13 and change nothing, the catalog (in the group container) is copied, the person is told once, and once the folder can be read the three parts are carried.
- `testACatalogFromAnEarlierSchemaIsCarried`: a store with only roots and favourites is migrated by Core Data and opens in SwiftData with the newer models.
- `CatalogRelocationTests` (reader): a root kept by an earlier-form bookmark is found when the start page first lists it, is logged `root result=relocated` once, and resolves in the catalog's own form afterwards, also when opened; a root whose folder is gone is listed as "Location unavailable", keeps its bookmark, is logged `root result=unreadable` once however often it is listed, and is found and remade once the folder is back; a bookmark that is not a bookmark stays unavailable.

The originals are compared before and after, byte for byte with modification times. The only file that changes is SQLite's shared-memory index (`default.store-shm`), which every reader of a database in write-ahead mode writes, the old app included; it holds no records, and the test leaves it out by name.

Two faults were found and fixed while writing these tests. Core Data opened the copied store read-only because SwiftData stores keep persistent history; the copy is now opened with history tracking on. And the first fixture let the reader's defaults fall back to the test runner's standard domain; the fixture now uses its own suite, and the keys the early runs wrote to the runner's domain were removed.

The second resolution step, the bookmark's record of its path, is not reached by a fixture: every bookmark these tests can make that has a path on disk also resolves without a security scope.

Not proved without the real data: that the real catalog is in the group container, that a bookmark made by the sandboxed app resolves for RelayBar without a security scope or yields its path, and that macOS lets RelayBar read the old app's containers without asking. The installed app's log answers them.

### Log lines to expect

Subsystem `com.lx2026.RelayBar`, category `carry-over`, level notice. At the first launch, one line per part:

```
preferences source=app-container result=copied
plugins source=app-container filled=<n> result=done
defaults source=app-container keys=<n> result=done
catalog source=group-container roots=<n> favourites=<n> opened=<n> baselines=<n> result=copied
```

`source` may be `none`, the result `exists` or `none`, or `result=failed domain=<domain> code=<code>`. When the reader first lists or opens a carried folder, once per root and outcome in each run:

```
root result=relocated
root result=unreadable
```

To read them: `log show --last 1h --info --predicate 'subsystem == "com.lx2026.RelayBar" AND category == "carry-over"'`.

## Packaging

Deleted: `Apps/Frame/AppBundle` (Info.plist, entitlements, icons), `Apps/Frame/Scripts/build-app.sh`, `bundle-renderer-resources.sh`, `BridgeProof.swift` (built against the removed socket), `render-app-icon.swift`, `WorkspaceDesign.swift` with its Info.plist and `WorkspaceVerification-Info.plist`; the Frame branches of `package-release.sh`, `notarize-release.sh` and `release-plan.py` with their script tests; Frame's step in CI; the `frame` and `app` Makefile targets. The two design-mock scripts stay; they build and check pages kept in Frame's docs. RelayBar's own build, signing, packaging and update paths are unchanged.

The reader's only bundle resources are the renderer's `Highlighter_Highlighter.bundle` (`highlight.min.js`, `github.css`, `github-dark.css`) and `SwiftMath_SwiftMath.bundle` (`latinmodern-math.otf`), both in the built `RelayBar.app/Contents/Resources`, with cmark, HighlighterSwift, highlight.js and SwiftMath in `THIRD_PARTY_NOTICES.txt`. The reader's one other main-bundle lookup belongs to the Debug-only Verification menu.

## Line counts

Swift lines, counted over every `.swift` file under each folder.

| | Sources at `5193d0c` | Sources now | Tests at `5193d0c` | Tests now |
|---|---:|---:|---:|---:|
| RelayBar | 18,748 | 19,281 | 17,614 | 18,601 |
| Frame | 17,695 | 17,768 | 11,168 | 11,105 |
| AppComposition | 9,933 | 9,478 | 3,484 | 3,074 |
| Total | 46,376 | 46,527 | 32,266 | 32,780 |

`Apps/Frame/Scripts` held 280 lines of Swift at `5193d0c` and holds none now. This package added 212 RelayBar source lines (the carry-over, its wiring and reopening), 166 reader source lines (the catalog copy, finding a carried folder on first use, the document copy) and 5 in AppComposition; 482 RelayBar and 101 reader test lines.

## Commands

Run from the repository root on Apple silicon, with every window off screen.

| Command | Result |
|---|---|
| `./scripts/test.sh all` | Exit 0, before the review changes. Script tests 17; RelayTransport 47; AppComposition 123 (4 skipped); RelayBar 501 (40 skipped); reader 330 (9 skipped); mobile 5 XCTest and 72 Swift Testing; WebViewCheck passed. The review changes touched RelayBar and the reader only; both suites were run again below. |
| `FRAME_SNAPSHOT_DIR=… RELAYBAR_SNAPSHOT_DIR=… ./scripts/test.sh frame` | Exit 0. Script tests 17; reader 333 (1 skipped: an opt-in local measurement). 70 images. |
| `FRAME_SNAPSHOT_DIR=… RELAYBAR_SNAPSHOT_DIR=… RELAYBAR_BUILT_APP=.build/RelayBar.app ./scripts/test.sh relaybar` | Exit 0. Script tests 17; RelayBar 504 (21 skipped: live SSH, live helper and performance claims, all opt-in), including the built-bundle scan. 159 images, among them the start page, Settings › Viewer and Plugins with the reader open, light and dark, looked at. |
| `./scripts/test.sh parity` | 4 definitions outside AppComposition, 36/36 fixture cases, 0 rows to fix. |
| `./scripts/build-app.sh` | Signed `.build/RelayBar.app`, 2.0.0 (37), `x86_64 arm64`, minimum macOS 14.0, strict signature verified. |
| `git diff --check` | Clean. |

The carry-over and the packaging are on the Mac alone, and the mobile app has no such surface. The Start screen row now says that opening RelayBar again with the reader closed opens the start page; the mobile app's Home is what opening it shows already.

## Installed app

On 2026-12-06 RelayBar 2.0.0 (39) replaced build 36 in `/Applications`, and the earlier app (build 35) left it. Build 39 holds Tasks 099, 100 and 101.

**Notarization.** The Mac's screen had been locked since the night before, and `notarytool` cannot read its profile while the screen is locked, so the install waited until it was unlocked at 17:16. Submission `32893274-20ca-427c-a7e1-319f929a4436` was accepted. The stapled ZIP's SHA-256 is `66c61123c53d84dde634377306eeaa31c923e6ca297571c92781c82f9fb0a042`. The built bundle, its clean extraction and the installed copy passed the strict deep signature check, the stapled-ticket check and Gatekeeper, which reported `Notarized Developer ID`. The installed app has arm64 and x86_64 slices, needs macOS 14.0 and keeps the app-group entitlement the carry-over reads through.

**Swap.** Build 36 was copied to `.build/app-backups/2026-12-06-RelayBar-build-36/RelayBar.app` and its signature verified. The earlier app quit the ordinary way in 0.244 s and its bundle was moved, not copied, to `.build/app-backups/2026-12-06-Frame-build-35/Frame.app`, where its signature still verifies. RelayBar 36 quit the ordinary way in 0.138 s; no tunnel was running. Nothing was force-quit. Build 39 was launched in the background at 17:17:22.

**Launch.** RelayBar runs as a menu bar app (`UIElement`) with no window. No crash report appeared. `/Applications` holds no earlier app, the Dock's saved items name none, and no such process runs.

**Carry-over on the real data.** The app's log, one second after launch:

```text
preferences source=app-container result=copied
plugins source=app-container filled=0 result=done
defaults source=app-container keys=1 result=done
catalog source=group-container roots=11 favourites=4 opened=2 baselines=4405 result=copied
```

This answers the three points that tests could not: the catalog was in the group container, macOS let RelayBar read the earlier app's containers without asking, and (below) the earlier bookmarks lead to the folders. Checked afterwards:

- `readerCarryOver.v1` in RelayBar's preferences file on disk lists all four parts, and the retired grant key is gone.
- `reader-preferences.json` holds the same 20 settings with the same values as the earlier file.
- `reader-catalog.store` holds 11 library roots, 4 favourites, 2 opened marks and 4,405 folder baselines.
- The earlier app's preferences file and defaults file kept their dates and sizes (5 December 15:34:32, 1,943 bytes; 1 December 17:59:38, 1,898 bytes).
- RelayBar's own data is as it was: nine saved tunnels, one saved host, two recent hosts and three recent locations. A `defaults read` from a shell shows an older view of this domain, as Task 098's record notes, so the file on disk was read.

**Opening it again.** `open -g -a /Applications/RelayBar.app` took the app from no window to one ordinary 1280 × 800 window and from `UIElement` to `Foreground`. Eight `root result=relocated` lines followed as the reader found its library folders from the earlier bookmarks; three of the eleven roots are hidden recents and were not looked up, and none was unreadable. In the same seconds the system logged six `Could not open() the item: Operation not permitted` lines for scoped file URLs, which is the earlier app's own bookmark scope being refused before the path record is used. The window was left open.

**Names.** `ProductNameTests` passed with `RELAYBAR_BUILT_APP=/Applications/RelayBar.app`: the installed bundle names no earlier app.

**Not exercised in the installed app.** Nothing was clicked and no picture of the screen was taken. Left for the owner: the click on Remote Files… in the popover, opening a recent folder and a folder on a host, and how the window, the Dock icon and the menus look. macOS may ask once before RelayBar reads a protected folder such as Documents.
