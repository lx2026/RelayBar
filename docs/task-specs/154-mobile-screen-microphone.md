# Task 154 — Microphone from iPhone and iPad

## Outcome

Let a person send the mobile device’s microphone to a Mac desktop while using Screen.

## Delivery Boundary

Reuse the [Mac receiver](153-screen-input-on-mac.md) and its account checks. Use the connected mobile SSH host. Leave DCV audio to its web client.

## Work

- Share the audio framing and session state. Connect an SSH command channel with independent cancellation and respect the current host generation.
- Ask for microphone access only after Start and receiver readiness. Show the receiving Mac and offer Mute and Stop on iPhone, Duo and iPad.
- Release capture on backgrounding, interruptions, route loss, disconnect or host changes. Restore the previous audio session.

## Acceptance

- Exercise cancellation, rejection, route changes and app backgrounding on both mobile form factors. Check that an old attempt cannot resume capture.
- Confirm audio, mute and stop with a receiving Mac and a remote app selecting BlackHole 2ch. Confirm Files and the SSH connection remain usable.
