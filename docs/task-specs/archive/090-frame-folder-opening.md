# Task 090: Open any folder at once and fill it in progressively

Status: Complete

## Outcome

Opening a folder in Frame shows its top level in a working window within a second, whatever the size of the tree below it. Deeper content arrives progressively, and no loading state can last without a way out.

## Cause

A local folder of 36,600 entries (3,491 folders and 32,743 files, most of them under one `node_modules` tree) showed "Reading folder…" with an empty sidebar for about two and a half minutes. Measured with a harness on that folder:

- The folder's remembered layout was Icons, so Frame ran the whole-library scan before it listed the top level (3 s, nothing shown).
- Change-tracking baselines were then written on the main thread with one fetch of every baseline row and one save per folder (51 s; quadratic, 99 s with another library's rows in the catalog).
- The sidebar then built a row for every scanned folder and filtered the full file list once per folder (92 s), again on the main thread, and repeats that on every tree change.

The window could not redraw during the last two, so the spinner frame stayed up. Separately, four early returns in opening a local or remote library leave the scanning state set with nothing to clear it, and a remote listing that never gets a reply waits for ever.

## Delivery Boundary

Included: `Apps/Frame`; the list of folder names a recursive scan skips, moved from the mobile index into `Packages/AppComposition` and used by both.

Excluded: the remote helper and the bridge wire format, thumbnails, the catalog's schema, release versions.

## Work

1. **Top level first.** Opening, reopening or relocating a library in either mode lists the root and shows the tree and the reader before any deeper work starts. "Reading folder…" covers only the listing of the folder on show.
2. **Progressive scan.** The whole-library scan behind Subfolders starts after that first paint and only when something needs it. It works breadth-first off the main actor, hands its results over in batches no more often than every 150 ms, can be stopped, and is superseded by a newer open or refresh. While it runs the Subfolders control shows the scanning state it already has for remote libraries. It stops at 10,000 folders or 100,000 files with the existing incomplete-scan notice.
3. **Skipped folders.** A recursive scan does not enter a folder named `node_modules`, `__pycache__`, `venv`, `env`, `site-packages`, `build`, `dist`, `target`, `DerivedData` or `Pods`. The list is defined once in the shared package. The rule applies to folders met during a scan, never to the library root; such a folder is still listed in the tree and opens normally, and making it the folder on show with Subfolders on scans it. The scan notice says how many folders were skipped.
4. **Linear bookkeeping.** A scan's baselines are written with one fetch limited to the library and one save. The catalog's other reads (pins, opened times, pruning) fetch only the library's rows. The sidebar finds a folder's files and children through indexes rebuilt when listings change and builds rows only for expanded folders. Installing one folder's listing updates that folder's entries without re-sorting every file.
5. **No silent waits.** One function ends a scan (cancel, clear the scanning state, new generation) and every path that abandons a scan uses it. When "Reading folder…" has lasted five seconds it gains a Cancel button that returns to the library shown before, or to the folder chooser. A remote listing that gets no reply for 75 seconds fails into the existing error state with Retry.
6. **Diagnostics.** Frame writes the duration and the folder and file counts of each open, top-level listing, scan and baseline write to the unified log under its own subsystem, with no names or paths.
7. **Tests.** A scanner held by a gate proves the top level is on show and nothing is "reading" before the scan finishes, with Icons remembered. A generated tree of 3,000 folders and 30,000 files bounds the time to the first listing and the main-actor work of applying a scan. Each abandoned-scan path is covered, as are the skip rule, the limits and the listing timeout.
8. **Records.** Update the Frame system spec and the unreleased notes.

## Acceptance

- The reported folder, opened with Icons remembered, shows its top level in under one second; the scan completes in under five seconds and the main thread is never held for more than 250 ms while it does.
- On the generated 3,000-folder tree, applying a full scan keeps total main-actor work under two seconds in a debug build, and a tree change afterwards rebuilds the sidebar in under 100 ms.
- A `node_modules` folder is listed and opens when chosen, and contributes nothing to Subfolders at the library root.
- Every path that abandons a scan leaves the scanning state clear.
- A remote listing with no reply ends in the error state with Retry.
- `./scripts/test.sh frame`, `shared` and `mobile` pass with warnings as errors, and `git diff --check` is clean.

[Verification record](../../verification/090-frame-folder-opening.md)
