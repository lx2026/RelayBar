# Task 140 — RelayBar 2.0.0

Status **Released with verification notes** · [Verification](../../verification/140-relaybar-2.0.0.md)

## Outcome

Ship the first stable Mac version with the integrated reader.

## Delivery Boundary

This release covers the Mac app and its distribution channels. The mobile app has an independent version and release cycle. Its Settings keep the development build visible for device testing.

## Work

- Show the marketing version in Settings and About. Retain the build in copied diagnostics and update metadata.
- Freeze the reviewed source. Verify the signed universal archive and installed app on the development Mac.
- Publish the immutable GitHub download, signed update feed, website and Homebrew cask in that order.

## Acceptance

Verify the source and archive privacy review, installed checks, a prior-version update and distribution of identical bytes through every channel. Record the results and any unproven checks.
