# Task 119 — What loads or changes on screen moves smoothly

Status: Proposed

## Outcome

When a file loads, or a part of the window appears, leaves or changes size, it moves from one state to the next instead of cutting. RelayBar and the mobile app on iPhone and iPad use one set of timings. The owner asked for this on 2026-12-08 ("more smooth animation, for example loading files") and was shown the timings below as a mock the same day.

## Evidence

Read from the sources on 2026-12-08:

- Six animation call sites exist in all, none in the reader on either platform, and there is no shared timing. Reduce Motion is read in four separate places.
- Choosing a document hides the old page at once, shows a spinner at once and snaps the new page in when WebKit commits (`DocumentPreview.swift`, `showingSelection`). A quick local load flashes the spinner.
- Choosing an image replaces the old one with a spinner, then the new image appears and the stage changes size in the same frame (`MainWorkspace.swift`, `LoadedImageView`, `StageLayout`).
- Thumbnails in Icons draw an empty well, then the picture (`ContactSheetWorkspace.swift`, `ThumbnailCard`).
- The find bar, the folders column, the details rail, the operation strip and the error strip are inserted and removed, and the page jumps to fit. Notices, Open Quickly, the Comment button and the editor card appear and go in one frame.
- In a page, the scroll to a heading, to a comment's passage and to a find match is instant, and the mark shown after Save is switched on and off.
- On mobile a Markdown page shows its top and then jumps to the reading position; an image appears from nothing; Go to and search overlays appear in one frame.

## Delivery Boundary

Included: the file window, the popover's rows and editor, and the mobile reader, as listed under Work.

Excluded: sheets, popovers, alerts, full screen and navigation pushes, which keep the system's motion; the Plugins map, which keeps its own and only takes the shared timings; row-by-row movement in the folder tree and the search results, which are rebuilt whole; any new ornament (no bounce, no shimmer, no parallax). Nothing may make a file take longer to appear.

## Work

1. **One definition.** `Packages/AppComposition` holds the timings: 0.12 s for a small change of state, 0.18 s for content replacing content or appearing, 0.24 s for a part that takes or gives up space, and 0.3 s of waiting before a spinner. What arrives eases out, what leaves eases in, what moves eases both ways. One reading of Reduce Motion serves SwiftUI, AppKit, UIKit and the page. The existing call sites use it.
2. **A file replaces another**, in RelayBar and the mobile app, for documents, images and a video's first frame. The name, kind and position in the top row change at once. The previous content stays until the new content can be shown, then the two cross-fade. If the new content is not ready after 0.3 s, the previous content fades out and the spinner, with its progress line and Cancel where there is one, fades in. A load quicker than that shows no spinner. An image's stage changes size with the 0.24 s timing. A mobile Markdown page is shown at its reading position, not at its top first.
3. **Thumbnails** fade in as each arrives, in Icons and wherever the mobile app shows them.
4. **Parts that take space** slide: the find bar, the folders column, the details rail, "On this page", the operation strip and the error strip. The page reflows with the move. "On this page" does not blink between files.
5. **Parts that float** fade with a small rise: notices, Open Quickly and its scrim, and the mobile Go to and search overlays. The Comment button and the editor card fade only, since their place follows the page. A notice does not jump when a strip appears under it.
6. **Small changes of state** take 0.12 s: selection and hover, the Rendered/Source and Files/Icons switches, a host's chevron turning as it expands, Show All and Show Less, rows filtering on the start page, the result list's height in Open Quickly, a tunnel's status glyph, and the popover's list giving way to its editor.
7. **The start page and the folder view** replace each other with the 0.18 s fade. If both cannot be alive at once without rebuilding the split view, the fade goes through the window's background: out in 0.12 s, in in 0.18 s.
8. **In the page.** The scroll to a heading and to a comment's passage is smooth. Stepping through find matches stays instant while the match is in view and is smooth when it is not. The mark after Save fades in and out.
9. **Reduce Motion.** Fades stay. Nothing slides, rises or scrolls by itself, in the app or in the page.
10. **Tests and the check.** Picture tests and the interface check wait for motion to settle or run with it off, by one switch. New tests: a quick load shows no spinner and keeps the old content until the swap; a slow load shows the spinner after the wait; Reduce Motion removes movement and keeps fades.
11. **Records.** A motion section in `docs/system-specs/shared/`, a row in `ux-parity.md`, and the rows of `reader-behaviours.md` this changes.

## Acceptance

- Frames recorded off screen, in the verification record as strips for both appearances: a local document replacing another (no empty frame, no spinner), a slow remote document (spinner after 0.3 s, then the fade), an image replacing an image, the find bar opening, the folders column closing, a notice arriving and leaving, thumbnails arriving.
- The same strips with Reduce Motion: no frame differs from its neighbours by position, only by opacity.
- The time from choosing a file to the first frame of its content is measured before and after for a local and a remote file, and is no longer after.
- The mobile app: the same strips from its picture harness for the reader, an image and the overlays; the device rows are added to `docs/verification/mobile-device-checklist.md`.
- The installed RelayBar: the interface check exits 0 with no row failed; the owner opens files in it.
- `./scripts/test.sh parity` reports 0 rows to fix.
