# Task 118 — A PDF opens in the reader

Status: Implemented; installed as RelayBar 2.0.0 (44) on 2026-12-08. Asked for by the owner on 2026-12-08 ("build phase 5 too"). The owner first agreed to what Delivery Boundary leaves out and then withdrew that agreement the same day, 2026-12-08; [Task 120](120-a-new-capability-is-a-small-plugin.md) builds it. The interface check has not run on this build, nothing was tried in the installed app, and the mobile app is on no device.

## Outcome

In RelayBar and in the mobile app on iPhone and iPad, choosing a PDF shows it: pages that scroll and zoom, the page number, find through the same find bar, and the document's outline where "On this page" is. Today RelayBar says "No text preview." and the mobile app says "No preview for this format."

## Delivery Boundary

Included: PDFs in a folder on this Mac and on a host in RelayBar; PDFs on a host in the mobile app; both appearances; full screen on the Mac.

Left out, and why:

- **Comments on a PDF.** A comment is anchored to text in a page of HTML; a PDF has none. The Comments button is not offered for a PDF.
- **A PDF's text in file search on a host.** Host search runs on the host, and the mobile app indexes only text files it has read; either would have to fetch every PDF whole. RelayBar does search the text of PDFs in a folder on this Mac.
- **A first-page thumbnail for a PDF on a host.** Each would fetch the whole file. A PDF on a host shows a PDF glyph in tiles and rows; a PDF on this Mac shows its first page.

Also not included: editing, annotations, filling forms, and printing beyond what Open in Default App gives.

## Work

Built on Task 116's viewer value and find contract.

1. **One reader of PDFs** in `Packages/AppComposition`, on PDFKit, the same on both platforms: open from a file or from bytes, page count, outline, find (count, step, marks), a page's text, the first page as an image, and whether the document is locked. Tested off screen with small PDFs made in the tests.
2. **A `pdf` viewer value** in each app, with one view each over `PDFView`: continuous pages, pinch and keyboard zoom, "Page N of M" where the page shows its position today, the app's page colours around the paper in both appearances. Arriving and leaving use Task 119's timings.
3. **Find** through the existing bar and keys, by the find contract. **Outline** in the "On this page" rail on the Mac and its counterpart on mobile; hidden when the PDF has none.
4. **Fetching.** A PDF is listed in the shared preview registry with its own limit of 100 MiB. On the Mac a host's PDF comes through the broker's download of originals and its disk cache, not the 10 MiB document path. On mobile it is read whole into the document cache, so it opens offline like other saved files. Over the limit, each app says so with the action it already offers for a file too large to show.
5. **A locked PDF** shows a message and the app's existing way out (Open in Default App; Share and Save to Files). No password field in this version.
6. **Kind.** A "PDF" kind chip and glyph in both apps, and the per-kind switch RelayBar's Settings gives every kind. Export Exact Copy…, Open in Default App, Share and Save to Files work as for any file, and are reachable on mobile, where today they are not for a PDF.
7. **Search text and first page on this Mac** (RelayBar only, see Delivery Boundary).
8. **Records.** Row 8.7 of `reader-behaviours.md`, new rows in `ux-parity.md`, `reader.md` and `mobile-app.md`. The host helper's generated sets keep PDF out of the documents that can carry comments.

## Acceptance

- Pictures in RelayBar (window and full screen) and on iPhone and iPad, light and dark: a PDF of several pages, find with a match marked, the outline, a locked PDF, a PDF over the limit.
- Tests: the reader of PDFs (pages, outline, find count and order, text, locked); each app's find bar stepping through a PDF's matches; a host PDF of 11 MiB opens and one over 100 MiB gives the message; a saved PDF opens offline on mobile.
- Choosing a Markdown file, then a PDF, then a video cross-fades as Task 119 describes, with no blank frame.
- `./scripts/test.sh all` passes and `./scripts/test.sh parity` reports 0 rows to fix; no row rests at `RelayBar only` or `Mobile only` except the two under Delivery Boundary, marked `Different on purpose` with the reason.
- The installed RelayBar: the interface check exits 0 with no row failed, and a real PDF from this Mac and one from a live host are opened, searched and scrolled in it.
- The mobile app on a device or, failing that, named as unproven on a device.
