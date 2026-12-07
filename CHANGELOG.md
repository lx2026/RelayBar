# Changelog

Notable RelayBar changes are recorded here. Released sections from 2.0.0 Beta 1 to Beta 6 also record the separate reader app that shipped beside RelayBar.

## Unreleased

- RelayBar now includes the reader, and there is no separate reader app. Remote Files… opens the reader on its start page in a RelayBar window: resume a recently read file across local and remote folders, open an exact path on a saved host, or open a folder. Opening RelayBar again from Finder, Spotlight or Launchpad opens the reader too. While the reader is open RelayBar has a Dock icon and a menu bar; when it closes RelayBar is back in the menu bar only. One Settings window holds RelayBar's settings and the Viewer's, and one Plugins window lists all six plugins. RelayBar now needs macOS 14.
- At its first launch RelayBar copies what you had in the separate reader app: recent folders and files, favourites, opened marks, folder baselines, display and preview settings and plugin choices. A plugin choice already made in RelayBar wins. That app's own files are left as they were. Each folder is found again the first time the reader lists or opens it; one that cannot be found stays listed with Locate Folder…. If something cannot be copied, RelayBar says so once and tries again at its next launch.
- RelayBar is not sandboxed, so macOS asks the first time the reader reads a folder in Documents, Desktop, Downloads, a removable volume or a network volume. The reader reaches saved hosts without a separate permission step, and Settings no longer has a viewer access section.
- The reader is RelayBar's one file window; the Remote Files window is gone. For a remote folder the reader offers Upload… and Download Folder…, and Export Exact Copy… of a remote file has no size limit; transfers show bytes with Cancel and Retry. Deleting remote files waits five seconds with Undo. Add Path… adds an SSH host and removes a saved one. JSON shows pretty-printed with colour. On a host without Python 3 the reader lists, opens, uploads, downloads and deletes over SFTP, with file icons in place of thumbnails and one notice that search covers loaded folder names and that comments and archive are unavailable. Settings' General pane no longer has a Previews section.

- Comments are now kept in `.relaybar/comments/` beside each document, with `format` `relaybar-comments`, and the reader's archive marks itself with `.relaybar-archive` (on a host, `.relaybar-remote`) and `.relaybar-asset.json` records. What an earlier build saved under the earlier names is renamed in place the first time the reader or the mobile app reads it, so every comment and every archived file is still there; a folder that cannot be renamed is read where it is. An earlier build does not see comments or an archive after they have moved. The library column keeps its width.
- `RelayBar --check-remote-files <ssh-host> <remote-folder>`, run from a terminal, tests the reader's remote files against a host without starting the app: it uploads, finds, fetches, downloads and deletes one file of its own and prints a line per step.

- The reader finds every matching document when capitalization or trailing spaces change during a library search.
- File Search prepares names as each folder arrives.
- On iPhone and iPad, find within an open document, search Markdown and text by content, or open a recent file with Command-O. File Search highlights matching letters and opens body results at the matching passage.
- Mobile readers can annotate passages on a host and exchange comments with the Mac reader through the same version 1 files. The mobile comments list shows source lines and replies together and groups resolved comments under one disclosure.
- File Search drops stale results from unreadable folders and uses space freed by removed folders when indexing replacements.
- Mobile sorts equal timestamps by name and shows recovery instructions for recognized connection failures.

## [Paired macOS 2.0.0 Beta 6](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.6) - 2026-12-01

RelayBar build 35 pairs with [Frame build 34](https://github.com/lx2026/RelayBar/releases/tag/frame-v2.0.0-beta.6). Both update by manual download.

- Frame reuses file names across searches and keeps recently searched document and prompt text in memory. On this Mac it reads Markdown and plain text before image prompts, pausing between files when a document opens. The Icons grid lays out the rows in view.
- Frame now records its shutdown steps and bounds the cleanup wait at ten seconds.
- Frame’s Open Quickly… (⌘O) finds files and folders by letters in their names or paths, including in linked libraries, and remembers recently read files per library. Open Folder… (⇧⌘O) goes straight to the folder panel. Library search and document find now lay out the magnifier, editor and clear button separately.
- Frame lists folders and files newest first, groups dot names under a counted Show row and displays recovery instructions for recognized SSH failures.
- Frame supports keyboard activation of the hidden-items row and includes the count in its accessibility label.
- Frame reads compressed PNG prompts locally. Frame shows generation settings and camera details under the same labels.
- Frame opens `.mdown` and `.mkd` as Markdown and `.text` as plain text. Pin and Unpin use a pin icon and keep existing saved items.
- Frame enables More Image Formats by default. Switching it off leaves JPEG and PNG previews enabled.
- Frame opens any folder at its top level at once, even one with tens of thousands of entries, and fills Subfolders in progressively without holding the window. The Subfolders scan skips `node_modules`, `build` and similar folders (choosing one scans it), stops at 10,000 folders or 100,000 files, and can be stopped. "Reading folder…" offers Cancel after five seconds, and a remote listing with no reply for 75 seconds ends in the error state with Retry.
- Frame searches the whole library from the field above the tree (Edit ▸ Search Library…, Command-Shift-F): every file by name and path, and Markdown and plain-text files by their content, in any folder whether or not it was opened. Results are listed in place of the tree and, in Icons mode, in the grid; typing never changes the file on show, and choosing a result opens it with the list kept. Prompt Search now adds the text of images to that search, and its description in Frame and the mobile app says so. With an updated RelayBar, the same search runs on the linked SSH host, including folders Frame has never opened. Older v7 hosts retain name search in listed folders.
- Linked search waits 400 ms after typing. A single ASCII letter or digit shows listed-folder matches. Changing the query stops the previous host walk.
- The rounded find field opens with ⌘F or with ⇧F in Markdown, Source, JSON and plain text. Library search marks use a quieter color than find or comment marks. ⌘G and ⇧⌘G move between matches. Choosing a library text result opens the matching passage.
- Frame adds Comments, a plugin that is on by default. Select a passage in a local document or a document on a compatible linked SSH host and choose Comment, Edit ▸ Add Comment (⌥⌘M) or Add Comment in the page's menu. Comments are marked in the page, listed behind a button in the top row, and can be edited, resolved, reopened, deleted and copied as Markdown. They are saved beside the document in `.frame/comments/<name>.json`, which an agent or a person can read and reply to; Frame shows those replies and never writes them. A file Frame cannot read is left as it is.
- Copy All includes the comments-file path, comment IDs and instructions for replying. Frame checks linked comments with the active reader’s document timestamps. RelayBar preserves file permissions when saving replies and resolutions.
- Frame never lists, counts, scans or searches a folder named `.frame`, in local or remote libraries.
- Markdown with CRLF or CR line endings is read line by line in all three apps, so front matter, footnotes and other Obsidian syntax work as they do with LF.

## [RelayBar 2.0.0 Beta 5](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.5) - 2026-11-20

- The first click on the menu bar icon opens the popover even when macOS launched RelayBar hidden.
- Remote Files lists folders first, sorts each group newest first and puts dot names under a Show button. The button includes the number of hidden items in its accessibility label.
- SSH errors explain how to recover from a changed or untrusted host key.
- RelayBar previews MOV, M4V and WebP, and opens Markdown documents up to 10 MiB on reader paper. More Image Formats is on by default. Switching it off keeps JPEG and PNG previews. Website Labels is the new name for Service Labels.

## [2.0.0-beta.1] - 2026-11-17

RelayBar 2.0.0 Beta 1 and Frame 2.0.0 Beta 1 ship as a pair. Frame's beta is
its first public build. RelayBar 1.6.0 remains the stable release.

### Added

- Frame views images, video, Markdown, HTML and text in local folders and,
  through RelayBar, on SSH servers. It needs macOS 14 or newer and has no
  updater.
- **Open in Frame** in Remote Files hands the current folder to Frame. RelayBar
  asks once before Frame may reach remote folders and keeps SSH credentials.
- Both apps have a Plugins window: Reconnect on Wake, Service Labels and Open in
  Frame in RelayBar, Prompt Search in Frame, and Paper Appearance in both.
- Remote Files previews HTML pages, which can run scripts and load online
  resources.

### Changed

- The popover has a summary header, one line per profile with a status mark
  that differs by shape, and controls that appear on hover. Settings is its own
  window with a switch and size limit for each preview format. The app and
  menu-bar icon is a new route mark.
- Markdown previews use a renderer shared with Frame; a dense 200 KB test
  document renders in about 0.5 s instead of 7.2 s.

### Security

- RelayBar and Frame verify each other's signed identity over a local bridge,
  protocol 7, which refuses older peers. Frame is sandboxed.
- Both universal beta ZIPs are signed with a Developer ID, notarized by Apple,
  and stapled for offline Gatekeeper verification.

## [1.6.0] - 2026-09-29

### Added

- SSH retries use a saved limit from 0 to 100 in Settings (default 10); set
  it to 0 to disable automatic retries. Delays grow from 5 seconds to a
  5-minute cap, and brief reconnects no longer reset the retry budget.
- Remote Files previews bounded UTF-8 JSON with selectable syntax highlighting,
  wrapping, and vertical scrolling, plus MP4 video with native playback
  controls that start paused.
- Single and bulk remote-file deletion share a five-second Undo window before
  any removal reaches the server. Selection mode supports file-only bulk actions.
- Uploads show byte and percentage progress during transfer.

### Fixed

- Delete controls use destructive styling, and the browser's trash action no
  longer sits beside Download.
- Compact tunnel endpoints, separate host labels, and paths that preserve the
  final folder name make narrow rows easier to distinguish. Narrow Remote Files
  toolbars switch to icons before squeezing the path.
- Profile forms explain the first invalid field beside the disabled save
  button. Forwarding-rule controls fit the popover, and SSH placeholders render
  as plain text.

Deletion is permanent once the Undo window expires and the server accepts it.
Directories and symbolic links are excluded from deletion.

## [1.5.1] - 2026-08-27

### Added

- Named groups keep Start All and Stop All visible at the right side of each
  header, with state-aware enablement and accessible group-specific labels.

### Fixed

- Homebrew installations now register RelayBar's bundle identifier for the
  native upgrade lifecycle: a running app quits before replacement and reopens
  afterward, while an app that was stopped stays stopped.

Existing Homebrew receipts created before 1.5.1 do not gain the new lifecycle
directive retroactively. Run `brew reinstall --cask lx2026/tap/relaybar` once,
or quit RelayBar manually for the first later upgrade.

## [1.5.0] - 2026-08-25

### Added

- A persistent Remote Files split workspace keeps recent folders and recent
  hosts one click away, with bounded recent paths nested beneath each host.
- **Add Path…** opens any validated absolute path through a recent connection,
  saved host, forwarding profile, or concrete SSH-config alias.
- Single-file upload stages data under an app-owned hidden name, then publishes
  only with the server's advertised hard-link or POSIX-rename guarantee.

### Changed

- Remote browsing, previews, downloads, and uploads stay in one resizable
  native window with a hideable sidebar and responsive narrow layouts.
- Opening Remote Files is connection-free until a location is selected; stale
  recent paths remain visible and retryable instead of silently disappearing.

### Security

- Recent history stores only bounded host identities and normalized absolute
  paths locally; directory listings and file content remain session-only.
- Upload conflict handling fails closed for missing SFTP extensions, raced-in
  targets, directories, symbolic links, and SSH-master replacement.
- The universal stable ZIP is signed with a timestamped hardened-runtime
  Developer ID, notarized by Apple, and stapled for offline Gatekeeper
  verification.

## [1.4.0] - 2026-08-18

### Added

- Signed in-app updates with an explicit manual check and optional weekly
  checks. RelayBar still asks before installing and never stops active tunnels
  without a decision.
- A compact Settings footer shows the packaged version and build, copies that
  identity, and links to the project website and repository.

### Changed

- An exact remote Markdown or supported image path opens directly in the
  existing bounded preview. Other regular files remain selected for explicit
  download instead of being treated as directories.
- New and Edit Profile forms keep balanced scrolling insets without reducing
  the usable content width.

### Security

- Sparkle 2.9.4 is pinned exactly, uses the embedded EdDSA public key and signed
  HTTPS appcast, and disables automatic download and installation.
- The universal stable ZIP is signed with a timestamped hardened-runtime
  Developer ID, notarized by Apple, and stapled for offline Gatekeeper
  verification.

## [1.3.0] - 2026-07-30

### Added

- A native in-popover setting can register RelayBar to launch when the current
  user logs in while leaving every saved forwarding profile stopped.
- Named group menus can start inactive members, stop active members, or restart
  only the members that were active when the command began.
- Image and Markdown previews retain the current folder's previewable files in
  a resizable, hideable sidebar with fast mouse and keyboard switching.

### Changed

- Remote Files reuses one private SSH master for folder listings, previews, and
  downloads. Bounded session caching makes Back and revisits immediate while
  stale folders revalidate without blanking their contents.
- Folder opens now show their target path immediately, remain cancellable, and
  preserve the prior folder and selection when an uncached open fails.
- Image previews use a quieter adaptive canvas, and Markdown uses a focused
  reading width with a calmer toolbar and grow-only preview window sizing.

### Fixed

- Remote Files control sockets account for OpenSSH's temporary bind suffix and
  stay within macOS's Unix-socket path limit.
- Superseded navigation and preview work can no longer publish stale content or
  leave its temporary preview directory behind.
- Login-item failures preserve the system-reported state, and the forwarding
  rule type control no longer squeezes its redundant label into a narrow
  column.

### Security

- The universal stable ZIP is signed with a timestamped hardened-runtime
  Developer ID, notarized by Apple, and stapled for offline Gatekeeper
  verification.
- Remote Files owns and removes its private SSH control socket and continues to
  run bounded, separately cancellable SFTP children without adding a new
  network protocol dependency.

## [1.3.0-beta.1] - 2026-07-26

### Added

- A native in-popover Settings screen can register RelayBar to launch when the
  current user logs in, while leaving every saved forwarding profile stopped.
- Named group menus can start inactive members, stop active members, or restart
  only the members that were active when the command began.

### Fixed

- Login-item operation errors preserve the system-reported toggle state so a
  failed change remains truthful and retryable.
- The forwarding-rule type segmented control no longer squeezes its redundant
  **Type** label into a vertical column at the 380-point popover width.

### Security

- The universal beta ZIP is signed with a Developer ID, notarized by Apple, and
  stapled for offline Gatekeeper verification.

## [1.2.1] - 2026-07-26

### Added

- Remote Files can save a standalone SSH host without creating or starting a
  port-forwarding profile.
- The server picker combines recent successful connections, saved hosts,
  forwarding profiles, and concrete aliases from `~/.ssh/config`.
- Standalone hosts can be removed without changing forwarding profiles or SSH
  config.

### Fixed

- The New Profile form now stays inside the 380-point menu width and no longer
  clips its left edge.
- The Group field displays one label instead of repeating the native picker
  label.

### Security

- SSH-config discovery is read-only and bounded to 1 MiB and 256 concrete host
  aliases. Wildcard, character-pattern, and negated aliases are ignored.
- The universal macOS ZIP is signed with a Developer ID, notarized by Apple,
  and stapled for offline Gatekeeper verification.

## [1.2.0] - 2026-07-25

### Added

- Flexible forwarding profiles with repeated and mixed `-L`, `-D`, and `-R` rules over one managed SSH connection.
- Local and remote SOCKS forwarding, TCP and Unix-socket endpoints, reverse-SOCKS destination policy, and OpenSSH-assigned remote ports.
- Optional profile groups with lightweight sections, move, rename, and ungroup actions that do not restart active SSH processes.
- Exact-path Remote Files browsing with navigation, refresh, file and folder downloads, progress, cancellation, and Finder reveal.
- Safe read-only previews for supported remote images and Markdown, including GFM, common Obsidian reading syntax, syntax highlighting, footnotes, callouts, and native math.

### Changed

- Existing single local-forward records migrate to typed one-rule profiles while preserving stable profile data.
- Quick Add imports forwarding-only SSH commands into validated typed rules without invoking a shell.
- Runtime forwarding state, retry behavior, browser actions, socket cleanup, and Remote Files connection reuse operate on the generalized profile model.
- Post-beta reliability work hardens SSH control buffering, restart coordination, directory progress polling, grouping, and error normalization.

### Security

- Forwarding, Remote Files, and preview inputs use bounded structured parsing and fixed executable argument arrays.
- Remote Markdown remains inert: raw HTML is not activated, remote embeds are not fetched, and unsafe links are blocked.
- SFTP cancellation owns child reaping and serializes signal delivery so delayed escalation cannot target a recycled PID.
- Early child exits cannot terminate RelayBar with `SIGPIPE`, and close-by-default spawning preserves batch standard input.
- The universal macOS ZIP is signed with a Developer ID, notarized by Apple, and stapled for offline Gatekeeper verification.

## [1.2.0-beta.1] - 2026-07-24

### Added

- Flexible forwarding profiles with repeated and mixed `-L`, `-D`, and `-R` rules over one managed SSH connection.
- Local and remote SOCKS forwarding, TCP and Unix-socket endpoints, reverse-SOCKS destination policy, and OpenSSH-assigned remote ports.
- Optional profile groups with lightweight sections, move, rename, and ungroup actions that do not restart active SSH processes.
- Exact-path Remote Files browsing through saved SSH connections, including navigation, refresh, file and folder downloads, progress, cancellation, and Finder reveal.
- Safe read-only previews for supported remote images and Markdown, including GFM, common Obsidian reading syntax, syntax highlighting, footnotes, callouts, and native math.

### Changed

- Existing single local-forward records migrate to typed one-rule profiles while preserving stable profile data.
- Quick Add now imports forwarding-only SSH commands into validated typed rules without invoking a shell.
- Runtime forwarding state, retry behavior, browser actions, socket cleanup, and Remote Files connection reuse now operate on the generalized profile model.
- The menu-bar list, editor, README, GitHub Pages site, and product screenshots now reflect profiles and grouping.

### Security

- Forwarding, Remote Files, and preview inputs use bounded structured parsing and fixed executable argument arrays.
- Remote Markdown remains inert: raw HTML is not activated, remote embeds are not fetched, and unsafe links are blocked.
- Release builds retain the hardened runtime, Developer ID signing, notarization, and Gatekeeper verification workflow.

[2.0.0-beta.1]: https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.1
[1.6.0]: https://github.com/lx2026/RelayBar/releases/tag/v1.6.0
[1.5.1]: https://github.com/lx2026/RelayBar/releases/tag/v1.5.1
[1.5.0]: https://github.com/lx2026/RelayBar/releases/tag/v1.5.0
[1.4.0]: https://github.com/lx2026/RelayBar/releases/tag/v1.4.0
[1.3.0]: https://github.com/lx2026/RelayBar/releases/tag/v1.3.0
[1.3.0-beta.1]: https://github.com/lx2026/RelayBar/releases/tag/v1.3.0-beta.1
[1.2.1]: https://github.com/lx2026/RelayBar/releases/tag/v1.2.1
[1.2.0]: https://github.com/lx2026/RelayBar/releases/tag/v1.2.0
[1.2.0-beta.1]: https://github.com/lx2026/RelayBar/releases/tag/v1.2.0-beta.1
