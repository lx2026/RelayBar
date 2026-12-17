# Task 145 — Amazon DCV for EC2

On 2026-12-14 after fetch, the feature branch `codex/phase-1b-2b-sleeps-and-store-cleanup` and upstream were both at `9ef5876971`. Build 67 was installed. The published version was 2.0.0 (65).

## DCV behavior

- `RELAYBAR_BUILT_APP=/Applications/RelayBar.app SWIFT_JOBS=4 ./scripts/test.sh relaybar` passed all 22 script tests. The RelayBar suite ran 495 tests with 39 skips and the reader suite ran 583 tests with 18 skips. Together the Swift suites had 1,021 passes and no failures. All four DCV tests ran and passed.
- The focused Mac checks covered 23 cases in the DCV launcher, server viewers, interface driver and Keep Awake controls. The first address tests caught an overflowing port that the URL parser interpreted as an omitted HTTPS port. After the fix, the final run covered 19 cases in the launcher, existing viewer, popover and Keep Awake suites with zero failures.
- The four DCV cases exercised default and custom ports, DNS names, IP addresses, session IDs, credential and query rejection, session-only input on a forward, explicit local saving and removal across launcher instances, unavailable native client recovery, and refusal of stopped, edited, removed or non-loopback routes.
- An offscreen test clicked the real DCV footer button, switched the same window to an SSH route and captured the HTTPS request. The direct and native tests used injected launchers. No test attempted a real DCV login.
- Reviewed the popover with a running profile, direct desktop list and tunnel picker in the offscreen captures under `.build/145/pictures/`. The footer fit the 380-point popover. The [interactive example](../designs/media/145/amazon-dcv.html) rendered at 728 points in light appearance and 368 points in dark appearance with no console errors.
- `./scripts/test.sh parity` covered all 36 shared fixtures and reported 77 behavior rows with none to fix. The existing VNC password follow-up is separate.

## Local installation

Build 68 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.

## Mobile web client experiment

On 2026-12-15 the owner accepted the [Web Client SDK terms](https://www.amazondcv.com/webclientsdk.html) for a local test. The downloaded 1.15.5 build 1190 archive had SHA-256 `a6c21c0091576c0e670c43a1fd30a26a1dc3e5a164ae423bf28bce45017370fb`. The SDK stayed under the ignored build directory. The apps contain no vendor SDK files.

The iPhone 18 Pro and 11-inch iPad Pro (M5) simulators each loaded the SDK in an isolated WKWebView against a local TLS fixture. Both exposed touch input, WebGL, workers and the SDK entry points. A secure WebSocket round trip matched its payload. The SDK attempted authentication and session sockets. The fixture deliberately returned HTTP 403. Both clients reported the refusal. The SDK's H.264 worker decoded a known 64 × 48 red picture to 4,608 bytes with Y, Cb and Cr values 81, 90 and 240. The disposable probe apps were removed.

The stock server UI, authentication, browser origin checks, sustained streaming and real input on EC2 remain to be checked against the deployed client. The [SDK release notes](https://docs.aws.amazon.com/dcv/latest/websdkguide/doc-history-release-notes.html) and [client requirements](https://docs.aws.amazon.com/dcv/latest/userguide/requirements.html) describe different products. An unsupported stock browser combination is insufficient evidence to discard a working custom client.

Mobile build 32 passed the direct address and bookmark tests and the iPhone and iPad save/remove flows before SSH setup. The WebKit fixture used the mounted DCV address builder, checked `#work-1` inside the web page, loaded a subresource and secure WebSocket over the private route and refused a replaced certificate. Local evidence is in `.build/147/probe-phone4.log`, `probe-pad3.log` and `stage-webkit32.log`.

## Owner’s EC2 check

Use an EC2 server already running DCV with a session you can access. On Mac choose **Screen → Add Desktop… → Amazon DCV**. On mobile choose **Screen → Amazon DCV**. Enter the hostname and optionally `:port#session`, and open the desktop in the client you normally use. Confirm the certificate and sign-in, then check that the intended session appears and accepts input. For a private host use a running loopback forward and **Open in Amazon DCV…** from its rule. Check the server identity independently if the client reports a hostname mismatch. This last connection, sign-in and streaming check is reserved for the owner.

## Installed interface

The build 68 check remained at the five-minute idle guard until it was superseded. The waiting helper was stopped before the replacement ran. It produced no test rows. The build 70 check includes this task’s controls.
