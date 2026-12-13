# Task 120 — Lean shared architecture and plugin boundaries

Status: Active. RelayBar 2.0.0 (58) is installed. The [verification record](../verification/120-a-new-capability-is-a-small-plugin.md) covers the automated checks and the simulator and physical iPad runs.

Revised 2026-12-11. Replaces the 2026-12-08 spec after its first implementation landed PDF, shared engines, and one Plugins workspace, but grew production Swift from 63,248 lines (`cf63478`) to 75,644 lines (`a277a317`) through third-party-style plugin ceremony and manual store parts.

## Outcome

Two goals govern the architecture: **scalable structure** (adding a file kind, viewer, plugin, or shared behaviour touches one clear place across RelayBar and Mobile) and **concise code** (every abstraction earns its lines by removing duplication or containing a real lifecycle or security boundary, never by adding speculative third-party-SDK ceremony).

RelayBar and the mobile app (iPhone and iPad) share one lean core in `Packages/AppComposition`, one user-facing Plugins workspace (`CompositionUI`), and centralized metadata tables for file kinds, viewers, and shortcuts. Every user-facing capability today—PDF, notebooks, tables, images, video, comments, search, Paper Appearance, Plugins toggles, per-host overrides, and the Feature Map/Inspector—remains intact in both apps, while net production Swift shrinks substantially from the 75,644-line post-reorganisation peak (`a277a317`).

## Delivery Boundary

Included: RelayBar and the mobile app on iPhone and iPad, plus shared code in `Packages/AppComposition`.

Explicitly kept (not cut or weakened):

- All user-facing features, menus, shortcuts, and UX parity commitments across both apps.
- `RemoteFileBroker`'s in-process listing authority (paths, sizes, modified times, SFTP records, companion sets), `RemoteHostContracts` as the reader–broker compile-time seam, and all host-reply and host-side TOCTOU validation.
- `PluginSettings` (preserves unknown-owner values across saves and wipes every per-host trust and preference entry together via `forget(scope:)`).
- Compatibility with preference, comment, and cache files written by build 44.
- `CompositionUI` Plugins workspace, Feature Map, Inspector, Legend, and `PluginReport` status lines (including partial-failure wording while listed in [ux-parity.md](../system-specs/shared/ux-parity.md)).
- OpenSSH subprocess transport (`posix_spawn` + `ProcessBox`) on Mac and SwiftNIO `RelayTransport` on Mobile.

Explicitly retired from the 2026-12-08 spec:

- Zero-core-edit third-party-SDK test contracts (`SampleKindPlugin`, `MadeUpAction`) and synthetic `exclude(...)` core-feature tests.
- Five manual `ObservableObject` `LibraryStore` parts (`LibraryScans`, `FileMutations`, `LibrarySearchState`, `Transfers`, `LibraryServices`), replaced by Swift `@Observable` per-property tracking and topic extensions.
- Seven duplicate `Session*` protocol keys wrapping one `RelayRemoteClient`, untoggleable internal `preview.*` and zero-lifecycle core `Feature` wrappers, static built-in `GiveActions` runtime fibers, and single-implementation `PageTools`.

## Work

Each numbered item lands as a clean series of commits; `./scripts/test.sh all` and `./scripts/test.sh parity` pass after each.

1. **`LibraryStore` on `@Observable` and one folder-children owner (RelayBar).** Keep `LibraryStore` flattened into topic extensions over one `FolderIndex` (`LocalFolderIndex`, `RemoteFolderIndex`). Migrate `LibraryStore` from `ObservableObject` to `@Observable` (removing `OperationActivity`, forwarding accessors, and manual `objectWillChange` sinks) and add redraw-count tests proving a search keystroke and a scan batch do not redraw unrelated views. Unify `rootFolder` and `folderNodeCache` onto `localFolders.results` so `FolderTreeBuilder` retires cleanly. *(Mobile has no `LibraryStore`.)*
2. **Confirmed-dead code and unused kernel primitives (shared + both apps).** Delete `TypingFields`, `Slot.drained`, `ActionNeed.session`/`FileActionHost.session`, `PreferenceStore.settings/update`, `Plugin.settings`, `PluginDescriptor.requires`, dead `ReaderScanningFeature.scan`, and unread `HostAssetResult.companions` (both Swift and Python helper), updating the corresponding lines in [composition.md](../system-specs/shared/composition.md).
3. **Cross-app sharing and internal deduplication (shared + both apps).**
   - Share the Comments session controller, storage conflict-retry helper, and common comment display rows in `Packages/AppComposition/Sources/DocumentReview` (keeping platform-specific editor presentation).
   - Share PDF viewer controller logic across RelayBar (`PDFReader`) and Mobile (`PDFPane`/`ReaderPDF`) in `ReaderCore/Plugins/PDF`.
   - Share WebKit configuration, link classification (`ReaderLink.classify`), and residual search glue (`SearchReadPlan`, `DocumentTextSource`) in `Packages/AppComposition`.
   - Deduplicate `ObsidianMarkdownCompatibility.swift` internal block and inline walkers (with before/after rendered pictures), Mobile `GoPage` iPhone/iPad pipelines (`HostWorkspace`/`PadWorkspace`), Mac UI primitives (`ReaderPalette`/`ReaderColors`, hover button styles, segmented switch, overlay scroller, row views, `SettingsView` bindings), and safe `SFTPRemoteFileService` / `RemoteFile*` / `TunnelEditorView` lock, validation, and parser boilerplate.
   - Smooth iPad sidebar and split transitions using shared motion settings. Keep drag state local until release. Exercise the reader on iPad and record the hitch metric when available. The iPhone layout has no split view or sidebar.
4. **Close the two open UX parity rows (both apps).**
   - `A notebook or table while its preview's node is down`: both RelayBar and Mobile fall back to showing the file as text.
   - `Shared plugin text`: Comments uses one shared switchable plugin descriptor with matching title and summary in both RelayBar and Mobile.
5. **Listing lifetime (RelayBar).** Retain exact authority for every live selection and outstanding operation until release or session close. Bound the cache of unreferenced folder replies, keep the latest requested successful reply for path transfers and delete `RelayRemoteClient`'s stale-renewal, stale-retry, and 16-listing batch-split dance. *(Mobile talks to SFTP directly and has no broker.)*
6. **Trim untoggleable internal micro-features and static-action fibers (shared + both apps).**
   - Restore an action-placement golden test first, then stop spawning `GiveActions` runtime fibers for static non-switchable built-in menus and shortcuts while keeping shared placement/key tables (`FileActions`, `KeyRouting`, `ActionQuestions`) and switchable plugin actions.
   - Collapse the seven `Session*` keys into one `RelaySession` key, flatten untoggleable zero-lifecycle core `Feature` wrappers and `preview.*` fibers (keeping real async lifecycles such as `LocalAccessFeature`, `RemoteSessionFeature`, and user-switchable plugins), and replace single-implementation `PageTools` with direct Comments wiring gated by the Comments plugin.
   - Keep independent preview lifetimes when a format has its own Settings switch or byte limit. Keep tests for cancellation, in-flight operations and reactivation.
   - Keep centralized viewer and file-kind metadata tables in `ReaderCore` without requiring synthetic test-only plugins to register capabilities with zero production edits.
7. **Specs, verification record, and local install.** Update affected files under `docs/system-specs/`, record net production Swift LOC deltas against `a277a317` in [the Task 120 verification record](../verification/120-a-new-capability-is-a-small-plugin.md), build, notarize, install, and test RelayBar locally per `AGENTS.md`, and verify the mobile app builds for iOS Simulator (recording device checks when run).

## Acceptance

- Every user-facing behaviour in [reader-behaviours.md](../system-specs/shared/reader-behaviours.md) and [ux-parity.md](../system-specs/shared/ux-parity.md) works in RelayBar and on iPhone and iPad; `./scripts/test.sh parity` reports `0` rows to fix, and the two rows previously owed by Task 120 are closed.
- `LibraryStore` uses `@Observable` with no manual `ObservableObject` parts or `OperationActivity` wrapper, and automated redraw-count tests verify that a search keystroke and a scan batch do not redraw unrelated views.
- Action-placement golden tests pass before and after removing static `GiveActions` fibers, and before/after Markdown renders match after walker deduplication.
- Preference, comment, and cache files written by build 44 load unchanged, and `PluginSettings` preserves unknown-owner values and `forget(scope:)` per-host cleanup.
- `RemoteFileBroker` retains listing-authority checks for delete, upload, download, and fetch while held selections survive refresh and cache pressure without stale-renewal churn. A late response cannot replace newer cached metadata.
- Net production Swift LOC (`Sources/`) decreases across each completed item relative to `a277a317` (75,644 lines) and is recorded in the verification record.
- `./scripts/test.sh all`, `./scripts/test.sh parity`, `plutil -lint`, and `git diff --check` pass; the mobile app builds for iOS Simulator.
- The installed RelayBar passes signature, stapled-ticket, Gatekeeper, `ProductNameTests`, `--check-remote-files` against a live host, and `--check-interface` with exit 0 and no row failed (naming any skipped rows as unproven).
