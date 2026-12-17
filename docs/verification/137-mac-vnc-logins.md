# Task 137 — Remember Screen logins on Mac

The feature branch matched its upstream at `9ef58769` after fetch. Build 73 keeps version 2.0.0. The Mac had build 72 and the stable feed listed build 65.

## Saving and reconnecting

- All 38 shared viewer tests passed. The synthetic Mac and classic VNC servers covered accepted credentials, the first desktop image, a second image, incomplete sessions, rejection, replacement, opting out and passwordless access. A failed attempt left the previous password intact. A changed host blocked the saved login before the first viewer write.
- The Keychain test used a generated password and a disposable forward. Reopening the store recalled the account. Changing the SSH host, arguments, profile ID, rule ID, destination, host key or username prevented reuse. A desktop rename preserved the login. The test replaced the Mac password, removed one method without affecting the other, and checked removal on editing the destination and deleting the profile. The generated password was absent from the saved tunnel data.
- All three login tests passed with the live SSH test enabled on the paired development Mac. The test started a temporary loopback forward twice and read the disposable Keychain item only while the matching master was running. No desktop credentials were transmitted. The test removed its forward and login. A separate sign-in to a real desktop with the owner’s Mac account remains manual.
- The focused Mac run covered 23 tests. Its one skipped live test passed in the separate run above. The native Screen form recalled a different username from the SSH suggestion and exposed Forget while the SSH tunnel stayed stopped. Of the twelve light and dark images under `.build/137/pictures/`, eight matched build 72 byte for byte. The Mac form gained the Keychain checkbox and the two new images show the remembered account.
- The parity check covered all 36 fixture cases across 78 rows. Mobile already remembers classic VNC logins. [Task 147](../task-specs/147-mobile-mac-user.md) tracks Mac User on iPhone and iPad.

## Local installation

Build 73 passed signature, notarization and installed broker checks.

## Final verification on build 75

The [installed check for Task 151](151-screen-login-layout.md#installed-interface-check) verified the revised login form, saved account and Forget button. It passed 192 rows with zero failures. The 14 skipped rows are named in that record. The final focused run passed all 39 checks, including the Keychain and SSH tests. The Mac login now offers a one-time replacement that leaves the saved login intact. Explicit Forget removes it.

An earlier interface check was interrupted. The follow-up run above covers the revised form.
