# Task 116 — One viewer choice per file, and notebooks and tables on the Mac

Status: Implemented; installed as RelayBar 2.0.0 (44) on 2026-12-08. The owner first agreed to what Delivery Boundary leaves out and then withdrew that agreement the same day, 2026-12-08; [Task 120](120-a-new-capability-is-a-small-plugin.md) builds it. The interface check has not run on this build and nothing was tried in the installed app.

## Outcome

In RelayBar and the mobile app, which viewer shows a file is decided in one place per app, so a new kind of file is a case the compiler asks for at every site. RelayBar shows a notebook and a CSV or TSV table rendered, as the mobile app does. The find bar drives whatever viewer is on screen through one small contract. This is the fourth of the reorganisation tasks the owner asked for on 2026-12-08, cut down to what the code supports, and it is what Task 118 (PDF) stands on.

## Evidence

The plan's fourth phase was read against the code on 2026-12-08 at `38a5b01`, with nothing run:

- **Already shared.** Both apps load files through `FilePreviewRegistry`. The find script, the comment model and its anchoring, the Markdown renderer, the image-detail readers, the website-name rule and `ObsidianMarkdownCompatibility` each have one copy in `Packages/AppComposition`.
- **What is closed.** On the Mac a file is a document unless it is media (`isDocument`, 22 uses), so any new kind lands in the WebKit reader; adding a kind touches about 22 sites in 11 files. On mobile a document carries three flags and `ReaderScreen` has 15 conditions on them; adding a kind that is not HTML touches about 25 sites in 7 files.
- **A gap between the apps nobody had recorded.** The mobile app renders notebooks and tables (`StructuredPreview`, 107 lines, Foundation only). RelayBar shows a `.ipynb` as raw text and a CSV as plain text.
- **Find.** The two controllers are 130 and 80 lines with about 40 alike.
- **What the plan claims that the code does not bear out.**
  - *A `ReaderCore` module of five contracts.* The registry it would add exists; the plan's own test, a new kind with no edit to the workspace, the reader screen or the store, cannot be met by any seam.
  - *100+ `isRemote` branches gone.* There are 90; they decide Trash or Delete, scans and search sources, not viewers.
  - *Moves into shared code.* `DocumentPageBuilder` and `FolderTreeIndex` do not exist. The search-text cache, the HTTP probe and the tunnel views exist in one app only. Merging the scheme handlers would save about 25 lines and put the Mac's content-security headers at risk; the comment controllers share 60 to 100 lines across AppKit over the helper and UIKit over SFTP.
  - *Lines.* About 150 to 250 can go, not 1,600 to 2,100.

## Delivery Boundary

Included: the viewer choice in both apps, notebooks and tables in RelayBar, the find contract, and `LibraryStore` divided into files.

Cut from the plan, each for the reason under Evidence: the `ReaderCore` module, the removal of `isRemote`, the generic search-text cache, shared ImageIO and HTTP probe code, shared scheme handlers and comment controllers, and the collector key Task 114 passed on, which has no consumer once the registry is kept. `LibraryStore` stays one class; whether the Mac's two folder indexes share logic was not read.

## Work

1. **One viewer value per app** (page, image, video) in place of `isDocument` on the Mac and the three flags on mobile, read by every site that now asks. Video moves first, in a commit of its own, with before and after pictures of a video, an image and a Markdown file in each app; then the rest. Nothing a person sees changes, the held picture between two kinds of file included.
2. **Notebooks and tables in RelayBar.** `StructuredPreview` moves to `Packages/AppComposition` and both apps render with it. In RelayBar the two kinds are offered the way the mobile app offers them, as the Notebook and Table Preview plugins with the same titles, summaries and icons, on by default; off, the file reads as text as today. Source view, find, comments and the limits behave as for any page. The `ux-parity.md` rows say both apps.
3. **The find contract.** Query, step, count and position, so the find bar in each app drives the viewer on screen. The WebKit find in each app adopts it and the part the two controllers share moves to `DocumentReview`. The Mac keeps its library marks and its fallbacks.
4. **`LibraryStore` in files.** Row actions and remote delete, scans, Back and search each move to a file of their own, with no line changed. Done last, after Task 118, alone on the branch.
5. **Records.** `reader.md`, `mobile-app.md` and `ux-parity.md` say what is true; `reader-behaviours.md` gains rows for notebooks and tables.

## Acceptance

- Pictures before and after item 1 of the same files in RelayBar and on iPhone and iPad, light and dark, with no difference.
- A test per app that every viewer value is handled at each site, by an exhaustive switch and not a default.
- RelayBar: a notebook shows its cells and outputs and a CSV shows a table, from this Mac and from a host; with the plugin off each reads as text. Pictures of both.
- Find in a Markdown file counts and steps as before in both apps; the existing find tests pass unchanged.
- `./scripts/test.sh all` passes and `./scripts/test.sh parity` reports 0 rows to fix.
- The installed RelayBar: the interface check exits 0 with no row failed, and a real notebook and a real CSV are opened in it.
