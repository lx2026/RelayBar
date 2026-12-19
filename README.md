# RelayBar

RelayBar is a free, open-source SFTP file browser and SSH tunnel manager for macOS. Browse remote folders, preview images, video, Markdown, HTML and JSON, and upload or download files. Manage port forwarding from your Mac’s menu bar. RelayBar uses your existing SSH configuration and requires no RelayBar account.

**Start with a remote folder.** Choose **Browse Remote Files…** or **Files**, enter an SSH alias or `user@host`, then press Return. Select a file to preview it. You can browse before creating any tunnels.

[Get started with Tailscale](https://lx2026.github.io/RelayBar/get-started/) · [FAQs](https://lx2026.github.io/RelayBar/faqs/) · [Visual guide: connect, read a remote report and add a comment](https://lx2026.github.io/RelayBar/browse-remote-files-ssh/) · [Review ComfyUI outputs from a Mac](https://lx2026.github.io/RelayBar/preview-remote-images/) · [Set up SSH port forwarding](https://lx2026.github.io/RelayBar/ssh-tunnel-manager-mac/)

[Download RelayBar 2.0.1 for Mac](https://github.com/lx2026/RelayBar/releases/download/v2.0.1/RelayBar.zip) · [RelayBar blog](https://lx2026.github.io/RelayBar/blog/) · [Release notes](https://github.com/lx2026/RelayBar/releases/tag/v2.0.1) · [Changelog](CHANGELOG.md)

<a href="https://lx2026.github.io/RelayBar/browse-remote-files-ssh/">
  <img src="docs/screenshots/reader-2.0-markdown-outline-light.png" alt="Open the visual guide to reading and commenting on remote reports. RelayBar shows a Markdown checklist beside its folder tree and heading outline." width="720">
</a>

## Install RelayBar

RelayBar 2.0.1 requires macOS 14 or later on Apple silicon or Intel. The universal app is signed and notarized. For macOS 13, keep [RelayBar 1.6.0](https://github.com/lx2026/RelayBar/releases/tag/v1.6.0).

```sh
brew install --cask lx2026/tap/relaybar
```

Use **Check for Updates…** in Settings or run `brew upgrade --cask lx2026/tap/relaybar`. For a manual install, quit RelayBar, unzip the download and move the app to Applications. Quitting stops active tunnels. Restart any you still need after updating.

Homebrew cannot replace an app it does not manage. If switching from a manual installation, quit RelayBar and move the old app out of Applications first. Keep your application data. RelayBar preserves saved profiles, hosts and recent locations when upgrading from 1.6.0.

The reader now ships inside RelayBar. The separate reader from earlier betas is no longer needed. RelayBar leaves its folders, settings, comments and archives in place and does not import them.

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

The header shows active tunnels and issues. Use the gear for Settings and **+** to add a tunnel. Each saved tunnel shows its name, port mapping, host or status, and a switch. Right-click a row for actions. Group headers offer Start All or Stop All. The footer opens **Files** and **Screen**, shows **Keep Awake** when enabled and offers **Quit**. The menu bar icon dims when nothing is running and adds an exclamation mark when a tunnel fails.

<p align="center">
  <img src="docs/screenshots/relaybar-tunnels.png" alt="RelayBar's tunnel list" width="360">
</p>

## Screen

Screen opens a separate window with a searchable list of desktops. Switch to Files or another app to look something up, then click Screen again to bring back your selection and unfinished form. You can also switch windows from the Window menu. Close Screen to end an embedded desktop session and discard its unsent login.

### Mac Screen Sharing and VNC

**First time connecting?** The [illustrated setup guide](docs/guides/mac-screen-sharing.html) shows the two switches to enable on the other Mac, where to find your username and how to connect from another Mac, iPhone or iPad.

<p align="center">
  <img src="docs/guides/mac-screen-sharing.svg" alt="Your device connects over SSH to the other Mac and shows its desktop" width="480">
</p>

Save a local TCP forward bound to loopback, such as local port 5901 to the SSH host’s localhost port 5900. Click the display icon beside the tunnel or choose **Screen** in the footer. Choose **Open Screen** from the row menu for a custom port. Opening the form leaves SSH untouched. **Connect** starts the tunnel if needed. For Mac Screen Sharing, choose **Mac User**, check the destination and enter the remote Mac account and password. You can leave the separate VNC password setting off. For other VNC servers, select **VNC Password** and enter it if required. The viewer opens in view-only mode. Enable **Control** for keyboard, pointer and clipboard actions. [VNC options and limits](docs/system-specs/modules/server-viewers.md)

**Save in Keychain** starts on. After successful authentication and the first desktop image, RelayBar saves the login on this Mac. Turn off saving for a one-time login. Choose **Forget** to remove a saved login.

### Amazon DCV for EC2

Open **Screen** and choose **Add Desktop… → Amazon DCV**. Enter a DCV server hostname or an address such as `gpu.example.com:8443#studio`. Choose **Web browser** or **DCV client**, then **Open**. **Save** adds the desktop to the sidebar. Sign in through the chosen client.

For a private server, start an existing loopback TCP forward to the DCV port, choose **SSH tunnel** and select the forward. You can also use **Open in Amazon DCV…** on its rule. Verify the server certificate before signing in. The server and session must already be available. [Connection details](docs/system-specs/modules/server-viewers.md#amazon-dcv-for-ec2).

## Keep Awake

Click the **Keep Awake** cup and select a duration or **Until Stopped**. Choose **Keep System Awake** for builds or **Keep System & Display Awake** for visual tests on an unlocked Mac. **Only on AC power** pauses on battery while the timer keeps counting down. Choose **Normal** to stop. These sessions allow the Mac to sleep when you close the lid.

**Closed-Lid Mode** is a separate Mac-wide setting. Review the command and approve it as an administrator. System sleep stays disabled on battery and after quitting or restarting. Keep the Mac ventilated and plugged in. Open the lid and choose **Restore Sleep…** before putting it in a bag. **No Session** ends a timed session while leaving closed-lid mode on. Screen saver, lock and brightness settings stay unchanged.

## The reader

Choose **Browse Remote Files…** in the empty menu bar popover or **Files** below your tunnels. On first use, type `user@host` or an SSH alias and press Return to open your home folder. You can also click a suggested host or enter `host:/var/log`. RelayBar uses your Mac’s SSH settings and saves a new host after it lists the folder.

When you have saved hosts or folders, the start page lets you resume a file, choose **Connect to Host…**, browse with **Add Path…** or open a local folder. Opening RelayBar again from Finder, Spotlight or Launchpad also brings up the reader. While the reader is open, RelayBar has a Dock icon and a menu bar. When it closes, RelayBar returns to the menu bar.

- The window has two columns. The library column holds the Files/Icons switch, the search field, the folder tree and a footer with the kind filter, pinned items and Archive. The root row's menu has Open…, Parent Folder and Refresh.
- Right-click a local or remote folder and choose **Pin Folder**. It stays at the top of the start page and **Open Quickly…** (⌘O), even when you clear recent locations. Click its filled pin to unpin it.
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
| Keep Awake | On | Offers timed idle sleep prevention and administrator-controlled Closed-Lid Mode. |
| Reconnect on Wake | On | Brings a waiting retry forward after wake or network return, preserving its retry budget. |
| Website Labels | Off | Checks forwarded loopback HTTP endpoints for a short product or page label, every 30 seconds while enabled. |
| Paper Appearance | On | Draws the warm paper colours, light and dark, in the popover, Settings, the Plugins window and the reader; off uses standard macOS colours. |
| More Image Formats | On | Adds BMP, GIF, HEIC, HEIF, TIFF and WebP. JPEG and PNG are always available. |
| Prompt Search | On | Adds the text of images (their prompts and notes) to library search. |
| Comments | On | Comments on passages of Markdown, HTML, JSON and plain-text documents. |

**Settings** is one window, opened with the gear in the header or with Command-comma. It includes Launch at Login, Automatic Updates, SSH Retry Limit and Plugins, then the reader's Show remote folders and a switch and size limit for each preview format, then About with **Check for Updates…**.

## Access and document boundaries

RelayBar is intentionally not sandboxed. It uses your normal SSH config, known hosts, identity files and agent; non-interactive connections cannot ask for passwords. Imported command options that execute local commands, select arbitrary config files or write logs are rejected. RelayBar invokes no shell. macOS may ask for Local Network access for LAN hosts, and asks the first time the reader reads a folder in Documents, Desktop, Downloads, a removable volume or a network volume.

Markdown pages run no document script; they can load images and follow neighbouring document links, and clicked web and email links go to macOS. **HTML previews can run page scripts and load online resources.** HTML reaches no file actions, shell commands or clipboard writes. See [document security boundaries](docs/system-specs/shared/security-boundaries.md).

## Build and test

Use Xcode 27.3 (27C47) with Swift 6.4.4 to match release builds. [Hosted CI](docs/designs/continuous-integration.md#which-xcode-runs-the-suite) also accepts Xcode 27.2 (27B52) with Swift 6.4.2. The source builds one app for macOS 14+ on Apple silicon and Intel. Signed app bundles require a Developer ID Application certificate.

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

The iPhone and iPad app is in development. [Compare the iPhone, Duo and iPad layouts](docs/designs/media/155/mobile-build-33.html) or read the [navigation guidelines](docs/designs/mobile-navigation.md) and [mobile app design](docs/designs/relaybar-ios.md).
