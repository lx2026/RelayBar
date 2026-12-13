# Task 129 — First connection on iPhone and iPad

Status: Complete. [Verification](../../verification/129-mobile-first-connection.md)

## Outcome

A new user can see what RelayBar opens and how to connect to a computer. Every control has room on the Duo cover display.

## Delivery Boundary

The iPhone and iPad share setup and account entry. Mac opens a file library or the tunnel list first and has no mobile setup screen. Keep the existing SSH parser, sign-in and trust checks.

## Work

- Illustrate the empty state, identify Settings and give host entry a visible next step. Explain Tailscale, host addresses and pasted SSH commands without assuming the user runs a VPN.
- Adapt to the system rail, the active fold, text size and keyboard. Keep the entered host through sign-in and cancellation. Keep saved hosts quick to open.

## Acceptance

- Check light and dark first launch, compact and wide layouts, both hinge directions, larger text and keyboard reachability. Exercise invalid input, account entry, cancellation and Settings in isolation.
- Verify the mobile build and tests. Record device installations, captures and any untested poses.
