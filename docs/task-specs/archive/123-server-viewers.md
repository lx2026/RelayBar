# Task 123 — Open a live server desktop over SSH

Status: Complete. [Verification](../../verification/123-server-viewers.md) records the checks and remaining coverage limits.

## Outcome

A person can watch a VNC desktop over an existing SSH connection and opt into mouse control on Mac or direct touch control on iPhone and iPad.

## Delivery Boundary

Each session starts in view-only mode. The Mac uses a running local TCP forward on loopback. Mobile opens a loopback port on the selected SSH host. Keyboard and clipboard sharing and publication are out of scope. [Task 124](124-viewer-passwords.md) covers saved VNC passwords.

## Work

- Register the viewer through the existing plugin lists. Keep protocol decoding, authentication and drawing in a shared package. Leave existing website and file viewers independent.
- Offer the viewer from the Mac rule menu and mobile host workspace. Make connection state, stop, retry and errors visible.
- Map the fitted desktop to remote coordinates. Support clicking, dragging, right-clicking and scrolling. Release any held button when control ends.
- Request incremental updates and accept compressed rectangles and local copies. Keep input responsive while waiting for the server. Bound allocations, handle fragmented input, and discard the display and connection when dismissed or suspended.

## Acceptance

- Each app mounts the plugin in one line. A second test viewer can use the same presentation and transport path without a VNC-specific branch in either app.
- A scripted server exercises negotiation, password authentication, image updates, resizing, invalid input and disconnects. Opening and closing a viewer leaves the underlying SSH session usable.
- Control starts off. Automated tests verify coordinates, button transitions, gesture cancellation, overlap and malformed compressed data. A tap reaches an idle server over SSH without a new frame. Record input and decoding measurements with their limitations.
- Record Mac installation and interface checks, mobile build and library tests, and any live or manual coverage still open. Exercise the VNC connection screen on the physical iPad.
