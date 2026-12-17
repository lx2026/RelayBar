# Task 139 — Swipe up for Home

13 December 2026. Both working copies started at `43432a7d` on the synchronized feature branch. The development MacBook ran the tests. The paired Mac handled development signing and wireless install. Screenshots and test bundles under `.build/139/` use demo content.

## Reading and navigation

- On the Duo cover, `cover1` passed Continue, the compact outline with full, reduced and disabled motion, media Home and the reader gesture in light mode. In dark mode, `cover2` passed website Back, VNC connection and dismissal, and the reader gesture.
- The first HTML confirmation used a popover that omitted the Cancel button on Duo. A native alert now shows the host, scope and an explicit Cancel. The dark Duo run `cover3` and the light iPhone 17e run `phone1` both passed all three tests. Search opened a demo HTML file, the alert canceled, granted and revoked internet access, and the menu returned to blocked. The media test checked folder navigation, Back and Settings.
- Scrolling the report shrank the bar without opening Home. Swiping up on the minimized control and down on the grabber returned the same text within three points of its original position. Tapping each control worked too. Document actions opened Find in Document and omitted Open Location. Reviewed the reader, minimized control, temporary Home, menu, folder, HTML preview and permission alert screenshots.

## Expanded workspace

The existing iPad Pro 11-inch (M5) simulator passed resizing with both pages restored, opening a website beside the reader, header and expanded folder checks in `pad1`. The 867 × 611 point fixture exercised the inner layout in a simulator window. The side-layout override selects the app layout while iPadOS still places its own toolbar horizontally. The physical hinge and a native unfolded pose remain unverified.

In `pad2`, the Home button appeared in the right place but inherited the entire reading pane’s accessibility frame. The new size assertion caught the same 611-point target in `pad3`. The pane and the bar now contain their accessibility children separately and the button has a capsule accessibility shape. In `pad4`, the target stayed under 80 points high, a tap opened Home, the grabber dismissed it, the sidebar hid and reopened and the notes folder opened. Reviewed the three screenshots. The cover gesture passed again in `cover4`.

## Checks and cleanup

The simulators used the existing runtime where supported. The temporary simulator was removed.

`./scripts/test.sh mobile` exited 0 in `mobile28.log` with 22 script tests, 9 XCTest cases, 205 Swift Testing cases including OpenSSH Continue, and 11 WebKit and loopback checks. Internet-enabled previews still blocked private services. `./scripts/test.sh parity` covered 36 of 36 fixtures with 0 rows to fix. The existing Mac VNC password task stays open. `git diff --check` passed in both checkouts.

The signed build was installed on a Duo.
