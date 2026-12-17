# Task 146 — Mac User in Screen Sharing

On 2026-12-14, the feature branch and its upstream were synchronized at `9ef5876971` after fetch. RelayBar 2.0.0 (68) was installed on the Mac. The last published Mac build was 65.

## Mac viewer

- The shared viewer suite ran 36 tests including 19 session tests with warnings as errors and zero failures. An RFB fixture advertised Apple’s 003.889 greeting with classic and Mac User authentication. Fragmented and combined replies, 1024- and 4096-bit groups, a UTF-8 password longer than eight bytes, decryption, shared session startup and the first frame passed.
- The suite also covered refusal without downgrade on 3.3 and 3.8, missing account, invalid peer keys and widths, empty, oversized or null-containing fields, cancellation, manual retry after rejection, no password reuse between methods, and the existing classic and passwordless handshakes.
- A separate offline peer used Python modular exponentiation with a fresh server exponent for each run and OpenSSL AES decryption. It sent 17-byte fragments through the compiled viewer, verified the full dummy username and UTF-8 password, and checked the shared session request and first image. The harness and output are in the local build folder.

```text
1024-bit group, generator 2: type 30, username, complete UTF-8 password, shared session and first frame passed
2048-bit group, generator 2: type 30, username, complete UTF-8 password, shared session and first frame passed
4096-bit group, generator 5: type 30, username, complete UTF-8 password, shared session and first frame passed
```

- The Mac app’s seven server viewer tests and four DCV tests passed. The offscreen test clicked Mac User on an actual viewer and found both fields. The SSH username suggestion was present for a loopback destination and absent for an onward forward.
- The Mac viewer shipped first. An earlier simulator attempt stopped during device preparation before a test ran. The existing Duo simulator is shut down. The mobile version, login UI and storage stay unchanged. Task 147 waits for live Mac confirmation.

- The [Mac User example](../designs/media/146/mac-user.html) uses fixed sample values and opens no connections. It rendered without console errors at 728 points in light appearance and 360 points in dark appearance.
- `./scripts/test.sh parity` passed all 36 shared fixtures. The ledger has 78 rows and zero uncovered gaps. The active follow-ups are Task 137 for classic VNC password recall on Mac and Task 147 for Mac User on mobile.
- Against installed build 69, the 22 script tests passed. The app suite ran 496 tests with 39 skipped and the reader suite ran 583 with 18 skipped. The Swift suites had 1,022 passes and zero failures.

## Local installation

Build 69 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Owner’s live check

Use a saved local SSH forward to the remote Mac’s Screen Sharing service, usually `localhost:5900` on the SSH host. In build 70 the viewer starts a stopped tunnel on Connect. Open **Screen** (called **VNC** in build 69), select the correct route and **Mac User**. Leave the separate VNC password setting off. Enter the remote Mac account in the viewer and verify the first image appears in view-only mode. Check Control, disconnect and reconnect. No test used a real account password or changed sharing settings. Live interoperability remains unproven until this check.

## Installed interface

The build 69 check remained at the five-minute idle guard until it was superseded. The waiting helper was stopped before the replacement ran. It produced no test rows. The build 70 check includes this task’s controls.
