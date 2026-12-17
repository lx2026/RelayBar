# Task 147 — Screen on iPhone and iPad

Work started on `codex/mobile-screen-201` from `0c421c02` after fetching. At creation the branch had no upstream and was zero commits ahead of or behind `origin/main`. Existing mobile work remained in place. The results below cover mobile 1.0.0 build 32. See [task 155](155-mobile-navigation.md) for the revised controls and setup help in build 33.

## Evidence

- The final Release build for generic iOS passed with signing disabled. The arm64 app retained the production bundle identifier and listed iPhone and iPad as supported families. Its resources include the BigInt license. No new simulator runtime or simulator device was created.
- All 209 mobile package tests passed. A real private OpenSSH session carried three RFB sessions to a fixture, one anonymous and two using the Apple greeting and security type 30. The checks cover first pixels, view-only entry, tap, text transfer, resize, cancellation and reconnect. The fixture supplies the protocol responses. It cannot establish that a particular Mac account is allowed to share its screen.
- The login tests cover separate methods on the same port, profile and host-key changes, old classic records, first-frame saving, one-time replacement and removal. The SSH address tests keep the initial folder separate from profile identity, including an absolute path with spaces.
- iPhone 18 Pro simulator passed all nine UI tests together. These covered the first address, opening and dismissing Screen, editing and Control-Space, classic login recall, the mini keyboard, DCV before SSH setup, draft restoration, Mac login rejection and cancellation, saving, reuse, a one-time replacement and confirmed removal.
- On the 11-inch iPad Pro (M5) simulator, classic recall, DCV before SSH and Mac rejection/cancellation passed. The other four checks passed together on rerun. The first-host test uses Return, remote Tab has its own identifier and Forget waits for the completed form transition. One earlier run exceeded the time limit during two waits for animation completion.
- The existing iPhone Duo simulator passed six tests together. They covered the first folder address, mini keyboard, DCV before SSH, draft restoration, rejection and cancellation, and saving, reuse, one-time replacement and removal. The test used distinct app and runner identifiers. Both temporary bundles were removed and the original app remained installed.
- Reviewed phone, Duo and tablet pictures with the software keyboard, saved and rejected accounts, replacement and direct DCV. The [DCV evidence](145-amazon-dcv-ec2.md#mobile-web-client-experiment) covers the separate SDK experiment. Local test products and logs live under `.build/147`, including `phone-final.xcresult`, `pad-ui2.xcresult`, `pad-ui3.xcresult`, `duo-final.xcresult` and `results`.

## Physical device checks still open

Use an authorized Mac with Screen Sharing and SSH. Connect with Mac User from a phone and tablet, confirm that input starts off, switch to Control, reconnect with the saved account and try a one-time replacement. Check the keyboard and trackpad across a physical fold if available. A simulator and a synthetic RFB peer cannot establish real hardware behavior.
