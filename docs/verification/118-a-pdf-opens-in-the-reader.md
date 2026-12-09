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
- "Page N of M" (mobile, the head of "On this page"; since the review, also the capsule over the pages in both apps)
- "a PDF shows its pages and find counts in it" (an interface-check row; not shown in the app)

Reused: "The file may be damaged or unavailable.", "PDF file" (the kind's description, from the existing pattern), "This file exceeds the PDF preview limit." (the registry's existing pattern), "File exceeds the reading limit.", "On this page", "Open in Default App", "Export Exact Copy…", "Retry", "Find in Document", "Share file".

## Not as written

- **"Page N of M" on the Mac.** RelayBar shows no page position for any file (the top row's "N of M" is the file's place in the folder), so the PDF shows none. Superseded: see item 13 of the review after the build.
- **"Page N of M" on mobile** is in the "On this page" header, the one place a page's position shows; a PDF with no outline therefore shows no page number. Superseded: the capsule shows it for every PDF of more than one page.
- **Keyboard zoom on the Mac.** The page viewer has no zoom keys, so the PDF has pinch zoom only.
- **The "PDF" chip on mobile.** The mobile app has no kind chips; it shows the glyph.

## Unproven

- Nothing was observed in the installed app or on a device: no real click, key, pinch, scroll, menu or full-screen transition. Export Exact Copy…, Open in Default App, Trash/Delete, pin, archive and details for a PDF on the Mac, and Share file, Save to Files, pin and Delete on mobile, were not exercised.
- Task 119's swap from Markdown to a PDF to a video: no frame-by-frame test with motion on. The PDF reports ready once it is read, before PDFKit has drawn its first tiles, so a short blank page is possible and unproven either way. Superseded: see item 7 of the review after the build.
- The iOS `PDFView` wrapper (paper colour, page tracking, marks, link delegate) was built for the iOS SDK but never run; the gallery draws a Mac rendition.
- A host's PDF through the real broker and a live host.
- The interface-check row was added and not run.

## Review after the build

Branch `fix/item-118-review`, from `a508ca2`, 2026-12-08, one commit per item. The same rules as above: everything ran off screen on this Mac, no device, simulator, real host, panel, URL or other app was opened, nothing was installed, notarized or published, and the installed app's interface check was not run. Where a test could show a finding, it was written first and seen to fail on the code before the fix.

| Commit | Item |
|---|---|
| `01e0edf` | 1. Read again only when the file changes |
| `3b84e63` | 2. PDF replacing PDF is held, find lets go, then the spinner |
| `1152138` | 3. Details with the outline |
| `342b31e` | 4. Find off the main thread |
| `b673dbe` | 5. Reads cancelled and bounded; first pages as thumbnails |
| `3303385` | 6. The held picture is of what was on screen |
| `f52dff9` | 7. Ready once the page on show is drawn |
| `72924bd`, `09d99d5` | 8. Mobile opens off the main thread; find lets go after a failure |
| `80b6b8b`, `cf89c41` | 9. Mobile offline cache rule, and the clean-up of its temporary files |
| `871a939` | 10. File search and PDF text |
| `e447971` | 11. Zoom per document |
| `b0fe1f9`, `f7fdde4` | 12. Margins and the top of page 1 |
| `283073d`, `890a872`, `5d793bc` | 13. The page-number capsule |
| `08380a8` | 14. iPad message inset |
| `729c954` | 15. Link wording; iOS long press |
| `adcc44b` | 16. Real-bytes action tests, and the two defects they found |
| this commit | This section, the retaken pictures and the system specs |

**1. Reload on any change.** Held on the Mac: the viewer's task was keyed on more than the file, so a change elsewhere in the folder or Refresh read the PDF again and lost its place. It is now keyed on the file's id, modification date and size (`PhotoItem.fileStamp`) and the Kind setting; a changed file keeps its page, zoom (`PDFPlace`) and find's match. On mobile the reading was half right: an unchanged file was already not read again, but a changed one lost its page; it now keeps page, zoom and match. Tests: `testAnOpenPDFIsReadAgainOnlyWhenItChangesAndKeepsItsPlace`, mobile `aPDFReadAgainAfterItChangesKeepsItsPlace`.

**2. PDF → host PDF leaves the old one live.** Held on the Mac: the old document stayed live under the new file's name. It is now let go at once and held as a picture that takes no clicks or keys, find detaches (`DocumentFind.detach`, whose viewer answers nothing), and after Task 119's wait the spinner shows with `FetchProgressLine`, as the page viewer does. Not so on mobile: the reader already held the screen before through `HeldSwap`, non-interactive, as for a page, so nothing changed there. Test: `testAPDFReplacingAPDFFromASlowHostIsHeldAsAPictureThenTheSpinner` (a loopback document fixture with a 900 ms fetch delay).

**3. Details.** Held: a PDF had lost the details column it showed before it had a viewer. With an outline and room, "On this page" now has the details under it, as a Markdown file's rail has where it is and when it changed; otherwise the details stand alone as before. Hide Details hides both. Test: `testAPDFShowsItsDetailsAndItsOutlineWithThem` checks the rail decision (`PDFReader.rail`) and the details' Type and File size; SwiftUI exposes no accessibility tree to a test here, so the layout itself rests on the pictures.

**4. Find can hang.** Held: find read every page's text on the main thread; a 400-page PDF blocked the main actor for 0.66 s. `PDFTextIndex`, an actor with its own copy of the document, now reads each page's text once and searches off the main thread, checking for cancellation per page and stopping at the 5,000 limit; selections are built on the main actor with a yield every 250. The next keystroke or leaving the file cancels the search, and a superseded query never answers. The longest main-actor gap is now 3.2 ms. Test: `testFindOnALongPDFLeavesTheMainThreadFreeAndAnswersOnlyTheLatestQuery`.

**5. Reads not cancelled or bounded.** Held. A local PDF is now read in 1 MiB pieces in a detached task, cancelled between pieces when the file is left, refused once the bytes read pass the limit (a file that grew after listing no longer opens), and refused with "File is changing. Retry shortly." when its size or date changes during the read, as other local kinds are. First pages go through `ImageRepository`: the image thumbnails' cache key (path, date, size, pixels), their four decode slots, off the main thread, and redone when the file changes. Tests: `testALocalPDFIsReadByItsRealBytesAndLeavingStopsTheRead` (a 6 MiB file; cancellation is shown on the read itself in a cancelled task, since a local read finishes in milliseconds), `testAPDFsFirstPageIsKeptAsAnImagesIsAndRedoneWhenTheFileChanges`.

**6. Held picture.** Held for one case left after item 2: the same file failing on reload drew the pages hidden behind its message into the picture. The view now knows whether its pages are on show, and the picture leaves them out when they are not. Test: `testTheHeldPictureOfAPDFIsOfWhatWasOnScreen`.

**7. Ready too early.** Held in both apps. A `PDFDocumentDelegate` makes every page a `ReportingPage` whose drawing notes it; a PDF says it is ready once the page on show has drawn, or after Motion's spinner wait (0.3 s) at most. Observed: PDFKit draws tiles off the main thread about 30 ms after the document is set, even in a hidden window. Tests: `testAViewerKnowsWhenThePageOnShowIsDrawn`, and the swap test asserts the page on show was drawn before ready. On iOS the same wait runs in `PDFPane`; it was built, not run.

**8. Mobile.** Both held: opening and cleaning a 800-page PDF blocked the main actor for 72 ms, and find stayed attached to the PDF before after a failed load. Opening now runs detached (6.5 ms longest gap) and a failure detaches find. Test: `aPDFOpensOffTheMainThreadAndFindLetsGoAfterAFailure`.

**9. Mobile cache. The choice:** there was no rule for large files beyond the 256 MiB budget (an image may already take up to 100 MiB of it), so a PDF over 64 MiB is kept out of the offline cache. It still opens while connected, from a temporary file mapped and then removed from the folder at once, so its space returns when the reader lets go of it, which is sooner than "on leaving" and needs no clean-up path. Offline it does not open, and the reader shows "Waiting for the host…", as for any file not saved; `mobile-app.md` says so. Writing this record found a defect in the first commit: the start-up clean-up of leftover temporary files looked in a folder inside the cache, not the sibling folder they are written to; `cf89c41` fixes it. Tests: the 64 MiB + 1 byte PDF in `aHostsPDFOpensFindsAndOpensOfflineAndOneOverTheLimitIsNotRead`, `aTemporaryFileLeftBehindIsClearedWhenTheCacheOpens`.

**10. File search.** Held: PDF text was read through the shared document source whether or not PDF was on. A source of its own, `search.pdf`, mounted at the root only while PDF is on in Settings, now reads it: the file checked against its listing, off the main thread, cancellable, at most 2,000 pages and 2 MiB of characters, nothing read of a locked or damaged file, each page in its own autorelease pool and the document let go after each file. With PDF off, text read before is not used. Tests: `testFileSearchReadsAPDFsTextOnlyWhilePDFIsOn`, `testSearchTextIsBounded`.

**11. Zoom.** Held: zooming one PDF turned PDFKit's own fitting off for the view, and the next PDF opened at that zoom (2.58 where 1.29 fitted). `PDFFit`, shared by both apps, fits each new document to its width, fits again on a change of width unless the person zoomed this document, and keeps zoom between a quarter of the fit and eight times actual size; PDFKit's own limits (0.1 to 20, and 100 once it scales itself) are replaced. A changed file read again keeps a zoom the person set and is fitted again otherwise. Tests: `testEachPDFOpensFittedToTheWidthAndIsFittedAgainUntilZoomed`, `PDFFitTests`.

**12. Margins and the top of page 1.** Held: the sides were PDFKit's 5 points, and a newly opened PDF had the top of page 1 81 points above the view. RelayBar now keeps 20 points at the sides and between pages and 16 above the first page at the fitted scale, in both appearances; PDFKit keeps margins in the page's units, so they grow and shrink with the person's zoom as the pages do. Retaking the pictures found that in the app's window a later fit of the column's width, which zooms around the middle, scrolled the top away again (page 1 at −2 points); `f7fdde4` keeps a column at its top at its top. Tests, numeric, page frames against view bounds after layout: `testAPDFsPagesHaveTheReadersMarginsAndOpenAtTheTopOfTheFirstPage` (800 × 600 and 1240 × 900, view sized before and after the document, light and dark) and `testAPDFOpenedInTheReaderShowsTheTopOfItsFirstPage` (the reader's window at 1400 × 760 and 1000 × 700). Mobile keeps PDFKit's own narrow paper, as the item is the Mac's; it opens at the top of the column too.

**13. The page-number capsule.** Built in both apps from one `PageCapsule` and `PageCapsuleView`. Its colours are the secondary text on the card colour with the hairline, the mobile reader's "Saved copy" note: the brief allowed material or panel colour, and a solid colour also draws in the off-screen pictures. On mobile its font is the footnote style, which follows Dynamic Type; mobile keeps "Page N of M" in the outline header too. This replaces "Not as written" above: RelayBar now shows a page's position for a PDF. Tests: `PageCapsuleTests` with a hand-moved clock (page 3, gone after the wait, a later change restarting it, single page, a file read again, closing), `testThePageOnShowIsNamedOverThePagesWhenItChanges` (a scroll to page 3 in RelayBar's view, a single page) and mobile `thePageOnShowIsNamedOverThePagesWhenItChanges`. Reduce Motion and motion off follow `Motion.fade`, which `MotionTests` covers; no frame of the fade was pictured.

**14. iPad message.** Held: "File exceeds the reading limit." sat under the sidebar button. A reader's message on iPad is now inset by the reader bar's own leading inset; the iPhone pictures are byte for byte the same before and after. Looked at: `ipad-pdftoolarge-light`.

**15. Links.** The wording was wrong in `PDFReading`'s doc comments, the RelayBar link policy's comment and this record: HTTP, HTTPS and email open at once, without asking; `security-boundaries.md` now says so. On iOS PDFView: the system's PDFKit (the iOS build shipped for Mac apps, read from the shared cache, not run) has a gesture named `_PDFKitGestureNameAnnotationLongPress` with `handleLongPressOnAnnotation:state:location:`, a long press on annotations, links among them, that is not the delegate's click. What it shows on a link was not observed: no iOS runtime is mounted here and none was run. `PDFPane` switches off any recognizer whose name contains `AnnotationLongPress`. Unproven: that the name matches at run time, and what the press did.

**16. Real bytes.** A one-page PDF assembled byte by byte in the test, with link annotations for URI, GoToR to a relative file, Launch, JavaScript and SubmitForm, and a JavaScript OpenAction, parsed from bytes and from a file. Observed on this Mac: the URI is a `PDFActionURL`; the GoToR a `PDFActionRemoteGoTo` with no file URL from bytes, and opened from a file, a file URL beside it; the Launch a `PDFActionURL` with no URL; JavaScript and SubmitForm plain `PDFAction`s of those types; the OpenAction not exposed at all, as PDFKit has no API for it and runs none. The test found two defects: reading a relative GoToR's `url`, which Swift declares never nil, stopped the process (either app, for a hostile PDF), and the Launch survived as a URL action. Both are fixed: the GoToR's URL is read as optional and the action removed without one; only a URI action with an address is kept. From a file, the GoToR becomes a file link the link rule refuses. Test: `testEveryActionAHostilePDFCarriesIsExposedAsObservedAndNoneIsLeftToRun`.

**Found clean by the review, read and not run** (each from the review's reading; this branch did not re-run them):
- The Mac host fetch: its identity checks, its limit on the real bytes and its cache key were found sound.
- Disk writes and temporary files: a host's PDF was found written only where the specs say.
- The other kinds' limits were found unchanged.
- Type filters were found to treat a PDF as its kind.
- Kind chips were found to show PDF and leave the other kinds as they were.
- Sort was found to place a PDF as any file.
- Companions were found to attach to a PDF by the same owner-name rule.
- Archive was found to take a PDF through the code every file takes.
- Trash was found to take a PDF through the code every file takes.
- Pin was found to take a PDF through the code every file takes.
- Old preferences were found to load with PDF on.

**Pictures retaken** after items 12 and 13 (`relaybar-*`, `iphone-*`, `ipad-*` under [assets/118-pdf](assets/118-pdf)). Looked at: `relaybar-pages-outline-light`, `relaybar-pages-outline-dark`, `relaybar-find-light` ("Page 2 of 3" after a find step), `iphone-pdf-light` ("Page 1 of 3"), `ipad-pdffind-dark`, `ipad-pdftoolarge-light`. RelayBar's pictures lay PDFKit's pages over the window's own drawing, as before; the capsule is then copied back from that drawing in its own shape. The iPad find picture was taken after the capsule had faded. The mobile pictures still come from the gallery's Mac rendition.

**No regression.** Before (`a508ca2`, built in a temporary worktree) and after: RelayBar's `testPictureEachViewer` (20 pictures: Markdown, image, video and the other kinds, light and dark) and the mobile gallery's `Document`, `Image`, `VideoDownload`, `PadReader`, `PadImage`, `PadVideoDownload`, light and dark (12). All 32 pairs are identical pixel for pixel. Looked at: RelayBar `markdown-light`, mobile `PadVideoDownload-dark`. The gallery of `a508ca2` had to run from a folder outside the scratch area, as it counts path components from its resource bundle's URL and `/tmp` is a link.

**Checks.** `./scripts/test.sh all` passes with warnings as errors: the scripts' own 21; RelayTransport 48; AppComposition 200 (MarkdownRendering 59, DocumentReview 36, Composition 105); RelayBar 900 (RelayBarTests 422, ReaderKitTests 478); mobile 109 (6 XCTest, 103 Swift Testing) and WebViewCheck. Skipped tests are the opt-in picture, live-host and performance tests. The first full run failed once: the mobile test of item 8 timed the longest gap on the main actor, which other tests running in parallel lengthened to 100–140 ms (3 ms alone, and the package passed run serially). It now checks that the main actor ran other work while the PDF opened, which depends on no timing (`09d99d5`). `./scripts/test.sh parity`: 60 ledger rows, 0 to fix. The mobile app builds for the iOS SDK without signing. `git diff --check` is clean.

**Still open or unproven.**
- Nothing was observed in the installed app or on a device; no real click, key, pinch, scroll or VoiceOver reading.
- iOS: the fit, the top of the column, the capsule over `PDFView`, the drawn-page wait and the long press switched off were built for the iOS SDK and never run.
- The capsule's fade with motion on and under Reduce Motion was not pictured frame by frame.
- Cancellation of a local read is shown between 1 MiB pieces in a cancelled task, not by leaving a file in the window mid-read.
- A host's PDF through the real broker and a live host.
