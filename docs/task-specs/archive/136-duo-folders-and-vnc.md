# Task 136 — Duo folders and saved VNC logins

Status **Complete** · [Verification](../../verification/136-duo-folders-and-vnc.md)

## Outcome

Align the expanded folder workspace and make reconnecting to a known VNC desktop a single Connect action.

## Delivery Boundary

Both mobile layouts share the viewer. Expanded folders apply to iPhone and iPad. The Mac reader has no mobile sidebar overlay. Task 137 covers the Mac viewer, whose forwarded destinations need different storage keys.

## Work

- Align sidebar, navigation and folder controls. Keep Pin near the other folder actions and size file tiles to their contents.
- Remember working VNC ports on each SSH profile. Save verified passwords only in device-local Keychain. Support changing ports, opting out and forgetting a login.
- Isolate hosts and host keys, remove viewer records with the profile, and keep demo and SSH credentials separate.

## Acceptance

- Check the landscape folder layout, compact layout, and saved-login controls in simulator on the development MacBook.
- Confirm a working port returns first, changing ports never carries a password to a different endpoint, and refused or incomplete connections save nothing.
- Check opt-out, forgetting, host deletion, and the no-authentication case. Run viewer and mobile checks, parity and whitespace checks.
