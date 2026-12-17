# Task 153 — Remote shortcuts and microphone on Mac

## Outcome

Send Control-Space to the controlled Mac without triggering the local shortcut. Make this Mac’s microphone available to a chosen app on that desktop.

## Delivery Boundary

Mac Screen can temporarily handle system shortcuts while focused. Mac, iPhone and iPad offer the same named shortcuts. Mobile microphone input follows in [Task 154](154-mobile-screen-microphone.md). The Mac receiver uses the active SSH account and a virtual audio device on that Mac. Keep the listener and audio settings unchanged.

## Work

- Keep shortcut capture explicit and release it on Control-Option-Escape, focus loss, Control off and disconnect. Preserve accessibility shortcuts and offer direct menu commands without permission.
- Check the SSH route, signed receiver, console account and virtual device before requesting access to the local mic. Expose the destination, live state, mute and stop. Stop capture on failure or teardown.
- Fit both controls at minimum window width. Test interrupted audio, stale callbacks, wrong accounts and loss of the session.

## Acceptance

- Verify the key packets and balanced modifiers. On two Macs, show Control-Space acts on the remote desktop only during capture, then locally after release.
- Verify synthetic audio over a real SSH channel, silence on mute, cleanup on disconnect and continued operation of the SSH master. Confirm an app using BlackHole 2ch on the receiving Mac gets sound from the sending Mac with permission.
- Record both appearances, local installation and the [checks still requiring a live pair](../verification/153-screen-input-on-mac.md).
