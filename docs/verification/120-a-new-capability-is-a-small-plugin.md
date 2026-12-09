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
- **B2, no "is plugin X on" outside the kernel.** Changed: both apps ask `runtime.runs(_:in:)` (placed and none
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
- **M5, More Image Formats' second list.** Changed: the extensions are written once, in `KindAddition.moreImages`;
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
