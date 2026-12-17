# Task 155 — Mobile navigation and Mac setup

These tests cover mobile build 33. [Design guidance](../designs/mobile-navigation.md) · [Simulator comparison](../designs/media/155/mobile-build-33.html) · [Mac setup](../guides/mac-screen-sharing.html)

## Scope

The test builds use the same mobile sources as build 33.

## Setup and reach

- The [illustrated guide](../guides/mac-screen-sharing.html) branches into the mobile and Mac workflows after the two Sharing preferences and account checks. The overview is a separate SVG. The step drawings use inline SVG. The walkthrough was checked at 320, 390, 690 and 1010 CSS pixels. The text and diagrams fit without horizontal scrolling.
- The native guide uses the same three steps on each device, with selectable example text, a disclosure for common problems and a system Back action. The example host is inert. The guide neither reads Mac settings nor initiates a connection.
- Synthetic data keeps names, addresses and documents out of the user's account. The images in the build comparison are simulator captures. The [earlier study](../designs/media/155/top-bars.html) uses a separate SwiftUI prototype with sample data.
- The enabled Connect button on iPhone and Continue on iPad and Duo measured RGB (35, 85, 165) with white text, about 7.2∶1 using sRGB relative luminance. In dark mode, the iPhone Connect button measured RGB (153, 188, 250) with ink (37, 40, 35), about 7.8∶1. A separate launch outside XCTest produced the same colors for Continue. With Increase Contrast enabled, the rendered iPhone Continue action measured about 7.1∶1 in light mode and 7.4∶1 in dark mode. The fixture restored the original display settings, removed the test app and shut down the simulator. App-drawn controls have a 44 pt minimum hit target. A system toolbar can expose the smaller symbol to accessibility. Checking a symbol frame alone cannot establish its tap area.

## Automated evidence

The iOS 27.2 simulators ran a separate test bundle so the existing RelayBar app and data stayed in place. Each run had a deadline, a dedicated log and an Xcode result bundle. Build products, full captures and logs stay under `.build/147` and `.build/155`. A failure was retained even after a successful retry.

- **Shared package.** `./scripts/test.sh --stage shared` passed 309 tests. Four optional cases were skipped, `testCaptureReferenceDocuments`, `testMeasureRenderAndLayout`, `testWritesComposerSnapshots` and `testWritesMobilePluginSnapshots`.
- **Mobile package.** With the final large-text header and search changes, `mobile33x` passed 32 script tests, 214 Swift Testing cases and nine XCTest cases. They cover a keyboard appearing in a two-column layout, temporarily collapsed panes, local OpenSSH, saved login boundaries and distinguishing a local sample from a port 5900 forward.
- **WebKit.** `./scripts/test.sh --stage webkit` and the combined `mobile33x` run both passed 11 local checks, including private TLS with a subresource and web socket, rejection of a changed certificate, website permission and preview isolation.
- **Parity.** `./scripts/test.sh parity` reported 82 rows, 36 of 36 shared fixture cases and zero rows to fix.
- **iPhone.** The first full run passed all 12 UI tests. The six focused tests in `phone-33i` passed, including correcting a refused username, checking the enabled dark button and reconnecting after saving a login. First setup opened the guide and returned to the address field. An address containing a path prompted for host trust and opened the requested folder. Sorting, filtering and clearing the filter passed. With Accessibility Large text, the synthetic SSH password prompt focused its field. Pressing Go opened the requested folder with Keep on this device off. The compact Reader passed outline navigation with full, reduced and disabled motion. Opening and leaving the offline sample returned to Hosts. Cancelling a live exit preserved keyboard input and sending Control-Space. The VNC fixture covered rejection, cancellation, saved reuse, one-time replacement and forgetting. The DCV fixture covered bookmarking, removal, the guide and returning to Add SSH Host without a live EC2 server. Accessibility Large stacked labels above values. Right-to-left setup moved Close to the other side.
- **Duo.** The unfolded simulator showed one host switcher and Settings in the pinned sidebar. Home and the Reader gesture passed. The side toolbar switched from Search and Screen to the current document’s controls. On the cover, the first folder address, sorting and filtering passed. A draft with a different port and username survived switching between Files and both Screen services. With the revised card, all four `duo-33f` cover tests passed, including the two paths through the Mac guide, folder tools, the media card and DCV before SSH. On Home, Search, Screen and Settings cleared the content column and their centers were at least 44 pt apart. The cover and inner display were exercised separately.
- **iPad.** Expanded folder alignment, the Home bar, restoring the Screen draft and the large-text and cover-width layout fixtures passed. The latter two use a sized iPad window and cannot certify a physical hinge. In-session editing and cancelling exit passed. The saved Mac login test passed after allowing for the system password offer to use an alert on iPad and a sheet on iPhone. The test declines the system offer and exercises the app’s own storage. Run `pad-33i` passed the username sheet with the action above the keyboard, the large-text password and Return path, split restoration after changing width and Reader divider movement. The typed port test exposed an inconsistent frame measurement, described below.

## Home and accessibility review

The [comparison](../designs/media/155/mobile-build-33.html) includes 46 native simulator captures in 27 views. The development captures use synthetic host names, files and addresses. All views opened at 320, 365 and 728 CSS pixels with working image enlargement, 44 px navigation controls and no horizontal overflow.

The iPad Recent card now displays both lines of “Side-by-side comparison” above the file location. On iPhone both sample websites fit below Recent. On Duo the shared card uses the same file-type icon, heading and location. In `pad-33l`, the cover and expanded layouts, stacked large-text view, return from Home to a document and both ⌘K and ⌘O passed. Each shortcut focused the search field and accepted “report” before cancellation.

### Empty fields and large text

The initial native placeholder looked pale even on an opaque white card. The added screenshot assertion on the old app in `phone-33hint` failed in both appearances. After adopting the secondary text color, all nine `phone-33n` cases passed. A second measurement used the unscaled captures of the empty fields.

| Hint | Initial contrast | Updated contrast |
| --- | ---: | ---: |
| Mac password, light | 1.72∶1 | 6.76∶1 |
| Mac password, dark | 2.32∶1 | 6.09∶1 |
| DCV host or HTTPS URL, light | 1.72∶1 | 6.76∶1 |
| DCV optional name, light | 1.72∶1 | 6.76∶1 |

`ScreenFlowTests` checks a minimum of 4.5∶1 using the rendered field and action screenshots. It checks both appearances for the password and Connect, and the current appearance for the DCV address. With the largest accessibility text size on iPhone, the card grew, kept the heading and filename in its accessible label and stayed within the window. The time appeared on a separate line and the decorative arrow yielded its space to the text. The app returned to the initial light appearance with Increase Contrast off. A fresh boot confirmed both settings.

### Broader accessibility diagnostic

The full Xcode diagnostic **reported issues**. These are counts of warnings across the six sample screens, including content outside the visible scroll area. They are separate from the interaction tests.

| Run | Contrast | Font scaling | Possible clipping | Text detection | Description |
| --- | ---: | ---: | ---: | ---: | ---: |
| iPhone before the Home changes, `phone-33j` | 5 | 7 | 3 | 5 | 1 |
| iPad before the Home changes, `pad-33j` | 12 | 12 | 5 | 5 | 1 |
| iPad after the Home changes, `pad-33l` | 11 | 8 | 3 | 5 | 0 |

- The local IP example now has a spoken address. The iPad description warning cleared. The same example, the search prompt and “Run monitor” were flagged for possible clipping at larger sizes. All three were legible at standard size.
- The captured iPad Screen action measured about 14.3∶1. Within the reading card, the Continue label, relative time and saved heading measured about 6.5∶1, 6.3∶1 and 6.2∶1 respectively. The iPhone Continue reading label measured about 6.5∶1. Both disabled actions on the iPad Screen forms measured about 6.1∶1. These estimates compare the foreground and background in each column of the captured label, taking the median across columns with ink. Native glass was retained. These spot checks only apply to the sampled appearances.
- In the scrolled Mac setup capture the four contrast reports point to step one, already above the visible content or behind the navigation bar. Two element crops contain no readable text. Check the guide at both scroll positions. The five text-detection warnings on Screen Sharing and Amazon DCV require a VoiceOver reading-order check.
- `MobileAccessibilityTests` checks hit regions, descriptions and traits on Welcome, Connection examples, Mac setup, Home, Screen Sharing and Amazon DCV. Geometry, keyboard use, text size and rendered contrast have separate checks. To repeat the broader diagnostic, open the same six sample screens in Accessibility Inspector and run all audit categories. The raw Xcode reports and captures stay in `.build/147`.

## Port entry

The original iPhone keyboard toolbar showed Next and Done without a software keyboard and logged an invalid frame dimension when editing the port. Putting the toolbar actions in one stack in `phone-33o` reproduced the problem. Removing the accessory while retaining the number pad in `phone-33p` cleared the warning. The rejection and cancellation test still passed.

Screen Sharing, DCV via SSH and the website picker now use the system keyboard with digits and a native Next or Go key. In `phone-33q`, changing the Screen Sharing port to 5909 and pressing Return moved focus to Username. Both the edited username and port survived reopening from Files and switching between Screen Sharing and Amazon DCV.

The iPhone rejection and cancellation case passed on the new keyboard as well. Neither iPhone case logged an invalid frame warning. The iPhone captures show the field focus without a software keyboard or a detached toolbar.

`pad-33q` passed eight of nine tests. The website picker kept 65536 on screen after Return, accepted 6006 and opened the learning rate chart beside the report. The iPad also passed the largest text setting on Start, the two search shortcuts, the first sign-in flow, cover and large text layout, six interaction audits and the Screen Sharing port and draft test.

The first DCV keyboard test expected Via SSH on a demo host. The ordinary demo intentionally has no private route, so it failed before typing. The simulator can now opt into just this form with `--demo-host --demo-dcv-form`. A real private desktop still requires a route. In `pad-33s`, Return on 8443 moved to Session ID. Typing `work` left the setup open, and adding a period to the port disabled Open over SSH and showed the allowed range. No DCV server was contacted.

On the Duo cover in `duo-33q` and on iPhone in `phone-33u`, pressing Return from the default DCV port 8443 advanced to Session without connecting. Adding a period to the port disabled Open over SSH and kept the session value. All six tests in `phone-33u` passed. The additional routes checked sorting and filtering from a first address, Back from a website, the host switcher and Settings, recovery after a rejected desktop connection, and the largest text size on Home.

## Timeout fixture during mobile verification

On this Mac, `mobile33n` stopped in the script suite before building the mobile package. The cleanup test used a 20-second sleep in an unrelated process. That process exited normally before the survival assertion. The script suite took 101.9 seconds. In a separate timing check, one process listing exceeded its four-second deadline and returned after 17.4 seconds.

The unrelated process now reads a test-owned pipe until the assertion finishes. Timeout cleanup requests short names for the current user, then checks session IDs before signalling workers. The launcher and its separately grouped worker retain a fallback alarm. All 32 script tests passed in `scripts33n` in 14.7 seconds. Three repetitions of each timeout test passed in `cleanup33n`, including the case where the launcher had already exited. The mobile package and WebKit ran independently in `mobilepkg33n` and `webkit33n`. On the combined rerun, `mobile33q` passed all 32 script tests in 15.5 seconds, all 223 mobile package tests and all 11 WebKit checks. `shared33q` passed 309 tests with the four optional skips listed above. These are local checks.

## What the first runs caught

- Re-centering the two-column welcome after the keyboard changed height moved Continue by 12 pt. The form now takes its starting position from column width while there is room for the full form. Short panes retain scrolling. The original two-point UI tolerance is unchanged.
- A narrow reader put Open beside reader in Document actions. The split test had been looking only in the toolbar. It now uses the visible control or opens the menu and verifies the second page and return to the reader.
- In one booted Duo simulator, XCTest alternated between a 466 × 678 cover and a 951 × 669 inner window. It reported non-hittable controls and a stalled demo connection. A clean temporary device on the same installed runtime completed the folder and draft tests. The isolated run also exposed a distinct test assumption that Back was always inside the navigation title. On the Duo cover it sits on the rail. The updated navigation helper uses the system Back button in either placement. The existing Duo stayed in place.
- In `duo-33q`, the folder changed to name order, but the menu stayed open after the filter tap. The failure snapshot had a selected Name item and a Filter by name button. The test now waits for the original menu to disappear, checks the reordered files, waits for the selected sort and a tappable filter action, then taps once. It requires the menu to close and the filter field to accept input. It also checks the file list after typing and clearing the filter. The complete route passed twice in a row on the same fresh Duo cover in `duo-33u`. The reviewed capture showed the field focused above the keyboard.
- The first Increase Contrast measurement matched a directory name containing the word “contrast” on a blank launch frame. That result was discarded. `phone-33hc` waited for pixel dimensions, a visible blue button and a numeric contrast of at least 4.5 in both appearances. The full captures were also inspected.
- The initial dark-appearance test passed while the capture was light. The launch argument had no effect on this simulator. Asserting the actual pixels then caught a second light capture when the XCTest device setting reported dark. Running the app directly in each simulator appearance confirmed the two Continue colors above. Switching appearance with the sign-in window already visible then passed the pixel check for Connect. An XCTest teardown block restores the previous setting even when an assertion fails.
- The saved website test tapped the first “Run monitor” in the accessibility hierarchy at (132, 463), the sidebar row behind the sheet. The row in the sheet was centered at (417, 609). The covered workspace is now hidden from accessibility while the sheet is open. The test checks for exactly one destination before tapping it. The typed port path opened the chart and returned to the report on a separate traced run. Temporary event tracing was removed.
- In `pad-33i`, the website sheet adjusted its origin while the test was measuring the vertical gap. The input and Open moved from y = 224 and 320 to y = 394 and 490 together. Two successive XCTest frame requests landed on either side of the move, yielding a spurious 170 pt change in spacing. The geometry check now reads all three controls from one accessibility snapshot. It still allows 2 pt and checks for overlap. In `pad-33j`, `testDrawerAndWebsiteBesideReader` passed. It rejected 65536, opened 6006 beside the reader, found the learning rate chart, closed it and returned to the report. The separate accessibility audits in that run reported issues.
- On the large-text iPad password route, XCTest waited 60 seconds for its animation callback after the main run loop had already reported idle. A simultaneous simulator capture showed the requested folder. The test finished within its own time limit and the next case ran normally.
- A sample session previously exposed a fixture hostname and implied it had an SSH connection. The bundled desktop now has an explicit sample flag and a consistent title. A fixed port by itself does not identify a sample.

## Largest iPad text and sidebar

The `pad-33q` screenshot showed that the original 44 pt header could let Screen cover the top of Search. The original geometry test compared Screen with the reading card only. The updated test also measures the title and the Screen button against Search, requires at least 8 pt between the button and field and checks a minimum 44 pt target. In `pad-33t` all seven tests passed, including resizing the reader, keyboard shortcuts, the public actions on Home, opening a website, and the accessibility size and compact width fixtures. The largest text capture showed a single-line connection state and both four-digit ports intact. The last partially visible sidebar row extended below its rounded surface.

The sidebar now clips scrolling content to its rounded edge and uses that shape for taps. In `pad-33u` all three follow-up cases passed. The final large-text capture shows the next row ending at the sidebar edge and a smaller plus beside Open a port. The normal-size capture still shows the Screen label and a two-line filename. The tests also exercised the drawer, the chart beside the report and the interaction audits for Start, Screen Sharing and Amazon DCV.

In `phone-33x` all four follow-ups passed. At the largest text size the host mark and chevron line up with the name. The account and connection state use the full width under it. The search button went from three lines to two, leaving the folder name visible below the current document. The accessibility label retained the full path, port and host guidance. At ordinary size the host switcher, its Route mark and the longer hint remained in place. The same run passed the interaction audits and the empty-field and Connect checks in dark mode. The simulator returned to light appearance.

## Appearance and text direction

In `pad-33v`, the right-to-left setup put Close on the right, and the large-text form stacked the labels and replaced the segmented control with a menu. Both tests passed. The dark-mode test failed. XCTest reported dark appearance before launch, but the saved image showed the entire light sign-in form. The fixture now opens the form first, requests dark mode and waits up to eight seconds for a dark field background before checking the 4.5∶1 contrast requirement. A light capture still fails. In `pad-33w` the dark-mode checks passed for the empty password field and the enabled Connect button. The capture showed the dark card in the window and light-blue button with dark text after entry. The fixture verified that the iPad returned to light appearance. The same run checked the host switcher's accessible value and minimum height in the largest-text layout.

The Duo cover in `duo-33v` passed the largest-text Home layout, the three Screen interaction audits, the large-text sign-in form and right-to-left setup. Search and Screen kept their centers aligned on the rail and separated by at least 44 pt. The dark-mode test timed out waiting for the password field to change. The last recorded video frame was light and preceded the request. In `duo-33w`, starting in dark appearance gave a dark form. The rendered password hint and enabled Connect button both passed the contrast check. The two Xcode captures are in the comparison. A separate attempt to take a simulator screenshot without a display ID was refused because Duo has two displays.

In `duo-33x`, the cover (display 1, 1398 × 2034 pixels) switched from light to dark and back with the first address screen open. The same Continue button measured 7.2∶1, 7.8∶1 and 7.2∶1 in successive captures. A separate XCTest started in light appearance, opened Screen Sharing and switched to dark with the form visible. Both the simulator captures and the Xcode attachments show a dark password field and a light blue Connect button with dark lettering after entry. Both contrast checks passed. The simulator returned to light appearance after the test. The earlier timeout remains unexplained.

## Simulator cleanup

Temporary simulator IDs were recorded locally. Temporary devices were removed and existing simulators preserved.

## Release configuration

`release33` and the final `release33x` built the standard unsigned iOS Release app for arm64. The bundle contains the BigInt license. Its identifier is `com.lx2026.RelayBar.ios`, version 1.0.0 (33), minimum OS 27.0, device families 1 and 2. Neither simulator login switch appears in the executable. The upload and publishing steps were not run.

## Phone testing

A development-signed test build launched the sample. UI automation timed out before the test ran.

## Duo installation

The signed update passed verification and launched without demo arguments. The iPad installation remains unverified.

## Remaining physical review

Use the [device checklist](mobile-device-checklist.md) to check thumb reach with both hands, a live fold and unfold, VoiceOver order, physical keyboard routing and a real remote sign-in on the intended devices. A screenshot cannot validate comfort or a hardware focus transition. The public guide has not been deployed. The task remains active until its outstanding acceptance checks have evidence.
