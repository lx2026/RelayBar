# Task 120 verification — A new capability is a small plugin

Each builder writes the section for the Work items it built.

## Items 1 and 2 — the kernel carries plugins; both apps on the kernel

Branch `feat/plugin-kernel`, from `1f25eb1`, 2026-12-08.

### Design note (written before the code)

**Contribution keys.** Many providers, one collector.

```swift
public protocol CompositionKey { static var name: String { get } }          // ServiceKey and ContributionKey refine it
public protocol ContributionKey: CompositionKey {
    associatedtype Entry
    static var inherits: Bool { get }                                        // default true
}
@propertyWrapper public struct Contribute<K: ContributionKey>                // wrappedValue: Contributor<K.Entry>
@MainActor public final class Contributor<Entry> {
    public func add(_ value: Entry, id: String, order: Int = 0) throws
    public func remove(_ id: String)
}
@propertyWrapper public struct Collect<K: ContributionKey>                   // wrappedValue: Contributions<K.Entry>
@MainActor public final class Contributions<Entry>: ObservableObject {
    @Published public private(set) var all: [Contribution<Entry>]           // stable order
    public var entries: [Entry]
    public subscript(id: String) -> Entry?
    public func observe(_ changed: @escaping @MainActor ([Contribution<Entry>]) -> Void) -> ContributionObservation
    public func lease(_ id: String) -> ContributionLease?
}
public struct Contribution<Entry>: Identifiable { id, value, order, contributor }
FeatureRuntime.contributions(_ key: K.Type, realm: String? = nil) -> Contributions<K.Entry>   // the shell's view, as `port`
```

- *Realms.* A realm isolates a contribution key exactly as it isolates a service key (`isolating:` takes either). A collector sees the entries given in its own realm and, while the key `inherits`, those of each enclosing realm that isolates the key and finally the root: nearer first. A key that does not inherit (the preview format registries, which each realm builds alone) sees its own realm only.
- *Order.* Realm nearness, then the entry's `order`, then the contributor's position in the tree, then the order of `add`. It does not depend on which feature happened to load first.
- *Lifetimes.* `add` is only accepted from a running feature and registers an effect in that feature's `EffectScope`. An entry given while loading becomes visible when its feature becomes active, as an offer does. Withdrawal, failure or a reload revokes every entry of the feature synchronously, in the same call that stops the feature admitting work; collectors are told at once (`observe` is synchronous). The effect's undo awaits the drain: the feature does not finish unloading until every `ContributionLease` on its entries is released. A collector that hands an entry to something long-lived (the preview registry's open sessions) holds a lease until it has closed what the entry made.
- *Graph.* `FeatureGraph.Node` gains `contributes` and `collects` (key names); `FeatureGraph.Edge` gains `kind` (`.need`, `.optional`, `.contribution`). A contribution edge runs from the contributing feature to each collector that can see its realm, so the map draws contributors left of their collector. `isSatisfied` says the contributor has a live entry. `dependents(of:)` adds the collectors that would lose an entry; they stay loaded, so nothing is added beyond them.

**Tree-bound plugins.**

```swift
public struct PluginDescriptor { id, title, summary, symbol, isOnByDefault, group: String, requires: [String] }
FeatureNode.plugin(_ plugin: PluginDescriptor, enabled: Bool,
                   @FeatureTreeBuilder build: () -> [FeatureNode],
                   @FeatureTreeBuilder fallback: () -> [FeatureNode] = { [] }) -> [FeatureNode]
FeatureGraph.Node.plugin: String?          // stamped by the runtime on every node of `build` and below
FeatureGraph.Node.fallbackOf: String?      // on the nodes of `fallback`
FeatureGraph.placements: [PluginPlacement] // each place a plugin is declared, on or off, with its realm
[FeatureNode].pluginPlacements             // the same read from a tree without running it
```

The descriptor no longer names features. Where the tree declares a plugin, the runtime knows the nodes it owns; when it is off the declaration is still recorded as a placement, so the composer knows where a plugin could be (per host or app-wide) without a list. `features`, `realmRelativeFeatures`, `reconfigures`, `mounted(features:…)`, `RelayPlugins.mountedInReader` and `excluding(_:)`-style matching go; `PluginComposer.owns` reads the stamp. What a switch reloads is no longer declared either: it is the consumers of the plugin's optional needs and contributions, which the graph has as edges.

**Optional need.** `@OptionalNeed(Key.self) var value: Key.Value?`. A feature with one loads whether or not anything offers the key. While the tree names a provider in its realm it waits for that provider to be live (unless the provider failed), so it never loads once without and again with it. When the provider is added to or removed from the tree, or its value is replaced, the feature reloads: it is retired in the same synchronous pass as the provider, so a format registration it holds is gone before the provider's own loads. The edge is drawn as `.optional`, satisfied when no provider is named or the provider is live, and `dependents(of:)` follows it like a need.

**Subtree mount.** `runtime.mount(at path: String?) -> SubtreeMount` with `set(_ nodes:) throws`, `id(_ relative:)`, `statuses`, `failures` (each failed or stuck node of the subtree once, with its reason) and `unmount(within:) async -> [FeatureStatus]`. The runtime grafts the mount's nodes under the node at `path` of the owner's tree (at the root for `nil`); the owner and the mount set their trees independently. `FeatureRuntime.failures(excludingMounts:)` gives the owner the same report without the subtree.

**Plugin settings slices.**

```swift
public protocol PluginSettingsKey { associatedtype Value: Codable & Equatable & Sendable; static var owner: String { get }; static var defaultValue: Value { get } }
public struct PluginSettings: Codable, Equatable, Sendable {
    public subscript<K: PluginSettingsKey>(_ key: K.Type) -> K.Value                 // app-wide
    public subscript<K: PluginSettingsKey>(_ key: K.Type, scope: String) -> K.Value  // per host
    public mutating func forget(scope: String)
}
public protocol PluginSettingsDocument { var pluginSettings: PluginSettings { get set } }
extension PreferenceStore where Value: PluginSettingsDocument { settings(_:scope:), update(_:scope:_:) }
```

A slice is stored as a JSON value under its owner's id, only when it differs from its default. Forgetting a host removes every slice under its scope in one call.

**How each old mechanism maps.**

| Before | After |
|---|---|
| Mobile `Registry<Entry>` + `Provide` nodes (`page-kinds`, `locations`, `start-sections`, `file-actions` at the root and in each host, `pages`, `document-observers`, `web-routes`, `service-labellers` in each host) | Contribution keys `Pages`, `Sections`, `FileActions`, `Locations`, `DocumentObservers`, `WebRoutes`, `ServiceLabellers`; the host's `workspace` feature collects what the shell shows, `readers` collects document observers, the network feature collects routes |
| `FileCommand` and the id checks in `FileActionButtons` | A `FileAction` says its own label for a row and performs through a `FileActionContext` |
| Mobile `preview-formats` `Provide(FilePreviewRegistry)` + formats registering into it | Formats contribute to `PreviewFormats` (not inherited); the realm's `previews` feature collects them, owns the registry and offers it |
| Mac `DocumentText` + `PDFText` + `PromptSearch` | One `SearchTextSources` key, collected by `search` |
| Mac `Metadata` + `HelperMetadata` | One `MetadataSources` key, collected by the shell through `contributions` and by `metadata` users |
| Mac `Comments` + `RemoteComments` | One `CommentStores` key; each entry says whether it serves this Mac or a host |
| Mac preview formats `@Need(Previews)` (edges pointing from the registry to the formats) | Formats contribute to `PreviewFormats`; `previews` collects them into its registry, edges from format to `previews` |
| Data Saver's `saver:`/`deferred:` booleans; More Image Formats' `extendedImages:`; Table Preview's `plainTables:` | `@OptionalNeed` of a key the plugin's node offers |
| `ReaderFeatureMount`, `mounted`/`started`/`closing`/`shutdownComplete`/`shutdownTask`, two `statusesChanged` filters, prefix-filtered shutdown | `SubtreeMount` |
| Mac `reader-preferences.json` `previews`; mobile `prompts`, `pinnedServices`, `serviceTitles`, `localhostChoices`, `destinations`, `certificates`, `pinnedPlaces` | Plugin settings slices; the old keys are read when the new one is absent |
| `PaperAppearance.plugin` with no feature, the Mac's Combine sink and empty node, mobile's two `Provide(PaperSurface)` nodes and its palette call in `rebuild` | `PaperAppearanceFeature` in `HouseStyle`: offers `PaperSurface` and, outside a host, applies the palette when it loads and restores the standard form when it unloads |
| `services` (Mac) / `service-labels` (mobile); nodes `prompt-search` / `search-prompts` | `service-labels` in both, the Mac reading `services` from a saved file; node `prompt-search` in both |
| `ReaderSettings` proxy and the Combine copy of plugin choices | The reader observes its `PreferenceStore<ReaderPreferenceDocument>` and the app's plugin choices directly; Settings writes the store |
| `switch plugin.id` in mobile `SettingsScreen` | `PluginDescriptor.group` |

### What was built

**Item 1, the kernel** (`Packages/AppComposition/Sources/Composition`):

- Contribution keys: `Contributions.swift` (`ContributionKey`, `@Contribute`, `@Collect`, `Contributions`, `ContributionLease`), with realms, order, synchronous revoke, an awaited drain, and edges in `FeatureGraph` (`Edge.Kind.contribution`, `Node.contributes` and `collects`). `FeatureRuntime.consumers(of:)` adds the collectors to `dependents(of:)`.
- Tree-bound plugins: `FeatureNode.plugin(_:enabled:build:fallback:)` in `Feature.swift`; the runtime stamps `Node.plugin` and `fallbackOf` and records `FeatureGraph.placements`. `PluginDescriptor` has `group` and `requires` and names no features. `features`, `realmRelativeFeatures`, `reconfigures`, `mounted(features:)`, `mountedInReader` and the composer's id matching are gone; `PluginComposer` reads the stamps. `PluginChoices.renamingFormerIDs(of:)` reads choices saved under a former id.
- `@OptionalNeed` (`Feature.swift`), used by `preview.image` for More Image Formats on the Mac and by the mobile formats, files and search features for More Image Formats, Table Preview and Data Saver.
- `SubtreeMount.swift`; `ReaderFeatureMount` is gone.
- `PluginSettings.swift`, used by the Mac's `reader-preferences.json` (`preview.<kind>`) and the mobile preference document (pinned places, pinned websites, website labels, localhost choices, prompt indexes, host network), forgotten with the host.

**Item 2, both apps on the kernel:**

- Mobile `Registry<Entry>` and every `Provide` node for a registry: `Pages`, `Sections`, `FileActions`, `Locations`, `DocumentObservers`, `WebRoutes` and `ServiceLabellers` are contribution keys (`Registries.swift`, `CompositionTree.swift`). `FileCommand` is gone; a `FileAction` answers for its row through `FileActionContext` and acts through `FileActionEffects`. The `preview-formats` node is `PreviewFormatsFeature`, which collects `PreviewFormats`.
- Mac pairs: `SearchTextSources` (document text, PDF text and Prompt Search, collected by `search`), `MetadataSources` (the plain reader and RelayBar's helper, chosen per file by the shell), and `CommentStores` (this Mac's comments at the root, a host's in the remote realm). `HelperMetadata`, `Comments`, `RemoteComments`, `DocumentText`, `PDFText` and `PromptSearch` keys are gone.
- Preview registry edges: formats give `PreviewFormat`s (`PreviewSupport/PreviewRegistry.swift`) and the place's `previews` feature collects them, so each format is an edge into `previews` on both apps' maps.
- One Paper Appearance feature, `PaperAppearanceFeature` in `HouseStyle`, in both apps.
- One id per plugin: Website Labels is `service-labels` in both apps; RelayBar reads `services` from a saved file (test `PluginTests` "old file with services loads").
- `ReaderSettings` and RelayBar's Combine copy of the plugin choices are gone: the app keeps one `ReaderPreferences` for its run, Settings writes it, and an open reader observes its store and the app's plugin choices directly.
- The mobile `switch plugin.id` in `SettingsScreen` is gone; the list groups by `PluginDescriptor.group`.

### What a person could notice

- The Feature Map: contribution edges, the `paper-appearance` node while Paper Appearance is off (its standard fallback), `service-labels` in place of `services`, the reader's `search` node, mobile registry nodes gone, and preview formats drawn into `previews`. Node details list contributions under Offers.
- The mobile website browser says "Waiting for website routes…" until the host's routes are given. The text is not new: build 44 showed it while the routes registry did not yet exist, then drew the website page with no routes for the moment before the first route was given. The text now stays through that moment instead (corrected by the review fixes, A5).
- Nothing else: the Plugins lists, Settings and every reader screen are unchanged in the pictures below.

### Plan and code

- The plan's `requires` is carried on the descriptor; no plugin in either catalog requires another today.
- Notebook and Table Preview contribute their extensions (`RenderedFormats`) instead of reloading the document format, so switching them reloads no format and leaves the file on show alone.
- `consumers(of:)` is separate from `dependents(of:)`, because a collector stays loaded when an entry goes.
- A format whose extension another format already claims was left out of the registry and named in `conflicts`. The review fixes (B1) replaced that: the kernel refuses the later format and its feature fails with the reason, as the registry's throw did before. No format in either app overlaps another.
- `reader-preferences.json` still carries an empty `previews` object, because build 44 requires the key.
- Two flaky tests were root-caused on the way. `PDFReaderTests.testAPDFLeftWhileTheOneBeforeWasHeldOverItIsNeverPictured` failed about 1 run in 6: under load PDFKit draws a page for a view that has already left its window. `PDFReading.waitUntilDrawn` now counts a draw only while the view is in a window (8 of 8 runs passed after). `PDFReadingTests.testMarkingMatchesTakesASmallBoundedSliceOfTheMainActorAtATime` failed in one full run: its ticker was a task of its own, so when the test's task was escalated the search's main-actor turns ran ahead of the ticker. The ticker and the search are now children of one task group, so both are raised alike; 12 of 12 runs passed after, against about 1 failure in 12 before. That rate is too low for 12 runs to prove the fix.

### Lines of production Swift

| | Before (`1f25eb1`) | After |
|---|---|---|
| `Packages/AppComposition/Sources` | 12,208 | 13,116 |
| `Apps/RelayBar/Sources` | 36,230 | 36,244 |
| `Apps/RelayBarMobile/Sources` | 12,217 | 12,354 |
| Total | 60,655 | 61,714 |

The kernel grew by the new mechanisms; the apps are about level, because the removed registries, pairs, proxy and mount were replaced by contributions with comments, the `FileAction` contract and the plugin settings keys.

### Checks run

At `d634718`, 2026-12-09:

- `./scripts/test.sh all`, exit 0: AppComposition 131 XCTest (2 skipped) and 48 swift-testing, DocumentReview 59 (2 skipped) and 40, RelayBar 486 (17 skipped) with ReaderKit 431 (38 skipped), mobile 113, the transport and preview scripts all PASS.
- `./scripts/test.sh parity`, exit 0: 0 rows to fix.
- RelayBar Release build (`xcodebuild … -configuration Release … CODE_SIGNING_ALLOWED=NO build`): BUILD SUCCEEDED.
- Mobile app for the iOS Simulator SDK (`xcodebuild … -scheme RelayBarMobile -destination 'generic/platform=iOS Simulator' … CODE_SIGNING_ALLOWED=NO build`): BUILD SUCCEEDED.
- `git diff --check`: clean.

Pictures, taken off screen in light and dark, are in `assets/120-kernel/before` (at `1f25eb1`) and `assets/120-kernel/after`: RelayBar's Plugins window (`PluginsWindowSnapshotTests`), the shared composer (`ComposerSnapshotTests`) and the mobile Plugins, iPad Plugins, plugin detail and Settings boards (`ScreenGallery`). They differ in the map and in the node detail only; the mobile Settings boards differ in the demo device key, which is made anew on each run.

### Not exercised

The installed app, a live SSH host, a device, and any real click, key or window: unproven for this item. No install was made; installing is item 10's.

## Items 1 and 2: review fixes

Branch `fix/kernel-review`, from `merge/plugin-kernel` at `b174799`. Every finding of the kernel review (A to G) and
of the merge review (M1 to M9) is listed with what was found, what changed and the test that holds it. Commits:
`3cb0458` (A to G with M3, M4 and M7), `3583330` (M5), `736d1d9` (M2), `92b5dd2` (M8, M9), `62ffbc7` (M6), and the
record and system specs after them.

### Things a person can notice (A)

- **A1, order of menus and lists.** Found: lists were sorted by the contributor's place in the tree, so mobile's file
  menu with Delete with Undo and Log Follow on read `[Delete…, Follow log, Pin, Open]` where build 44 read
  `[Follow log, Pin, Delete…, Open]`, and Open Location could list the path match first. Changed: a collector orders
  entries by the `order` each entry declares, then by id; tree position and load time no longer count. Each entry's
  order is declared where it is given (`LocationOrder`, the file actions' orders). Tests, one per menu or list:
  mobile `everyMenuAndListBuiltFromContributionsKeepsBuild44sOrder` (file menu `follow, favourite, delete, open`,
  reader bar `favourite`, row `open`, Locations `path, port, host-port, address, pinned, prompt, remote-address,
  host`, each also after the plugins load in reverse), the Home sections check in `MobileTests`, RelayBar
  `testEachListBuiltFromContributionsKeepsItsDeclaredOrder` (metadata sources, search text sources) and the
  kernel's `testAListFollowsDeclaredOrderNotTreePositionOrLoadTime`.
- **A2, HEIC, WebP and GIF flashing as files.** Found: the library resolved additions from the running More Image
  Formats node, so they listed as files until it loaded. Changed: `LibraryStore` reads the additions from the tree's
  placements (`runtime.runs`), true from the moment the tree is set; it follows the runtime's graph. Test:
  `testAnAddedImageFormatListsAsAnImageBeforeItsNodeRuns`.
- **A3, Comments menu items.** Found: at `8e6d4d5` (`ReaderMenus.swift` 109) the items showed whenever the Comments
  plugin was on (`commentsShown = isPluginEnabled(comments)`, Add enabled by `commentsShown && comments.canAdd`); after
  the merge they followed the comment store's contributions, so they were missing while the comments feature loaded
  and while it had failed, two windows where build 44 showed them. Changed: `offersComments` follows the plugin's
  placement (`runtime.mounts`), so the items show exactly when they did in build 44. Test: the comments check in
  `ReaderHostTests` (still offered while the comments feature is held out of the tree).
- **A4, Settings > Previews errors.** Found: a switch or limit change stored the choice and left the reader to apply
  it, sending a failure to the reader. Changed: while the reader is open, Settings > Previews changes go through it
  (`setEnabled`, `setMaximumBytes`, `setShowsRemoteFolders` are `async throws`), the reader applies them, and a
  failure is thrown back to Settings, which shows it as before; the reader's own error handler is not called. Test:
  the settings check in `ReaderHostTests`.
- **A5, "Waiting for website routes…".** Found: build 44 showed the text while the routes registry did not exist
  (`HostWorkspace.swift` 545 at `8e6d4d5`) and then, until the first route was given, drew the website page with no
  routes. The text now shows until the routes are given, so it stays through that moment instead of an empty page.
  The record's line in "What a person could notice" said it was new; it is corrected above. No code change: the only
  difference is that a moment of an empty page during a host's load is now the waiting text. Unproven on a device.
- **A6, PDF draw wait.** Found: a draw counts only while the view is in a window. Changed: `waitUntilDrawn` asks
  whether the view is on screen on each poll, so a view in a window returns as soon as it is drawn (within one 4 ms
  poll, as before) and a view put in a window later returns once it is drawn there, not after the full wait. No path a
  person sees waits longer: what a person sees is in a window. Test: `testAViewerKnowsWhenThePageOnShowIsDrawn` (in a
  window, under 50 ms; in a window only after 100 ms, between 100 ms and 1 s).

### The Plugins screen cannot drift (B)

- **B1, one duplicate rule.** Changed: two entries of one realm may not share an id or a claim (`ClaimingEntry`; a
  preview format claims its extensions). The entry of the feature later in the tree is refused, whichever added
  first, and that feature fails naming the feature that gave it first, so its plugin shows the reason and never
  Running. `FilePreviewRegistry.conflicts` is gone. Tests: `testOfTwoFeaturesThatSuspendBeforeAddingTheLaterInTheTreeFailsWhicheverAddsFirst`
  (both features suspend before adding) and `testASharedClaimIsRefusedByTheSameRule`.
- **B2, no "is plugin X on" outside the kernel.** (Corrected in the second round, R3.) Changed: both apps ask `runtime.runs(_:in:)` (placed and none
  failed) or `runtime.mounts(_:in:)` (placed) instead of the saved choice: RelayBar's `mayRenderStructured`,
  `settingsID`, Comments and the library's additions; mobile's realm services (`RealmServices`: More Image Formats,
  Data Saver, Paper Appearance), `MountedPlugins` for screens, and the missing-plugin notice, which now names the
  plugin from the extensions' own declarations (`[ReaderExtension].plugin(listing:in:)`) and the tree's placements.
  The reader's copy of the choices is a tree input only. Tests: `PluginChoiceReadsTests` in each app scan every source
  file. Their `notYet` lists are empty. The reads they allow are the kernel's inputs and the Plugins screen: RelayBar
  `RelayBarComposition` `tree`, `makePluginComposer`, `isPluginEnabled` (the composer's answer) and
  `ReaderComposition` `tree`, `mediaNodes`; mobile `Stores.swift` (the document that saves the choices) and
  `CompositionTree` `tree`, `composer`, `init` (replanning when the choices change). Mobile test
  `aMissingPluginIsNamedFromWhatThePluginsDeclareAndWhatTheTreeMounts`.

### Kernel faults (C)

- **C1.** `shutdown()` now takes out subtrees mounted at the root. Test: `testShutdownTakesOutASubtreeMountedAtTheRoot`.
- **C2.** A mount's statuses are the features it set, not the owner's nodes at its place. Test:
  `testAMountsStatusesAreItsOwnNotTheOwnersNodesAtItsPlace`.
- **C3.** A replaced handle reports nothing of the mount that replaced it. Test: `testAReplacedHandleReportsNothingOfTheNewMount`.
- **C4.** `ContributionLease` is used: each open preview result holds its format's entry, so the format's feature
  does not finish unloading before the result is closed. A lease or an observation let go of is released or
  cancelled. Test: `testAnObservationLetGoOfIsCancelledAndALeaseLetGoOfIsReleased`.
- **C5.** A registry that stops following its collection leaves no observer; mobile's `PreviewFormatsFeature` stops
  its registry when it unloads, so a reload leaves no observer behind. Test: `testAStoppedRegistryLeavesNoObserverBehind`.
- **C6.** An optional need waits for a provider the tree names at most `optionalWait` (2 seconds) and not at all for
  one that failed or is stuck; it then loads without, and reloads when the provider offers its value. Test:
  `testAnOptionalNeedStopsWaitingAfterItsBoundAndTakesTheProviderWhenItComes`.

### Saved data (D)

- **D1.** RelayBar's `validate()` checks the preview owners' values (a limit above zero; a known kind, other than
  images, within its base limit) and keeps every other owner's settings as written. Test:
  `testSettingsOfAnyOwnerLoadAndAreKept`.
- **D2.** `PluginSettings` decodes a value once and keeps it until the settings change. Test:
  `testAPluginsSettingsAreDecodedOnceUntilTheyChange`.
- **D3, going back to build 44.** Recorded, no code: after a newer build has run, build 44 shows every RelayBar
  preview limit as its default, and build 44's mobile app drops pinned places, websites, certificates and prompts at
  its next save. Going forward is tested (`RelayBar40DataTests`, mobile saved-file tests). The same note is in
  `build-and-release.md` under "Going back to an earlier build".

### Scope gaps (E)

- **E1.** The four root `Provide` nodes are gone: profiles, trust, the key provider and scene demand are plain
  values of `MobileComposition`, which features take as constants.
- **E2.** RelayBar's `Metadata` key is gone: playback and the details read the plain metadata reader from
  `MetadataSources`, and playback stops when that reader leaves.
- **E3.** `PluginSettingsDocument` carries real plugins: mobile's preferences conform and Pinned Places reads its
  settings through `preferences.settings(PinnedPlacesSettings.self, scope:)`; RelayBar's reader preference document
  conforms. `requires` stays on the descriptor, and the kernel mounts a plugin's nodes only while every plugin it
  requires is on, but no real plugin sets it: none needs another to run. Reconnect on Wake, Website Labels, Paper
  Appearance, Prompt Search, Comments, More Image Formats, Notebook Preview, Table Preview, Pinned Places, Pinned
  Websites, File Search, Delete with Undo, Log Follow, Localhost Compatibility, The Host’s Network, Data Saver and
  HTML Scripts each read only what the kernel offers them, and each works with every other one off.
- **E4** is B2.

### One set of extension points (F)

- One duplicate rule (B1); one file action type; `SearchPlace` and the `places:` field are gone, sources are placed
  by realm; kind additions come from the catalog and the tree's placements (A2, M5); `LibraryStore` follows the
  runtime's graph, not `previews.settings.$plugins`. Left for later as ruled: RelayBar `PreviewFormats`,
  `PlaybackFormats` and `RenderedFormats`, mobile `PreviewFormats`, `CommentStores`, `MetadataSources`, and each
  app's `MoreImageFormats` signal.

### Tests (G)

- `PDFReadingTests.testMarkingMatchesTakesASmallBoundedSliceOfTheMainActorAtATime` ran 100 times off screen, each
  run alone: 100 passed, 0 failed.

### Merge review (M)

- **M1, file actions not yet one system.** Recorded, not reshaped, as ruled: `show(_:page:)` takes a mobile page id;
  removal confirms two ways (the host's `remove(_:commit:)` with its undo, an action's `confirmation`); `target` is
  nil for a `.selection` scope. Written in `composition.md`.
- **M2, identity check.** Found: `LibrarySearchAccess.bytes(of:limit:)` validated, then opened, and checked only the
  size against the limit. Changed: every read opens the file, validates it, then checks the open file is the entry
  its path names (device and inode), regular, of exactly the listed size. Document and companion text, which read
  separately, now go through the same read. Test: `testAFileSwappedForAnotherAfterItIsOpenedIsNotRead` swaps the file
  for one of the same size and date between open and check, and shows the swapped file passes `validate()`, so only
  the identity check refuses it.
- **M3, weakened tests.** Restored: the distinct-instance and `isActive` checks in `PromptSearchTests` and the
  independently computed companion text in `ContractAdapterTests`.
- **M4** is D1.
- **M5, More Image Formats' second list.** (Corrected in the second round, R6.) Changed: the extensions are written once, in `KindAddition.moreImages`;
  each app's catalog carries it, and rows, tiles, icons, routes, a saved file's format, Settings > Previews, file
  grouping and the host helper read it through the catalog. `PreviewFileTypes.additionalImages` and
  `images(extended:)` are gone. `extensions(addedBy:)` throws for an unknown switch, failing the node with the
  reason. Tests: `testAnAdditionsExtensionsComeFromTheOneAdditionAndAnUnknownSwitchFails`,
  `everyImageListReadsMoreImageFormatsFromItsOneAddition` (mobile),
  `testTheHelperSettingsAndGroupingReadTheOneAddition` and
  `testThePreviewDescriptorReadsMoreImageFormatsFromItsOneAddition` (RelayBar); both golden tests unchanged.
- **M6, Prompt Search.** What each app's search on a host reads today: RelayBar's host place reads names and, through
  Prompt Search in the remote realm, each image's companion text from the host (`ReaderPromptSearch.swift`
  `hostText`, the helper's `companionText`); documents and PDFs on a host are found by name only
  (`DocumentTextSource.swift` `reads`, `!isOnHost`). Mobile's File Search reads names and the text of documents up to
  2 MiB within its budget (`FileSearch.swift` `indexBodies`) and no companion text. What a person can do with prompts:
  on RelayBar, type words in library search and find images by companion text and PNG text chunks (on a host, by
  companions); on mobile, open an image and later type `prompt:` with words in Go to to list opened images whose
  prompt has them (`Registries.swift` `PromptSearchFeature`), and see the prompt in the image's details. Built: one
  reader of prompt text, `PromptText` in ReaderCore, used by RelayBar's source (on this Mac and on a host) and by the
  mobile reader for the `prompt:` places. Noticeable on mobile: `prompt:` now matches all of that text, as RelayBar's
  search does (companions' text and every PNG text chunk, node graphs included), where it matched the parsed prompt
  line only; images whose prompt sits only in a ComfyUI graph are now found. Test: `PromptText` in
  `CatalogAndContributionTests`, the `prompt:` check in `MobileTests`, RelayBar's `PromptSearchTests`. **Not built:
  mobile's File Search consuming `ReaderKeys.SearchTextSources`.** Mobile searches nothing the RelayBar host search
  reads (RelayBar reads companion text of a host's images; mobile's search reads none), so consuming the key means
  File Search reading every image's companions over the connection while it walks a place. That changes what the
  index reads over SSH, how its byte and document limits and the "Text index limit reached" count are counted, what
  Data Saver defers, and the saved index, whose text is keyed by one file's stamp where an image's text needs the
  image's and its companions'. Those are choices for the owner, recorded in the parity ledger as "Different on
  purpose" with this question.
- **M7, row tap.** The tap runs the action declared for it (`RowTap.action`, Open) when visible, whatever else is on
  the row. Test: `aRowTapOpensTheFileWhateverRowActionAHostPluginGives` mounts a second row action from a host
  plugin.
- **M8, memory held for a query.** Found: every source's reads used the search's 32 MiB scratch regions. Changed:
  documents and PDFs are read into bytes they own, freed when dropped, as at `8e6d4d5`; only Prompt Search's PNGs are
  lent a region (`lentBytes`). Bound, in the comment on `ScratchRegions`: one region per batch worker reading PNGs at
  the same moment, each touched only as far as the largest PNG it read, at most 32 MiB; build 44 held one 32 MiB
  buffer per batch worker for the search, touched the same way. Test: `testASearchMapsOneScratchRegionPerWorkerAndOnlyForPNGs`
  (five PNGs through one worker map one region; documents and PDFs map none).
- **M9, bytes handed to PDFKit.** A PDF's bytes are now its own (`bytes(of:limit:)` allocates them and frees them
  when the `Data` is dropped), so no `PDFDocument` reads a scratch region. Prompt Search's lent bytes are parsed by
  `PNGTextReader`, which copies the chunks out as strings, and dropped before its read returns. Test:
  `testAPDFDocumentKeepsItsBytesWhileAScratchRegionIsReused` reads a PDF, keeps its document, reuses one region nine
  times, and finds the document's text unchanged.

### Not traced by the merge review

- `ReaderComposition` init: the reader's choices (`pluginChoices`) are a tree input only, beside the public
  `plugins:` input and its catalog; `runs`, `activeAdditions` and `offersComments` read the runtime.
- `ReaderWindow`: makes `ReaderComposition(runtime:at:plugins:…preferences:)` with both sides' inputs; Settings'
  changes reach it through `ReaderPreferences.composition` while it is open (A4).
- `RelayBarComposition`: Paper Appearance is prepared from the saved document (`peek()`) before the first window, and
  the tree is the only reader of the choices besides the composer (B2).
- `ReaderMediaFeatures`: metadata comes from `MetadataSources` contributions in declared order (E2, A1); `isImage`
  from the kind.
- `LibraryStore`: additions from the runtime's placements, following its graph (A2).
- Mobile menu order at `8e6d4d5`: the file menu read `[Follow log, Pin, Delete…, Open]` (the registries' registration
  order then); the test above pins it.

### What a person could notice

- Mobile `prompt:` matches an opened image by all its prompt text, as RelayBar's search reads it (M6).
- The Comments menu items show while the comments feature loads or has failed, as in build 44 (A3).
- HEIC, WebP and GIF list as images at once (A2); Settings > Previews shows its own errors again (A4).
- A plugin whose entry another plugin's already takes shows that reason on the Plugins screen instead of Running (B1).
- Nothing else: no picture, label, shortcut or message differs from `8e6d4d5`.

### Checks run

On 2026-12-09, at the last code commit of this section:

- `./scripts/test.sh all` with warnings as errors: exit 0. Shared: Composition 157 (2 skipped), ReaderCore 9,
  DocumentReview 51, MarkdownRendering 59 (2 skipped), Swift Testing 48; RelayBar: ReaderKit 507 (17 skipped, and the
  one expected failure, the test-only plugin's viewer not shown by the stage), the RelayBar target 434 (38 skipped);
  mobile 130 in 3 suites with 1 known issue (the same stage step); the transport and web view checks all PASS.
- The run before it failed in mobile `contributionsFollowTheirHostRealm`: `PromptText` joined a PNG's text chunks in
  dictionary order, which differs between runs (RelayBar's code at `8e6d4d5` did the same). They are now joined in
  key order; the mobile suite then passed 5 runs of 5 and the full run above. Earlier, one mobile run in 19 recorded
  an extra issue that 18 later runs did not repeat and whose output was not kept; its cause is not known.
- `./scripts/test.sh parity`: 62 rows, 0 to fix; 2 definitions, 36/36 fixture cases.
- Both golden tests pass, and `git diff 8e6d4d5 -- '*/Tests/Golden'` is empty.
- RelayBar Release (`-configuration Release -destination generic/platform=macOS CODE_SIGNING_ALLOWED=NO`) and the
  mobile app for the iOS Simulator SDK: both `BUILD SUCCEEDED`.
- `git diff --check`: clean. No new or changed test opens a panel, sheet, alert or window, opens a URL or activates an
  app.

Unproven: the installed app, the interface check, a device or simulator on screen, a live SSH host, and any real
click, key or window, including a person's view of the Comments menu, Settings > Previews errors, the website
browser's waiting text, a PDF's first draw and mobile's `prompt:` results.

## Items 1 and 2: second round of review fixes

Branch `fix/kernel-review-2`, from `fix/kernel-review` at `cc08501`. The second review (R1 to R12) read the code and
ran nothing; each finding is listed with what was found, what changed and the test that holds it. Commits: `3186946`
(R1), `01b8dea` and `7acb2fc` (R7), `fb48502` (R5), `c991e5f` (R10), `cdec0cd` (R2, R3, R4, R6, R9), `78b16c6`
(R4), `c79c770` (R3), `bec83cf` (R2, R6, R11), `1e21051` (R8), and the record and system specs after them.

### What a plugin declares, one catalog per place (R2, R3, R6)

- **R2, HEIC, WebP and GIF listed as files on mobile until More Image Formats loaded; folder titles ignored Data
  Saver until its node loaded.** Changed: a plugin node carries what it declares (`FeatureNode.plugin(_:enabled:
  declares:)`: its kinds, kind additions, rendered extensions, comments, pages, saving data, reaching other
  machines, pinning, indexing). The runtime publishes the placements of the tree it plans, so each place's
  declarations (`runtime.declarations(in:)`) are known the moment the tree is set, before any feature loads. A
  feature reads them with `@Declared` and is reloaded only when they change. Mobile screens ask one `PlaceCatalog`
  per host (kinds, saves data, can pin), RelayBar's reader asks `declarations(remote:)` and `placeKinds(remote:)`;
  folder, Recent, iPad, search results and the library read the same catalog, so the first paint is right. Tests:
  `testWhatAPluginDeclaresIsKnownWhenTheTreeIsSetBeforeAnyNodeLoads`,
  `testAFeatureReadsItsPlacesDeclarationsWithoutWaitingAndReloadsOnlyWhenTheyChange` (kernel),
  `testAdditionsAreKnownBeforeAnythingLoadsAndHoldWhileTheTreeLoads` (RelayBar), `aHostsListsAreRightFromTheFirstPaint`
  (mobile: the catalog every list reads, with the row and tile functions, answers right while nothing of the host
  has loaded, follows a switch at once, and never changes its answer as the host's nodes load).
- **R3, "is plugin X on" under other names.** Changed: `runtime.runs`, `runtime.mounts`, `MountedPlugins`, the
  `placements(hosts:choices:)` fallback and the hand-kept `pluginPages` map are gone. Each plugin declares its own
  pages (`MobileDeclarations.Pages`), and the missing-plugin notice names the plugin from the place's declarations
  (`missing`). `ServiceBrowser` and `SettingsScreen` ask which plugin declares `ReachesOtherMachines` instead of
  naming The Host's Network. The Plugins screens' `changes(switching:)` lists a feature that reads a declaration of
  the plugin in its realm as one the switch reloads (`FeatureGraph.dependents(…declares:)`), so the screen names the
  same features as before. The new scan (`PluginNameScan` in `CompositionFixtures`) looks for every plugin's id, its
  former ids and the constants that hold it, in each app's sources and the shared ones; each allowed place is a file
  and a declaration (plus the string, for a literal) with its reason; no file is allowed whole. Tests:
  `PluginNameScanTests` (RelayBar), `outsideItsOwnDeclarationsTheListAndThePluginsScreensNoMobileCodeNamesAPlugin`
  and `theNameScanFindsEachWayAPluginIsNamed` (mobile), `SharedPluginNameScanTests`. Each also fails on an allowance
  that no longer matches anything. The earlier choice-read scans (`PluginChoiceReadsTests`) stay, with mobile's
  `Stores.swift` now allowed by declaration, not whole.
- **The scan's list of reads that can only go at a later step is empty in all three scans.** No read had to wait
  for the viewer stage or comments as a page tool.
- **R6, `images(extended:)` read the static catalog.** Changed: it is gone in both apps. Settings > Previews, the
  host helper's script, rows, tiles, routes and each place's image format read the catalog of the plugins the app
  mounts, through the place's declarations; `AssetCompanionNames.isMedia(_:media:)` takes the place's media set. The
  static image row of `ReaderComposition.descriptors` keeps every built-in image extension, as the golden records.
  Tests: `testAKindAdditionFromAnyMountedPluginReachesEachPlacesImageFormat` (RelayBar, a test plugin's `.smpx`),
  the host helper test with a test plugin's `smpy`, `aMountedPluginsKindAdditionReachesRowsAndFormats` (mobile).

### Kernel and data (R4, R5, R8, R10)

- **R4, a nearer realm's entry hid an outer one silently.** Listed: no production case. In neither app does a
  host's entry share an id with an entry of an enclosing place, with every plugin on (RelayBar's own sources add
  none). Changed: an entry hides the outer entry with its id only when it says so (`replacesOuter`) and the outer
  allows it (`replaceableBy` its plugin, or the same plugin); any other clash fails the nearer feature with its
  reason, shown on the Plugins screen, as within a realm. Tests: `testAHostPluginsEntryWithTheAppsIDFailsInsteadOfHidingIt`,
  `testAnEntryReplacesTheEnclosingOneOnlyWhereItSaysSoAndMay` (kernel), `aHostPluginsOpenFailsAndTheHostKeepsTheAppsOpen`
  (a host plugin's row action `open`: it fails, the row tap still opens the file) and
  `theAppsTreeWithEveryPluginOnRefusesNoEntry` (mobile), `testTheReadersTreeWithAHostRefusesNoEntry` (RelayBar).
- **R5, a PNG over 32 MiB was copied into a heap buffer.** Changed: it is read mapped (`mappedIfSafe`), as at
  `8e6d4d5`, after the same identity check. Test: `testAPNGOverThirtyTwoMebibytesIsMappedNotCopied`.
- **R8, `requires`.** No real plugin depends on another today, so none declares it; the mechanism stays covered by
  the kernel's tests. Per plugin, RelayBar: Recovery, Website Labels, Paper Appearance, More Image Formats, Notebook
  Preview, Table Preview, Prompt Search and Comments each read only the app's and the reader's own services. Mobile:
  Notebook Preview, Table Preview, HTML Scripts, Pinned Websites, More Image Formats, Pinned Places, Prompt Search,
  Log Follow, Localhost Compatibility, The Host's Network, Website Labels, Data Saver, Delete with Undo and Paper
  Appearance likewise. File Search reads what Pinned Places and Data Saver declare and works without either (it
  searches the host's home and current places, and indexes without deferring). Tests: `testNoPluginNeedsWhatOnlyAnotherPluginGives`
  (RelayBar) and `noMobilePluginNeedsWhatOnlyAnotherPluginGives`: each plugin in turn is switched off and every
  other plugin's nodes stay running.
- **R10, optional needs and time.** Reproduced at `cc08501` under eight busy processes: 20 of 50 mobile runs failed.
  `breadthFirstResumeAndDeferredSearch` 16 and `listingYieldsToForegroundPage` 14 (each test's own wall-clock
  deadline), `webKitAssetCallbacksAndStop` 2 (the same), `ReviewWriteTests` once (`-1001`, the test's 6 s request
  timeout), `FileSearchPerformanceTests` once (a timing budget, left as it is), and
  `switchingDataSaverChangesWhatItsPageNames` 2: the optional wait for Data Saver expired, so `files` loaded without
  it and reloaded when it came, and the switch named only `files` and `thumbnail-budget`. That last one is the
  review's case. Changed: no production feature has an optional need any more: what a feature took from another
  plugin's node it now reads from the place's declarations, known before anything loads, so a late node never
  reloads what a person is looking at. The kernel's wait goes through `FeatureRuntime.sleep`, which its tests
  replace (`ManualWait`). The tests above wait on their condition under `.timeLimit(.minutes(1))`; their own
  deadlines are gone. Hang guards of 10 to 15 s elsewhere, and the 5 s XCTest guard in `ReaderFindTests`, never
  tripped in the 50 runs and stay.

### Errors and the merge (R9, R11, R12)

- **R9, `reader/host` failures.** At `8e6d4d5` the reader reported every failure under its place, its host nodes
  included, through its error handler; after the merge the app's message did. Restored: the reader reports the app's
  own nodes below its place too, with the same words (`id: reason`), once. Test:
  `testAFailureOfTheAppsNodeBelowTheReadersPlaceIsShownByTheReaderOnce`.
- **R11, a Settings switch whose load fails.** What `8e6d4d5` does differs from the ruling's premise: a store or tree
  error is thrown to Settings and shown there (still so, tested in `ReaderHostTests`); a feature that fails as it
  loads after the switch is reported once by the reader's error handler, not by Settings, at `8e6d4d5` and now.
  Nothing reaches both. Kept as at `8e6d4d5`. Test: `testAFeatureThatFailsAfterASwitchIsShownOnceByTheReader`
  (switching Markdown on against a test feature that holds its extension: one error, from the reader).
- **R12, two merge resolutions read in full.** `ReaderComposition` init, against `8e6d4d5`: mount, plugins and
  their catalog, file, library and media features, the preference document (was `ReaderSettings`), transfers and
  their progress, the link or connector, the fixed session, extra features, the remote access port and its client,
  the player, the document owner, attaching the features, the link's runtime and catalog, the library's catalog, the
  late-start guard, the withdraw handler, republishing the runtime's, preferences', link's, transfers' and files'
  changes, and following the comments feature: each is in the init now. `8e6d4d5`'s `report(_:)` (every failure
  under the reader's place, once, not while closing) is now `failureReports` plus `hostFailureReports` (R9). Against
  `feat/plugin-kernel` (`b00b476`): the plugin choices publisher, the preference document observer and
  `failureReports` are kept; added since are `hostFailureReports`, `changingDirectly` (A4) and the declarations
  (R2). `ReaderMediaFeatures`, against both: thumbnails, originals, the operations and invalidation are as they
  were; the `Metadata` offer and `HelperMetadata` became `MetadataSources` entries (helper order 0, plain 1, A1, E2);
  the details pick the first active reader that reads the kind; the player reads the plain reader when it prepares a
  video, stops the video on show when that reader goes and prepares none until it returns, which is what
  `@Need(Metadata)` did by reloading. Test: `testMetadataAndPlaybackWithdrawalLeavesImageRenderingActive`. Nothing
  was dropped.

### Recorded, no change

- **R1.** Mobile's prompt index keeps the parsed prompt first, as build 44 stored it, then the wider text, so a long
  companion or a large ComfyUI graph cannot push it out. Tests: `anImageWithALongCompanionAndALargeGraphIsStillFoundByItsParsedPrompt`,
  `anImageWithoutAParsedPromptKeepsItsWiderTextAndOneWithNeitherNothing`. The wider matching stays, recorded in the
  parity row.
- **R7.** The parity row "Finding images by prompt text" is `To fix`, owed by this task: mobile's File Search is to
  read through `ReaderKeys.SearchTextSources`. Not built here, as ruled.
- RelayBar's library search joins a PNG's text chunks in key order; before, the order varied per run. A query that
  spans two chunks, or text cut at the budget, can now give a different answer, the same each time.

### Corrections to the section above

- **B2** said both apps ask `runtime.runs` or `runtime.mounts`, with `MountedPlugins` for screens. Those asked
  whether a plugin was placed under other names (R3); they are gone, and screens ask the place's declarations.
- **M5** said `images(extended:)` was gone. It was not: it read the static catalog in both apps (R6). It is gone
  now.
- **A2** said `LibraryStore` reads the additions from `runtime.runs`; it reads the place's declarations.
- **A3** said `offersComments` follows `runtime.mounts`; it follows whether a plugin placed on this Mac declares
  comments, which is the same moment.

### What a person could notice

- On mobile, HEIC, WebP and GIF list as images, and a folder's title follows Data Saver, from the first paint.
- A host plugin whose entry would hide one of the app's shows its reason on the Plugins screen (no plugin does
  today).
- A failure of RelayBar's host node below the reader shows in the reader again, as in build 44.
- Nothing else: no picture, label, shortcut, menu item, order or message differs from `8e6d4d5`.

### Checks run

On 2026-12-09, at `7acb2fc` (the last code commit but the choice scan's narrowing, whose two tests then passed on
their own):

- `./scripts/test.sh all` with warnings as errors: exit 0. Shared: Composition 162 (2 skipped), ReaderCore 9,
  DocumentReview 51, MarkdownRendering 59 (2 skipped), Swift Testing 48; RelayBar: ReaderKit 512 (17 skipped, and
  the one expected failure, the test-only plugin's viewer not shown by the stage), the RelayBar target 436 (38
  skipped); mobile 139 in 3 suites with 1 known issue (the same stage step); the transport tests and the web view
  checks all PASS.
- `./scripts/test.sh parity`: 62 rows, 0 to fix, 1 owed by an active task (prompt text, this task); 2 definitions,
  36/36 fixture cases.
- Both golden tests pass, and `git diff 8e6d4d5 -- '*/Tests/Golden'` is empty.
- RelayBar Release (`-configuration Release -destination generic/platform=macOS CODE_SIGNING_ALLOWED=NO`) and the
  mobile app for the iOS Simulator SDK: both `BUILD SUCCEEDED`.
- `git diff --check`: clean. No new or changed test opens a panel, sheet, alert or window, opens a URL or activates an
  app; the R10 load runs were off screen.

Unproven: the installed app, the interface check, a device or simulator on screen, a live SSH host, and any real
click, key or window, including a person's view of mobile's first paint of a host's folder, Recent list and iPad
columns, a host plugin's refused entry on the Plugins screen, and the reader's message for a failed host node.

## Items 1 and 2: third round of review fixes

Branch `fix/kernel-review-3`, from `fix/kernel-review-2` at `d41050c`. The third review (K1 to K10) read the code and
ran nothing; each finding is listed with what was found, what changed and the test that holds it. Commits: `d0abfeb`
(K10), `25dea13` (K5), `9057c38` (K9), `11db20d` (K1 report), `47b39e4` (K2), `8f12231` (K1(a), K3, K6 and K7 on
mobile), `47fa4b2` (K6 on the Mac), `257d333` (K4), `b591ecb` (K8), and this record with the system specs.

### Where a premise was not quite so

- **K6 on the Mac.** `PhotoFormat`'s members that read the built-in catalog (`definition`, `facts`, `viewer`,
  `init?(pathExtension:)`, `browsing`) had no production caller at `8e6d4d5` or before this change; only tests used
  them. Every row, chip, word, icon and viewer a person sees on the Mac already came from the file's `facts`, made by
  the catalog of the mounted plugins. They are now test-only. The Details pane's Type row and a folder row's spoken
  name use `PhotoFormat`'s name, which is "File" for every kind outside its closed list, Notebook and Table included,
  as at `8e6d4d5`; a new plugin's kind shows the same, and that stays, since no visible change was ruled.
- **K8, rows before the reader's tree.** See K8 below: the first value is as the review feared, but no row can be
  drawn from it.

### What a plugin does, and what the Plugins screens say (K1, K3)

- **K1(a), a failed node and the effects that need no loading.** Found: a plugin's declarations count while it is
  placed and on, whatever its nodes do; at `8e6d4d5` Data Saver also held transfers back, titles and the index while
  its node had failed, and the pinned list came from saved preferences. Changed: nothing about Data Saver; the
  mobile pinned list and Pin/Unpin read `Preferences.places(for:)` (Pinned Places' saved data, as at `8e6d4d5`),
  shown only where a plugin declares `PinsPlaces`; the node no longer gives the list. Tests:
  `pinnedPlacesAreRightOnTheFirstPaint` (mobile: right while nothing of the host has loaded).
- **K1(b), the report.** Changed: `PluginComposer.report(of:)` (`CompositionUI/PluginReport.swift`) gives, per
  plugin, each place it is placed (realm, on, mounted), what it declares in force there
  (`PlaceDeclarations.inEffect(of:)`, the same values behaviour reads) and each node's state, word, reason and
  Retry, with each offer and its number of readers, all from the runtime's placements and graph. The Mac window's
  status line and the mobile list's row add "Still in effect: …" to a failed or stuck node's reason
  (`troubleMessage`, `stillInEffect`). Tests: `testAFailedNodeIsReportedBesideWhatItsPluginStillHasInEffect`,
  `testARunningPluginIsReportedInEffectWithoutAFailure` (kernel), `testAPluginWhoseNodeFailedIsReportedWithWhatItStillDoes`
  (RelayBar: a test plugin declaring comments, whose node fails, with Comments off: reported failed with Retry and
  "Still in effect: Offers comments", and the reader offers comments from its declaration),
  `aPluginWhoseNodeFailedIsReportedWithWhatItStillDoes` (mobile: a test plugin declaring Saves data, whose node
  fails, with Data Saver off: reported failed with "Still in effect: Saves data", and the host saves data and fetches
  no thumbnails on a costly network).
- **K3, flags for one plugin.** Changed: `SavesData`, `PinsPlaces`, `PinsWebsites`, `IndexesFiles`,
  `ReachesOtherMachines` and `Pages` are documented as capabilities any plugin may declare and describe their
  values in words. Each mobile plugin is a `MobilePlugin` in its own file (`TransferPolicy.swift`, `Registries.swift`,
  `ServiceAddress.swift`, `ServiceLabels.swift`, `ServiceApproval.swift`, `FileSearch.swift`, `FilePlugins.swift`,
  `HTMLPreview.swift`, `CompositionTree.swift` for the reader extensions' plugins) with its descriptor, declarations,
  nodes and fallback; the tree only lists where each goes, in the same order, and mounts `addedPlugins` (tests).
  `composition.md` now says no such key is added for one plugin. Test: `aCapabilityDeclaredByAnyPluginIsReadFromThatPlugin`
  (mobile: with the app's own six plugins off, a test-only plugin declaring the capabilities gets transfers held
  back, pinning, pinned websites, the index, other machines and the log page, and the report names it as the plugin
  in effect for each). On the Mac the reader's keys (`Comments`, `Kinds`, `KindAdditions`, `Rendered`) were already
  read from any plugin; the RelayBar report test declares `Comments` from a test plugin.

### What the Plugins screens list (K2)

- **K2, an offer nothing reads.** Found: the Mac's More Image Formats node offered `MoreImageFormats`, which nothing
  read; the new test found one more, the app-wide Paper Appearance node's `PaperSurface`, which nothing reads in
  either app (mobile reads it in a host's realm, from the host's node). Changed: More Image Formats' node only checks
  that the catalog holds the addition its plugin declares (as on mobile) and the key is gone; the app-wide Paper
  Appearance node is `PaperPaletteFeature`, which applies the palette and offers nothing; the host node still offers
  `PaperSurface`. The map now shows `remote/preview.more-images` running rather than waiting for `MediaSource`.
  Tests: `testEveryOfferAPluginIsListedWithHasAReader` (RelayBar, every plugin on, the reader mounted with its
  host's realm) and `everyOfferAPluginIsListedWithHasAReader` (mobile), both through `OfferReaders` in
  `CompositionFixtures`, which also proves it catches the former `MoreImageFormats` offer.

### The plugin-name scan (K4)

- Found: holders matched by a fixed list of type names, static constants skipped, extents guessed from indentation,
  `Preferences` allowed whole, Swift files only. Changed (`PluginNameScan`, `SwiftOutline` in `CompositionFixtures`):
  ids, former ids and titles come from each app's real list (`RelayPlugins.all`, `MobileComposition.plugins`, the
  shared descriptors); a `PluginDescriptor(` anywhere is a hit; constants holding a plugin are found by following
  values until nothing new is found, any type, static or not, by name, `Type.member`, bare or through `Self` inside
  their type (a parameter of the same name excepted); a value only read from a plugin (`plugin.id`, a method's
  answer, a function's answer) is not followed, unless it is a value's own `id:`; allowances are `File:Type.member`,
  with extents found by brackets; property lists and text resources are read (the mobile `Info.plist`, RelayBar's
  packaging `Info.plist`); the shared sources are scanned again with each app's names. `PluginChoiceReadsTests` in
  both apps use the same places, and mobile allows `Preferences.hostPlugins`, `.enabled`, `.set`, `.forget`,
  `.CodingKeys`, `.init` one by one. Self-tests, each a sample source string: `aDescriptorHeldInAnyTypeIsFoundWhereverItIsUsed`
  (`enum X { static let p = PluginDescriptor(…) }` used as `X.p` and `X . p`, held in a struct and a tuple),
  `aListOfSiblingPluginsIsFoundWhereverItIsUsed`, `indentationDoesNotMoveAHitIntoAnAllowedDeclaration`,
  `aComputedPropertyOfAnAllowedTypeIsItsOwnPlace`, `aChoiceReadInANewPropertyOfTheDocumentIsReported`,
  `anIdInAPropertyListIsFound`, `theNameScanFindsEachWayAPluginIsNamed`. The scan found the K6 reads below.
  Not followed: a constant held as an instance property and reached through an instance (`self.x`, `value.x`).

### Search memory, tests, parity (K5, K9, K10)

- **K5, a large PNG mapped on a share.** Changed: a PNG over 32 MiB is mapped only on a local, fixed volume (`statfs`
  says `MNT_LOCAL` and not `MNT_REMOVABLE`, as `mappedIfSafe` decided); elsewhere it is read into memory of its own.
  The identity check after reading stays. Tests: `testAPNGOverThirtyTwoMebibytesOnAShareIsReadNotMapped`,
  `testOnlyALocalFixedVolumeIsMapped`.
- **K9, a 30 ms pause.** Changed: the index counts the listings waiting for foreground traffic (`yielding`), and the
  test holds its page until that count is above zero. Test: `listingYieldsToForegroundPage`.
- **K10, an owed row matched loosely.** Changed: a row is owed only when its direction links a spec file that exists
  directly in `docs/task-specs/`. Test: `test_only_a_linked_active_task_spec_makes_a_row_owed`.

### The catalog of the mounted plugins (K6, K7)

- **K6.** Found: mobile `ReadDocument`'s kind, `Format`'s title, viewer, offline limit and descriptor, Log Follow's
  test and the saved-document path read the built-in catalog. Changed: each takes the catalog of the mounted reader
  plugins (`kinds`); an asset's image limit is the image viewer's own. The catalogs of the built-in extensions alone
  moved into each app's tests (`BuiltInCatalog.swift`). Tests: `aFormatReadsTheCatalogOfTheMountedPlugins` (mobile:
  a test-only plugin's text extension opens as text with the mounted catalog's facts, and Log Follow follows it),
  the extended `testAFileOfATestOnlyPluginsKindIsListedAsThatKind` (RelayBar); both fail on production code that
  builds or reads a catalog of the built-in extensions alone.
- **K7, thumbnails before Data Saver loads.** Changed: a host's thumbnail limit is read from `SavesData` and the
  network from the first paint (`TransferPolicy.thumbnailLimit(savesData:costly:)`); the node's value, once loaded,
  is the same. A small improvement a person could notice, recorded in `mobile-app.md`. Test:
  `theThumbnailLimitFollowsDataSaverFromTheFirstPaint`.

### Facts established (K8)

- **Rows before the reader's tree, on the Mac.** `activeAdditionChanges` reads RelayBar's runtime placements; while
  RelayBar's own plugins are placed and the reader's are not, its first value has no More Image Formats although the
  plugin is on. No row is drawn from it: a folder is listed only after the reader starts, and starting places its
  tree first, so a GIF is never shown as another file. Test: `testAMoreImageFormatsFileIsNeverListedAsAnotherFileBeforeTheReaderIsPlaced`.
- **Row icons on mobile.** For every extension in the golden record, with every addition and with none,
  `facts.listGlyph` is the icon the old `FileKind.glyph` gave (at `8e6d4d5` a row drew `listGlyph` once the host's
  reader loaded and `FileKind.glyph` before). Test: `theRowIconIsTheOldGlyphForEveryRecordedExtension`.

### What a person could notice

- On mobile, on a costly network with Data Saver on, a folder no longer starts thumbnail fetches before Data Saver's
  node has loaded (K7).
- On both Plugins screens, a failed or stuck node's reason is followed by "Still in effect: …" when its plugin still
  declares something (K1(b)).
- On the Mac's map, `preview.more-images` (on a host) runs instead of waiting, and offers nothing; the app-wide
  `paper-appearance` node offers nothing (K2).

### Checks run

- `./scripts/test.sh all`, exit 0, no unexpected failures: CompositionTests 164 (2 skipped), DocumentReviewTests 51,
  MarkdownRenderingTests 59 (2 skipped), ReaderCoreTests 9, RelayBar's ReaderKitTests 515 (17 skipped) and
  RelayBarTests 438 (38 skipped), the mobile package's 152 and 48 Swift tests and 6 XCTest cases. Each app has
  exactly one expected failure, the test-only plugin's own viewer (`TestPluginMountTests`, stage step 2). Both golden
  records are unchanged from `8e6d4d5` and their tests passed; the saved-data tests (build 44's files) passed.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 fixture cases, 62 rows, 0 to fix.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator SDK: both succeeded.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed and no live host was used. The "Still in effect"
line on either Plugins screen, the map's changed edges and the mobile thumbnails on a costly network are proven by
tests only, not seen on screen.

## Item 3: one Plugins screen

Branch `feat/one-plugins-screen`, from `fix/kernel-review-2` at `d41050c`.

### What was there

Before this item there were four screen files: the Mac window `PluginComposerView.swift` (222 lines), and mobile's `MobilePluginsList.swift` (190), `MobilePluginsWorkspace.swift` (143) and `MobilePluginDetail.swift` (130). Both apps also kept a hand-written list of plugins passed to the composer (`plugins:`). The table lists every element and behaviour of each screen. Line numbers are those files at `d41050c`: `CV` is `PluginComposerView.swift`, `ML` `MobilePluginsList.swift`, `MW` `MobilePluginsWorkspace.swift` and `MD` `MobilePluginDetail.swift`. A tick means the one screen has the element in every app that has that surface, as of this item.

| Element or behaviour | Mac window | iPhone | iPad | One screen |
| --- | --- | --- | --- | --- |
| Heading "Plugins" with each app's sentence | CV 44–49 | ML 36–41 | ML 36–41 | ✓ `PluginsList`, words per layout, unchanged |
| Row: symbol, title, summary, switch | CV 73–112 | ML 70–117 | ML 70–117 (summary only on the iPhone, ML 106–108) | ✓ the same per layout |
| Status line per row ("Running on host", "Off for host only", "Failed · reason") | – | ML 119–132 | ML 119–132 | ✓ all three; Mac gains it |
| Mark and Retry on a row whose feature failed | CV 98–110 (reason only, "Failed: reason") | – | – | ✓ all three; wording now "Failed · reason" (one status line for both) |
| Groups under section titles | – | ML 46–58 | ML 46–58 | ✓ all three, from each descriptor's `group`; Mac gains them |
| Storage error at the top | CV 60–63 | ML 43–45 | ML 43–45 | ✓ with the failed mark |
| Show on Map (tap on icon, title, summary; accessibility action) | CV 117–130 | – (stack opens the page) | MW 25–30 | ✓ window and columns |
| Row opens the plugin's page | – | ML 83–88 | via inspector | ✓ stack; beside a map when the plugin has no feature on it |
| Selected plugin's row highlighted | – | – | ML 74, 95–97 | ✓ window and columns; Mac gains it |
| Combined accessibility label (title, On/Off, source, summary, status) | CV 116 (title only) | ML 89 | ML 89 | ✓ all three |
| Switch reverts and shows a message when storing fails | CV 93–97 | ML 135–162 | ML 135–162 | ✓ `PluginSwitch`, system Toggle in the window |
| Map scrolling both ways, scroll to selection | CV 159–189 | – | MW 125–141 | ✓ |
| Tap beside the features clears the selection | CV 173 | – | – | ✓ iPad gains it |
| Legend: five states | CV 191–198 | – | MW 90–95 | ✓ |
| Legend: "Plugin" | – | – | MW 92–95 | ✓ Mac gains it |
| Host filter ("All hosts", each host) | – (no hosts) | – | MW 35–40, 97–110 | ✓ where the app keeps a choice per host |
| Inspector: id, phase, reason, Retry, needs, offers, consumers, also unloads | CV 202–221 | – | MW 51–64 | ✓ `FeatureInspector` |
| Inspector: "Plugin" link opening the page in a sheet with Done | – | – | MW 55–57, 75–80 | ✓ Mac gains it (sheet 460×560 minimum) |
| Inspector: host realm named by its host | – | – | MW 84–89 | ✓ |
| Selectable id and reason | CV 208 | MD 51–69 | MW 51–64 | ✓ |
| Window sizes 900×540 minimum, columns 248 and 220 | CV 17–32 | – | – | ✓ unchanged |
| iPad column widths min(320, 27%) and min(270, 23%) | – | – | MW 32, 66 | ✓ unchanged |
| Layout switch at 760 points | – | `SettingsScreen.swift` 40–48 | same | ✓ `PluginsLayout.touch` |
| Plugin page: title, switch, summary, status app-wide and per host with Retry | – | MD 37–72 | MD 37–72 | ✓ `PluginDetail`; Mac reaches it from the inspector |
| Plugin page: choice per host (Inherit, On, Off) with state and source | – | MD 80–108 | MD 80–108 | ✓ where the app keeps host choices |
| Plugin page: app supplement (allowed destinations) | – | MD 5–19 | MD 5–19 | ✓ `pluginDetailSupplement` |
| Plugin page: needs, offers, what turning it off unloads | – | MD 72 | MD 72 | ✓ |
| Search or filtering of the list | – | – | – | none existed on any screen; none added |

### What changed

- One screen: `CompositionUI/PluginsWorkspace.swift` (`PluginsWorkspace`, `PluginsLayout`, the map and columns), `PluginsList.swift` (list, row, status line, switch, section title) and `PluginDetail.swift` (renamed from `MobilePluginDetail.swift`). `PluginComposerView.swift`, `MobilePluginsList.swift` and `MobilePluginsWorkspace.swift` are removed. The Mac window hosts `PluginsWorkspace(layout: .window)`; mobile Settings hosts `PluginsWorkspace(layout: .touch)`; the mobile gallery uses `.stack` and `.columns`.
- The composer keeps no list of plugins. Its `plugins` and `groups` come from the placements the tree declares and the runtime reports; `plugins:` is gone from every initializer. RelayBar reads the reader's placements without running the reader (`ReaderComposition.declaredPlacements`), and a test holds them equal to the running reader's.
- A plugin in either app's plugins input that runs features is placed with its declarations at each place (`[ReaderPlugin].placedFeatures`), so the screen shows it with no screen change.
- Order: rows now follow the tree's order of placement, regrouped by each plugin's group. On the Mac the groups are Network, Appearance, Pages, Previews; on mobile Appearance, Previews, Files, Pages, Network, where before mobile followed its own hand-written order (Previews, Pages, Network, Files, Appearance).
- Wording: the Mac's trouble line read "Failed: reason" and now reads "Failed · reason", mobile's form, because one status line serves both. No other label changed.
- The plugin-name scan lost the allowance `ReaderKit/Services/ReaderComposition.swift:nodes`, which no longer matched anything; no allowance was added.

Production lines: the four screen files held 685 lines and the three that replace them hold 705. Across the files this item touched (all of `CompositionUI`, `ReaderComposition.swift`, `RelayBarComposition.swift`, `RelayPlugins.swift`, `ReaderExtension.swift`, mobile `SettingsScreen.swift`, `CompositionTree.swift` and `MobileGallery.swift`) the count went from 4,986 to 5,068: the declared reader placements add 39 lines and each app gains what the other had.

### Acceptance tests

- `RelayBarTests/PluginsScreenTests`: before the reader runs the screen lists RelayBar's and the reader's plugins in tree order and in their groups; every node the map marks as a plugin's is one the runtime stamped with it (owner, members, what a switch changes, Show on Map); the reader's declared placements equal the running reader's.
- `ReaderKitTests/PluginsScreenTestPluginTests`: the test-only plugin, mounted through `ReaderComposition(plugins:)`, is listed under "Tests" before the reader runs, is stamped at the root and in the remote realm once it runs, offers `TypingFields`, reads "Running" and can be shown on the map; no production or `CompositionUI` file names it.
- Mobile `PluginMapTests`: the same stamp check for every plugin with the demo host, and the test-only plugin mounted through `MobileComposition(readerPlugins:)` is listed with its offers and "Running on" the host.
- The shared `MobilePluginTests`, `RealmPluginTests`, `KernelReviewTests` and `ComposerSnapshotTests` use the composer without `plugins:`.

### Pictures

Before (`d41050c`) and after, off screen, light and dark, are in `assets/120-item3/`: the shared composer and workspace boards (window, iPad columns, iPhone list and page, a failed plugin with its reason, legend, per-host choices), RelayBar's Plugins window boards, and mobile's Plugins, PluginDetail, PadPlugins and Settings boards. What each pair shows:

- Mac window: groups and section titles, a status line under each row, the selected plugin's row highlighted, "Plugin" in the legend and in the inspector. Intended parity.
- Mac and iPad failed plugin: the row shows the failed mark, "Failed · reason" and Retry. Intended parity (Mac wording as above).
- Shared iPad board of the failed plugin: the fixture's groups are now the descriptors' own ("Search", "Library") instead of a group the test passed by hand, and the host filter is gone because that fixture keeps no choice per host. Intended: the filter is shown where an app keeps a choice per host, which mobile always does (PadPlugins still shows it).
- Mobile Plugins and PadPlugins: the same rows, switches and statuses in the new order. Intended, follows from the rule that no list is kept by hand; the owner may prefer another order (open question).
- Mobile Settings: only the demo's freshly generated key differs.
- Plugin page boards: identical.

### Checks

- `./scripts/test.sh all`: exit 0, warnings as errors. Script tests 21; shared package 439 (38 skipped by switch); RelayBar 513 (17 skipped); mobile 141 in Swift Testing. The only expected failure in RelayBar is `TestPluginMountTests.testAFileOfATestOnlyPluginsKindIsListedAsThatKind` (the test-only plugin's viewer); the only known issue in mobile is `aTestOnlyPluginMountedThroughThePluginsInputListsItsKind` (the same). Both `ViewerAnswersGoldenTests` pass and neither `Tests/Golden/viewer-answers.jsonl` changed.
- `./scripts/test.sh parity`: exit 0; 2 definitions outside `AppComposition`, 36/36 fixture cases, 62 ledger rows, 0 to fix.
- `PluginNameScanTests` and `PluginChoiceReadsTests` pass in both apps with no allowance added. The preference-document tests (`testAPreferenceDocumentOfTodaysShapeLoadsWithEverySwitchWhereItWas` and mobile's saved-choice tests) pass unchanged: choices, per host on mobile, save and load as before.
- RelayBar Release build (`xcodebuild … -configuration Release … CODE_SIGNING_ALLOWED=NO build`) and the mobile build for the iOS Simulator SDK: both succeeded.
- `git diff --check`: clean.

Unproven, because nothing here ran in a running app: a real click or tap on a row, switch, Retry, the inspector's "Plugin" link and the sheet it opens on the Mac, the host filter and host choices on a device, the tap that clears the selection on touch, keyboard use in the Mac window, and VoiceOver in either app. The pictures are drawn off screen; the installed app was not built, installed or checked with `--check-interface` in this item.

## Item 3: review fixes

Branch `fix/plugins-screen-review`, from `fix/kernel-review-3`, with the one Plugins screen's two commits picked onto it (`706c466`, `39cccdf`). The join kept both sides: the old per-app screen files stay removed, the kernel branch's "Still in effect" line is drawn by the one screen, and both record sections stay in work-item order. The review (P1 to P13) read the screen at `d41050c`; "before" below is `8e6d4d5`, whose screens are the installed ones.

### Findings, changes and the tests that cover them

| | Found | Changed | Covered by |
| --- | --- | --- | --- |
| P1 | The Mac storage error sat at the top inside the scroll area. | In the window the error sits below the list, outside the scroll area, with the failed mark; the heading stays fixed above. Mobile keeps `8e6d4d5`: red text at the top, scrolling with the list. | Picture `after/mac/relaybar-plugins-storage-error-light.png`, from a composer whose save throws (`testWritesTroubleAndSheetPicturesWhenAsked`). |
| P2 | Groups and status lines pushed rows out of the default window; the header scrolled. | Header fixed; tighter group and row spacing; a plain Running follows the summary on its line in the window; the summary has no line limit, so no row is cut. All eight rows fit 1180×720 with the reader closed and open. At 900×540 the list scrolls, as at `8e6d4d5`. | Pictures at both sizes, before and after. |
| P3 | A failure beside a host's own choice showed the choice instead of the failure. | The row shows the host's choice and then the status line with the reason, Retry and what is still in effect. | Mobile `theScreenDrawsTheRowsGroupsStatusesAndOffersTheRuntimeReports` (the failing test plugin is on for the demo host only). |
| P4 | Order followed the tree. | `PluginHeading` (title, position) and `PluginDescriptor.position`; `PluginComposer.declaredOrder` sorts by heading position, plugin position, then title. Mobile: Previews (Notebook, Table, HTML Scripts, More Image Formats), Pages (Pinned Websites, Pinned Places, Prompt Search, File Search, Log Follow), Network (Localhost, Host's Network, Website Labels, Data Saver), Files (Delete with Undo), Appearance (Paper Appearance), exactly as at `8e6d4d5`. Mac: Previews (Notebook, Table, More Image Formats), Pages (Prompt Search, Comments), Network (Reconnect on Wake, Website Labels), Appearance (Paper Appearance). | `theScreenListsGroupsAndPluginsInTheOrderEachDeclares` (against a list written from `8e6d4d5`, with the app running and before any host realm runs); `PluginsScreenTests` (Mac); both check the six plugins the apps share stand in the same order. |
| P5 | "Failed on remote · reason" on the Mac. | At `8e6d4d5` mobile read "Failed on <host> · reason" for a node failing in a host realm, and keeps it. The Mac's words name no realm: "Failed · reason". | Mac `testTheWindowDrawsTheRowsGroupsStatusesAndOffersTheRuntimeReports`; mobile draw test. |
| P6 | The host filter was hidden with no host saved. | Shown wherever the app keeps a choice per host, "All hosts" alone with no host, as at `8e6d4d5`; RelayBar shows none. | Gallery `PadPlugins` pair. |
| P7 | The element table was wrong in places. | Corrected below. Both apps now read a row the same way to VoiceOver: one element whose label is the title, On or Off, the source, the summary, the hosts' choices, the status and what is still in effect, with Show on Map as an action where the plugin has a feature on the map; the switch's label is the plugin's title (it was "title, source, status" on the Mac in item 3). | `PluginRow.accessibilityLabel` is read by the draw tests. A VoiceOver user's experience was not exercised. |
| P8 | The reader's plugins were listed from a hand-written copy of its tree. | `ReaderComposition.tree(_:readerPlugins:kinds:parts:)` is the one tree function; with `parts` nil it places only the plugin nodes, which is what RelayBar lists before the reader runs (`listedPlacements()`). The copy is removed. | `testTheReadersListedPlacesAreItsRunningPlacesInEveryState`: five states (as started, Comments off, the test plugin off, Table off, the window opened), with the test-only plugins mounted. |
| P9 | A hand-kept list decided what the Mac could save. | `setPlugin` accepts any plugin the listed or running placements place. RelayBar takes `readerPlugins:` as an input, so a test mounts its own. The same gap on mobile: a host dropped its choice for a plugin outside the app's own list; `Preferences.set(_:for:enabled:listed:)` now keeps the choice of any plugin the screen lists and drops only ids nothing lists, as before. | `testAPluginOnlyTheReaderInputAddsCanBeSwitchedBeforeTheReaderMounts`; mobile `aHostKeepsTheChoiceOfAnyListedPluginAndDropsUnknownOnes` and the draw test's per-host choice made through the screen's composer. |
| P10 | The screen had no place for what the kernel reports. | Each row is a `PluginRow` read from the report; `PluginRowStatus.Kind` is running, waiting, changing, failed, stuck, refused or off, each with its mark and word. The graph records who holds a refused entry (`Node.refusedBy`) and the report's state reads "Refused" with the reason; Retry works for it. A failing node shows what is still in effect. "Not placed on this host" appears on the plugin page for a host where a per-host plugin has no placement. | Both draw tests (failed with Retry and still in effect, refused, running, off). |
| P11 | No test drew the screen. | `PluginsDrawing` records the groups and rows each layout draws and the offers the inspector lists, at the last step before drawing. | Mac `PluginsScreenDrawTests` (window, before and after the reader runs, after switching); mobile draw test (stack and columns), for every plugin and the test-only ones. |
| P12 | No record of where "before" came from. | "Before" re-rendered from `8e6d4d5` with that commit's own harnesses in a scratch worktree, off screen (below). | — |
| P13 | The sheet's 560-point minimum did not fit the window's 540; no Escape; the Plugin link looked plain. | Sheet 460 wide, at least 420 tall (ideal 500); Done is the cancel action; the link is accent-coloured with a chevron and the help "Open the plugin's page". | `testThePluginSheetClosesOnEscape` (fails with the shortcut removed); sheet pictures. |

Also found while checking the pictures: with "Plugin" added the legend no longer fit a 900-point window and fell to one item per line; it now falls to two lines first. The map's first column starts 12 points further right than at `8e6d4d5` because the reader now places More Image Formats in the remote realm at depth 0, so the REMOTE box spans the first column; that comes from the tree, not the screen, and is left.

### Element table, corrected

Each row is checked against the code on this branch. Rows not listed are as in the item 3 table above.

| Element or behaviour | Mac window | iPhone | iPad |
| --- | --- | --- | --- |
| Storage error | Below the list, fixed, failed mark | Top of the list, red text, scrolls (as before) | Same as iPhone |
| Heading | Fixed above the list | Scrolls with the list (as before) | Scrolls with the list |
| Order | Declared (P4) | Declared, `8e6d4d5`'s | Declared, `8e6d4d5`'s |
| Status under a row | Running inline after the summary; other states on their own line; Off shown | Own line, mark and word; Off shown | Same as iPhone |
| Host's choice and a failure | — | Both lines | Both lines |
| Refused | Failed mark, "Refused · reason", Retry | Same, "Refused on <host> · reason" | Same |
| Accessibility | One element per row with the combined label and Show on Map; switch named by title | Row button with the combined label; switch named by title | Same, with Show on Map |
| Click or tap on a row | Shows the plugin's first feature on the map; a plugin with none there (a reader plugin before the reader runs) opens its page in a sheet, where `8e6d4d5` did nothing | Opens the plugin's page | Shows on the map, or opens the page in a sheet |
| Status text selectable | Yes, new in item 3 (not at `8e6d4d5`) | Yes, new in item 3 (not at `8e6d4d5`) | Yes, new in item 3 (not at `8e6d4d5`) |
| Mark alignment | Mark on the first line's baseline | Same | Same |
| Tap beside the map clears the selection | Yes | — | No (as before) |
| Host filter | None | — | Whenever host choices exist, "All hosts" alone with none |
| Plugin page sheet | 460×420 minimum, Done or Escape | Navigation page | Sheet |

### Pictures

`assets/120-item3/before/` was rendered from `8e6d4d5` in a scratch worktree, off screen, with that commit's own harnesses: `PluginsWindowSnapshotTests` (Mac, a 900×540 render added), `ComposerSnapshotTests` (shared) and `ScreenGallery` (mobile, with captures added for large text and split view at 678 and 900 points). In that worktree the demo host's resource path was resolved through the `/tmp` link so the gallery could find its files; no screen code was touched. `assets/120-item3/after/` is this branch: the same harnesses, plus `testWritesTroubleAndSheetPicturesWhenAsked` (Mac) and `writesThePluginsScreenWithPluginsInTroubleWhenAsked` (mobile), each run alone so overlay scrollers are used as on a trackpad Mac. I looked at every pair.

- Mac defaults, all on, selected, reader open (light and dark): groups and headings; every row fits at 1180×720 with the reader closed and open; Running follows the summary; Website Labels reads "— Off"; "Plugin" in the legend; the inspector's Plugin link. Map nodes renamed by earlier work (`services` is `service-labels`).
- Mac minimum (900×540): both scroll; the legend is on two lines after, one before.
- Mac trouble (after only; the Mac at `8e6d4d5` could not mount a test plugin): Failed with reason, still in effect and Retry; Refused with reason and Retry. The shared `composer-*` pair is the failure pair for the window: "Failed: reason" before, "Failed · reason" after, grouped.
- Mac sheet at 460×500 and 460×420 (after only; no sheet before).
- Mac storage error (after only).
- Mobile Plugins, PadPlugins, PluginDetail, Settings, large text (smallest, xxxLarge, largest) and split view (half: the stack, two thirds: the columns, in both): same rows, order and switches; after adds the running mark, "— Off", and on The Host's Network both "On for poster-studio only" and "Running on poster-studio". PluginDetail and the iPad inspector list fewer needs and more offers for routes.network, from the tree's changes in items 1 and 2. Fonts do not grow with Dynamic Type in a macOS render, so the large-text captures show the layout change only.
- Mobile trouble (after only; at `8e6d4d5` mobile neither listed nor ran a plugin mounted only through the reader plugins input): the shared `plugins-failed-*` and `plugins-list` pairs are the before for a failure and a host's choice; after, the test plugins show "On for poster-studio only" with "Failed on poster-studio · reason", still in effect and Retry, and "Refused on poster-studio · …" with Retry.
- Shared `plugins-list`: Table Preview, off app-wide and on for one host, reads "On for studio only" then "— Off", as the fixture places no table node.

### Checks

- `./scripts/test.sh all`, warnings as errors: exit 0. Script tests 22; shared packages 446 (39 skipped); RelayBar 516 (17 skipped) with its one expected failure, `TestPluginMountTests.testAFileOfATestOnlyPluginsKindIsListedAsThatKind`; mobile 158 with its one known issue, `aTestOnlyPluginMountedThroughThePluginsInputListsItsKind`.
- `./scripts/test.sh parity`: exit 0; 2 definitions, 36/36 fixture cases, 62 ledger rows, 0 to fix.
- Both `Tests/Golden/viewer-answers.jsonl` files are unchanged from `8e6d4d5`.
- Plugin-name scans: no new allowance. The Mac's allowance for `RelayBarComposition.makeReader` moved to `RelayBarComposition.init`, where the reader's plugins are now listed; the mobile allowance for `MobileComposition.catalog` is gone.
- RelayBar Release build (`xcodebuild -scheme RelayBar -configuration Release`, unsigned) and the mobile build (`-scheme RelayBarMobile`, `generic/platform=iOS Simulator`, unsigned): both succeed. The mobile build first warned that `Text` concatenation is deprecated on iOS 26; the running row now uses interpolation, the build has no warnings, and the eight Mac window pictures re-rendered byte for byte the same.
- Saved choices: `PluginTests` and `PluginMapTests` load build-44 files and per-host choices as at `8e6d4d5`; a host now also keeps a choice for any plugin its screen lists.
- `git diff --check`: clean.

Not exercised in a running app: no real click, tap or key press on either screen; Escape on the sheet is sent through `performKeyEquivalent` in an off-screen window, not typed; VoiceOver was not used, only the accessibility labels read in tests; the installed app was not checked; the large-text captures do not grow fonts in a macOS render.

## Work item 4 — the seam between the reader and RelayBar

Branch `refactor/host-contracts`, from `1f25eb1`.

### Design note (written before the code)

**Where the seam goes.** `RemoteFileProtocol` leaves `Packages/AppComposition` and becomes the target
`RemoteHostContracts` in `Apps/RelayBar/Package.swift`. It depends on `Composition` only (for its service keys).
`ReaderKit` depends on it and on nothing of RelayBar's; `RelayBar` implements it. The mobile app never imported it.

It holds the values the reader sees (`HostSource`, `HostLocation`, `HostEntry` with `modified` as a `Date?`,
`HostCatalog`, `HostListing`, `HostArchive`, `HostStoredAsset`, `HostNames`, `HostSearchResult`, `HostComments`,
`HostDeleteTarget`, `HostDeleteOutcome`, `HostCompanionText`, `HostChange`), the new preview value `HostPreview`
(fingerprint, unchanged, image bytes, metadata, text, sidecar, companions: what a preview reply carries and nothing
else), the typed error `HostError` with its `Reason` (the Task 115 reasons, plus `ended` in place of
`HostSessionFailure`), `RemoteFileRules`, and the six contracts. The helper's own request and reply
(`HostAssetInput`, the full `HostAssetResult`) are private to RelayBar.

**The six contracts** (all `@MainActor`, each a small protocol; RelayBar's broker session conforms to all six):

| Contract | Methods |
|---|---|
| `RemoteCatalogServing` | `catalog()`, `addHost(name:sshHost:)`, `removeHost(sourceID:)`, `recordOpen(sourceID:path:)`, `removeRecent(id:)`, `clearRecents()` |
| `RemoteBrowsingServing` | `home(sourceID:)`, `list(sourceID:path:openLibrary:recheck:)`, `documentStats(sourceID:root:paths:)` |
| `RemoteMediaPreviewServing` | `preview(listingID:name:path:pixels:fingerprint:) -> HostPreview` |
| `RemoteAssetMutationServing` | `change(_:sourceID:root:listingID:name:path:recordID:)`, `archived(sourceID:root:)`, `delete(sourceID:root:targets:)` |
| `RemoteTransferServing` | `fetch(listingID:name:path:into:progress:)`, `upload(_:sourceID:folder:replacing:progress:)`, `download(sourceID:path:directory:to:progress:)` |
| `RemoteReviewServing` | `names(libraryID:)`, `search(libraryID:query:)`, `comments(libraryID:document:text:expected:)` |

`close()` leaves the protocol: a session's end is its feature unloading.

**Who offers and who needs.** Each contract has a service key in `RemoteHostServices` (in `RemoteHostContracts`).

- RelayBar's `ReaderHostFeature` (node `reader/host`, as today) owns the broker and offers `RelayServices.Broker`.
- RelayBar's new `ReaderHostSessionFeature` (node `reader/host.session`) needs the broker, opens one broker session
  for each load and offers all six keys from it; unloading closes the session (its libraries are forgotten and its
  work stops, as `close()` did). It is in the tree while the reader shows remote folders, so hiding and showing them
  ends a session and starts a new one, as the link did.
- The reader's `RemoteSessionFeature` (node `reader/relay.link`, id kept) needs the six keys, makes the
  `RelayRemoteClient` over them and offers the reader-side keys its features use. It replaces
  `ReaderRemoteLink.Connector`, the connector closure, the `ended` callback and the `check()` probe. The link object
  keeps only what views read (whether a session is there, and the words they show).
- The reader's remote features need only the reader-side key they use, so a test offers that key with a small
  double; `PartialRemoteSession` and `FixedRemoteSession` go. `HostFixture` is replaced by one small double per
  contract.

**Where the listing authority lives.** RelayBar's broker keeps its record of what it listed (ids, entries, expiry):
every call is still checked against it, and that does not change. On the reader's side one store, `RemoteListings`,
owned by the session, replaces the client's `latestListings`, `DocumentResources.directories` and
`RemoteFolderIndex`'s cache: each asks it for a listing no older than it needs. The date is parsed once, in RelayBar,
and passed as a `Date`.

**One SSH session for many hosts.** `RemoteFileSSHSession` holds a master per connection identity, at most eight,
and evicts the least recently used idle one for a ninth; the broker holds one `SFTPRemoteFileService` in place of a
pool of eight.

**Order of commits.** (1) The target moves out of the shared package. (2) The six contracts, `HostPreview`, the
helper's types private to RelayBar, the preview cache without base64, small doubles for `HostFixture`. (3) Direct
edges through the runtime; the link's connector and probe go; `PartialRemoteSession` goes. (4) One SSH session for
many hosts. (5) One listing authority, the date as a date, the timeout and slot layers unified. (6) The audit's Tier 1
and Tier 2 items still open. (7) Specs and this record. Each commit passes `./scripts/test.sh all` and `parity`.

**Changes to the note made while building.** `HostEntry` keeps the helper's `modified` text, which the reader shows
as "Remote modified" and which a `Date` cannot reproduce, and gains the parsed date beside it (commit 5).
`HostPreview` has no `companions`: nothing in the reader reads them from a preview. A fixture session offers every
reader key, refusing for a capability the test does not give, because a key that is missing would leave features
unmounted where the old partial fixture let them load and refuse.

### Commits

**1. `acea50a` — the target moves.** `RemoteFileWire.swift` moved by `git mv` from the shared package to
`Apps/RelayBar/Sources/RemoteHostContracts/`, its `#if os(macOS)` removed; `RemotePathValidationTests` moved with it
into `ReaderKitTests`. The shared package lost the product, the target and the test dependency; the Xcode project's
package product now points at RelayBar's package. Shared tests 105 (2 skipped), RelayBar's 488 → reader and RelayBar
bundles pass. The mobile app's package does not name the product and is unchanged.

**2. `eb5f326` — six contracts and a small preview.** `RemoteFileHost` (20 methods) is replaced by the six contracts
above; `RemoteFileBroker.Session` conforms to all six; the client holds a `RemoteHost` of six references. The
reader's own protocols that shared names with RelayBar's (`RemoteTransferServing`, `RemoteReviewServing`) were
renamed `RemoteTransferring` and `RemoteReviewing`. `HostAssetResult` (16 fields) is RelayBar's own; the reader is
given `HostPreview`. `HostSessionFailure` is gone; `HostError.Reason.ended` replaces it. The preview cache writes a
`.preview` file: a four-byte length, the preview's fields as JSON without the picture, then the picture's bytes. A
file in any other shape is never read, so a cache written by build 44 is ignored and the preview made again; the
cache is per session and cleared at start, so in practice there is none to read.
- Tests: `HostFixture` (one class answering all 20 methods) became `HostDoubles.swift`, one small double per
  contract (`CatalogDouble`, `BrowsingDouble`, `PreviewDouble`, `MutationDouble`, `TransferDouble`, `ReviewDouble`)
  with the same closures and the same refusal words ("No listing expected." and the rest). Every call site was
  rewritten mechanically; no assertion was removed. `error.sessionFailure == .unavailable` became
  `error.reason == .ended` (`RemoteTests`). Added: the preview file round trip, with no base64 copy of the picture,
  and that build 44's JSON shape, an empty file and a short frame decode to nothing.
- Reader bundle 490 (17 skipped), RelayBar bundle 431 (38 skipped), 0 failures; parity 0 rows to fix.
- A first full run had one failure, `PDFViewerTests.testAPDFsFirstPageIsKeptAsAnImagesIsAndRedoneWhenTheFileChanges`
  (resident image bytes 0 before and after). It passed alone three times and in the next full run (0.037 s against
  1.08 s when it failed). The cause: that run overlapped a full compile of the package that I started by mistake,
  and `NSCache` drops what it holds under memory pressure, which the test reads as "not kept". No later run
  overlapped a build.

**3. Direct edges through the runtime.** `ReaderRemoteLink.Connector`, `Connection`, the connector closure, the
`ended` callback, the `check()` catalog probe, `withdraw(_:)`, `FixedRemoteSession` and the
`RemoteSessionServing`, `RemoteAssetServing` and `RelaySession` names are gone. RelayBar's tree mounts
`host.session` (`ReaderHostSessionFeature`) under `reader` while `reader.composition.wantsRemoteSession`; it needs
the broker, opens one session per load, offers the six keys and closes the session when it unloads. The reader's
`relay.link` (`RemoteSessionFeature`) needs the six keys and offers seven reader keys (`SessionLibrary`,
`SessionFiles`, `SessionPreviews`, `SessionActions`, `SessionTransfers`, `SessionHosts`, `SessionReview`) from one
client. `RemoteComments` and `RemoteLibraryFeature` need `SessionReview` instead of casting the session with `as?`;
`MediaSource.remote` carries `ReaderRemoteMedia` (files and previews). `ComposedRemoteAccess` is narrowed to the three
calls a document reads with (`RemoteDocumentReading`: list, resolve, document stats); the other ten had no
production caller. The broker's `openSession` takes no callback and its `stop()` tells no one.
- What changes for a person: nothing they can act on. The session now exists from the reader's start while remote
  folders are shown, not from the first remote request; opening it asks nothing of any host (the probe read the SSH
  configuration, the session does not). "Connecting…" can no longer show, because there is no wait to describe.
  The probe's two refusals cannot reach a person any more: "RelayBar is closing." only arises after the reader has
  unloaded, and "Invalid remote location catalog." is raised nowhere (`35b161e` removed it; corrected in the review
  fixes below, which also restore "RelayBar is closing."). No call ends a session now: in production a call failed
  with the `ended` reason only after the broker had stopped, which the runtime now orders after the reader's features
  unload.
- Tests: `PartialRemoteSession` and `FixedRemoteSession` became `SessionDoubles` (offers the seven reader keys;
  a capability not given refuses with the old words, "Remote library is unavailable." and the rest) and
  `HostOffer` (RelayBar's side: offers the six contracts while the reader asks, one session per load; `withdraw()`
  clears its slots at once, as the old slot did, then takes the node away). Tests that drove `link.withdraw("…")`
  or a fixture's `.ended` failure now call `offer.withdraw()` and `offer.restore()`. Assertions moved or removed:
  - `RemoteTests.testOnlyAFailureMarkedUnavailableEndsTheSession` asserted that an `ended` failure told the link
    once and a file error did not. Removed with the callback; the test now asserts that both failures reach the
    caller with their words and their reason (`testAFailureReachesTheCallerWithItsMessageAndReason`).
  - `RemoteFileBrokerTests`: `told == ["RelayBar is closing."]` after `stop()`, "stopping twice tells a session
    once", and "an ended session is not told again" were removed with the callback; added that after one and after
    two stops an open session is refused with "RelayBar is closing." and the reason `ended`.
  - `ReaderSessionTests`: `ended.isEmpty` and the `XCTFail` callbacks in `NoPythonHostTests`,
    `BrokerPathBytesTests`, `ReaderTransferTests` and `ReaderSessionTests` went with the callback.
  - `RemoteCompositionTests.testAuthenticatedCapabilities…`: "no remote library after start" became "the remote
    library is there after start and the host was asked for nothing"; the rest of the test is unchanged.
  - `RemoteCompositionTests.testShutdownDrains…`: the held call is now a catalog call through the session, as the
    probe no longer exists; the assertions about draining and late requests are unchanged.
  - `RemoteCompositionTests.testEndedSessionHiddenFoldersAndHelperAbsence` and
    `DocumentPreviewTests.testComposedRemoteDocumentFreezes…`: the session ends by RelayBar withdrawing its side in
    place of a call failing with `ended`; every assertion after that point is unchanged.
  - `RemoteCompositionTests.testTheAppEndingTheSession…`: the connector's opened and closed sessions became
    `HostOffer(open:)`'s; the same assertions on opened, closed and requested operations hold.
  - `PreviewPluginTests`: the waiting status read "Needs SessionFiles from relay.link"; the review fixes restore
    "Needs RelaySession from relay.link".

**4. One SSH session for many hosts.** `RemoteFileSSHSession` keeps a master per connection identity (at most eight)
in place of one `Master?`. A new identity beyond eight stops the least recently used master that is ready and held
by nothing. A call holds every master it is handed, through a task-local scope opened by `holding`, until it ends, so
the steps of a checked delete or a staged upload keep one connection and a ninth host cannot take it between them.
Holding connects nothing early, so an operation's failures keep their own words. The broker keeps one
`SFTPRemoteFileService`, made on first use and shut down when the broker stops, in place of a pool of eight retired
together for a ninth host; the four-call limit and its "Remote viewer is busy. Retry shortly." (reason `busy`) are
unchanged.
- What changes for a person: a ninth host is served on its first call even while another host's call runs, where
  build 44 answered "Remote viewer is busy. Retry shortly."; the hosts used most recently keep their connections.
- Tests: `ReaderHostLifecycleTests.testANinthHostListsOnTheFirstCallWhenIdleAndAnswersBusyWhileWorkRuns` (Task 115's
  test) became `testANinthHostIsServedOnItsFirstCallEvenWhileWorkRuns`. Removed with the behaviour they described:
  the ninth host's busy refusal while work runs, "busy makes no service", "busy retires nothing", and "every idle
  master is gone before the ninth starts". Kept: the ninth and the tenth host are served on the first call; added
  that one service serves every host, that no host retires it, and that stopping the broker closes it. Which master
  goes is now asserted at the SSH session with the fake `ssh`: `testANinthHostEvictsOnlyTheLeastRecentlyUsedMaster`
  and `testAMasterAnOperationHoldsIsNotEvicted` (without holds the held master would be the one evicted, and the
  test fails). The fake `sftp` answers for `shared1` to `shared9` as for `shared`.
- Results: reader bundle 490 (17 skipped), RelayBar bundle 433 (38 skipped), 0 failures; parity 0 rows to fix;
  `git diff --check` clean.

**5. One listing authority, the time as a date, one gate, failures by kind.** The audit counts four listing caches:
`RemoteFileBroker.listings`, `RelayRemoteClient.latestListings`, `RemoteFolderIndex.cache` and
`DocumentResources.directories`. The broker's is the record every call is checked against and stays. The reader's
three are one store, `RemoteListings` (`ReaderKit/Services/RemoteListings.swift`), owned by the session's client and
handed to each tree (`ReaderRemoteLibrary.makeIndex`) and, through `RemoteDocumentReading.listing(source:path:notBefore:)`,
to a document's resources.
- Who writes: a tree after it installs a folder, a document's resources after they list one, and the client after it
  lists a folder again for a listing RelayBar forgot. Who reads: a tree (a folder it loaded, made within the last
  minute, less files a person removed), a document's resources (made since the document began or a resource changed),
  and the client's check before a download, preview or change (the latest listing, however old).
- Kept as before: freshness of one minute for a tree, in-flight loads shared per folder, Refresh drops what a tree
  shows (now "set aside", still read by the download check as `latestListings` kept it), removal hides files from a
  tree's listing until the folder is listed again, folders keyed by bytes. The bound is 128 folders or 40,000 files
  (least recently used first, newest kept) in place of 64/20,000 for a tree, 64/20,000 for a document (cleared whole)
  and 32/20,000 for the client: less held at worst than the three together, and each reader keeps what it had.
- A tree is shown again only folders it loaded itself, so a second tree of the same host still adds its own nodes
  (the first build of this commit served a new tree another tree's listing without adding nodes, and
  `StartPageTests.testFileOpensInsideItsLibraryAndVanishedFileShowsMissing` caught it).
- What changes for a person: nothing to see. A document's picture whose folder a tree listed since the document began
  is not listed a second time; a folder listed only for a path field's completion is no longer kept for the download
  check, which then uses the item's own listing as for any folder not kept.
- The time: `HostEntry` gains `date`, parsed once in its initialiser or when decoded from the helper's JSON (never
  written); the text stays for "Remote modified". RelayBar's SFTP listing passes its parsed date (to the second, as the
  text it formats) with the text instead of formatting it for the reader to parse back. `ChangeTracking.parse` and its
  memo table go; `HostTime.parse` (in `RemoteHostContracts`) holds the same rules. The sort of folders reads the date in
  place of parsing two texts per comparison.
- One gate: the client's two `RemoteReadSlots` (two reads, one listing) are one `RemoteGate` with two lanes, and the
  three hand-written acquire/release blocks are one `gated` helper. Kept, with their reasons: the client's deadline
  race (`within` and `ReplyRace`), which must answer at the deadline while the call it gives up on drains, which a
  structured task group cannot; the broker's four-call limit, which bounds RelayBar as a whole rather than one reader
  client; and the SSH and SFTP process timeouts, which stop a stuck process. A person's deadlines are unchanged.
- Failures by kind: `SFTPRemoteFileService.failure(from:)` reads what `ssh` or `sftp` printed into `SSHFailure`. Two
  places compared our own sentences: the helper's "is this a connection failure" test
  (`ConnectionFailure.allCases.contains { $0.message == message }`) and the master's exit test
  (`message == "The remote operation failed."`). Both now decide by kind; every message is the same.
- Tests: `ReviewAidsTests.testRemoteListingTimesAreRead` asserts `HostTime.parse` on the same four texts (the memo
  equality assertion went with the memo table) and adds that an entry parses its time once, round-trips through JSON
  and never writes the date. New: `RemoteListingsTests` (7 tests: freshness, byte keys, set aside, removal and relisting,
  least recently used with the newest kept, trees sharing the store but loading their own nodes, a document served a
  kept listing or listing and recording), `SFTPRemoteFileServiceTests.testFailuresAreClassifiedByKind`. Tests that
  called `ComposedRemoteAccess.list` call a test-only `list` beside the other test-only calls in `ReaderTestHost`.
  No assertion was removed apart from the memo equality.
- Results (`./scripts/test.sh all`, exit 0): transport and shared packages pass; RelayBar bundle 434 (38 skipped),
  reader bundle 497 (17 skipped), 0 failures; the mobile package and its WebKit check pass; parity 0 rows to fix;
  `git diff --check` clean.

**6. The audit's Tier 1 and Tier 2 items still open.** Each bullet of audit section 1A, checked against the code at
this commit:
- `RemoteUploadPhase`, `RemoteUploadUpdate.phase` and `.isStagingComplete`: done. No production code read them (the
  broker passes on bytes only). An update now carries bytes; the publishing and cleanup updates, which repeated the
  bytes already reported, go.
- `RemotePathLoadResult` / `loadPath`: kept here, replaced by `statFile` in the review fixes. Production callers `RemoteFileBroker.swift:594` (the SFTP stat standing in
  for the helper's before a fetch) and `RemoteFileBroker.swift:606` (document stats on a host without Python 3) read
  the `.file` case; a stat-only call would be a second listing path beside `listingOutput`, not less code.
- `RemotePath.validationMessage(for:)`: done, as `RemotePath.isValid(_:)`. Every production caller tested `== nil`;
  its four sentences were shown nowhere.
- `Record` / `LocationRecord` mirrors: `Record` done (`RemoteServer` is `Codable` with the same four keys). Kept:
  `LocationRecord`, which holds `openedAt` and normalises the path (`RemoteServerCatalog.swift:104`), fields
  `RemoteLocation` does not have. `RemoteLocation.key` and `RemoteFileEntry.id`: already gone before this task.
- `prepareOriginal`: kept here, folded into `download` in the review fixes. Production caller `RemoteFileBroker.swift:314`. It holds the checks on a name from a reply
  (one component, the path's own last component) and the private folder the original lands in; folding it into
  `download` would move those checks, which this item must not change.
- `HostAssetInput` / `HostAssetResult` private to RelayBar and `HostPreview`: commit 2. `HostSessionFailure`: already
  gone. `HostLocation.id`: done. It is RelayBar's `UUID`, and `HostCatalog.opened` is keyed by it, so
  `RemoteTransfers.removeRecent` no longer parses it back from text; a folder the reader names itself gets a new id.
- `ComposedRemoteAccess` narrowed: commit 3. `ReaderRemotePreviews-v1` purge: already gone.
- Connector, multi-host SSH session, the date: commits 3, 4 and 5.
- Local-peer re-checks: the client's re-check of the catalog (64-hex sources, valid paths) is done; RelayBar made
  both. `addHost`'s re-check and the fetched URL's path equality were already gone. The `validPath` checks left in the
  client check data from a host (`home` at `RelayRemoteClient.swift:117`, listing entries, archive records, search
  hits and names) or a path a person typed, refused with its own sentence (`list`, `upload`, `download`), and stay.
- English sentences: none matched anywhere in the seam (commit 5 for the last two, inside RelayBar).
- `as?` across the seam: none. Eight casts of a thrown error to `HostError` remained, not the two this line first
  named: `RelayRemoteClient.swift:327,407,438`, `RemoteTransfers.swift:65`, `LibraryStore.swift:966,971,1097` and
  `LibraryStore+Transfers.swift:299`. The review fixes remove the four in the client.
- The client also keeps a folder listed again for a refused upload or download (`RemoteTransfers.transfer`), as it
  keeps a renewed listing; in build 44 every client listing went into `latestListings`.
- Tests: the upload tests assert bytes in place of phases. Removed: the phase order "staging, publishing, cleaning up",
  "a publishing update is sent", and the `isStagingComplete` flags. Kept or moved: bytes start at 0, pass 3, end at 7
  and only grow, the whole file is reported once, a failed measurement leaves `[0, 7]`, cancelling leaves 3 of 7 as the
  last report, and the command order `ls, quit, put, ls, ln, rm`. `RemotePathTests` asserts that a path of 32 KiB plus
  one byte is refused and one of 32 KiB is accepted, in place of the sentence "The remote path is too long.". Tests
  name locations by a word through a test-only initialiser that makes a fixed `UUID` from it. New:
  `RemoteServerCatalogTests.testHostsAndFoldersSavedByEarlierBuildsStillLoad` reads hosts and folders in the JSON
  earlier builds saved and checks that saved hosts keep the same four keys.
- Results (`./scripts/test.sh all`, exit 0): RelayBar bundle 435 (38 skipped), reader bundle 497 (17 skipped), shared
  package 105 (2 skipped), 0 failures; the mobile package and its WebKit check pass; parity 0 rows to fix;
  `git diff --check` clean.

**Item 4 at its end (branch `refactor/host-contracts`, commits `acea50a` to `35b161e` and this record).**
- Builds: the Release build of RelayBar (`xcodebuild … -configuration Release -destination "generic/platform=macOS"
  CODE_SIGNING_ALLOWED=NO build`) and the mobile app's build against the iOS Simulator SDK, as
  `build-and-release.md` gives it, both succeed. `RemoteListings.swift` is in `ReaderKit`, a package target the Xcode
  project takes as a product, so the project file needed no new entry; no file was added under `Sources/RelayBar`.
- The mobile app: no file under `Apps/RelayBarMobile` changed. The shared package lost the `RemoteFileProtocol`
  target, its file and its test (`Package.swift`, `RemoteFileWire.swift`, `RemotePathValidationTests.swift`); the
  mobile app never used it. Its package suite and WebKit check pass.
- Production Swift (`Apps/RelayBar/Sources` and `Packages/AppComposition/Sources`): 48,438 lines before the item,
  48,535 after (+97). Largest cuts: `ReaderRemoteLink.swift` −144, `ChangeTracking.swift` −41, `RemoteServerCatalog`
  −26, `RemoteFile.swift` −24, `RemoteFileBroker.swift` −21. Largest additions: the six contracts and the reader's
  preview value (`RemoteHostContracts.swift`, +98), the one listing store (`RemoteListings.swift`, +94), a master per
  host in the SSH session (+79) and the preview file's framing with its old-file check (+27). Nothing a person can do
  was cut to shorten it.
- `ux-parity.md`: no row changed. A ninth host now answering where build 44 said "Remote viewer is busy. Retry
  shortly." while work ran is RelayBar only; the mobile app has no broker and connects to each host itself.
- Not exercised in a running app (unproven): `--check-remote-files` against a live host, a ninth live host while
  another's work runs, a document's pictures shown from a tree's listing, the preview cache written by installed build
  44 being ignored and made again on a real Mac, and an upload's progress in the strip. These rest on the tests above.

### Merged onto the golden answers and the shared engines

Branch `merge/host-contracts`, from `8d06d8a` (Work items 5 first part and 7 done). The seven commits above were
cherry-picked in order, keeping their messages.

- **Where the path rules live.** Item 7 moved the remote path and name rules out of `RemoteFileWire` into
  `DocumentReview` (`isValidRemotePath`, `isValidRemoteName` in `PathBytes.swift`) and made `RemoteFileProtocol` depend
  on `DocumentReview`. This item moves `RemoteFileWire` into RelayBar's package, which the mobile app does not depend on,
  so the rules stay in `DocumentReview` in the shared package, the one copy both apps check by, and
  `RemoteHostContracts` now depends on `Composition` and `DocumentReview` (not on `Composition` only, as the design
  note above says). `RemoteFileRules.validPath` and `validName` remain the shared rules under their old names.
- Conflicts: `Packages/AppComposition/Package.swift` drops the `RemoteFileProtocol` product, target and test
  dependency and keeps `ReaderCore` and its tests; `Apps/RelayBar/Package.swift` uses `RemoteHostContracts` in place of
  the `RemoteFileProtocol` product and keeps `ReaderCore`; `RemoteFileWire.swift` keeps `import DocumentReview` with the
  item's removal of `#if os(macOS)`; `RemotePreviewCache.swift` keeps `ContentDigest.sha256Hex` in place of CryptoKit
  and the item's own `.preview` file shape; this record keeps every section, in work-item order.
- One file not in conflict needed the move too: RelayBar's `ViewerAnswersGoldenTests` imported `RemoteFileProtocol`
  and now imports `RemoteHostContracts`. Its record is unchanged.
- Each commit built with RelayBar's tests, warnings as errors. After the last: `./scripts/test.sh all` exit 0
  (scripts 21; transport 48; ReaderCore 5; Markdown rendering 59, 2 skipped; DocumentReview 51; Composition 121,
  2 skipped; RelayBar 435, 38 skipped; reader 504, 17 skipped; mobile 6 and 119, and its WebKit check; 0 failures),
  `./scripts/test.sh parity` 0 rows to fix,
  both golden answers tests pass unchanged, `XcodeProjectSourcesTests` passes, the RelayBar Release build and the
  mobile app's iOS Simulator build succeed. No defect was found in either piece.

### Onto the reviewed kernel, and the seam review's fixes

Branch `fix/seam-and-engines-review`, from `8e6d4d5` (Work item 5's review fixes). The nine commits
`8d06d8a..merge/host-contracts` were cherry-picked in order, keeping their messages (`f680e7f` to `3f87eec`).

- Conflicts, each against Work item 5's catalog of kinds, which the client now takes:
  - `ReaderComposition.swift`: the seam's `init(mount:plugins:settings:preferencesURL:…)` with no link or connector,
    importing `ReaderCore` and `RemoteHostContracts`; `link.kinds = kinds` went, and `relay.link` mounts
    `RemoteSessionFeature(link:kinds:)`.
  - `ReaderRemoteLink.swift`: the seam's file; the link lost `kinds`, and `RemoteSessionFeature` holds the catalog as a
    constant and makes `RelayRemoteClient(kinds:host:progress:)`.
  - `RelayRemoteClient.swift`: `init(kinds:host:cacheRoot:…)`, keeping item 5's `modifiedAt` and `kind` on each
    listed file.
  - `ReaderWindow.swift`, `RelayBarComposition.swift`: `ReaderSession(mount:plugins:storage:settings:)` with
    `RelayBarComposition.readerPlugins`.
  - Tests: `ReaderTestHost`'s convenience init has both `plugins:` (item 5) and `host:`/`offer:` (the seam); the
    seam's tests gained `kinds: BuiltInKinds.catalog`; `ViewerAnswersGoldenTests` uses `SessionDoubles()` in place of
    `FixedRemoteSession(PartialRemoteSession())`; `BuiltInListing.swift` imports `RemoteHostContracts`.
  - This record merged without conflict, in work-item order.
- After the nine: RelayBar's tests 511 and the mobile app's 435 pass, warnings as errors; parity 0 rows to fix.

Each finding of the seam review, with its commit:

1. **A deleted file came back in the grid** (`238031f`). Reproduced first: `RemoteListingsTests` has a document's
   resources read a listing asked for before a delete, which put the deleted file back into the tree's grid. The
   store (`RemoteListings`) now keeps, per folder, the newest listing with when it was asked and made, each tree's
   shown listing, and each removal with its date. A listing asked before a newer one never replaces it; one asked
   before a removal does not bring the removed file back; each tree shows only what it loaded itself, so another
   writer neither changes its grid nor sends it a change. One test per writer: the client's renewal, a document's
   resources, the transfer relist, and another tree.
2. **The English-sentence match** (`4158804`). A missing remote path is `RemoteFileError.notFound`, with the same
   words; the broker answers it by type. Test: `NoPythonHostTests.testAMissingResourceIsKnownByItsKindNotItsWords`.
3. **Idle masters** (`87d196b`). Releasing a held master trims idle ones back to the limit (eight), not seven; a
   new master still makes room for itself. Tests: `testReleasingAHeldMasterTrimsBackToTheLimitAndNoFurther` (fails on
   the old code) and, at the broker, `testAFetchHoldsItsConnectionAcrossItsStepsWhileAnotherHostIsCalled`: a fetch's
   stat, size check and copy run as one held call while another host's call opens a master.
4. Declined items, now done:
   - `loadPath` → `statFile` (`4179e4b`): the same listing and checks, nil for a folder.
   - `prepareOriginal` folded into `download(…maximumBytes:)` (`9bad713`): the broker checks the one-component name
     and the size, makes the 0700 folder and removes it on failure, before the copy; the seven test services lost
     their second copy method. `ReaderSessionTests` checks the folder is removed.
   - Timeout and slot layers (`4366878`): `RemoteCallGate` holds the client's lanes and its deadline; `RemoteGate`,
     `within` and `ReplyRace` are gone. Every deadline (the 75-second listing, the default call deadline, none for a
     transfer or the catalog) and the broker's four-call limit and its message are unchanged; the broker's process
     timeouts stay, as they bound SSH, not the reader. Test: time queued in a lane does not count toward a deadline.
   - Repeated checks on values RelayBar made (`790501e`): the folder tree's own `validPath` went; its check that a
     load stays inside the tree stays. Kept: the broker's `validPath` on a listing (`--check-remote-files` passes a
     folder typed on the command line) and the client's check of `home` (a host's answer). A path with a newline
     inside a tree's root now gets the client's sentence, "Choose a saved host and enter an absolute remote folder
     path."; no interface reaches it, as the store checks first.
   - Typed errors (`2245664`): the six contracts are `throws(HostError)`. The broker wraps everything it lets across
     (`HostError.across`): its own refusals as they are, a cancellation as the reason `cancelled`, anything else
     with its `localizedDescription`, the words a person read before. The client returns a refusal as
     `Result<_, HostError>` and turns `cancelled` back into `CancellationError` (or "Remote change was
     interrupted…" for a change, as before). The four casts in the client went, and `RemoteFilesCheck`'s. Four
     stay, each on an error that reaches the store through the reader's own untyped layers (the folder tree,
     `ReaderRemoteAccess.perform`, a transfer's task), not across the seam: `LibraryStore.swift:975,980` (a folder
     that failed, by `resolvedFolder`), `:1106` (the same when opening a remote folder) and
     `LibraryStore+Transfers.swift:299` (a refused upload's reason). Test:
     `TypedRefusalTests.testACancelledCallReachesTheReaderAsItsOwnCancellationAndARefusalKeepsItsReason`.
5. **Wording** (`9053a85`). "RelayBar is closing.": a call refused with `ended` makes the link say RelayBar's words
   and tell the window, as the separate reader app did, in place of "Remote folders are unavailable. Retry in a
   moment."; a late word from an earlier session is ignored. The seven session keys carry one name, so the Plugins
   window reads "Needs RelaySession from relay.link" again. Tests:
   `RemoteCompositionTests.testASessionRelayBarEndsIsShownInRelayBarsWords`, `PreviewPluginTests`.
6. **Record corrections.** Made above in place: "Invalid remote location catalog." is raised nowhere (`35b161e`
   removed it). A damaged file of saved folders now loads none of them and says nothing; a record that fails a check
   is left out on its own. Eight casts remained, not two. Saved folders now load, and are kept, by the reader's rule
   (`f1496a9`, `RemoteFileRules.validPath`: at most 16 KiB, no `.` or `..`), the rule `recordOpen` already required,
   so only a file changed outside RelayBar holds one that fails it, and the reader could not open that folder;
   test `RemoteServerCatalogTests.testASavedFolderLoadsOnlyByTheReadersPathRule`. `reader.md` no longer lists a
   connecting state.

- A test that failed now and then: `PDFViewerTests.testAPDFLeftWhileTheOneBeforeWasHeldOverItIsNeverPictured` failed
  1 run in 6 at `8e6d4d5`, before any of this. A stack taken at the failure showed PDFKit's tile pool drawing B off
  the main thread with the view out of its window. The fix (`15715a8`) takes the view's room away once A's picture is
  taken; 15 runs, 0 failures. The commits before it each passed their own runs.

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

- **Contributions (R1).** `feat/plugin-kernel` had no commits when this was built, so ReaderCore's keys conformed to
  `ReaderContributionKey` and were collected by a stand-in, `ReaderContributions`. At the merge of the kernel branch
  the stand-in went and `ReaderKeys` became the kernel's contribution keys (see "After the merge" below).
- **`KindCatalog` is an immutable `Sendable` class, not a `@MainActor` `ObservableObject`.** `PhotoFormat` is asked
  from listing and scanning work off the main actor, so the catalog must answer from any thread. It is made from the
  mounted plugins' static kinds and additions.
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

## Work item 5, review of the first part: fixes

An independent review of `1f25eb1..c3ff0e8` found gaps in the golden record, the contracts and the test-only plugin.
Each finding, where it is fixed, and what the record says now. Commits: `a974c4d` (E), `0f724b5` (A), `7b92185` (D),
then the contracts (B) and the mounted test-only plugin (C).

### Golden record (A)

New answers recorded in both apps' `viewer-answers.jsonl`:

- Mac: which sources library search reads a file's text from (`searchReads`, at 0, 1, 2 and 3 MiB, by place and under
  every configuration, so the PDF setting and Prompt Search's plugin show), and for an archived file, a companion and a
  file with a companion; the readiness each viewer reports (`readiness`), read from `FileView.readiness`, the function
  the stage now uses; and which picture the content swap holds (`heldPicture`), read from `FileView.heldPicture(for:)`.
- Mobile: the captions image, which reader bar controls show, whether the outline is offered (by HTML, entries and
  source), what a share hands over, whether the gallery shows a picture, whether Prompt Search records a prompt,
  whether a file is read for the player, and the folder tile with More Image Formats on and off. Each is a function
  the screen now calls (`ReaderScreen.captionsImage`, `barControl`, `offersOutline`, `sharedFile`,
  `MobileGallery.showsPicture`, `PromptSearchFeature.recordsPrompt`, `Reader.readsForPlayer`, `FolderTile`), so the
  record and the screen read one answer.
- `BuiltInKindsTests` in each app now checks each viewer's declared limits, fetch, cache key and tiles against the
  app: the Mac's held drawing and readiness against `FileView`, the fetch route by place, `exceedsViewingLimit` at
  several sizes against the declared `RemoteViewingLimit` (none for a host's image, which never exceeds it; the
  Settings limit for PDF; the renderer's own limit for a page; a fixed limit for video), and each kind's tiles;
  mobile's fetch, cache key, presentation, prompt recording, gallery picture and folder tile per kind.

The B1 record built every file as `.browsing`, so its "more-images off" rows showed WebP, HEIC, HEIF, GIF, TIFF, TIF
and BMP on the image stage, which RelayBar never does: with More Image Formats off the store shows such a file as
another file (`LibraryStore.displayed`). The test now lists each file through that same function. Against the B1
record, exactly those 21 lines changed (7 extensions × 3 places, config "more-images off"); `git diff 1f25eb1 HEAD`
shows `displayed` itself unchanged by B1, so the app's behaviour did not change, only the test's setup. Mobile's
existing lines did not change.

`ViewerChoiceTests` counts 14 switch sites on the Mac: 15 once the stage's readiness became a named answer, 14 once a
file's Settings kind is resolved by the catalog's one fallback function instead of a switch over its viewer.

### Saved data (E)

`validate()` again refuses a size limit at or below zero for every key, known to this build or not; only the upper
cap needs a known kind. Tested with 0 and −1 for `pdf`, `image` and a kind no build has.

### Kinds and the catalog (B, kinds; D)

- More Image Formats is a `KindAddition` its extension contributes to the image kind, not a flag on the kind. A file
  is listed with every addition; `KindCatalog.resolve` is the one function deciding what it is shown as: an addition
  that is off first, then a kind whose viewer is off falls back (PDF off → another file) until a viewer that is on.
- Kinds are static on the extension, read before any feature loads; the runtime key `ReaderKeys.FileKinds` is gone.
- `KindFacts` holds everything a file asks of its kind (viewer, group, media, scanned, symbol, glyph), made once per
  kind and addition. `PhotoItem` stores its facts from listing (`kind` reads them; `format` is derived once, while the
  places that switch over the closed list remain); mobile `ReadDocument` stores its `kind`. The type filter, its
  counts, `isMedia`/`isImage`/`isVideo` and search's counts read the stored facts: no lookup per question, and the
  double and quadruple lookups the review named (`LibraryStore` counts and filter, `+Scans`, `PhotoQuery`) are gone.
  `catalog.groups` holds each kind's group.
- `ReaderComposition` builds its catalog from the plugins it is given and hands it to everything that lists files off
  the main actor: the scan walker and relist, `FileScanner`, `LocalFolderIndex`, the archive feature
  (`ArchiveService.load`), `RelayRemoteClient` (each session is opened with the catalog), host search results, quick
  open, the start page, companions; `ImageRepository` draws a tile from the kind the file was listed as. What still
  reads the built-in catalog in production: `PhotoFormat`'s own helpers, which only name built-in formats.
- R5 benchmark (`KindFactsBenchmarkTests`, 100,000 files, debug build, best of 3), stored facts against B1's way
  through the format's definition: listing 71 ms against 198 ms; type counts 42 ms against 174 ms; type filter 23 ms
  against 38 ms; media test 30 ms against 39 ms. The test fails if the stored way is slower.

### Contracts (B)

Each contract can now express today's feature, proven by an adapter in the tests that compiles against ReaderCore and
is checked against today's code, without a cast and without ReaderCore naming the feature; the features stay where
they are (`ContractAdapterTests` on the Mac, `MobileContractAdapterTests` on mobile):

- Search source: `SearchFile` carries archived and companion state, its companions and a group stamp;
  `SearchTextResult` keeps `isComplete`; `SearchTextAccess` reads bytes, text and a host's companion text through the
  app; a source may give a batch reader made once per search. Document text and Prompt Search were written as
  sources here first; since the merge the app's own sources are the ones checked (see "After the merge" below).
- Details section: content is blocks (prompt boxes, rows, files to open, disclosures) with an optional Copy text, read
  from `FileMetadata`, which the app's metadata helper fills once per file. Generation (JSON and embedded, with their
  titles) and Sidecar are written as sections.
- Page tool: a contribution draws its overlay, its top-row control (which can carry its own popover, as Comments
  does) and mobile sheets, each typed to the tool it made (`PageToolViews<Tool>`, `MadePageTool`). Comments on the
  Mac (button with list popover, editor overlay) and on mobile (editor and list sheets) are written as tools.
- File action: a confirmation asked before it runs and `FileActionContext.confirm` for one asked part way; a checked
  state; typed services reached through the feature that contributes the action, and a viewer's own sessions through
  `ViewerSessions<Session>`, which holds each for as long as its feature runs. `service<S>` is gone. Show Sidecar
  Files (checked), removing a saved host (asked first), Export (asked part way) and a viewer's own action are written
  and run.
- Check probe: `CheckFindProbe` opens the find bar, sets a query and reads its count and status; the Mac's
  `DocumentFind` is that probe as it stands, and the interface check's PDF row is written as a plugin's row.

### Test-only plugin mounted (C)

`ReaderComposition(plugins:)` and `MobileComposition(readerPlugins:)` are the reader's plugins input. Production
passes its own list (`RelayBarComposition.readerPlugins`, `MobileComposition.readerPlugins`); tests mount
`SampleKindPlugin` through the same input (`TestPluginMountTests` in each app). On the Mac a `notes.smpl` in a library
is listed as the plugin's kind with its chip (SMPL), words (SMPL sample), symbol and glyph, and is counted as a
document; without the plugin it is another file. On mobile a host's `notes.smpl` gets the plugin's glyph through the
reader's `kind(of:)`, the function folder rows call. Each test fails if a production source names the plugin.

Expected failures, each for a later piece, and no others:

- Mac `TestPluginMountTests`: the stage shows the file in the plugin's viewer (`XCTExpectFailure`), Task 120 stage
  step 2 (design §3).
- Mobile `TestPluginMountTests`: opening the file reads it with the plugin's kind and viewer (`withKnownIssue`; today
  it says "No preview for this format"), Task 120 stage step 2 (design §3).

The plugin's earlier runtime-contributed kind is gone with the runtime key: kinds are static.

### Counts

Production Swift lines at `a974c4d` and now: RelayBar 36,409 → 36,550; mobile 12,326 → 12,402; shared 13,262 →
13,599 (ReaderCore 1,054 → 1,391). Nothing a person sees or does changed; no `ux-parity.md` row changed.

### Checks run

- `./scripts/test.sh all` with warnings as errors, after each item: exit 0. Last run: shared 48 (Swift Testing) and
  108 (XCTest, 2 skipped), RelayBar 431 (38 skipped), ReaderKit 499 (17 skipped), mobile 121 in 3 suites with 1
  known issue (the stage step above). The Mac expected failure is recorded as `Expected failure` in
  `TestPluginMountTests` and counts as no failure. Both golden tests passed after every commit.
- `./scripts/test.sh parity`: 61 rows, 0 to fix; 2 definitions, 36/36 fixture cases.
- Release build of RelayBar (`xcodebuild … -configuration Release -destination "generic/platform=macOS"
  CODE_SIGNING_ALLOWED=NO build`) and the mobile app against the iOS Simulator SDK: both `BUILD SUCCEEDED`.
- `git diff --check`: clean.

Unproven here: the installed app, the interface check, the mobile UI tests on a simulator and a device, and the live
host. None was run, as this part changes nothing a person sees; the owner's install and interface check cover them.

## Work item 5, after the merge: one set of extension points

Branch `merge/plugin-kernel`, made from `refactor/unify-reader-plugins` at `8e6d4d5`.

### Part 1: the kernel branch picked

The ten commits `1f25eb1..feat/plugin-kernel` picked in order with their messages: `cc0edd1`, `7d6f221`, `4b2b686`,
`ff62122`, `6bb657b`, `923bdaf`, `4f52233`, `97bfed4`, `0d4a4f7`, `2591608`. Each conflict kept both sides:

- `ReaderComposition` init: the kernel's `init(runtime:at:)` and subtree mount, plus this branch's `plugins:` input and
  catalog; the kernel's private `plugins: PluginChoices` is named `pluginChoices`, beside the public `plugins`.
- `ReaderWindow`, `RelayBarComposition`, `ReaderTestHost`: the kernel's runtime, path, `preferences:` and choices
  publisher, plus this branch's `plugins:` (the test host's defaulting to the built-in plugins).
- `ReaderPreferences.validate()`: the kernel's loop over plugin settings' owners with this branch's rules (every limit
  above zero, a kind this build does not have kept as written, a known kind capped). `BuiltInKindsTests` reads the
  saved document; a 0-byte limit for an unknown kind equals its default and is not stored, which the test now says.
- Mobile `ReaderScreen`: this branch's bar control (`barControl`, `.pin`) drawing the kernel's file action entries.
- `LibraryStore+Search`: this branch's split by place (`searchSources(remote:reviewLibrary:)`) reading the kernel's
  search service.
- `ReaderMediaFeatures`: the kernel's metadata sources lookup with this branch's `isImage` from the kind.
- `LibraryStore`: the kernel's plugin choices publisher driving this branch's `activeAdditions` from the catalog, in
  place of the kernel's More Image Formats port observation (the addition is the catalog's).
- This record: the kernel's items 1 and 2 first, then item 5.

After the last pick: `./scripts/test.sh all` exit 0; parity 61 rows, 0 to fix; both golden tests pass and
`git diff 8e6d4d5 -- '*/Tests/Golden'` is empty; RelayBar Release and the mobile app for the iOS Simulator SDK both
`BUILD SUCCEEDED`.

### Part 2: one key per extension point

`ReaderContributions.swift` now holds only an `add(_:order:)` for an entry whose id is an open identifier; the
collector stand-in is gone, and `ReaderKeys` are the kernel's `ContributionKey`s. `ReaderKeys.ReaderChecks` and
`ReaderKeys.GalleryBoards` are removed: checks and boards are static values of `ReaderExtension`, and nothing gave
to those keys. The code says one way what a plugin brings: `ReaderExtension` carries its kinds, additions, Settings
rows, checks and boards as values; everything else is a contribution of the features it runs.

| Extension point | Key and contract type | RelayBar gives | Mobile gives | Still app-side, and what moves it |
|---|---|---|---|---|
| File viewers | `ReaderKeys.FileViewers`, `FileViewerDefinition` | none yet (the test-only plugin) | none yet (the test-only plugin) | RelayBar `ReaderServices.PreviewFormats` and `PlaybackFormats`, mobile `PreviewFormats`: the viewers themselves, until the viewer stage (design §3 step 2); RelayBar `RenderedFormats` (Notebook and Table Preview), the page's kinds (§3 step 5, after the stage) |
| Viewer views | `ReaderKeys.ViewerViews`, `ViewerViewContribution` | none yet | none yet | the stage's views (§3 step 2) |
| Page tools | `ReaderKeys.PageTools`, `PageToolContribution` | none yet | none yet | RelayBar `CommentStores`: comments become a page tool when the page session is the page tool host (§3 step 5, §4), which needs the stage |
| File actions | `ReaderKeys.FileActions`, `FileActionContribution` | none yet: its menus are written in the app until §5 | Open (`built-in-entries`), Pin/Unpin (`saved-files`), Delete… (`actions.remove`), Follow log (`pages.follow`) | none: mobile's own `FileActions` key and its `FileAction` types are gone |
| Search text sources | `ReaderKeys.SearchTextSources`, `SearchTextSourceContribution` | `documents` (`search.documents`), `pdf` (`search.pdf`), `prompt-search` at the root and in the remote realm | none | none: RelayBar's own key is gone. Mobile has no feature-given source: its file search reads document bodies in its host walk, budgeted across a pinned place and saved with it, and its Prompt Search is a document observer and a `prompt:` location |
| Details sections | `ReaderKeys.DetailsSections`, `DetailsSectionContribution` | none yet | none yet | RelayBar `MetadataSources` is the helper `DetailsInput.metadata` reads, not a section; the sections move with the image viewer (§3 step 4), after the stage |
| Typing fields | `ReaderKeys.TypingFields`, `TypingFieldEntry` | none yet | none yet | the comment field, with comments as a page tool (§4) |
| Kinds and additions | static on `ReaderExtension` (`FileKindDefinition`, `KindAddition`), read by `KindCatalog` | the built-in kinds and More Image Formats | the same | More Image Formats' node in each place now offers the extensions its addition declares, read from the catalog (`kinds.extensions(addedBy:)`); each app's `MoreImageFormats` service stays the signal its image format reads until More Image Formats is the image viewer's setting (§3 step 4) |

The keys left on one app's side are of two sorts. `PreviewFormats`, `PlaybackFormats`, `RenderedFormats`,
`MoreImageFormats` and `CommentStores` are read by a viewer or by the page, so none can move until the viewer stage
is built (design §3 step 2; the viewer steps 3 to 5 and comments as a page tool follow it). `MetadataSources` has
no ReaderCore contract of its own to join: it is the helper the details contract reads.

What changed to get there:

- Mac library search reads its sources from `ReaderKeys.SearchTextSources`. `LibrarySearchFeature` collects them
  and offers a `ReaderSearchPlace` (the sources, and the place's folder lender or host session). Each search makes one
  `LibrarySearchAccess` (ReaderCore's `SearchTextAccess`): it admits the files of a batch, lends their library folder
  for the batch, checks each file against its listing below that folder, reads with every folder between checked and
  no link followed, and gives a host's companion text without the sentences shown in place of an unreadable, oversized
  or binary companion. The stamp of a file is its listed content identifier as before, and Prompt Search's is the
  group stamp (the file's and its companions'), as before. `LibrarySearchTextSource`, `SearchTextRule`,
  `SearchTextRead`, `BatchedSearchTextSource` and `SearchBatchReader` are gone.
- Prompt Search's PNG reads used a 32 MiB scratch region per batch worker. Reads now go through the access, which
  keeps such regions for the search and lends one per read, taking it back when its bytes are dropped
  (`84ac503`). Nothing measured the speed before or after.
- `FileActionPlacement` gains `.mobileRow` (a tap on a row runs the first action placed there); `FileActionContext`
  gains `target` (the row's file or folder, or the file on show); `FileActionHost` gains `open`, `show(_:page:)`,
  `canRemove` and `remove(_:commit:)`. Mobile's folder rows, row menus and reader bar draw through
  `FileActionRegistry`; the menu keeps its order (the host's actions, then the app's). A question an action asks is a
  confirmation dialog; no mobile action asks one today.
- `ContractAdapterTests` reads the app's own search sources through an access of its own; its adapter copies of them
  are gone.
- The test-only plugin mounts through each app's plugins input as before, with the same single expected failure per
  app (Mac `TestPluginMountTests` line 55; mobile "No preview for this format"), both for the viewer stage.

Nothing a person sees changed beyond what the kernel branch changed (the Feature Map's nodes and edges).

### Checks run

- `./scripts/test.sh all` with warnings as errors, at `84ac503`: exit 0. Shared 48 (Swift Testing) and 147 (XCTest,
  2 skipped); RelayBar 431 (38 skipped); ReaderKit 500 (17 skipped, and the one expected failure above, counted as
  none); mobile 124 in 3 suites with 1 known issue (the stage step above). Each part 2 commit was built and its
  touched suites run before it was made.
- Both golden tests pass, and `git diff 8e6d4d5 -- '*/Tests/Golden'` is empty.
- `./scripts/test.sh parity`: 61 rows, 0 to fix; 2 definitions, 36/36 fixture cases.
- RelayBar Release (`-configuration Release -destination generic/platform=macOS CODE_SIGNING_ALLOWED=NO`) and the
  mobile app for the iOS Simulator SDK: both `BUILD SUCCEEDED`.
- `git diff --check`: clean.

Unproven here: the installed app, the interface check, mobile UI tests on a simulator or a device, the live host, a
person's tap on a mobile row, its menu and the reader's Pin through the new host (the iOS-only drawing code compiled
for the simulator SDK and was not run), and the speed of library search's reads before and after.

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
  300 ms targets. On the working branch the shared cache is `dcf99a3`, which on its own compresses the mobile texts and
  fails `FileSearchPerformanceTests`; `f2b05f2`, two commits later, keeps them uncompressed and passes (corrected in
  the review fixes below: this line first cited `e12cbb5` and `b9b90dd`, which are not on the branch).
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
- **6.4 Scheme handler** (`DocumentReview/DocumentSchemeHandler.swift`). The task map, stopping and
  cancelling, a failure hook, `SchemePolicy` (scheme, headers, meta policy, budget, response) and
  `DocumentResourceSource`. As first built, the request check and the budget stayed in each app and the policy's
  budget was read by nothing; the review fixes below moved both into the handler. RelayBar's renderer answers through a subclass that holds it weakly, in place of its weak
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

### The engines review's fixes

On `fix/seam-and-engines-review`, after the seam's fixes above.

1. **Scheme budget and resource source** (`bcac30a`). `DocumentSchemeHandler` now holds the app's `SchemePolicy`. It
   checks each request against the page's source (scheme, source host, no user, password or port, GET, and a path the
   source accepts through `DocumentResourceSource.path(of:)`), and reads every file through the source within
   `policy.budget`: a file asked for again counts once, a read may take no more than the bytes left, a new page
   (`beginPage()`) starts afresh. Gone: RelayBar's count and 64 MiB guards in `DocumentResources.data` and its request
   check in `DocumentRenderer`, and the mobile `DocumentScheme.response` with its count and byte checks. RelayBar's
   document read before the page is shown goes through the same budget, as it did. Kept as they were: each app's
   limits (128 files, 64 MiB), headers, status codes and content security policy. The mobile Markdown page, which had
   no budget, keeps none (`MobileScheme.markdownPolicy`). The refusal for an over-budget request is now the shared
   `PageBudgetExceeded` in both apps (the mobile app's was `URLError(.dataLengthExceedsMaximum)`); WebKit fails the
   request either way and neither app shows it. Tests: `DocumentSchemeHandlerTests.testThePolicysBudgetIsWhatLimitsAPage`
   (the same requests pass or fail as each budget says), `testARequestIsCheckedAgainstThePagesSourceBeforeItIsRead`,
   RelayBar's `SchemePolicyTests` and the mobile `theMobileSchemeKeepsItsPolicyAndPlainAnswers` (policy, headers and
   answers byte for byte).
2. **Find** (`752bc0a`). RelayBar's rule runs WebKit's own find only while the page has the bar. Test:
   `DocumentFindRulesTests`, which fails with the rule left open.
3. **Mobile speed** (`3739b43`, `ec1c42f`). Each document's text is folded in the task that read it. Test:
   `FileSearchPerformanceTests.testFileSearchAnswersQuicklyWhileTheFirstIndexReadsText` queries every few milliseconds
   while the first index reads sixteen 2 MiB documents; 90% of queries must take under 50 ms. Fixed: slowest 15–22 ms
   over six runs. Old code: 90th percentile 83 ms, failed.
4. **RelayBar speed** (`64f304c`). The page text for a library mark's line is decoded in a detached task again.
5. **Record.** Corrected above: the commits cited, and the shared cache's first commit failing the speed test on its
   own. `FileSearch.swift`'s comment now says the texts are kept uncompressed. Still untested, as before this piece: the
   mobile title fetch and `enrichmentCountsFileBytes`.

### Checks run on the branch

- `./scripts/test.sh all`: every package passed except one mobile Swift Testing test,
  `breadthFirstResumeAndDeferredSearch`, which missed its 3-second wait. RelayBar 523 (17 skipped) and 439 (38
  skipped), Composition 121 (2 skipped), mobile 124 Swift tests and 7 XCTest cases. During this run another session ran
  the mobile suite 50 times beside eight `yes` processes, at a load average of 28 to 49. The same test fails 2 times in
  14 in that session's tree, which has none of these changes. Alternating six runs with and six without the new
  speed test under that load, it failed in 2 with and 1 without, together with `listingYieldsToForegroundPage`, which
  that session also sees, so it does not come from these changes: under eight busy cores the index's background walk
  misses the test's 3-second wait. `webKitAssetCallbacksAndStop` missed its 2-second wait once in a full run under the
  same load and passed 15 times out of 15 on its own. Once the load ended, `./scripts/test.sh mobile` passed twice
  (124 Swift tests, 7 XCTest cases). Both deadline tests are left as they are for the session reproducing them.
- `./scripts/test.sh parity`: 0 rows to fix. RelayBar Release build and the mobile app for the iOS Simulator: succeeded.
  `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed. The scheme's answers to a real WebKit page, the
find bar over a PDF, "RelayBar is closing." and the Plugins window's wording on screen are unproven.

## Items 4 and 7: second round of review fixes

On `fix/seam-and-engines-review-2`, from `fix/seam-and-engines-review`. "Before" means `8e6d4d5`.

- **S1, mobile speed test** (`90811c1`). Found: the test asserted a wall-clock 90th percentile, which a loaded Mac can
  fail at random. Changed: `NameIndex` takes its folding step as a parameter (default: the same folding as before).
  `FileSearchPerformanceTests.testANameQueryIsAnsweredWhileADocumentIsBeingFolded` passes a fold that blocks its
  thread on a gate, waits until the fold is reached, sends a name query with the gate closed and requires the answer
  (the hit and "Indexing…"); folding on the index would leave the query waiting until a 120-second guard. The timing
  is kept as a printed figure only (`testMeasureNameQueriesWhileTheFirstIndexReadsText`); one run on this Mac: 176
  queries during the first index, median 0.16 ms, 90th percentile 10.9 ms, slowest 21.2 ms.
- **S2, deadline tests** (`90811c1`). `breadthFirstResumeAndDeferredSearch` now waits for the fixture to say the paused
  folder was asked for (`SearchFixture.waitUntilListed`), and `webKitAssetCallbacksAndStop` for the task's own finish
  or failure callback (`AssetTask.done`); each has only a 60-second guard against a hang. Runs: see Checks below.
- **S3, a deleted file in a second window** (`5527d3b`). Found: the removal guarantee held within one tree only. A
  second window's load asked before a delete and landing after it brought the file back; and `RemoteListings.clear()`
  forgot removals. `clear()` runs only from the client's `shutdown()`, while windows can still be open. Also found: a
  Refresh in one window set the folder aside for every window, emptying another window's folder, a regression from
  before, where each tree kept its own listings. Changed: every load registers the time it was asked
  (`RemoteListings.asking`, settled when its flight lands or is cancelled); a removal is kept while any load of its
  folder asked before it is in flight, also across `clear()`; a removal evicted past the cap raises a floor below which
  no older listing is shown; Refresh sets aside only that window's listing. Tests, written failing first:
  `RemoteListingsTests.testADeletedFileStaysOutOfASecondWindowWhoseLoadWasInFlight`,
  `testRefreshingInOneWindowLeavesAnotherWindowsFolderShown`,
  `testARemovalHoldsAcrossClearingTheListingsWhileALoadIsInFlight`, `testARemovalIsForgottenOnlyOnceNoOlderLoadIsInFlight`.
- **S4, the budget's words.** Found: the spec said an over-budget page fails with "Page resources exceed 64 MiB.".
  `read` passes the smaller of the file's limit and the bytes left as the source's limit, so the source refuses first,
  in its own words. Changed: [Composition](../system-specs/shared/composition.md#shared-engines) names each source's
  words and calls the handler's sentence a backstop. No code changed.
- **S5, one gate** (`60e3725`). Changed: `RemoteCallGate.pass` is the one entry: it waits untimed for room in the lane,
  then races the call against the deadline on an injected clock. Kept: 75 seconds for a listing and the home folder,
  180 for other calls, none for transfers, two reads and one listing at once, and the broker's four calls. Tests on a
  `ManualClock`, with no sleeping: `RemoteCallGateTests` (both deadlines, queued time untimed, no deadline for a
  transfer).
- **S6, a ninth host** (`ea48ee0`). Before: with eight services and a call running, a ninth host was refused with
  "Remote viewer is busy. Retry shortly."; with no call running all eight were retired and the ninth was served. After
  the reorganisation a ninth started past the limit when every master was held. Now: an idle master is replaced (the
  least recently used), so a ninth is served while other work runs, a change a person can notice; with all eight held
  or starting the new host is refused in the same words with the reason `busy`, and nothing is started. Through the
  broker at most four calls run, so all eight held cannot arise there today. Tests on the real SSH session type with
  the fake `ssh`: `SFTPRemoteFileServiceTests.testWithEveryMasterHeldANewHostIsRefusedAsBusyAndServedOnceOneIsReleased`;
  through the broker: `ReaderHostLifecycleTests.testAHostTheSSHSessionHasNoRoomForIsRefusedAsBusy`.
- **S7, idle masters across steps** (`ea48ee0`).
  `SFTPRemoteFileServiceTests.testAFetchKeepsItsMasterAcrossItsStepsAndUnheldStepsReconnectAfterAnEviction`: a fetch
  holds its master across its steps while other hosts come and go, and an unheld master evicted between steps is
  connected again.
- **S8, "RelayBar is closing."** (`2f2f1bc`). Before: the words appeared at once when RelayBar stopped the broker, which
  told each open session it had ended; no call was needed. After the reorganisation they appeared only once a call
  was refused. Now: when RelayBar withdraws the session while the reader is not stopping, the link says "RelayBar is
  closing." at once. Test: `RemoteCompositionTests.testRelayBarWithdrawingTheSessionIsShownAtOnceInItsWords`.
- **S9, "Connecting…"** (`66d91ca`). Before: "Connecting…" was the link's message only while its first catalog probe ran,
  answered from RelayBar's own records in milliseconds; a person could see it only as the detail of a failure in that
  moment. With no session, "Remote folders are unavailable.". Now: the link says "Connecting…" while it waits for its
  session and "Remote folders are unavailable." when RelayBar offers none. Tests: the S8 test records the states
  (unavailable, connecting, connected); `testASessionRelayBarEndsIsShownInRelayBarsWords`.
- **S10, layers** (`e0f2be8`). Removed: `ComposedRemoteAccess` and `RemoteAccessFeature` (the session feature offers
  `RemoteAccess`, so each document read is its own work and drains before the client shuts down; the link answers the
  renderer); `validSource` in the client's `home`, `list`, `upload` and `download` (the source is RelayBar's own catalog
  value, built only in `RemoteFileBroker`; the path checks stay); `LocationRecord` (`RemoteLocation` is `Codable` with
  `openedAt`, same JSON keys). Not removed: the broker's ISO-8601 formatting (`RemoteFileBroker`, `modified`). It is the
  "Remote modified" text the image info panel shows for a host without Python, the same text build 44 showed, and the
  cache key's version for an entry with no fingerprint. The parse back to a date was already gone (`HostEntry.date`).
  Build 44's saved folders: `testHostsAndFoldersSavedByEarlierBuildsStillLoad`, with a folder saved without
  `openedAt`.
- **S11, untested shared behaviour** (`9e1c9cf`). `WebsiteTitleTests.aWebsiteTitleComesOnlyFromAWholeSuccessfulHTMLAnswer`
  (mobile, loopback fixture): a 2xx HTML title is named; a redirect is not followed; a 404, a non-HTML answer, a body
  cut short and a title carrying the app's user-agent token name nothing; the user agent is sent.
  `DocumentPageBuilderTests.testEnrichmentCountsTheFileBytesOnlyWhenAsked`: a Markdown file whose text is at the limit
  with a byte order mark is enriched when the text is counted (RelayBar) and plain when the file is (mobile). Both
  pin what the code did before; neither file changed since then.

### Checks run (second round)

- S2, mobile suite under load (`swift test` in `Apps/RelayBarMobile`, off screen, while the RelayBar Release build ran
  again and again beside it, load average 13 to 30). First set, 50 runs: 48 passed. Neither of S2's tests failed;
  the two failures were two other tests: `selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied` (its WebKit
  selection was not reported within a 6-second limit) and `switchingDataSaverChangesWhatItsPageNames` (`readers` and
  `search.files` reload once `files` offers again, after `settle`'s 50 ms quiet moment). One run of a second set also
  failed `testFileSearchRespondsAtTheNameAndDocumentLimits`, whose 100 ms median was wall-clock time (median 101 ms).
  Root cause in each: a wall-clock limit on work a loaded Mac delays; nothing in the product. Changed: the review
  test waits for the comments script's attach and then for the selection; the plugin test waits for every node the
  page names to load again, then settles and compares for equality as before; the limits test holds the same budgets
  to the processor time the process spends per query (54 ms and 52 ms median here) and prints the wall-clock time;
  the waits in `listingYieldsToForegroundPage`, `ReaderFindTests.until` and the service browser test keep only a
  60-second guard. Second set with these changes, 50 runs under the same load: 50 passed.
- RelayBar Release build: succeeded (20 times as the load above). Mobile app for the iOS Simulator: succeeded.
- `./scripts/test.sh all`, warnings as errors: passed. Transport 54 and 48 Swift tests; Composition 121 (2 skipped) and
  59 (2 skipped); RelayBar 441 (38 skipped) and 529 (17 skipped), with the one expected failure
  (`TestPluginMountTests`, the stage step); mobile 125 Swift tests with the one known issue (the same step) and 8
  XCTest cases; WebViewCheck passed. A first run had `RemoteCallGateTests.testTimeQueuedInALaneDoesNotCountTowardTheDeadline`
  fail once: the gate starts a call and its timer together, so the test saw the timer before the host double had
  recorded the call. The tests now also wait for the double's own record (`Silent.waitUntilAsked`); 10 runs of the
  suite on its own then passed. `./scripts/test.sh parity`: 0 rows to fix. Both `Tests/Golden/viewer-answers.jsonl`
  files unchanged. `git diff --check` clean.

Not exercised in a running app or against a live host: nothing was launched or installed and no real host was used.
"Connecting…", "RelayBar is closing.", the busy refusal for a ninth host, a second window's folder after a delete or
a Refresh, and a website title in the mobile service browser are proven only by tests.

## Joining the kernel and the seam

Branch `merge/kernel-seam`, from `fix/kernel-review-3` (head `6175f95`), with
`fix/seam-and-engines-review-2` (head `441aa83`) brought in by one merge, `9108fe0`; both lines start at `8e6d4d5`.
Then `823dccc`.

### Conflicts and how each was resolved

- `Packages/AppComposition/Package.swift`: the `RemoteFileProtocol` target is gone (the seam moved it into RelayBar's
  `RemoteHostContracts`); `AssetGrouping` and the composition tests keep the kernel's `ReaderCore` dependency.
- `ReaderComposition.swift`: the kernel's shape (the app's runtime and a path, a `SubtreeMount` the reader sets itself,
  `ReaderPreferences` and the app's plugin choices) with the seam's session (no connector, link argument, fixed
  session or `ComposedRemoteAccess`; the renderer reads through the link; a fixture node in place of `relay.link`; the
  link told when the reader stops). The two lines disagreed on who sets the tree: on the seam line the reader asked
  RelayBar to set its whole tree, which then read `wantsRemoteSession` to add `reader/host.session`; on the kernel line
  the reader sets only its subtree. Both hold now: the reader publishes each change of `wantsRemoteSession`
  (`remoteSessionWants`), raising it before its subtree gains `relay.link` and dropping it after `relay.link` has gone
  (on stop, after its subtree has unloaded, then waiting for the runtime to settle so the broker session closes too).
- `RelayBarComposition.swift`: `reader/host.session` stays while the reader asks for a session; the reader's features
  are no longer listed in RelayBar's tree. RelayBar sets its tree again at once on each change of the wish.
  `ReaderSession` is made the kernel's way, without a connector (`ReaderWindow.swift` likewise).
- `ReaderRemoteHelper.swift`: the kernel's `ReaderCore` and `ReaderKit` imports, `RemoteHostContracts` in place of
  `RemoteFileProtocol`.
- `RemoteComments.swift`: needs the seam's `SessionReview` and gives its store to the kernel's `CommentStores`.
- `ReaderPromptSearch.swift`: the kernel's source, the seam's import.
- `LibraryStore.swift`: search sources followed through the kernel's search place; a remote library's end watched on
  the seam's `SessionLibrary`.
- `ReaderTestHost.swift`: the seam's host owns the runtime and offers RelayBar's side; the reader mounts itself at the
  root with its plugin choices, as on the kernel line; the host sets its own part again on each change of the wish.
- `SearchTestSupport.swift`, `PDFViewerTests.swift`, `ViewerAnswersGoldenTests.swift`: imports. The kernel line's tests
  that built `FixedRemoteSession(PartialRemoteSession(…))` build the seam's `SessionDoubles(…)` (no assertion
  changed), and `SearchText.swift` imports `RemoteHostContracts`.
- `FileSearchTests.swift`: the seam's wait on the fixture's listed signal; the two polls keep the kernel's form under
  the one-minute limit.
- `MobileTests.swift`: both sides' additions kept (the kernel's build 44 preferences test and `TestActionHost`; the
  seam's mobile scheme policy test).
- `ReviewWriteTests.swift`, `SchemeHandlerTests.swift`: the seam's waits on the page's and the task's own signals,
  inside the kernel's one-minute limit. `WebServiceTests.swift`: the kernel's loop under its limit.
- `composition.md`: the kernel's root, media nodes, comments and plugins; the seam's session, contracts, fixtures and
  remote realm; and how the wish for a session reaches RelayBar's tree.
- This record: every section of both sides, in work-item order.

### What the cross-checks found

- **Kernel rules over seam code.** The plugin-name scans (RelayBar, mobile, shared) and the plugin-choice-read scans
  pass on the joined tree; they read every folder under `Apps/RelayBar/Sources`, `RemoteHostContracts` included.
  Nothing to change.
- **Seam contracts over kernel code.** The reader's targets cannot import RelayBar; the only reader code that names
  `RemoteHostServices` is the seam's session feature. The kernel's new code reaches a host through the reader's
  session keys (`MediaSource`'s `ReaderRemoteMedia`, `SessionFiles`, `SessionReview`), and the checks on a host's
  companion text (unreadable, oversized, binary) stay in `SearchText.swift`. The kernel's change to RelayBar's helper
  (its image extensions from the mounted plugins' catalog) is on RelayBar's side of the seam.
- **Moved features.** Remote metadata (`HelperMetadataFeature`, now a `MetadataSources` contribution), thumbnails,
  originals, search on a host (`ReaderSearchPlace` over `MediaRemoteAccess`) and cached listings
  (`RemoteFolderIndex.cachedListings` over the seam's shared `RemoteListings`) run on the seam's versions. None of
  `RemoteFileProtocol`, `RemoteFileHost`, `HostSessionFailure`, `RemoteSessionServing`, `RemoteAssetServing`,
  `ReaderServices.RelaySession`, `ComposedRemoteAccess`, `RemoteAccessFeature`, `FixedRemoteSession`,
  `PartialRemoteSession`, the reader's `HostFixture`, `RemotePathLoadResult`, `loadPath`, `latestListings`,
  `ReplyRace` or `prepareOriginal` is in the tree. Two kernel files still imported `RemoteFileProtocol` and the kernel's
  tests still built the fixed session; both changed in the merge.
- **Clock waits.** Comparing each side's removed timed lines with the joined tree: two 60-second deadline loops the
  kernel line had dropped from the mobile `FileSearchTests` came back from the seam side; `823dccc` removes them, each
  test keeping its one-minute limit as its only guard. No other timed line either side removed is back.
- **Found by the first run.** `ReaderHostTests.testTheReaderMountedAndUnmountedFiftyTimesLeavesNothingBehind` failed:
  RelayBar's subscription to the reader's wish held the reader. `823dccc` holds it weakly and drops the subscription
  with the reader; the test passes in every later run.

### Checks

`./scripts/test.sh all`, warnings as errors, after `823dccc`, three times (counts identical each run): transport 48;
shared 161 (2 skipped); RelayBar `RelayBarTests` 448 (38 skipped), `ReaderKitTests` 545 (17 skipped) with its one
expected failure (`TestPluginMountTests`, the stage not yet showing the test plugin's viewer); mobile 154 Swift tests
with its one known issue (the same step), 8 XCTest cases, and `WebViewCheck` passing; script tests 9. The first run, on
`9108fe0`, failed only the leak above. `./scripts/test.sh parity`: 0 rows to fix. RelayBar Release build and the
mobile app for the iOS Simulator: succeeded. Both `Tests/Golden/viewer-answers.jsonl` files are byte-identical to
`8e6d4d5`. `git diff --check`: clean.

Not exercised in a running app: nothing was launched or installed. Remote folders appearing and going as Show remote
folders is switched, "RelayBar is closing." on quit, and the Plugins window's wording are unproven on screen.

## Item 8: the store in parts (steps 1 to 5)

Branch `feat/store-parts`, from `merge/kernel-seam` (`abf0cea`).

### The third seam review's findings (T1 to T6)

- **T1, a shared listing limit emptied another window's folder** (`cca1507`). Each tree's shown listings are now held
  for that tree (`RemoteListings.Folder.shown` by viewer, each with its own last use), and trimming evicts only what no
  tree shows, or a tree's own least recently used folders past its limit; with n trees at most (n+1)×512 folders and
  (2n+1)×20,000 files are kept. Covered by `ListingsAcrossTreesTests.testAnotherTreesWorkNeverEmptiesAFolderATreeShows`
  and `testWithSeveralTreesTheListingsKeptStayBounded`; against the old `RemoteListings` the first failed (the other
  window's `/a` was gone after 200 loads).
- **T2, a file removed in one window stayed in another window's search, counts and Previous and Next** (`cca1507`).
  A removal goes to every tree of the host (`RemoteListings.observe`, `RemoteFolderIndex.onRemoval`); the store takes
  the files out of `photos` and the search results and moves the selection on, as after its own delete. A load asked
  for before a removal hands its listing back without the file (`leavingOutRemovals`). Covered by
  `testARemovalInOneTreeReachesEveryTreeOfTheHost`, `testALoadAskedBeforeARemovalHandsBackTheListingWithoutTheFile` and
  `testAFileDeletedInOneWindowIsLeftOutOfAnotherWindowsGridSearchAndNavigation` (two stores over one host); against the
  old code the second window's grid, counts, Next, Previous and search still had the file.
- **T3, the fold test hung instead of failing** (`9b008ae`). The query runs in its own task and the test takes its
  answer or nothing at a 120-second guard. With the fault put back (the fold on the index's actor) the test failed at
  the guard ("the query was not answered while a document was folded") instead of hanging; without it, it passes in
  0.16 s.
- **T4, the queued-lane test could pass under its fault** (`9b008ae`). It now waits for the gate's own word that the
  call is queued (`RemoteCallGate.waitUntilQueued`) before moving the clock, and fails rather than waits when the
  timer count is wrong. With the fault put back (the timer started before queuing) it failed with "The queued
  listing's time was counted: 3 timers".
- **T5, a delete refused because every connection was in use read as "not deleted"** (`08000f9`). The refusal before
  anything is sent is passed through as `connectionsInUse`, and the broker turns it into "Remote viewer is busy. Retry
  shortly.", the words read at `8e6d4d5` before the session kept a master per host. Covered by
  `NoPythonHostTests.testADeleteWithNoConnectionToSpareIsRefusedAsBusyBeforeAnythingIsSent` and the both-masters-held
  case of `RemoteFilesTests`.
- **T6, could "Connecting…" stay forever?** Yes, traced: `ensureStarted` waits on `runtime.settled()`, and a feature
  whose load never returns while it is wanted keeps the runtime busy, as a wanted load is never made stuck. `625b60b`
  bounds the wait at 20 seconds; past it the state is the unavailable message and the call fails. Covered by
  `RemoteLinkConnectTests` (a start that never returns, a feature that never lands, a start that fails).

### The parts

Each part is an `ObservableObject` under `Apps/RelayBar/Sources/ReaderKit/Store/`, attached by the store at the end of
its `init` (`LibraryStore+Parts.swift`), its change notice sent on as the store's. It reaches the window through a
protocol the store conforms to and other parts through protocols they conform to, all held weakly; work it runs on
the window's scope holds the store while it runs, as before.

| Part (lines) | Owns | Needs of the window | Needs of other parts |
|---|---|---|---|
| `Transfers` (484) | `transfer`, `transferID`, `transferTask`, `transferRetry`, `panels`, `revealInFinder`, `isExporting`; `canExport`, `canExport(_:)`, `transferFolder`, `canUpload`, `canDownloadFolder`, `canDownloadFolder(at:)`, `uploadFile`, `upload`, `downloadFolder`, `exportRemote`, `exportFile`, `exportSelected`, `export(_:to:)`, `cancelTransfer`, `retryTransfer`, `dismissTransfer`, `stop`; the types `FileTransfer` and `ReaderPanels` | whether it may act, where the library is and what is selected, to list a folder again and select the uploaded file, notices and errors (`TransfersContext`) | the shared busy state, held while a copy runs (`FileMutations` as `FileOperationState`); whether the folder on show is being read (`LibraryScans` as `ScanActivity`) |
| `FileMutations` (409) | `isFileOperation`, `operationProgress`, `operationTotal`, `operationTitle`, `fileActionFailures`, `fileActionSummary`, `pendingDeletion`, `deletionHidden`, `remoteDeletionDelay`, `deletionClock`, `announce`; `canDelete`, `canDelete(_:)`, `canArchive`, `deleteTitle`, `deleteHelp`, `groupedActionHelp`, `canUndoTrash`, `undoTitle`, `undoCount`, `deleteSelected`, `deleteSelection`, `deleteFile`, `archiveSelected`, `archiveSelection`, `remoteAction` (both), the remote Delete's wait and Undo, `undoTrash`, `restoreLastTrash`, `cancelFileOperation` | the selection and library, to take removed files out of `photos` and move the selection on, the folder tree, notices (`FileMutationsContext`) | an export to wait for and a failed strip to clear (`Transfers` as `TransferActivity`); removed files out of the results (`LibrarySearchState` as `SearchRemoval`); the read on show, ending and restarting the Subfolders scan, opened times (`LibraryScans` as `ScanControl`) |
| `LibrarySearchState` (358) | `search`, `searchText`, `searchProvider`, `searchResultsCache`, `shownResultRevision`, `searchTextSources`, `resultToken`, `openedSearchResult`, `searchFocusRequests`, `searchResultsFocusRequests`, `hostNames`, `namesRevision`, `namesIssue`, `fetchingNames`, `namesRefresh`, `namesRequest`; `searchQuery`, `isSearching`, `isSearchAvailable`, `searchResults`, `searchResultCount`, `searchRevealRequest`, `searchSummary`, `searchRootLabel`, `searchMarks`, `setSearchQuery`, `clearSearch`, `focusSearch`, `focusSearchResults`, `openSearchResult`, `searchFiles`, `searchSourcesChanged`, `endSearchForNewLibrary`, `dropFromSearch`, `invalidateQuickNames`, `prepareQuickOpen`, `maintainQuickIndex` | the library and its files, the filters and pins the results pass through, to open a result's file (`LibrarySearchContext`) | the busy state and what a remote Delete hides (`FileMutations` as `DeletionVisibility`); the whole-library scan, its index and progress (`LibraryScans` as `SearchScans`) |
| `LibraryScans` (662) | `localIncludesSubfolders`, `remoteIncludesSubfolders`, `isScanningSubfolders`, `scannedFolderCount`, `subfolderScanIssue`, `libraryScan`, `scanIndex`, `isScanning`, `scanGeneration`, `remoteTask`, the local scan's task, token, inbox, stale and loose folders, limits and timings, the remote scan's task and generation, `scanAttempts`, `wholeScanRootID`, `pendingScanRefresh`, `scanRefreshTask`, `folderBaselines`, `openedTimes`, `tracksChanges`; `includesSubfolders`, `endScan`, `requestLibraryScan`, `scanIfNeeded`, `setIncludesSubfolders`, `stopSubfolderScan`, `cancelRemoteScan`, `startRemoteScan`, `endLocalScan`, `endScanForFileChange`, `scanFoldersChanged`, `isChanged`, `loadChangeState`, `recordListing`, `recordRemoteBaselines`, `holdOpened`, `forgetOpened` | the library and folder on show, its trees, to add a batch to `photos` and keep the selection valid, to mark a library unavailable (`LibraryScansContext`) | the busy state (`FileMutations` as `FileOperationState`); whether a search is active, and to tell it the files changed (`LibrarySearchState` as `ScanSearch`) |

Where the code and §7.2's table differ:

- **Added beyond the table.** `Transfers`: both `canExport`s, `exportFile`, `exportSelected` and the two types.
  `FileMutations`: the remote Delete's wait (`deletionHidden`, `remoteDeletionDelay`, `deletionClock`), `announce`,
  and the enabled states and titles of the commands. `LibrarySearchState`: `searchTextSources`, `shownResultRevision`,
  `isSearchAvailable`, `searchRevealRequest`, `searchSummary`, `searchRootLabel`, `searchMarks`. `LibraryScans`:
  `scanAttempts`, `wholeScanRootID`, the scan-refresh state and the change tracking (`loadChangeState` to
  `forgetOpened`).
- **Kept in the store, against the table, as the window's own work.** `reconcileRemoval` and `removedElsewhere`
  (they move the selection); `openSearchFile` (it opens any file in its folder for Quick Open, the start page, links
  and results; the part gives it `beginOpening` and `isOpening`); `quickOpenStatus` and `quickOpenRows` (the palette's
  rows, which read the part); `localTreeSubscription` and `remoteTreeSubscription` (they pass a tree's changes to the
  views; §7.3 step 7 replaces them with `folderIndex`); `refresh`, `refreshLocal`, `reloadAfterFileChange`,
  `reloadArchive` and `loadRemoteArchive` (they open the location again through its tree); `appendScanFiles` (the
  store's list caches); the hosts' methods that were in `LibraryStore+Transfers.swift` (now `LibraryStore+Hosts.swift`).
- **Renamed.** The search's state value, which had the name the table gives the part, is `LibrarySearchStatus`.
- **What the store asks a part to do.** It calls named methods rather than setting a part's state: `transfers.stop`,
  `searchState.invalidateResults`, `beginOpening`, `isOpening`, `finishPreparation`, and on `scans`
  `forgetLibraryScan`, `forgetLocalScanForHost`, `clearSubfolderProgress`, `forgetChangeState`, `markOpened`,
  `resetRemoteIncludesSubfolders`, `setReading`, `trackRemoteRead`, `noteLooseFolder`, `folderListed`,
  `applyLocalIncludesSubfolders`, `cancelReads`, `joinRemoteRead`, `joinRemoteScan`.

`FolderIndex` (step 1, `13800d2`, `Services/FolderIndex.swift`, 98 lines): both trees conform; `place`
(`LibraryPlace`), `capabilities` (`FolderIndexCapabilities`: Trash or Delete after a delay, copies through the host,
scanning on this Mac, watching for changes), `rootFolder`, `revision`, `changes`, `expandedFolders`, `loadingFolders`,
`error(at:)`, `setExpanded`, `reveal`, `cachedFiles(at:)`, `list(_:force:)`, `reviewLibrary`, `limitedHost`, `stop`,
`shutdown`. `store.folderIndex` is the open library's tree, so each `isRemote` branch can ask it instead (step 7).
Covered by `FolderIndexTests`.

### No forwarding

The views, menus, `InterfaceCheckDriver`, the Settings window and the tests use the parts directly; no member of
`LibraryStore` only forwards to a part. `StoreForwardingTests.testTheStoreDeclaresNoMemberThatOnlyForwardsToAPart`
reads every `LibraryStore*.swift` file and fails on a computed property, a get-and-set pair or a method whose whole
body reads, sets or calls one part's member; its own tests check that it finds each shape and leaves a member that does
more. With `public var isExporting: Bool { transfers.isExporting }` and `public func deleteSelected() {
mutations.deleteSelected() }` put back in the store, it failed and named both.

### Lines

`LibraryStore*.swift`, counted with `wc -l` from the files at `abf0cea` and now:

| | Before | After |
|---|---|---|
| `LibraryStore.swift` | 2,071 | 1,699 |
| `+Back` | 231 | 173 |
| `+RowActions` | 419 | 133 |
| `+Scans` | 430 | 93 |
| `+Search` | 119 | 47 |
| `+Transfers` / `+Hosts` | 399 | 74 |
| `+Window` | 45 | 45 |
| `+Parts` | | 25 |
| Total | 3,714 | 2,289 |

The four parts add 1,913 lines and `FolderIndex.swift` 98: 488 more than before in all, the context protocols, their
comments and the named methods above.

### What stays in the store, for the viewer-stage builder

- **Viewer stage:** `showsDocumentInfo`, `showsDocumentOutline`, `showsMediaInfo`, `infoFlag`, `showsInfo`,
  `toggleInfo`, `documentRevision`, `selectionMissing`, `missingPreview`, `originalPreview`, `isLoadingOriginal`,
  `originalTask`, `metadata`, `metadataTask`, `metadataGeneration`, `metadataReaderChanged`, `playback`,
  `playbackReady`, `preview(_:)`, `prepareSelection`, `loadMetadata`, `noteDisplayed`, `loadOriginal`,
  `togglePlayback`, `cancelVideoFetch`, `exceedsViewingLimit`, `hasNoPreview`, `hasNoPreviewOnceShown`,
  `decidedOnceShown`, `exportIfNoPreview`, `documentRenderer`, `documentLocation`, `documentPath`,
  `setShowsDocumentSource`, `openDocumentLink`, `refuseLink`, `findsText`, `revealFind`, `showsSearchableDocument`,
  `canOpenSelectedInDefaultApp`, `openSelectedInDefaultApp`, `showMissingFile`.
- **Workspace:** the library and its place (`photos`, `rootFolder`, `rootURL`, `rootName`, `activeRootID`,
  `rootUnavailable`, `localFolders`, `remoteFolders`, `folderIndex`, `remoteSource`, `remotePath`, `remoteError`,
  `isRemote`, `isLimitedHost`, `hasRemoteAuthority`), opening and closing (`openRoot`, `openRecent`, `activate`,
  `openRemote`, `openRemotePath`, `addPath`, `openPrepared`, `closeLibrary`, `makeUnavailable`,
  `resetRemoteSession`, `remoteWasWithdrawn`, `refresh`, `refreshLocal`, `reloadAfterFileChange`, `reloadArchive`,
  `loadRemoteArchive`, `installDirectory`, `installLocalTree`, `appendScanFiles`, `removedElsewhere`), selection and
  navigation (`selectionID`, `batchSelection`, `isSelecting`, `selectedFolderPath`, `revealedFolder`,
  `folderIsSelected`, `select`, `selectFile`, `selectFolder`, `showFile`, `navigate`, `updateGridSelection`,
  `ensureValidSelection`, `clearSelection`, `reconcileRemoval`, `openSearchFile`, `openCompanion`, `inspect`,
  `openViewer`, `escape`), the lists and filters (`visiblePhotos`, `folderPhotos`, `listed`, `filter`,
  `fileTypeFilter`, `showsSidecarFiles`, `favorites`, `kindCounts`, `folderFileCount` and their caches, `scopeChanged`,
  `displayed`, `activeAdditions`), modes and layout (`viewMode`, `isFocusMode`, `thumbnailWidth`,
  `showsFolderOutline`, `gridScrollPositions`, full screen and focus), the start page, Quick Open and Add Path
  (`showsOpenChooser`, `startPageCoversLibrary`, `remoteLocations`, `remoteHosts`, `removableHosts`,
  `recentFolders`, `quickOpenRows`, `quickOpenStatus`, the hosts' methods), Back (`+Back.swift`), the window
  (`+Window.swift`, `isWindowShown`, `shutdown`), notices (`notice`, `showNotice`, `performNoticeAction`,
  `dismissNotice`), preferences and the feature observations, and the four parts.

How the next two would be cut: `ViewerStage` takes the viewer list above with §3 step 2 and reaches the workspace for
the selection (`selectedPhoto`, `selectionID`, `viewMode`) through a context as the four parts do; `selectionMissing`
and `missingPreview` are written by `installDirectory` and `validateSourceAvailability`, which then call named methods
on it. `LibraryWorkspace` is what remains, with the parts held by a store that only builds and wires them; the open
paths (`activate`, `openRemote`) are its largest methods and step 7's `folderIndex` replaces their `isRemote`
branches.

### Observation

`StoreObservationTests` counts the change notices a view of the store receives for thirteen actions (select, the kind
filter, clearing filters, select mode, search, focusing the search, clearing it, Subfolders on and off on a host,
Delete, Undo, an upload that fails, Dismiss). The counts were recorded by the same test against the store before the
split (at `625b60b`, three runs, identical) and are equal after it.

### Checks

- `./scripts/test.sh all` exits 0 with warnings as errors: ReaderKit 561 tests (17 skipped), RelayBar 449 (38
  skipped), the mobile app's Swift Testing run 154 tests with its one known issue (`TestPluginMountTests`), every other
  package and the 22 script tests with no failure.
- `./scripts/test.sh parity` exits 0: 2 definitions, 36/36 fixture cases, 0 rows to fix.
- Both golden `viewer-answers.jsonl` files are byte-identical to `8e6d4d5`.
- The RelayBar Release build (`generic/platform=macOS`, no signing) and the mobile app's iOS Simulator build succeed.
- `git diff --check abf0cea` is clean.
- Nothing was launched: the parts were not exercised in a running app on screen.

## Item 8: review fixes

Branch `feat/store-parts-2`, from `feat/store-parts` (`c4e7597`). The store review's rulings H1 to H9, in the order
it set: H1 and H2 with their failing tests first, then H9, H8, H3, H4, H7, H5 and H6.

### H1 to H9

- **H1, a file removed in another window came back through a running Subfolders scan** (`487eb13`). The scan kept
  its own list and each snapshot replaced the window's files. Every list of a host's files a person can see or pick
  from is now read through one rule, `RemoteListings.leavingOutRemovals`, which leaves out a file removed after the
  listing it came from was asked for: the window's files, a scan's snapshots, search results and Quick Open's names.
  `RemovalsAcrossWindowsTests.testAFileRemovedInAnotherWindowDoesNotComeBackThroughARunningSubfoldersScan`, written
  first, failed against the old code (B's grid held `x.md`, its count was 4, search, Quick Open and Previous and Next
  had it) and passes; `testAFileCreatedAgainAtARemovedPathShowsOnceAListingAfterTheRemovalBringsIt`,
  `testAScanDropsARemovedFileItHeldEvenAfterTheRemovalIsForgotten` and
  `testTheRuleComparesWhenEachListingWasAskedForWithWhenTheFileWasRemoved` cover the other readers.
- **H2, and through Quick Open** (`487eb13`). The cached host names are read through the same rule, by when the host
  named them. `testQuickOpenInAnotherWindowNoLongerOffersAFileRemovedThere`, written first, failed against the old
  code and passes.
- **H3, the parts were one object in five files** (`647f954`). One busy state, `FileWork`, held by all four parts;
  parts report what happened (`filesRemoved`, `selectAfterChange`, `scanListed`, `subfoldersTurnedOff`, `scanFound`,
  `scanSkippedFolders`, `scanBuiltTree`, `showError`) and the store changes its own state; LibraryScans has no link to
  search (the search tells it when a search starts or ends, and it publishes `finishedLibraryScans`); named
  operations replace the store's reach into internals (`offersUndo(on:)`, `cancelRemoteRead`, `endScanForClosing`,
  `isSearchActive`, `filesChanged`, `searchAgain`, `restartSearch`, `endSearch`, `foundFiles`, `prepareForSearch`);
  Quick Open's rows are in LibrarySearchState; no `context!`. Kept in the store, one reason each: `reconcileRemoval`
  moves the window's selection; `removedElsewhere` takes files out of the window's own list and selection;
  `openSearchFile` opens any file of the library, for Quick Open, the start page, links and results alike;
  `appendScanFiles` keeps the window's list caches; the hosts' methods serve the start page and Add Path, not a part.
  A fault was fixed that this piece's own first round had brought in, not one found in `8e6d4d5` (it was not there):
  a remote Delete or Archive of one file dropped every other file's
  opened time (`trackingKeys` read the window's files instead of the files it was given); covered by
  `ReviewAidsTests.testDeletingOrArchivingOneFileLeavesTheOtherFilesOpenedTimes`. `PartsAloneTests` (`f061608`)
  builds each part alone against a fake context and fakes of its links: what it answers with nothing selected, that
  it tells its links (the search tells the scans, an operation beginning dismisses a failed transfer, a file
  operation holds the search back), that no panel or Finder is asked for, and that a call after the window is gone
  does nothing.
- **H4, `FolderIndex` hid nothing** (`88cfe3c`, `76794d7`, `9ac43d0`, `780b9cd`). The index gained what a caller
  asks of a place (`contains`, `isTopOfDisk`, `childFolders(at:)`, `rootLabel`, `searchListings`, `listedFolderNames`,
  `foldersListed(since:)`, `filesRemoved`; capabilities `changesThroughHost` and `readsThroughHost`), and each part
  was moved onto it, one commit per part with the full suite run. `PartBoundaryTests` fails on `isRemote`,
  `remoteFolders`, `localFolders` or either tree's type in a part or in Quick Open's part extension, with self-tests.
- **H5, views observed only the store** (`3dabda5`). See Observation below.
- **H6, the forwarding check read only `Store/LibraryStore*.swift`** (`db26401`). It now reads the class and every
  `extension LibraryStore` in every source file, and catches subscripts, calls and subscripts inside a chain, and a
  forward changed only by `!`, `?? literal`, `== literal` or `!= literal`; its self-tests check each shape and that a
  member doing more is left alone. It finds no forward in the sources.
- **H7, per-kind code in a part** (`5cfb5d3`). `FileKindDefinition.assetNoun` (in the shared catalog) says which
  kinds Archive and Delete act on and what to call them; RelayBar's image, video, Markdown and HTML kinds declare
  it. FileMutations asks the catalog instead of `AssetCompanionNames.isPrimary`, and builds both help sentences from
  it. `AssetNounTests` checks, over every extension of both catalogs, that the catalog answers as `isPrimary` did,
  and that the nouns are "image or video" and "images, videos, Markdown and HTML"; `FolderBrowsingTests` checks the
  sentence word for word. `PartBoundaryTests` fails on a kind's name in a part, with self-tests.
- **H8, "Connecting…" was cut off at 20 seconds** (`466f45f`). The wait ends when the start has ended and the
  runtime has settled, or when the session arrives; only a start that stops moving (no feature status change for 20
  seconds) or fails ends it early. A session that arrives after "Remote folders are unavailable." loads what was
  waiting for it with no Retry (`LibraryStore.sessionArrived`). `RemoteLinkConnectTests`, on a hand-moved clock:
  `testASlowStartKeepsConnectingUntilTheSessionArrives`, `testAnotherFeatureStillLoadingNeverFailsASessionThatArrived`,
  `testASessionArrivingAfterTheUnavailableMessageLoadsTheFoldersWithoutRetry`, and the three earlier faults.
- **H9, past 20,000 removals other trees' listings were dropped** (`703e2df`). A forgotten removal is written into
  every listing of its folder kept from before it, and a load asked before it and still on its way leaves the file
  out when it lands; no tree's folder is let go. While fixing it, a load was found that kept a removed file because
  its exclusions were released before it read them; the listing is now read first.
  `ListingsAcrossTreesTests.testForgettingTheOldestRemovalNeverLetsGoOfWhatAnotherTreeShows` failed against the old
  code (four failures) and passes.

A flaky test was root-caused on the way: `RemoteCallGateTests.testATransferHasNoDeadline` read the host double's
record in the moment between its counter going up and the record being written; it now waits for the record
(`374e8bf`).

### Dependency graph

```
LibraryStore ──> Transfers, FileMutations, LibrarySearchState, LibraryScans, FileWork
FileMutations ──> Transfers (ExportActivity), LibraryScans (ScanControl), FileWork
Transfers ──> LibraryScans (ScanActivity), FileWork
LibrarySearchState ──> FileMutations (DeletionVisibility), LibraryScans (SearchScans), FileWork
LibraryScans ──> FileWork
each part ──> its context protocol, which LibraryStore conforms to
```

No cycle among the parts; a part reaches the store only through its context, weakly, and writes neither the store's
state nor another part's.

### Context sizes

Members of each context protocol, counted from the source:

| Context | Before H3 (`466f45f`) | After |
|---|---|---|
| `TransfersContext` | 27 | 25 |
| `FileMutationsContext` | 34 | 30 |
| `LibraryScansContext` | 22 | 23 |
| `LibrarySearchContext` | 20 | 19 |

The side-specific members (`isRemote`, `remoteFolders`, `localFolders`, `remoteSource`, `remotePath`,
`hasRemoteAuthority`, `isLimitedHost`) left every context for `folderIndex`, `libraryIsReachable` and
`folderOnShow`; the reports added under H3 (`filesRemoved`, `scanFound` and the others) took their place. The
scans' context grew by one for that reason. The review counted 28 for `TransfersContext`; this count, by `var`, `func`
and `subscript` lines, finds 27.

### H4 reference counts

`isRemote`, `remoteFolders` and `localFolders`, comments left out:

| | Before (`466f45f`) | After |
|---|---|---|
| `Transfers` | 12 | 0 |
| `FileMutations` | 19 | 0 |
| `LibraryScans` | 16 | 0 |
| `LibrarySearchState` | 18 | 0 |
| Quick Open's part extension | 8 | 0 |

The store's own files keep 112 (87 in `LibraryStore.swift`), for the workspace and viewer stage still to be cut.
Two worked examples:

- `Transfers.canExport` read `(!host.isRemote || (host.hasRemoteAuthority && host.previews.files.canRemoteTransfer))`;
  it reads `(!throughHost || (host.libraryIsReachable && host.previews.files.canRemoteTransfer))`, where `throughHost`
  is `folderIndex?.capabilities.transfersThroughHost`.
- `FileMutations.canDelete` read `host.isRemote ? host.previews.files.canRemoteDelete : host.previews.files.canTrash`
  and `deleteTitle` `context?.isRemote == true ? "Delete" : "Move to Trash"`; both now ask `deletesAfterDelay`,
  `capabilities.deletion == .permanentAfterDelay`.

A remote library whose tree could not be made has no index, and the parts then treat it as a library on this Mac.
The store does not open a remote library without its tree, so no path reaches that state; it is recorded, not
exercised.

### Kind questions still in the store

`infoFlag(for:)` (`LibraryStore.swift`, Markdown, page, PDF, image and video), `findsText(in:)` and
`refreshReloadsPage` (page and PDF against image and video), `exceedsViewingLimit` (`+Hosts`, video, page, PDF,
image) and `hasNoPreview` (`+RowActions`, PDF). All belong to the viewer stage (§7.3 step 6), not to a part.

### Observation

Each view that reads a part observes it (`3dabda5`). The root view holds the parts it reads and hands all five to the
views below as environment objects (`observingParts(of:)`), again on each split column, on the Add Path sheet and on
Quick Open; 35 view types declare the parts they read, and Settings' busy row observes `FileWork` itself. Then the
forwarding of the parts' notices to the store was removed.

- `ViewObservationTests` works out from the sources what every member of the store and of each part reads, through
  the members it calls, and fails for a view (a representable's coordinator counted with it) that reads a part it does
  not observe; the menus, the key monitor, the interface check and the shutdown read on demand and are exempt. Its
  self-tests check a direct read, a read through a member, handing a part on (not a read), nested types and
  extensions. Most library views need four or five parts, because members such as `selectedPhoto` and
  `visiblePhotos` read the search's results and Delete's wait.
- `StoreObservationTests` now records which of the store and the parts notify for each of the thirteen actions:
  the part that owns the changed state must, and each part whose state the action leaves alone must not; Dismiss on a
  failed transfer notifies `Transfers` and not the store. It waits for the scans' own word that a scan ended, so the
  timing-dependent count (`subfolders: 20`) is gone.
- `PartPictureTests` pictures the window (1180 × 640, off screen, light) before and after a Subfolders scan under way,
  a search's results, a Delete's notice and an upload part way, waiting with a 30-second guard for the picture to
  change after the part's state did. The same test, with the store-level names, ran at `abf0cea`. All eight pairs are
  identical pixel for pixel. What they show: the scan pair, the tree's root row gaining its spinner; the search pair,
  the field reading "notes" and "1 result" over an empty list (the same at `abf0cea`: the results table is not drawn
  into the picture), the counter "– of 1"; the delete pair, `b.md` gone from the tree, `c.md` selected, "2 of 4" and
  the notice "Deleting b.md… Undo"; the transfer pair, the strip "Uploading report.pdf 43% · 1.4 MB of 3.2 MB" with
  Cancel, the commands greyed while it runs.

### Lines

Production Swift, lines that are neither blank nor only a comment:

| | `8e6d4d5` | `c4e7597` (before) | After |
|---|---|---|---|
| `Apps/RelayBar/Sources` | 31,093 | 32,073 | 32,481 |
| of which `ReaderKit/Store` | 3,214 | 3,556 | 3,685 |
| of which `ReaderViews` | 5,613 | 5,613 | 5,766 |
| `Packages/AppComposition/Sources` | 12,047 | 13,542 | 13,549 |

The review fixes add 408 lines to RelayBar: the reports and named operations (H3), the index's answers (H4), the
removal rule (H1, H2, H9), the connect wait (H8) and the views' part declarations (H5).

### What remains in `LibraryStore`

Unchanged from the list above (viewer stage and workspace), without `quickOpenRows` and `quickOpenStatus`, which are
the search part's now. §7.3 steps 6 to 8 are not part of this item.

### Public operations changed

`store.mutations.isFileOperation` is `store.fileWork.isFileOperation`; `store.quickOpenRows` and
`store.quickOpenStatus` are `store.searchState.quickOpenRows` and `quickOpenStatus`; `ReaderRemoteLink.connectWait` is
`connectSleep`; `FolderIndex` and `FolderIndexCapabilities` gained the members listed under H4 and `QuickName` is
public; `ReaderRemoteLibrary.scan` takes `any FolderIndex`; `FileKindDefinition` gained `assetNoun`; the views gained
`observingParts(of:)`.

### Checks

- `./scripts/test.sh all`, three runs with warnings as errors, each exit 0: ReaderKit 588 tests (17 skipped), RelayBar
  449 (38 skipped), the mobile app's Swift Testing run 154 tests, every other package and the 48 script tests with no
  failure. Each app has its one expected failure, the test-only plugin's viewer (`TestPluginMountTests`).
- `./scripts/test.sh parity` exits 0: 2 definitions, 36/36 fixture cases, 62 ledger rows, 0 to fix.
- Both golden `viewer-answers.jsonl` files are byte-identical to `8e6d4d5`.
- The plugin-name scans (shared and Mac) and the plugin-choice scan pass; no allowance was added.
- No saved format changed (no Codable type, defaults key or model); the tests that read files as build 44 wrote them
  (`BuiltInKindsTests`, `RemotePreviewTests`, the mobile app's) pass in every run.
- The RelayBar Release build (`generic/platform=macOS`, no signing) and the mobile app's iOS Simulator build succeed.
- `git diff --check c4e7597` is clean.
- No test waits on the clock except a long guard; the picture tests ran off screen (`QuietWindow` at x < −50,000,
  never key). Nothing was launched: no change was exercised in a running app on screen, so what a person sees is shown
  only by the off-screen pictures.

## Item 8: second round of review fixes for the store

Branch `feat/store-parts-3`, from `feat/store-parts-2` (`b5a30cb`). The second store review's rulings N1 to N11.
"Before" data comes from `8e6d4d5`'s own code, run in a separate checkout with only test instrumentation added.

### N1 to N11

- **N10, live panels in a test process** (`d9a3a3c`). Found: `ReaderPanels.live`, `revealInFinder`, the store's
  folder panel and opening in another app called AppKit directly. Changed: each now asks `ScreenEffectRefusals.allows`
  first, which refuses in a test process. The file defining it, `TestProcess.swift`, is a byte-identical copy of the
  one on `feat/file-actions-4`, so the two branches join to one seam rather than two. Exporting a file on this Mac now
  asks through the copies' panels (`chooseExportFile`, `chooseExportFolder`, `confirmExportReplacement`). Test:
  `StorePanelsRefusalTests`.
- **N11, selection and row order after an action** (`0dc1409`). Found: neither had been recorded from `8e6d4d5`.
  Changed: `StoreBehaviourRecordTests` records what a person sees after Move to Trash, Delete, Archive, Restore and
  Undo Trash. It covers this Mac and a host; the first, a middle and the last row; Subfolders off and on; and a second
  window. It records the notice, the rows in order, the selection and the second window's rows. The golden file
  `Tests/Golden/store-behaviour.txt` was written by the same test run against `8e6d4d5`, and the branch is held to it.
- **N1, capabilities that meant "local or host"** (`9cedf61`). `FolderIndexCapabilities` is deleted. A folder index
  now hands out `LibraryServices`: removal, archiving, copying in and out, export, the library walk, the folder walk
  and reading. A part asks for the service and uses what it gets. Where a service is absent, the command is
  unavailable. With no index, a part does nothing, and no default stands for this Mac. Each part's Trash path and host
  path became one call on the service. Four facts remain, each listed in `PartBoundaryTests.facts` with the reason it
  stands on its own:
  - `isFinal`: a library on this Mac whose Trash is off could have it.
  - `showsTransfer`: a network volume could have it.
  - `readsAcrossConnection`
  - `marksUnavailableWhenUnreadable`

  The scan now also fails a part that reads another part's service or an unlisted fact, and it has self-tests for
  each form.
- **N2, parts that could not run alone** (`9cedf61`). No context hands over `previews` (the reader's runtime) or a
  store command any more. Parts report what happened (`filesRemoved`, `foldersChanged`, `folderRelisted`,
  `libraryUnreadable` and the others), and the store applies it. `PartsAloneTests` runs each part with a fake index and
  no store or runtime:
  - a final Delete of two files that waits with Undo, then removes both and reports their ids, with "2 deleted" and
    `FileWork` busy then idle
  - a removal that can be put back
  - an archive
  - upload and download through the strip with faked panels, progress and Cancel
  - a Subfolders walk whose listing is reported and which a removal ends
  - search and Quick Open leaving out a removed file
- **N8, `$photos` publishing a removed file** (`9cedf61`). The list is now read through the removal rule before it is
  assigned, not in `didSet`, so no subscriber sees a removed file. Test:
  `DeleteAndNavigationTests.testAListIsReadThroughTheRemovalRuleBeforeItIsPublished`.
- **N3, a slow start cut off by a clock** (`75e0561`). The 20-second stall count is gone. "Connecting…" ends in only
  three ways:
  - the session has arrived and every feature that uses it has landed
  - the start fails, with its error
  - the start has ended with no session and nothing loading

  A feature that begins loading more than three times in one wait (`connectRestarts`) fails the start. What bounds
  each start load:
  - Every feature of the reader's start sets up synchronously, waiting on nothing outside the Mac.
    `RemoteSessionFeature` makes its client from the contracts it is given.
  - An optional need is waited for at most the runtime's `optionalWait`, 2 seconds.
  - RelayBar's side opens no SSH connection to offer the session. The first SSH connection, a key that needs a touch
    or a passphrase, and the helper's first answer all come with the first call after the session arrives. Each call
    runs under `RemoteCallGate`: 75 seconds for a listing or the home folder, 180 seconds for any other call that
    reaches a host. Each ends in its result or in "Remote request timed out. Retry when the host is available."
  - The runtime's 20-second deadline applies only to cancellation.

  Tests in `RemoteLinkConnectTests`, with a hand-moved clock:
  - one load of 60 seconds with nothing else changing stays "Connecting…" and then loads
  - a feature that keeps loading again ends after bounded tries
  - an unrelated feature still loading does not hold back a session that arrived
  - a session arriving after "Remote folders are unavailable." loads the folders without Retry
  - a late session opens what each of two windows asked for, through `awaitingSession` and `openRemote`

  Not done: a test of the late-arrival path through `refresh()`. `LibraryStore.sessionArrived` reaches `refresh()`
  only when an open host library shows "Remote folders are unavailable." and nothing is awaiting the session.
  `openRemote` sets `awaitingSession` whenever it leaves that error (`LibraryStore.swift:876`), and no test could
  reach the branch another way. This is a reading of the code, not a proof that the branch is unreachable. The branch
  is left as at `8e6d4d5`.
- **N5, two sources for Archive and Delete** (`28c6ea0`). `FileKindDefinition` gains `archivedWithCompanions`, a
  separate fact from the word shown (`assetNoun`). Images, videos, Markdown and HTML declare it, and three places read
  it:
  - the reader, through `KindCatalog.archivedWithCompanions(name:)`
  - the broker, which is given the catalog of the mounted plugins (`RelayBarComposition.readerKinds`) and keeps no
    list of its own
  - the host helper, whose Python `PRIMARIES` is generated from `archivedExtensions`

  `RelayRemoteClient` counts extra files by whether a kind scans them. Tests, each with a kind declared only in the
  test:
  - `AssetNounTests`: the reader offers the command for it.
  - `RemoteFileBrokerTests.testTheBrokerActsOnTheFilesTheKindsDeclare`: the broker archives and deletes its file and
    refuses one without the declaration.
  - `ReaderRemoteHelperTests.testTheHelperArchivesWhatTheKindsDeclare`: runs the real script.

  The allowance in the plugin-name scan moved from `ReaderRemoteHelper.script` to `RelayBarComposition.readerKinds`,
  with the same count. Limits:
  - The broker's grouping of companions (`companionGroups`) still finds owners by `AssetCompanionNames.isMedia`.
  - The helper's `MEDIA` comes from the image kind and `PreviewFileTypes.video`.

  So a plugin kind is archived and deleted on its own, without companions.
- **N4, redraws** (`195ab8a`, `b3ae00f`, `b7c4260`). Views now observe only the parts whose published state they
  draw:
  - The root observes `searchState` and `mutations`.
  - Thirteen views lost environment objects they did not read.
  - Whether an export runs and whether the transfer strip is on show moved into `FileWork` (`isExporting`,
    `showsTransfer`, published only on a change), so the reader column no longer observes `Transfers` and a progress
    tick reaches only the strip. This is the chosen way for views to hear of a derived member.

  `ViewObservationTests` counts a part as read only through what it publishes. A command that returns nothing draws
  nothing, and a `didSet` body is not read. The test now also fails a view that observes a part it does not read.

  Eleven main views each note their evaluations through `ViewEvaluations`. `RedrawCountTests` holds the counts to
  `Tests/Golden/redraw-counts.txt`, recorded three times with `8e6d4d5`'s code (identical each time). It also changes
  each part's state directly, with no store action, and checks that exactly the views on show that observe it redraw:
  - `fileWork` or `scans`: FileTree, FileView, LibraryColumn, ReaderColumn
  - `searchState`: those four and ReaderRootView
  - `mutations`: those four, ReaderRootView and OperationStrip
  - `transfers`: OperationStrip

  `PartPictureTests` now draws an `NSHostingView` with no window, asserts that no visible window exists, and checks
  that the search picture's results table has one row per result and that the row has ink.

  "1 result" over an empty list is not something a person can meet. At `8e6d4d5` and now, the results table holds
  the one row (`notes.md`, in `photos`), and a windowless picture at either commit draws it. The empty list came only
  from picturing a window ordered in off screen before its own display pass. This is unproven in a running app. The
  repository's other picture tests (about 105 sites) still order a `QuietWindow` in off screen.
- **N9, ways round the scans** (`6e66463`, `177c122`). The scan's test file did not compile at `6e66463`; `177c122`
  makes it compile and catches a forward joined to a literal inside brackets. Closed, each with a self-test:
  - `let x = scans.a; return x`
  - comparisons and joins with a literal (`> < >= <= || && + - * / %`, with brackets)
  - a store property kept in step by a part's `sink` or `assign(to:)`
  - an untyped alias of the store or a part (`let s = store`, followed until nothing new is found)
  - a store or part handed in as a typed parameter
  - a view outside the views' folders: every ReaderKit type that conforms to `View` or a representable is now read

  Left as limits, forbidden in the reader specification:
  - an untyped closure parameter given a store
  - key paths and dynamic member lookup
  - a forward through a helper function or a generic

  The scans read text, not types.
- **N6** (record only). The opened-times fault in Item 8's first round was brought in by that round
  (`LibraryScans.trackingKeys` reading the window's files). It was not in `8e6d4d5`. The sentence above now says so.
- **N7**: the list below.

### Dependency graph

```
LibraryStore ──> Transfers, FileMutations, LibrarySearchState, LibraryScans, FileWork
FileMutations ──> LibraryScans (ScanControl), FileWork
Transfers ──> LibraryScans (ScanActivity), FileWork
LibrarySearchState ──> FileMutations (DeletionVisibility), LibraryScans (SearchScans), FileWork
LibraryScans ──> FileWork
each part ──> its context protocol, which LibraryStore conforms to, and the services of the folder index it is given
```

`ExportActivity` is gone. FileMutations learns of a running export from `FileWork`.

### Context members

| Context | Before (`b5a30cb`) | After |
|---|---|---|
| `TransfersContext` | 25 | 23 |
| `FileMutationsContext` | 30 | 29 |
| `LibraryScansContext` | 23 | 22 |
| `LibrarySearchContext` | 19 | 20 |

Each context lost `previews`.

- `TransfersContext` lost `rootURL` and `installDirectory`, and gained `folderRelisted`.
- `FileMutationsContext` lost `rootURL`, `activeRootID`, `isSelecting`, `preview`, `updateGridSelection`,
  `reconcileRemoval` and `reloadAfterFileChange`. It gained `kinds`, `trashUndo`, `removalShown`, `foldersChanged`,
  `trashRestored`, `deletionUndone` and `playbackMustStop`.
- `LibraryScansContext` lost `rootURL`, `record` and `makeUnavailable`, and gained `changeRecords`,
  `saveIncludesSubfolders` and `libraryUnreadable`.
- `LibrarySearchContext` lost `documentRenderer`, and gained `kinds`, `searchReadPriority` and `libraryMarksEnded`.

Why each remaining member stays:

- **`isClosing`, `presentation`** (all four): a part does nothing once the window is closing, and runs its work on
  the window's scope.
- **`folderIndex`, `libraryIsReachable`, `folderOnShow`, `activeRootID`, `rootUnavailable`, `rootName`**: where the
  library is, whether it can be reached, and which folder is on show. A part acts on these.
- **Selection and what is shown**: `selectedFolderPath`, `selectedPhoto`, `visibleSelectedPhoto`,
  `hasAvailableSelection`, `selectionID`, `batchSelection`, `actionPhotos`, `visiblePhotos`, `photos`, `files`,
  `filter`, `fileTypeFilter`, `favorites`, `activeAdditions`, `viewMode`, `canActOnRow`, `selectionMissing`,
  `showsOpenChooser`, `notice`. These are the window's state, which the store owns. A part reads them to choose what
  to act on and whether a command is available.
- **Reports**: `folderRelisted`, `scopeChanged`, `filesRemoved`, `removalShown`, `selectAfterChange`,
  `foldersChanged`, `trashRestored`, `deletionUndone`, `playbackMustStop`, `scanListed`, `subfoldersTurnedOff`,
  `scanFound`, `scanSkippedFolders`, `scanBuiltTree`, `libraryUnreadable`, `searchResultsChanged`,
  `libraryMarksEnded`. Each is how a part tells the store what happened without writing the store's state.
- **Asking the store to show or open something**: `selectFile`, `showFile`, `showNotice`, `dismissNotice`,
  `showError`, `ensureValidSelection`, `openSearchFile`, `validateSourceAvailability`, `displayed`. The window shows
  and selects; the part asks it to.
- **Reader-wide facts that are not the library's**: `kinds` (the plugin catalog), `trashUndo` (this Mac's Trash Undo,
  shared by every window), `changeRecords` and `saveIncludesSubfolders` (the saved settings), `searchReadPriority`,
  `quickOpenPlaces`.

### N7: what still asks which side in `LibraryStore`, for the viewer stage

Every site, comments left out, at this branch's head. Step 6 is the viewer stage (kind sites), step 7 replaces a
branch on `isRemote`, `remoteFolders` or `localFolders` with a call on `folderIndex`, and step 8 deletes what nothing
reads any more (§7.3).

Kind sites a PDF plugin would force an edit to (step 6):

- [ ] `LibraryStore+Hosts.swift:14-16`, `case .pdf:` and the PDF size limit
- [ ] `LibraryStore+RowActions.swift:21`, `if photo.format == .pdf { return !previews.showsPDF(photo) }`
- [ ] `LibraryStore.swift:81`, `case .pdf: return previews.showsPDF(photo) ? .documentOutline : .documentInfo`
- [ ] `LibraryStore.swift:1480`, `case .page, .pdf: true`
- [ ] `LibraryStore.swift:1488`, `case .page, .pdf: true`
- [ ] `ReaderComposition.swift:667`, `showsPDF(_:)`
- [ ] outside the store, the same question in views: `ContactSheetWorkspace.swift:1056`, `MainWorkspace.swift:325`,
  `978`, `987`, `996`

Side sites:

Each needs step 7.

- [ ] `LibraryStore+Back.swift:43` `if case .local(let id, let folder)? = target, !isRemote, activeRootID == id, localFolde...`
- [ ] `LibraryStore+Back.swift:47` `remoteFolders?.cancelAll()`
- [ ] `LibraryStore+Back.swift:52` `if !folder.isEmpty, activeRootID == id, !isRemote { selectFolder(folder) }`
- [ ] `LibraryStore+Back.swift:65` `localFolders?.stop(); localFolders = nil; localTreeSubscription = nil`
- [ ] `LibraryStore+Back.swift:116` `localFolders?.stop(); localFolders = nil; localTreeSubscription = nil`
- [ ] `LibraryStore+RowActions.swift:13` `&& (!isRemote \|\| hasRemoteAuthority)`
- [ ] `LibraryStore+RowActions.swift:72` `localFolders?.stop()`
- [ ] `LibraryStore+RowActions.swift:83` `defer { if localFolders !== tree { tree.stop() } }`
- [ ] `LibraryStore+RowActions.swift:116` `guard localFolders === tree, scans.scanGeneration == token else { return }`
- [ ] `LibraryStore+RowActions.swift:130` `if !isClosing, localFolders === tree, !tree.isStopped { errorMessage = error.localizedD...`
- [ ] `LibraryStore+Scans.swift:34` `includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count`
- [ ] `LibraryStore+Scans.swift:38` `favorites: favorites, includeSubfolders: scans.includesSubfolders, includeCompanions: s...`
- [ ] `LibraryStore+Scans.swift:70` `let root = RemoteFolderIndex.normalize(remoteFolders?.rootPath ?? remotePath)`
- [ ] `LibraryStore+Search.swift:15` `guard !isClosing, !isRemote, !rootUnavailable, let rootURL, let activeRootID,`
- [ ] `LibraryStore+Search.swift:21` `localFolders?.stop(); installLocalTree(tree); tree.reveal(path)`
- [ ] `LibraryStore+Search.swift:25` `catch { if !isClosing, localFolders === tree, !tree.isStopped { errorMessage = error.lo...`
- [ ] `LibraryStore+Search.swift:33` `localFolders = tree`
- [ ] `LibraryStore+Search.swift:36` `guard let self, !isClosing, self.localFolders === tree else { return }`
- [ ] `LibraryStore+Search.swift:40` `guard let self, !isClosing, self.localFolders === tree else { return }`
- [ ] `LibraryStore+Search.swift:44` `guard let self, !isClosing, self.localFolders === tree else { return }`
- [ ] `LibraryStore+Window.swift:41` `case .local(let id): return !isRemote && id.uuidString == key`
- [ ] `LibraryStore+Window.swift:42` `case .remote(let location): return isRemote && Self.remoteRecentKey(location) == key`
- [ ] `LibraryStore.swift:149` `var folderIndex: (any FolderIndex)? { isRemote ? remoteFolders : localFolders }`
- [ ] `LibraryStore.swift:151` `var libraryIsReachable: Bool { !isRemote \|\| hasRemoteAuthority }`
- [ ] `LibraryStore.swift:153` `var folderOnShow: String { isRemote ? remotePath : selectedFolderPath }`
- [ ] `LibraryStore.swift:156` `public var isLimitedHost: Bool { isRemote && remoteFolders?.limitedHost == true }`
- [ ] `LibraryStore.swift:161` `public var canShowArchive: Bool { isRemote ? previews.files.canRemoteArchive && !isLimi...`
- [ ] `LibraryStore.swift:315` `if session == nil, self?.isRemote == true { self?.searchState.endSearchForNewLibrary() }`
- [ ] `LibraryStore.swift:368` `if isRemote {`
- [ ] `LibraryStore.swift:398` `let local = localFolders`
- [ ] `LibraryStore.swift:399` `local?.stop(); remoteFolders?.stop()`
- [ ] `LibraryStore.swift:454` `let recursive = scans.includesSubfolders, local = !isRemote`
- [ ] `LibraryStore.swift:492` `guard !isRemote, scans.localIncludesSubfolders, scans.scanIndex.rootID == activeRootID ...`
- [ ] `LibraryStore.swift:508` `fileType: fileTypeFilter, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)`
- [ ] `LibraryStore.swift:541` `public var canRefresh: Bool { !isClosing && (rootURL != nil \|\| isRemote) && !scans.is...`
- [ ] `LibraryStore.swift:572` `hasAvailableSelection && (!isRemote \|\| (hasRemoteAuthority && previews.media.canResol...`
- [ ] `LibraryStore.swift:642` `if let remoteFolders {`
- [ ] `LibraryStore.swift:643` `folders = (remoteFolders.nodes[path]?.children ?? [])`
- [ ] `LibraryStore.swift:646` `folders = (localFolders?.results[path]?.rootFolder.children ?? rootFolderChildren(path))`
- [ ] `LibraryStore.swift:670` `favorites: favorites, includeSubfolders: scans.includesSubfolders, includeCompanions: s...`
- [ ] `LibraryStore.swift:686` `if isRemote { return selectedFolderPath.isEmpty ? remotePath : selectedFolderPath }`
- [ ] `LibraryStore.swift:701` `if isRemote {`
- [ ] `LibraryStore.swift:702` `let root = remoteFolders?.rootPath ?? remotePath`
- [ ] `LibraryStore.swift:857` `if remoteFolders !== tree { tree.stop() }`
- [ ] `LibraryStore.swift:888` `localFolders?.stop()`
- [ ] `LibraryStore.swift:892` `localFolders = nil; localTreeSubscription = nil`
- [ ] `LibraryStore.swift:898` `if (newRoot && remoteFolders?.rootPath != path) \|\| remoteFolders?.source != source \|...`
- [ ] `LibraryStore.swift:900` `remoteFolders?.stop()`
- [ ] `LibraryStore.swift:909` `remoteFolders = tree`
- [ ] `LibraryStore.swift:918` `guard let self, let tree, remoteFolders === tree else { return }`
- [ ] `LibraryStore.swift:923` `guard let tree = remoteFolders else { return }`
- [ ] `LibraryStore.swift:985` `guard !isClosing, !fileWork.isFileOperation, let tree = remoteFolders else { return }`
- [ ] `LibraryStore.swift:1000` `} else if isRemote, remoteError == unavailable { refresh() }`
- [ ] `LibraryStore.swift:1006` `guard isRemote else { return }`
- [ ] `LibraryStore.swift:1008` `scans.endScan(); remoteFolders?.cancelAll()`
- [ ] `LibraryStore.swift:1016` `scans.cancelRemoteScan(); scans.cancelRemoteRead(); remoteFolders?.stop()`
- [ ] `LibraryStore.swift:1017` `remoteTreeSubscription = nil; remoteFolders = nil`
- [ ] `LibraryStore.swift:1089` `if let localFolders {`
- [ ] `LibraryStore.swift:1090` `if localFolders.results[relativePath] != nil, let id = activeRootID { shownLocation = ....`
- [ ] `LibraryStore.swift:1092` `guard let result = try? await localFolders.load(relativePath) else { return }`
- [ ] `LibraryStore.swift:1093` `guard let self, !isClosing, self.localFolders === localFolders,`
- [ ] `LibraryStore.swift:1104` `if let remoteFolders {`
- [ ] `LibraryStore.swift:1105` `let files = remoteFolders.files(at: path)`
- [ ] `LibraryStore.swift:1108` `if let listed = localFolders?.results[path]?.files { return displayed(listed) }`
- [ ] `LibraryStore.swift:1120` `if isRemote { remotePath = photo.folderRelativePath }`
- [ ] `LibraryStore.swift:1124` `if !isRemote, localFolders?.results[photo.folderRelativePath] == nil { scans.noteLooseF...`
- [ ] `LibraryStore.swift:1136` `if let tree = remoteFolders {`
- [ ] `LibraryStore.swift:1141` `} else if let tree = localFolders {`
- [ ] `LibraryStore.swift:1158` `if let source = remoteSource { return .remote(source, remoteFolders?.rootPath ?? remote...`
- [ ] `LibraryStore.swift:1163` `guard isRemote else { return photo.relativePath }`
- [ ] `LibraryStore.swift:1164` `return Self.documentPath(remote: photo.relativePath, root: remoteFolders?.rootPath ?? r...`
- [ ] `LibraryStore.swift:1201` `if isRemote {`
- [ ] `LibraryStore.swift:1214` `if newFilter == .archive, !isRemote, let rootURL, let activeRootID, let feature = previ...`
- [ ] `LibraryStore.swift:1237` `includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count`
- [ ] `LibraryStore.swift:1245` `if let remoteFolders { return remoteFolders.loading.contains(selectedFolderPath) }`
- [ ] `LibraryStore.swift:1246` `guard let localFolders else { return false }`
- [ ] `LibraryStore.swift:1247` `return localFolders.loading.contains(selectedFolderPath) && localFolders.results[select...`
- [ ] `LibraryStore.swift:1251` `return remoteError ?? remoteFolders?.nodes[selectedFolderPath]?.error ?? localFolders?....`
- [ ] `LibraryStore.swift:1255` `if isRemote { refresh(); return }`
- [ ] `LibraryStore.swift:1256` `guard let tree = localFolders else { return }`
- [ ] `LibraryStore.swift:1260` `!isClosing, localFolders === tree, selectedFolderPath == path else { return }`
- [ ] `LibraryStore.swift:1268` `if let remoteFolders { return !(remoteFolders.nodes[selectedFolderPath]?.children.isEmp...`
- [ ] `LibraryStore.swift:1269` `return !(localFolders?.results[selectedFolderPath]?.rootFolder.children.isEmpty ?? true)`
- [ ] `LibraryStore.swift:1288` `if let tree = localFolders, tree.results[folder] != nil {`
- [ ] `LibraryStore.swift:1297` `if let tree = remoteFolders {`
- [ ] `LibraryStore.swift:1310` `} else if let tree = localFolders {`
- [ ] `LibraryStore.swift:1630` `if isRemote && searchState.isSearchActive { searchState.restartSearch() }`
- [ ] `LibraryStore.swift:1638` `let remote = remoteFolders, local = localFolders`
- [ ] `LibraryStore.swift:1674` `guard !isClosing, !isRemote, canRefresh, let rootURL, let rootID = activeRootID else { ...`
- [ ] `LibraryStore.swift:1679` `let path = selectedFolderPath, tree = localFolders, archived = filter == .archive`
- [ ] `LibraryStore.swift:1686` `else if let tree, localFolders === tree { _ = try? await tree.load(path, force: true) }`
- [ ] `LibraryStore.swift:1697` `if let tree = localFolders {`
- [ ] `LibraryStore.swift:1700` `guard !isClosing, activeRootID == rootID, localFolders === tree else { return }`

Declarations, deleted once nothing above reads them (step 8): `LibraryStore.swift:66` (`localFolders`), `:129`
(`remoteFolders`) and `:147` (`isRemote`). `:149`, `:151` and `:153` (`folderIndex`, `libraryIsReachable` and
`folderOnShow`) are where the parts already ask, and they stay as the one question until the trees become one.

### Redraws

Evaluations of each main view for one action, from `RedrawCountTests` (selection change, search keystroke, scan
batch and Delete are the same at `8e6d4d5` and now):

| Action | ReaderRootView | LibraryColumn | FileTree | ReaderColumn | FileView | SearchResultsColumn | SearchResultsList | OperationStrip |
|---|---|---|---|---|---|---|---|---|
| Selection change | 3 | 3 | 3 | 3 | 3 | 0 | 0 | 0 |
| Search keystroke | 4 | 4 | 0 | 4 | 4 | 4 | 4 | 0 |
| Scan batch | 1 | 1 | 1 | 1 | 1 | 0 | 0 | 0 |
| Delete | 3 | 3 | 3 | 3 | 3 | 0 | 0 | 0 |
| Upload progress tick, `8e6d4d5` | 1 | 1 | 1 | 1 | 1 | 0 | 0 | 1 |
| Upload progress tick, now | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 1 |

IconsWorkspace, NativeContactSheet and DetailsRail are 0 for every action at both commits: they are not on show in
the standard window the test builds. That is a limit of the test, not a measured saving. The base counts were the
same in three runs.

### Checks

- `./scripts/test.sh all`, three runs after the last change (`8f5d2e2`), with warnings as errors, each exit 0:
  - ReaderKit: 611 tests, 17 skipped
  - RelayBar: 451 tests, 38 skipped
  - the mobile app's Swift Testing run: 154 tests
  - AppComposition: 161 tests, 2 skipped
  - every other package
  - the 48 script tests and the 22 Python tests

  Each app has its one expected failure, the test-only plugin's viewer (`TestPluginMountTests`). Three earlier runs
  on `4779703` passed the same way; the record's format change came after them, so they were repeated.
- The timing tests that had failed in earlier full runs of this piece (`FolderOpeningTests` with 50,000 files,
  `JSONDocumentTests` at 2 MiB, `KindFactsBenchmark`, `RemoteReviewTests`) passed in all six runs. They were not
  compared against `8e6d4d5` under the same load.
- `./scripts/test.sh parity` exits 0: 2 definitions, 36/36 fixture cases, 62 ledger rows, 0 to fix.
- Both golden `viewer-answers.jsonl` files are byte-identical to `8e6d4d5`.
- The plugin-name scans and the plugin-choice scan pass. One allowance moved (N5); none was added.
- The RelayBar Release build (`generic/platform=macOS`, no signing) and the mobile app's iOS Simulator build succeed.
- `git diff --check b5a30cb` is clean.
- No test waits on the clock except a long guard. The store parts' pictures are drawn with no window. The other
  picture tests still order a `QuietWindow` in far off screen, never key.
- Unproven: nothing was launched. No change was exercised in a running app on screen, so a person's view of the
  window, "Connecting…" during a slow start, and the strip's redraws are shown only by tests and windowless pictures.
## Items 1 to 3: fourth round

Branch `fix/kernel-review-4`, from `merge/kernel-seam`, with `fix/plugins-screen-review` brought in by one merge
(`9d10557`, no conflicts). The fourth review's rulings Q1 to Q7, in the order they were done.

### Q2: one plugin type (`737fad6`)

Fixed. `Plugin` (`Composition/Plugin.swift`) is the one type in both apps: a descriptor (none for a built-in part),
declarations, settings owners, static parts and nodes per site. Every plugin of both apps is one value in its own file
in a `Plugins/` folder; each app keeps one list, `RelayBarComposition.plugins` and `MobileComposition.plugins`, one line
per plugin; each tree writes `plugins.place(.site(…))` at each of its sites and names no plugin. `MobilePlugin`,
`ReaderPlugin`, the reader's and RelayBar's separate plugin lists and `wantsRemoteSession` are gone. Plugin ids,
settings owners and the Plugins screen's order and labels are unchanged; its order tests pass unchanged.

What is shared and what stays per app:

| Plugin | Shared | Per app | Unified by |
| --- | --- | --- | --- |
| Paper Appearance | the whole plugin (`HouseStyle/Plugins/PaperAppearancePlugin.swift`) | nothing | done |
| More Image Formats | descriptor and kind addition (`ReaderCore/Plugins/MoreImageFormatsPlugin.swift`) | each app's check node (`adding`) | the viewer stage |
| Notebook Preview, Table Preview | descriptors (`SharedPlugins`) | declarations, kinds and nodes | the viewer stage |
| Prompt Search, Website Labels | descriptors (`SharedPlugins`) | declarations and nodes | the shared search and website stages |
| Images, Video, Pages, PDF | nothing (built in, written per app) | everything | the viewer stage |
| Comments, Reconnect on Wake, the reader's host session | (RelayBar only) | everything | no mobile surface |
| HTML Scripts, Log Follow, Delete with Undo, Pinned Places, Pinned Websites, File Search, Data Saver, Localhost Compatibility, The Host's Network | (mobile only) | everything | no Mac surface in this form |

What a new plugin costs:

- **Reader plugin on the Mac:** its file in `Apps/RelayBar/Sources/ReaderKit/Plugins/` and one line in
  `RelayBarComposition.plugins`. The test-only `SampleKindPlugin` (`Tests/ReaderKitTests/SampleKindPlugin.swift`) is
  mounted with `ReaderTestHost.plugins + [SampleKindPlugin.plugin]`.
- **RelayBar plugin:** its file in `Apps/RelayBar/Sources/RelayBar/Plugins/`, one line in the list, and the file's four
  lines in `RelayBar.xcodeproj` (the Xcode project lists RelayBar's own sources; the reader's come from the package).
- **Mobile plugin:** its file in `Apps/RelayBarMobile/Sources/MobileCore/Plugins/` and one line in
  `MobileComposition.plugins`. The test-only `SampleKindPlugin` (`Tests/MobileCoreTests/SampleKindPlugin.swift`) is
  mounted with `MobileComposition.plugins + [SampleKindPlugin.plugin]`.
- **A plugin both apps have:** one shared file plus a per-app file where something is still per app, and one line in
  each list.

Session node, by rule: a node that exists for a reader feature and must load before it and unload after it is placed
by the reader's tree at a reader site in the same subtree, so the runtime's ordinary ordering holds; the app supplies it
as a built-in plugin of its list. So `Plugin.readerHostSession` (`RelayBar/Plugins/ReaderHostSessionPlugin.swift`) goes
at `MacReaderSites.RemoteSession`, before `relay.link`, while remote folders are shown; its node keeps the id
`reader/host.session`. The seam's contracts and the mount and unmount tests, the fifty-mounts test included, pass
unchanged.

Build 44 (`375855e`) data: new tests read a preference document as build 44 wrote it, every plugin switched from its
default, on the Mac (`Build44PluginChoicesTests`) and on mobile for the app and for one host
(`build44PluginChoicesLoadForTheAppAndEachHost`), and hold each app's ids to build 44's. The settings tests that read
build 44's documents (`aDocumentSavedBeforePluginSettingsLoads…`, `testBuild44PreviewChoicesAreKindsAndOpenIntact`)
pass unchanged.

### Q1: what a person saw when a plugin's node failed (`6b825b3`)

Fixed. Each declaration says in the plugin's own file whether it holds alone or needs a named node
(`declare(_:_:needs:)`). The report lists as "Still in effect" only what holds; what needs a node that is not running
is listed as "Not working until fixed: … (Failed: reason)" in the same row model and screen in both apps. Each real
plugin's node is forced to fail in a test that compares what the app does with the report
(`RealPluginNodeFailureTests` on mobile; `PluginReportTests`, `NotebookAndTableTests` and `PaperNodeFailureTests` on
the Mac). Off-screen pictures of each app's Plugins screen with a real plugin's node failed were written and looked at
(kept under `.build/`).

| App | Plugin | Declaration | Holds or needs | What the app does with the node failed (as at `8e6d4d5`) | Report |
| --- | --- | --- | --- | --- | --- |
| Mac | Comments | offers comments | needs `comments` (and `remote/comments`) | Add Comment still offered; nothing stored | not working |
| Mac | Notebook, Table Preview | renders `.ipynb` / delimited files | needs `preview.notebook` / `preview.table` | file read as text, no error | not working |
| Mac | More Image Formats | adds image types | holds | types still listed as images | still in effect |
| Mac | Paper Appearance | paper colours | holds | palette applied before the tree (`prepare`) | still in effect |
| Mobile | Data Saver | saves data | holds | thumbnails and previews still held back | still in effect |
| Mobile | Pinned Places | lists pinned places | holds | Places still listed; pinning needs `saved-files` | still in effect |
| Mobile | File Search | indexes files | needs `search.files` | no index, and the host's files do not load (`search.files` also offers `Files`) | not working |
| Mobile | Pinned Websites | keeps pinned websites | needs `services.pins` | Home shows none | not working |
| Mobile | Log Follow | shows the follow page | needs `pages.follow` | no page, no notice | not working |
| Mobile | The Host's Network | reaches other machines | needs `routes.network` | no network access, no notice | not working |
| Mobile | Notebook, Table Preview | their kinds | need their format nodes | listed as their kind; opening fails | not working |
| Mobile | More Image Formats | adds image types | holds | types still listed as images | still in effect |
| Mobile | Paper Appearance | paper colours | holds | host drawn on paper | still in effect |

Reconnect on Wake, Website Labels and Prompt Search declare nothing. Finding, unchanged: on mobile File Search's failed
node also takes the host's file list, since the same node offers `Files`; this was so at `8e6d4d5`.

### Q3: one source for mobile paper (`5a9ae37`)

Fixed. A host's scenes and documents read their form from the host's `PlaceCatalog.form`, from what the plugins placed
for the host declare, so the first paint is right and stays right with the node failed. `PaperSurface` is gone; the
host's paper node offers nothing, so its plugin page no longer lists "Offers PaperSurface". This is the visible change
Q3 allows.

### Q4: who resolved what

Fixed. The runtime records which provider each read from outside the features resolved (`runtime.service`, `port`,
`contributions`; `FeatureRuntime.outsideReads`). `OfferReaders` (`CompositionFixtures`) lists every offer the Plugins
screens show from the composer and reports one unread when no feature needs or collects it and no outside read resolved
that provider. Its own tests (`CompositionTests/OfferReadersTests`) cover a read, a read of another provider and no
read. Each app's check opens what a person opens: on the Mac the comment stores for a local and a remote document; on
mobile the host's workspace, a folder, a document and a website on another machine, which asks before it loads. The
check found one offer nothing ever read: mobile HTML Scripts' node at the app's root, whose answer only a host's reader
reads (each host isolates `HTMLScripts`); the node is removed, so the plugin's page lists one node fewer. It was so at
`8e6d4d5`.

### Q5: the scan

Fixed. The scan states that plugins are constructed only in files in a `Plugins/` folder and that tree builders name
none. It catches construction in any spelling (`Plugin(`, `.init(`, a type alias, `describedBy:`, `builtIn:`,
`PluginDescriptor(`, `isOnByDefault:`, `.adding(`) and a plugin constant in its leading-dot spelling, with words that
another type uses for a case or member left to the typed-list rule. Its self-tests write each dodge. Limit, recorded:
selecting a plugin from a list by a property (`first { $0.id == … }`) is not caught; `composition.md` states it is
forbidden outside the plugin's file, the kernel and the composers.

### Q6: mobile node output

Fixed. `contributionsFollowTheirHostRealm` checks again what the host's screens draw, beside the declaration checks:
the host catalog's form is paper with the plugins on and standard with them off, and Places lists the pinned document
only while pinning is declared.

### Q7: costliness before the first path report

Recorded only, in `mobile-app.md`: `TransferPolicy` takes the network as not costly until the path monitor first
reports, so a folder painted before that report on a costly network can still start thumbnail fetches, as at `8e6d4d5`.

### Checks (fourth round)

`./scripts/test.sh all`, warnings as errors, after `09d8640`, three times, counts identical each run: transport 48;
shared `CompositionTests` 167 (2 skipped), `ReaderCoreTests` 9, `MarkdownRenderingTests` 59 (2 skipped),
`DocumentReviewTests` 54; RelayBar `RelayBarTests` 461 (40 skipped), `ReaderKitTests` 549 (17 skipped) with its one
expected failure (`TestPluginMountTests`, the stage not yet showing the test plugin's viewer); mobile 175 Swift tests
with its one known issue (the same step) and 8 XCTest cases; `WebViewCheck` and the script tests passing. No failure,
intermittent or not, in any run. `./scripts/test.sh parity`: 0 rows to fix. RelayBar Release build and the mobile app
for the iOS Simulator: succeeded, no warning from the repository's sources. Both `Tests/Golden/viewer-answers.jsonl`
files are byte-identical to `8e6d4d5`. `git diff --check`: clean.

Not exercised in a running app: nothing was launched or installed. The Plugins screens' "Not working until fixed" line
was seen only in off-screen pictures; a host's first paint in paper, the Plugins page of HTML Scripts with one node, and
remote folders appearing and going with the host session placed by the reader's tree are unproven on screen.

## Item 3: second round of review fixes for the Plugins screen

Branch `fix/plugins-screen-review-2`, from `fix/kernel-review-4`. The second review's rulings V1 to V7.

### V1: plain refusal sentences

Found: a refused row read the runtime's technical reason (a key's type name, an entry id and a node path such as
`reader/screen-test.field`), with a double space when the claims did not overlap; "Still in effect" named a kind
addition by its id.

Changed: every contribution key declares its plain name (`CompositionKey.plainName`: "file type", "tool on a page",
"text field" and so on; "entry" by default). The runtime keeps a refusal's facts beside its reason, and the graph gives
them as `Node.refusal` (the feature whose entry stands, its plugin, the key's name and plain name, the entry).
`PluginReport.refusal(_:by:own:)` composes the one sentence: "<title> already gives the same <plain name>." ("The app
…" for an app's own entry, "This plugin …" for the plugin's own). The technical reason is the node's `detail`, shown
only on the plugin's page and in the inspector, under the sentence, in the monospaced style of node names. The
runtime's reason is joined with single spaces. Kinds and additions declare what they show by extension ("Shows .ipynb
files", "Adds file types .bmp, .gif, .heic, .heif, .tif, .tiff, .webp").

Exact words:

- Refused, RelayBar: "Refused · Sample Switch already gives the same text field."
- Refused, mobile: "Refused on <host> · Sample Switch already gives the same text field."
- Detail beneath on the page: "TypingFields entry screen-test-field is already given by reader/screen-test.field."
- Still in effect: "Still in effect: Adds file types .scrtst".

Tests: `PluginReportTests.testARefusalIsWordedPlainlyWithItsTechnicalReasonAsDetail` (shared, three givers);
`PluginsScreenDrawTests` (RelayBar) and `PluginMapTests` (mobile) assert the exact row and that no drawn row holds "/",
a key's type name or a double space; `RealPluginNodeFailureTests` and `ReaderKitTests.PluginReportTests` hold the real
plugins' "Still in effect" words.

### V2: Refused has its own mark; Retry only where it can help

Found: Refused borrowed Failed's mark, the legend had no entry for it, and a refused node offered Retry although the
runtime retries it by itself once the entry it gave way to goes.

Changed: `PhaseKind.refused`, drawn as a red no-entry sign, in the rows, on the map and in the legend (now six states).
`NodeState.canRetry` is true only for a failure; rows, the inspector and the plugin page read it.

Tests: the draw tests in both apps assert Retry only on failed rows and nil on the refused one; the shared report test
asserts no Retry for a refusal.

### V3: no "No feature loaded"

Changed: the plugin page shows no Status section when nothing of the plugin is placed anywhere and it is on (a reader
plugin while the reader is closed); "Off" when it is off; "Not placed on this host" for a host whose tree does not place
a per-host plugin. This page is shared, so mobile loses the line too. Pictures: `after/shared/plugins-detail-*.png`.

### V4: "On for X only" and the place of a failure

Found: off app-wide but on for one host whose connection was not running read "On for X only — Off"; a plugin with
features in more than one place named no place on the Mac when their states differed.

Changed: with no node a row reads Off only when no host's choice turns it on. When a plugin's features stand in more
than one place and their states differ, the row names the place of the trouble in mobile's form: "Failed on remote · The
sample feature could not start." (the realm's title as on the map; "app-wide" for a node outside every realm). Mobile
keeps naming the host as before.

Tests: `PluginReportTests.testOffAppWideButOnForAHostShowsNoOff`; RelayBar's draw test with the test-only Split Sample
plugin (one feature running app-wide, one failing on the remote host), asserting the exact row and Retry on the remote
node.

### V5: the list draws from the rows only

Changed: `PluginsList` takes `groups: [PluginRowGroup]` from the workspace as its only source and records each row as
it draws it inside its `ForEach`; the drawing recorder no longer reads the composer. Mobile's draw test runs the touch
layout at an iPhone's width (390×844) and an iPad's (1376×1032), the stack layout and the columns layout; RelayBar's
runs the window.

### V6: visible changes since `8e6d4d5`

Reverted to `8e6d4d5` (Mac window): the summary is cut at four lines again (five when a plain Running follows it, so
Comments' Running is not cut); the click target is the tile, title and summary only, and the status lines below are
not; Show on Map is offered (also as an accessibility action) only while the plugin has a feature on the map, and only
selects it; the title sits beside the switch at the same height and shrinks as before, so More Image Formats fits and
every production plugin fits the default window (`after/mac-window/relaybar-plugins-reader-open-light.png`).

Kept, with reason:

- A row click on a plugin with nothing on the map opens its page: parity with the iPad at `8e6d4d5`.
- Retry under a mobile row: task item 3 (one screen with Retry), now for failures only.
- The mobile switch read by the plugin's title: the first review's parity ruling P7.
- The iPad legend read as one element: parity with the Mac.
- Escape closes the mobile sheet: parity ruling P13.
- "Not placed on this host", "Still in effect" and "— Off": ruling P10; "— Off" no longer beside "On for X only" (V4).
- No "No feature loaded" on mobile: V3, one shared page.

### V7: selection and VoiceOver

Established: in the Mac window a status line under the summary is selectable and takes no click; a plain Running
inline with the summary is one `Text` with the summary, which is the click target, so it is not selectable there. The
Mac row now gives VoiceOver an accessibility representation of a button (the combined label, with Show on Map as an
action where it applies) and the switch as a toggle named by the plugin's title.

Unproven: whether status text in an iOS row inside a `NavigationLink` can be selected, and whether VoiceOver reaches
the Mac switch. Off screen SwiftUI exposes only the window and a group without an accessibility client, so a test of
the tree was tried and removed; neither was checked with VoiceOver on a running app.

### Pictures

Under `.build/interface-check/plugins-screen-2/`, `before/` rendered from real code (RelayBar from `12a5400` with only
the test-only Split Sample plugin added; mobile and shared from a scratch worktree at `12a5400`) and `after/` from this
branch, off screen, light and dark:

- Refused: `{before,after}/mac/relaybar-plugins-sheet-refused-{light,dark}.png`,
  `{before,after}/mobile/mobile-plugins-refused-detail-{light,dark}.png` (the plain sentence with the monospaced detail
  replacing the technical reason; the no-entry mark; no Retry).
- Failed with place: `{before,after}/mac/relaybar-plugins-sheet-split-{light,dark}.png` ("Failed on remote").
- Trouble rows on mobile: `{before,after}/mobile/mobile-plugins-trouble-{phone,pad,detail,phone-whole}-{light,dark}.png`.
- Reader closed and plugin page: `{before,after}/shared/plugins-detail-{light,dark}.png` (no "No feature loaded").
- On for one host: `{before,after}/shared/composer-remote-selected-{light,dark}.png`.
- The Mac window with every production plugin: `after/mac-window/` (no before set in this round; the earlier record's
  pictures at `8e6d4d5` are the comparison).

### Checks (second round for the Plugins screen)

`./scripts/test.sh all`, warnings as errors, after every change above: shared `CompositionTests` 169 (2 skipped; the
two new report tests), `ReaderCoreTests` 9, `MarkdownRenderingTests` 59 (2 skipped), `DocumentReviewTests` 54; RelayBar
`RelayBarTests` 461 (40 skipped), `ReaderKitTests` 549 (17 skipped) with its one expected failure
(`TestPluginMountTests`); mobile 175 Swift tests with its one known issue (the same step) and 8 XCTest cases. No
unexpected failure. `./scripts/test.sh parity`: 0 rows to fix. Both `Tests/Golden/viewer-answers.jsonl` files are
byte-identical to `8e6d4d5`. The order of sections and plugins is unchanged (the order tests pass unchanged).
`git diff --check`: clean.

Not exercised in a running app: nothing was launched or installed. The refused mark, the plain sentences, "Failed on
remote" and the plugin page without a Status section were seen only in off-screen pictures; selecting text, clicking a
row and VoiceOver on either app are unproven.
## Work item on file actions: one system in both apps

Branch `feat/file-actions`, from `fix/kernel-review` at `cc08501`. Every action of the design's §5.1 table, and the ones
it left out, is one `FileActionContribution` given to `ReaderKeys.FileActions` and drawn from the registry in every
place it appeared at `8e6d4d5`. How the system works is in [Composition](../system-specs/shared/composition.md); the
mobile side in [Mobile app](../system-specs/modules/mobile-app.md). Commits:

- `f9086bf`, `56b69a1`: golden data recorded from the code as it was, before anything moved: RelayBar's
  `Tests/Golden/file-actions.txt` (every menu bar item, a file's and a folder's row menu and accessibility actions,
  the library menu, the top row and More, the stage's keys, the window's keys in every mode, the find bar, in 15 local
  and 4 remote states) and the mobile app's (a row's menu and tap for each kind, a folder and the home folder, with
  the optional plugins at their defaults, all on and all off; the reader's bar, More menu for each viewer, find bar,
  navigation and Focus). Neither file changed after.
- `e566923`: both apps draw every action from the registry.
- `312ad6c`: the test-only plugin's file action, in both apps.

### The actions

| Action | Apps | Where | Defined |
|---|---|---|---|
| Open | both | Mac: row menu, ⌘↓ in the tree; mobile: row tap, row menu | once, `BuiltInActions.open` |
| Pin / Unpin (and Next) | both | Mac: Media, top row, F; mobile: row menu, reader bar | once, `BuiltInActions.pin`; mobile's pins come with Pinned Places |
| Delete / Move to Trash / Delete… | both | Mac: Media, top row, file row menu, ⌫ ⌘⌫ ⌦ in the window and the tree; mobile: row menu | once, `BuiltInActions.delete` |
| Export Exact Copy… / Save to Files | both | Mac: Media ⇧⌘E, More, file row menu, double click on a file with no preview; mobile: reader menu | once, `BuiltInActions.export` |
| Find… / Find in Document | both | Mac: Edit ⌘F, ⇧F; mobile: reader menu ⌘F | once, `BuiltInActions.find` |
| Find Next, Find Previous | both | Mac: Edit ⌘G ⇧⌘G, find bar; mobile: find bar ⌘G ⇧⌘G | once each |
| Previous file, Next file | both | Mac: Media, top row, ← → in the viewer; mobile: navigation beside the position or in its menu | once each |
| Add Comment / Comment on selection | both | Mac: Edit ⌥⌘M; mobile: reader menu | once, `BuiltInActions.addComment` |
| Open Quickly… / Open…, Open Folder…, Add Path…, Upload…, Download Folder…, Close, Undo, Redo Typing, Cut, Copy, Paste, Paste and Match Style, Delete, Select All, Search Library…, Back, Parent Folder, Refresh, Contact Sheet, Open Viewer, Full Screen, Play / Pause, Archive / Restore, Escape, Original, page Back and Forward, Open in Default App, Show / Hide Details, Done, Select, Verification's six | RelayBar | menu bar, library menu, folder rows, top row, More, Select mode, viewer keys | `LibraryActions`: the mobile app has no menu bar, library, local folders, contact sheet, archive, Select mode or originals |
| Follow log, Clear search highlights, Share file, Focus | mobile | row menu; reader menu; end of the reader bar | `MobileActions`: RelayBar has no log page, no highlight to clear from a search outside the find bar, no share sheet, and Full Screen is not Focus |

The table paired some actions that are not the same behaviour, and they stay apart so nothing a person does changes:
Open Viewer (Media, Return) shows the viewer for the selection while a row's Open shows that row; Full Screen is not
mobile's Focus; Open in Default App is not Share file. The Comments button is a page tool, not a file action.

Actions the table left out, now file actions: Escape in the viewer; ⌘↓ and ⌫ in the tree; the Mac find bar's
Previous and Next match; Select mode's Done; mobile's Clear search highlights; RelayBar's Edit items that go along the
responder chain (as `responderAction`). Not made file actions, as they act on no file: mobile's companion rows
("Open" and a companion's name), "Back to" the folder, the Comments list button, and the buttons inside messages
(Retry, Reveal in Finder, Remove from Recents, Dismiss).

### M1 settled

- `show(_:page:)` is gone from `FileActionHost`. Follow log asks the mobile service `PageShowing`.
- One way to confirm: an action's `confirmation`, asked by the host before it runs. Mobile's Delete… asks it with the
  file's path as the question's `subject`, which the question dialog shows as the Delete sheet; the five seconds to
  undo follow, and the removal first asks `checkStillOffered()`, so a plugin turned off during the wait removes
  nothing. `remove(_:commit:)` and `canRemove` are gone.
- `targets` names the files chosen for a `.selection` scope; `target` is the one when there is one.
- The host has no notion of one app: files chosen, file on show, ask, report, and services found by protocol.

### What adding an action costs now

Its value and one line in a feature's `run`, in the app's plugins list or a plugin's own features. The test-only plugin
in each app does exactly that and touches no production file; its action shows in the Mac's Media menu and a row's
menu and in mobile's row and reader menus, runs from there (a counter, no panel), and is nowhere without the plugin
(`testATestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName`,
`aTestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName`). No edit is needed to `MainWorkspace.swift`,
`ReaderMenus.swift`, `LibraryStore*.swift`, `ReaderScreen.swift` or the folder screen; an action that needs something
no host gives yet adds a service to the app's host (`LibraryActionHost`, `ReaderActionServices`).

### What a person could notice

Nothing is meant to be noticed: every title, symbol, shortcut, order, separator, enabled rule and confirmation word is
in the golden data, which is unchanged. Two timings move: mobile's row tap and menu items act within the tap rather
than on the next turn of the main actor, and ⌘↓ on a folder expands it through the store, after which the tree is
brought up to date at once (`InterfaceCheckTests` holds that it is expanded and shown when the key returns).

### Counts

Production Swift lines at `cc08501` and now: RelayBar 36,200 → 36,716; mobile 12,662 → 12,890; shared 15,910 →
16,339. The registry costs lines: every action now carries its own words, placements and rules, and both apps' screens
gained a host with services.

### Checks run

- `./scripts/test.sh all`, exit 0, warnings as errors: CompositionTests 157 (2 skipped), DocumentReviewTests 51,
  MarkdownRenderingTests 59 (2 skipped), ReaderCoreTests 9, RelayBar's 509 (17 skipped) and 434 (38 skipped), the
  mobile package's 132 Swift tests and 6 XCTest cases, RelayTransport's 48. Each app keeps its one expected failure,
  the test plugin's viewer that the stage does not show yet. Both `Tests/Golden/viewer-answers.jsonl` and both
  `Tests/Golden/file-actions.txt` are unchanged and their tests passed.
- Tests changed with the move, each asserting what it did before: the key tests compare action ids in place of the old
  enum's cases; ⌘↓ in the tree is checked through the tree's own key lookup; menu items are named by action id in
  place of a tag; the mobile viewer-site count is 10, as Find in Document now asks the screen's one `findsText`; a
  mobile test host gives the Open service, which a row's Open now asks for.
- Once, in a full mobile run, `selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied` threw its own timeout:
  it gives WebKit 6 seconds to report a text selection, and 131 tests ran beside it. It passed alone three times and
  in the next two full runs. It touches no file action code.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 fixture cases, 62 rows, 0 to fix.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator SDK: both succeeded.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed and no key, click, menu or sheet was used in either
app. Every menu, button, key, the Delete sheet and its five seconds, Share and Save to Files on screen are unproven;
the golden data shows what each place offers and its enabled state, read from the code that draws it, and the mobile
app was built, not run.

## Item 5: review fixes for file actions

Branch `feat/file-actions-2`, from `feat/file-actions` at `1addfa9`. Every finding of the review (F1 to F10) is fixed
as ruled; nothing was cut. Commits `c1ef189` to `490531c`, and the documentation commit after them.

### F3: the golden data, proven against `8e6d4d5`

A scratch worktree at `8e6d4d5` got only the recorders (`GoldenSurfaces.swift`, `ViewReader.swift`, the golden test
files and the mobile `GoldenViews.swift`), which read that commit's own views, menus and key handlers; nothing of the
branch's code went in. Each section was recorded there and on the branch, and compared line by line:

- RelayBar, lines 1 to 2020 (menu bar, rows, library menu, top row and More through the views, find bar, keys, key
  equivalents through AppKit's matching, the tree's keys through its outline, a double click, the window's keys
  through its key monitor, archived files on a host): identical. Added in this item, at the end: the icon grid's keys
  through the grid's own `keyDown` (`# grid.local`, `# grid.remote`), recorded at `8e6d4d5` the same way and
  identical; and what each viewer offers in place of a file (`# unavailable.*`), read through `UnavailableActions`.
  That view does not exist at `8e6d4d5`, whose failure messages drew their buttons inline behind states a test cannot
  set, so this section was checked against `8e6d4d5`'s view code by reading: a page or PDF offers Export Exact Copy…
  only over a host's limit and Open in Default App, the last prominent when there is no Retry; an image or a video on
  this Mac Reveal in Finder, prominent; a host's video Play original over its still, and Export Exact Copy… beside
  Retry once it failed to play; a host's image nothing beyond Retry.
- Mobile, the row, tap and bar section and the view section (rows, taps, presses, pinned places' menus, search
  header): identical except one ordering, below. The reader section's More, find bar and navigation cannot be drawn
  off screen on macOS (at `8e6d4d5` the reader's More is iOS-only); it is read from the actions through the reader
  screen's own `placeServices` and `shortcut`.
- The stage's keys cannot be driven off screen in either commit; they are read through `viewerKey`, which the stage's
  key press calls.

While proving it, the branch was found to have lost the Places list and Pin on mobile: Pinned Places was offered in
the app's realm, where the screens do not read places. `c1ef189` offers it in each host's own realm, as at
`8e6d4d5`.

### F1: tests go through the path a person's input takes

- ⇧F, the window's keys and the tree's ⌘↓ and ⌫ go through the window's key monitor, the document's key routing and
  the tree's own outline (`d92d0a2`); `MediaKeyboardShortcuts.opensFind` and `MediaKeyAction.resolve`, which only
  tests called, are gone with their tests. The real handler shows that ⇧F does nothing over a JSON file: the reader
  shows JSON as a page of kind `.html`, as at `8e6d4d5`, so this is not a change; the test now says so.
- The mobile golden and the plugin tests make a row's host with `FolderScreen.rowActions` and the reader's stepping
  and Focus with `ReaderScreen.placeServices`, the code the screens run; without the iPad's controls neither is
  offered, and beside another reader Focus is not.
- The test-only plugin's action is proven on every surface it names, in both apps: RelayBar's Media menu (shown,
  hidden for another kind, runs), a row's menu, the top row and More (`PlacedActions.shown`, which the views draw), and
  S in the viewer (`viewerKey`, which the stage's key press calls); mobile's row menu, the reader's bar, More and its
  iPad shortcut.

### F2: actions moved onto the registry

Found and moved, each looking and acting as before: RelayBar's Select and Done over the icon grid (`select-mode`);
the grid's Escape, Return, G, F and double click (keys at `fileGrid`, `primary`); Escape from the window
(`unhandled`); Export Exact Copy… and Open in Default App in the page's and the PDF's failure messages; Reveal in
Finder in the video's and, found in the final sweep, the image's failure message; Play original over a host video's
still, also found in the final sweep (all `.unavailable`). Mobile's Unpin, Move Up and Move Down in a pinned place's
menu (`pin-place`, `move-place-up`, `move-place-down`); Open <companion> in a row's menu (`open-companion`, one item
per companion); the pin buttons of a folder's header and of search results; Unpin where a folder failed. The final
sweep of both apps' buttons left only what acts on no file: Retry, Dismiss, Stop, Cancel, Clear Search, Show all
files, Clear Filters, the start page's recent and host items, and comments' own Edit and Delete.

### F4: one contract

Placements are roles, named once in ReaderCore (`FileActionPlacement`); each app maps them to its surfaces in one
place. Shortcuts and keys are shared values (`KeyShortcut`, `ActionKey`, `KeyPlace`, `KeyConditions`). AppKit
selectors left the contract (`StandardCommand`, mapped by `ReaderMenus`), and so did the start page: an action says
where it `requires` a condition, which the host answers (`holds(_:at:)`). Mobile's service protocols are public, and a
plugin brings services with its action (`using(_:)`), so a new reader action needs no edit to `ReaderScreen`. An
action says what it `needs`. The same-meaning test, applied to every shared action:

| Action | Same to a person? | Platform difference, where |
|---|---|---|
| Open | yes: shows the row's file or folder | ⌘↓ also expands a Mac folder row; mobile says Open Folder on a folder (`openTitle`) |
| Delete | yes: removes the file, with time to undo | the removal service: Mac moves to Trash or deletes a host's files after 5 s; mobile asks, then 5 s (`FileRemoval`) |
| Export | yes: an exact copy outside the app | Export Exact Copy… with a save panel; Save to Files with the document picker (`exportTitle`) |
| Find, Find Next, Find Previous | yes | none |
| Previous, Next | yes: the file before or after in the folder | mobile's arrows point up and down (`stepsVertically`) |
| Add Comment | yes | none |
| Pin | no | split: `pin-and-next` (RelayBar pins files and moves on) and `pin-place` (mobile keeps a place); the parity ledger says why |

### F5: an action that needs the viewer's session

Neither host gives a session yet, so an action that needs one (`needs: [.session]`) is offered nowhere: not in a
menu, bar or key. The viewer stage (Task 120, stage step 2) must give the host the session of the viewer on show. A
test in each app, against the real hosts, holds that the action is offered nowhere and marks the stage's work as a
known issue (`testAnActionThatNeedsTheViewersSessionIsNotOfferedUntilTheStageGivesOne`,
`anActionThatNeedsTheViewersSessionIsNotOfferedUntilTheStageGivesOne`).

### F6: clashing keys

Each action claims its shortcut and each key at its place; a second claim fails the later feature with "… is already
given by …", shown under its plugin on the Plugins screen. Tested in both apps with a plugin taking ⌘F (Find's menu
key equivalent) and one taking a viewer key (G on the Mac, the contact sheet's; ⇧F in a mobile document, Find's): the
plugin fails with its reason, its action is nowhere, and the app's action keeps the key. Built-in keys run without an
enabled check, as at `8e6d4d5`.

### F7: nothing names an action

The row tap and a double click run the action placed `primary`; ⌘↓, ⌫ and the rest are the actions' own keys.
`ActionNamingTests` in each app scans the production sources: outside the files that define actions, nothing names
one of the action lists' members (other than where a feature gives them) or compares with an action id. The helper's
operation names ("delete", "archive") are not action ids.

### F8: confirming

RelayBar asks an action's question through its panels, `ReaderPanels.confirmAction`, as it asks before replacing an
upload or an export: a warning alert, the confirm button first and drawn destructive for a destructive question,
then Cancel. Without a window it still asks; nothing is dropped. Mobile asks with its dialog as before. Tests answer
through recording panels or the question object and stop at the decision.

### F9

- A mobile question left open when its screen went away was never answered: the waiting action and the screen's
  host stayed held by each other. The dialog now answers no when it disappears (`ActionQuestions.dismissed`).
- ⌘↓ expands through the outline, then shows the folder, as at `8e6d4d5`; the tree's rows are brought up to date when
  the key returns, the call SwiftUI made a moment later before. The tree section (selected row, folder, expansion)
  is identical at `8e6d4d5`. Scroll position was not compared: the fixture's tree is too short to scroll.
- Two enabled menu items cannot share a key equivalent: a second claim is refused (F6), and
  `testNoTwoMenuItemsShareAKeyEquivalent` walks every item of the menus with the test plugin mounted.

### F10

`selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied` waits for the comments model to attach and for its
selection, with a one-minute limit on the test, in place of a six-second deadline. The mobile suite was run 30 times
off screen: 29 passed with the two known issues; run 22 failed `listingYieldsToForegroundPage`, which waited two
seconds for the listing to begin while a Release build loaded the machine. `490531c` has the test wait for the
listing's and the page's own signals, with a one-minute limit, in place of the two seconds.

### What a new action costs

Its value and one line in a feature's `run`. It lists its placements once by role and appears where each app has
them; its keys are checked against every other action's; if it needs something no host gives, it is not offered
rather than broken. The test-only plugin in each app touches no production file.

### The panel incident

While recording the double-click section, a test reached Export Exact Copy… for a file on this Mac, whose save panel
was opened directly, not through the app's panels; a real save panel opened in the test process and may have shown on
screen. The process was stopped and the case removed. `3753f5e` routes a local export's file, folder and replace
questions through the same panels as a host's, which tests answer; no test can reach a real panel now.

### What a person could notice

One thing: with Log Follow and Delete with Undo on, a mobile row's menu lists Follow log, Pin, Delete…, Open, the
order the actions declare. At `8e6d4d5` the menu drew items in the order their plugins' features had last loaded, so
pinning a place, which reloads Pinned Places, moved Pin; the recorded rows of `8e6d4d5` already list them as now.
Nothing else is meant to differ.

### Counts

Production Swift lines at `1addfa9` and now: RelayBar 36,716 → 36,880; mobile 12,890 → 13,057; shared 16,339 →
16,489.

### Checks run

- `./scripts/test.sh all`, warnings as errors: exit 0. RelayBar 515 tests, 17 skipped, 0 failures; mobile 137 tests
  passed with 2 known issues (the existing preview one and F5's session one); transport 48 passed; composition passed.
  RelayBar's one expected failure is unchanged and F5 adds its own expected failure naming stage step 2.
- `./scripts/test.sh parity`: 62 rows, 0 to fix, 36/36 fixture cases.
- Both `Tests/Golden/viewer-answers.jsonl` files unchanged; in both `file-actions.txt` files no existing line changed,
  sections were only added.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`): succeeded. Mobile build for the iOS Simulator: succeeded. No Mac
  source file was added, so the Xcode project is unchanged.
- `git diff --check`: clean.

Not exercised in a running app: nothing was launched or installed and no key, click, menu, alert or sheet was used in
either app.

## Item 5: second round of review fixes

Branch `feat/file-actions-3`, from `feat/file-actions-2` at `465ed99`'s parent (`090df00`). Every ruling of the second
review (G1 to G7) is fixed; nothing was cut. Commits `465ed99`, `2b0e730`, `b93503c`, `7217bcf` and the documentation
commit after them.

### One premise kept as at `8e6d4d5`

G4 asks that a shortcut work wherever an app has a keyboard. On mobile at `8e6d4d5`, Save to Files (⇧⌘E on the Mac)
and Comment on selection (⌥⌘M) took no shortcut on an iPad; giving them one would change what a person does. Their
More items say `keyed: false`, which now means "this item takes no shortcut", and the reader screen leaves them
without one. Every other action, a plugin's included, gets its shortcut wherever the app has a keyboard.

### G1: a clash is a press, in any realm

- Found: claims were per place and per realm; a host's plugin and the app's actions were never compared, and a
  `window` key was not compared with a `viewer` key or a menu shortcut.
- Changed: an action claims each press it could answer in each part of a screen and each state (`PressRegion`,
  `KeyPlace.regions`, viewing, selecting, on a file); the kernel compares claims across the realms a collector sees
  together for a key that asks (`claimsAcrossRealms`, only `ReaderKeys.FileActions`; other keys keep their per-realm
  rule, which `testASharedClaimIsRefusedByTheSameRule` holds); the later feature in the tree fails, whichever lands
  first. Mobile now mounts a reader plugin's features for a host's realm there (`ReaderPlace.host`); no built-in
  plugin has any. To keep Play's Space (viewer) and Select's Space (window, while selecting) apart, Play's key says
  `notSelecting`: the window's monitor answers Space first while selecting, so the viewer never saw it then.
- At `8e6d4d5` no window key shared a press with a menu bar key equivalent (the `# keys` and `# keyeq.*` sections),
  so no built-in pair depends on which runs first; a plugin can no longer land in that ambiguity.
- Tests: `ClaimsAcrossRealmsTests` (tree order whichever lands first; siblings and a replacing id do not clash); the
  Mac's `testAPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason` (⌘F menu, G viewer, G window against the
  viewer, a window ⌘F against Find's menu shortcut, a remote-realm plugin taking ⌘F); mobile's
  `aPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason` (⌘F, ⇧F, a host-realm plugin taking ⌘F). Each reads
  the reason from the Plugins screen's composer.

### G2: one screen effects seam per app

- Found: Reveal in Finder, Open in Default App and the folder panel called AppKit directly; every test store began
  with the live panels.
- Changed (`465ed99`): RelayBar's `ScreenEffects` (alerts, panels, Finder, opening a URL or file) and mobile's
  (opening a URL, the share sheet, Save to Files) are the only callers; their live forms ask `ScreenEffectRefusals`,
  which in a test process records the request and fails the test, unless a test watches for it. `ReaderPanels.live`,
  the app's quit and update questions, the socket reveal, About, the browser opener and links in pages go through
  them.
- Tests: `ScreenEffectsTests` in each app: the scan (`ScreenEffectScan`) finds no direct call outside the seam's own
  file, by path; a self-test that it catches each call; the live seam refuses in a test and lists what was asked; a
  store left with its live panels shows nothing.

### G3: how each golden section was recorded

Recorded by `8e6d4d5`'s own code: at `f9086bf`, whose production code is `8e6d4d5`'s but for one access level
(`libraryMenu` made internal): each state's menu bar items (`menu.*`), rows and their accessibility actions
(`row.*`), the library menu (`library`), and `# keys` through `MediaKeyAction.resolve`, the resolver `8e6d4d5`'s
window monitor called. In a scratch worktree at `8e6d4d5` (first round, F3; not run again in this round), through
that commit's views, menus and handlers: `view.*` (the top row and More drawn by the views), `view.find bar`,
`keyeq.*`, `tree.*`, `doubleclick.*`, `# window keys`, `grid.*`, and on mobile the rows, taps, presses, pinned
places' menus and search header.

Compared by reading, unproven by test: the `top …` and `more …` lines inside each state section (written at
`f9086bf` from store properties that transcribe the views; the drawn buttons are proven by `view.*`), `# find bar`
(written as literal lines at `56b69a1`; the drawn bar is proven by `view.find bar`), the `stage …` lines (a
transcription of `8e6d4d5`'s `onKeyPress`, which cannot be driven off screen), `# unavailable.*`, and mobile's reader
More, find bar and navigation (iOS-only views at `8e6d4d5`). The branch's recorders now read the same lines through
`PlacedActions.shown`, `windowKey` and `viewerKey`; equality with those lines shows the branch agrees with the
transcription, not with `8e6d4d5`.

### G4: the smallest plugin, in both apps

The test-only plugin's action, the same text in each app's tests:

```swift
static let action = FileActionContribution(
  id: "test-sample-action", placements: [.rowMenu(order: 9, separatorBefore: true)],
  shortcut: KeyShortcut("s", modifiers: [.control, .option, .command]), title: { _ in "Sample Action" },
  isVisible: { context in context.targets.contains { $0.file?.kind == kind.id } }, act: { _ in runs += 1 })
```

- A shortcut is declared once; the Mac's window monitor takes one no menu bar item carries
  (`LibraryActionHost.shortcutKey`), mobile's reader screen takes one no More or find bar item decides
  (`ReaderShortcuts`). Each app draws it beside items where it draws shortcuts; the Mac's More now draws a keyed item's
  shortcut (no built-in Mac More item is keyed and shown).
- `order` has one meaning in both apps; a row's menu sets its primary action apart (`rowMenu`), the Mac first and
  mobile last, as each had Open. Open is placed only `primary` now.
- Mobile's folder header and Go page draw `folderBar`, a failed folder `folderUnavailable`; Pin names both.
- An action at a role drawn by its symbol, with none, is refused through the kernel (`refusal(of:)`).
- Keys and `isEnabled`, key by key at `8e6d4d5`: ⌫, ⌦, ⌘⌫, ⌘⌦ (window, list) called `deleteSelected`, which
  shows why it cannot delete; ← and → called the store's navigation, which acts without a selection; the viewer's
  Space fetched a host's video before its player existed; the viewer's G toggled the contact sheet while scanning; ⌘↓
  in the tree expanded a folder during a file operation, and Return and G on the grid opened. These declare
  `keysActWhileDisabled` and behave as before. F (window, grid), Space while selecting, ⇧F and Escape were guarded by
  the same condition as their `isEnabled`, so respecting it changes nothing. A plugin's key never runs while it is
  disabled.
- Tests: the smallest plugin in each app (row menu, shortcut through the Mac's key monitor and mobile's
  `ReaderShortcuts`, nowhere without the plugin); a plugin on every viewer surface whose key does nothing while
  disabled; the refusal case in each clash test; the unchanged golden files.

### G5: every surface answers its question

- Found: a pinned place's menu, the Go page and a failed folder made a fresh `ActionQuestions` no screen showed.
- Changed: those ask through the host workspace's questions (`ActionQuestions.workspace`), which the workspace shows
  and answers no when it goes away. RelayBar asks every question synchronously through its panels.
- Tests: `anActionThatAsksFirstAsksOnEverySurfaceThatRunsIt` (mobile: place menu, Go page row, folder bar, failed
  folder, row menu, reader bar and More; no, yes, and the screen going away) and
  `testAnActionThatAsksFirstAsksThroughTheAppsPanelsOnEverySurface` (Mac: Media menu, row menu, library menu, top
  row, More, viewer key).

### G6

Mobile's plugin tests build the reader's host with `ReaderScreen.actionHost` and rows with `FolderScreen.rowActions`.

### G7

`ActionNamingScan` takes the ids of the running registries (the Mac's both realms; a mobile host's with every plugin
on), fails on any literal equal to one outside the files that define actions by path, on any member of the action
types through any alias, and allows by path a literal that means something else (the broker's "delete", a comment's
"open"), each with its reason. `missedDodges` checks each way around it.

### What a person could notice

Nothing is meant to differ from `8e6d4d5`. A plugin's shortcut working on an iPad's reader is new, but no
production plugin has one.

### Checks run

- `./scripts/test.sh all`, warnings as errors: exit 0. RelayBar 521 tests, 17 skipped, 0 failures, its one expected
  failure (the test-only plugin's viewer) and the session one unchanged; mobile 143 tests passed with exactly its 2
  known issues; transport 48 passed; composition 160, 2 skipped, 0 failures.
- `./scripts/test.sh parity`: 62 rows, 0 to fix, 36/36 fixture cases.
- Both `viewer-answers.jsonl` and both `file-actions.txt` files unchanged in this round.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile build for the iOS Simulator: succeeded.
- `git diff --check`: clean.
- The mobile suite, run 30 times off screen after the last code change: 30 passed with the 2 known issues. Before it,
  a first set of 30 failed twice, both in `webKitAssetCallbacksAndStop`, which gave the asset read two seconds by the
  clock; both failures came just after two seconds while the machine was loaded. The test now waits for the task's own
  finish or failure, with a one-minute limit on the test.

Not exercised in a running app (unproven): nothing was launched or installed; no key press, click, menu, alert,
sheet or panel was used in either app. A plugin's shortcut on an iPad keyboard, the Mac's More drawing a keyed
item's shortcut, the workspace's question dialog on screen and the stage's keys were checked only through the code
the screens call.

## Item 5: third round of review fixes

Branch `feat/file-actions-4`, from `feat/file-actions-3` at `6f27df5`. Every ruling of the third review (J1 to J8) is
answered; nothing was cut. J6 was done in `6f27df5`.

### J1: the app's own keys are claims

- Found: a plugin could take a key the app answered outside the file actions (⌘Q, the tree's arrows, a field's
  typing, ⌘O on iPad), and the two apps could answer differently about one plugin.
- Changed: `AppKeys` in ReaderCore, one table of every key either app answers itself, by part of a screen and state.
  Each app gives it as one reservation, less its own actions' claims, first in the feature that gives its actions
  (`FileActionContribution.appKeys(besides:)`); `FileActionRegistry` never draws or runs it. A viewer's or unhandled
  key with modifiers, a document key without, and a key outside `Key.characters` (the ANSI keys both platforms name
  alike) are refused. Mobile's Delete with Undo gives Delete without keys; the table holds them.
- Tests: both apps mount the same `KeyProbe` list and must accept or refuse each alike, with the same rule
  (`aPluginGetsTheSameAnswerAboutAKeyInBothApps`, `testAPluginGetsTheSameAnswerAboutAKeyInBothApps`). Completeness,
  without listing the table: RelayBar walks its installed menu bar (`testEveryKeyEquivalentOfTheMenuBarIsAClaim`),
  reads `StandardKeyBinding.dict` (79 bindings an action could name), and sends every key with all 16 modifier sets
  to the tree, the grid, the search results and the comment editor in a quiet window, recording what each keeps; both
  apps name every key handler in their sources with what it answers (`KeyHandlerScan`, an unnamed site or an unused
  entry fails). The probes found two gaps, now in the table: the tree's ↑↓ and the search results' ⎋↑↓ with every
  modifier. Video's J, K and L were not added: no handler in either app answers them (AVKit's own keys, unproven).

### J2: one declaration, one meaning

- Found: `viewerMenu(keyed:)` switched a shortcut off by placement.
- Changed: `keyed` is gone. `KeyShortcut.reach` is `.everywhere` unless an app's own action says `.appMenu`: Export
  (⇧⌘E) and Add Comment (⌥⌘M), which iPad never took at `8e6d4d5`, and Full Screen Viewer (⌃⌘F). Both apps read
  `screenShortcuts(in:)` and `drawnShortcut(_:at:)` from `AppSurfaces`.
- Tests: the golden files, unchanged; the roles tests; `aPluginsKeysAndShortcutActInTheReaderOnIPad`.

### J3: what a shortcut acts on

- Found, by reading the sources: mobile's folder rows are buttons in a scroll view; no row takes keyboard focus the
  app reads, so a shortcut there has nothing in focus. Focus hides the sidebar, never the reader's bar, so
  `ReaderShortcuts` behind the bar keeps working in Focus.
- Changed: the rule is written on `shortcut` and in the system spec: it acts on the file on show or the files chosen;
  where nothing is in focus it does nothing.
- Tests: `aPluginsKeysAndShortcutActInTheReaderOnIPad` reads the shortcuts and keys the reader takes for the file on
  show, which do not depend on the bar; that they work in Focus rests on reading the view (unproven on a device).
  Full Keyboard Access focus on an iPad row: unproven.

### J4: keys at places on iPad

- Found: iPad took no `viewer` or `document` key, though its reader is both places.
- Changed: `ReaderKeyPresses` takes the keys of the place on show (an image or video is `viewer`, a page or PDF
  `document`), held `viewing`, `notSelecting`, `onFile`, and none while the find field has focus. ⇧F now opens Find in
  the reader on iPad. Each role and place says which app has it.
- Tests: `mobileDrawsTheRolesTheContractSays` and `testRelayBarDrawsTheRolesTheContractSays` (`PlacementScan`); the
  iPad keys test above.

### J5: a question belongs to its window

- Changed: the static `ActionQuestions.workspace` is gone; each scene keeps its own and gives it to its workspace.
- Test: `aQuestionBelongsToTheWindowThatAskedIt` (two workspaces; one going away answers its own question no and
  leaves the other open).

### J7: naming scan

- Changed: an allowance names its path, its literal and the code on its line, with its reason; an unused allowance
  fails. RelayBar's scan turns every plugin in `ReaderPlugins.all` on first. A literal made by concatenation or an
  escape cannot be scanned and is forbidden in the system spec.
- Test: the self-test's allowed file (line 1 allowed, line 2 flagged).

### J8: a SwiftUI menu item's shortcut

- Found: in a quiet window, `performKeyEquivalent` with ⌃⌘J returns false for a SwiftUI `Menu` item's shortcut while the
  menu is closed. It is a label, so More's ⌘F never runs Find twice.
- Test: `testAMoreItemsShortcutIsNotALiveKeyEquivalent` (the item's action does not run).

### The contract, as it now reads

`FileActionContribution.shortcut`: "Its shortcut, declared once, with one meaning in both apps. It acts on what is in
focus: the file on show, or the files chosen; where nothing is in focus it does nothing and the app claims nothing for
it. Each app takes it wherever it has a keyboard and a file in focus, while the action shows and is enabled there,
unless text is being typed: RelayBar in the reader's window, wherever the focus is, by the action's menu bar item when
it has one and otherwise by the window; mobile on iPad with a keyboard in the reader, the one screen with a file in
focus (its folder rows take no keyboard focus), by the action's item in More or the find bar when it has one and
otherwise by the reader screen, whether or not the reader's bar is hidden. A placement never switches it on or off:
only `ShortcutReach` narrows where it reaches, and only for the app's own actions. Each app draws it beside an item at a
role where it draws shortcuts (`AppSurfaces.drawnShortcut`)."

`KeyPlace`: `window`, `fileList`, `fileGrid` and `unhandled` are RelayBar only; `viewer` is the stage on the Mac and
the reader showing an image or video on iPad; `document` is the page on show on the Mac and the reader showing a page
or PDF on iPad. A key at a place an app lacks still claims there.

### Roles per app (`AppSurfaces`)

| Role | RelayBar | Mobile | Shortcut drawn |
| --- | --- | --- | --- |
| appMenu | menu bar | none (no menu bar; its items sit in More) | RelayBar |
| primary | double click | row tap | |
| rowMenu | sidebar row menu | row context menu | |
| rowBar | none | folder row bar | |
| listMenu | library menu | none | |
| placeMenu | none (no pinned places) | pinned place's menu | |
| viewerBar | top row | reader bar | |
| viewerBarEnd | none | reader bar's end | |
| folderBar | none (the start page spans hosts) | folder header, Go page | |
| viewerMenu | More | More | both |
| navigation | Previous/Next | Previous/Next | |
| choosing | Select mode | none | |
| findBar | find bar | find bar | mobile |
| unavailable | failure messages, a host video's still | none | |
| folderUnavailable | none | a folder that failed | |
| key | window monitor and views | reader (`ReaderKeyPresses`) | |

Shortcuts taken: RelayBar by `appMenu` items or the window; mobile by `viewerMenu` and `findBar` items or the reader.

### Each key and where it is claimed

| Keys | Region | Claimed by |
| --- | --- | --- |
| ⌘, ⌘H ⌥⌘H ⌘Q ⌘M ⇧⌘/ | everywhere | `AppKeys` (RelayBar menu bar) |
| ⌘O ⇧⌘O ⌘W ⌘Z ⇧⌘Z ⌘X ⌘C ⌘V ⌘A ⌥⇧⌘V ⇧⌘F ⌘[ ⌘↑ ⌘R ⌃⌘F | everywhere | RelayBar's `LibraryActions`; `AppKeys` on mobile |
| G, Space (not selecting), ⎋ | viewer | RelayBar's actions; `AppKeys` on mobile |
| F, Space (selecting), ⎋ | window, grid, unhandled | RelayBar's actions; `AppKeys` on mobile |
| ⌘↓ (list), ↩ and G (grid) | list, grid | Open (`BuiltInActions`) |
| ⌫ ⌦ ⌘⌫ ⌘⌦ | window, list | Delete on RelayBar; `AppKeys` on mobile (Delete gives none) |
| ⌘F ⌘G ⇧⌘G, ⇧F | everywhere; document | Find family (`BuiltInActions`) |
| ← → while viewing | window | Previous, Next |
| ⇧⌘E ⌥⌘M | everywhere (menu bar only) | Export, Add Comment |
| ⌘O ⌘K | everywhere | `AppKeys` (iPad File Search, Open location) |
| Space ↩, ↑↓ with any modifiers, ←→ and characters with none, ⇧, ⌥, ⇧⌥ | list | `AppKeys` (the tree) |
| ⌘A ⇧⌘A, Space and arrows with any modifiers | grid | `AppKeys` (the grid) |
| Space and arrows, plain and ⌥ | viewer | `AppKeys` (video player) |
| Space and arrows with none, ⇧, ⌥, ⌘, ⇧⌥, ⇧⌘ | document | `AppKeys` (scrolling) |
| every key without ⌘; ⌘ and ⇧⌘ arrows, ⌃⌘ and ⌃⌥⌘ ↓←→, ⌘⌫, ⌘., ⌘Space ⌃⌘Space ⌥⌘Space, ⌘↩; ⎋↑↓ with any modifiers | typing | `AppKeys` (text, comment, search results) |

### What a person could notice

On an iPad with a keyboard, ⇧F in the reader opens Find, as in a RelayBar document. A plugin's keys at the viewer and
the document work in the iPad reader. A plugin asking for a key either app keeps is refused in Plugins, with its
reason. Nothing else is meant to differ from `8e6d4d5`.

### Checks run

- `./scripts/test.sh all`, warnings as errors: exit 0. RelayBar 531 tests, 17 skipped, 0 failures, its two expected
  failures (the test-only plugin's viewer and the session one) unchanged; the reader's 435, 38 skipped, 0 failures;
  mobile 149 tests passed with exactly its 2 known issues; transport 48 passed; composition 160, 2 skipped, 0
  failures.
- `./scripts/test.sh parity`: 63 rows, 0 to fix, 36/36 fixture cases.
- Both `viewer-answers.jsonl` and both `file-actions.txt` files unchanged.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile build for the iOS Simulator: succeeded.
- `git diff --check`: clean.
- The mobile suite, run 30 times off screen after the last code change: 30 passed with the 2 known issues. Two earlier
  sets of 30 each failed once, in tests this round did not touch, both waits measured by the clock that a loaded
  machine overran: `breadthFirstResumeAndDeferredSearch` gave the index three seconds to reach its paused folder (the
  failed run took five); it now waits for the fixture to be asked for that folder. `leavingServiceAndBackgroundingReleaseTheGrant`
  gave the network process three seconds to let go of a closed page's website data (the failed run took nineteen);
  the tests now retry until the store is removed, bounded by a one-minute test limit (`removeTestStore(_:attempts:)`;
  the gallery and the web view check keep their thirty attempts).

Not exercised in a running app (unproven): nothing was launched or installed; no key press on an iPad, click, menu or
panel was used in either app. Unproven by test: AVKit's own keys in a video (J, K, L), a web view's keys beyond the
scrolling ones the table holds, whether an iPad text field takes a shifted key command before the reader, Full
Keyboard Access focus on an iPad folder row, two readers side by side on iPad each registering the same shortcuts,
and the Services menu's keys, which other apps choose.

## Items 1 to 2: fifth round of review fixes

Branch `fix/kernel-review-5`, fast-forwarded to `fix/kernel-review-4` (`12a5400`) and built on it; no history
rewritten. The fifth review's rulings W1 to W10.

| Item | What was found | What changed | Covering test |
| --- | --- | --- | --- |
| W1 (`6025f6f`) | The tree builders named built-in plugins and kinds: the Mac's `previewNodes` chose nodes by `"image"`, `"video"`, `"pdf"`, and built `search.pdf` itself; mobile's `FormatFeature` held a fixed list of formats. The scan read only switchable plugins. | Each built-in plugin brings its own nodes from its file, at the reader's sites, with its kinds, viewer and reader part (`ReaderKit/Plugins/ImagesPlugin.swift` and the rest; `BuiltInKinds` keeps only the shared lists). The Formats and Documents sites hand a plugin its row of Settings > Previews (`ReaderFormatsSite.format`, `ReaderDocumentsSite.isOn`). Mobile's formats come from each plugin's `BuiltInFormats` part; the node keeps its id `formats`. The scan takes every plugin of the list, built in or not, and names each by its id, its node ids at every site and its reader part's kinds, additions and rows (`PluginNameScan.names(of:sites:in:)`, which fails if a site is left unbuilt). Each app's `later` list, and the shared one, fail on a new hit and on a stale entry. | `PluginNameScanTests` in both apps; `SharedPluginNameScanTests.testEveryPluginOfAListIsNamedByItsIdItsKindsAndItsNodes`, `testALaterListFailsOnANewHitAndOnAStaleEntry` |
| W2 (`1b9b9f5`) | The offers check counted the test's own reads. | Each read through `service`, `port` or `contributions` is kept with the module of the code that made it (`#fileID`); `OfferReaders.unread` leaves out reads made from the calling test's module and from `CompositionFixtures`. Clearing the reads after the fixture's setup, as the ruling put it, was tried first: it dropped RelayBar's own port for Website Labels' board, which the app resolves once at launch, and the check then failed on an offer the app does read. Keeping each read's module counts what the app's code reads whenever it read it and nothing a test or its helper read. | `OfferReadersTests.testAnOfferReadOnlyByTheFixtureIsReportedUnread` (a fixture's read is unread, an app read made before it counts); both apps' offer checks |
| W3 (`6025f6f`) | The reader tests' list was a hand copy. | `ReaderPlugins.mounted` is the reader's list; `RelayBarComposition.plugins` and `ReaderTestHost.plugins` use it. | `PluginListTests.testRelayBarsListIsTheReadersListPlusRelayBarsOwn` |
| W4 (`6025f6f`, `f4eb34f`, `d96e5f1`) | A new plugin broke the build-44 tests, the hand-kept failed-node sets, four project lines, and the exact-list checks of ids, nodes and screen order. | Build 44's tests check a subset: each id it wrote still loads. `FailedNodeTests` in each app fails each node of every plugin in the list in turn and compares the report with the declarations (`FailedNodeCheck`); a plugin's hand-written expectations live in `Tests/…/Plugins/<id>.swift` and the completeness test finds them by id, a missing or stale file failing. `RelayBar/Plugins/` is a synchronised folder (project object version 77). The checks of ids, nodes and order keep every shipped plugin's id, nodes, group and place, and let a new plugin go where it declares. | `FailedNodeTests` (both apps), `XcodeProjectSourcesTests`, `Build44PluginChoicesTests`, `build44PluginChoicesLoadForTheAppAndEachHost`, `PluginTests`, `PluginsScreenTests`, `PluginMapTests` |
| W5 (`1b9b9f5`) | A wrong node name in `needs:` left an effect "not working" for ever. | When the tree is planned, each `needs` must name a node the plugin brings in that place, on or off; otherwise the plugin is refused: "Plugin “Renderer” is refused: “Renders .x files” needs its node “preview.typo”, which it does not bring at the app's root." A place where the plugin brings no node at all (Comments while the reader's window is closed) is not checked there; the need is unmet and the report says so. | `NeededNodeTests` (three cases) |
| W6 (`6025f6f`) | `failing` was callable from production code; any folder named `Plugins` was exempt. | The kernel's means is `package` (`replacingNode`); `failing` lives in `CompositionFixtures/FailingPlugins.swift`, which no app's production code links. Only the five known plugin folders, by full path, are exempt. The scan finds a `failing` or `replacingNode` call. | `testAPluginFileIsOneInAKnownPluginFolder`, `testAPluginsFolderElsewhereAndAFailingPluginAreFound` |
| W7 (`a64f9b4`) | Mobile's "Places lists nothing" was a declaration check. | It also reads the host workspace's `pinned` list, which Places draws, with the plugins on and off. | `contributionsFollowTheirHostRealm` |
| W8 (`95ca221`) | Pinned Places with `saved-files` failed did not say pinning was gone; seven plugins declared nothing. | Pinned Places declares "Pins from a file's menu and the reader's bar", needing `saved-files`; the Pin buttons Places and search draw follow the list's declaration and stay. Every switchable plugin now declares what a person does through it, with its node: Prompt Search "Finds images by their prompts" and Website Labels "Names websites" (in their shared files, both apps), Reconnect on Wake "Retries waiting tunnels on wake", Delete with Undo "Deletes files with Undo", HTML Scripts "Runs scripts in HTML files", Localhost Compatibility "Opens websites as localhost" (`PluginEffect`, a key for an effect no code reads as a value). | each plugin's own file under `Tests/…/Plugins/`; `FailedNodeTests` |
| W9 (`47a00f0`) | Notebook and Table were worded "Renders .ipynb files" (one line per extension for a table) on the Mac and "Shows notebook files" on mobile. | One wording from the shared plugin files, `PreviewPlugins.notebookEffect` and `tableEffect` ("Shows notebook files", "Shows table files"), applied with `PluginDeclaration.worded`. The behaviour difference is the `To fix` row "A notebook or table while its preview's node is down" in `ux-parity.md`, owed by the viewer stage; viewer behaviour unchanged. | `notebook-preview.swift` and `table-preview.swift` in both apps |
| W10 | The record understated the HTML Scripts change. | Recorded here: on mobile the HTML Scripts row's status line used to read "Running", from the app-wide node; it now reads "Running on <host>" while a host is shown, and there is no status line while none is (the plugin is on and nothing of it is placed). Off, it reads "Off" as before. | none needed; the node was unread at `8e6d4d5` |

### What a person could notice

- On either Plugins screen, while a node of Pinned Places, Prompt Search, Website Labels, Reconnect on Wake, Delete with
  Undo, HTML Scripts or Localhost Compatibility has failed, the row and the plugin's page now say "Not working until
  fixed: … (Failed: reason)". Nothing changes while nodes run.
- RelayBar's Notebook Preview and Table Preview, with a node failed, say "Shows notebook files" or "Shows table files"
  instead of "Renders .ipynb files" or "Renders .csv files, Renders .tsv files".
- The mobile HTML Scripts status line, as in W10.
- Nothing else: plugin ids, node ids, saved choices and the Plugins screens' order are unchanged, checked by
  `PluginTests`, `PluginsScreenTests`, `PluginMapTests` and the build-44 tests. What a person opens, sees and does with
  PDF, image and video files is unchanged: the Mac's `PDFViewerTests`, `MediaFeatureTests`, `PreviewPluginTests`,
  `BuiltInKindsTests`, `ContractAdapterTests` (the `pdf` search source) and mobile's `PDFReaderTests` and
  `MobileTests` pass unchanged, both golden viewer-answer files are byte-identical to `8e6d4d5`, and the Mac's 29
  off-screen pictures of each viewer (`ViewerPictureTests`, `PDFViewerTests`: image, video, PDF with find, outline,
  a locked file and one over its limit, each page kind, light and dark) are identical pixel for pixel to the same
  pictures drawn at `8e6d4d5` (see Checks). The opt-in snapshot tests were skipped in the suite runs, as they are by
  default, and mobile drew no pictures.

### The `later` lists

Each entry is a place that still names a particular plugin's kind or viewer, with the stage of Task 120 that removes it.
The scan fails on a hit not listed and on an entry that no longer matches. No tree builder is on any list.

| App | Site | Stage |
| --- | --- | --- |
| Mac | `PhotoItem.swift` `PhotoFormat.kind` (`image`, `video`, `markdown`, `html`, `text`, `pdf`) and `PhotoFormat.textExtensions` | viewer stage (item 6) |
| Mac | `ReaderComposition.descriptors` (the declaration and its `image`, `video`, `markdown`, `html`, `text`, `pdf`, `file` rows), `enabledKinds`, `kind` | viewer stage |
| Mac | `ReaderComposition.playbackSettingsID` (`playback.video`, `video`), `preparePlayback` (`video`) | viewer stage |
| Mac | `ReaderPreferences.swift` `defaultPreview`, `validate`, `validate` (`image`), `maximumBytes`, `setMaximumBytesStored`, `updatePreview` | viewer stage |
| Mac | `ReaderSites.swift` `ReaderFormatsSite.format` (reads the closed list of Settings rows) | viewer stage |
| Mac | `MainWorkspace.swift` `VideoStage.body` (`video`); `SettingsView.swift` `ReaderSettingsSection.body` | viewer stage |
| Mac | `DocumentTextSource.swift` `ReaderPDFText.reads` and `.source` (`pdf`); `ReaderComposition.showsPDF` and `.pdf` (`pdf`) | PDF stage (item 9) |
| Mac | `LibraryStore+Transfers.swift` `LibraryStore.exceedsViewingLimit` (`pdf`) | store split (item 8) |
| Mobile | `BuiltInKinds.imageLimit` (`image`); `FilePlugins.swift` `canFollow` (`text`, `json`) | viewer stage |
| Mobile | `PluginPresence.swift` `missingPlugin` (`image`); `Registries.swift` `BuiltInEntries.run` (`image`) | viewer stage |
| Mobile | `Reader.swift` `Reader.preview` (`markdown`, `text`), `Reader.load` (`text`) | viewer stage |
| Mobile | `FolderScreen.item`, `HostWorkspace.reportsReady`, `HostWorkspace.relativeFolder`, `PadSelection.markedFolder`, `PadWorkspace.readerOwnsBar` (each `image`) | viewer stage |
| Shared | `FileViewers.swift` `ViewerID.page` (`page`, `image`, `video`) | viewer stage |
| Shared | `FileViewers.swift` `ViewerID.page` (`pdf`) | PDF stage |
| Shared | `AssetCompanionNames.originalArchivePrimaries` (`markdown`); `SearchTextMatch.extensions` (`text`) | viewer stage |

Counts: Mac 34 entries, mobile 13, shared 6. Words a plugin's id shares with something else (a file extension, a
notebook field, a highlighter language) are on each app's `allowed` list with the reason, not on `later`.

### What a new plugin costs

Measured with a sample plugin that runs one node and declares nothing, added on a scratch branch to each app and
deleted afterwards: each commit touched the plugin's file and one line of the list, two files. The RelayBar Release
build compiled the new file with no project edit (its text is in the built binary), and every suite of both apps passed
with it.

- **Reader plugin on the Mac:** its file in `ReaderKit/Plugins/`, one line in `ReaderPlugins.mounted`; if it declares
  something, its own test file `Tests/ReaderKitTests/Plugins/<id>.swift`.
- **RelayBar plugin:** its file in `RelayBar/Plugins/`, one line in `RelayBarComposition.plugins`; if it declares
  something, `Tests/RelayBarTests/Plugins/<id>.swift`. No project lines.
- **Mobile plugin:** its file in `MobileCore/Plugins/`, one line in `MobileComposition.plugins`; if it declares
  something, `Tests/MobileCoreTests/Plugins/<id>.swift`.
- A plugin a person can see do something declares it (W8), so in practice three files: the plugin, its list line and
  its own test. A plugin both apps have adds one shared file and a line in each list.

### Checks (fifth round)

After the last code commit, `d96e5f1`, on 2026-12-09:

| Check | Result |
| --- | --- |
| `./scripts/test.sh all`, three runs, warnings as errors | Each run passed with the same counts: script tests 22; RelayTransport 48 (Swift Testing); ReaderCoreTests 9; MarkdownRenderingTests 59 (2 skipped); DocumentReviewTests 54; CompositionTests 174 (2 skipped); RelayBarTests 465 (40 skipped); ReaderKitTests 551 (17 skipped); MobileCoreTests 8 XCTest and 181 Swift Testing; the mobile web-view check passed. |
| Expected failures | One per app, in each run: RelayBar's `TestPluginMountTests.testAFileOfATestOnlyPluginsKindIsListedAsThatKind` (the stage shows `page`, not the test-only plugin's viewer) and mobile's `aTestOnlyPluginMountedThroughThePluginsInputListsItsKind` ("No preview for this format."). |
| `./scripts/test.sh parity` | 63 rows, 0 rows to fix, 36/36 shared fixture cases. Two rows owed by an active task: "Finding images by prompt text" and the new "A notebook or table while its preview's node is down" (W9); the script does not count either as a failure. |
| RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator | Both succeeded. |
| Golden viewer answers | Both `Tests/Golden/viewer-answers.jsonl` are unchanged from `8e6d4d5`. |
| Viewer pictures | `ViewerPictureTests` and `PDFViewerTests` with `READER_SNAPSHOT_DIR` set, drawn off screen at `8e6d4d5` and at `d96e5f1`: 29 pictures each, every one identical pixel for pixel (image, video, Markdown, HTML, text, notebook and table rendered, off and refused, and PDF pages with outline, find, full-screen find, a locked file and one over its limit; light and dark). |
| `git diff --check` | Clean. |

One earlier attempt at the tip's pictures stopped writing after the image picture while the machine ran other builds
(load average above 80); the main thread was busy updating the reader's view. Drawn again at `d96e5f1` with the
machine quieter, and at `1b9b9f5`, every picture finished in under 30 seconds. It did not recur in the three suite runs
or in two further picture runs, so no change was made for it.

Not proven here: nothing was launched and no Plugins screen was seen with a failed node, so the "Not working until
fixed" wording above rests on the report tests; the mobile HTML Scripts status line (W10) on a device; the opt-in
snapshot tests (`MainWindowSnapshotTests`, `MarkdownSnapshotTests`, the Plugins window) were skipped, as by default;
mobile drew no pictures.

## Item 5: join with the kernel line and fourth round of review fixes

Branch `feat/file-actions-5`, from `fix/kernel-review-5` at `d96e5f1`; `fix/plugins-screen-review-2` merged first,
then `feat/file-actions-4` joined, then `fix/kernel-review-5` merged again at `4001ad5`. No history rewritten. The
fourth review's rulings L1 to L10, L7 being the join.

### The join (L7)

The kernel's structure was kept: one `Plugin` type, each plugin in its own file, one list per app. Both lines'
behaviour and tests were kept; both lines' sections of this record were kept, in the order they were written.

- `Contributions.swift`, `FeatureRuntime.swift`: both lines changed how a contributor gives entries. Kept the kernel's
  refusal (the graph's facts with the plugin's plain name) and file actions' cross-realm claims (`words`,
  `seenBeside`, `sharesClaim`); the first rival's refusal is written with the kernel's `refusal(_:_:by:entry:)`.
- `ReaderExtension.swift`: each key keeps the kernel's `plainName`; `FileActions` keeps `claimsAcrossRealms`.
- `PluginMapTests` (mobile): both lines' expectations kept.
- `composition.md`, `ux-parity.md`: the kernel line's text, with file actions' sentences put in where they belong.
- What did not survive unchanged, as L7 listed: every `ReaderPlugin(shared:appFeatures:)` of file actions is now a
  `Plugin` in its plugin's own file (`ReaderKit/Plugins/FileActionsPlugin.swift`, `MobileCore/Plugins/FileActionsPlugin.swift`,
  one line in each app's list); the app-keys reservation is given first by the feature that gives each app's own
  actions (`LibraryActions` and `MobileActions`, `FileActionContribution.appKeys(besides:)`); Delete with Undo keeps
  its own plugin file and gives `BuiltInActions.delete.withoutKeys()`; `ActionNamingTests` reads `ReaderPlugins.mounted`;
  RelayBar's plugin list and composition take the kernel's form. The key probes (`KeyProbe`) keep one list in
  `CompositionFixtures`, but their descriptors moved into each app's key tests, as constructing a `PluginDescriptor`
  in shared code fails the kernel's construction scan; the scan has no new allowance.
- Test adjustments the join needed: a cross-realm test entry that reuses an outer id says `replacesOuter: true`, as
  the kernel requires; tests reach hosts through `RemoteHost.doubles` and give `HostWorkspace` its `questions`;
  `PluginComposer` takes no `plugins:`; mobile's pinned places service expectation went with the kernel's removal of
  that service; RelayBar's key-handler scan names the Plugins window sheet's Done (`.cancelAction`), which no reader
  key reaches.
- The shared key table named mobile's search key "File Search", which the kernel's plugin name scan refuses in shared
  code; the table's description of that key's use is now "Searching files by name". No person sees it.
- `.gitattributes` marks the golden `file-actions.txt` files as kept whitespace, as their lines end in spaces.

Join checks, warnings as errors: RelayBar 575 tests, 17 skipped, 0 failures (2 expected failures, the known issues);
mobile 200 tests in 4 suites passed with 2 known issues; shared and transport passed; `parity` 0 rows to fix.

### L1: one rule of where the reader's keys go

- Found: iPad's document keys stayed on while the comment editor, an HTML page or a field inside a page had the
  focus; the Mac's rule was its own.
- Changed: `ReaderCore.ReaderKeyRoute`, used by both apps. `DocumentReview.PageTyping` reports a field inside a page
  in both apps (a script in the reader's isolated client world). RelayBar's window monitor asks the rule with typing
  true for an app field or a page's field; mobile's reader screen asks it with the find field, the comment draft,
  any app field (`TextEntryWatch`) and the page's field, for both `ReaderShortcuts` and `ReaderKeyPresses`.
- Tests: RelayBar `DocumentFindTests.testShiftFFocusRouting` sends the real key through the window's monitor with
  the focus in an app field, the find field, the comment field and a field put into the page, and sees no Find;
  with the page focused and nothing typed, and again after the page's field has gone, ⇧F reaches the document.
  Mobile `theReaderTakesNoKeyWhileTextIsTyped`: a document with nothing focused takes the keys and shortcut; an
  HTML page takes none (its source view does); with the comment editor up, the find field focused, an app field
  editing (posted by the text system's notification) and a field focused in a real web view with the reader's
  scripts, none. `PageTypingTests` focuses an input, a text area and an editable element (typing) and a check box
  and plain text (not). Safety rests on the app's own check of focus, not on the system's order.

The routing rule, as written: no key of the reader is taken while text is typed, whatever has the focus (a field of
the app, the find field, the comment editor, a field inside a page). A viewer's keys reach only an image or a video
on show. A document's keys reach whatever is on show but a web page drawn from the file's own HTML, and never a web
view other than a document's while it has the focus; the action then says whether it can act. A shortcut no menu
item carries reaches the screen unless text is typed.

### L2: each plugin's keys are declared beside it

- Found: the shared table listed the built-in plugins' keys by hand, and the Mac checked only its own actions.
- Changed: the table holds only the keys answered outside any plugin. `PluginKeys` (ReaderCore) declares each
  shipped plugin's keys, one line each in `ReaderCore/Plugins/ShippedPluginKeys.swift`, both File Actions in
  `ReaderCore/Plugins/FileActionsKeys.swift`. `PluginKeys.reserved` (table plus every shipped plugin's keys) is what
  both apps keep from any other plugin.
- Tests: RelayBar `testRelayBarGivesTheAppsKeysAndEveryPluginsKeysAreDeclared` and mobile
  `everyKeyMobileAnswersIsAClaim` check each app's File Actions claims exactly its declaration and every action stays
  within it; `PluginKeysTests.testASampleOfPluginsGetsTheSameAnswerInBothApps` gives a sample of declarations (the
  probes and every seventh key of each shipped declaration) and gets the same answer for both apps;
  `testNoTwoPluginsOneAppShipsDeclareTheSameKey`.

### L3: what each system adds

Established by probe, in tests that show nothing: RelayBar's installed menu bar key equivalents; the text system's
`StandardKeyBinding.dict`; every key with every modifier sent to RelayBar's tree, grid, search results and comment
editor in a quiet window; every key handler in either app's sources (`KeyHandlerScan`).

Established by documentation, each with its source named beside it in `AppKeys`: what AppKit adds to a running app's
menu bar (Emoji & Symbols ⌃⌘Space, Enter Full Screen ⌃⌘F, Show All Tabs ⇧⌘\); what UIKit's standard menus add on iPad
(New Window ⌘N, Close ⌘W, Show Sidebar ⌃⌘S, Enter Full Screen ⌃⌘F, Minimize ⌘M, Emoji & Symbols); iPad's format keys
while typing (⌘B, ⌘I, ⌘U, ⌘E); AVKit's player keys; WebKit's and PDFKit's scrolling keys. Why not probed: AppKit adds
its items when an app finishes launching, which a test process does not do without becoming an app on screen; the
mobile tests run on macOS, which has no UIKit menu builder; the embedded views cannot be asked which keys they take.

### L4: the screen-effects seam is complete

- Found: a library menu popped up outside the seam; a refusal outside a test's own task could fail nothing; a bundle
  without the reporter passed.
- Changed: `ScreenEffects.popUp` on the Mac, used by the library actions button; the scan catches `popUp`,
  `popUpContextMenu`, `popUpStatusItemMenu`, `NSPopover`, `show(relativeTo:)`, `NSHelpManager`, `showContextHelp`,
  `UIMenuController`, `UIEditMenuInteraction`, `presentEditMenu`, `UIPopoverPresentationController`,
  `performClick` and `present(…, animated:)`. Every refusal is recorded; the reporter marks those it failed a test
  for, and at its exit a test process with any other refusal ends with a failure naming each.
- Tests: `ChildTestRun` starts one test of the running bundle again in a child process. RelayBar
  `testARefusalFromADetachedTaskFailsTheRun` and mobile `aRefusalFromADetachedTaskFailsTheRun` (a Swift Testing
  run, where a detached task has no current test) see the child's run fail, naming the refusal;
  `UnreportedRefusalTests` in the shared package, which links no reporter, sees its child's run fail although its
  test passed. `testTheLiveSeamRefusesInATestProcessAndSaysWhatWasAsked` includes the menu.

### L5: only the app's own actions reach only a menu bar

- Changed: a contribution key may refuse an entry from a switchable plugin that the app's own feature may give
  (`ContributionKey.refusalFromAPlugin`); `FileActionContribution` refuses a shortcut that says `.appMenu`.
- Tests: `KeyRefusalTests.testAnEntryOnlyTheAppMayGiveIsRefusedFromAPlugin`; each app's `ClashingActionPlugin`
  `.menuBarOnly` case (⌃⌥⌘J) is refused with its reason on the Plugins screen.

### L6: two scenes, as the app builds them

- Changed: mobile's `SceneScreen` is the path the test takes; it says when its workspace shows, with the questions
  it was given.
- Test: `aQuestionBelongsToTheWindowThatAskedIt` hosts two `SceneScreen`s in quiet windows and sees two questions
  objects, each answering only its own window.

### L8: one sentence for a reserved key

- Changed: `PluginReport.refusal` names the keys both entries claim when the key says so (`refusalNamesClaims`):
  "The app keeps ⌘F for itself.", "<title> already has ⌘J.", "This plugin already has …".
- Tests: `KeyRefusalTests.testARefusalOverKeysNamesTheKeysAndWhoHasThem`; each app's clashing plugins check the
  sentence the Plugins screen shows.

### L9 and L10

- L9: both known-issue lines say what the viewer-stage builder needs: the host's `session` gives the
  `ViewerSession` on show, read with `ViewerSessions.shown(in: context.host)`; an action keeps the session it
  started with if the file on show changes; the test and its twin then pass.
- L10: `removeTestStore` has no event to wait on: WebKit gives no notice when a data store it still holds is let
  go, so removal is retried; the comment says so. The stray comment is back above `rowMenu`.

### Also found

- `PageTypingTests` first waited through expectations inside a nested async function; the test process then
  aborted in the concurrency runtime as the test ended (`_swift_task_dealloc_specific` under XCTest's error
  observation), every run. Rewritten to wait on the published value in the test's own body; the bundle then passed
  three runs in three.
- A focused field taken out of a page gives no focusout in WebKit, so the page stayed "typing" and the reader's keys
  stayed off until another change of focus. `PageTyping` also looks again whenever the page's elements change;
  `PageTypingTests` removes a focused field and sees typing end, and RelayBar's focus-routing test removes the field
  it put in the page and sees ⇧F reach the document again.
- `ActionNamingTests` in both apps count `ReaderCore/Plugins/FileActionsKeys.swift` among the files that define
  actions: it is File Actions' own declaration of its actions' keys.
- Mobile's `ReaderScreen.keyPlace` was left unused by the key rule and made one viewer switch too many for
  `ViewerChoiceTests`; it is gone, and the roles test reads the places the rule reaches for each viewer.
- In 30 mobile runs, 9 failed: 15-second clock deadlines in `MobileTests.waitFor` and `PDFReaderTests.eventually`
  ran out while the whole suite waited on one shared main actor (every test there ends at about 25 seconds) and the
  machine's load average stood between 14 and 24 from other work; no sleep was logged. Those helpers now wait with no
  clock of their own, under each test's time limit (one minute; two for the OpenSSH reading test). One run of the
  nine, at the start, also stalled other tests past their one-minute limits under the same load. The same 15-second
  pattern remains in `ViewerAnswersGoldenTests`, `PluginMapTests` and `FileActionsGoldenTests`, which did not fail.
- The iPhone and iPad build found `DocumentSchemeHandler` ambiguous in `MarkdownView`, which now imports
  `DocumentReview` for `PageTyping`; the view names mobile's own handler.

### Checks

- Four full runs of `./scripts/test.sh all` after the last change, warnings as errors. Three exited 0. The third
  failed one shared-package test, `testWholeJSONFileMatchesTheHighlighterInOnePass`, which holds highlighting a whole
  JSON file to 10 seconds of the clock; it took 13.4 seconds with the load average near 30 on ten cores and no sleep
  logged. This round did not touch it; it is a budget measured by the clock, left as it is. The passing runs each: ReaderKitTests
  577 tests, 18 skipped, 0 unexpected failures (2 expected: the two known issues); RelayBarTests 466, 40 skipped;
  CompositionTests 183, 3 skipped; DocumentReviewTests 55; MarkdownRenderingTests 59, 2 skipped; ReaderCoreTests 11;
  mobile 203 tests in 4 suites passed with 2 known issues, plus 8 XCTest cases and the WebKit check; transport 48
  passed. `parity`: 64 ledger rows, 0 to fix.
- Each app's known issues are exactly two: the test-only plugin's viewer and the viewer-session gap.
- The mobile suite, run 30 times off screen after the helpers' change: 29 passed with the 2 known issues; 1 failed,
  `leavingServiceAndBackgroundingReleaseTheGrant` past its one-minute limit while the load average was 57.7 on ten
  cores, waiting for WebKit's network process to let go of a data store (the wait L10 explains has no event). The
  last change after it compiles only for iPhone and iPad.
- RelayBar's Release build and the mobile app's iOS Simulator build succeed.
- `viewer-answers.jsonl` in both apps unchanged from `8e6d4d5`; both `file-actions.txt` keep every line of
  `feat/file-actions-4`'s. The plugin name, construction and `later` scans are unchanged from the kernel line.

Not exercised in a running app (unproven): nothing was launched or installed. No real key press on an iPad, in a
page's form or in the comment popover; no click on the library actions button to show its menu; no Plugins screen
seen with a menu-bar-only or key refusal; the system menu items AppKit and UIKit add are taken from documentation.

## Items 1 to 2: sixth round of review fixes

Branch `fix/kernel-review-6`, taken from `fix/kernel-review-5`; no history rewritten. The sixth review's rulings Y1 to
Y12.

### Where the base stands (Y3)

A plugin can bring, today, from its own file and one line in its app's list:

- nodes (features) at the app's root and at the reader's sites, on the Mac and on mobile, which the Plugins screens
  list, switch and report;
- declarations of the capabilities the apps already read: a page, saving data, pinned places and websites, file
  indexing, reaching other machines, comments, paper colours, a kind or a kind addition (its chip, words, symbol and
  glyph in the library), a rendered extension, and an effect in its own words.

It cannot bring:

- its own viewer: a file of a test-only plugin's kind is still shown on the page viewer, which is the one expected
  failure in each app;
- a Settings > Previews row or size limit: `ReaderFormatsSite.format` reads the closed
  `ReaderComposition.descriptors`;
- a mobile format outside the closed `Format` enum;
- a page tool or a file action in either app's core.

Those are the viewer stage's work (task items 5 and 6) and the store split's (item 8). The measure of what is left is
the `later` list below: 404 declarations that still know a particular kind, every one of which has to go before PDF is
rebuilt as a plugin. The base is not ready for PDF.

### The findings

| Item | What was found | What changed | Covering test |
| --- | --- | --- | --- |
| Y1 (`54e3efd`, `203b0a9`, `8744b81`) | The scan saw a kind only as a string or a constant holding one. A case of a closed list such as `.pdf` was invisible, so the `later` lists left out the main window, the store, the reader screen and mobile's `Format`. The mobile "tree names no plugin" tests read a declaration that does not exist (`MobileComposition.tree`). The four `ViewerID` constants were keyed as one. | The kind-site scan (`KindSiteScan`) finds every use of a closed list of kinds, a per-kind extension set and a per-kind member, for every kind. A closed list is any enum with a case named for a kind a plugin declares; this is derived, not hand-listed. Every site is on a `later` list with its exact place, the step of the viewer-stage plan that removes it and what it does. Its stage is the store split for `ReaderKit/Store/` and the viewer stage otherwise; none is left to the PDF stage. What the scan cannot see by a word is kept by hand (`HandKept`, 30 Mac and 16 mobile entries, each with its survey id); a hand-kept site no longer declared fails. The mobile tests check the declaration that really builds the tree, `MobileComposition.tree`, and fail if it is not declared; each constant is its own place. `ImageRepository`, the thumbnail store every kind's tile reads, is not a kind's name. No file of the main window, the reader screens or the store was edited. The heavier scan held the main actor for about 12 s on mobile and made four sign-in tests running beside it time out at 15 s in the first full runs; the plugins' node words are now built on the main actor and the sources read off it (`PluginNameScan.words(of:at:)`, `names(of:words:in:)`). | `KindSiteScanTests`: `testWhichEnumsAreClosedListsIsDerivedFromThePluginsKinds`, `testACaseOfAClosedListIsFoundInEverySpelling`, `testAMemberNamedForAKindAndAQuestionByKindAreFoundWhereverTheyAreUsed`, `testAKindsWordOrExtensionAsTextIsFound`, `testEachConstantEndingInAStringIsItsOwnPlace`, `testTheLaterListFailsOnANewSiteAStaleWordAndAnEntryLeftToThePDFStage`, `testAHandKeptSiteNoLongerDeclaredOrLeftToThePDFStageIsReported`; both apps' `PluginNameScanTests` |
| Y2 (`6325824`) | A need was checked only where the plugin brought nodes at that moment. A typo behind the off PDF row surfaced only when the row was turned on, and then failed the whole tree. | At launch each app checks every `needs` of every plugin in its list against every site with every setting on (`[Plugin].refusals(at:)`, `runtime.refusePlugins`). The Mac checks its own sites and the reader's with every Settings > Previews row on; mobile checks its root and a host's realm. Planning checks again per realm. A faulty plugin is refused by itself: it runs one failing member node, `refused.<id>`, so its row reads "Failed · “text” needs the plugin's node “x”, which it brings at none of its sites." No other plugin, no tree and no Settings change fails because of it. | `NeededNodeTests` (four cases); Mac `PluginNeedsCheckTests` (a typo behind the off PDF row is refused at launch with its reason on the Plugins row; turning the row on adds only the row's own nodes); mobile `PluginNeedsCheckTests` (a node only a host's realm has, refused at launch; every other node is as without the plugin) |
| Y3 | The extension points the next stages need are not on this base. | Stated above, in plain words. | none: a statement |
| Y4 (`1dbdbbc`) | The completeness check matched file names only; an empty file passed. | Each app's `FailedNodeTests` goes through every plugin of its list (built-in ones by id, which must declare no `needs`). It fails every node the plugin runs and every node a declaration needs, then compares the report with the declarations; every declaration with `needs` is counted as checked. A plugin's own test file is required only where the plugin has nodes and states something that holds without them. The file must name each such declaration's text and assert something, and a file for a plugin not in the list fails. | `FailedNodeTests` and `testEveryPluginThatStatesWhatHoldsWithoutItsNodeHasItsOwnTestFile` (Mac), `everyPluginThatStatesWhatHoldsWithoutItsNodeHasItsOwnTestFile` (mobile); `OwnTestFileCheckTests` (a missing file, one that does not name the declaration, one whose only assertion is in a comment or a string, one for no plugin; none required for a plugin whose declarations all need a node or that has no node) |
| Y5 (`9004e72`) | Reads were counted by module, so the gallery in `MobileUI` counted as the app. Mobile's offers check touched `HostWorkspace` properties itself. `MobileUI` linked `CompositionFixtures`. | The gallery moved to its own `MobileGallery` target, which the `ScreenGallery` tool and the tests use. `MobileUI` depends on `MobileCore` alone. The check counts only reads made by the modules each app ships: RelayBar, ReaderKit, ReaderViews and RemoteHostContracts; MobileCore and MobileUI. Mobile's check draws the screens a person opens: a host's workspace at its start, at a folder and at a document, and Go. `ShippedModules` reads `Package.swift` and the Xcode project. It fails on a shipped module that depends on or imports `CompositionFixtures` or `OpenSSHTestServer`, or has a `@testable import`. | `OfferReadersTests` (shared: a gallery's read does not count); `theShippedModulesLinkNoTestSupport` (mobile); `PackageTargetTests.testTheShippedModulesLinkNoTestSupport` (Mac); both apps' offer checks |
| Y6 | One picture run stopped with the main thread busy. | No code change: the run slept, it did not hang. See below. | evidence below |
| Y7 (`4d61d4d`) | Any folder named `Plugins` was exempt from the project-sources check. | Only the synchronised folder is exempt, by its full path from the project's groups (`Sources/RelayBar/Plugins`). `build-and-release.md` records that `objectVersion` went from 56 to 77 at `6025f6f`, which needs Xcode 16 or newer; built here with Xcode 27.2. | `XcodeProjectSourcesTests.testOnlyTheSynchronisedFolderIsExemptByItsPath` |
| Y8 (`5411441`) | The "Shared plugin text" row said `Same`, though comments are a plugin on the Mac and not on mobile. | The row is `To fix`, owed by Task 120's comments stage (item 5, comments as a page tool in both apps). | `./scripts/test.sh parity` |
| Y9 (`2271ae2`) | `JSONDocumentTests.testSnapshot` slept 400 ms and passed if the page never became ready. | It waits until the renderer reports the page shown, then until two successive pictures of the page are equal and have ink. Each wait has a 10-second guard that fails the test. A double `requestAnimationFrame` was tried first; it never fires in a window off screen, so it is not the signal. | `JSONDocumentTests.testSnapshot` with `READER_SNAPSHOT_DIR` set |
| Y10 (`e0b490d`) | Data Saver's tests set `costly` by hand. | `TransferPolicy.receive(expensive:constrained:moved:)` is the monitor's one input, which the system's path monitor calls on each update; `costly` can no longer be set from outside. The tests drive that input: an expensive path and a constrained (Low Data Mode) one each give no thumbnails, and a plain one the full limit. | `data-saver.swift`, `theThumbnailLimitFollowsDataSaverFromTheFirstPaint`, `aPluginWhoseNodeFailedIsReportedWithWhatItStillDoes` |
| Y11 (`0ffa41c`) | The 29 viewer pictures cover less than the stage will change. | What they cover and what they miss is stated below; pictures of the grid's tiles, Settings and the mobile reader's kinds were added and compared with `8e6d4d5`. | `GridTilePictureTests`, `SettingsPictureTests`, the mobile `ScreenGallery` |
| Y12 (`fb6e0c0`) | The sample plugins of the last round were on a deleted branch. | A test in each app builds its one list with a new plugin added, written as a new plugin would be. It checks that the plugin's nodes run where it placed them and that the launch needs check and the own-test-file rule pass. It also checks that every other node is the same, in the same state, and that every other Plugins row is listed as before, in the same order. On the Mac a RelayBar plugin (a node at the root) and a reader plugin (a node in each reader place) are both added. | `NewPluginTests.testTheListWithNewPluginsAddedBuildsAndRunsThemAndChangesNothingElse` (Mac), `theListWithANewPluginAddedBuildsAndRunsItAndChangesNothingElse` (mobile) |

### Y6: the stalled picture run slept

The run's test process started at about 12:35 Pacific on 2026-12-09, and the busy main thread was sampled at 12:51:31.
`pmset -g log | grep -E ' (Sleep|Wake) '` shows the Mac in clamshell sleep from 10:16 to 14:44 that day. The only wakes
were short DarkWakes: 12:35:12–14, 12:50:51–53, 12:51:05–36 and 13:06:38–59. Every command of that session landed inside
one of those windows. Its sample of the main thread showed SwiftUI's run loop doing ordinary updates, not a loop or a
wait. The run slept between wakes; it did not hang.

To rule out a hang under load, the same 20 pictures were drawn while other work ran:

- 40 busy processes (load about 37): 35 s;
- 110 busy processes (load 155): 78 s;
- 60 busy processes and a mobile Release compile (load 231): 48 s.

Every run passed, and no main thread stalled. Nothing was changed.

### Pictures (Y11)

The 29 viewer pictures (`ViewerPictureTests`, `PDFViewerTests`) cover:

- one local file of each kind in the Mac reader's window: image, video before playback, Markdown, HTML, text, notebook
  and table, with the last two also off and refused;
- the first screen of a PDF, with its outline, find, full-screen find, a locked file and one over its limit;

each in light and dark. They do not cover remote files, PDF pages beyond the first screen, video playback, the grid's
tiles, Settings, the Plugins screen, or anything on mobile.

Added, each drawn off screen at `8e6d4d5` (a scratch worktree, with that commit's own code) and at this branch, with the
same harness:

- **The Mac grid's tiles** (`GridTilePictureTests`): a folder with a file of each kind (image, video with its length,
  Markdown, HTML, text, JSON, notebook, two tables, a PDF drawn from its first page) and a subfolder, light and dark.
  The picture is taken once every tile has its thumbnail, page drawing or symbol and two captures are equal.
- **The Mac's Settings window** (`SettingsPictureTests`), whose Previews section lists each kind with its switch and
  size limit (Images, Video, Markdown, HTML, Text files, PDF, Other files), light and dark.
- **Mobile**: the whole `ScreenGallery`, which draws every reader kind on the phone and the iPad (Image, Document,
  Text, JSON, HTML allowed and blocked, Notebook, Table, the video download, PDF with find, outline, a locked file and
  one too large), the folder cards that show thumbnails, and every other board.

Result: the four Mac pictures are byte-identical. All 222 mobile boards that `8e6d4d5` draws are identical pixel for
pixel; their PNG bytes differ, but they differ the same way between two runs at the same commit. The branch draws 16
more boards (Plugins at other type sizes and split widths), which have no "before". The Mac pictures and the mobile
reader's kinds are kept in `assets/120-review6/`. The Settings pictures also answer the review's open question:
PDF still comes before Other files, as at `8e6d4d5`.

### The kind sites: the viewer stage's work list

Generated from the three lists, `later` and hand-kept, as they are at the end of this round. There are 404
declarations:

- shared: 69;
- RelayBar: 212, of them 63 in the main window's views (13 in `PDFReader.swift`, the PDF viewer's own code) and 26 in
  the store;
- mobile: 123, of them 24 in the reader screen.

The number after each declaration is its step in part 4 of the viewer-stage plan. "Kept by hand" marks a site the scan
cannot see by a word, with its survey id in the test. A tree builder may be on a `later` list for a kind it still
names, never for a plugin.

**Shared**, `Packages/AppComposition/Sources/`: 69 declarations in 16 files.

- `AssetGrouping/AssetCompanionNames.swift`, viewer stage (items 5 and 6):
  - pairs companions or follows a link: `AssetCompanionNames.allMedia` 14, `AssetCompanionNames.groups` 14, `AssetCompanionNames.isDocument` 14, `AssetCompanionNames.isMedia` 14, `AssetCompanionNames.isPrimary` 14, `AssetCompanionNames.originalArchiveMedia` 14, `AssetCompanionNames.originalArchivePrimaries` 14
- `CompositionFixtures/ViewerSwitches.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `ViewerSwitches.faults` 15, `ViewerSwitches.sites` 15
- `DocumentReview/CommentLines.swift`, viewer stage (items 5 and 6):
  - renders a page: `CommentLineMapper.init` 11, `CommentLineMapper.lines` 11, `CommentLineMapper.pageLine` 11, `CommentPageKind` 11
- `DocumentReview/DocumentPageBuilder.swift`, viewer stage (items 5 and 6):
  - renders a page: `DocumentPageBuilder.BuiltPage.formattedJSON` 11, `DocumentPageBuilder.Kind` 11, `DocumentPageBuilder.build` 11, `DocumentPageBuilder.isTable` 11, `DocumentPageBuilder.jsonPage` 11, `DocumentPageBuilder.structured` 11
- `DocumentReview/PDFFit.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `PDFFit` 15
- `DocumentReview/PDFReading.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `PDFFind` 15, `PDFFind.reading` 15, `PDFFind.resume` 15, `PDFOutlineEntry` 15, `PDFPlace` 15, `PDFPlace.init` 15, `PDFReading` 15, `PDFReading.entries` 15, `PDFReading.init` 15, `PDFReading.outline` 15, `PDFReading.text` 15, `PDFReadingFailure` 15, `PDFTextIndex` 15, `PDFTextIndex.matches` 15, `PDFTextRange` 15
- `DocumentReview/StructuredPreview.swift`, viewer stage (items 5 and 6):
  - renders a page: `NotebookPlaces` 11, `StructuredPreview.TableCell` 11, `StructuredPreview.markdownCell` 11, `StructuredPreview.notebook` 11, `StructuredPreview.table` 11, `StructuredPreview.tableRows` 11
- `DocumentReview/StructuredSourceChoice.swift`, viewer stage (items 5 and 6):
  - renders a page: `StructuredPreview.notebookText` 11, `StructuredPreview.opensAsText` 11
- `MarkdownRendering/MarkdownRenderer.swift`, viewer stage (items 5 and 6):
  - renders a page: `MarkdownRenderer.jsonByteLimit` 11, `MarkdownRenderer.jsonDocument` 11, `MarkdownRenderer.prettyJSON` 11
- `PreviewSupport/PreviewPolicy.swift`, viewer stage (items 5 and 6):
  - names an extension: `PreviewFileTypes.commentDocuments` 15, `PreviewFileTypes.coreImages` 15, `PreviewFileTypes.html` 15, `PreviewFileTypes.json` 15, `PreviewFileTypes.markdown` 15, `PreviewFileTypes.notebook` 15, `PreviewFileTypes.pdf` 15, `PreviewFileTypes.table` 15, `PreviewFileTypes.text` 15, `PreviewFileTypes.video` 15
  - reads a Settings > Previews row or limit: `PreviewLimits.original` 3, `PreviewLimits.pdf` 3, `PreviewLimits.video` 3
- `PreviewSupport/ReaderViewer.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `ReaderViewer` 15
- `PreviewSupport/SearchTextMatch.swift`, viewer stage (items 5 and 6):
  - filters a search: `SearchTextMatch.extensions` 13
- `PreviewSupport/TransferProgress.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `TransferProgress.loadingVideo` 9
- `ReaderCore/FileKinds.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `FileTypeGroup` 4
- `ReaderCore/FileViewers.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `ViewerID.image` 15, `ViewerID.page` 15, `ViewerID.pdf` 15, `ViewerID.video` 15
- `ReaderCore/PromptText.swift`, viewer stage (items 5 and 6):
  - answers a detail: `PromptText.isPNG` 10, `PromptText.reads` 10

**RelayBar (Mac)**, `Apps/RelayBar/Sources/`: 212 declarations in 40 files.

- `ReaderKit/Comments/DisplayedDocument.swift`, viewer stage (items 5 and 6):
  - renders a page: `DisplayedDocument.init` 11, `DisplayedDocument.view` 11
- `ReaderKit/Models/BuiltInKinds.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `BuiltInKinds.viewers` 15
- `ReaderKit/Models/PhotoItem.swift`, viewer stage (items 5 and 6):
  - answers a detail: `PhotoFormat.additionalImage` 4, `PhotoFormat.file` 4, `PhotoFormat.html` 4, `PhotoFormat.markdown` 4, `PhotoFormat.pdf` 4, `PhotoFormat.text` 4
  - declares a closed list of kinds: `FileTypeFilter` 4, `FileTypeFilter.group` 4, `FileTypeFilter.of` 4, `PhotoFormat` 15, `PhotoFormat.init` 15, `PhotoFormat.kind` 15, `PhotoFormat.textExtensions` 15, `PhotoItem.isImage` 10, `PhotoItem.isMedia` 14, `PhotoItem.isVideo` 9, `PhotoItem.viewer` 15
  - pairs companions or follows a link: `PhotoItem.sidecar` 14
- `ReaderKit/Search/DocumentFind.swift`, viewer stage (items 5 and 6):
  - renders a page: `DocumentFind.applyLibraryMarks` 11, `DocumentFind.handOver` 11
- `ReaderKit/Search/DocumentTextSource.swift`, viewer stage (items 5 and 6):
  - filters a search: `DocumentTextFeature` 13 (kept by hand), `PDFTextFeature` 13, `PDFTextFeature.run` 13, `ReaderDocumentText.source` 13 (kept by hand), `ReaderPDFText` 13, `ReaderPDFText.maximumBytes` 13, `ReaderPDFText.reads` 13, `ReaderPDFText.source` 13, `ReaderPDFText.text` 13
- `ReaderKit/Search/LibrarySearch.swift`, viewer stage (items 5 and 6):
  - filters a search: `FileListSearch` 13, `HostLibrarySearch.search` 14
- `ReaderKit/Search/SearchText.swift`, viewer stage (items 5 and 6):
  - filters a search: `LibrarySearchAccess.read` 13, `PhotoItem.searchFile` 13
- `ReaderKit/Services/AssetExporter.swift`, viewer stage (items 5 and 6):
  - pairs companions or follows a link: `AssetExporter.plan` 14
- `ReaderKit/Services/DocumentFocus.swift`, viewer stage (items 5 and 6):
  - draws a viewer's controls or takes its keys: `DocumentFocus.ownsKeys` 8 (kept by hand)
- `ReaderKit/Services/DocumentHTML.swift`, viewer stage (items 5 and 6):
  - renders a page: `DocumentHTML.markdown` 11, `DocumentPageBuilder.init` 11, `DocumentParser.opensAsText` 11
- `ReaderKit/Services/DocumentRenderer.swift`, viewer stage (items 5 and 6):
  - pairs companions or follows a link: `DocumentRenderer.schemeWork` 14, `DocumentRenderer.webView` 14
  - renders a page: `DocumentRenderer.copyCode` 11, `DocumentRenderer.load` 11, `DocumentRenderer.receiveOutline` 11, `DocumentRenderer.showsMarkdown` 11
- `ReaderKit/Services/ImageMetadataReader.swift`, viewer stage (items 5 and 6):
  - answers a detail: `ImageMetadataReader.read` 4 (kept by hand), `ImageMetadataReader.read` 9, `ImageMetadataReader.readEmbedded` 9, `ImageMetadataReader.readSynchronously` 10, `ImageMetadataReader.readsFileFactsOnly` 10, `ImageMetadataReader.rows` 4 (kept by hand)
- `ReaderKit/Services/ImageRepository.swift`, viewer stage (items 5 and 6):
  - draws a tile: `ImageRepository.ThumbnailSource` 12, `ImageRepository.image` 12, `ImageRepository.thumbnailSource` 12
- `ReaderKit/Services/PlaybackController.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `PlaybackController.prepare` 9
- `ReaderKit/Services/ReaderComposition.swift`, viewer stage (items 5 and 6):
  - chooses a viewer: `ReaderComposition.mayRenderStructured` 5 (kept by hand), `ReaderComposition.pdf` 5, `ReaderComposition.playbackRegistry` 9 (kept by hand), `ReaderComposition.rendering` 5 (kept by hand), `ReaderComposition.showDocument` 5 (kept by hand), `ReaderComposition.tree` 5 (kept by hand)
  - declares a closed list of kinds: `ReaderPreviewContent.pdf` 15
  - draws a tile: `ReaderComposition.image` 12, `ReaderComposition.tileIsFirstPage` 12
  - filters a search: `PDFFileRead` 13
  - holds per-kind state: `ReaderComposition.clearPlayback` 9 (kept by hand), `ReaderComposition.documentRenderer` 5 (kept by hand), `ReaderComposition.playback` 9 (kept by hand), `ReaderComposition.preparePlayback` 9, `ReaderComposition.retireSelection` 5 (kept by hand)
  - is a viewer's own code outside its plugin: `MoreImageFormatsFeature` 10, `PDFPreviewFormat` 15, `PDFPreviewFormat.Opened.reading` 15, `PDFPreviewFormat.run` 15, `VideoPlaybackFormat` 9, `VideoPlaybackFormat.run` 9
  - reads a Settings > Previews row or limit: `ReaderComposition.descriptors` 3, `ReaderComposition.enabledKinds` 3, `ReaderComposition.kind` 3, `ReaderComposition.playbackSettingsID` 3, `ReaderComposition.showsPDF` 3
- `ReaderKit/Services/ReaderMediaFeatures.swift`, viewer stage (items 5 and 6):
  - answers a detail: `ReaderMediaFeatures.metadataFeature` 10, `ReaderMediaFeatures.videoInfo` 9, `ReaderMediaOperations.metadata` 9, `ReaderMetadataFeature.init` 9, `ReaderMetadataFeature.reader` 9, `ReaderMetadataFeature.readsImagesOnly` 10, `ReaderMetadataFeature.videoInfo` 9, `ReaderPlaybackFeature.prepare` 9
  - decides how a file is read from a host or kept: `OriginalsFeature` 13 (kept by hand)
- `ReaderKit/Services/ReaderPreferences.swift`, viewer stage (items 5 and 6):
  - reads a Settings > Previews row or limit: `ReaderPreferenceDocument.defaultPreview` 3, `ReaderPreferenceDocument.validate` 3, `ReaderPreferences.maximumBytes` 3, `ReaderPreferences.setMaximumBytesStored` 3, `ReaderPreferences.updatePreview` 3
- `ReaderKit/Services/ReaderPromptSearch.swift`, viewer stage (items 5 and 6):
  - filters a search: `ReaderPromptSearch.localText` 10
- `ReaderKit/Services/ReaderSites.swift`, viewer stage (items 5 and 6):
  - reads a Settings > Previews row or limit: `ReaderFormatsSite.format` 3
- `ReaderKit/Services/RelayRemoteClient.swift`, viewer stage (items 5 and 6):
  - decides how a file is read from a host or kept: `RelayRemoteClient.key` 13, `RelayRemoteClient.keysByContent` 13, `RelayRemoteClient.resolve` 9, `RelayRemoteClient.transfer` 13 (kept by hand)
  - pairs companions or follows a link: `RelayRemoteClient.listDirectory` 14, `RemoteAssetReference.sidecar` 14
- `ReaderKit/Services/SidecarReader.swift`, viewer stage (items 5 and 6):
  - pairs companions or follows a link: `SidecarReader.read` 14
- `ReaderKit/Services/VideoMetadataReader.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `VideoInfo` 9, `VideoMetadataReader` 9, `VideoMetadataReader.cache` 9, `VideoMetadataReader.info` 9, `VideoMetadataReader.inspect` 9
- `ReaderKit/Store/LibraryStore+Back.swift`, store split (item 8):
  - answers a detail: `LibraryStore.loadMetadata` 4 (kept by hand)
  - holds per-kind state: `LibraryStore.prepareSelection` 9
- `ReaderKit/Store/LibraryStore+RowActions.swift`, store split (item 8):
  - reads a Settings > Previews row or limit: `LibraryStore.decidedOnceShown` 3, `LibraryStore.exportIfNoPreview` 3, `LibraryStore.hasNoPreview` 3, `LibraryStore.hasNoPreviewOnceShown` 3
- `ReaderKit/Store/LibraryStore+Transfers.swift`, store split (item 8):
  - reads a Settings > Previews row or limit: `LibraryStore.exceedsViewingLimit` 3
- `ReaderKit/Store/LibraryStore.swift`, store split (item 8):
  - chooses a viewer: `LibraryStore.findsText` 5, `LibraryStore.infoFlag` 5, `LibraryStore.refresh` 5, `LibraryStore.refreshReloadsPage` 5, `LibraryStore.showsSearchableDocument` 5
  - decides an action: `LibraryStore.canDelete` 8 (kept by hand)
  - draws a viewer's controls or takes its keys: `LibraryStore.revealFind` 8 (kept by hand), `LibraryStore.showsDocumentInfo` 8 (kept by hand), `LibraryStore.togglePlayback` 8 (kept by hand)
  - holds per-kind state: `LibraryStore.cancelVideoFetch` 9, `LibraryStore.documentRenderer` 5 (kept by hand), `LibraryStore.inspect` 9, `LibraryStore.playback` 9 (kept by hand), `LibraryStore.preview` 9, `LibraryStore.searchSummary` 9, `LibraryStore.toggleContactSheet` 9, `LibraryStore.togglePlayback` 9
  - pairs companions or follows a link: `LibraryStore.openDocumentLink` 14 (kept by hand)
  - reads a Settings > Previews row or limit: `LibraryStore.imageChoiceObservation` 3, `LibraryStore.init` 3
- `ReaderViews/ReaderMenus.swift`, viewer stage (items 5 and 6):
  - draws a viewer's controls or takes its keys: `ReaderMenus.performCommand` 8 (kept by hand)
- `ReaderViews/Views/ContactSheetWorkspace.swift`, viewer stage (items 5 and 6):
  - draws a tile: `KindChips.body` 12, `MediaCell.configure` 12, `ReaderComposition.drawsGlyphTile` 12, `ReaderComposition.drawsPageTile` 12, `ReaderComposition.firstTileChip` 12, `ReaderComposition.missingPictureSymbol` 12, `ThumbnailCard.Page` 12, `ThumbnailCard.Page.init` 12, `ThumbnailCard.drawPage` 12
- `ReaderViews/Views/DocumentPreview.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `DocumentPreview.show` 5 (kept by hand)
  - reads a Settings > Previews row or limit: `DocumentPreview.body` 3
  - renders a page: `DocumentPreview.body` 11
- `ReaderViews/Views/FolderSidebar.swift`, viewer stage (items 5 and 6):
  - answers a detail: `FileTree.Coordinator.outlineView` 4 (kept by hand)
  - declares a closed list of kinds: `KindFilterMenu.body` 4
- `ReaderViews/Views/MainWorkspace.swift`, viewer stage (items 5 and 6):
  - chooses a viewer: `FileView.HeldPicture.window` 5, `FileView.Place` 5, `FileView.body` 5, `FileView.heldPicture` 5, `FileView.hold` 5, `FileView.pdfPages` 5, `FileView.pdfView` 5, `FileView.place` 5, `FileView.readiness` 5, `MediaStage.body` 5
  - draws a viewer's controls or takes its keys: `DocumentReader.body` 8, `FileRow.body` 8, `MoreActions.body` 8, `ReaderComposition.showsCommentsButton` 8, `ReaderComposition.showsPageHistory` 8, `ReaderComposition.showsReadingProgress` 8, `ReaderComposition.showsSourceSwitch` 8
  - is a viewer's own code outside its plugin: `LoadedImageView` 10, `MediaStage.mediaSize` 10, `NativeVideoPlayer` 9, `VideoStage` 9, `VideoStage.body` 9
- `ReaderViews/Views/MediaKeyboardShortcuts.swift`, viewer stage (items 5 and 6):
  - draws a viewer's controls or takes its keys: `MediaKeyboardShortcuts.Coordinator.handle` 8, `MediaKeyboardShortcuts.opensFind` 8
- `ReaderViews/Views/MetadataPanel.swift`, viewer stage (items 5 and 6):
  - answers a detail: `DetailsRail.captureHeader` 10
- `ReaderViews/Views/PDFReader.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `PDFLinkPolicy` 15, `PDFLinkPolicy.pdfViewWillClick` 15, `PDFPages` 15, `PDFPages.makeNSView` 15, `PDFPages.model` 15, `PDFPages.updateNSView` 15, `PDFRail` 15, `PDFReader` 15, `PDFReader.body` 15, `PDFReader.model` 15, `PDFReader.rail` 15, `PDFReaderModel` 15, `PDFReaderModel.init` 15, `PDFReaderModel.letGoOfHidden` 15, `PDFReaderModel.load` 15, `PDFReaderModel.mark` 15, `PDFReaderModel.outline` 15, `PDFReaderModel.reading` 15, `PDFReaderModel.session` 15, `PDFReaderModel.view` 15, `ReaderPDFView` 15, `ReaderPDFView.fit` 15, `ReaderPDFView.links` 15, `ReaderPDFView.model` 15
- `ReaderViews/Views/SearchResultsList.swift`, viewer stage (items 5 and 6):
  - answers a detail: `ResultCell.configure` 4 (kept by hand)
- `RelayBar/InterfaceCheck.swift`, viewer stage (items 5 and 6):
  - draws an interface check row or a gallery board: `InterfaceCheck.LibraryNames.pdf` 15, `InterfaceCheck.LibraryNames.pdfWord` 15, `InterfaceCheck.writeLibrary` 15, `InterfaceCheck.writePDF` 15
- `RelayBar/InterfaceCheckDriver.swift`, viewer stage (items 5 and 6):
  - draws an interface check row or a gallery board: `InterfaceCheckDriver.pdfRow` 15, `InterfaceCheckDriver.run` 15
- `RelayBar/ReaderRemoteHelper.swift`, viewer stage (items 5 and 6):
  - names an extension: `ReaderRemoteHelper.script` 13
- `RelayBar/RemoteFileBroker.swift`, viewer stage (items 5 and 6):
  - decides how a file is read from a host or kept: `RemoteFileBroker.Session.comments` 13 (kept by hand), `RemoteFileBroker.originalLimit` 13 (kept by hand)
  - pairs companions or follows a link: `RemoteFileBroker.Session.preview` 14, `RemoteFileBroker.companionGroups` 14
- `RelayBar/SettingsView.swift`, viewer stage (items 5 and 6):
  - reads a Settings > Previews row or limit: `ReaderSettingsSection.body` 3

**Mobile**, `Apps/RelayBarMobile/Sources/`: 123 declarations in 23 files.

- `MobileCore/BuiltInKinds.swift`, viewer stage (items 5 and 6):
  - declares a closed list of kinds: `BuiltInKinds.page` 15, `BuiltInKinds.viewers` 15
  - reads a Settings > Previews row or limit: `BuiltInKinds.imageLimit` 10
- `MobileCore/CompositionTree.swift`, viewer stage (items 5 and 6):
  - draws a viewer's controls or takes its keys: `MobileComposition.tree` 8
  - renders a page: `FormatFeature.run` 11, `MobileComposition.savedFormat` 11
  - routes a file to a screen: `MobileComposition.savedDocument` 6 (kept by hand)
- `MobileCore/DocumentCache.swift`, viewer stage (items 5 and 6):
  - draws a tile: `DocumentCache.thumbnailSourceLimit` 12 (kept by hand)
- `MobileCore/DocumentScheme.swift`, viewer stage (items 5 and 6):
  - renders a page: `MobileScheme.htmlPolicy` 11, `MobileScheme.markdownPolicy` 11
- `MobileCore/DocumentSchemeHandler.swift`, viewer stage (items 5 and 6):
  - renders a page: `DocumentSchemeHandler.init` 11
- `MobileCore/FilePlugins.swift`, viewer stage (items 5 and 6):
  - decides an action: `LogFeature.page` 11, `LogFeature.run` 11, `canFollow` 11
- `MobileCore/FileSearch.swift`, viewer stage (items 5 and 6):
  - filters a search: `NameIndex.apply` 13 (kept by hand)
- `MobileCore/HTMLPreview.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `HTMLPreview` 8, `HTMLScripts` 8, `HTMLScriptsFeature` 8
- `MobileCore/PluginPresence.swift`, viewer stage (items 5 and 6):
  - routes a file to a screen: `MobileComposition.missingPlugin` 10
- `MobileCore/Reader.swift`, viewer stage (items 5 and 6):
  - answers a detail: `ReadDocument.imageDetails` 10, `ReadDocument.imagePrompt` 10
  - chooses a viewer: `Reader.load` 6
  - decides how a file is read from a host or kept: `Reader.readsForPlayer` 9
  - declares a closed list of kinds: `Format` 15, `Format.viewer` 15, `ReadDocument.viewer` 15
  - reads a Settings > Previews row or limit: `AssetFolder.read` 10
  - renders a page: `DocumentPreview.init` 11, `Format.isDocument` 11, `Format.palette` 11, `ReadDocument.isHTML` 11, `Reader.preview` 11
- `MobileCore/ReaderComments.swift`, viewer stage (items 5 and 6):
  - renders a page: `ReaderComments.attach` 11, `opensAsText` 11
- `MobileCore/ReaderFind.swift`, viewer stage (items 5 and 6):
  - renders a page: `FindController.mark` 11
- `MobileCore/ReaderPDF.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `ReaderPDF` 15, `ReaderPDF.Opened.reading` 15, `ReaderPDF.document` 15, `ReaderPDF.finder` 15, `ReaderPDF.jump` 15, `ReaderPDF.load` 15, `ReaderPDF.outline` 15, `ReaderPDF.reading` 15
- `MobileCore/Registries.swift`, viewer stage (items 5 and 6):
  - filters a search: `PromptSearchFeature.kept` 10, `PromptSearchFeature.recordsPrompt` 10, `PromptSearchFeature.run` 10
  - routes a file to a screen: `BuiltInEntries.run` 10
- `MobileCore/Stores.swift`, viewer stage (items 5 and 6):
  - holds per-kind state: `Visit.plainTable` 11 (kept by hand)
- `MobileGallery/MobileGallery.swift`, viewer stage (items 5 and 6):
  - draws an interface check row or a gallery board: `MobileGallery.htmlSnapshot` 15, `MobileGallery.render` 15, `MobileGallery.showsPicture` 15
- `MobileUI/FolderScreen.swift`, viewer stage (items 5 and 6):
  - answers a detail: `HistoryLine.image` 10, `imageCaption` 10, `imagePosition` 10
  - draws a tile: `FileKind` 12, `FileKind.glyph` 12, `FileKind.init` 12, `FolderLine.count` 12, `FolderTile.init` 12, `imageFile` 12, `smallImage` 12
  - routes a file to a screen: `FolderScreen.item` 10
- `MobileUI/HostWorkspace.swift`, viewer stage (items 5 and 6):
  - chooses a viewer: `HostWorkspace.drawsWhileHeld` 6
  - draws a viewer's controls or takes its keys: `HostWorkspace.reader` 8
  - holds per-kind state: `Route.plainTable` 11 (kept by hand)
  - routes a file to a screen: `HostWorkspace.body` 10, `HostWorkspace.fresh` 11, `HostWorkspace.relativeFolder` 10, `HostWorkspace.reportsReady` 10, `Route.kind` 6 (kept by hand)
- `MobileUI/MarkdownView.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `MarkdownView` 11, `MarkdownView.Coordinator.parent` 11, `MarkdownView.Coordinator.web` 11
- `MobileUI/PDFPane.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `PDFPages` 15, `PDFPages.Links.model` 15, `PDFPages.Links.observe` 15, `PDFPages.Links.pdfViewWillClick` 15, `PDFPages.ReaderPagesView.fit` 15, `PDFPages.ReaderPagesView.gestureRecognizerShouldBegin` 15, `PDFPages.ReaderPagesView.isOnLink` 15, `PDFPages.makeUIView` 15, `PDFPages.model` 15, `PDFPages.updateUIView` 15, `PDFPane` 15, `PDFPane.body` 15, `PDFPane.model` 15, `PDFPictures` 15, `PDFPictures.body` 15, `PDFPictures.model` 15
- `MobileUI/PadWorkspace.swift`, viewer stage (items 5 and 6):
  - routes a file to a screen: `PadSelection.markedFolder` 10, `PadStart.sections` 10, `PadWorkspace.primaryPane` 10, `PadWorkspace.readerOwnsBar` 10
- `MobileUI/ReaderScreen.swift`, viewer stage (items 5 and 6):
  - chooses a viewer: `ReaderScreen.body` 6, `ReaderScreen.captionsImage` 6, `ReaderScreen.entries` 6, `ReaderScreen.findsText` 6, `ReaderScreen.galleryError` 6, `ReaderScreen.offersOutline` 6, `ReaderScreen.outlineView` 6, `ReaderScreen.pdf` 6, `ReaderScreen.readyWhenOpened` 6, `ReaderScreen.sharedFile` 6, `ReaderScreen.takesComments` 6
  - draws a viewer's controls or takes its keys: `ReaderScreen.barControl` 8
  - holds per-kind state: `ReaderScreen.currentHeading` 6 (kept by hand), `ReaderScreen.fetched` 6 (kept by hand), `ReaderScreen.headings` 6 (kept by hand), `ReaderScreen.jump` 6 (kept by hand), `ReaderScreen.local` 6 (kept by hand), `ReaderScreen.outline` 6 (kept by hand), `ReaderScreen.playbackURL` 6 (kept by hand), `ReaderScreen.preview` 6 (kept by hand), `ReaderScreen.progress` 6 (kept by hand), `ReaderScreen.source` 6 (kept by hand)
  - is a viewer's own code outside its plugin: `ImagePage` 10, `ImagePage.body` 10
- `MobileUI/VideoReader.swift`, viewer stage (items 5 and 6):
  - is a viewer's own code outside its plugin: `VideoFetchStrip` 9, `VideoFetchStrip.body` 9, `VideoLoader` 9, `VideoReader` 9, `VideoReader.body` 9, `VideoReader.loader` 9

### Compared with the survey's 109 sites

Every one of the survey's 109 sites (S1–S11, M1–M62, P1–P36) is on a list, except S11, which is the `later` lists
themselves. Most were matched by the declarations they name. M18 (video and PNG detail rows), M20 (a host's video
thumbnail), P21 ("Find in Document") and P23 (`pdf.close()`) were checked by hand: they sit in
`ImageMetadataReader.read`, `readEmbedded` and `readSynchronously`, in `ImageRepository.image`, and in
`ReaderScreen.body`, all of which are listed.

The scan cannot see 46 of the sites by a word, so they are kept by hand, each with the survey id it answers:

- Mac (30): M8, M10, M11, M13, M17, M23, M29, M33, M34, M35, M37, M40, M54, M55, M56, M57, M59;
- mobile (16): P9, P11, P17, P18, P19 (ten state properties of the reader screen), P26.

Coverage of hand-kept sites rests on the survey and on review: a new site of that sort, reached without any kind's word,
is not found by the scan. The pictures above, the golden viewer answers and each viewer's tests are what would show a
change to such a site.

The lists hold 82 declarations the survey does not name. Most are viewers' own code outside a plugin (46: the Mac's
`PDFReader.swift` 13, mobile's `PDFPane.swift` 12, the shared `PDFReading.swift` 10, video and HTML helpers) and page
rendering (18: `StructuredPreview`, `CommentLines`, `MarkdownRenderer`'s JSON). The rest are details, searches, closed
lists, companions, tiles, viewer choice and chrome, and one route. The survey counted a viewer's files as one site
each; the lists name each declaration.

### What a new plugin costs

Proven in the repository by `NewPluginTests` in each app.

- **A plugin that runs nodes, whether or not it declares what they do:** two files, its own file in its plugin folder
  (`ReaderKit/Plugins/`, `RelayBar/Plugins/` or `MobileCore/Plugins/`) and one line in its app's one list
  (`ReaderPlugins.mounted`, `RelayBarComposition.plugins` or `MobileComposition.plugins`). Its declarations with
  `needs` are checked by the kernel's own tests (`FailedNodeTests`) and at launch, with no file to add. No Xcode
  project edit: `RelayBar/Plugins/` is a synchronised folder, and the reader's and mobile's folders are package
  targets.
- **A plugin that states something that holds without its nodes:** a third file, its own test,
  `Tests/…/Plugins/<id>.swift`, naming that declaration and asserting it.
- **A plugin both apps have:** one shared file and a line in each app's list.
- **A plugin that brings a new file kind with its own viewer, Settings row or page tool:** not possible on this base
  without editing the core (Y3); the list above is what stands in the way.

### Checks (sixth round)

After the last code commit, `8744b81`, on 2026-12-09, with the Mac awake throughout (`pmset` shows no sleep after
16:00). Each package of `./scripts/test.sh all` was run to its end, warnings as errors.

| Check | Result |
| --- | --- |
| Counts, every run | Script tests 22. RelayTransport 48 (Swift Testing). ReaderCoreTests 9. MarkdownRenderingTests 59 (2 skipped). DocumentReviewTests 54. CompositionTests 184 (2 skipped). RelayBarTests 471 (41 skipped). ReaderKitTests 552 (18 skipped). MobileCoreTests 8 XCTest and 185 Swift Testing. The mobile web-view check passed. |
| Runs 1 and 2 (18:22–18:40) | Every package passed. |
| Run 3 (18:40–18:49) | Every package passed except two shared tests, with the machine's load average near 20 from other work. `MarkdownRendererTests.testWholeJSONFileMatchesTheHighlighterInOnePass` took 10.9 s against its 10-second limit. `PDFReadingTests.testMarkingMatchesTakesASmallBoundedSliceOfTheMainActorAtATime` found no main-actor turn between two slices. Neither test nor the code it covers changed in this round; both passed when run again alone. The Markdown test also failed once (10.4 s) in the first set of runs, before `8744b81`. |
| Expected failures | One per app, in each run: RelayBar's `TestPluginMountTests.testAFileOfATestOnlyPluginsKindIsListedAsThatKind` (the stage shows `page`) and mobile's `aTestOnlyPluginMountedThroughThePluginsInputListsItsKind` ("No preview for this format."). |
| The first set of runs | Before `8744b81`, mobile's name scan held the main actor for about 12 s. Four sign-in tests waiting 15 s for a prompt timed out in two runs, and one in the third. Fixed by building only the plugins' nodes on the main actor (Y1's row). |
| `./scripts/test.sh parity` | 63 rows, 0 to fix, 36/36 shared fixture cases. Three rows owed by an active task: "Finding images by prompt text", "A notebook or table while its preview's node is down" and "Shared plugin text" (Y8). |
| RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator | Both succeeded. |
| Golden viewer answers | Both `Tests/Golden/viewer-answers.jsonl` are unchanged from `8e6d4d5`. |
| Pictures | As above: the Mac grid and Settings are byte-identical to `8e6d4d5`, and all 222 shared mobile boards are identical pixel for pixel. |
| `git diff --check` | Clean for this round. Against `8e6d4d5`, earlier rounds left a blank line at the end of some mobile source files; this round does not touch them. |

Not exercised in a running app: nothing was launched or installed. A plugin refused at launch was seen only through the
Plugins report, not on a screen. The pictures are drawn off screen. The tests that assert on wall-clock time
(`MarkdownRendererTests`, `EffectScopeTests`, `FeatureRuntimeTests`, `JSONDocumentTests.testTheTwoMiBEdge`,
`RemoteFilesWindowParityTests`, `RemoteReviewTests`, `FolderOpeningTests`, `DocumentPreviewTests`) are older than this
round and were left as they are.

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
