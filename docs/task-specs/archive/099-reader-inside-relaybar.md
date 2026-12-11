# Task 099: The reader inside RelayBar

Status: Complete; installed as RelayBar 2.0.0 (39) on 2026-12-06
Depends on: Task 098
Part of: the merge of Frame into RelayBar, with Tasks 100 and 101

## Outcome

RelayBar is the only app. Everything Frame does runs inside RelayBar, in one process: the popover's Remote Files… opens the start page, and choosing a folder or a file goes into the reader. No Frame app is built or installed, and nothing a person can see says Frame. What a person had in Frame is still there.

## Delivery Boundary

Included: `Apps/Frame` (its code becomes libraries; its app target, bundle and packaging go), `Apps/RelayBar` (hosts the reader; minimum macOS 14, still universal), the bridge code in `Packages/AppComposition`, build and test scripts, CI, the system specs, the parity ledger, the unreleased notes and the local install.

Excluded: bringing upload, folder download, files over 100 MiB and hosts without Python into the reader, and removing the Remote Files window (Task 100); reorganising Settings, renaming internal modules and directories, the website and release tooling (Task 101); any published release.

## Other apps

- **Mobile.** No change; it is already one app. Ledger rows keep their Frame column until Task 101 folds it into RelayBar's.

## Design rules

These hold for every work item and are what review checks first.

- **One process, one kernel.** `RelayBarComposition` owns the only `FeatureRuntime`. Nothing else calls `runtime.set`.
- **The reader is a subtree.** It mounts when the reader window opens and unmounts after the window has closed and the reader has shut down, as `RemoteFilesWindowFeature` does today. With the window closed the reader holds no store, watcher, WebKit view, timer or task. Feature identifiers stay as they are.
- **Capabilities, not reach-through.** The reader gets remote files through a service a RelayBar feature offers to the runtime. Neither side imports the other's internals to get at it.
- **Delete, do not wrap.** Code that existed only because there were two processes is removed, not kept behind an in-process shim.
- **The merge is a cleanup.** Older RelayBar code the reader makes unnecessary is removed in the task that makes it unnecessary, with its tests. Each verification record gives production and test line counts before and after, by app.
- **No new names or surfaces.** Labels come from the two apps as they are. The exceptions are listed in items 7 and 8.

## Work

1. **Libraries.** The app shell in `Apps/Frame/Sources/Frame` becomes a library target beside `FrameKit`. RelayBar's Xcode target and its SwiftPM package link both. RelayBar's deployment target becomes macOS 14 and the build stays universal. The renderer's resource bundles are packaged once. By the end of the task the `Frame` executable, `Apps/Frame/AppBundle`, Frame's bundle script and the Frame branches of the packaging and notarization scripts, the Makefile and CI are gone.
2. **One composition root.** The reader's features mount into RelayBar's runtime as the subtree described above. `HousePalette.apply` is called from one place. App-wide state the reader sets at launch (scroller style, session temp purge) is applied once, by RelayBar, and only where it does not change the popover or the tunnels.
3. **Plugins.** One catalog and one stored set of choices: recovery, services, paper, more-images, prompt-search and comments. `paper` and `more-images` are one plugin each. The `frame` plugin goes. One Plugins window, RelayBar's, opened from Settings and from the reader's menu. A reader plugin can be switched while the reader is closed and takes effect when it mounts.
4. **Remote files in process.** A RelayBar feature offers the reader's `RelaySession` through `FrameRemoteLink(connector:)` over a transport that calls the broker directly. Request and response types, validation, limits and job lifetimes stay. Removed: the socket, framing and peer checks; consent and revoke; handoff and start-page nonces; version and Info.plist capability checks; both URL schemes; the quit observer and its probe; Open RelayBar and Browse in RelayBar…; the app-group transfer directory, replaced by a cache directory of RelayBar's own with no second copy. Closing the reader ends its session and releases its jobs.
5. **The reader window.** A window controller in RelayBar hosts the reader's root view: hidden title bar with the same traffic-light placement, 1280 × 800 by default, 960 × 640 minimum, frame and split positions remembered. While it is open RelayBar is a regular app with a Dock icon and a menu bar; when it closes RelayBar is in the menu bar only. Launch, including at login, never opens it. Clicking the Dock icon brings it forward. Opening RelayBar again while the reader is closed, from Finder, Spotlight or Launchpad, opens it on its start page, as Remote Files… does. Dropping a folder on it opens the folder. The window's title is RelayBar.
6. **Menus and keys.** Every command and shortcut in `FrameCommands` works while the reader is key and shows in the menu bar. The app menu has About RelayBar, Settings… (⌘,), Plugins… and Quit RelayBar (⌘Q). ⌘W closes the window and leaves RelayBar running. The Verification menu stays in DEBUG builds only.
7. **Quit.** One quit path: the reader shuts down first by its existing protocol, then RelayBar, inside RelayBar's existing deadline. Quit RelayBar chosen from the menu bar or by ⌘Q while a tunnel is running asks once, "Quit RelayBar?" with "Running tunnels will stop.", Cancel and Quit. Quit in the popover behaves as today.
8. **Remote Files… and the start page.** The popover's Remote Files… always opens the reader on the start page; while a file operation runs or a comment is being written it only brings the window forward. Its help and hint go back to the text they had before Task 098. On the start page the third action reads "Upload and Download…" and opens the Remote Files window until Task 100 removes both; the states about RelayBar being missing, not running or out of date go. In the Remote Files window "Open in Frame" reads "Open in Viewer" and opens the reader at that folder in process.
9. **Settings.** One Settings window, RelayBar's. The reader's panes are added to it as they are. ⌘, in the reader and Settings in the popover open the same window. The Frame Viewer access section goes.
10. **Names.** No string, menu, window title, alert, accessibility label, icon or bundle that a person can see says Frame or treats RelayBar as another app. Names written inside a person's own folders stay, because other installs and the mobile app read them: `.frame/comments/` and `Archive/.frame-archive` with its marker text.
11. **Carrying data over.** At the first launch of this build RelayBar copies once, leaving the originals untouched:
    - the reader's preferences (recent files, last library, display, previews, layout) from Frame's container into a reader preferences file of RelayBar's own, separate from RelayBar's; for plugin choices RelayBar's stored choice wins and Frame's fills the gaps;
    - the catalog store (library roots, favourites, opened files, folder baselines) into RelayBar's Application Support, opened from then on by explicit URL, with record identifiers unchanged;
    - each library root's location, read from its bookmark and saved in a form RelayBar can resolve; a root whose location cannot be read stays listed as unavailable with Locate Folder…;
    - `hiddenRecentRoots` and the legacy keys the reader still reads.

    Remote favourites and opened marks keep working because host and root identifiers are computed as before. The copy can run twice without harm, logs source and copied counts and never a name or a path, and on failure leaves the originals, says so once and tries again at the next launch. RelayBar's `frameViewer.readAccess.v1` key and stored `frame` plugin choice are dropped.
12. **Sandbox.** The reader now runs unsandboxed inside RelayBar. Document rendering keeps every restriction it has. `docs/system-specs/shared/security-boundaries.md` is rewritten to state the boundary as it now is.
13. **Tests.** Deleted with their code: socket, pairing, consent, handoff and version tests. Kept: the broker's limits and job lifetimes, the reader's suites, the Remote Files suites. New:
    - one runtime holds both trees with unique identifiers; the reader subtree mounted and unmounted fifty times leaves no store, window, task or timer behind;
    - launch shows no window; opening and closing the reader switches the activation policy both ways; tunnels are untouched by either;
    - every reader command is in the main menu with its shortcut; ⌘W and the quit path, its order, its deadline and its question;
    - listing, fetching, searching, comments and deleting through the in-process session; closing the reader releases its jobs;
    - the carry-over on stores built like the real ones, run twice, with a failing copy, and with an unreadable bookmark;
    - a scan of the built app's strings and resources for "Frame" outside the names item 10 keeps;
    - off-screen snapshots of the start page in RelayBar, Settings with the reader's panes, and Plugins, in light and dark.
14. **Records and install.** Update the system specs (the reader's module spec, Remote Files, composition, build and release), the ledger and the unreleased notes; write the verification record. Then install as `AGENTS.md` says: raise the build number, notarize, install, move `/Applications/Frame.app` into the backups folder, and test the installed app, including the carried-over counts from its log.

## Acceptance

- `/Applications` has RelayBar and no Frame. RelayBar is notarized, universal, needs macOS 14, and runs with its saved tunnels.
- Remote Files… in the popover opens the start page inside RelayBar. A recent file in a folder on this Mac and one on a host open in the reader with the tree revealed.
- With the reader closed RelayBar has no Dock icon; with it open it has one and a menu bar holding every reader command. ⌘W returns it to the menu bar. Tunnels keep running throughout.
- After the first launch the reader lists the same recent folders, favourites, opened marks and settings Frame had, and comments beside documents show. Frame's own files are unchanged.
- No socket, consent prompt, pairing message or URL scheme remains, and the scan of item 13 finds no "Frame".
- One Plugins window lists the six plugins. One Settings window holds both apps' settings.
- Upload and Download… opens the Remote Files window, which uploads, downloads and deletes as before.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean.

## Manual evidence

Where the focus lands, the Dock icon appearing and going, the menu bar, and the look in light and dark are checked by the owner in the installed app.

## Consequence to decide before any release

RelayBar would need macOS 14, where it needs macOS 13 today. People on macOS 13 would stay on the last published build.
