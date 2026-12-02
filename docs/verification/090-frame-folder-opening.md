# Task 090 evidence: folder opening

Measured on 2026-11-24 for [Task 090](../task-specs/archive/090-frame-folder-opening.md). "Before" is the base commit `645d062`, built from a clean export of that commit; "after" is the Task 090 working tree on top of it.

## Setup

- MacBook Pro (MacBookPro18,1), Apple M1 Pro, 10 cores, 16 GB; macOS 27.2.1 (26B131); Xcode 27.2, Swift 6.4.2.
- **The reported folder** is the reported 36,600-entry folder (3,491 folders and 32,743 files, most under one `node_modules` tree), on the internal SSD. It was only read.
- **The generated tree** has 3,020 folders and 30,000 files: 20 groups of 100 files, each with 10 empty sets of 14 leaves of 10 files. Every tenth of a folder is four Markdown files, three PNG files and the three PNGs' JSON companions, so 21,000 items are listed once the companions are folded into their files.
- **How it was measured.** A temporary XCTest probe (deleted afterwards) drove `LibraryStore` as the app does. It opened the folder once in Files mode, remembered Icons for it, then reopened it with `openRecent`, so the remembered layout and Subfolders (on) took effect. "Top level shown" means that Icons mode was active, the top-level listing was installed, "Reading folder…" was gone and `openRecent` had returned. A 5 ms polling loop on the main actor recorded the longest gap between its turns ("longest main-thread stall"), and the thread CPU clock gave main-thread CPU time.
- **Views.** Unless marked otherwise, the after runs on the reported folder hosted the real `FrameRootView` in the tests' off-screen `QuietWindow`, so SwiftUI and AppKit work after each batch counts against the main thread. The before runs drove the store without views. In the app, the old sidebar would also have walked every scanned folder on the main thread, so the real before was worse than the table shows. The generated-tree runs, before and after, drive the store without views, except for the sidebar rebuild, which uses the real `LibraryColumn`.
- **Builds.** Reported folder: release (`swift test -c release -Xswiftc -enable-testing`). Generated tree: debug (`swift test`), as the acceptance line asks. The before probe on the reported folder is the investigation's original probe, unchanged.
- **The 250 ms line.** It is judged on the longest stall from opening until one second after the scan finished.

## Acceptance

| Acceptance line | Before | After |
| --- | --- | --- |
| The reported folder, Icons remembered, shows its top level in under one second | 53.5 s (no views; the investigation measured 54.5 s). The sidebar's walk over every scanned folder then took a further 87.4 s on the main thread | 128–135 ms with views (3 runs); 24 ms without views. `openRecent` returns after 56–61 ms |
| …the scan completes in under five seconds | The old scan ran before the top level was listed: 3.0 s for the enumerator, then 49.6 s of main-thread CPU applying it and writing baselines | 545–550 ms with views (3 runs); 357 ms without views. 572 folders and 3,264 files are scanned, with 3 folders skipped by name |
| …and the main thread is never held for more than 250 ms while it does | One stall of 49.8 s (no views), with the sidebar's 87.4 s walk still to come in the app | Longest stall 112–117 ms during the scan and 75–77 ms before the top level (3 runs, with views); 36 ms without views. Store work applying the batches: 3.4–3.5 ms; main-thread CPU across the open and the scan: 414–417 ms |
| Generated 3,000-folder tree, debug: applying a full scan keeps total main-actor work under two seconds | First listing after 42.1 s, with 39.2 s of main-thread CPU (baselines and scan apply) before it | First listing after 5.9–6.2 ms (4 runs). Store work applying every batch: 124–133 ms; main-thread CPU across the whole open and scan: 281 ms, including the probe's own polling |
| …and a tree change afterwards rebuilds the sidebar in under 100 ms | 65.2 s for the old sidebar's walk over every folder (24,021 rows) | 4.8–6.0 ms (3 runs) for `FileTree.Coordinator.update` after the root is listed again, with the root and five groups expanded (421 rows). Even the old walk over every folder takes 107 ms through the new indexes |
| A `node_modules` folder is listed and opens when chosen, and contributes nothing to Subfolders at the library root | — (the old scan entered it) | Reported folder: 3 folders skipped by name; the top level keeps all 9 folders in the tree, and Subfolders at the root lists 3,262 items. Choosing a skipped folder lists it at once and scans it on its own. `testSkippedFoldersAreListedAndOpenButAddNothingToSubfoldersAtTheRoot` |
| Every path that abandons a scan leaves the scanning state clear | Four early returns could leave `isScanning` set | `FolderOpeningTests`: a superseding open, a failing open, a remote open over a local scan, a superseded remote open, Escape/Stop, Subfolders off, an Archive, a remote listing timeout and Cancel all end with nothing scanning or reading. `RedesignTests.testStaleScanCannotOverwriteNewRootOrMetadata` and `LibraryFeatureTests.testShutdownWaitsForSupersededScanWithoutReplacingCurrentRoot` cover a scan that ignores cancellation |
| A remote listing with no reply ends in the error state with Retry | It waited for ever | `testARemoteListingThatNeverAnswersFailsIntoTheErrorStateWithRetry`, with the timeout shortened to 150 ms, ends in "Remote folder unavailable" and recovers on Retry; the default is 75 s |
| `./scripts/test.sh frame`, `shared` and `mobile` pass with warnings as errors; `git diff --check` is clean | — | See Checks below |

## Repeat on the reported library

The integrated release build reopened `~/documentations` with Icons remembered, a test catalog and the real window content. Two runs showed the top level in 117 ms and 102 ms. The scans finished in 711 ms and 609 ms after opening, each with 572 folders and 3,264 files counted. The longest gaps on the main actor were 120 ms and 103 ms respectively. The second run used the final feature-branch source. The opt-in `FolderOpeningTests.testOpeningAnExistingLibraryWithIconsRemembered` repeats the measurement when `FRAME_OPEN_PROBE_ROOT` is set to an existing library.

## Further measurements

- **Choosing the largest skipped folder with Subfolders on** (release, with views; not an acceptance line). It scans about 1,530 folders and 15,950 files in 2.5 s. The longest main-thread stall is 300–302 ms (3 runs) and main-thread CPU is 1.44–1.46 s. Before two fixes made during this task, the same step stalled for 0.8 s and used 3.6–4.8 s of CPU. Folder paths are now native Swift strings rather than Foundation strings, so comparing one no longer goes through Foundation (`hasPrefix` over 19,248 paths: 115 ms before, 0.7 ms after). And the list is narrowed to the folder on show before it is sorted, with each file's time read once.
- **Baselines.** 2,000 folders are written in one fetch and one save in 94–97 ms (debug, in-memory catalog, `testBaselinesForManyFoldersAreWrittenAtOnceAndKeepExistingOnes`). The investigation measured 19.9 s for the same 2,000 written one at a time (release, catalog on disk).
- **Walk speed.** A breadth-first walk over the reported folder through the tree's own per-folder listing takes 2.1–2.7 s with nothing skipped, against 3.0 s for the old enumerator scan, and 0.24 s with the skip rule.

## Checks

- `./scripts/test.sh frame`: 17 script tests passed; Frame 263 tests, 5 skipped (opt-in snapshots and probes), 0 failures, built with warnings as errors.
- `./scripts/test.sh shared`: 17 script tests passed; 95 tests, 2 skipped, 0 failures.
- `./scripts/test.sh mobile`: 17 script tests passed; 62 tests passed; the WebView checks passed.
- `FolderOpeningTests` with the suites whose behaviour this task touches (`RedesignTests`, `ReviewAidsTests`, `RemoteCompositionTests`, `LibraryFeatureTests`, `FolderBrowsingTests`, `RemoteFolderTreeTests`, `BatchSelectionTests`, `AssetTests`): 118 tests, run five times in a row, with no failures.
- `git diff --check` is clean.
- Pictures from `FRAME_SNAPSHOT_DIR`, in light and dark, were checked by eye:
  - **`frame-090-scanning`:** the top level and the tree are on show; the root row has its spinner, and the Icons header shows Subfolders with a spinner and Stop.
  - **`frame-090-skipped-notice`:** the header carries the incomplete-scan icon, and the grid has no files from the skipped folders.
  - **`frame-090-reading`:** "Reading folder…" with Cancel.
