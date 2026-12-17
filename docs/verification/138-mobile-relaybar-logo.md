# Task 138 — RelayBar logo on iPhone and iPad

RelayBar Mobile 1.0.0 build 26, 13 December 2026. The development MacBook rendered the artwork and ran the tests. The two checkouts started at `43432a7d` on the synchronized feature branch. Test screenshots use the demo workspace.

## Artwork

The old iOS curve had visible gaps. The shared renderer now draws a continuous path for the three mobile icon appearances and two transparent marks. Inspected the standard, dark and tinted artwork, and checked that each Home Screen source is 1024 × 1024 and opaque. Compared the previous Mac generator with the new default output under `.build/138/render/`. All 11 files were byte-identical.

The paired Mac built a development-signed Release configuration. The signature passed strict verification, the profile included the Duo and the app contained the phone and tablet icons and both MobileUI marks.

## Interface

The first interaction checks passed even though the screenshots showed a blank space. SwiftUI had looked for an asset catalog entry while SwiftPM had packaged the images as PNGs. The app now decodes the bundled PNGs directly. The header test checks for blue pixels at the leading edge, reads the host and connection state, taps the logo area to open Hosts, and checks the version in Settings.

The light iPad and dark iPhone header tests passed in `padVisible.xcresult` and `phoneVisible.xcresult`. Reviewed the Home, Start and Hosts screenshots under `.build/138/`. The status indicator stayed separate from the logo.

The second pass switched appearances. `phoneFinal.xcresult` passed first connection, media Home and the logo check. `padFinal.xcresult` passed the logo check, media Home across compact and expanded widths and the landscape folder test. The 867 × 611 point workspace retained toolbar alignment within two points. Reviewed the light first connection and Home and the dark expanded folder. The existing iPhone 17e and iPad Pro 11-inch (M5) simulators ran iOS 27.2 and returned to their original light appearance and shutdown state.

## Other checks

On the development MacBook, `mobile.log` recorded 22 script tests, 9 XCTest cases, 203 Swift Testing cases and 11 WebKit checks passing. Parity covered all 36 fixtures. `git diff --check` passed. No Mac application bundle or published release changed.

Physical icon appearance and launch still require a device check.
