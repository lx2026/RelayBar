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

## Review of items 1 to 3

A review read the change `0a408b1..907845b` from source and ran nothing. Each finding was then checked with a test on the code under review, before any fix, on branch `fix/item-116-review`. Everything ran off screen, with the reader's hidden windows and the in-process host fixture. Nothing was installed or notarized, and the build number was not raised.

### Commits

| Commit | What |
|---|---|
| `0177903` | A, B and E: a table or notebook is read with the limit of the kind it falls back to, and renders only when its bytes are within 2 MiB and the shared page accepts them |
| `376f890` | D: switching either plugin leaves any other open file alone and shows an open table or notebook again |
| `5149e72` | F: a double click on a notebook that renders offers no export |
| `a2dba5d` | G: tests that the kind's switch in Settings decides first |
| `2e19454` | The records, pictures, and C left open |
| `56cacf7` | A picture of a table the shared page refuses |
| the commit after `56cacf7` | C: options 1 and 2, this record's section on it, and the system specs |

### The fix

A, B, D, E and G come from one cause. Item 2 made a notebook and a table kinds of their own, with a 2 MiB limit, chosen from the plugin and the listed size. Now each file keeps the kind it had before item 2: a table is text and a notebook another file. That kind's format serves it, with that kind's limit. The composition asks the renderer to try the file rendered while its plugin is on and its kind is on (`mayRenderStructured`). The parser renders it only when the bytes it read are at most `StructuredPreview.limit` and `StructuredPreview` accepts them. Otherwise it gives the same text page as before item 2, with no error. The page records whether the file rendered (`DisplayedDocument.rendersStructured`), and the Rendered/Source switch is shown only then, in Source too. The plugins' nodes `preview.notebook` and `preview.table` stay in the tree for the Plugins window, and in the remote realm they wait for a session as the formats do. The mobile app is unchanged.

### Findings

- **A. A file the page refuses showed an error. Held.** Before the fix all five test files failed with the reader's error: 200,000 cells in 400 KB ("This table exceeds 100,000 cells."), the field `"5" screen` and a non-CSV file named `.csv` ("Invalid quoted table cell."), a version 3 notebook and one of 2,100 cells ("Expected a notebook with at most 2,048 cells."). Now each reads as its own text, byte for byte, with no error and no Rendered/Source switch, and a valid table renders. Test: `NotebookAndTableTests.testAFileTheRenderedPageRefusesReadsAsTextWithNoError`.
- **B. A file over 2 MiB under a smaller listed size showed an error. Held.**
  - Locally, before the fix: "File exceeds the preview limit."
  - From the host fixture: the refresh poll failed with "File missing or exceeds the preview limit.", and the renderer kept the 2 MiB limit.
  - Now the local file, and the host file that grows under a page on show (read again by `refresh()`, the poll's call), read as text with no error, and Retry reads it again. A host file listed small that had grown before it was opened also reads as text.
  - Tests: `NotebookAndTableTests.testATableThatGrewPastTheRenderedLimitReadsAsText` and `DocumentPreviewTests.testAHostTableThatGrowsPastTheRenderedLimitReadsAsText`. The host fixture gained `replace`, which changes a file's fingerprint as a write does.
- **E. Stale limit. Held.** After a host table was opened, the renderer's limit was 2 MiB, and `exceedsViewingLimit` was true for a 5 MiB host text file. Now the limit is the text limit. Test: `RemoteTransferTests.testTheViewingLimitAfterATableIsTheTextLimit`.
- **D. Switching Table Preview reloaded the text viewer. Held for Table Preview.** Before the fix, switching it replaced the text format: an open text file was loaded again (`finishedLoads` 1 → 2) and came back at the top (scroll 600 → 0). Notebook Preview never touched the text format, so that half of the finding did not apply; the test covers both plugins. Now the text format does not change, and a notebook's or table's own preview identity carries its plugin's state. An open text file keeps its load and its place. An open table goes to text and back as the file view shows it again. Test: `NotebookAndTableTests.testSwitchingEitherPluginLeavesAnOpenTextFileAlone`.
- **F. A double click on a notebook that renders offered Export Exact Copy…. Held.** `hasNoPreview` was true for every `.ipynb`. Now it is false for a notebook on show that rendered. Whether a notebook renders is known only once its bytes are read, so the double click waits until the page is drawn or has failed, at most 10 seconds. A notebook that reads as text, or one with Notebook Preview off, offers the export as before. Test: `NotebookAndTableTests.testADoubleClickOnANotebookOffersAnExportOnlyWhenItReadsAsText`. The test asks only for the decision: exporting a file of this Mac opens a real save panel, which a test must not do.
- **G. Kinds switched off in Settings. Held.** With "Text files" off a CSV still had an enabled kind ("table"), and with "Other files" off a notebook ("notebook"). Now a table renders only while "Text files" is on and a notebook only while "Other files" is on; with that kind off the file has no preview, as before. Test: `NotebookAndTableTests.testATableNeedsTextFilesAndANotebookNeedsOtherFiles`.
- **C. Comments. Held. Left open, with no code changed, as the brief says when the shared mechanism cannot reach the outcome.** Checked with a throwaway test on the code under review, not committed:
  - A comment made in text view on `alpha,1`, across two cells, recorded line 2. In the rendered table it read "Passage changed".
  - A new comment on the last `0` of a column of zeros in the rendered table recorded no line ("Line unknown"); text view gives its line.
  - With the plugin off, and in Source, the page is the file's own text as before, so existing comments are found with their lines there. That rests on the page kind being `.text` in both, which the tests check, not on a separate comment run.

  How Markdown does it: the renderer marks each block with the source lines it came from (`data-sourcepos`, with `positions`). For a passage on the page, that gives the block's lines, and `narrow` finds the passage's letters within them. A comment's recorded line is the hint that chooses between repeats. Markdown does not find, in Rendered, a quote made in Source whose text is not on the rendered page (`**bold**`, a link's address): that comment reads "Passage changed" in Rendered and is found in Source. That is the same case as an old table comment across cells. The mobile app treats a rendered table or notebook as an HTML page for comments (`CommentPageKind.html`): a line comes only from words that occur once in the file. It has always rendered these files, so no comment there regressed.

  The options:
  1. **Row and cell positions in `StructuredPreview`, shared.** Each table row and notebook cell is marked with its file lines, as Markdown blocks are, and the reader maps them through the same `.markdown(positioned:)` path. Both apps would then give a new comment on a rendered repeated value or across cells its exact line, with nothing new on screen. Old comments across cells, or in a notebook's JSON (`"print(1)\n",`), would still read "Passage changed" in Rendered and be found in Source.
  2. **Option 1, plus opening a table or notebook in Source when it has an open comment made in text view that the rendered page cannot hold.** Nothing would read "Passage changed". The person would see such a file open as text, with the switch on Source, where today's switch would read Rendered.
  3. **Option 1, plus a looser match for tables only.** A comment made in Source is found in a rendered row by its letters and digits, within its recorded lines. Old table comments would be marked across cells. A notebook's JSON escapes cannot be matched this way, so old notebook comments would still read "Passage changed".
  4. **Open tables and notebooks in Source by default, rendered on request.** No existing comment changes, but a table or notebook would no longer open rendered.

  Each of 2 to 4 changes what a person sees or how a mark is found, so the choice is the owner's.

  **Decision.** The maintainer chose options 1 and 2 on 2026-12-08, in both apps.

  **What was built.**
  - *Option 1, shared.* `StructuredPreview` marks each table cell (`th`, `td`) with the file lines its field spans, counting `\n`, `\r\n` and `\r`. In a notebook it marks each cell and output (`article`), each line of code (a `span` inside `code`), each line of output or raw text (a `span` inside `pre`), and each block of a Markdown cell, with JSON lines read from the file's bytes (`NotebookPlaces`). A notebook whose structure is in doubt (a repeated or unreadable key, counts that differ from what was decoded) carries no marks and keeps the old matching by words. The marks are attributes holding only numbers, and spans around whole lines; the page has no script and nothing in a file reaches an attribute. Both readers give the rendered page the file's own text as its positioned source, so comments go through `.markdown(positioned:)`, as on rendered Markdown. `DocumentPageText` no longer treats a notebook output (`article > pre` inside a mark) as a text page. Library search reveals Source only for Markdown, so a hit's marks never switch a table or notebook to text.
  - *Option 2, both apps.* `StructuredPreview.opensAsText` decides, from the bytes and the open comments, whether one of them is found in Source but not on the rendered page. It ports the page script's `find` to Swift and runs it on the text each view reads as. A table's rendered text is exact; a notebook's is its cells' and outputs' own text. RelayBar reads the comments while it reads the file (`DocumentComments.openingComments`) and, before drawing, shows that file in Source for this file only (`temporarySource`, as Find does). The mobile app reads them before the screen's first page (`ReaderComments.opensAsText`) and starts that file's screen on Source.
  - *What a person sees.* A table or notebook with such a comment opens as text, with the switch on Source and the comment marked; the rendered page never shows first. The next file opens in the view chosen before. Rendered chosen by hand stays Rendered, where the comment reads "Passage changed". Once resolved, the file opens rendered. A comment found rendered, resolved, or found in neither view changes nothing. Markdown, HTML and other kinds are not touched. No control, label, notice or setting was added.
  - *Wait.* Comments are read beside the file. Once the bytes are read, the reader waits at most 0.4 seconds more for them: RelayBar keeps the page before on show, as during any load, and mobile keeps its loading spinner. Without the comments by then it opens rendered. A file of this Mac with no comments file is not held at all (tested). A host file's comments are one request beside the file's own.

  **Tests**, each of which fails or does not compile on `56cacf7`:
  - `StructuredPositionTests` (AppComposition, 7): the table's marks, and its page with the marks removed equals the page before; a comment on the last `0` of a column records line 4, across two cells line 3, inside a quoted field over three lines line 6; a notebook's code lines, output lines and raw cell carry their JSON lines and each `pre`'s text is unchanged; a notebook in doubt carries no marks; `opensAsText` for a table, a repeated value and a notebook.
  - `StructuredCommentTests` (RelayBar, 8): the three table comments and a notebook code line (line 9), text output (line 14) and heading (line 3) through the reader's comment script; the same table passage made in Source records the same lines and `quote.exact`. Part 2 on this Mac: a CSV with a text-view comment on `alpha,1` opens in Source with one mark and the page kind `text`; the next file opens rendered; Rendered by hand stays Rendered through a refresh; resolved, it opens rendered; a CSV whose comments are found rendered opens rendered with them marked (found, found, and a changed one); a notebook with a comment on its JSON opens in Source; a Markdown file with no comments opens with no wait. Part 2 from the host fixture: the same CSV opens in Source. One picture test, opt-in.
  - `StructuredCommentTests` (mobile, 3): the table and notebook comments record their lines, and a table and a notebook with a text-view comment open in Source on the demo host.
  - The comment file a rendered comment writes is not byte for byte what text view writes: `lines` and `quote.exact` are the same, while `view`, the prefix and suffix (each view's own page text), `position`, `id` and the dates differ, as between Rendered and Source in Markdown.

  **Before and after.** The table and notebook pictures (light and dark, the refused table, the plugins off) were taken before and after the change and are identical pixel for pixel; existing find counts are unchanged.

  **What stays open.**
  - Inside a block of several lines (a quoted field, a Markdown paragraph) a comment records the first line whose letters hold it, as in Markdown.
  - A notebook line with `\n` escapes inside one JSON string can widen a range to the whole cell's source.
  - A notebook comment whose passage needs the Markdown marks the rendered page leaves out opens rendered and reads "Passage changed", as in a Markdown file.
  - On mobile, a file opened before the connection's comment access is ready opens rendered.
  - Nothing was installed; the behaviour in the installed apps, on a real host, is unproven.

### Tests whose assertions changed, and why

- For C, `NotebookAndTableTests` asserted six times that a rendered table or notebook's page kind is `.html`; it now asserts `.markdown(positioned:)` with the file's text, as option 1 changes. `RemainingReadersTests` (mobile) checks `<th>Template</th>` and `<pre>31` on the page with the marks removed, and that the marked header is there.
- `NotebookAndTableTests.testEachFileGoesToItsFormatWhileItsPluginIsOn` asserted the kinds `table` and `notebook`. Renamed `testEachFileKeepsItsKindAndIsTriedRenderedWhileItsPluginIsOn`, it asserts `text` and `file` and whether each file is tried rendered. That is what findings A and B change. Its other assertions are kept.
- `DocumentPreviewTests.testANotebookAndATableFromAHostRender` asserted the same two kinds. It now asserts `text`, `file` and `mayRenderStructured`; the rendering checks are unchanged.
- `PreviewPluginTests` had two assertions changed in `907845b` to expect a `table` descriptor while Table Preview is on. They are back to their form before item 2: every text extension goes to `text`, and the registry holds only the reader's six formats. The check that the extensions go to `text` with the plugin off is kept.

### Pictures

Taken with `ViewerPictureTests` (`READER_SNAPSHOT_DIR`), which now also pictures `Quoted.csv`, a table with the field `"5" screen`. Looked at:
- the refused table, light and dark: it reads as its own text, with no switch and no error;
- the valid table, dark: Rendered/Source;
- the notebook, light: Rendered/Source.

![A table the page refuses, light](assets/116-viewer/review-mac-table-refused-light.png)

![A table the page refuses, dark](assets/116-viewer/review-mac-table-refused-dark.png)

![A table, light](assets/116-viewer/review-mac-table-light.png)

![A table, dark](assets/116-viewer/review-mac-table-dark.png)

![A notebook, light](assets/116-viewer/review-mac-notebook-light.png)

![A notebook, dark](assets/116-viewer/review-mac-notebook-dark.png)

For C, taken with `StructuredCommentTests` and looked at, all four: the CSV in Source with its text-view comment on `alpha,1` marked on line 2, and a rendered table with a new comment on its last `0`, where only that cell is marked.

![A CSV in Source with its comment, light](assets/116-viewer/review-c-source-comment-light.png)

![A CSV in Source with its comment, dark](assets/116-viewer/review-c-source-comment-dark.png)

![A comment on a repeated value, light](assets/116-viewer/review-c-repeated-value-comment-light.png)

![A comment on a repeated value, dark](assets/116-viewer/review-c-repeated-value-comment-dark.png)

### Read and found clean, not run

- **Untrusted content.** `StructuredPreview` escapes every cell, cell source and output text. It emits no script and no remote reference; images are inline `data:` PNG or JPEG. The page loads under the same scheme handler and content policy as a Markdown page.
- **The 27 viewer switch sites.** The 16 on the Mac and 11 on mobile each switch over `ReaderViewer` with no `default`, as `ViewerChoiceTests` counts.
- **Plugin defaults for old preference files.** A preference document with no entry for the two plugins starts them at their default, on.
- **Find.** The rendered table and notebook answer the shared find contract as any WebKit page does.

### What stays open

- C, above: the limits listed under it.
- Everything under item 2's Unproven list still holds: a real notebook and CSV in the installed app, and from a real host.
- An incident while testing: a first version of the F test ran Export Exact Copy… on a file of this Mac. That path opens a real save panel (`NSSavePanel.runModal`), which the test's panel hooks do not cover. The test process waited in that panel for about 20 minutes until it was stopped, and the panel may have been on screen. The test now asks only for the decision.

### Checks

- `./scripts/test.sh all`, warnings as errors, passes:
  - RelayTransport: 48 tests.
  - AppComposition: 176 tests, 4 skipped as opt-in.
  - RelayBar: 871 tests, 53 skipped as opt-in.
  - The mobile app: 99 tests, and the WebKit check.
- `./scripts/test.sh parity`: 50 ledger rows, 0 to fix, 36/36 shared fixture cases.
- `git diff --check` is clean.
- No source the mobile app compiles changed, so it was not built for the iOS SDK this time.

After C (options 1 and 2):
- `./scripts/test.sh all`, warnings as errors, passes:
  - RelayTransport: 48 tests.
  - AppComposition: 183 tests, 4 skipped as opt-in.
  - RelayBar: 879 tests, 54 skipped as opt-in.
  - The mobile app: 102 tests, and the WebKit check.
- `./scripts/test.sh parity`: 50 ledger rows, 0 to fix, 36/36 shared fixture cases.
- `git diff --check` is clean.
- The mobile app builds for the iOS SDK, unsigned.

## Item 4 — `LibraryStore` in files

Branch `refactor/library-store-files`, from `39db149`, 2026-12-08. `LibraryStore.swift` (3,228 lines, one class) is divided along its own `// MARK:` sections into four extensions beside `LibraryStore+Transfers.swift` and `LibraryStore+Window.swift`. `LibraryStore` is still one class. Everything ran off screen. Nothing was installed or notarized, and the build number was not raised.

### Commits

| Commit | File | Lines | Original lines moved | Sections |
|---|---|---|---|---|
| `1d81c5c` | `LibraryStore+RowActions.swift` | 419 | 413 | A row's actions; Remote Delete with Undo |
| `af8225e` | `LibraryStore+Scans.swift` | 430 | 424 | Ending a read, and the whole-library scan behind Subfolders; Keeping the whole-library scan current |
| `0ce21f3` | `LibraryStore+Back.swift` | 231 | 227 | Back |
| `6519d84` | `LibraryStore+Search.swift` | 119 | 115 | Library search |

`LibraryStore.swift` keeps 2,049 lines: the file's public types, the class's stored properties, initialiser and deinitialiser, and the 2,000 lines above the first `// MARK:`. That part has no sections of its own to move by, so nothing else moved. The stored properties declared inside the moved sections stay at the end of the class body, in their original order and with their own comments, because an extension cannot hold them: `announce`, `PendingDeletion` with `pendingDeletion`, `deletionHidden` (`@Published`, with `didSet`), `remoteDeletionDelay`, `deletionClock`, `scanAttempts`, `wholeScanRootID`, `shownResultRevision`, `pendingScanRefresh` and `scanRefreshTask`. The comment above `shownResultRevision` describes `searchChanged()`, the function that follows it, so it moved with that function. Each new file holds its imports, `extension LibraryStore {`, the moved lines, and `}`. No `#file`, `#line`, `#function`, `@objc`, `lazy`, `override` or assertion is in the moved code, so moving it does not change any value the code reads.

### Proof that nothing changed

- **Text.** A script outside the repository maps each line of the five files back to its line number in the original file and rebuilds the original. It found no line added, lost or reordered. 115 lines differ, and each is only an access widening: `private` or `fileprivate` dropped, `public private(set)` made `public internal(set)`, or one `private(set)` dropped from an internal property. No declaration became `public`. The lines are listed below.
- **Tests.** `./scripts/test.sh all`, warnings as errors, passed before and after with the same counts per target: scripts 21; RelayTransport 48; MarkdownRendering 59 (2 skipped); DocumentReview 40; Composition 108 (2 skipped); RelayBarTests 427 (38 skipped); ReaderKitTests 485 (17 skipped); MobileCore 6; mobile swift-testing 112; WebViewCheck 11 PASS. No test file changed.
- **Pictures.** `ViewerPictureTests` and `PDFViewerTests/testPictureAPDF` (`READER_SNAPSHOT_DIR`) gave 29 pictures, and all 29 after the change are byte-identical to those taken before it. Between two runs on the start commit, the eight PDF pictures other than `full-screen-find-light` differ in bytes but not in pixels. Byte identity for them here is a coincidence of the run.
- `./scripts/test.sh parity`: 61 ledger rows, 0 to fix, 36/36 shared fixture cases.
- `swift build -c release --package-path Apps/RelayBar` builds. `git diff --check` is clean.

### Members whose access widened

All are in ReaderKit and now internal (setters `internal(set)`), so nothing outside the module can reach them; the app target imports ReaderKit without `@testable`. The 79 test files with `@testable import ReaderKit` are unchanged and compiled before the change, so none can depend on a member that was private then. No widened name shadows another: the pre-existing extensions (`+Transfers`, `+Window`, `QuickOpen.swift`, `StartPage.swift`) and the test extensions use these names only for getters that were already visible, or for local values. `LibraryStore` conforms only to `ObservableObject`, so no widened member can become a protocol witness.

- **Setters of public properties, 35, all in `LibraryStore.swift`:** `photos`, `rootFolder`, `localFolders`, `documentRevision`, `folderBaselines`, `openedTimes`, `rootURL`, `isScanningSubfolders`, `scannedFolderCount`, `subfolderScanIssue`, `libraryScan`, `originalPreview`, `isLoadingOriginal`, `rootName`, `activeRootID`, `rootUnavailable`, `selectionMissing`, `recentFolders`, `selectedFolderPath`, `filter`, `fileTypeFilter`, `folderIsSelected`, `selectionID`, `batchSelection`, `favorites`, `metadata`, `isScanning`, `isExporting`, `viewMode`, `isFocusMode`, `notice`, `operationProgress`, `operationTotal`, `operationTitle`, `deletionHidden`.
- **Private members, 80:**
  - In `LibraryStore.swift`: `tracksChanges`, `localTreeSubscription`, `originalTask`, `searchProvider`, `searchResultsCache`, `resultToken`, `openedSearchResult`, `metadataGeneration`, `visibleCache`, `metadataTask`, `noticeTask`, `localScanTask`, `localScanToken`, `localScanInbox`, `staleScanFolders`, `looseFolders`, `scanStarted`, `scanApplyTime` (its setter), `shownLocation` and its type `ShownLocation`, `backHistory`, `backLibrary`, `backTarget`, `photoIndexCache`, `remoteTask`, `scanGeneration`, `listed`, `listedCache`, `kindCountsCache`, `folderFileCountCache`, `cancelRemoteScan`, `resetRemoteSession`, `preview`, both `remoteAction` overloads, `reconcileRemoval`, `reloadAfterFileChange`, `endScanForFileChange`, `pendingDeletion`, `scanAttempts`, `wholeScanRootID`, `shownResultRevision`, `pendingScanRefresh`, `scanRefreshTask`.
  - In `LibraryStore+RowActions.swift`: `isHiddenForDeletion`, `scheduleRemoteDeletion`, `setOperationProgress`, `beginFileOperation`, `reportFailures`, `activate`.
  - In `LibraryStore+Scans.swift`: `endScan`, `scanIfNeeded`, `endLocalScan`, `scanFoldersChanged`.
  - In `LibraryStore+Back.swift`: `recordBack`, `returnToShownBefore`, `prepareSelection`, `loadMetadata`, `ensureValidSelection`, `clearSelection`, `makeUnavailable`, `loadFavorites`, `loadChangeState`, `recordListing`, `recordRemoteBaselines`, `holdOpened`, `forgetOpened`, `record`, `reloadRecents`, `metadataReaderChanged`, `scopeChanged`.
  - In `LibraryStore+Search.swift`: `searchChanged`, `currentSearchProvider`, `searchSourcesChanged`, `endSearchForNewLibrary`, `dropFromSearch`, `catalogBecameAvailable`, `favoritesBecameAvailable`, `scanningBecameAvailable`, `installLocalTree`.

Each widening is needed: the compiler asked for it, and every widened name is used in a file other than its own.

<details><summary>Every changed line (115), by its line number in the original file</summary>

| Original line | In | Before | After |
|---|---|---|---|
| 54 | `LibraryStore.swift` | `@Published public private(set) var photos` | `@Published public internal(set) var photos` |
| 55 | `LibraryStore.swift` | `@Published public private(set) var rootFolder` | `@Published public internal(set) var rootFolder` |
| 56 | `LibraryStore.swift` | `@Published public private(set) var localFolders` | `@Published public internal(set) var localFolders` |
| 57 | `LibraryStore.swift` | `@Published public private(set) var documentRevision` | `@Published public internal(set) var documentRevision` |
| 89 | `LibraryStore.swift` | `@Published public private(set) var folderBaselines` | `@Published public internal(set) var folderBaselines` |
| 90 | `LibraryStore.swift` | `@Published public private(set) var openedTimes` | `@Published public internal(set) var openedTimes` |
| 92 | `LibraryStore.swift` | `private var tracksChanges` | `var tracksChanges` |
| 114 | `LibraryStore.swift` | `private var localTreeSubscription` | `var localTreeSubscription` |
| 116 | `LibraryStore.swift` | `@Published public private(set) var rootURL` | `@Published public internal(set) var rootURL` |
| 128 | `LibraryStore.swift` | `@Published public private(set) var isScanningSubfolders` | `@Published public internal(set) var isScanningSubfolders` |
| 129 | `LibraryStore.swift` | `@Published public private(set) var scannedFolderCount` | `@Published public internal(set) var scannedFolderCount` |
| 131 | `LibraryStore.swift` | `@Published public private(set) var subfolderScanIssue` | `@Published public internal(set) var subfolderScanIssue` |
| 134 | `LibraryStore.swift` | `@Published public private(set) var libraryScan` | `@Published public internal(set) var libraryScan` |
| 165 | `LibraryStore.swift` | `@Published public private(set) var originalPreview` | `@Published public internal(set) var originalPreview` |
| 166 | `LibraryStore.swift` | `@Published public private(set) var isLoadingOriginal` | `@Published public internal(set) var isLoadingOriginal` |
| 167 | `LibraryStore.swift` | `private var originalTask` | `var originalTask` |
| 168 | `LibraryStore.swift` | `@Published public private(set) var rootName` | `@Published public internal(set) var rootName` |
| 169 | `LibraryStore.swift` | `@Published public private(set) var activeRootID` | `@Published public internal(set) var activeRootID` |
| 172 | `LibraryStore.swift` | `@Published public private(set) var rootUnavailable` | `@Published public internal(set) var rootUnavailable` |
| 173 | `LibraryStore.swift` | `@Published public private(set) var selectionMissing` | `@Published public internal(set) var selectionMissing` |
| 174 | `LibraryStore.swift` | `@Published public private(set) var recentFolders` | `@Published public internal(set) var recentFolders` |
| 175 | `LibraryStore.swift` | `@Published public private(set) var selectedFolderPath` | `@Published public internal(set) var selectedFolderPath` |
| 186 | `LibraryStore.swift` | `@Published public private(set) var filter` | `@Published public internal(set) var filter` |
| 187 | `LibraryStore.swift` | `@Published public private(set) var fileTypeFilter` | `@Published public internal(set) var fileTypeFilter` |
| 190 | `LibraryStore.swift` | `@Published public private(set) var folderIsSelected` | `@Published public internal(set) var folderIsSelected` |
| 191 | `LibraryStore.swift` | `@Published public private(set) var selectionID` | `@Published public internal(set) var selectionID` |
| 192 | `LibraryStore.swift` | `@Published public private(set) var batchSelection` | `@Published public internal(set) var batchSelection` |
| 196 | `LibraryStore.swift` | `@Published public private(set) var favorites` | `@Published public internal(set) var favorites` |
| 220 | `LibraryStore.swift` | `private var searchProvider` | `var searchProvider` |
| 223 | `LibraryStore.swift` | `private var searchResultsCache` | `var searchResultsCache` |
| 225 | `LibraryStore.swift` | `private var resultToken` | `var resultToken` |
| 226 | `LibraryStore.swift` | `@Published private var openedSearchResult` | `@Published var openedSearchResult` |
| 230 | `LibraryStore.swift` | `@Published public private(set) var metadata` | `@Published public internal(set) var metadata` |
| 231 | `LibraryStore.swift` | `@Published public private(set) var isScanning` | `@Published public internal(set) var isScanning` |
| 232 | `LibraryStore.swift` | `@Published public private(set) var isExporting` | `@Published public internal(set) var isExporting` |
| 233 | `LibraryStore.swift` | `@Published public private(set) var viewMode` | `@Published public internal(set) var viewMode` |
| 234 | `LibraryStore.swift` | `@Published public private(set) var isFocusMode` | `@Published public internal(set) var isFocusMode` |
| 235 | `LibraryStore.swift` | `@Published public private(set) var notice` | `@Published public internal(set) var notice` |
| 249 | `LibraryStore.swift` | `@Published public private(set) var operationProgress` | `@Published public internal(set) var operationProgress` |
| 250 | `LibraryStore.swift` | `@Published public private(set) var operationTotal` | `@Published public internal(set) var operationTotal` |
| 251 | `LibraryStore.swift` | `@Published public private(set) var operationTitle` | `@Published public internal(set) var operationTitle` |
| 278 | `LibraryStore.swift` | `private var metadataGeneration` | `var metadataGeneration` |
| 280 | `LibraryStore.swift` | `private var visibleCache` | `var visibleCache` |
| 281 | `LibraryStore.swift` | `private var metadataTask` | `var metadataTask` |
| 282 | `LibraryStore.swift` | `private var noticeTask` | `var noticeTask` |
| 283 | `LibraryStore.swift` | `private var localScanTask` | `var localScanTask` |
| 284 | `LibraryStore.swift` | `private var localScanToken` | `var localScanToken` |
| 285 | `LibraryStore.swift` | `private var localScanInbox` | `var localScanInbox` |
| 287 | `LibraryStore.swift` | `private var staleScanFolders` | `var staleScanFolders` |
| 289 | `LibraryStore.swift` | `private var looseFolders` | `var looseFolders` |
| 292 | `LibraryStore.swift` | `private var scanStarted` | `var scanStarted` |
| 294 | `LibraryStore.swift` | `private(set) var scanApplyTime` | `var scanApplyTime` |
| 298 | `LibraryStore.swift` | `private var shownLocation` | `var shownLocation` |
| 305 | `LibraryStore.swift` | `private var backHistory` | `var backHistory` |
| 306 | `LibraryStore.swift` | `private var backLibrary` | `var backLibrary` |
| 308 | `LibraryStore.swift` | `private var backTarget` | `var backTarget` |
| 309 | `LibraryStore.swift` | `private enum ShownLocation` | `enum ShownLocation` |
| 311 | `LibraryStore.swift` | `private var photoIndexCache` | `var photoIndexCache` |
| 314 | `LibraryStore.swift` | `private var remoteTask` | `var remoteTask` |
| 318 | `LibraryStore.swift` | `private var scanGeneration` | `var scanGeneration` |
| 554 | `LibraryStore.swift` | `private func listed` | `func listed` |
| 592 | `LibraryStore.swift` | `private var listedCache` | `var listedCache` |
| 806 | `LibraryStore.swift` | `private var kindCountsCache` | `var kindCountsCache` |
| 807 | `LibraryStore.swift` | `private var folderFileCountCache` | `var folderFileCountCache` |
| 1124 | `LibraryStore.swift` | `private func cancelRemoteScan` | `func cancelRemoteScan` |
| 1165 | `LibraryStore.swift` | `private func resetRemoteSession` | `func resetRemoteSession` |
| 1613 | `LibraryStore.swift` | `private func preview` | `func preview` |
| 1837 | `LibraryStore.swift` | `private func remoteAction` | `func remoteAction` |
| 1842 | `LibraryStore.swift` | `private func remoteAction` | `func remoteAction` |
| 1878 | `LibraryStore.swift` | `private func reconcileRemoval` | `func reconcileRemoval` |
| 1958 | `LibraryStore.swift` | `private func reloadAfterFileChange` | `func reloadAfterFileChange` |
| 1984 | `LibraryStore.swift` | `private func endScanForFileChange` | `func endScanForFileChange` |
| 2107 | `LibraryStore.swift` | `private var pendingDeletion` | `var pendingDeletion` |
| 2109 | `LibraryStore.swift` | `@Published public private(set) var deletionHidden` | `@Published public internal(set) var deletionHidden` |
| 2121 | `LibraryStore+RowActions.swift` | `private func isHiddenForDeletion` | `func isHiddenForDeletion` |
| 2131 | `LibraryStore+RowActions.swift` | `private func scheduleRemoteDeletion` | `func scheduleRemoteDeletion` |
| 2267 | `LibraryStore+RowActions.swift` | `private func setOperationProgress` | `func setOperationProgress` |
| 2268 | `LibraryStore+RowActions.swift` | `private func beginFileOperation` | `func beginFileOperation` |
| 2276 | `LibraryStore+RowActions.swift` | `private func reportFailures` | `func reportFailures` |
| 2387 | `LibraryStore+RowActions.swift` | `private func activate` | `func activate` |
| 2460 | `LibraryStore+Scans.swift` | `@discardableResult private func endScan` | `@discardableResult func endScan` |
| 2480 | `LibraryStore.swift` | `private var scanAttempts` | `var scanAttempts` |
| 2482 | `LibraryStore.swift` | `private var wholeScanRootID` | `var wholeScanRootID` |
| 2495 | `LibraryStore+Scans.swift` | `private func scanIfNeeded` | `func scanIfNeeded` |
| 2702 | `LibraryStore+Scans.swift` | `private func endLocalScan` | `func endLocalScan` |
| 2834 | `LibraryStore+Back.swift` | `private func recordBack` | `func recordBack` |
| 2847 | `LibraryStore+Back.swift` | `private func returnToShownBefore` | `func returnToShownBefore` |
| 2883 | `LibraryStore+Back.swift` | `private func prepareSelection` | `func prepareSelection` |
| 2890 | `LibraryStore+Back.swift` | `private func loadMetadata` | `func loadMetadata` |
| 2901 | `LibraryStore+Back.swift` | `private func ensureValidSelection` | `func ensureValidSelection` |
| 2914 | `LibraryStore+Back.swift` | `private func clearSelection` | `func clearSelection` |
| 2922 | `LibraryStore+Back.swift` | `private func makeUnavailable` | `func makeUnavailable` |
| 2959 | `LibraryStore+Back.swift` | `private func loadFavorites` | `func loadFavorites` |
| 2964 | `LibraryStore+Back.swift` | `private func loadChangeState` | `func loadChangeState` |
| 2979 | `LibraryStore+Back.swift` | `private func recordListing` | `func recordListing` |
| 2988 | `LibraryStore+Back.swift` | `private func recordRemoteBaselines` | `func recordRemoteBaselines` |
| 3001 | `LibraryStore+Back.swift` | `private func holdOpened` | `func holdOpened` |
| 3016 | `LibraryStore+Back.swift` | `private func forgetOpened` | `func forgetOpened` |
| 3022 | `LibraryStore+Back.swift` | `private func record` | `func record` |
| 3023 | `LibraryStore+Back.swift` | `private func reloadRecents` | `func reloadRecents` |
| 3028 | `LibraryStore+Back.swift` | `private func metadataReaderChanged` | `func metadataReaderChanged` |
| 3037 | `LibraryStore+Back.swift` | `private func scopeChanged` | `func scopeChanged` |
| 3045 | `LibraryStore.swift` | `private var shownResultRevision` | `var shownResultRevision` |
| 3046 | `LibraryStore+Search.swift` | `private func searchChanged` | `func searchChanged` |
| 3055 | `LibraryStore+Search.swift` | `private func currentSearchProvider` | `func currentSearchProvider` |
| 3091 | `LibraryStore+Search.swift` | `private func searchSourcesChanged` | `func searchSourcesChanged` |
| 3099 | `LibraryStore+Search.swift` | `private func endSearchForNewLibrary` | `func endSearchForNewLibrary` |
| 3108 | `LibraryStore+Search.swift` | `private func dropFromSearch` | `func dropFromSearch` |
| 3114 | `LibraryStore+Search.swift` | `private func catalogBecameAvailable` | `func catalogBecameAvailable` |
| 3118 | `LibraryStore+Search.swift` | `private func favoritesBecameAvailable` | `func favoritesBecameAvailable` |
| 3123 | `LibraryStore+Search.swift` | `private func scanningBecameAvailable` | `func scanningBecameAvailable` |
| 3140 | `LibraryStore+Search.swift` | `private func installLocalTree` | `func installLocalTree` |
| 3162 | `LibraryStore+Scans.swift` | `private func scanFoldersChanged` | `func scanFoldersChanged` |
| 3179 | `LibraryStore.swift` | `private var pendingScanRefresh` | `var pendingScanRefresh` |
| 3180 | `LibraryStore.swift` | `private var scanRefreshTask` | `var scanRefreshTask` |

</details>
