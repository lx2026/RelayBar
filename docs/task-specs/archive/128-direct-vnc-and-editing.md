# Task 128 — Direct VNC and editing

Status: Complete. [Verification](../../verification/128-direct-vnc-and-editing.md)

## Outcome

Open a remote desktop next to the files window and edit text without leaving it.

## Delivery Boundary

Mac gets a direct VNC action beside Remote Files. iPhone and iPad keep the host shortcut. The shared viewer starts in view-only mode. No pins, background previews or saved passwords.

## Work

- Reuse the window when opening the same running forward. Let the user choose among multiple routes.
- Support text, navigation, editing shortcuts and explicit plain-text clipboard exchange while controlling the desktop. Make the software keyboard optional on mobile. Offer a mini keyboard and trackpad with a mouse face, laid out around the active Duo hinge. Mac uses its physical keyboard and pointer.
- Order input independently of framebuffer delivery. Limit queue and clipboard sizes and stop input on disconnection, focus loss or resize.

## Acceptance

- Verify the launch choice, keyboard and clipboard protocol, focus boundaries, ordering on idle SSH and both platform controls. Exercise each fold direction, mouse motion, drag release and switching keyboards.
- Record test coverage and any hardware limits. Verify and install the signed Mac app and run the installed broker and interface checks.
