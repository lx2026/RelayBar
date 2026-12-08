# Task 116 verification — One viewer choice per file, and notebooks and tables on the Mac

Branch `feat/viewer-choice`, from `f985495`, 2026-12-08. Work items 1, 2, 3 and 5 of [Task 116](../task-specs/116-one-viewer-choice-and-notebooks-and-tables-on-the-mac.md); item 4 (`LibraryStore` in files) is left for after Task 118, as the task says. Everything ran off screen on a Mac: Swift package tests in hidden windows, RelayBar's reader pictured with `cacheDisplay` and `WKWebView.takeSnapshot`, the mobile `ScreenGallery` for iPhone and iPad, and the mobile app built for the iOS SDK without signing. No device or simulator was used, no real host was opened (the host cases use the in-process document fixture), and nothing was installed, notarized or published. The installed app's interface check was not run.

## Commits

| Commit | What |
|---|---|
| `855275f` | Picture tools: the reader's window showing one file of each kind, light and dark; a text file and an iPad HTML page in the mobile gallery |
| `bc89f48` | Item 1, video first: a shared `ReaderViewer` value, the formats that map to it, and every site that asked whether a file is a video for its viewer switching over it |
| `aab8692` | Item 1, the rest: the Mac's document test and the mobile image and HTML flags give way to the viewer value; a test per app holds every site to an exhaustive switch |
| `7960d64` | Item 2: `StructuredPreview` in the shared package; Notebook Preview and Table Preview in RelayBar's catalog from one definition |
| `46d0527` | Item 3: the find contract |

## What the task's reading got wrong

The task's Evidence was read from source at `38a5b01` with nothing run. Against `f985495`:

- **"`isDocument`, 22 uses; about 22 sites in 11 files."** The property had 17 uses in 7 files besides its definition. The other 5 matches were a local `isDocument` in `DocumentRenderer`'s scheme handler, which asks whether a requested path is the page itself and has nothing to do with the viewer; it is unchanged. The count also missed most of the decision: 35 further lines asked `isImage` or `isVideo`. All of it now reads one value at 16 switch sites.
- **"Three flags, 15 conditions in `ReaderScreen`, about 25 sites in 7 files."** The flags were used on 21 lines in 4 files, 12 of them in `ReaderScreen`. `isHTML` is not a viewer: it picks HTML or Markdown inside the page viewer, so it stays, computed from the document's format. There are 11 switch sites.
- **"The find controllers are 130 and 80 lines with about 40 alike."** What the two share is the WebKit half: calling the find script, reading its reply, marking and clearing library hits. That is now one 79-line file, `ViewerFind.swift`. The rest only looks alike. Each controller words its own count (the Mac groups digits, so "1,234 of 5,000"; mobile does not), and each guards stale replies its own way. Merging those would change what a person sees or reads, so they stay apart. Item 3 therefore adds lines rather than removing them: the controllers stay at 132 and 80 lines.
- **"Off, the file reads as text as today."** This is true for a table. Before this task the Mac read a notebook as an unknown file that it tries as text, and with the plugin off it still does. Both look the same: the file's JSON in a monospaced box.

## Item 1 — one viewer value

**Change.** `ReaderViewer` (`page`, `image`, `video`) in `PreviewSupport`. On the Mac, `PhotoFormat.viewer` maps each format, and `isVideo` and `isImage` are now `viewer == …`; they are kept for the folder filter, which asks which files to list, not how to show them. On mobile, a `ReadDocument` keeps its `format` and reads `viewer` from it. Every site that chose a viewer switches over the value with no `default`:

- **Mac, 16 sites.** Kind description, the composition's kind, image metadata, the remote cache key, the viewing limit, Info, searchable document, refresh, the contact sheet, the rail title, the top row's progress, comments button and history items, where the file is placed, and the media stage.
- **Mobile, 11 sites.** The companion read, the plugin prompt, the gallery, and the reader screen's caption, actions, comments, Find menu, find key, content, change of document and preparation.

**Tests.** `ViewerChoiceTests` in each app maps every format to its viewer. It also scans the app's sources with `ViewerSwitches` (CompositionFixtures) and fails on a `default` in a switch over `.viewer`, a missing case, or a count of sites other than 16 on the Mac and 11 on mobile. It also fails if `format.isDocument` (Mac) or a stored `.isVideo` or `.isImage` (mobile) comes back.

**Pictures.** The reader's window, 1000 × 618 points, showing Markdown, HTML, text, image, video, a notebook and a table, light and dark. Each set was taken before the task, after the video commit, after item 1, after item 2 and after item 3. Compared pixel by pixel, all 14 pictures of the first five kinds are identical at every step. The video picture is black in every run, because the player's layer is not drawn off screen, so it proves only the frame around the player. Looked at: Markdown light, video dark and the top rows of the notebook and table.

For mobile, all 202 gallery captures, iPhone 390 × 844 and iPad 1376 × 1032, light and dark, were taken before the task and after each item. "Text" (iPhone and iPad) and "PadHTML" (iPad HTML page) were added for this task; for the before set they were drawn from the new gallery with the reader's changes undone. The only differences are values that change from run to run: Last read times, generated keys in Settings, host identities in Plugin detail and Certificate approval, times on iPad Start, and counts on Home. "Text" differs by at most one colour level in anti-aliasing, between separate runs. Between two runs after the change, 193 of 202 are identical, and the other nine are the run-to-run screens just named. Looked at: PadHTML light, Text dark, and side by side before and after of Text, Home, Certificate approval, Destination approval, Home at the largest type, Settings, Plugin detail and iPad Start.

![Markdown in RelayBar, light, identical before and after](assets/116-viewer/mac-markdown-light.png)

![A text file on iPhone, dark](assets/116-viewer/mobile-Text-dark.png)

![An HTML page on iPad, light](assets/116-viewer/mobile-PadHTML-light.png)

**Unproven.**

- The held picture and cross-fade between two kinds of file: the code that holds them is unchanged and switches over the value, and `MotionFrameTests` pass, but no frame strip was taken for this task.
- Video playback.
- Anything on a device.

## Item 2 — notebooks and tables in RelayBar

**Change.**

- **The shared page.** `StructuredPreview` moved unchanged from MobileCore to DocumentReview; it is now public. Its HTML is byte for byte what it was.
- **The plugins.** `PreviewPlugins.notebook` and `PreviewPlugins.table` in PreviewSupport hold the plugins' id, title, summary, icon and default. The mobile catalog now reads them, and RelayBar's catalog adds them, mounted in the reader at `reader/preview.notebook` and `reader/preview.table` and in the remote realm. Both are on by default.
- **How a file opens.** With the plugin on and the file at most 2 MiB, RelayBar's composition gives the file the IPYNB, CSV or TSV kind. The document view lays the shared page on the reader's paper palette. The top row shows the existing Rendered/Source switch, and comments and find treat the page as they do a rendered HTML page, finding a passage by its words.
- **Off or over the limit.** With the plugin off, or over 2 MiB, the kind is the one the file had before: a table is text and a notebook is a file read as text.
- **Saved preferences.** A preference document written before this build has no entry for the two plugins, so they start at their default, on. Nothing is renamed or migrated.

**Tests.**

- `NotebookAndTableTests` (RelayBar), the kind of each file:
  - a notebook, a CSV and a TSV with their plugins on;
  - a CSV over 2 MiB, which is text;
  - each file with its plugin off: a table is text and a notebook is a file.
- `NotebookAndTableTests`, the rendered pages:
  - the table's cells, with a quoted comma kept in its cell, and the notebook's heading;
  - Source and back;
  - the plugin off showing the file's text.
- `NotebookAndTableTests`, find: 4 matches, and stepping reads "2 of 4".
- `NotebookAndTableTests`, comments: a comment on a table cell is saved and found again.
- `DocumentPreviewTests.testANotebookAndATableFromAHostRender`: a `.tsv` and an `.ipynb` render from the fixture host.
- `PluginTests`:
  - a catalog of eight plugins with one stored choice each, and the shared title, summary and icon;
  - the features in both realms;
  - an old preference document loads with both plugins on.

**Pictures.** After item 2 and after item 3, only the notebook and table pictures differ from before, and they now show the rendered page. With each plugin off, the notebook and table pictures are pixel-identical to those taken before the task (4 of 4). Looked at: notebook light and dark, table light and dark, the notebook with its plugin off, and the Plugins window beside the open reader. In the Plugins window, the Notebook Preview and Table Preview rows have the book and table icons and the mobile summaries, and the map shows `preview.notebook` and `preview.table`.

![A notebook, light](assets/116-viewer/mac-notebook-light.png)

![A notebook, dark](assets/116-viewer/mac-notebook-dark.png)

![A table, light](assets/116-viewer/mac-table-light.png)

![A table, dark](assets/116-viewer/mac-table-dark.png)

![A notebook with Notebook Preview off, as before the task](assets/116-viewer/mac-notebook-off-light.png)

![A table with Table Preview off, as before the task](assets/116-viewer/mac-table-off-dark.png)

![The Plugins window with the two new rows](assets/116-viewer/mac-plugins-light.png)

**Differences from mobile, kept on purpose.**

- **Over 2 MiB.** RelayBar reads a table over 2 MiB as text, as it did before; mobile shows its preview limit error. Making the Mac refuse a file it used to show would be a regression.
- **Palette.** RelayBar lays the page on its paper palette, so it matches the column around it in light and dark. The mobile page has no palette, and mobile was left unchanged.
- **Notebook with the plugin off.** RelayBar reads the notebook as text. On mobile it has no preview.

These are in the [UX parity](../system-specs/shared/ux-parity.md) row for notebooks and tables.

**Unproven.**

- A real notebook and a real CSV in the installed app, and from a real host.
- The archive and delete buttons are dimmed for both files in the pictures, before and after this task alike; that was not looked into.

## Item 3 — the find contract

**Change.** `FindableViewer` in DocumentReview defines the contract every viewer's find answers:

- `find(query, literal)` and `step(direction)`, each answered as one of:
  - a count and position (a `FindTally`, at most 5,000);
  - `uncounted`, for a page the script cannot search;
  - `none`;
- marking library hits and clearing them.

`WebPageFind` is the WebKit half both apps share; it reads the find script's reply in one place. The Mac's `DocumentFind` keeps its library marks and, for an `uncounted` page, WebKit's native find as before. The mobile `ReaderFind` drives the page through the same contract. Each keeps its own status wording (see above).

**Tests.**

- `ViewerFindTests` (AppComposition): replies are read one way, with a reply over 5,000, a position past the count, or a malformed reply each giving `none`. A live WebKit page answers a query with 3 matches, steps forward and back with wrapping, and marks a library word.
- The existing find tests, unchanged:
  - RelayBar's find and search filter, 34 tests;
  - the mobile suite, 93 tests.

**Pictures.** All 18 of the Mac pictures after item 3 are identical to those after item 2. 193 of the 202 mobile captures are identical to those after item 2, and the nine that differ are the run-to-run screens. The four document-find captures each for iPhone and iPad (`ReaderFind`, `PadReaderFind`) are identical to those taken before the task. Looked at: iPhone find, light, which reads "1 of 4".

![Find on iPhone after item 3, identical to before](assets/116-viewer/mobile-ReaderFind-light.png)

**Unproven.** Find with real keys in the installed app. The Mac's native-find fallback on an uncounted page was not exercised for this task; its code path is unchanged apart from reading the reply through `WebPageFind`.

## What Task 118 must add

Adding `pdf` to `ReaderViewer`, the compiler asks for a case at:

- 16 switch sites on the Mac;
- 11 switch sites on mobile;
- the two format-to-viewer maps, `PhotoFormat.viewer` and the mobile `ReadDocument.Format.viewer`;
- the mobile `Format` descriptor switch, where its limit is chosen.

That is 30 places. `ViewerChoiceTests` will need its counts raised only if PDF adds a site. A PDF viewer answers find by adopting `FindableViewer`, with no change to either find bar.

## Checks

- `./scripts/test.sh all`, warnings as errors, passes:
  - RelayTransport: 48 tests.
  - AppComposition: 176 tests, 4 skipped as opt-in.
  - RelayBar: 850 tests, 53 skipped as opt-in.
  - The mobile app: 99 tests.
- The first full run had 3 failures in RelayBar's `PreviewPluginTests`. Two composition tests still expected CSV and TSV to open in the text reader, and the registry to hold no notebook or table entry. Both are now true only with Table Preview off, so the tests now expect the table kind while it is on and check that each table extension goes back to text when it is turned off.
- `./scripts/test.sh parity`: 50 ledger rows, 0 to fix, 36/36 shared fixture cases.
- `git diff --check` is clean.
- The mobile app builds for the iOS SDK without signing: `xcodebuild … -sdk iphoneos CODE_SIGNING_ALLOWED=NO build` gives BUILD SUCCEEDED.
