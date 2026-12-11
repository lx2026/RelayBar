# Task 120 — A new capability is a small plugin

Status: Active. Set by the owner on 2026-12-08 as the goal below, after Tasks 114 to 116 and 118 built less than the reorganisation plan asked for.

## Outcome

The owner's words:

> Restructure RelayBar and the mobile app so they are cheap and safe to grow: a new capability (a file type, a tool on a page, a file action or a search source) is added as a small, self-contained plugin in its own two or three files, without editing the core of the reader; Mac and mobile share one plugin system, so a plugin written once behaves the same in both and the Plugins screen can never drift from what a plugin really does; and the layers that exist only because the reader and RelayBar were once two apps are removed. PDF is the proof, not the goal: the work is done only when PDF has been rebuilt as such a plugin in both apps without any edit to the main window, the reader screen or the store, nothing a person could do before is lost, the tests pass, and the result is installed on my Mac.

## Evidence

- Tasks 114, 115 and 116 each listed part of the plan's second, third and fourth phases under "Cut from the plan", and Task 118 left three parts out. The owner withdrew that agreement on 2026-12-08: no reduction in scope. This task builds what those tasks left out.
- Measured on 2026-12-08 at `cf63478`, read only: adding PDF meant edits at 73 sites in 26 existing files (RelayBar 42 in 17, mobile 28 in 7, shared 3 in 2), besides PDF's own files. Of the 73, 47 ask a question a per-viewer definition could answer (extensions, limits, icon and words, whether it has find, comments, an outline, a source view, how it is cached), 19 ask for something a viewer could supply (its view, its loader, its search text, its thumbnail, its picture for the held swap), and 7 are a case in a closed list (`ReaderViewer`, the Mac's `PhotoFormat`, mobile's `Format`), the interface check's fixture and row, and the mobile gallery boards.

## Delivery Boundary

Included: everything the plan's second, third, fourth and fifth phases name, in RelayBar and in the mobile app on iPhone and iPad, in the same task.

Nothing a person can do today is removed, moved or reworded, except where Work says so. Saved preference files, comments files and caches written by build 44 still load. Where the plan names something the code does not have, the builder says so in the verification record and builds what the plan meant; no item is dropped without the owner's word.

## Work

Each numbered item is a series of commits, and `./scripts/test.sh all` and `./scripts/test.sh parity` pass after each.

1. **The kernel carries plugins.** In `Composition`:
   - A key that many features provide to and one collects from, each entry living exactly as long as the feature that gave it, shown as an edge on the Feature Map.
   - A plugin bound to its nodes in the tree, so the runtime knows which nodes a plugin owns. The lists of feature names on a descriptor, `mountedInReader` and every match by id in a view go. A descriptor carries its group and what it requires.
   - A need that may be absent, in place of booleans passed around the tree.
   - A subtree mounted through the runtime, in place of `ReaderFeatureMount`.
   - Settings a plugin owns, saved with the preferences and forgotten with a host.
2. **Both apps on the kernel.** The mobile `Registry<Entry>` and its `Provide` nodes, the Mac's paired keys (document text and prompt search, metadata and helper metadata, comments and remote comments) and the preview registry's backwards edges become contributions. One Paper Appearance feature. One id per plugin across the apps, with the old ids still read from a saved file. The reader reads its preferences directly, without the open-and-closed proxy.
3. **One Plugins screen.** One SwiftUI workspace in `CompositionUI` for the Mac window and both mobile layouts, with everything either has today: Retry, the five-state legend, Show on Map, row summaries, selectable text, groups, status lines, per-host choices and the host filter where an app has hosts. `PluginComposerView.swift` goes.
4. **The seam between the reader and RelayBar.** Six small contracts owned by the reader in place of the 20-method host protocol; `RemoteFileProtocol` leaves the shared package; the helper's own types stay inside RelayBar; the reader needs RelayBar's host services through the runtime, in place of the connector and its probe; one SSH session serves many hosts; one listing authority; no cast that can fail; small test doubles in place of `HostFixture` and `PartialRemoteSession`. Every check of data that came from a host stays.
5. **The reader's extension points**, in a shared `ReaderCore` both apps build on:
   - A file viewer: its extensions, limits, words and icon, what it can do (source view, comments, find, outline, thumbnails, details), how it opens a file into a session that owns its view, its find, its outline, its details and its picture for the held swap, and how it makes a thumbnail.
   - A tool on a page: its script, messages, menu and toolbar items and its guard on leaving. Comments becomes one.
   - A file action: one definition that draws the menu, the toolbar, the context menu, the shortcut and the mobile buttons.
   - A search text source and a details section.
   - The closed lists of formats become open identifiers a plugin declares.
6. **Existing viewers move onto them** in both apps: page (Markdown, HTML, text, notebook, table), image and video, one kind per series of commits, with before and after pictures that do not differ.
7. **Shared engines.** Find, the comments controller, the page builder, the scheme handler and its resource source, the search text cache, image metadata and the HTTP probe each have one copy in the shared package; the mobile copies go.
8. **The store in parts.** `LibraryStore` becomes the workspace, the viewer stage, scans, file mutations, transfers and search, over one folder index for this Mac and a host.
9. **PDF as a plugin.** PDF is taken out of the core and rebuilt on item 5, with page-one thumbnails for a file on a host and comments on a PDF, mounted with one line in each app. Search inside a PDF on a host is not built: the owner said on 2026-12-08 it is not needed for now. Search inside a PDF on this Mac stays as it is.
10. **Records and install.** The system specs say what is true; `ux-parity.md` has a row per behaviour changed; RelayBar is installed as described under Local install and the mobile app builds.

## Acceptance

- The commits of item 9 change no line of `MainWorkspace.swift`, `ReaderScreen.swift`, `LibraryStore.swift` or its extensions, apart from the one mounting line per app wherever the tree is declared.
- In each app's tests, a plugin defined only in the test target adds a file type, a tool on a page, a file action and a search source, and each works with no change to production code.
- A test that every node on the Feature Map that a plugin changes is one the runtime stamped with that plugin, for every plugin in both apps; the Plugins screen draws from that and from nothing else.
- Every row of [reader-behaviours.md](../system-specs/shared/reader-behaviours.md) keeps its state; pictures before and after of each viewer in RelayBar and on iPhone and iPad, light and dark, do not differ.
- Preference files, comments files and caches written by build 44 load unchanged; a test reads a file of that shape for each.
- `./scripts/test.sh all` passes and `./scripts/test.sh parity` reports 0 rows to fix.
- The installed RelayBar: `--check-remote-files` passes against a live host, the interface check exits 0 with no row failed, and a PDF, a notebook, a table, an image and a video are opened in it. The mobile app is installed on the owner's iPad or iPhone, or that is named as open.
