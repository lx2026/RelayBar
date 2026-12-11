# Task 120 verification — A new capability is a small plugin

This is the short record. The kernel, store and Plugins-screen work that came before the join, with its rounds of review, is described by the system specs as it now stands; the long record of those rounds was removed from this file and remains in the history of this file up to commit `7760e407`.

State on 2026-12-10: RelayBar build 48 (`071d4190`) is installed with viewers, PDF, file actions, search sources and comments as plugins, the smaller kernel and layers, and the lighter tests. Signature, ticket, Gatekeeper and `--check-remote-files` (eight steps) passed and the owner's data was unchanged; all four packages' tests pass and parity has 0 rows to fix. Its interface check exited 1 with 171 of 190 rows passed, 5 failed and 14 skipped; the five failures were two problems older than this task. Build 49 (`2bbe3d12`, Task 122) closed both: its installed interface check exited 0 with 176 passed, none failed and 14 skipped. Build 50 (`a8ab8e3c`) followed the same day with a fix for an abort on macOS 14 and 15 and with tests that no longer depend on timing; its installed interface check gave the same result. The owner opened a PDF in the installed build and saw its pages draw. The mobile app (1.0.0, build 3) was built from `d4e9c247` and installed on the owner's iPad on 2026-12-10 as a development copy; the iPad was locked then. Once it was unlocked the same day, the two UI tests below ran on the iPad itself with `--demo-host`, on data of their own: their pictures from the device show the Markdown document under its bar of controls and the PDF's two pages with "Page 1 of 2". The first run there showed "The file doesn't exist." because the demo host listed its bundled files by a path that is spelled differently on a device; it now lists them relative to their folder. Nothing was typed or tapped by a person, and the owner's own hosts were not opened. Launched with `--demo-host` in an iPad simulator on iOS 27 with no window on screen, it drew its start page with the demo host's places, websites and recent files, and a UI test there tapped Continue and saw the reader draw a Markdown document (headings, a table, a code block, a formula and an image) under its bar of controls. A second UI test found the demo host's two-page PDF by name and saw iOS's own PDF view draw its pages with "Page 1 of 2" beneath. Find, the outline and zoom in a PDF were not exercised there. Its off-screen gallery, run on 2026-12-10, draws a PDF's pages, find with matches marked and the outline on the phone and iPad boards (there the Mac draws the pages as pictures, so the device's own PDF view is unseen). Adding PDF at the task's start meant edits at 73 places in 26 existing files; now it is PDF's own folders and one mounting line in each app (`11bec4b4` removes exactly those). Production Swift is 9,396 lines above the task's start at `8e6d4d5`, so the code did not get smaller; the owner accepted that as the cost of the plugin system and the new abilities, and no further reduction is planned.

## The join

`base/joined` is the file actions line (94e072b) with the sixth round (885f196) and the store's parts (2d5d93e) merged in, each as a merge commit.

- **Sixth round.** The mobile tests' package dependencies and the host workspace's new `questions` argument collided; both lines kept. The kind scan's lists were re-keyed by hand to the declarations the file actions moved.
- **Store parts.** Both lines had moved the same members: the store's to its parts, the file actions' into `LibraryActions`. The actions now read the parts (`store.mutations`, `store.transfers` and the rest). The store's panels go through the file actions' `ScreenEffects` seam, and the store line's own panel code was dropped. ReaderCore's `FileExporting` and `FileRemoval` share their names with ReaderKit's store protocols, so they are written qualified. A view that lists the file actions observes the parts the actions read. `ReaderColumn`, `IconsWorkspace` and `IconsRow` still observe their parts, but their bodies read them through `store`, so the file actions golden can read those views without a window. The kind scan's lists and four action-name allowances were re-keyed to the parts' files.
- **Goldens.** Both `viewer-answers.jsonl` files are unchanged from 8e6d4d5. No line left either `file-actions.txt`. The store's behaviour and redraw goldens are unchanged from 2d5d93e.
- **Checks on the tip.** `./scripts/test.sh all` exited 0:
  - Python: 22 tests.
  - Transport: 48 tests.
  - Shared: 11, 59, 55 and 193 tests.
  - RelayBarTests: 475 tests, 41 skipped.
  - ReaderKitTests: 645 tests, 19 skipped.
  - Mobile: 8 XCTest tests, and 207 swift-testing tests with the 2 known issues.
  - WebViewCheck passed.
- **Parity and builds.** Parity has 0 rows to fix. The Release build of the Mac app and the mobile simulator build both succeeded.
- **Not run.** No app was launched or installed.

## Viewers behind one slot

- **What moved.** Both reader screens now ask the kind catalog for the file's viewer definition and show the view that viewer's plugin contributes. They no longer switch over the viewer. Each plugin declares its viewer, and `makeSession` returns a real session:
  - mobile: `DocumentSession` for pages, images and video, and `PDFViewerSession` for PDF;
  - Mac: `StageSession`, `PageViewerSession` and `PDFViewerSession`.
- **Chrome and keys.** The bar, outline, source switch, find, comments, keys, readiness and held picture come from the definition's capabilities or from the session on show. Actions receive that session.
- **Contracts.** Added `KindCatalog.viewer(_:)`, `ReaderExtension(viewers:)`, the `.placeInFolder` capability and `ViewerContext`. Removed the unused session members and types, `ThumbnailRequest`, `ViewerChrome.split` and `width`, and the two viewer keys. The viewer code itself moved unchanged.
- **Tests.**
  - shared: 176 tests, 3 skipped;
  - mobile: 195 tests;
  - RelayBar: 644 tests, 19 skipped;
  - 0 failures in all three.
  - The test-plugin expected failures now pass without their marks. Both `viewer-answers.jsonl` files are unchanged.
- **Unproven.** No app was launched. These need a real click, key or tap:
  - switching between viewers;
  - the held picture during the swap;
  - outline and source toggles;
  - PDF outline jumps;
  - keys on a web page;
  - place-in-folder on an image.
- **Not merged.** The `feat/viewer-step-0` tests need a renamed contracts module and six API ports, which is more than the half-hour box. They are left on their branch.

## Paying the code back (deletions only)

- **Removed.** ReaderCore contracts nothing gave or read: details sections, interface-check rows, gallery boards and `ViewerFileAccess`. Also removed: the runtime's record of outside reads, unused kernel members, and the structure checks `OfferReaders`, `ShippedModules`, the own-test-file check, `PartBoundaryTests` and `StoreForwardingTests`.
- **Net.** Production Swift −252 lines, tests and fixtures −987. Nothing a person sees changed. Both `viewer-answers.jsonl` files are unchanged.
- **Tests.** Run with three jobs:
  - shared: 298;
  - RelayBar: 1095;
  - mobile: 192 + 8;
  - 0 failures; parity unchanged.
- **Builds.** The Mac Release and iOS Simulator builds compile.
## PDF as a plugin

- **Where it lives.** `ReaderCore/Plugins/PDF` holds the shared kind, reading, fit and page capsule. `ReaderKit/Plugins/PDF` and `ReaderViews/Plugins/PDF` hold the Mac's format, text search, plugin, session and view. `MobileCore/Plugins/PDF` holds mobile's plugin, session, model and pane. Each app mounts it with one line.
- **General questions in place of PDF.** The core now asks the kind and the viewer instead of naming PDF: the kind's type name and tile picture (`drawsTile`), the catalog's Settings rows, and the viewer's rail, tile policy, held drawing, viewing limit, offline limit and capabilities. Views arrive as `ViewerViewContribution` parts. The `pdf` cases are gone from `ReaderViewer`, `PhotoFormat` and mobile's `Format`.
- **Proof.** `11bec4b4` deletes the four folders, the two mount lines and the plugin's four test files (16 files, 3,433 deletions, no other file). Shared, Mac and mobile all built and their tests passed without it. `70789ccf` reverts it exactly.
- **Test changes before the proof.** `b59922d6` adapted tests that used PDF as a sample. The preference tests take Markdown as the known kind. The search-source lists expect `pdf` only while its plugin is mounted. `file-actions.txt` and the needs checks behind the PDF row skip without the plugin.
- **Saved data.** Saved preference files still load: a `pdf` choice is kept as written, with or without the plugin. Both `viewer-answers.jsonl` files are unchanged.
- **Lines.** Production Swift against `9050f950` is +703 / −619 (net +84). Outside the plugin folders it is +366 / −499 (net −133).
- **Tests at `70789ccf`:**
  - transport: 48;
  - shared: 10, 59, 55 and 176, with 5 skipped;
  - RelayBarTests: 471, 41 skipped;
  - ReaderKitTests: 644, 19 skipped;
  - mobile: 8 XCTest and 194 swift-testing tests;
  - WebViewCheck passed and the script tests are OK.
  - 0 failures. Parity has 0 rows to fix.
- **Builds.** The Mac Release build and the mobile simulator build succeeded.
- **Unproven.** No app was launched. A real click or tap must still prove that a PDF opens, pages, zooms, finds, shows its outline, details, tile and Settings row, on this Mac and from a host, in both apps, and with PDF off.
## Actions written once (`feat/actions-written-once`)

- **Fix.** A field inside a page counts as typing only while its web view has the keyboard (`ReaderKeyRoute`). Tested: Mac ⇧F through the window's key handler with the field still focused in the page and the list focused; mobile and shared by the rule.
- **Actions.** Each action is a plugin in its own file. The six shared ones are mounted by one line in each app. Reserved keys come from the mounted plugins; `PluginKeys.shipped` is gone. `MadeUpAction` (test-only) is in RelayBar's Media menu and answers ⌃⌥⌘K there, and is in mobile's More with its shortcut.
- **Changed for a hypothetical plugin only.** A key only the other app's own plugin takes, such as Escape when nothing took it, is no longer held in this app. The `escapeUnhandled` probe is removed.
- **Tests.** Shared 176 (3 skipped); transport 48; RelayBar 471 + 645 (60 skipped); mobile 196 and WebViewCheck. 0 failures. The release and iOS Simulator builds compile. Both `file-actions.txt` and both `viewer-answers.jsonl` files are unchanged.
- **Unproven.** No app was launched. These need a real event: typing in a page field, then clicking the list and pressing ⇧F; the same on iPad; ⌃⌥⌘K from iPad's More.

## Installed as build 45

On 2026-12-09 build 45 (`52bc20c0`) was notarized, stapled and installed over build 44. Signature, ticket and Gatekeeper passed; `--check-remote-files` passed its eight steps from the installed copy; the owner's data was unchanged. The interface check had not run, so the viewer slot, the PDF plugin and the actions are unproven on screen.


## Search sources as plugins (branch `feat/search-source-plugins`)

- **What.** The earlier search sources work merged on the current base. Both apps read every source on `ReaderKeys.SearchTextSources`. Prompt Search is one shared plugin with one node and one source. A search's access now gives only a companion's bytes (`companionBytes`), so neither app's search names a source. Mobile's index finds its documents by the budget with first claim.
- **Cost proof.** `SampleSearchSource` is one test-only file. Each app's tests mount it with one line, and it is found on this Mac and on a host in both apps.
- **Not shared.** Document text is still two sources: RelayBar's (this Mac only; on a host RelayBar finds documents through the helper's search) and File Search's on mobile. PDF text is RelayBar's, on this Mac only, in its PDF plugin folder.
- **Net production Swift.** About +1,256 lines, almost all from the merged branch: mobile's multi-source index and RelayBar's host search walk and reads.
- **Tests.** Shared 300, RelayBar 1,101, mobile 224 and transport 48 tests passed. WebViewCheck and the script tests passed, parity has 0 rows to fix, and the golden answers are unchanged. The Mac Release build and the mobile simulator build succeeded.
- **Unproven.** No app was launched. A real search on a host is still needed in both apps (`prompt` text, document text and the status line), plus Prompt Search off and on.

## Keys at window open and typing after ⌘F (branch `fix/keys-at-window-open`)

- **Keys missing after the window opened (build 45's check).** Two causes in `ReaderMenus`: before the reader's plugins load, its menus held no items, so ⇧⌘O at once had none; and each reopening drew new menus that `refill()` left empty, as its record of what was drawn still matched, so ⌘W and ⌘Z were gone. The menus now draw from the actions the plugins that are on declare until the reader has started, and each new drawing is filled.
- **⌘F in the viewer, then typing at once.** The check's picture shows the field focused and empty, not part of the word. Likely cause, not seen on screen: when the hold ended with the page holding the focus (the 1.5 s limit passing while the viewer left full screen), the letters were posted to the page and lost. They now go into the find field whenever it is drawn.
- **Tests.** One test each in `AppKeysTests` and `FieldTypeAheadTests`, failing before and passing after. Unproven until `--check-interface` runs on screen.
## Comments as a tool on a page (branch `feat/comments-as-page-tool`)

- **What.** Comments is one plugin in each app, mounted by one line. Its reader part declares a page tool (`CommentsTool` in the shared package: script, which pages take comments, the button's symbol and label, the opening rule for tables and notebooks). Each app has one file for the tool (`DocumentComments`, `ReaderComments`) and one for its views. Pages run every mounted tool's script and ask `PageTools` for the button, overlay, notice, menu, typing and leave guard; no viewer or reader screen names comments.
- **Unmount proof.** `acb29c35` removes both mount lines and the plugin's own tests, and every suite passed; `65a7eaa3` is its exact revert.
- **Kept different.** The Mac hides the button with no comments and has an in-page editor, "Add Comment", a once-a-second file check and a leave guard; mobile shows the count, uses popovers, says "Comment", refreshes every 15 s, has no leave guard and no switch.
- **Net production Swift.** +177: core −75, the Comments plugin +252 (mostly views moved from the screens and the tool conformances).
- **Tests.** Shared 298, RelayBar 1,102, mobile 211 and transport 48 tests passed, plus WebViewCheck and the script tests; parity has 0 rows to fix; the golden answers are unchanged; the Mac Release and iOS simulator builds succeeded.
- **Unproven.** No app was launched. Adding, editing and deleting a comment by hand, its marks, a host's comments and the context menu still need a real click or tap in each app.

## Installed as builds 46 and 47

Build 45's interface check exited 1 (167 passed, 9 failed, 14 skipped of 190); the four new failures were menu keys missing right after the window opened or reopened, fixed in `fix/keys-at-window-open`. On 2026-12-10 build 47 (`d7a1c3bc`) is installed with every plugin piece of this task: viewers, PDF, file actions, search sources and comments. Signature, ticket, Gatekeeper and `--check-remote-files` (eight steps) passed and the owner's data was unchanged. The interface check refused on a locked screen (exit 3), so nothing in build 47 is proven on screen.

## Smaller foundations (branch `chore/smaller-foundations`, from `5184d245`)

- **What.** The kernel loses optional needs, contribution claims, refusals and leases, the app-key reservation and the launch-time plugin needs check; the store's parts hold the store in place of four context protocols and six single-use service protocols. These only caught programmer mistakes no shipped plugin makes.
- **Net Swift against `5184d245`.** Production −1,216, tests −2,470.
- **Tests.** Shared 279, RelayBar 1,080 and mobile 202 (plus its XCTest cases) passed with warnings as errors; parity has 0 rows to fix; the golden answers are unchanged.
- **Kept.** The Plugins window's legend still lists Refused, though no feature reaches it now. No app was built for release, installed or launched.

## Smaller layers (branch `chore/smaller-layers`, from `e0c57b23`)

- **What.** The Plugins screens lose their drawing recorder, the unreachable Refused state (legend and mark) and two duplicate state enums; the screen-effect refusal reporter and its exit check go (a refusal is recorded and logged); the reader's six remote contracts become one (`RemoteFilesServing`, one service key); test-only queries go (`ViewerSessions`, `unmetNeeds`, `plugins(declaring:)`, `isOnMap`, `isExporting`).
- **Net Swift against `e0c57b23`.** Production −290, tests −286. The −1,500 target was not reached: what is left in the named layers is behaviour with real users.
- **Seen by a person.** The Plugins legend no longer lists Refused; nothing else.
- **Tests.** Shared 277, RelayBar 1,077, mobile 199 plus 14 XCTest cases passed with warnings as errors; parity has 0 rows to fix. No app was built for release, installed or launched.

## Revised Task 120 execution (2026-12-11, build 54)

Executed on feature branch `codex/phase-1b-2b-sleeps-and-store-cleanup` (based on `origin/main` `2bda51d4`) against the revised 2026-12-11 Task 120 specification.

- **Changes landed in this slice:**
  1. `LibraryStore` migrated to Swift `@Observable` with `OperationActivity` and manual forwarding removed; `StoreObservationTests` verifies search keystrokes, scan batches, and transfer progress ticks do not redraw unrelated views. Local folder children unified on `localFolders.results` and `FolderTreeBuilder` retired.
  2. Confirmed-dead code and unused kernel primitives removed (`TypingFields`, `Slot.drained`, `ActionNeed.session`/`FileActionHost.session`, `PluginDescriptor.requires`, `Plugin.settings`, `PreferenceStore.settings/update`, dead `ReaderScanningFeature.scan`, unread `HostAssetResult.companions` in Swift and Python helper).
  3. Cross-app sharing and internal deduplication landed for `DocumentReview` (`CommentsFile.mutated`, `CommentPageReport` anchoring/report helpers), `HouseStyle` (`Hairline`, `HouseClipboard`), `PreviewSupport` (`ImageThumbnail`), `ReaderCore` (`PDFReading` helpers, `KeyShortcut`/`SearchMatching` emphasis), `ObsidianMarkdownCompatibility.swift` (before/after WebKit rendered PNGs under `.build/markdown-check/{before,after}` for `ordinary-{light,dark}.png` and `extended-{light,dark}.png` are byte-for-byte identical, `diff -rq` exit 0), Mobile `HostWorkspace`/`PadWorkspace`, and Mac UI/tunnel/SFTP modules (with saved-tunnel JSON decode compatibility test).
  4. Both open UX parity rows closed: mobile notebook/table files fall back to plain text when their preview node fails, and Comments uses one shared switchable `CommentsTool.descriptor` / `SharedPlugins.comments` in both apps (per-host `CommentAccess` on mobile, with `ReviewAccess` identity guarding and live page re-attach when toggled while a document is open).
  5. `RemoteFileBroker` retains listings and libraries in memory for the opening session's lifetime (dropping 32-entry / 1-hour eviction while preserving all listing-authority checks and session scoping), and `RelayRemoteClient` drops stale-renewal/retry and 16-listing batch-split churn.
  6. `ActionPlacementGoldenTests` captured against the prior `GiveActions` fibers before replacing static built-in action fibers with `FeatureRuntime.registerStatic`, then extended to assert zero `actions.*` fibers exist and to cover both root (`at: nil`) and `"reader"` (`at: "reader"`) mounts (switchable plugin actions remain dynamic); seven `Session*` keys collapsed into one `RelaySession`; single-implementation `PageTools` replaced with direct Comments wiring gated by the Comments plugin.
- **Production Swift LOC (`Sources/`):**
  - `cf63478` (pre-Task-120): 63,248 lines (253 files)
  - `a277a317` (Task-120 peak): 75,644 lines (386 files)
  - `origin/main` (PR #43): 73,188 lines (367 files)
  - Current working tree (build 54 + mobile review fix): **70,390 lines (358 files)** — **−5,254 lines vs `a277a317`** (−2,798 lines vs `origin/main`).
- **Automated checks (all exit 0, 0 failures):**
  - `./scripts/test.sh all`: Python 22; `RelayTransport` 48; shared (`ReaderCoreTests` 11, `MarkdownRenderingTests` 59 with 2 skipped, `DocumentReviewTests` 55, `CompositionTests` 144 with 2 skipped); `RelayBarTests` 464 (39 skipped); `ReaderKitTests` 576 (18 skipped); `MobileCoreTests` 9 XCTest + 188 Swift Testing; `WebViewCheck` 11/11 PASS.
  - `./scripts/test.sh parity`: 2 definitions, 36/36 fixture cases, 64 ledger rows, **0 rows to fix**.
  - `plutil -lint Apps/RelayBar/Packaging/Info.plist Apps/RelayBarMobile/App/Info.plist`: OK.
  - `git diff --check`: clean.
  - iOS Simulator build (`xcodebuild -project Apps/RelayBarMobile/RelayBarMobile.xcodeproj -scheme RelayBarMobile -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/mobile-ios CODE_SIGNING_ALLOWED=NO build`): **BUILD SUCCEEDED**.
- **Local install (RelayBar 2.0.0 build 54):**
  - Notarized (`Accepted` by Apple with `AC_NOTARY`), stapled, backed up build 53 under `.build/app-backups/`, quit build 53 normally, installed into `/Applications/RelayBar.app`, and relaunched in background. (Follow-up edits after build 54 installation touch only MobileCore/MobileUI, comment text, tests, and docs; RelayBar compiled code is unchanged.)
  - Verified on installed bundle: `codesign --verify --deep --strict` OK, `xcrun stapler validate` OK, `spctl --assess --type execute` accepted (`Notarized Developer ID`), `RELAYBAR_BUILT_APP=/Applications/RelayBar.app` `ProductNameTests` 3/3 passed, owner `com.lx2026.RelayBar` defaults SHA-256 unchanged and preference files untouched.
  - Installed `--check-remote-files` against a live host: all 8 steps passed (home 0.90 s, list 0.07 s answered through helper, upload 0.52 s, find 0.06 s, fetch 0.24 s bytes match, download 0.09 s bytes match, delete 0.06 s, gone 0.06 s; exit 0). Against `nonexistent.invalid /tmp`: failed cleanly with exit 1.
- **Unproven / remaining before archiving Task 120:**
  - **Work 3 remaining:** Comments session controllers (`DocumentComments` vs `ReaderComments`) and comment row views, WebKit configuration/link routing (`ReaderLink` remains mobile-only), and PDF controllers (`PDFReaderModel` vs `ReaderPDF`) are still separate per app beyond the shared helpers extracted in this slice.
  - **Work 6 remaining:** `ReaderComposition.swift` still keeps its 23 core `FeatureNode` wrappers; flattening non-switchable core services into direct setup remains open.
  - `/Applications/RelayBar.app/Contents/MacOS/RelayBar --check-interface --pictures .build/interface-check/54` was not started while the owner was active at the Mac (HID idle 0 s) and remains unproven on build 54 until run under its 5-minute idle rule.
  - Physical iPhone/iPad UI checks on the revised tree (notebook/table text fallback, per-host Comments toggle, and direct Comments wiring) have not been run on a device.
