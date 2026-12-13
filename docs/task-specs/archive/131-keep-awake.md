# Task 131 — Keep Awake

Status: Complete. [Verification](../../verification/131-keep-awake.md)

## Outcome

Keep a Mac available for a build or a visual test. Make it clear when the screen may turn off and when a session will end.

## Delivery Boundary

This is a built-in Mac plugin. iPhone and iPad have no control over the development Mac’s sleep policy. Test iOS and visionOS simulators on the Mac. Leave lock, screen saver, energy and brightness preferences alone.

## Work

- Put a small control beside VNC. Offer Normal, Keep System Awake and Keep System & Display Awake. Show the selected mode, end time and a visible pause on battery.
- Use process-owned IOKit assertions for timed or indefinite sessions. Support AC only, count elapsed time while paused, and clear on stop, timeout, plugin removal or quit.
- Compare screenshots, UI inspection, keyboard and mouse input under normal lighting and at verified zero hardware brightness where reversible. Check the locked screen and screen saver separately.

## Acceptance

- Verify the assertion type, expiration, replacement, power transitions, error handling and the return to Normal without disturbing other assertions.
- Check the menu in both appearances and the installed app. Record observed results and any blocked steps for the Mac, iOS and visionOS. Do not claim unattended access through a lock.
