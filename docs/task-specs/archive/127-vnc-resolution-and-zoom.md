# Task 127 — VNC resolution and zoom

Status: Complete. [Verification](../../verification/127-vnc-resolution-and-zoom.md)

## Outcome

Read small text and use more of the display without changing a shared desktop by default.

## Delivery Boundary

The same VNC plugin serves Mac, iPhone and iPad. Zoom and pan work locally on every connection. Remote resizing is optional and limited to servers advertising a single resizable screen. Keep SSH authentication separate. The tunnel menu is Mac-only. Mobile already offers a direct viewer shortcut.

## Work

- Offer Fit, native pixels, zoom and pan. Keep remote clicks and touches aligned with the displayed image.
- Show the current resolution and offer Auto, Retina, presets and custom sizes. Explain shared desktop effects before applying a change.
- Use a fresh password field for each VNC connection on all platforms. Leave existing Keychain entries untouched.
- Put Mac actions directly on single-rule profiles. Identify multiple destinations by address.
- Coalesce window changes, bound pixel work and avoid retry loops. Keep the last picture usable on refusal.

## Acceptance

- Exercise legacy servers, resize negotiation, refusals, delayed replies and multi-screen fallback. Verify zoom, input mapping and performance with a 4K fixture.
- Check direct and multi-rule labels, the password field without saved credentials, and the Mac and mobile controls. Document platform evidence and verify the signed local Mac install, broker and interface.
