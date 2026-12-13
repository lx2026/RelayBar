# Task 125 verification — Adaptive workspace and Liquid Glass

## Mobile 1.0.0 (4), 2026-12-11

The mobile app uses an isolated demo account for UI checks. The tests used Xcode 27.2 with two build jobs, reused the existing caches and ran one simulator at a time. No release was published.

### Physical iPad

All three selected Release tests passed on the 13-inch iPad Pro (M4), iPadOS 27.2.1 (24B156).

- Continue opened the evaluation report. The test collapsed the sidebar, scrolled, restored the sidebar and scrolled back. XCTest recorded 0.000 s of hitches and 0.000 ms/s in both measured iterations. This measurement covers the sidebar and scrolling sequence only.
- The test opened Run monitor alongside the reader and dragged the divider 100 points. Its final position was within 12 points of the requested move. Closing the website left the report accessible. A separate rotation test found the report and a usable Document actions button in landscape and portrait.
- Start opened the VNC form with port 5900, Remember in Keychain off and no remote control before connection. A refusal offered Try again. Close returned to the workspace. A live remote desktop and on-device password storage remain untested.
- Inspected dark-mode screenshots of Start, the reader and the login form. The location field, document tools, Open VNC and Connect were visible. This device run preceded the compact Home inset, the simulator-only resize fixture and the Duo fixes below.

### Simulator storage

The ordinary iOS 27.2 runtime (24B114) supports the existing iPhone and iPad models. The separate 27.2 build 24B91016s provides iPhone Duo. All ten original iOS simulator identifiers and names matched after the in-place upgrade. Xcode provided the Duo simulator. The old iOS 27.0 runtime (24A434) had no remaining devices. A dry run targeted only that image before removal. The runtime list then showed both 27.2 images and the unchanged visionOS 27.0 image, totaling 22.5 GB. All 12 original simulator identifiers, including the two visionOS devices, were present at the final check. The test simulators were shut down.

### iPhone and Duo

- On the migrated iPhone 18 Pro simulator with iOS 27.2, the evaluation report and its Document actions remained accessible through landscape and portrait. The compact VNC shortcut and the form, refusal, retry and dismissal test passed. The first compact shortcut was below the location bar. Moving it beside Home fixed the failed tap.
- On the iPhone Duo simulator with 24B91016s, Continue opened the evaluation report on the outer display. Open Location, Cancel, Open VNC, the login form, refusal and dismissal passed. Light-mode screenshots confirmed that the location bar, reader controls and Connect label were visible.
- Both automated rotation directions changed the reported device orientation. Neither produced an interface rotation on the Duo. The outer window remained 466 × 678 points and the reader stayed 382 points wide with its text and actions visible. The rotation check timed out. The sidebar check skipped on this compact display.
- The simulator reported a data migration failure on boot but could run the UI tests. Device Hub's pose controls were unavailable with the Mac locked. Testing display power independently left the inner display black and caused a simulator SpringBoard crash in the display configuration transformer. The original display settings were restored. The simulator restarted and the compact location and viewer test passed again. The follow-up below covers opening, partially folding and closing the simulator. Do not substitute display power commands for Device Hub's pose controls.

### Size changes and split restoration

All three UI tests passed on the migrated iPad Pro 11-inch (M5) simulator with iOS 27.2. The simulator-only `--demo-host --resize-demo` fixture switched one live SwiftUI scene between the regular workspace and a 382-point compact workspace.

- Continue opened the report. It remained readable when compact. Expanding brought back Open beside reader.
- Opening Run monitor beside the report and narrowing the window brought the active website forward. Expanding restored both headers, the report text and the divider. Closing the website made the split action available again. This first check covered selection and presentation. It did not assert that the demo charts were visible.
- Separate tests rotated the reader in both directions and exercised VNC login and dismissal. The fixture is excluded from physical device builds.

The initial mobile package run passed 194 Swift Testing checks on the Mac. The parity check covered 36 of 36 fixture cases across 68 rows with none to fix. The project and app property lists and `git diff --check` passed.

The layout tests cover compact Back and Forward, a focused secondary page, both fold directions with asymmetric margins, temporarily insufficient space, divider movement from a clamped starting position and accessible minimum widths. Fold margins were supplied as test geometry. The follow-up uses actual simulator pose changes. Physical iPhone hardware remains untested.

### Device Hub follow-up

After the Mac was unlocked, Device Hub controlled the original Duo simulator directly. The outer display rotated to landscape, the evaluation report remained at Results and Document actions opened Find in Document, Share file and Save to Files. The earlier result above records the limitation of the automated orientation request. Device Hub's Rotate Right control exercised the interface rotation.

Opening the Duo kept the report selected. Run monitor opened beside it. Partially Open put the report on the left in book orientation and above the website in tabletop orientation. The divider was absent while folded and returned to 45% when reopened at full width. Closing the Duo after a tap in the report showed the report. Closing it with Run monitor selected showed the website controls.

The first website-focused round trip exposed a blank web view after expanding. Both headers survived, which explains why the earlier toolbar assertion passed. A new check for the dashboard's learning rate text failed after re-expansion. Only attaching a website when its new container enters a window fixed the failure. The strengthened resize test passed on the open Duo in 35.592 seconds. It requires the website content before resizing, in the compact view and back in the split.

On the updated build, closing Duo with Run monitor selected kept both the loss and learning rate charts on the outer display. Opening restored both charts beside the report at Results. Rotating the open display showed the full Evaluation summary title and report.md below the narrow toolbar. Rotating while partially open kept both pages clear of the horizontal and vertical folds.

The first VNC form placed controls over the fold. After separating the host information from the login fields, the controls stayed to the right in book mode and below the fold in tabletop mode. Changing the port from 5900 to 5902 on the closed display, opening, rotating and closing preserved 5902. Inspected the password field, Remember in Keychain and Connect in light mode and in dark mode with Accessibility Medium text. Restored the simulator to light appearance and Large text.

Local captures in `.build/125-duo/` include `reopen-website.png` before the fix, `after-website.png` after reopening, `final-pose.png` in book mode and `login-{book,table,closed}-large.png` for the form. These checks used demo charts and no live VNC session. They do not measure frame pacing on Duo hardware. Reduce Motion and Reduce Transparency were not separately exercised in Device Hub.

### Final checks

- In book mode both Duo UI tests passed. The compact resize and chart restoration test took 35.677 seconds. The VNC form, connection refusal and dismissal test took 16.987 seconds. The first uses a simulated width change within the current pose. Device Hub exercised the actual pose transitions separately.
- The mobile package passed 194 Swift Testing checks and nine XCTest checks with compiler warnings treated as errors. All 18 server viewer tests passed on the Mac with disposable Keychain fixtures enabled.
- Parity, property list validation and `git diff --check` passed. The existing Duo simulator was shut down after testing. No simulators were created or deleted during this follow-up.
