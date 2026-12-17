# Task 135 — Duo side toolbar

Status **Complete** · [Verification](../../verification/135-duo-toolbar.md)

## Outcome

Use the available edge below the Duo status indicators for workspace actions. Keep the host, last file and recent items clear on Home.

## Delivery Boundary

The mobile workspace adapts to the system toolbar edge on iPhone and iPad. The Mac uses window toolbars and has no Duo display. Keep existing controls when iOS places bars horizontally.

## Work

- Put Search, the available server viewer and Settings in the system side toolbar. Move Back there when browsing.
- Preserve navigation history, website history, connection state, accessibility names and viewer availability. Avoid duplicate controls and keep the search overlay usable.

## Acceptance

- Inspect the Duo cover in both appearances. Check that controls are beside the content and that opening a folder adds Back and returning removes it.
- Exercise Search, VNC, Settings and a document on the Duo simulator. Verify horizontal layouts on iPhone and iPad, run the mobile suite, check parity and run the whitespace check on the development MacBook.
