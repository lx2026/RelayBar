# Task 152 — RelayBar 2.0.1 for Mac

Status **Complete** · [Release verification and limitations](../../verification/152-relaybar-2.0.1.md)

## Outcome

Publish a stable Mac update with folder pins, faster SSH setup and a dedicated Screen window.

## Delivery Boundary

Ship the Mac app for Apple silicon and Intel on macOS 14 or later. The mobile app keeps its independent release cycle. This release changes no mobile version or distribution channel.

## Work

Freeze the tested Mac and shared sources, sign and notarize the universal app, and test the installed archive. Publish through GitHub, Sparkle, the website and Homebrew in order.

## Acceptance

Verify the source, archive, installed interface and remote files. Compare the anonymous download, signed feed and cask to the same ZIP. Upgrade an earlier release through the public feed and record the results and any unproven checks.
