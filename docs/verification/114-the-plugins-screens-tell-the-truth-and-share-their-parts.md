# Task 114 verification — The Plugins screens tell the truth and share their parts

Branch `feat/plugins-screens`, from `0427e8b`, 2026-12-08. Work items 1 to 8 of [Task 114](../task-specs/114-the-plugins-screens-tell-the-truth-and-share-their-parts.md). The installed-app line of Acceptance is left to the owner: nothing was installed, notarized or run in `/Applications`.

## Commits

| Commit | What |
|---|---|
| `abe244e` | Item 1: the views ask `PluginComposer` what a plugin owns |
| `95d14cc` | Item 2: the unused exclusion goes |
| `2ad241a` | Item 3: every declared feature is mounted, both apps |
| `61674ce` | Item 4: Prompt Search and Paper Appearance from one descriptor each |
| `ce5c787` | Item 5, Data Saver, with `reconfigures` on the descriptor |
| `3e81876` | Item 5, More Image Formats, with item 6 |
| `6cb73e5` | Item 5, Table Preview |
| `d950059` | Item 5, Paper Appearance |
| `d5711cd` | Picture tool: the mobile gallery's demo host has a fixed id, so pictures compare from run to run |
| `edb1c7a` | Item 7: one map canvas |
| `18e1a7e` | Item 7: one inspector; mobile gains Retry |
| `48b51f0` | Item 7: one legend; mobile gains the five states |
| `672b579` | A test in each app that a preference file of today's shape loads with every switch where it was |
| next commit | Item 8 |

## Where the task's reading differs from the code

The spec was written before Task 116 gave the Mac 8 plugins and Task 118 added the PDF viewer. Against `0427e8b`:

- **"6 Mac and 15 mobile plugins."** The Mac had 8 (Notebook Preview and Table Preview came with Task 116). Every declared feature was mounted in all of them, as the spec says.
- **Data Saver.** Switching it reloaded each host's `files`, `search.files` and also `readers`, not only "files and file search". An open document on that host reloads; the list now says so.
- **Table Preview** was truthful on the Mac already (Task 116 left it so). The fault was mobile's only.
- **Paper Appearance** was truthful on mobile already: its two nodes are the app's and each host's.
- **Website Labels** cannot become one descriptor: its ids differ (`services` on the Mac, `service-labels` on mobile) and no plugin id may change. Its title, summary and icon were already the same.

## Item 1 — ownership through the composer

**Reading held.** `MobilePluginsList`, `MobilePluginDetail`, `PluginComposerView` and Settings matched feature ids themselves. **Change.** `PluginComposer.owns`, `isOnMap`, `isChosenPerHost` (unchanged rule: the plugin has realm-relative features) and `hostRealms(of:)`; `changes(switching:)` for the tests below. **Tests.** `testTheComposerAnswersWhatAPluginOwns`. **Seen.** Nothing changes for a person.

## Item 2 — unused exclusion

**Reading held:** no caller outside its tests. `FeatureTree.excluding(plugins:where:)` went with its half of the realm membership test (rewritten to build the tree with the plugin's node on or off per realm) and its sentence in `composition.md`. `excluding(_ ids:)` stays; the reader uses it.

## Item 3 — every declared feature is mounted

**Reading held**, now held by `testEveryFeatureAPluginDeclaresIsMountedWhileItIsOn` (Mac) and `everyFeatureAPluginDeclaresIsMountedWhileItIsOn` (mobile), each over its whole catalog with every plugin on.

## Item 4 — one descriptor per shared plugin

**Fault real:** mobile drew Prompt Search with `magnifyingglass`, the Mac with `text.magnifyingglass`; Paper Appearance had a mobile copy. Shown first by `aPluginBothAppsOfferHasOneTitleSummaryAndIcon` failing. **Change.** `PreviewPlugins.promptSearch` replaces the separate title and summary; `PluginDescriptor.mounted(features:…)` lets each app give a shared descriptor its own node ids without restating the text. **Seen.** Prompt Search's icon on mobile is the Mac's.

## Item 5 — the lists tell the truth

Each fault was shown first by a failing test that switches the plugin and compares every node's load `generation` before and after; the test then holds that exactly the nodes the plugin's list names changed. A plugin now declares `reconfigures`: nodes it does not mount that reload when it is switched. The composer lists them with what depends on them.

| Plugin | Fault (before) | Now |
|---|---|---|
| Data Saver (mobile) | "Nothing else would unload"; each host's `files`, `search.files`, `readers` reloaded | Its list names them under each host |
| More Image Formats | Mac: no node, no Show on Map, `preview.image` and `remote/preview.image` reloaded unnamed. Mobile: "No feature loaded" while on, both `formats` reloaded unnamed | A `preview.more-images` node at the root and in each host or the remote realm, holding nothing; the format registries are named as reloaded |
| Table Preview (mobile) | Both `formats` reloaded unnamed | Named |
| Paper Appearance (Mac) | No node on the map | A `paper-appearance` node, holding nothing; `HousePalette` is still applied before the first window and after each change, as before |

Tests: Mac `testSwitchingMoreImageFormatsChangesWhatTheWindowNames`, `…TablePreview…`, `…PaperAppearance…`, `testPaperAppearanceSwitchesThePaletteAtOnce…`; mobile `switchingDataSaverChangesWhatItsPageNames`, `switchingMoreImageFormats…`, `switchingTablePreview…`, `switchingPaperAppearance…`; shared `testAFeatureAPluginReloadsIsNamedWithWhatDependsOnIt`. The new Mac remote node needs `MediaSource`, so it waits with its realm like every other remote media node.

**Seen.** The Mac map gains `paper-appearance` and the two `preview.more-images` nodes; More Image Formats' row has Show on Map. On mobile More Image Formats reads Running while on, and the four lists name what they reload.

## Item 6 — More Image Formats per host (mobile)

**Fault real:** the host's value was honoured but no screen set it. **Change.** The descriptor has realm-relative features, so its page offers the same per-host control as Notebook Preview and Table Preview, in the same place; Settings asks `isChosenPerHost`. **Test.** `moreImageFormatsIsChosenForEachHostAsNotebookAndTableAre`.

## Item 7 — shared parts

`FeatureMapCanvas`, `FeatureInspector` (with `FeatureStatus` and `FeatureRelations`) and `PhaseLegend` in `CompositionUI`, each one definition with a window style (the Mac's sizes and words) and a touch style (mobile's). The Mac's old `MapCanvas`, `ContainerOutline`, `MapNode`, inspector and section types went; mobile's map and its own status and relations moved into the shared files.

**Pictures.** Taken off screen at each stage: the Mac window by `PluginsWindowSnapshotTests` (7: defaults light and dark, all on, reader open light and dark, two selections), mobile by `ScreenGallery Plugins PluginDetail PadPlugins` (6, light and dark), and the shared views by `ComposerSnapshotTests` (10, then 14). Compared pixel by pixel:

- **Before → after item 6.** Mac: only the map changed (the new nodes; the list column, x < 530, unchanged). Mobile: the Prompt Search icon, More Image Formats' status line and the new nodes. Shared fixtures: identical.
- **Canvas commit.** All 23 identical.
- **Inspector commit.** All 23 identical. Four pictures added with a failed feature (`plugins-failed-detail`, `plugins-failed-workspace`, light and dark), the first to show mobile's Retry; they have no before, as the old mobile views had no Retry to draw.
- **Legend commit.** Only mobile's legend row changed: `PadPlugins` and the two workspace fixtures, light and dark, now list Running, Waiting, Changing, Failed, Stuck and Plugin. The Mac legend is identical.

Looked at by eye: Mac reader open, light, before and after item 6; iPad Plugins dark before, light after item 6; iPhone plugin detail light, before and after; the shared remote selection dark after the canvas; the failed workspace light and failed detail dark after the inspector; crops of the iPad legend before and after. Kept here, reduced:

![Mac, reader open, before](assets/114-plugins/mac-reader-open-before-light.png)
![Mac, reader open, after](assets/114-plugins/mac-reader-open-after-light.png)
![Mac, defaults, after, dark](assets/114-plugins/mac-defaults-after-dark.png)
![iPad Plugins, before, dark](assets/114-plugins/ipad-plugins-before-dark.png)
![iPad Plugins, after, dark](assets/114-plugins/ipad-plugins-after-dark.png)
![iPhone Plugins, after](assets/114-plugins/iphone-plugins-after-light.png)
![iPhone plugin page with a failed feature and Retry](assets/114-plugins/iphone-failed-detail-dark.png)
![iPad inspector with a failed feature and Retry](assets/114-plugins/ipad-failed-inspector-light.png)

## Preference files

No key, shape or plugin id changed. `testAPreferenceDocumentOfTodaysShapeLoadsWithEverySwitchWhereItWas` (Mac) and `aPreferenceFileOfTodaysShapeLoadsWithEverySwitchWhereItWas` (mobile, with a host override) read a literal file of the shape `0427e8b` writes, check every switch and override is where the file put it, and that loading does not rewrite the file.

## Checks

- `./scripts/test.sh all` at `672b579`, warnings as errors: the script's own checks 21; RelayTransport 59 XCTest (2 skipped) and 48 Swift Testing; AppComposition 107 (2 skipped); RelayBar 427 (38 skipped) and 478 (17 skipped); mobile 111 Swift Testing, 6 XCTest and WebViewCheck, all passing. The first run had one failure outside this task: `TunnelStoreIntegrationTests.testStartAllKeepsIndependentOutcomesWhenOneMemberFailsItsRules` reached Failed after 0.7 s with a message other than the fake forwarding failure (line 601). It passed in five runs of its suite and in a second full RelayBar run. Its limits are 10 s and 12 s, so it is not a timeout; the assertion does not print the message, so the cause is not found. The test and the tunnel code are untouched by this task.
- `./scripts/test.sh parity`: 61 ledger rows, 0 to fix.
- `git diff --check`: clean.
- The mobile app built for the iOS SDK (`generic/platform=iOS`), unsigned: succeeded.

Every picture and test ran off screen: no window was shown or made key, nothing was activated, no simulator was used. Only loopback servers and in-process demo hosts.

## Open or unproven

- **The installed app.** Not installed; the interface check and the Plugins window's switches in `/Applications` are the owner's.
- **iOS views on a device.** The mobile pictures are the shared views rendered on the Mac; no iPhone or iPad ran this build.
- **Scroll of an open file.** The switch tests prove no other node reloads; the scroll position of an open file of another kind was not measured.
- **Data Saver still reloads `readers`.** The list now says so; the optional need that would avoid it is cut by the spec.
- **Marker nodes.** `preview.more-images` and `paper-appearance` hold nothing; the formats are still registered by `preview.image` or `formats`, and the palette by the app.
- **Website Labels** keeps two ids, so two descriptors with the same text.
- **Lines.** Sharing did not shrink the code: production Swift +610 −427, because each shared part carries both styles.
