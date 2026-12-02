# Task 096 verification

**Active.** The performance lines apply to the worst observed run. Faster averages do not satisfy a maximum. The owner still needs to type in the installed Frame with Icons and Subfolders on and try File Search on a device.

## Method

The retained `FolderOpeningTests.testOpeningAnExistingLibraryWithIconsRemembered` takes its read-only input from `FRAME_OPEN_PROBE_ROOT`. Run it with `swift test -c release -Xswiftc -enable-testing --package-path Apps/Frame --filter FolderOpeningTests.testOpeningAnExistingLibraryWithIconsRemembered`. Each process creates a fresh disk catalog in a temporary directory, remembers Icons, reopens through `openRecent`, and hosts the real root view in an off-screen window. A 5 ms main-actor poll runs through one second past scan completion. Memory is the process’s `task_vm_info.phys_footprint` in MiB.

The 21 searches use 20 distinct terms. Timings start at the last keystroke, include the 200 ms debounce and end at the first nonempty publication or at completion. Query 0 is a name term that also initiates text reads. Query 1 uses a document term, query 2 lengthens it, and query 3 repeats query 1. Two Quick Open queries immediately follow palette preparation. Shutdown is timed through its return. No search results, paths or library contents are recorded here.

Round 2 ran three large and ten small probes, each in its own release test process with an empty catalog. The small-library comparison uses the worst of the three **Disk before** runs for each row and the 100 ms search hold limit. All times retain the original poll, debounce and completion boundaries. The probe reports whole milliseconds by truncation. A zero at this precision means less than one millisecond.

## Large library

The original in-memory probe counted 45,569 files in 5,131 folders, including 4,265 text documents holding 40.5 MiB. The disk baseline counted 45,568 files and 5,131 folders. These are live input trees, not frozen fixtures. The original search completion range covers several queries and includes a repeat (¹). It gives no separate cold or warm timing.

| Measure | Original probe | Disk before, 3 runs | Round 1, 3 runs | Round 2, 3 runs | Acceptance | Round 2 result |
|---|---:|---:|---:|---:|---|---|
| Top level (ms) | 59 | 74–76 | 83–94 | 91–94 | Record only | Recorded |
| Scan (s) | 10.8 | 9.349–11.258 | 3.131–4.155 | 2.897–3.280 | ≤5.000 | Met |
| Open and scan hold (ms) | 917 | 858–938 | 270–318 | 157–171 | ≤250 | Met |
| First results, all searches (s) | 0.6–0.9 | 0.376–0.897 | 0.248–0.430 | 0.217–0.387 | ≤0.450 | Met |
| First query to read text (s) | 3.8–6.7¹ | 6.561–6.814 | 6.627–6.984 | 2.574–2.586 | ≤2.500 | **Not met** |
| Next query, document term (s) | — | 6.814–6.876 | 0.640–0.704 | 0.473–0.485 | Record only | Recorded |
| Longer query (s) | — | 5.739–6.977 | 0.462–0.533 | 0.428–0.430 | ≤1.000 | Met |
| Repeated query (s) | 3.8–6.7¹ | 5.354–6.699 | 0.470–0.477 | 0.442–0.444 | ≤1.000 | Met |
| Search hold (ms) | 248–289 | 43–292 | 48–210 | 42–76 | ≤100 | Met |
| Quick Open, including first query (ms) | 1,200–1,300 | 556–1251 | 20–89 | 18–83 | ≤100 | Met |
| Palette hold (ms) | — | 6–15 | 6 | 7 | ≤100 | Met |
| Post-scan footprint (MiB) | 647 | 387–496 | 222–236 | 217–218 | <300 | Met |
| After five searches (MiB) | 917 | 561–672 | 324–351 | 355–360 | Record only | Recorded |
| After ten distinct searches (MiB) | — | 608–705 | 351–383 | 372–378 | <400 | Met |
| After twenty distinct searches (MiB) | — | 619–715 | 327–369 | 365–371 | ≤ same run after 10 | Met |
| Quit (s) | 3.5 | 4.083–4.722 | 0.164–0.185 | 0.114–0.124 | ≤1.000 | Met |

In round 1 all three large runs measured 45,568 files in 5,131 folders. Before the changes all three large runs completed the probe and failed both scan assertions. The first palette query after the changes took 83–89 ms across runs. Footprint at ten and twenty distinct searches was 383 → 369, 376 → 354 and 351 → 327 MiB. Source reads summed to 31.1–32.8 worker-seconds for the first query and preparation to 3.38–3.44 worker-seconds across six overlapping workers. At steady state 8,949 entries held about 65.4 MiB of payload. Each run completed the entire probe and then failed its existing scan-hold assertion. The threshold is unchanged.

## Small library

| Measure | Original probe | Disk before, 3 runs | Round 1, 3 runs | Round 2, 10 runs | Acceptance | Round 2 result |
|---|---:|---:|---:|---:|---|---|
| Top level (ms) | 124 | 100–110 | 117–141 | 58–60 | ≤110 | Met |
| Scan (s) | 0.54 | 0.517–0.680 | 0.565–0.586 | 0.352–0.392 | ≤0.680 | Met |
| Open and scan hold (ms) | 108 | 96–102 | 88–99 | 85–93 | ≤102 | Met |
| First results, original five searches (s) | 0.31–0.36 | 0.257–0.310 | 0.239–0.436 | 0.219–0.297 | ≤0.310 | Met |
| Completion, all searches (s) | 0.44–0.67 | 0.412–0.609 | 0.387–0.785 | 0.234–0.458 | ≤0.609 | Met |
| Search hold (ms) | 36–68 | 17–101 | 16–356 | 13–75 | ≤100 | Met |
| Quick Open (ms) | 26–41 | 25–33 | 1–2 | 1 | ≤33 | Met |
| Post-scan footprint (MiB) | 120 | 113–124 | 98–100 | 95–98 | ≤124 | Met |
| Quit (s) | 0.4 | 0.408–0.422 | 0.067–0.087 | 0.048–0.058 | ≤0.422 | Met |

In round 1 each small run counted 3,264 files in 572 folders and passed the retained XCTest assertions. One run recorded a 356 ms gap and 785 ms completion on the repeated query with zero misses. The small scan range of 565–586 ms met the corrected 680 ms comparison.

## Round 2 release runs

All three large runs counted 45,569 files in 5,131 folders. The ten small runs counted 3,264 files in 572 folders. Each row below gives the worst search hold of the process, the slowest first result (all large queries or the first five small queries), and the slowest completion across its 21 queries. The memory pair is measured after ten and twenty distinct terms.

| Library / run | Top (ms) | Scan (ms) | Open/scan hold (ms) | Longest save (ms) | Search hold (ms) | First result (ms) | Completion (ms) | MiB after 10 → 20 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Large 1 | 94 | 3280 | 171 | 12 | 76 | 385 | 2578 | 373 → 365 |
| Large 2 | 93 | 2897 | 165 | 11 | 76 | 387 | 2586 | 378 → 371 |
| Large 3 | 91 | 2920 | 157 | 12 | 75 | 384 | 2574 | 372 → 365 |
| Small 1 | 59 | 392 | 93 | 6 | 71 | 289 | 445 | 110 → 104 |
| Small 2 | 58 | 355 | 93 | 6 | 75 | 293 | 455 | 110 → 106 |
| Small 3 | 58 | 387 | 85 | 6 | 72 | 292 | 452 | 110 → 107 |
| Small 4 | 58 | 353 | 92 | 6 | 69 | 292 | 453 | 108 → 102 |
| Small 5 | 59 | 362 | 90 | 10 | 70 | 291 | 448 | 108 → 103 |
| Small 6 | 59 | 352 | 90 | 6 | 73 | 288 | 449 | 111 → 104 |
| Small 7 | 60 | 355 | 92 | 6 | 75 | 297 | 458 | 111 → 107 |
| Small 8 | 59 | 355 | 93 | 6 | 74 | 292 | 452 | 108 → 104 |
| Small 9 | 59 | 354 | 91 | 6 | 71 | 292 | 450 | 108 → 103 |
| Small 10 | 59 | 355 | 92 | 6 | 74 | 294 | 451 | 110 → 103 |

The medians of the ten small-run maxima were 72.5 ms for the search hold, 292 ms for first results and 451.5 ms for completion. No small run exceeded a timing line. All thirteen release XCTest invocations passed their kept assertions. The acceptance tables also check the metrics printed by those invocations.

### Main-actor stage attribution

The probe intersects each main-actor stage with the longest 5 ms polling gap in its phase. Times are inclusive. For example, a grid reload can occur inside the grid update. The outside column subtracts the union of measured intervals once. It includes elapsed time before the poll ran again, uninstrumented framework or application work and thread scheduling. It cannot identify which of those used the time. The palette column gives its worst gap and any stages inside. The probe also prints the same breakdown for every query.

Before the fixes, the large 295 ms scan gap included 141.3 ms in the store (63.8 ms appending and 63.4 ms writing baselines) and 55.8 ms updating the grid (47.8 ms indexing it). A 167 ms cold-search gap included 124.0 ms updating the grid. On the small tree a 166 ms scan gap included 53.7 ms in the store (43.4 ms baseline write) and 20.5 ms updating the grid. On a zero-miss query, 33.1 ms of a 116 ms gap went into reloading the grid. The 107 ms gap on the exact repeat included less than 1 ms of measured grid and visible-cell work. The original 356 ms run lacked stage timers.

The following are milliseconds inside each final run’s longest gap. Stages below 1 ms are omitted here. Query numbers are zero-based. The measured stages cover store merge, append, filtered counts, visible list, grid order, index lookup, cell updates, table reload, query index replacement, result hand-over, baseline saves, window display and host layout.

| Library / run | Open/scan stages | Outside | Search query and stages | Outside | Palette hold and stages |
|---|---|---:|---|---:|---|
| Large 1 | storeMerge 78.8, append 66.1, gridUpdate 4.5, baselineFlush 4.1, visibleList 3.1 | 80.7 | 0 · gridUpdate 7.3 | 68.0 | 7 (Each <1, outside 7.6) |
| Large 2 | storeMerge 72.1, append 60.1, gridUpdate 4.6, visibleList 3.6, baselineFlush 1.4 | 82.9 | 0 · gridUpdate 6.1 | 68.8 | 7 (Each <1, outside 7.6) |
| Large 3 | storeMerge 70.9, append 60.5, gridUpdate 4.4, baselineFlush 4.3, visibleList 2.6 | 74.2 | 0 · gridUpdate 6.5 | 68.3 | 7 (Each <1, outside 7.6) |
| Small 1 | gridUpdate 26.5, storeMerge 7.7, append 6.2, baselineFlush 3.6 | 54.8 | 0 · gridUpdate 1.1 | 69.0 | 1 (Each <1, outside 1.9) |
| Small 2 | gridUpdate 24.6, storeMerge 9.4, append 7.5, baselineFlush 4.4 | 54.3 | 0 · Each <1 | 73.1 | 1 (Each <1, outside 1.9) |
| Small 3 | gridUpdate 24.5, baselineFlush 5.9 | 53.5 | 0 · gridUpdate 1.0 | 70.5 | 1 (Each <1, outside 1.6) |
| Small 4 | gridUpdate 24.6, storeMerge 9.4, append 7.5, baselineFlush 3.7 | 53.2 | 0 · gridUpdate 1.0 | 67.0 | 1 (Each <1, outside 1.9) |
| Small 5 | gridUpdate 25.9, storeMerge 9.0, append 7.1, baselineFlush 2.0 | 52.3 | 0 · gridUpdate 1.2 | 67.7 | 1 (Each <1, outside 1.7) |
| Small 6 | gridUpdate 25.0, storeMerge 9.3, append 7.4, baselineFlush 3.4 | 52.0 | 0 · gridUpdate 1.0 | 70.9 | 1 (Each <1, outside 1.9) |
| Small 7 | gridUpdate 24.6, storeMerge 9.3, append 7.4, baselineFlush 3.5 | 53.6 | 0 · Each <1 | 73.5 | 1 (Each <1, outside 1.9) |
| Small 8 | gridUpdate 24.7, storeMerge 9.2, append 7.3, baselineFlush 3.8 | 54.2 | 0 · gridUpdate 1.0 | 72.2 | 1 (Each <1, outside 1.8) |
| Small 9 | gridUpdate 24.5, storeMerge 9.3, append 7.4, baselineFlush 3.2 | 53.3 | 0 · Each <1 | 69.9 | 1 (Each <1, outside 1.9) |
| Small 10 | gridUpdate 24.7, storeMerge 9.4, append 7.5, baselineFlush 3.7 | 53.6 | 0 · Each <1 | 72.2 | 1 (Each <1, outside 1.6) |

### Cold text search

The large cold query required about 8,640 source reads. The initial instrumented run spent 45.266 worker-seconds inside sources, including 0.447 in admission, 0.545 in scoped access, 0.477 in validation, 1.890 reading and 38.465 walking mapped PNG chunks. Preparation added 3.942 worker-seconds. A separate read-only comparison walked 618,154 chunks in 4,523 PNGs totalling 6.99 GB. Mapping took 5.02 seconds and sequential reads took 1.85 seconds. Reusing one sequential buffer per worker took 1.728, 1.737 and 1.726 seconds with four, six and eight workers respectively. Six workers were retained. An intermediate sequential implementation met neither the cold line nor the ten-query memory limit (444–457 MiB). The final local search lends one anonymous scratch region to each active image reader for small and medium PNGs. Batches return the region to the query, and the regions are released when the query ends. Up to two additional batches can overlap preparation with the six file readers.

Worker-stage totals below are milliseconds summed across overlapping workers. The reader includes batch overhead and waiting. Admission measures the owned work boundary, access measures the batch root borrow, validation checks each member and the read timer includes document and PNG bytes. PNG header walking and decoding are under prompt. Preparation includes matching and constructing cache entries. Document and prompt phase wall times span the first admitted batch of that source through its last prepared result. The final-publication column is the wall interval from the last prepared batch to the completed query and meter shutdown. The 200 ms debounce is part of cold wall time.

| Large run | Cold wall | Document phase wall | Prompt phase wall | Last preparation to completion | Reader | Admission | Access | Validation | Read | Prompt | Preparation | Misses on longer / repeat |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 1 | 2578 | 444 | 1729 | 24 | 11631 | 51 | 0 | 696 | 9683 | 30 | 1499 | 0 / 0 |
| 2 | 2586 | 446 | 1685 | 82 | 11343 | 17 | 0 | 685 | 9482 | 29 | 1494 | 0 / 0 |
| 3 | 2574 | 444 | 1703 | 46 | 11428 | 55 | 0 | 683 | 9562 | 29 | 1499 | 0 / 0 |

### First listing

A small-root check counted 13 top-level entries, four of them files. In two intermediate openings the wait for the listing was 37–40 ms and the interval from selection to first paint was 68–78 ms. The new open path starts the authorized root listing before retiring the previous preview, then installs the result only if the same root is still opening. The directory worker and the main actor have separate timers. The measured small-root worker time was less than 1 ms in each final run. The wait after setup for the listing was also less than 1 ms and selection to first paint was 46–47 ms. Most of the measured top-level improvement came from moving the wait for the listing off the serial opening path. The small directory read, including name preparation, was below the probe’s millisecond resolution.

## Changes and remaining limits

The catalog commits at most 96 first-listing baselines per transaction, yields, then checks the current scan and root before the next transaction. A cancelled scan retains its committed dates in the original root. The next scan fills the missing records. The grid obtains indices from the native collection, preserves an anchor when the order changes and reconfigures visible cells when needed. Result counts accumulate as hits change. Local workers share an immutable listing and stamp table, borrow the root per batch, validate individual files, and finish document batches before admitting prompt batches. Reader priority is checked between files. The repeated-query test counts text-cache access and records its thread. A partial or cancelled read never supplies a reusable complete entry.

An intermediate run grew its decoded thumbnail cache from 6.9 to 15.5 MiB between the ten- and twenty-query samples. Text payload stayed fixed at 65.5 MiB. The size of the live heap decreased by 2.2 MiB while the allocator reserved 12.0 MiB more. Reclaiming unused heap pages alone still left a 3 MiB footprint increase in a trial. The final search reuses cached library thumbnails and holds newly decoded local result thumbnails only in their cells. Each matching worker drains temporary Foundation objects as it finishes each file. A large text working set releases unused allocator pages off the main actor when the search becomes idle.

| Large run | Process footprint, MiB | Live heap, MiB | Allocator reserved, MiB | Cached images, MiB | Cached text, MiB | Hits before the 200-row limit |
|---|---|---|---|---|---|---|
| 1 | 373 → 365 | 270.3 → 265.8 | 367.7 → 375.7 | 0.0 → 0.0 | 65.5 → 65.5 | 472 → 1420 |
| 2 | 378 → 371 | 270.7 → 268.3 | 360.1 → 372.1 | 0.0 → 0.0 | 65.5 → 65.5 | 472 → 1420 |
| 3 | 372 → 365 | 266.4 → 266.7 | 371.9 → 379.9 | 0.0 → 0.0 | 65.5 → 65.5 | 472 → 1420 |

The remaining automated miss is the large cold text query. All three runs exceeded 2.500 s by 74–86 ms. The cold query first matches names and gathers files to read. Subtracting the two source phases and final publication from the total leaves 373–381 ms for the debounce, initial matching and intervening work. The prompt phase accounts for 1.685–1.729 s of wall time. Across 8,641 misses, source work averaged 1.31–1.35 worker-ms per file, down from about 3.7 in round 1. Across both sources, byte reads took 9.482–9.683 worker-seconds and PNG parsing took 29–30 worker-milliseconds. The eight-reader comparison showed no material speedup. A change that overlaps the first document reads with unfinished name-matching chunks, or reduces the bytes transferred while still examining every PNG text chunk, would need to remove at least 86 ms in the worst run. The 2.500 s limit remains open.

## First-round measurements

- **Scan and grid.** Before the change the large window had 44,782 items and 30 visible cells. The collection view already reused cells. Its diffable snapshot, layout and lookup tables still described every item. Thumbnail loads were tied to visible cells. `PhotoItem` occupied 464 bytes inline in each array. Sorting and filtering the growing list and rebuilding collection data accompanied each publication. Applying all batches in the store accounted for 250–298 ms in total. The final synchronous flush of 4,542 catalog baselines accounted for another 238–247 ms. Neither measurement alone explains an 858–938 ms hold. That probe measured the whole window without per-stage attribution.
- **Memory.** The disk-catalog scan used 387–496 MiB before any text was searched. Listing fields now share immutable storage across copies of an item, reducing the array element stride to 80 bytes. The grid reads by index and computes only intersecting rows. The visible list merges sorted additions and retains lookup/count caches. The measured footprint is for the process, including framework and allocator memory. It does not identify the exact bytes saved by each change.
- **Shutdown.** Preview-feature withdrawal accounted for 4.077–4.714 s of the original 4.083–4.722 s disk-catalog cleanup. The scan join rounded to zero in all three runs. The same preview phase took 154–173 ms after the first round. The window now withdraws its workspace when shutdown starts, before the preview services publish their removal. Search preparation is cancelled and joined.
- **Search text.** Increasing the budget alone still left thousands of misses on later searches. Document and image prompt text compete for the same cache. The 96 MiB least-recently-used budget counts retained UTF-8 payloads, uses one original for ASCII, and compresses larger strings when LZ4 at least halves them. A first name query initiated roughly 8,600 source reads. The longer and repeated terms reused those entries. A term whose name hit had previously bypassed a body can still need that body's first read.
- **Quick Open and mobile.** A broad name term in a separate rank-only measurement matched over 22,000 entries. Materializing and sorting all matching rows still took too long after folding moved to the listing. Both pickers now bound the number of rows they retain while ranking. Shared cases keep the previous ranking and emphasis. The host helper's ranking and limits are unchanged.

## Automated verification

| Round 2 check | Result |
|---|---|
| Full warnings-as-errors gate | Passed with both snapshot destinations and the Pillow helper enabled. Python 17, transport 47, shared packages 135 (4 skipped), RelayBar 480 (18 skipped), Frame 322 (1 skipped), mobile 4 XCTest plus 73 Swift Testing, and 11 WebKit checks. SSH tests used the disposable loopback fixture. |
| Full Frame repeats | 3/3 passed on the final tree, 322 tests per run with only the opt-in real-library probe skipped. The generated 50,000-file, 5,021-folder case checked catalog contents and a maximum of 96 records per baseline transaction. The 100,000-name first query took 461–500 ms with a 8 ms main-actor hold. |
| Host Quick Open at 20,000 names | Met, 21.3–27.6 ms in the three Frame suites, against 100 ms. |
| Mobile repeats and caps | 3/3 passed, each with 4 XCTest, 73 Swift Testing and 11 WebKit checks. File Search over 20,000 names took 55.5–56.7 ms against 100 ms. Searching 2,000 documents at the 32 MiB cap took 49.0–50.0 ms against 300 ms. |
| Focused release tests and retained counts | 33/33 passed. The focused suites cover cache hits off the main thread, document-before-prompt admission, cancellation, cross-root and replaced-file rejection, document-open priority and transient thumbnail reuse. |
| Release disk probes | 3/3 large and 10/10 small completed and passed their XCTest assertions. The separate 2.500 s large cold-query acceptance line missed in all three runs. |
| Shared fixtures and parity | The existing expected results passed in Frame, mobile and the Python host helper. The ledger reported 36/36 fixture cases, 4 definitions outside the shared package and 0 rows to fix. |
| Generic iOS SDK build | Passed. The paired phones and tablets were disconnected. |
| Whitespace | `git diff --check` passed. |

### First round


| Check | Result |
|---|---|
| Full warnings-as-errors gate, snapshots and Pillow enabled | Passed. Python 17, transport 47, shared packages 135 (4 skipped), RelayBar 480 (18 skipped), Frame 320 (1 skipped), mobile 4 XCTest plus 73 Swift Testing, and 11 WebKit checks. Host connections used the disposable loopback fixture. |
| Frame suite, final repeats | 3/3 passed, including the full gate. Each ran 320 tests with the opt-in real library probe skipped. The generated 50,000-file, 5,021-folder test exercised scan, search, Quick Open and shutdown. The 100,000-name search completed in 467–472 ms with a 19–23 ms main-actor hold. |
| Host Quick Open at 20,000 files, ≤100 ms | Met in all three final Frame runs, 26.4–27.7 ms. No comparable before timing was retained for the host case. |
| Mobile suite, final repeats | 3/3 passed, each with 4 XCTest, 73 Swift Testing and 11 WebKit checks. The full gate passed an additional time. |
| Mobile File Search at 20,000 names, ≤100 ms | Met, 56.2–58.3 ms in the three repeats. |
| Mobile text at 2,000 documents and 32 MiB, ≤300 ms | Met, 49.0–51.1 ms in the three repeats. The cap-sized mobile cases were introduced in this task, with no comparable before timing. |
| Shared search fixtures and parity | Met. Frame, mobile and the Python host helper passed the existing expectations. The parity check reported 36/36 fixtures, 4 definitions outside the shared package and 0 ledger rows to fix. |
| Prepared matching and source reuse | Shared counting test showed zero folds during repeated ranking, matching and emphasis. Frame tests cover unchanged, changed and partially read bodies. The large-library probe measured zero misses for both the longer term and the repeat. |
| Whitespace check | `git diff --check` passed. |
| Mobile iOS SDK build | Passed for generic iOS. The paired devices were disconnected. |

The first full run stopped at two assertions in the same RelayBar snapshot test. That test passed with the required scrollbar preference present at process startup. The corrected harness explicitly exercises the legacy scroller on the off-screen view, then checks overlay style and viewport width in both appearances. A mobile WebKit check had also raced service startup. It now waits for the demo service. One Frame run exposed an independent folder listing that could finish after the recursive scan. Its test now awaits both operations using the existing timeout. The final repeated suites kept their timing limits.

## Local installation

Build 32 was the signed local installation from round 1. Its predecessor is in `.build/app-backups/2026-11-30-Frame-build-31/Frame.app`.

Frame 2.0.0 (33) was built for arm64 and signed locally with the same Developer ID as build 32. The build 32 backup at `.build/app-backups/2026-11-30-Frame-build-32/Frame.app` matched the previously installed executable byte for byte. Build 32 quit normally in 0.255 s. After the bundle swap, strict signature, identity, architecture and renderer-resource checks passed. The running and registered bundle paths both resolved to the Applications copy. Build 33 finished launching hidden and inactive. The installation was local and unnotarized. RelayBar remained at 2.0.0 (34).

## Owner evidence

Open the large library in the installed Frame with Icons and Subfolders on. Type in Quick Open immediately after opening it, then try a name, a text term, a longer term and a repeat in library search. Check typing, selection, scrolling and whether the expected file opens. File Search on an iPhone or iPad still needs the owner's check with the new build. No paired iOS device had a connected tunnel during automated verification.
