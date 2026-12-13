# Task 130 — Recover from a mistyped username and tidy the mobile sidebar

Status: Complete. [Verification](../../verification/130-mobile-sign-in-and-sidebar.md)

## Outcome

Recover from the wrong SSH account without deleting saved work. Open a place or a website from the Duo workspace without losing the current page.

## Delivery Boundary

iPhone and iPad share sign-in and the expanded workspace. Mac uses its own SSH host sheet and separate windows. Its interface and the transport protocol stay unchanged.

## Work

- Keep unverified accounts out of the library. Offer a prefilled username, retry and cancellation. Preserve the endpoint, host key checks and separation between accounts.
- Anchor navigation to the leading edge, keep long hosts legible and make the empty website list useful. Give Open beside reader a dedicated port picker with validation.
- Check the home folder heading and item counts. Exercise the interactions with isolated fixtures.

## Acceptance

- Reproduce a refused sign-in, retry, correct and cancel it. Verify saved-account reuse, a custom port, and that an existing account keeps its own data.
- Check the drawer with long hostnames and no websites. Test invalid ports, dismissal and opening a second page without losing the reader.
- Record tests, installation, visual evidence and any untested device configurations.
