# Task 124 — Remember viewer passwords

Status: Complete. [Verification](../../verification/124-viewer-passwords.md) records the checks and remaining coverage limits.

## Outcome

Connect again without retyping a password. Any viewer can use the same Keychain support.

## Delivery Boundary

On Mac, iPhone and iPad, VNC users can save, replace and forget passwords. Mac can also link an existing generic password by service and account. SSH credentials are independent. No cross-device sync or automatic connection.

## Work

- Scope Keychain records to the viewer, saved profile, route and port. Keep secrets out of preferences, logs, shell commands and the visible UI.
- Resolve the selected credential only on a password challenge. Remember it after authentication succeeds. Leave existing items intact on rejection, unlink or profile removal.
- Keep the app shells independent of VNC authentication.

## Acceptance

- Demonstrate saved and linked login, changed credentials, separate destinations, rejection, no-auth, missing items and removal with disposable credentials.
- Verify both app builds, run shared and app checks and record installation and manual coverage.
