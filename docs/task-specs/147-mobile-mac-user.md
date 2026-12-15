# Task 147 — Mac User sign-in on iPhone and iPad

## Outcome

Let iPhone and iPad users sign in to Screen Sharing with an allowed Mac account through their current SSH connection.

## Delivery Boundary

Wait for the owner to verify a real Mac session with RelayBar on macOS from Task 146. Keep the Mac viewer’s sign-in behavior intact. DCV stays independent.

## Work

- Reuse the tested Mac User exchange and display the editable SSH account suggestion. Keep classic VNC separate and require a deliberate retry after any error.
- Keep account passwords out of the classic password slot. Offer device-only Keychain storage scoped to the verified host and VNC port, saved only after the first frame. Clear recalled secrets on account or mode changes.
- For both methods, distinguish saving a new login, using an existing one and updating a password in the form. Let a person use a replacement once without overwriting or removing the saved login. Keep Forget explicit.

## Acceptance

- Exercise login, rejection, cancellation, first-frame saving, recall, removal and older VNC records. Verify a Mac password cannot reach another server or sign-in method.
- After using a replacement once with Update off, reconnect with the original password in both login methods. Verify Forget still removes the selected login.
- Check the form on iPhone Duo and iPad, including the keyboard and split layout. Verify a real connection starts view-only and can disconnect and reconnect.
