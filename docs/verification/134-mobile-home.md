# Task 134 — Mobile Home

RelayBar Mobile 1.0.0 (23), 13 December 2026. All compilation and tests ran on the development MacBook with Xcode 27.2. Both workspaces started at `43432a7d` on the synchronized development branch. The Mac app did not change for this task.

## Visual review

- The iPhone Duo simulator on iOS 27.2 (24B91016s) reported 1398 × 2034 pixels at 3× for its cover. The system strip leaves 382 points of usable width. With a long demo host, several deeply nested videos and no pins, the dark screen showed the host once, Search, VNC and Settings together, a single Play video action and five recent rows. The location bar no longer obscured the list. The light screen showed the saved heading, excerpt, pinned places, changed dot and image position. At the largest accessibility size the toolbar moved below the host.
- For the inner screen, the simulator reported 2007 × 2853 pixels at 3×. The simulator-only resize harness on an iPad Pro 11-inch (M5) exercised the corresponding 669 × 951 window and the compact 382 × 678 window within one session. Inspected both appearances and the full iPad window. The shortcuts share a row when there are no pins or sites. The recent grid aligns each row even when only one file has an excerpt.
- The demo uses synthetic filenames, paths and host names. The media check verifies the presentation and route controls. It does not stream a real video. Physical hardware and actual hinge motion were outside the simulator check.

## Checks

- The mobile script passed 22 script tests, 9 XCTest cases, 201 Swift Testing cases including loopback OpenSSH, and 11 WebKit checks. Parity passed all 36 fixtures with zero outstanding rows. The working diff passed whitespace checks.
- On the Duo cover and iPhone 17e, Media Home, Continue and VNC passed on each device. Each run checked the host, Settings and VNC targets, the relative position of Open Location, single filename labels, row height, Show All, opening Home folder, Back, the location field, the VNC form and dismissal after connection refusal. The Duo reader attachment shows Results at the top of the reopened report.
- On iPad, the same three cases and the compact workspace restoration case passed. The media case switched between the inner and cover window sizes. The restoration case kept the document and website while resizing.
- Results on the development MacBook live in `.build/134/` under `duo23.xcresult`, `phone23.xcresult`, `grid23.xcresult` and `mobile-grid.log`. Pictures include `Duo-Home.png`, `Duo-Reading.png`, `cover-large.png`, `Unfolded.png`, `Unfolded-reading.png` and `Expanded.png`.

The temporary Duo simulator was removed after testing.
