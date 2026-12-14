# Task 133 — Closed-lid mode

Status: Complete. [Verification and remaining manual coverage](../../verification/133-closed-lid-mode.md)

## Outcome

Let someone keep a MacBook running with the lid closed and later restore system sleep from RelayBar.

## Delivery Boundary

The fourth Keep Awake choice changes the Mac’s persistent sleep policy. iPhone and iPad have no corresponding setting. Keep the display, lock and existing session controls independent.

## Work

- Show the live setting and administrator requirement. Review either change before asking macOS to authorize a fixed pmset command.
- Explain battery and ventilation risks, persistence after quitting, and what happens to a remote connection when sleep is restored.

## Acceptance

- Verify both settings, cancellation, failure, readback, external changes and an existing override across session expiry or quit. No password handling or automatic writes.
- Check both appearances and the installed menu, including cancellation without changing the Mac. Record the build, broker and interface results and any unproven steps.
