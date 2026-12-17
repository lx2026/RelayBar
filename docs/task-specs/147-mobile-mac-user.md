# Task 147 — Mac User sign-in on iPhone and iPad

## Outcome

Open Screen on iPhone and iPad, sign in with an allowed Mac account and reconnect without retyping the password. Let a first SSH address open a specific folder.

## Delivery Boundary

Share the Mac viewer’s account protocol, controls and first-frame save rule. On mobile, keep Screen Sharing and [Amazon DCV](145-amazon-dcv-ec2.md) together in Screen. Files on Mac already opens a folder from the address.

## Work

- Reuse the tested Mac User exchange and display the editable SSH account suggestion. Keep classic VNC separate and require a deliberate retry after any error.
- Keep account passwords out of the classic password slot. Offer device-only Keychain storage scoped to the verified host and VNC port, saved only after the first frame. Clear recalled secrets on account or mode changes.
- For both methods, distinguish saving a new login, using an existing one and updating a password in the form. Let a person use a replacement once without overwriting or removing the saved login. Keep Forget explicit.
- Keep the port, method and username while switching views on the same host. Discard the typed password. Carry an optional absolute path from the SSH address through trust and authentication without changing host identity.

## Acceptance

- Exercise login, rejection, cancellation, first-frame saving, recall, removal and older VNC records. Verify a Mac password cannot reach another server or sign-in method.
- After using a replacement once with Update off, reconnect with the original password in both login methods. Verify Forget still removes the selected login.
- Check the form on iPhone Duo and iPad, including the keyboard and split layout. Verify a real connection starts view-only and can disconnect and reconnect.
- Open a named folder from a first address, change Screen type, return to the same draft and open a saved desktop without sending a password to another host.
