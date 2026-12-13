# RelayBar

RelayBar keeps SSH forwarding profiles in your Mac's menu bar and reads the files in a folder, on this Mac or on your server: images, video, Markdown, HTML, JSON and text, with nothing imported. It is one native macOS app; it runs the system's `/usr/bin/ssh` and `/usr/bin/sftp` directly.

[Download stable RelayBar v1.6.0](https://github.com/lx2026/RelayBar/releases/download/v1.6.0/RelayBar.zip) · [RelayBar 2.0.0 Beta 9](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.9) · [Changelog](CHANGELOG.md)

## Availability

| | Stable 1.6.0 | 2.0.0 beta |
| --- | --- | --- |
| RelayBar | **1.6.0, build 11**, notarized for macOS 13+. In-app updates and Homebrew. | [**2.0.0 Beta 9, build 63**](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.9), notarized for macOS 14+ on Apple silicon and Intel. Manual download. |

Since Beta 7, the reader has been included in RelayBar. The separate reader’s folders and settings stay in place. See the release notes for earlier betas if you still use the separate reader.

## Install stable RelayBar

```sh
brew install --cask lx2026/tap/relaybar
```

Homebrew installs 1.6.0. The cask and RelayBar's update feed stay on 1.6.0 during the beta. Update with `brew upgrade --cask lx2026/tap/relaybar`, or use RelayBar's **Check for Updates…**. Automatic checks are optional; downloads and installation require user action.

If RelayBar was installed manually, quit it and remove the existing `/Applications/RelayBar.app` before the first Homebrew installation. Homebrew does not overwrite an app it does not manage. Keep application data to retain your profiles and recent locations.

## Try the 2.0.0 beta

Download `RelayBar.zip` from [RelayBar 2.0.0 Beta 9](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.9). It is Developer ID signed, notarized and stapled. Quit RelayBar first (quitting stops its tunnels), then move it to Applications. RelayBar 2.0.0 keeps 1.6.0's saved profiles, hosts and recent locations, and imports its retry limit and update-check choice once. The beta is not offered by RelayBar's update feed or Homebrew, so a newer beta is downloaded by hand from its release.

## Tunnels

- Import repeated or mixed `-L`, `-D` and `-R` rules from forwarding-only SSH commands.
- Combine TCP, Unix sockets, local/reverse SOCKS and automatic remote ports over one connection per profile.
- Group profiles; start, stop, retry and open supported local endpoints from the menu bar.
- Set an SSH retry limit from 0–100. Unexpected disconnects retry with exponential backoff; 0 disables retries.

For example, Quick Add accepts `ssh -N -D 9999 -p 1234 user@server`. To resolve a SOCKS destination on the SSH-server side:

```sh
curl --socks5-hostname 127.0.0.1:9999 https://example.com
```

RelayBar forwards TCP; it does not provide UDP or DNS service or change macOS proxy settings. Reverse SOCKS makes connections from the Mac's network position. Remote non-loopback listeners also depend on the SSH server's `GatewayPorts` policy.

The popover header shows the number of active tunnels and any issues. Each row shows a status mark distinguished by shape and colour, the profile name, the port mapping with the host or status, and a switch. Hover or focus a row for Open in Browser and the row menu. Right-click opens the same menu. Group headers show Start All or Stop All, and the footer holds **Remote Files…**, **VNC**, **Keep Awake** and **Quit**. In the menu bar the route mark dims when nothing is running and adds an exclamation mark when a tunnel has failed.

<p align="center">
  <img src="docs/screenshots/relaybar-tunnels.png" alt="RelayBar's tunnel list" width="360">
</p>

## VNC and Keep Awake

Start a local TCP forward to the VNC server with a loopback listener. Click **VNC**, choose the forward if more than one is running and enter the VNC password if required. The viewer opens in view-only mode. Enable **Control** for keyboard, pointer and clipboard actions. [VNC options and limits](docs/system-specs/modules/server-viewers.md)

Click the **Keep Awake** cup and select a duration or **Until Stopped**. Choose **Keep System Awake** for builds or **Keep System & Display Awake** for visual tests on an unlocked Mac. **Only on AC power** pauses on battery while the timer keeps counting down. Choose **Normal** to stop. Screen saver, lock and brightness settings stay unchanged.

## The reader

**Remote Files…** in the popover, or opening RelayBar again from Finder, Spotlight or Launchpad, opens the reader on its start page: resume a recently read file across local and remote folders, open an exact path on a saved host with Add Path…, or open a folder on this Mac. While the reader is open RelayBar has a Dock icon and a menu bar; when it closes RelayBar is back in the menu bar only.

- The window has two columns. The library column holds the Files/Icons switch, the search field, the folder tree and a footer with the kind filter, pinned items and Archive. The root row's menu has Open…, Parent Folder and Refresh.
- Files mode shows one file with its name, kind, Previous/Next, Pin, Archive, Move to Trash (Delete in a remote folder) and More. Images and video sit beside a details rail: generation prompt and negative text, capture or video values, sidecar files and file details.
- Icons mode shows the folder as thumbnails, with kind chips, Subfolders, Select and a size slider.
- Images and same-name companion files form one item. A sidecar such as `image.png.json` shows as a `{ }` chip and in the details rail; **Show Sidecar Files** lists sidecars again. Pin, Archive/Restore and exact-copy export work on the group.
- A dot marks files changed since they were last opened. Only file times are compared, never the Mac's clock, and the first listing of a folder sets its baseline, so nothing is marked then.
- Local deletion uses macOS Trash with Undo. Deleting remote files waits five seconds with Undo before anything is sent.
- For a remote folder the reader offers **Upload…** and **Download Folder…**, and **Export Exact Copy…** of a remote file has no size limit; transfers show bytes with Cancel and Retry.
- The field above the tree searches the whole library (⇧⌘F): every file by name and path, and Markdown and plain-text files by their content; on a host the search runs there, including folders you have not opened. **⌘O** opens Quick Open for recent files and folders.

On a host without Python 3 the reader lists, opens, uploads, downloads and deletes over SFTP, with file icons in place of thumbnails, and says once that search covers loaded folder names and that comments and archive are unavailable. Thumbnails, image details and video posters on a host need Python 3, Pillow, and ffmpeg and ffprobe; nothing is installed on the server automatically.

### Reading documents

Markdown uses one shared renderer: highlighted code with Copy, typeset math, frontmatter properties, callouts, footnotes and aligned tables, on warm paper. Markdown HTML is shown literally, Mermaid stays source, and documents above 2 MiB skip enrichment. Markdown and HTML have a Rendered/Source switch; beside rendered Markdown, **On this page** lists the second- and third-level headings and scrolls to the one you choose. JSON up to 2 MiB is pretty-printed with colour.

Use **⌘F** to find text in the open document; **⌘G** and **⇧⌘G** move between matches.

Select a passage and choose **Comment** or press **⌥⌘M**. Comments are saved beside the document in `.relaybar/comments/<filename>.json`, on this Mac or over SSH on the host, and that folder is hidden in the reader. For `notes/report.md`, open `notes/.relaybar/comments/report.md.json`. Version 1 records the document path and hash; each comment has an ID, status, body, quote with surrounding context, view and creation time, and can have source lines, an edit time and replies. Copy All includes the file path and IDs. Three lines for a project's AGENTS.md:

```text
Read review notes in the document's sibling .relaybar/comments/<filename>.json.
Answer by comment ID: append a reply with author, created (ISO 8601) and body, or set status to resolved.
Preserve every other field and reread the file before saving concurrent edits.
```

### Plugins

**Settings › Plugins**, or **RelayBar › Plugins…** while the reader is open, shows each plugin's status and reason, a map of the running features and what they depend on, and what else would unload with a plugin. These are built-in features, not downloadable third-party code.

| Plugin | Default | What it does |
| --- | --- | --- |
| Keep Awake | On | Starts in Normal. Prevents idle sleep only during a session. |
| Reconnect on Wake | On | Brings a waiting retry forward after wake or network return, preserving its retry budget. |
| Website Labels | Off | Checks forwarded loopback HTTP endpoints for a short product or page label, every 30 seconds while enabled. |
| Paper Appearance | On | Draws the warm paper colours, light and dark, in the popover, Settings, the Plugins window and the reader; off uses standard macOS colours. |
| More Image Formats | On | Adds BMP, GIF, HEIC, HEIF, TIFF and WebP. JPEG and PNG are always available. |
| Prompt Search | On | Adds the text of images (their prompts and notes) to library search. |
| Comments | On | Comments on passages of Markdown, HTML, JSON and plain-text documents. |

**Settings** is one window, opened with the gear or Command-comma: Launch at Login, Automatic Updates, SSH Retry Limit and Plugins, then the reader's Show remote folders and a switch and size limit for each preview format, then About with **Check for Updates…**.

## Access and document boundaries

RelayBar is intentionally not sandboxed. It uses your normal SSH config, known hosts, identity files and agent; non-interactive connections cannot ask for passwords. Imported command options that execute local commands, select arbitrary config files or write logs are rejected. RelayBar invokes no shell. macOS may ask for Local Network access for LAN hosts, and asks the first time the reader reads a folder in Documents, Desktop, Downloads, a removable volume or a network volume.

Markdown pages run no document script; they can load images and follow neighbouring document links, and clicked web and email links go to macOS. **HTML previews can run page scripts and load online resources.** HTML reaches no file actions, shell commands or clipboard writes. See [document security boundaries](docs/system-specs/shared/security-boundaries.md).

## Build and test

Use full Xcode with Swift 6.2 or newer and the macOS SDK. The source builds one app for macOS 14+ on Apple silicon and Intel. Signed app bundles require a Developer ID Application certificate.

From the repository root:

```sh
./scripts/test.sh                 # shared packages, the reader's libraries, RelayBar and mobile
./scripts/build-app.sh release    # .build/RelayBar.app
./scripts/package-release.sh      # .build/RelayBar.zip
```

For development without a signing identity, run `swift build --package-path Apps/RelayBar` or build RelayBar's Xcode target with `CODE_SIGNING_ALLOWED=NO`. These do not replace the signed app-bundle workflow.

After explicit distribution approval, `scripts/notarize-release.sh` notarizes RelayBar's archive. Set `NOTARY_PROFILE` to your Keychain profile and `RELAYBAR_PUBLICATION_APPROVED=yes` for that invocation. The script requires an Accepted result, staples, rebuilds the ZIP and verifies a clean extraction. The maintainer's existing profile is `AC_NOTARY`; no credentials belong in the repository. See the [release guide](docs/system-specs/operations/build-and-release.md).

## Source layout

- `Apps/RelayBar`: one Swift package and the Xcode project: the app, SSH/SFTP operations, the remote-file broker and the reader's window, and the reader's libraries `ReaderKit` (folders, media, documents, search and comments) and `ReaderViews`, each target with its own compiler settings.
- `Packages/AppComposition`: composition kernel, plugin UI, the remote-file protocol, preview contracts, grouping, Markdown rendering and the shared palette.
- `Apps/RelayBarMobile` and `Packages/RelayTransport`: the iPhone and iPad app and its SSH transport.
- `scripts/`: tests, builds and distribution tools. `docs/`: static website, specifications and verification.

RelayBar's Sparkle feed and Homebrew cask are its own. Start with the [system specs](docs/system-specs/README.md) and [adding a feature](docs/system-specs/shared/adding-a-feature.md). Dependency versions are pinned; required notices and font licenses ship in the app bundle. Design and verification records of the reader from when it was a separate app are under [history/reader/docs](history/reader/docs/README.md), outside the published `docs/` folder.

## iPhone and iPad

An iPhone and iPad app is in development in this repository. It has not yet been released. [Mobile app design](docs/designs/relaybar-ios.md)
