# Task 153 — Remote shortcuts and microphone on Mac

## Installed build

Build 80 passed local signature, Gatekeeper, entitlement, matching symbol and installed broker checks.

## Automated evidence

- Mac tests ran 519 cases with 39 skips. Reader tests ran 584 with 18 skips. Shared tests ran 313 with four skips. All three suites finished with zero failures. The 48 transport and 32 script tests passed.
- The live SSH test confirmed that stopping a forward invalidates its audio socket, restarting creates a different one, a different rule cannot use it, and the same verified host key still allows login recall.
- Key events for Control-Space (including NUL from AppKit), Command-Space and both Tab shortcuts produced balanced RFB packets. With synthetic focus, Escape with Control and Option, losing focus, Control off and disconnect each release the temporary hotkey mode. This does not exercise a physical system shortcut.
- The first sizing test measured 525 points. The revised toolbar passed a 420-point constraint with both the release hint and simulated live microphone. Light and dark offscreen pictures are in `.build/screen-mic/pictures`. The ten microphone tests cover identity checks before access, cancellation, permission refusal, short replies on open pipes, stalled and truncated packets, bounded audio, mute and shutdown.
- A temporary loopback OpenSSH server connected the production channel, receiver parser and stereo renderer. A generated 48 kHz signal and a timed callback replaced the two physical audio endpoints. The final run delivered 39,360 mono samples and rendered 39,360 stereo frames. It acknowledged output, muted, closed the per-session channel and confirmed the master remained usable. The fixture then closed both processes. See `.build/147/mic-ssh5.log`. An unstarted HAL output unit accepted both 44.1 and 48 kHz PCM16 stereo formats.
- The installed receiver returned `NO_INPUT` without the virtual device on both Macs. It left both background applications running and opened no hardware microphone.

## Paired Mac

Without the virtual input, the receiver stopped before requesting microphone access. Over SSH, the signed receiver acknowledged synthetic audio rendered through BlackHole 2ch. The SSH master remained usable.

## Installed interface

The installed interface check passed 192 rows. Fourteen skipped checks remain unproven. The exact device reports stay local.

## Live pair still required

1. Choose **Screen → Screen Sharing**, connect to the Mac and turn on **Control**. Send Control-Space from the ••• menu. Then enable the keyboard control with Accessibility permission and press the physical keys. Confirm the remote action occurs while the local input source stays unchanged. Release with Control-Option-Escape and check that ordinary local shortcuts return.
2. In a remote app that can choose its microphone, select **BlackHole 2ch**. Start the microphone explicitly on the sending Mac. Confirm voice in the remote app, silence on Mute and Stop, and release on disconnect. Verify that the default devices stay as the owner selected them.
