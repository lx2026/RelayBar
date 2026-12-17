# Task 136 — Duo folders and saved VNC logins

RelayBar Mobile 1.0.0 build 25, 13 December 2026. Tests ran on the development MacBook. The checkouts started at `43432a7d` on the synchronized feature branch. Screenshots and logs under `.build/136/` use synthetic hosts and credentials.

## Folder and viewer

- On the existing iPad Pro 11-inch (M5) simulator, the 867 × 611 point landscape fixture matched the content area of the expanded Duo. The host switcher, sidebar toggle, navigation and folder buttons aligned within two points. Pin and Unpin worked. The breadcrumb, title, search and grid shared a leading edge. A file card with a three-line excerpt was under 180 points tall and showed its filename once.
- The first labeled form exposed a cursor placement issue when replacing 5900. The first tap now selects the number. The iPad rerun entered 5907 directly, connected, disconnected, closed the viewer and reopened it. Tapping Connect again without entering a password produced another desktop. Forget removed the entry. The next open returned to 5900 and the history button disappeared.
- The simulator-only test uses a classic VNC challenge over a synthetic stream and the simulator Keychain. The regular demo profile has no saved-login controls. The expanded layout check uses the existing iOS 27.2 runtime and a sized window. Physical hinge changes and a live VNC server remain untested.

## Automated checks

- `pad-final.xcresult` passed all four UI cases covering expanded folders, compact Home, refused connections and saved logins. Reviewed the light appearance in `pad-final-expanded-folder.png` and `pad-final-saved-vnc.png`.
- `phone25.xcresult` passed Home and the refused connection on the iPhone 17e. The initial recall checks encountered an additional iOS Passwords offer. The test now handles both the phone sheet and the iPad alert. In `phone-final.xcresult` and `pad-recall.xcresult` each simulator tapped **Not Now**, then reconnected without typing, forgot 5907 and reopened with no saved ports. Reviewed **Saved** and port history in the dark appearance in `phone-final-saved-vnc.png`. Both existing simulators returned to light appearance and shut down.
- `shared-final.log` recorded 298 passed XCTest cases including all 31 server viewer cases. Rejection and an incomplete desktop saved nothing. A late disconnect left a replacement attempt alone. A passwordless handshake saved only the port. The suite checked port switching, opt-out, retry, forgetting and storage failures. The four opt-in checks `testCaptureReferenceDocuments`, `testMeasureRenderAndLayout`, `testWritesComposerSnapshots` and `testWritesMobilePluginSnapshots` were skipped.
- `mobile25.log` passed 22 script tests, 9 XCTest cases, 203 Swift Testing cases and 11 WebKit checks. The login test changed the profile ID, account, host, SSH port and pinned fingerprint independently. None retrieved the original credentials. Host deletion requested both the viewer and SSH key removals and left the other profile intact. The loopback OpenSSH viewer test passed.
- Parity covered 36 of 36 fixtures. [Task 137](../task-specs/archive/137-mac-vnc-logins.md) tracks saved logins for Mac forwards. The viewer needs the trusted upstream destination because a fixed local port may be reused.
- The mobile and viewer changes matched across both checkouts. `git diff --check` passed on the development MacBook.

The signed development build passed installation checks.
