# Task 130 — Mobile sign-in recovery and sidebar

## Reproduction and coverage

The reported sequence was a mistyped username followed by a saved, disconnected row. The earlier first-connection test stopped before submitting a username. The implementation had written a host before SSH accepted the login, reused a single match for a bare hostname and dismissed the sheet when the status text stopped ending in an ellipsis.

The phone tests use temporary libraries, an in-process host and synthetic usernames. The SSH integration test uses ephemeral keys and the repository’s local OpenSSH fixture. No personal server or password is involved.

- First connection covers Settings, examples, invalid addresses, clearing, the username prompt and cancellation.
- Refused account covers an account-qualified address on port 2222, key confirmation, rejection, retry, cancellation without adding a host, editing the username, rejecting a pasted address, correction and reuse of the same saved account.
- Saved typo starts with a disconnected account from an earlier build. Its pencil prefills the account and preserves the port. The corrected login reaches the workspace. Both saved accounts remain available. Package tests check that the original account keeps its data.
- The sidebar test opens a report, checks navigation at the leading edge with a long host and no websites, cancels the website picker, then opens it from Open beside reader. It checks that 65536 is rejected and that changing to 6006 keeps the controls separate, opens the dashboard and returns to the original report when closed. It then goes Home, checks “0 files · 1 folder” and rules out a redundant root breadcrumb. The demo requests regular size classes to exercise the expanded workspace on a narrower iPhone.

## Physical iPhones, 2026-12-12

Both devices ran iOS 27.2.1. `devicectl` confirmed RelayBar 1.0.0 (22) installed on each. The development-signed Release app passed strict, deep signature verification. The first runs exposed an unstable tap target during keyboard changes, a port field with focus that was inaccessible over a web view, and a repeated username clear that did not reliably take effect. The current panels keep a fixed top edge, with scrolling for limited space. A native presentation separates website entry from the reader.

On iPhone 16 Pro Max, build 20 passed all four UI tests in 109.54 seconds. The captures in `.build/130/max4pics/` show the saved account control, refusal and correction, the leading drawer, separate port controls, and the report and dashboard together. The application reported a SwiftUI warning when the website field took focus. The Xcode result traced it to `TextEntryWatch.note` in the keyboard shortcut observer.

In build 21, shortcuts stop responding as soon as editing starts. Only the view notification waits for the current update to finish. The sidebar, port picker, dashboard and Home test passed in 36.005 seconds with no recurrence of that warning. Five captures in `.build/130/max6pics/` show the leading sidebar, disabled and enabled Open button, chart with the report, and Home. See `.build/130/max6.log`. First connection, refusal with correction and the previously saved typo all passed on the same build in 80.485 seconds. The nine screenshots in `.build/130/max7pics/` include the failed login, corrected name and both saved accounts. See `.build/130/max7.log`.

On the physical Duo, builds 18 and 19 exercised the unfolded workspace. The saved-typo test passed in build 18. Build 19 ran through multiple orientation changes, including a rotation while measuring the position of Continue. It did not pass the suite. Earlier captures in `.build/130/duo1pics/` and `duo2pics/` show floating and pinned navigation. Build 20 installed while locked. The cached Duo simulator built the tests but was shut down when boot increased the load on the Mac. No simulator interaction pass is claimed.

On the Duo, build 21 passed all three sign-in tests in 83.271 seconds. The sidebar test failed at the website action. The recording shows Settings partly outside the floating panel above the horizontal fold. See `.build/130/duo3.log` and `.build/130/duo3pics/`. Build 22 omits the headings for an empty website list and a single place. The test captures the drawer before checking the actions, rejects an empty Websites heading and requires the Settings and website actions to be hittable and at least 44 points tall.

The build 22 sidebar test passed on the Duo in 35.699 seconds and on the 16 Pro Max in 37.925 seconds. Each set of five screenshots shows the long hostname on two lines, a fully visible Settings row, the disabled and enabled port actions, both pages together, and the Home heading. The Duo showed the dashboard to the right of the report and the 16 Pro Max showed it below the report. The active division can change with device position. No fixed hinge angle was measured. See `.build/130/duo4.log`, `.build/130/max8.log`, `.build/130/duo4pics/` and `.build/130/max8pics/`. The three sign-in checks ran on build 21. The only application change since then was the drawer list.

### Build 22 follow-up

The iPhone 16 Pro Max passed all four scenarios in a single run in 118.677 seconds. Xcode timed out enabling automation on the first attempt, before any test started. The retry used the same signed app and test bundle. The screenshots show Edit and Try again on rejection, separate accounts after correction, Settings fully visible in the drawer and port validation above the keyboard. See `.build/130/max10.log` and the 14 screenshots in `.build/130/max10pics/`.

The physical Duo was unavailable for this rerun. Its sign-in evidence is from build 21 and its sidebar evidence is from build 22. Build 22 compiled for the existing Duo simulator. Starting the simulator saturated the Mac’s CPU, so I shut it down before any test ran and confirmed it was off. See `.build/130/simBuild22.log` and `.build/130/sim22.log`.

## Local checks

Build 21 passed 40 focused package tests on the Mac with warnings as errors. A regression test checks immediate shortcut suppression during typing and deferred view updates. The local OpenSSH test checked an unavailable signing key, no new persisted profile or trust entry on failure, a successful retry, opening a file and restoring it after relaunch. Layout checks covered the book and tabletop fold, short windows and accessibility sizes. See `.build/130/core7.log`. On both builds 21 and 22 the full mobile package passed all 9 XCTest and 201 Swift Testing tests run serially, followed by 11 WebKit fixture checks. The final build used one job with compiler warnings treated as errors. See `.build/130/mobile.log` and `.build/130/mobile22.log`. All 22 script tests passed. The parity check covers 36 of 36 fixtures, with no outstanding items across 72 rows. `git diff --check` passed.

## Remaining physical checks

A real personal Tailscale connection, a live fold and unfold during the same sign-in, and an iPad run have not been verified in this task.
