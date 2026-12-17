# Task 146 — Sign in to Screen Sharing with a Mac account

## Outcome

Use a permitted Mac account in the built-in desktop viewer with Screen Sharing’s separate VNC password option left off.

## Delivery Boundary

Deliver the Mac app first through an existing loopback SSH forward. The owner will validate a real Mac sign-in before Task 147 extends it to iPhone and iPad. Support the Apple Remote Desktop account exchange offered as RFB security type 30. Other Apple-specific session and streaming protocols are outside this change.

## Work

Offer Mac User and classic VNC separately as shown in the [offline example](../designs/media/146/mac-user.html). Guide users to Mac User when required. Keep passwords isolated across methods, reject incompatible servers without fallback and keep failed attempts retryable. Preserve view-only startup. Keep the Mac password out of saved VNC logins.

## Acceptance

- Verify a Mac greeting, account exchange, authentication result and first frame with an independent fixture. Check malformed offers, refusals, credentials longer than eight bytes, cancellation and classic authentication.
- A Mac password never reaches another authentication method or the classic password slot. A retry needs an explicit action.
- Check the installed Mac controls. Record the local installation, test results and the owner’s remaining live check before mobile expansion.
