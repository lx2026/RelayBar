# Task 151 — Organize Screen sign-in

Status **Complete** · [Verification](../../verification/151-screen-login-layout.md)

## Outcome

Make the saved desktop ready to connect at a glance. Present saving, reuse and replacement as states of one login form.

## Delivery Boundary

RelayBar on Mac owns the Screen window. Task 147 covers the corresponding login states and one-time replacement on iPhone and iPad. Amazon DCV owns its own authentication.

## Work

- Align the login method and editable fields beneath a compact destination heading. Keep the SSH state and view-only reminder beside Connect.
- Use one Keychain row. Save by default, show Forget for saved credentials and let Update be cleared for one session without deleting the old login.
- Preserve the window’s 650 × 460 minimum and leave Connect available without scrolling in the normal login states.

## Acceptance

- Inspect first and saved sign-in in both appearances at the default and minimum size. Check that resizing preserves the saved login.
- Test saving, replacement, one-time use and removal. Verify the installed form with an isolated fixture and check real Keychain and SSH independently.
