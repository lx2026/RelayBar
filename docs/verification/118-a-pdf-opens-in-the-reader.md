# Task 118 verification — A PDF opens in the reader

Branch `feat/pdf-viewer`, from `56cacf7`, 2026-12-08. Everything ran off screen on a Mac: Swift package tests in hidden windows, RelayBar's reader pictured in a hidden window, the mobile `ScreenGallery` for iPhone and iPad, and the mobile app built for the iOS SDK without signing. No device or simulator was used, no real host was opened (the host cases use the in-process document fixture and a fake host), and nothing was installed, notarized or published. The installed app's interface check was not run. Every PDF was made in the tests with Core Graphics.

## Commits

| Commit | What |
|---|---|
| `1b768de` | Item 1: the shared reader of PDFs, a `pdf` viewer value and a 100 MiB limit |
| `8226ce7` | RelayBar: the PDF viewer, find, outline, kind, fetching, locked or damaged, search text and first-page tiles, links |
| `6749638` | Mobile: the PDF in the reader on iPhone and iPad, its gallery pictures and tests; RelayBar's held picture of a PDF; picture test |
| this commit | This record, the pictures, system specs and rows |

## Work items

**1. One reader of PDFs.** `PDFReading` in DocumentReview, on PDFKit, the same on both platforms: opens from a URL or bytes and throws `PDFReadingFailure.locked` or `.damaged` (a locked file, or one with no pages); page count; outline (at most 2,000 entries, six levels); find with count, wrapping step, current match and marks (at most 5,000, ignoring case and accents); a page's text; the first page as an image; static search text and first page for a file on disk, both nil when locked. `neutralize` keeps a GoTo action, a URL action and named page moves, turns a link to another file into a plain URL link, removes every other action and makes form widgets read-only. `PDFFind` is its `FindableViewer`. `ReaderViewer.pdf`, `PreviewFileTypes.pdf`, `PreviewLimits.pdf` (100 MiB); `commentDocuments` still leaves PDF out. Tests: `PDFReadingTests` (8: pages, text and outline; no outline; find count in reading order and steps; the find contract's tally; locked named, damaged not; the first page as a picture; search text bounded; links kept and other actions removed) and `PreviewPolicyTests`.

**2. A `pdf` viewer in each app.** RelayBar: `PDFReader` over `PDFView`, a single continuous vertical column that scales to fit, no toolbar or thumbnails, the reader's paper around the pages (`HousePalette.paper`, following the appearance and Paper Appearance), pinch zoom. The page viewer has no zoom keys and no place that shows a page's position, so the PDF has neither. Every viewer switch handles `.pdf` (16 sites on the Mac, 11 on mobile, held by `ViewerChoiceTests`). Mobile: `PDFPane` over `PDFView` on iOS, the same column on the reader's paper with pinch zoom; "Page N of M" at the head of "On this page", where a Markdown file shows its minutes left. Task 119: on the Mac the viewer before is held as a picture until the PDF is read; leaving a PDF, its visible pages are drawn into that picture, since `cacheDisplay` leaves PDFKit's tiled pages out. On mobile the PDF says it is shown when it appears. With motion off nothing animates (the held picture is only taken when `Motion.fade` gives a fade). Tests: `PDFViewerTests.testALocalPDFOpensWithItsPagesAndOutline`, mobile `aHostsPDFOpensFindsAndOpensOfflineAndOneOverTheLimitIsNotRead`.

**3. Find and outline.** Neither find bar's code changed. The Mac's `DocumentFind` takes another viewer with `show(viewer:)`; mobile's `ReaderFind` takes one with `attach(viewer:)`. The Mac outline uses "On this page" with the rail's rows (`OutlineRail` now takes rows, active and choose; the Markdown rail is unchanged) and indents an entry below the top level as a third-level heading; mobile indents by level as its rail does. Tests: `testTheFindBarStepsThroughAPDFsMatches` (status "1 of 5", "2 of 5", wrap to "5 of 5"), mobile find stepping and outline `go`.

**4. Fetching.** RelayBar: a `pdf` descriptor in the preview registry, limit 100 MiB; a host's PDF goes through `session.resolve` (the broker's download of originals and its disk cache), a local one through the folder's access. Over the limit: "Can’t display this PDF" with "This file exceeds the PDF preview limit.", Export Exact Copy… for a host's file and Open in Default App. Mobile: `Format.pdf` with the 100 MiB limit, read whole into the document cache; over it, "File exceeds the reading limit.". Tests: `testAHostPDFOf11MiBOpensAndOneOver100MiBIsRefusedUnread`, `testAPDFOverItsLimitIsRefusedBeforeItIsRead`, mobile over-limit (never read) and offline `savedDocument`.

**5. Locked or damaged.** RelayBar: the workspace message with Open in Default App, and Retry for a host's file. Mobile: the message in place of the pages; Share file and Save to Files stay in the menu. Tests: `testALockedOrDamagedPDFSaysWhy`, mobile locked and damaged.

**6. Kind and actions.** The "PDF" chip and `doc.richtext` glyph on the Mac; "PDF" in Settings switches the kind, and off a PDF shows "No text preview." with the Comments button as before (`testAPDFIsAFormatOfItsOwnAndStaysAmongTheOtherFiles`). Mobile mounts PDF built in, as video, and shows the glyph in rows and tiles (it has no kind chips). Comments and the Source switch are not offered for a PDF in either app. Export Exact Copy…, Open in Default App, Trash/Delete, pin, archive and details on the Mac go through the code every file takes and were not changed. On mobile, Share file and Save to Files write the cached bytes, as for a page; pin and Delete are the folder's and were not changed. None of these was exercised in a running app (see Unproven).

**7. Search text and first page on this Mac.** `DocumentTextSource` reads a local PDF of at most 100 MiB with `PDFReading.searchText`, up to 2 MiB of text, off the main thread through the existing sources and cache; a host's PDF matches by name. A local PDF's tile is its first page; a host's shows the glyph. Test: `testSearchReadsAPDFsTextOnThisMacAndItsFirstPageMakesItsTile`.

**8. Records.** Row 8.7 of `reader-behaviours.md` (Chosen, Unproven); a PDFs table of seven rows in `ux-parity.md`; `reader.md`, `mobile-app.md` and `security-boundaries.md`.

**Links.** Both apps take a clicked link as a link in a host's page: an HTTP, HTTPS or email link opens at once in the system's app, without asking, and any other is refused with the reader's notice (`testAPDFsLinksGoNoFurtherThanAHostPagesLinks`, mobile `aLinkInAPDFIsTakenAsALinkInAHostsPage`).

**Preferences.** A preference document in the shape the build before writes loads unchanged, with PDF on (`testAPreferenceDocumentFromTheBuildBeforeLoadsWithPDFOn`).

**Interface check.** `--check-interface` writes a two-page `chart.pdf` into its library and has a row, "a PDF shows its pages and find counts in it". It was not run. `InterfaceCheckTests` checks the library holds the PDF with two matches.

## Checks

- `./scripts/test.sh all` passes with warnings as errors: RelayTransport 48 tests; AppComposition 184 (MarkdownRendering 59, DocumentReview 24, Composition 101); RelayBar 881 (RelayBarTests 422, ReaderKitTests 459); mobile 102 (6 XCTest, 96 Swift Testing) and WebViewCheck. Skipped tests are the opt-in picture, live-host and performance tests.
- `./scripts/test.sh parity`: 57 ledger rows, 0 to fix.
- The mobile app builds for the iOS SDK without signing (`xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO`).
- `git diff --check` is clean.

## Pictures

Under [assets/118-pdf](assets/118-pdf), reduced to 900 points wide. RelayBar (window, light and dark): `relaybar-pages-outline-*`, `relaybar-find-*`, `relaybar-locked-*`, `relaybar-over-limit-*`, and `relaybar-full-screen-find-light`. iPhone and iPad, light and dark: `iphone-pdf-*`, `iphone-pdffind-*`, `iphone-pdfoutline-*`, `iphone-pdflocked-*`, `iphone-pdftoolarge-*`, and the same five with `ipad-`.

Looked at: `relaybar-find-dark`, `relaybar-find-light`, `relaybar-locked-light`, `relaybar-locked-dark`, `relaybar-over-limit-light`, `relaybar-pages-outline-dark`, `relaybar-full-screen-find-light`, `iphone-pdffind-light`, `iphone-pdffind-dark`, `iphone-pdfoutline-light`, `iphone-pdflocked-light`, `ipad-pdffind-dark`, `ipad-pdftoolarge-light`.

How they were made, and what they cannot show:

- RelayBar's window is drawn with `cacheDisplay`, which leaves out PDFKit's tiled pages. The test draws the visible part of the pages over the same place as PDFKit prints it (`dataWithPDF`). The print path leaves out find marks, so the RelayBar find pictures show the count, the outline's active row and the page with the match, but not its mark; the test checks instead that the view holds both matches marked and the current one selected. Behind a message the pages are hidden and not drawn.
- The full-screen picture is the viewer laid out as for full screen, in a hidden window that never entered full screen.
- The mobile pictures come from the gallery on the Mac, which draws the PDF's pages as pictures with the find's marks over them in place of PDFKit's iOS view.
- On iPad the sidebar button overlaps the first letters of the over-limit message. This is the reader's existing error presentation, the same for any file over the limit, and was not changed.

## No regression

Before (`56cacf7`) and after, with the picture tools of `efa1961`: RelayBar's `ViewerPictureTests.testPictureEachViewer` (`markdown`, `image`, `video`, light and dark) and the mobile gallery (`Document`, `Image`, `VideoDownload`, `PadReader`, `PadImage`, `PadVideoDownload`, light and dark). All 18 pairs are identical pixel for pixel. Looked at: RelayBar `markdown-light` and mobile `PadVideoDownload-dark`.

## New strings

- "This PDF is protected by a password." (both apps)
- "Can’t display this PDF" (RelayBar's message title)
- "PDF" (the kind chip, the Settings row and the format's title)
- "Page N of M" (mobile, the head of "On this page")
- "a PDF shows its pages and find counts in it" (an interface-check row; not shown in the app)

Reused: "The file may be damaged or unavailable.", "PDF file" (the kind's description, from the existing pattern), "This file exceeds the PDF preview limit." (the registry's existing pattern), "File exceeds the reading limit.", "On this page", "Open in Default App", "Export Exact Copy…", "Retry", "Find in Document", "Share file".

## Not as written

- **"Page N of M" on the Mac.** RelayBar shows no page position for any file (the top row's "N of M" is the file's place in the folder), so the PDF shows none.
- **"Page N of M" on mobile** is in the "On this page" header, the one place a page's position shows; a PDF with no outline therefore shows no page number.
- **Keyboard zoom on the Mac.** The page viewer has no zoom keys, so the PDF has pinch zoom only.
- **The "PDF" chip on mobile.** The mobile app has no kind chips; it shows the glyph.

## Unproven

- Nothing was observed in the installed app or on a device: no real click, key, pinch, scroll, menu or full-screen transition. Export Exact Copy…, Open in Default App, Trash/Delete, pin, archive and details for a PDF on the Mac, and Share file, Save to Files, pin and Delete on mobile, were not exercised.
- Task 119's swap from Markdown to a PDF to a video: no frame-by-frame test with motion on. The PDF reports ready once it is read, before PDFKit has drawn its first tiles, so a short blank page is possible and unproven either way.
- The iOS `PDFView` wrapper (paper colour, page tracking, marks, link delegate) was built for the iOS SDK but never run; the gallery draws a Mac rendition.
- A host's PDF through the real broker and a live host.
- The interface-check row was added and not run.
