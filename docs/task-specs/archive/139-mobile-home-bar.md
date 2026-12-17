# Task 139 — Swipe up for Home

Status **Complete** · [Verification](../../verification/139-mobile-home-bar.md)

## Outcome

Open RelayBar Home from a document without losing the reading position. Keep the Duo cover clear of a permanent header and separate navigation from document commands.

## Delivery Boundary

The mobile app owns the gesture, side toolbar and adaptive sidebar. The Mac has its own Start page, menu commands and window navigation. Preserve desktop shortcuts, mobile split views, the selected host and the existing restrictions on HTML resources.

## Work

- Use the bottom glass bar for Home. Minimize it as the reader moves down the page. Make opening and dismissing Home possible without a gesture.
- Keep Search, VNC and Settings on the Duo edge. Group file actions and Find in Document in More. Confirm host-wide HTML internet access and revocation from the native menu.
- Distinguish Home from the remote Home folder. Align titles, folder counts, rows and sidebar controls across compact and expanded layouts.

## Acceptance

- Scrolling a document leaves Home closed. Dragging the bar opens Home. Dismissal preserves the position. A tap works too.
- Search navigates to a file. The document menu offers Find in Document once. An HTML preview has no permanent permission row. Cancel, grant and revoke are verified on a demo host.
- Review compact and expanded layouts. Check Back, Search, Settings, VNC, sidebar, folder navigation and resizing. Run the mobile and parity checks on the development MacBook and install a development-signed build on the paired Duo.
