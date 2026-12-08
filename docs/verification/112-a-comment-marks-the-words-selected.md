# Task 112 verification — A comment marks the words selected

Branch `fix/comment-marks`, 2026-12-08. Everything below was run off screen on the owner's Mac: no visible or key window, no app activation, no pointer or key events. Nothing was installed; the installed app was not started. The acceptance lines that need the installed app and pointer events are still open (see the last section).

## Accuracy: before and after

`CommentAccuracyTests` (`READER_COMMENT_ACCURACY=1 READER_COMMENT_ACCURACY_REPORT=<file> swift test --package-path Apps/Reader --filter CommentAccuracyTests`). 20 documents and views, the same seeded selections before and after; each selection is reported by the reader's own script, saved through the comments file, found again and compared by text position. "Before" ran on the branch's base commit; "after" on the finished branch, twice, with the same counts both times.

| Pass | Before: exact of usable | After: exact of usable |
| --- | ---: | ---: |
| First load | 9,334 of 11,057 (84.4%) | 11,057 of 11,057 (100%) |
| After a reload | 9,334 of 11,057 | 11,057 of 11,057 |
| After switching Rendered and Source and back | 8,468 of 9,966 | 9,966 of 9,966 |

Selections over 2,000 characters (447) and specs that left nothing selected (1,186) are outside the shares, as before; no real selection went unreported.

First load, by kind of miss:

| Miss | Before | After | Cause fixed |
| --- | ---: | ---: | --- |
| Marked on another occurrence: past the 500th occurrence | 977 | 0 | every occurrence is considered, and the recorded position is tried first |
| Marked on another occurrence: identical surroundings | 52 | 0 | the recorded position, and the order among twins with the same text around them, decide; never the first occurrence |
| Mark shorter or longer than the selection (U+3000, U+2009) | 114 | 0 | quotes are read with the page text's own six kinds of white space; other spaces are text both ways |
| Not found: the same white-space difference | 578 | 0 | as above |
| Not found: selection ending inside half an emoji | 2 | 0 | a passage, and the text recorded around it, never ends inside half a character |

First load, by document (exact of usable):

| Document and view | Before | After |
| --- | ---: | ---: |
| indented.md rendered | 231 of 388 | 388 of 388 |
| indented.md source | 207 of 519 | 519 of 519 |
| long.md rendered | 484 of 973 | 973 of 973 |
| long.md source | 153 of 641 | 641 of 641 |
| notes.txt as shown | 307 of 532 | 532 of 532 |
| repeats.md rendered | 572 of 592 | 592 of 592 |
| repeats.md source | 577 of 609 | 609 of 609 |
| chinese.md, code.md, data.json, maths.md, page.html, prose.md, table.md (13 views) | all exact | all exact |

Edits to the file on disk (46 cases each; item 3 of the spec):

| Edit | Before | After |
| --- | --- | --- |
| Text added before the passage | original 44, another place 2 | original 46 |
| The same phrase added earlier | original 44, another place 2 | original 46 |
| The passage reworded | "Passage changed" 21, another occurrence marked 25 | "Passage changed" 46 |
| The passage removed | "Passage changed" 21, another occurrence marked 25 | "Passage changed" 46 |

With its switch on the test now asserts 0 misses in every document, view and pass, that every real selection is reported, and each edit case as stated. A first run of the finished check still marked another occurrence in 6 edit cases (a one-character context at the document's end counted as agreeing; a removed passage whose twins kept the same surroundings); the rule was tightened as described in the reader spec, and the counts above are from after that.

The measuring harness had its own fault, found while running it: after an edit it reloaded with `retry()`, which loads a changed file twice; the measuring script could be installed on the first page and lost with it, and the retried attempt then measured the edited file, so counts drifted between runs (11,057, 11,060, 11,065). An edited file is now reloaded once through `refresh()`, and a retried attempt restores the original file first.

## Tests

Always on, in the ordinary test run:

- `CommentAccuracyTests.testEachKindOfFormerMissIsMarkedWhereItWasSelected`: a word past its 500th occurrence, places with identical surroundings, U+3000 and thin spaces inside and at the edge of a passage, a selection ending inside an emoji, in Rendered and Source, and the four edits in both views. Run against the base commit's script it fails on each of these kinds.
- `CommentsPageTests.testTheEditorMarksItsPassageKeepsItsTextAndSaveClearsTheSelection`: the draft's passage carries the mark in place of the selection; a press on the page puts the editor away and keeps its text; another passage starts empty; returning to the first brings its text back; the field grows by two lines for four lines of text and stops at eight; Cancel drops the text and selects the passage again; Save clears the selection, records the position, shows the chosen tint, and the mark settles after 1.2 s.
- `CommentPlacementTests`: the button and the editor in the margin beside the first line, pushed out by a passage wider than the column, below the passage without a margin, above the line before with no room below, never over the passage or the line above; the scroll bar is not margin; the field's height from two lines to eight.
- `CommentsFileTests.testAPositionIsWrittenAfterTheViewAndASpoiledOneIsIgnored`, `DocumentReviewFixtureTests.testAPositionIsReadAndKeptAndAFileWithoutOneReadsAsBefore` (in both the reader's and the mobile app's tests), `ReaderRemoteHelperTests.testTheHelperKeepsACommentsPosition`.

Results on the finished branch: see "Runs" below.

## Files from older and newer builds

- A file written by the new code adds one field per comment, `position`, after `view`. The comments code of commit `9bea67d` (RelayBar 2.0.0 (41)) is byte-identical to the base of this branch and keeps every field it does not know. Its `CommentsFile.swift` and `CommentsJSON.swift`, compiled on their own with a small program, read the shared fixture `DocumentReviewFixture.positioned` (1 comment, quote, prefix, suffix, lines 3–3, view `rendered`), applied an edit and an add, and wrote the file back with `position` unchanged. No other form was needed.
- The mobile app reads the same fixture through the shared package and keeps the position across an edit (`MobileCoreTests.DocumentReviewFixtureTests`). The host helper stores and returns it byte for byte (`ReaderRemoteHelperTests`).
- Older files without `position` read as before (the existing comments tests, unchanged, and the fixture tests). Their passages are found by the same rule without the position: the text around them must still agree on one side in the view they were made in, and a tie that neither order nor line settles reads "Passage changed" where the earlier build chose the first occurrence.

## The mark's contrast

Measured from WebKit's own picture of the page at the wide window, on the paper appearance's page colour, with the WCAG formula (`CommentFlowSnapshotTests`, `mark-contrast.txt`):

| Appearance | Tint | Text on tint | Tint against page | Underline against page |
| --- | --- | ---: | ---: | ---: |
| Light | #f7e5c4 | 10.15:1 | 1.18:1 | 3.31:1 (#ba7d00) |
| Dark | #6c5e45 | 5.25:1 | 2.06:1 | 8.31:1 (#f5c875) |

Over selected text the mark is painted over the selection and the numbers are the same. That selection is the inactive one: a window off screen is never key, so the selection colour of a key window is not measured. A first setting (dark tint .34) gave 4.27:1 for dark text on the tint; the dark tint was lowered to .26 and the underline carries the mark's visibility.

## Pictures

Under `.build/task-112/pictures/` (not committed), the whole reader in a window off screen: `comment-{wide,smallest}-{light,dark}-{1-selected,2-editor,3-saved}.png`, wide 1600 × 900 and the smallest reader window 960 × 640. At the wide window the button and the card sit in the margin beside the first line; at the smallest they sit below the passage. Steps 1 and 2 are the window's own drawing. For step 3, drawing the window left the page area empty in all four runs although the page was there with its mark (one highlight on the page, no reload, the web view in its container); with nothing drawn over the page at that step, WebKit's own picture of the page is laid into its place.

## Runs

All on this branch, 2026-12-08, off screen.

- `./scripts/test.sh all` (warnings are errors): exit 0. Python 21 tests OK; RelayTransport 47 passed; AppComposition 57 (2 skipped) and 85 (2 skipped), 0 failures; RelayBar 385 (33 skipped), 0 failures; Reader 370 (12 skipped), 0 failures; mobile 6 XCTest and 77 Swift Testing tests passed, WebView checks all PASS. The skipped tests are the opt-in ones (accuracy, snapshots, live host).
- Accuracy test with its switch on, run twice with the same result: 11,057 of 11,057 exact on first load and after reload, 9,966 of 9,966 after switching views, 0 misses of any kind; edit cases 184, original passage marked 92, listed as changed 92, another place 0, not as stated 0.
- `./scripts/test.sh parity`: 40 ledger rows, 0 rows to fix, 36 of 36 shared fixture cases.
- `git diff --check`: clean.

## Not proven here

- Anything a real pointer or the installed app shows: the button and card at a person's selection made by dragging, the click that puts the card away, Escape and ⌘↩ typed into the card, scrolling with the card open, the selection colour of a key window under the mark, and the mark's look on a real display. These are the spec's installed-app acceptance line (the interface check of Task 107 with pointer events) and are left for after this hand-back.
- That RelayBar 2.0.0 (41) as installed, and the mobile app on a device, open a file written by the new build: proven here only through their code (build 41's comments code compiled on its own; the mobile package's tests), not in the running apps.
- Remote files: the helper test keeps the field; no live host was used.
- The mobile app's flow on a device or simulator: only its shared code and tests ran.
