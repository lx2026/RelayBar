# Task 129 — First connection on iPhone and iPad

## Physical iPhones, 2026-12-12

The Duo and 16 Pro Max both reported RelayBar 1.0.0 (16) after installation. The Release bundle passed strict signature verification. The UI test uses `--demo-empty`, a temporary library and a local fixture. It never submits credentials, connects to a real SSH server or changes the owner’s saved hosts.

- On the Duo cover screen, the first run showed a rectangular edge around the blue artwork. The revised screen uses a feathered warm glow, a neutral Continue button and a pine and sand landscape. On build 15 both physical phones displayed the revised artwork in dark mode and opened Settings and Connection examples. The Duo capture showed the gear 16 points from the top, the address field and Continue inside the 382-point content width, clear of the right-hand system rail. Captures are under `.build/129/physical2pics/` and `.build/129/max1pics/`.
- The keyboard briefly disappeared while XCTest entered text. The recording showed Continue moving under the tap. The original validation check failed on both devices. Build 16 keeps the field and button in place for the duration of keyboard focus and checks the button position before and after typing.

On build 16 the same first-connection test passed on the physical Duo (30.672 s) and physical 16 Pro Max (33.004 s), both on iOS 27.2.1. It opened and closed the examples and Settings, checked that Continue moved no more than two points when typing, rejected an invalid address, cleared the error, requested a username for a bare host, enabled Check host key after entry and returned to the same host on Cancel. The Duo was on its cover screen. Both phones still reported build 16 after the test. No real host was contacted. The final captures show the same palette and a reachable username field, Check host key and Cancel above the keyboard. See `.build/129/physical3.log`, `max2.log`, `physical3pics/` and `max2pics/`.

## Layout coverage

The gallery rendered phone, Duo cover, wide and iPad layouts in both appearances. With the largest accessibility size the illustration yields to the field and Continue. The guidance can scroll. See `.build/129/gallery/`. The gallery substitutes SwiftUI text for native text entry and an opaque fallback for glass.

Layout tests used asymmetric book and tabletop divisions and a reduced area above the keyboard. They checked both sides of the division, the narrow display, wide layout and the saved host list. These are geometric checks. This run did not exercise a live hinge transition or a real Tailscale login.

The 15 focused mobile package tests passed on the Mac with warnings treated as errors, including address handling, saved-host removal and workspace layout. See `.build/129/core2.log`. Parity covered 36 of 36 fixtures with 72 rows and none outstanding. The Duo simulator booted but the initial capture did not specify a display. A fallback single-screen simulator was shut down before its test connected when both physical devices became available. Both simulators returned to Shutdown. Neither simulator run counts as an interaction pass.
