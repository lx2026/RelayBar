# Task 135 — Duo side toolbar

RelayBar Mobile 1.0.0 build 24, 13 December 2026. The source and tests were built on the development MacBook with Xcode 27.2. Both checkouts started at `43432a7d` on the synchronized feature branch. This change affects the mobile workspace only.

## Duo cover

The iOS 27.2 Duo simulator (24B91016s) used its 466 × 678 point cover, with 382 points available for content. The first capture showed that the system moved only the viewer by default. Giving each action a vertical placement preference put all three in a single group below the status indicators. Reviewed dark and light mode and the largest accessibility text size. The controls stayed clear of the host, the last file, and Recent.

- Media Home verified that the three centers align outside the file column and have at least 44 points of vertical separation. Settings opened and closed. Show All revealed the older files. Home folder added Back above the group. Back returned to Home and disappeared.
- Search opened the path, port or host field. Cancel restored the controls. VNC opened the form at port 5900 and returned after the demo host refused a connection. The tests tapped 20 points to the left of center on each tool and on both types of Back. The accessibility frames can describe just the symbol.
- Continue opened the report at Results. The filename and its parent share the reader header. Entering `:6006` opened the demo website and Back returned to Home. A separate WebKit test used two local pages to verify that Back consumes history only for the selected website.
- All screenshot data was synthetic. A physical Duo, hinge motion and a live remote desktop were outside this cover check.

## Other layouts

The existing iPhone 17e simulator passed Media Home, Continue, website navigation and VNC. The normal iPhone header and location field remained in place.

The existing iPad Pro 11-inch (M5) passed Media Home, Continue, VNC, the drawer and website beside the reader, and compact workspace restoration. The resize fixture switched between 669 × 951 and 382 × 678 point windows without a system side strip. Both pages survived resizing. The expanded workspace retained its inline search field.

After the first folder capture showed Home twice, the compact side layout began the trail with the connection indicator and short host instead. Rechecked all four cover cases and the iPhone Media Home case with that change. The final folder and reader screenshots show the extra space below the content and Back above Search.

The results are in `.build/135/` on the development MacBook. The UI bundles are `duo-final.xcresult`, `phone24.xcresult`, `phone-final.xcresult` and `pad24.xcresult`. Screenshots include `Duo-Dark.png`, `Duo-Light.png`, `Duo-Large.png`, `duo-final-folder.png`, `duo-final-reader.png` and `duo-final-website.png`.

## Checks and cleanup

- The first mobile run overlapped three simulators and failed in the five-second loopback VNC fixture. With all simulators shut down the full rerun passed with the same timeout. The log in `.build/135/mobile-final.log` records 22 script tests, 9 XCTest cases, 202 Swift Testing cases including OpenSSH and website history, and 11 WebKit checks. The earlier failure remains in `.build/135/mobile.log`.
- Parity covered all 36 fixtures with zero rows to fix. The working diff passed `git diff --check`.
- The temporary Duo simulator was removed after testing.
