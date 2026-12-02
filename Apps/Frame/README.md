# Frame

Frame is a native macOS folder viewer for images, video, Markdown, HTML and text. Open an existing folder, browse its tree or thumbnails, and inspect files beside their metadata. Nothing is imported. General files stay visible even when they have no preview.

- **Stable 1.6.0:** there is no stable Frame release, and stable RelayBar 1.6.0 does not include the Frame integration.
- Frame 2.0.0 Beta 5 (build 26) runs on macOS 14 or later on Apple silicon. [Download Beta 5](https://github.com/lx2026/RelayBar/releases/tag/frame-v2.0.0-beta.5)
- Frame 2.0.0 Beta 3 (build 23) runs on macOS 14 or later and is the final release for Intel Macs. Subsequent releases require Apple silicon. [Download Beta 3](https://github.com/lx2026/RelayBar/releases/tag/frame-v2.0.0-beta.3)

Local folders work independently. For remote folders in Frame Beta 5, use [RelayBar Beta 5](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.5). For remote folders in Beta 3, use RelayBar 2.0.0 Beta 3. Development builds can pair with RelayBar from the same source revision. [RelayBar Beta 3](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.3)

Both apps use bridge v7, and older bridge versions are rejected. Frame updates manually. Hand acceptance in the running app and against live SSH hosts is not finished. See the [paired-app README](../../README.md) and the [reader layout verification](../../docs/verification/068-frame-reader-layout.md).

## Review a folder

- The window has two columns. The library column holds the Files/Icons switch, the search field, the folder tree and a footer with the kind filter, favourites only and Archive. The root row's menu has Open…, Parent Folder and Refresh.
- Open… combines local and remote locations. Remote folders expand on demand; Subfolders scans progressively.
- Files mode shows one file with its name, kind, Previous/Next, Favorite, Archive, Move to Trash (Delete in a remote folder) and More. Images and video sit beside a details rail: generation prompt and negative text, capture or video values, sidecar files and file details.
- Icons mode shows the folder as thumbnails, with kind chips, Subfolders, Select and a size slider.
- Images and same-name companion files form one item. A sidecar such as `image.png.json` shows as a `{ }` chip and in the details rail; **Show Sidecar Files** lists sidecars again. Favorites, Archive/Restore and exact-copy export work on the group.
- F or the heart favorites the current image and advances. Select mode keeps checked action targets while you preview other files.
- A dot marks files changed since they were last opened in Frame. Only file times are compared, never the Mac's clock, and the first listing of a folder sets its baseline, so nothing is marked then.
- Local deletion uses macOS Trash with Undo. Remote Delete is immediate and permanent, without confirmation or Undo; Archive/Restore is a separate action.
- Drag the divider to size the library column between 200 and 420 points. The column width and thumbnail size are remembered.
- The field above the tree searches the whole library (Command-Shift-F): every file by name and path, and Markdown and plain-text files by their content. Prompt Search, on by default, adds the text of images (their prompts and notes). Paper Appearance, also on by default, draws Frame's warm paper colours; off, Frame uses standard macOS colours. Manage plugins in **Frame → Plugins…**, which also shows a map of the running features.

Development builds search linked libraries on the SSH host, including folders you haven’t opened. An older RelayBar limits the search to names in folders Frame has listed.

## Read documents

Markdown shares RelayBar's renderer: highlighted code with Copy, typeset math, frontmatter properties, callouts, footnotes and aligned tables in Frame's palette. Markdown HTML is shown literally, Mermaid stays source, and documents above 2 MiB skip enrichment. Frame can load Markdown images and follow neighbouring document links.

Markdown and HTML have a Rendered/Source switch; Source shows the file's own text, monospaced and wrapped. Beside rendered Markdown, **On this page** lists the second- and third-level headings, marks the section being read and scrolls to a heading you choose. It is hidden with fewer than two headings, when the column is too narrow, and after Hide Details.

Use **⌘F** to find text in the open document. **⇧F** also opens find in Markdown, Source, text and JSON when the tree or document has focus. **⌘G** and **⇧⌘G** move between matches. **⇧⌘F** searches across documents.

Select a passage and choose **Comment** or press **⌥⌘M**. The comments button opens existing notes and replies. Frame saves comments beside the document in `.frame/comments/<filename>.json` and hides that folder in the browser. On a compatible linked host, comments are saved in the same place over SSH. These search and comment features are available in development builds.

HTML previews run page scripts and may load online resources. An HTML page fills the reader column as a white card. The viewer exposes no file-action, shell or clipboard bridge to HTML. Documents are limited to 10 MiB. [Document and bridge boundaries](../../docs/system-specs/shared/security-boundaries.md).

Frame is sandboxed. Local access comes from user-selected folders. Remote access goes through RelayBar's authenticated local bridge; RelayBar owns SSH configuration and credentials, and asks once before Frame may reach remote folders. Remote folders need Python 3 on the server; image previews and metadata also need Pillow, and video posters ffmpeg and ffprobe. Nothing is installed on the server automatically. Preview caches are temporary and cleared when the session ends. Frame does not add to or change RelayBar's recent-folder history.

## Answering comments with an agent

For `notes/report.md`, open `notes/.frame/comments/report.md.json`. Point tools that skip hidden folders directly at the document’s sibling `.frame/comments` directory. Version 1 records the document path and hash. Each comment has an ID, status, body, quote with surrounding context, view and creation time. It can also have source lines, an edit time and replies. Copy All includes the file path and IDs.

Three lines for a project’s AGENTS.md:

```text
Read review notes in the document’s sibling .frame/comments/<filename>.json.
Answer by comment ID: append a reply with author, created (ISO 8601) and body, or set status to resolved.
Preserve every other field and reread the file before saving concurrent edits.
```

## Build and test

Build and test on an Apple silicon Mac with macOS 14+, a Swift 6.2+ toolchain and the macOS SDK. From this directory:

```sh
swift build --product Frame
swift test -Xswiftc -warnings-as-errors
make app
open .build/app/Frame.app
```

`make app` creates an arm64 Release bundle, includes the highlighter and math-font resources, and signs with the sandbox entitlements in `AppBundle/Frame.entitlements`. A Developer ID Application certificate is required; override `SIGNING_IDENTITY` when needed. `./Scripts/build-app.sh debug` packages an arm64 Debug build.

From the repository root, `./scripts/package-release.sh frame` creates `.build/Frame.zip`. After explicit distribution approval, `./scripts/notarize-release.sh frame` handles submission, stapling and final archive verification. See the [release guide](../../docs/system-specs/operations/build-and-release.md) for the required environment and paired rollout order. Frame has no automatic updater or Homebrew cask.

The [system specs](../../docs/system-specs/modules/frame-viewer.md) describe current behavior. Earlier Frame design and verification records remain under [docs](docs/README.md).
