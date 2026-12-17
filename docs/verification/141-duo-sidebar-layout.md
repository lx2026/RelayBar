# Task 141 — Duo layout with the sidebar hidden

13 December 2026. Mobile builds 29 and 30. Both checkouts started at `9ef58769` on the synchronized feature branch. All tests ran on the development MacBook. Results and demo screenshots are under `.build/141/`.

## Reproduction

With the sidebar closed the previous layout reserved a 48-point row above the reader and a 44-point row above Home. The Home column stopped at 650 points. In the original simulator run the navigation bar ended at y = 203.5 and the web view started at y = 251.5. The test stopped when the overlaid Show sidebar button failed its hit test.

## Expanded layout

The existing iPad Pro 11-inch (M5) simulator ran iOS 27.2. The 867 × 611 point demo window exercises the app's side layout. iPadOS draws the system toolbar horizontally in this fixture.

- The reader widened with the sidebar hidden and kept its top edge and height within two points. The test measures the web viewport because the outer accessibility element can report the floating control's frame.
- Both the temporary Home overlay and the main Home page filled the pane with centered content. Back returned to Home. Show sidebar reopened the sidebar and Notes opened the expected folder.
- The floating sidebar, website beside the reader, folder alignment, host header and restoring both pages after resizing passed.
- The expanded reader and both Home views passed in light and dark appearances. Reviewed the screenshots from `after`, `wide` and `dark`. Returned the iPad to light appearance and shut it down. No simulator or runtime was created or removed.

## Build 30

The expanded window used a full-width last-file action and two columns with matching heading baselines. The cover used a single column. With no pinned places the cover showed Home folder by itself. The first cover test incorrectly looked for a Places heading in that state. The corrected test checked that the single row was reachable, that Recent followed it and that widening the window restored the columns.

In the dark run, all three tests passed. Reviewed the 867 × 611 and 382 × 678 point screenshots under `polish/`. The list groups have 24-point continuous corners. The 40-point thumbnails have 12-point corners at a 12-point inset. The last-file card and its symbol use 28- and 16-point corners. XXX Large text stacked the host under Home and returned the lists to a single column.

All six light-mode cases passed. The three layout tests repeated the dark run. The other three checked regular iPad media navigation, folder alignment and the host header. Reviewed the wide, cover and large-text Home screenshots in light mode. The existing simulator returned to light appearance, Large text size and shutdown.

## Other checks

`./scripts/test.sh mobile` passed 22 script tests, 9 XCTest cases, 205 Swift Testing cases and 11 WebKit and loopback checks. `./scripts/test.sh parity` passed all 36 fixture cases with no rows to fix. `git diff --check` passed in both checkouts. The separate Mac VNC password task remains open.

## Still open

The physical Duo's vertical toolbar and folding transitions need a device check. This build has not been installed on the owner's Duo or published.
