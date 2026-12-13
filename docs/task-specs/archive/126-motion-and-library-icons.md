# Task 126 — Motion and library icons

Status: Complete. [Verification](../../verification/126-motion-and-library-icons.md)

## Outcome

Make the Mac and mobile apps respond smoothly to changes of focus, page and available space. Use consistent, recognizable artwork in the library on every platform.

## Delivery Boundary

Keep window management, navigation pushes and system sheets native. The Mac has pointer hover and a tunnel popover. Mobile has touch, adaptive panes and bottom panels. The reader and its icons are shared.

## Work

- Audit motion, render work and accessibility from the tunnel list and Home through browsing, reading, search and the viewer.
- Give the library a shared icon family with a fallback for plugin symbols. Keep selection and status legible.
- Simplify small icons and group color by role. Give Home and Start the same reading card and viewer shortcut. Use native glass for mobile controls with opaque alternatives. The Mac keeps its native navigation and the shared artwork.
- Remove unnecessary work from scrolling and resizing. Keep transitions interruptible and honor live motion preferences.

## Acceptance

- Exercise motion settings, rapid changes, document scrolling and icon rendering in tests. Inspect the resulting controls and artwork.
- Inspect light and dark controls, open the viewer from Home and Start, and record device hitch metrics where available. Distinguish simulator checks from hardware.
- Verify the signed local Mac install, broker and interface. Record unproven checks and update the affected system specs.
