# Task 137 — Remember VNC logins for Mac forwards

Status **Complete** · [Verification](../../verification/137-mac-vnc-logins.md)

## Outcome

After one successful Mac User or classic VNC sign-in, let a Mac user reconnect to the desktop by pressing Connect.

## Delivery Boundary

RelayBar on Mac uses a fixed local forward. Mobile already remembers classic VNC logins for a selected SSH profile and loopback port. Task 147 covers Mac User on iPhone and iPad after live Mac verification. DCV manages its own login.

## Work

- Default to remembering a password after the first desktop image. Keep Mac User and classic VNC in separate local Keychain items scoped to the SSH identity, forward and remote destination.
- Support opt-out and deletion. Clear the login when its rule is removed.

## Acceptance

- Demonstrate reuse after a valid connection, rejection isolation, replacement and removal. Reusing a local port for a different destination must never offer the previous login.
- Verify the installed Mac app and update the parity record.
