# Task 148 — Simplify the RelayBar popover

## Outcome

Find files and desktops at a glance. Open a saved Mac's screen without first hunting for the switch that enables its viewer.

## Delivery Boundary

The menu bar and saved tunnel controls belong to RelayBar on macOS. iPhone and iPad keep their existing SSH controls. Their Mac account sign-in awaits Task 147.

## Work

- Follow [Task 149](149-screen-window.md) for the revised layout. Preserve the first-host actions and active Keep Awake feedback.
- Reduce repeated loopback addresses without changing forwarding or copied addresses. Give desktop rows a direct way to open the viewer.
- Allow a stopped screen forward to reach sign-in. Start SSH only on Connect and revalidate the route before using it. Keep DCV independent.

## Acceptance

- Inspect the actual popover with grouped stopped profiles and a long SSH address, in both appearances. Exercise the shortcuts, including a stopped screen, an edited route and a running desktop.
- Verify the installed Mac app, record any unproven rows and keep the live Mac login and EC2 tests for the owner.
