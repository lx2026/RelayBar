# Task 091 evidence: library search

Tested on 2026-11-24. The timings below cover local recursive search. The reader, keyboard and host integration checks follow the timings.

## Setup

- MacBook Pro (MacBookPro18,1), Apple M1 Pro, 10 cores, 16 GB; macOS 27.2.1; Xcode 27.2, Swift 6.4.2.
- **The reported folder** is the reported 36,600-entry folder of Task 090, on the internal SSD, only read. With the scan's rules (dot names, the managed Archive, companions and three skipped dependency folders left out) its library holds 3,262 searchable files in 572 folders, 548 of them Markdown or plain text under 2 MiB.
- **How it was measured.** A temporary XCTest probe (deleted afterwards) opened the folder in a release build (`swift test -c release -Xswiftc -enable-testing`) as a fresh library in Files mode with Subfolders off, so no scan had run, with the real `FrameRootView` in the tests' off-screen `QuietWindow`. It set the whole query at once, as a paste or the last keystroke would, and polled every 2 ms on the main actor: "first results" is the first poll with a row in the list, "complete" the first poll with the search finished, everything known looked at and no scan running, and "longest stall" the longest gap between polls from the keystroke until one second after completion. Each search was cleared before the next.
- **Queries.** A name query, a word in 67 file paths (72 results: 67 name matches and 5 text matches, from Markdown and image prompts), and a body-text query, a word in the text of 47 documents and no file name. The words are not recorded here.
- **Runs.** Six processes, three with the name query first and three with the text query first. "First search" is the first search of the session, which also starts the whole-library scan; "later" is the same query run again after both had run once.
- Every time includes the 200 ms wait after the last change, and "complete" includes the at-most-every-150 ms hand-over of results to the views. Any first query reads the text of every document and every image Prompt Search covers that its name does not match: 850 texts here, kept for later queries.

## Timings

| Search | First results | Complete | Longest main-thread stall |
| --- | --- | --- | --- |
| Name query, first search (scan and 850 text reads included) | 277–280 ms | 524–558 ms | 37–38 ms |
| Body-text query, first search (scan and 850 text reads included) | 403–436 ms | 555–558 ms | 37–39 ms |
| Name query, after the other query ran first (scan done, texts cached) | 309–323 ms | 437–448 ms | 35–37 ms |
| Body-text query, after the other query ran first | 314–321 ms | 435–443 ms | 33–36 ms |
| Either query again, later | 298–325 ms | 429–456 ms | 27–36 ms |

These are the six processes run on the final code. The whole-library scan took the same 572 folders and 3,264 files as in Task 090's record, with 3 folders skipped by name, and every search covered all 3,262 searchable files. A first series of six, run before the last changes (another round for files that change as a round ends, and folder refreshes deferred while a scan runs), gave the same ranges within 30 ms, apart from one stall of 64 ms.

**100,000 names.** `LibrarySearchEngineTests.testOneHundredThousandNamesNeverHoldTheMainActor` searches 100,000 generated names in a debug build: the first query, which folds every name, completes in about 1.04 s, and the longest main-actor stall across two queries is 32–34 ms.

## Acceptance

| Acceptance line | Evidence |
| --- | --- |
| In a library with `a/b/c/deep.md` never expanded, typing a word from that file's name, or from its body, lists it in either mode | `LibrarySearchTests.testANeverExpandedNestedFileIsFoundByNameAndByBodyInEitherModeAndOpensWithItsWordsMarked`, in Files and Icons mode with Subfolders off and on; the tree never listed `a/b/c` |
| …choosing it opens it with the word marked | The nested hit opens in Files mode and keeps the query. Native WebKit integration checks the highlight registry after opening a remote Markdown result. A separate test opens a Markdown link destination found only in Source and checks that the marked source appears. |
| A word found only in the body of an HTML or JSON file returns nothing; a word in that file's name returns it | `LibrarySearchTests.testAWordOnlyInTheBodyOfHTMLOrJSONFindsNothingButOneInItsNameFindsIt` (HTML, JSON, CSV and Swift bodies find nothing; Markdown and text bodies do; names do) |
| While a Markdown file is on show, typing a query that it does not match leaves it on show, and a query with no results shows "No results" in the library column with the reader unchanged | `LibrarySearchTests.testTypingNeverChangesTheFileOnShowAndNoResultsLeavesTheReaderAsItIs`; snapshot `frame-091-no-results` |
| Command-Shift-F focuses the library field from the reader, from the full-screen viewer and with the column hidden | `ReviewAidsTests.testSearchLibraryBringsTheFieldBackFromTheReaderTheHiddenColumnAndTheFullScreenViewer` (store level, with Prompt Search off); `SearchViewTests.testEditHasOneFindGroupWithFindAndSearchLibrary` checks the item and its shortcut. The native menu and focus are exercised in hosted AppKit windows |
| Typing in the find field or the results list, then closing it and pressing Backspace, deletes no file | Results list: `SearchViewTests.testDownArrowEntersTheListReturnOpensTheRowAndEscapeEndsTheSearchWithTheFocusInTheField` and `testKeysTypedInTheFieldOrTheListNeverRunAShortcutAndClosingEitherLeavesBackspaceHarmless`. The key monitor itself needs a key window, which the off-screen window cannot be, so its wiring is checked through `TypingGuard` and the list's own key handling |
| The mobile app's File Search tests pass unchanged on the shared matcher | `./scripts/test.sh mobile` (below); `NameMatcher` now calls `SearchMatching`, and the one new mobile test runs the shared cases |
| `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean | See Checks below |

### Find in the document

- `DocumentFindTests` loads Markdown with inline emphasis, rendered HTML with hidden text, Source, JSON and plain text into the app’s WebKit view. It checks accent folding, phrase spacing, wraparound in both directions, reloads and the 5,000-match cap. Closing find clears both find highlights. Light and dark off-screen captures show the rounded field, magnifier, navigation arrows and count. The WebKit page captures show the subdued blue-green library hit alongside yellow find matches and the orange current match. The page world sees the same DOM and cannot access Frame’s find functions or shortcut handler.
- `SearchViewTests` exercises the native menu group, keyboard navigation from the results field and list, and Escape returning focus from find to the document. The Shift-F routing test covers the tree, focused Markdown, Source, plain text, JSON, rendered HTML, native text editing and a nonsearchable selection. The library transition tests select and mark a hit, then change libraries, close the library or withdraw the session. The library marks clear in the WebKit registry while document find retains its query.
- The source-only result test checks that opening a link destination switches the matching Markdown page to Source and that the next document opens rendered. `RemoteReviewTests` checks the actual rendered highlight for a never-listed host document.
- The native light and dark find captures show the count, previous and next controls and Done above the document. The active match and other find and library matches remain distinguishable.

## Earlier library-search checks

- `./scripts/test.sh all`, with warnings as errors, exit 0: script tests 17 passed; RelayTransport 25 tests (2 skipped) and 46 Swift Testing tests; AppComposition 97 tests (2 skipped), the two new `SearchMatchingTests` among them; RelayBar 471 tests (36 skipped); Frame 284 tests (7 skipped: opt-in snapshots, including the two new search snapshots, and probes); mobile 63 Swift Testing tests, including the new shared-case test, and the web view checks; 0 failures.
- `./scripts/test.sh parity`: 4 definitions, 31/31 shared fixture cases (the five search cases among them), 0 rows to fix.
- `git diff --check` is clean, and the new files have no trailing white space.
- The search suites and the suites whose behaviour they touch (`LibrarySearchEngineTests`, `LibrarySearchTests`, `RemoteSearchTests`, `SearchViewTests`, `PromptSearchTests`, `ReviewAidsTests`, `DeleteAndNavigationTests`, `FolderOpeningTests`, `RedesignTests`, `RemoteFolderTreeTests`, `BatchSelectionTests`, `AssetTests`, `LibraryFeatureTests`, `FolderBrowsingTests`, `RemoteCompositionTests`) were run five times in a row: 163 tests each time, 1 skipped (an opt-in snapshot), 0 failures.
- One test failed once while it was being written: `testAtMostSixFilesAreReadAtOnceAndASupersededQueryCancelsItsReads` expected the six reads to reach the source newest first. They start as six concurrent tasks, so their order of arrival is not fixed; the test now checks which six files are read first, which is what the engine guarantees.

## Pictures

Written with `FRAME_SNAPSHOT_DIR` set, in light and dark, and checked by eye:

- **`frame-091-name-and-text-hits`:** three name matches in rank order, then two text matches with their lines and the word in semibold; the file on show, not a result, stays in the reader with "– of 5".
- **`frame-091-text-hits`** and **`frame-091-text-hit-open`:** text matches whose lines start a little before the word; the opened result highlighted in the list.
- **`frame-091-searching`:** "Searching…" while a new query waits, over the previous rows.
- **`frame-091-no-results`:** "No results" with the reader unchanged.
- **`frame-091-icons`:** the grid shows the results under "Search Results", "5 results", with kind chips counting them.
- **`frame-091-remote`:** a legacy v7 host shows the update notice above results from its listed folders.

The [integrated verification](093-remote-search-and-comments.md#repository-checks) includes the completed reader, host and mobile checks.
