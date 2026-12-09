# Task 120 verification

## Work item 5, first part: golden answers, ReaderCore and the built-in kinds

Branch `feat/reader-core`, from `1f25eb1`. Built from the ReaderCore design's sections 1 and 3 (steps 0 and 1) and its
risk notes R1, R6 and R7.

### Golden answers (design §3 step 0), recorded at `1f25eb1`

Each app has `ViewerAnswersGoldenTests` and a record in `Tests/Golden/viewer-answers.jsonl` (RelayBar 2,623 cases,
mobile 357). The test computes every answer live and compares it with the record line by line; `READER_GOLDEN_RECORD=1`
writes the record again. The record was written by the first commit, before any kind or format lookup changed, and
every later commit passes it unchanged.

- RelayBar asks about 59 names: every extension of `PreviewFileTypes`, none, `xyz`, `out`, and `JPG`, `Md` and `PDF` in
  capitals. Per name: format found by a scan and by browsing, viewer, image/video/media, symbol, chip, words, Type row,
  the type filters that include it, the tile's thumbnail source, file facts only, capture header, Rendered/Source
  switch, first tile chip, first-page tile, find, Refresh reloading the page, cache key by content, host comments,
  pairing as media with More Image Formats on and off, a host original's limit, its Settings kinds, its structured
  plugin and the missing-picture symbol in each place. Then for each of 15 settings (default; each of the seven
  Settings > Previews kinds off; PDF at 40 MiB; text at 1 MiB; More Image Formats, Notebook Preview, Table Preview,
  Prompt Search and Comments off) and each place (this Mac, a host, a host without Python 3): the registry kind and
  limit, the Settings limit, the preview kind, shows PDF, may render structured, the Show/Hide Details flag, the file
  view's place, reading progress, Comments button, page history, page tile, glyph tile, and "exceeds the viewing
  limit" and "has no preview" at 0, 11, 50, 150 and 600 MiB.
- Mobile asks per format: viewer, offline limit, HTML, Comments button, find bar, ready when opened, and its
  registration with More Image Formats on and off; per name (61): folder glyph with More Image Formats on and off,
  listed as a document, document, can follow, held faintly, reports ready, pairing, comment document; and for 5
  settings of the demo host (default; More Image Formats, Notebook Preview, Table Preview and HTML Scripts off for
  that host) the host realm's and the root's registration, the format a saved document reads as with no live realm,
  the plugin a document or image needs, and More Image Formats.
- Mobile reads only from hosts, so its record has no "this Mac" place.

To make each answer callable, the questions asked inline in a view or a store were moved, unchanged, into named
functions that the view or store now calls: `LibraryStore.infoFlag(for:)` (one place for Show/Hide Details' flag,
used by `showsInfo` and `toggleInfo`), `findsText(in:)`, `refreshReloadsPage(_:)`; `ReaderComposition`
`showsSourceSwitch`, `showsReadingProgress`, `showsCommentsButton`, `showsPageHistory`, `drawsPageTile`,
`drawsGlyphTile`, `firstTileChip`, `missingPictureSymbol`, `tileIsFirstPage`; `FileView.place(_:previews:)`;
`DetailsRail.captureHeader`; `ImageMetadataReader.readsFileFactsOnly`; `ImageRepository.thumbnailSource`;
`RelayRemoteClient.keysByContent`; mobile `ReaderScreen.takesComments`, `findsText`, `readyWhenOpened` and
`MobileComposition.savedFormat`. `ThumbnailCard` and mobile `FileKind` lost `private` so the tests reach them. The
view-builder switches that are a plain function of the viewer (the media stage's content, mobile's caption, bar,
Find menu and share preparation) are covered by the viewer answer and by `ViewerChoiceTests`. `ViewerChoiceTests`'
count of switch sites on the Mac went from 16 to 14: Show/Hide Details' two switches became one, and the kind words
read the catalog. The mobile count stays 11.

### ReaderCore (design §1)

`Packages/AppComposition/Sources/ReaderCore`, 11 files, 1,054 lines, with `ReaderCoreTests` (decoding of old kind
names, catalog lookups, a contribution living exactly as long as its feature). Built by the shared package, RelayBar's
package and the mobile package (Swift 6 tools) with warnings as errors; the target enables strict concurrency
checking. Every contract of §1 is there: `FileKindID` and `ViewerID` with legacy decoding (values and dictionary
keys), `FileKindDefinition`, `KindCatalog`, `FileViewerDefinition` with capabilities, presentation, readiness, held
drawing, rail, limits, remote policy and tiles, `ViewerSession`, `ViewerFile`, `ViewerFileAccess`, `ViewerPhase`,
`OutlineModel`, `HeldPicture`, `ViewerContext`, `ViewerViewContribution`, `ViewerChrome`, the page tool
(`PageToolContribution`, `PageTool`, `PageToolHost`, `CommentAnchoring`, `LeaveGuard`, `ToolMenuItem`,
`TypingField`), the file action (`FileActionContribution`, `FileActionContext`, `FileActionHost`, `KeyShortcut`,
`FileActionPlacement`, and `FileActionRegistry` answering a place's items in order), the search text source, the
details section, `ReaderExtension`, `ReaderPlugin`, `PreviewSetting`, `ReaderPlace`, `ReaderKeys`, and the check and
gallery board contributions.

Where this differs from the design, and why:

- **Contributions (R1).** `feat/plugin-kernel` had no commits when this was built, so ReaderCore's keys conform to
  `ReaderContributionKey` and are collected by `ReaderContributions`, both in `ReaderContributions.swift` and nowhere
  else. The collector keeps an entry while its feature runs and refuses a second entry of one id, as §0 asks. When the
  kernel lands, that file becomes a thin alias of its key and port.
- **`KindCatalog` is an immutable `Sendable` class, not a `@MainActor` `ObservableObject`.** `PhotoFormat` is asked
  from listing and scanning work off the main actor, so the catalog must answer from any thread. A catalog that
  follows runtime contributions is made from `ReaderContributions.entries`.
- **`FileKindDefinition.title`** is added: mobile's registrations have titles ("Json", "PDF") that are neither a
  Settings row nor the Type row.
- **`ViewerContext.find` is `any ViewerFindHost`**, a one-method protocol, because the shared `FindController` (§6.1)
  is a later piece; that controller will conform to it.
- **`ReaderLink` is named `ViewerLink`**: mobile already has a `ReaderLink` type.
- **`ReaderPlugin` and every contribution are `Sendable`** with `@MainActor @Sendable` closures, which the Swift 6
  mobile target needs for a list of plugins kept as a constant (found by the mobile test-only plugin).
- **Strict concurrency (R6).** The shared package's tools version (5.9) cannot set the Swift 6 language mode on one
  target, so ReaderCore enables strict concurrency checking; the mobile package's Swift 6 test target compiles against
  it, which is where the `Sendable` gap above showed.
- The built-in viewers' `makeSession` throws "not on the stage yet": sessions are §3 step 2, a later piece.

### Built-in kinds (design §3 step 1)

`ReaderKit/Models/BuiltInKinds.swift` and `MobileCore/BuiltInKinds.swift` declare each app's kinds, viewers and
built-in extensions (RelayBar's carry the Settings > Previews rows; mobile's notebook and table extensions carry
Notebook Preview and Table Preview). `PhotoFormat` reads its viewer, symbol, scan and browse decisions from the catalog
and gains `kind` and `definition`; `PhotoItem.kind`, the kind chip and words and the type filter read the catalog.
Mobile `Format` reads its viewer, registration (extensions, title, limit) and offline limit from the catalog.
`ReaderViewer` is read from the kind's `ViewerID`. `BuiltInKindsTests` in each app holds each declaration to the live
answers (capabilities against find, Refresh, progress, Comments, history and Rendered/Source; presentation, held
drawing, readiness, rail, tiles and chip on the Mac; find, Comments, readiness, held drawing, offline limit and player
fetch on mobile; each kind's folder glyph against mobile's folder rows), checks RelayBar's declared Settings rows
against `ReaderComposition.descriptors`, and reads saved data: every `PhotoFormat` value as written by build 44 reads
as its kind; a `reader-preferences.json` of build 44's shape with a choice for all seven kinds opens with every choice
and unchanged; every mobile format name is its kind. Mobile writes no kind name to disk.

R7: `ReaderPreferenceDocument.validate()` now keeps a Settings > Previews choice for a kind this build does not have,
instead of refusing the whole document; a known kind's choice is still checked. Tested with a document holding such a
choice, which loads and keeps it through a save.

### Test-only plugin (design §8.5, amendment A2)

`SampleKindPlugin` in each app's tests declares the kind `test-sample-kind` (extension `smpl`) as its extension's
static kind and through a feature contributing it to `ReaderContributions`. The catalog of the built-in extensions
plus the plugin answers it, takes nothing else, and the built-in catalog does not have it; the contributed kind leaves
with its feature; and a scan of each app's `Sources` finds no file naming the plugin, its kind or its extension. It is
the start of the acceptance plugin: its page tool, file action and search source join it as those contracts get their
hosts in later pieces.

### Counts

Production Swift lines at `1f25eb1` and now: RelayBar 36,230 → 36,407; mobile 12,217 → 12,326; shared 12,208 →
13,262 (ReaderCore 1,054). Nothing a person can see or do changed; no `ux-parity.md` row changed.

### Checks run

- `./scripts/test.sh all`, exit 0, no failures: the shared package's bundles (ReaderCoreTests 5, MarkdownRenderingTests
  59 with 2 skipped, DocumentReviewTests 40, and the rest), RelayBar's runs of 431 (38 skipped), 492 (17 skipped) and
  108 (2 skipped) tests, and the mobile package's 48 and 117 tests (113 before this piece, plus its four
  `BuiltInKindsTests`). Both golden tests and both test-only plugins passed. Skips are the opt-in suites that need a
  live host or a display, as before this piece.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 shared fixture cases, 61 ledger
  rows, 0 to fix.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched. Every answer is held by the golden records and tests, not by a
look at the reader on screen; the reader on screen is unproven for this piece.

## Work item 7: shared engines (6.1, 6.3 to 6.6, 6.8 and the small helpers)

Branch `refactor/shared-engines`, from `c3ff0e8`. Built from the ReaderCore design's section 6 in its move order. The
comments controller (6.2) is left to the piece that builds §4's hosts, as the design orders; 6.7 is the
`ViewerFileAccess` contract of item 5 and has no shared code. What each engine now does, and the differences each app
keeps as a parameter, are in [Composition](../system-specs/shared/composition.md#shared-engines).

### What moved, and what stays in each app

- **6.5 Search text** (`PreviewSupport/KeyedSearchTextCache.swift`). RelayBar's cache made generic over its key; RelayBar
  keeps `SearchTextCache` as its name for the file-id cache, as its test files import both modules. The mobile
  `IndexedBody` keeps only its saved shape; a test reads a file in the shape build 44 wrote. The mobile index keeps
  texts uncompressed (`compact: false`): compressed, its name-query median rose from about 60 ms to 105–110 ms and
  failed `FileSearchPerformanceTests`; uncompressed it measured 48 ms (names) and 46 ms (texts) against 100 ms and
  300 ms targets. Commit `e12cbb5`'s message still says the mobile index compresses; `b9b90dd` undid that.
- **6.6 Image details** (`PreviewSupport/ImageFileDetails.swift`). `ImageMetadataReader`, the prompt search, the remote
  client's companion texts and the mobile reader read size, camera fields and companions through it.
- **6.8 Website probe** (`PreviewSupport/HTTPServiceProbe.swift`). RelayBar's loopback probe and the mobile title fetch;
  the mobile fetch now also refuses cookies, cache and stored credentials and awaits its session's teardown, which
  nothing on screen shows. The test server moved to `CompositionFixtures`.
- **Helpers.** `ContentDigest.sha256Hex` replaced six copies; `AsyncSemaphore` replaced RelayBar's decode slots, its
  video readers' and probes' slots, the mobile thumbnail slots and the web route pool's turn. Not replaced, as they are
  not the same thing: the remote client's priority-ordered read slots, the mobile preview slots (cancellable waiters)
  and local root access (a count of holders). The remote path and name rules moved to `DocumentReview`;
  `RemoteFileProtocol` now depends on `DocumentReview` (a merge note for `refactor/host-contracts`, which moves that
  target). The mobile listing now refuses a name over 4,096 bytes and review paths over 16,384 bytes, as RelayBar's
  wire already did.
- **6.1 Find** (`DocumentReview/FindController.swift`). One state and request-token engine with `Rules` for the
  differences. RelayBar's `DocumentFind` keeps the viewer on show, its library marks and revealing the source; the
  mobile `ReaderFind` is the shared controller with its page scripts. The mobile count is now optional, read as 0 in
  its views, so its bar looks as before. Not built as the design listed: the reveal-source hook stays in RelayBar, the
  only app with a source view to reveal.
- **6.3 Page builder** (`DocumentReview/DocumentPageBuilder.swift`). Both apps' Markdown, HTML, JSON, text, notebook
  and table pages; `DocumentHTML` keeps RelayBar's 10 MiB check, its palette words and its public names, which its
  tests call. Reading bytes as text and the messages stay each app's. The design's `build(bytes:ext:kind:options)`
  takes the text as well and no extension: RelayBar maps the extension to a kind (the shared file types live in
  `PreviewSupport`, which `DocumentReview` does not import), the mobile app its format.
- **6.4 Scheme handler** (`DocumentReview/DocumentSchemeHandler.swift`). The request check, the task map, stopping and
  cancelling, a failure hook, `SchemePolicy` (scheme, headers, meta policy, budget, response) and
  `DocumentResourceSource`. RelayBar's renderer answers through a subclass that holds it weakly, in place of its weak
  wrapper; the mobile handler is a subclass with the same initializer. Each app's content security policy is
  unchanged, byte for byte.

### Counts

Production Swift lines at `c3ff0e8` and now: RelayBar 36,407 → 35,916; mobile 12,326 → 12,222; shared 13,262 → 14,377.
The shared copies are longer than either app's because they carry both apps' rules and their comments.

### Checks run

- `./scripts/test.sh all`, exit 0, no failures: CompositionTests 124 (2 skipped), DocumentReviewTests 51,
  MarkdownRenderingTests 59 (2 skipped), ReaderCoreTests 5, RelayBar's 492 (17 skipped) and 431 (38 skipped), the
  mobile package's 119 and 48 Swift tests and 6 XCTest cases. New shared tests: `SearchTextCacheTests` (6),
  `ImageFileDetailsTests` (4), `HTTPServiceProbeTests` (3), `SharedUtilityTests`, `RemotePathRuleTests`,
  `FindControllerTests` (4), `DocumentPageBuilderTests` (3), `DocumentSchemeHandlerTests` (2). No existing test was
  changed; both golden records are unchanged and their tests passed.
- `FileSearchPerformanceTests` run twice with nothing else building: medians 48 ms and 49 ms (names, target 100 ms),
  46 ms twice (texts, target 300 ms).
- `READER_SNAPSHOT_DIR` set for `SearchSnapshotTests`, `JSONDocumentTests` and `PDFViewerTests/testPictureAPDF`: 9 tests
  passed off screen; the find-in-document and page-marks pictures, light and dark, show the count "1 of 2", the
  current match, the other match and the library mark as before.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 fixture cases, 61 rows, 0 to fix.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator SDK: both succeeded.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed and no live host was used. The find bar, the
pages, the scheme's answers and the website labels on screen in either app are unproven for this piece; the mobile app
was built, not run.
