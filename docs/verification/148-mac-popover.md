# Task 148 — Simplify the RelayBar popover

On 2026-12-14 the feature branch and upstream matched at `9ef5876971` after fetch. The Mac was running RelayBar 2.0.0 build 69.

## Popover and viewer

The final focused run passed 43 Mac tests with warnings as errors. This included 12 interface driver tests, 10 Keep Awake tests, eight popover tests, seven server viewer tests, five DCV and menu tests and one tunnel integration test.

The offscreen test rendered six stopped profiles in three groups. The first version clipped the host. The revised layout displayed both ports and the full example address. Light and dark pictures showed Files, Screen and DCV with icons on one line. The three controls have separate, nonoverlapping accessibility frames. The native More menu exposes Settings and Quit through its accessibility help. Earlier test instrumentation that queried accessibility properties directly crashed the test harness and was removed.

The display button opened the selected Mac login window while the profile stayed stopped. Editing the profile closed it. The mock SSH integration confirmed that Connect starts one master, a second request reuses it, and a deleted route is refused. The DCV list still excludes stopped routes. No test sent a password to a real Mac or EC2 server.

The shared viewer suite passed all 36 tests, including Apple sign-in fixtures. The parity report covered 36 of 36 fixtures across 78 rows. Tasks 137 and 147 account for the two open VNC differences. No unassigned differences remain.

The full Mac regression run against installed build 70 passed all 22 script checks. RelayBar ran 498 tests with 39 skipped and the reader ran 583 with 18 skipped. The Swift suites had 1,024 passes, 57 skips and zero failures. The final `git diff --check` was clean.

## Local installation

Build 70 passed signature, notarization and Gatekeeper checks. The installed file broker passed all eight remote-file checks.
