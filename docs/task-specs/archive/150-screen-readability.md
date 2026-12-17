# Task 150 — Make the Screen code easier to follow

Status **Complete** · [Verification](../../verification/150-screen-readability.md)

## Outcome

Make the window, menu and provider selection easy to trace while keeping the existing Screen experience.

## Delivery Boundary

This refactor belongs to the Mac window and its menu bar. The shared viewer and the iPhone and iPad apps keep their existing interfaces and behavior.

## Work

- Place ScreenWindow beside ReaderWindow. Keep the provider contracts and registration in Plugins.
- Use ScreenMenu and screenMenu consistently. Reuse one desktop suggestion rule for all forward choices.
- Keep each provider with its own source and select that entry directly.

## Acceptance

- The Mac target lists the relocated window exactly once. Opening, focusing and switching providers preserve the tested behavior.
- An empty provider list, duplicate provider IDs and an unknown selection cannot crash the workspace. A live session keeps its selection.
- Compare the light and dark menu and viewer pictures against build 71. Run the Mac tests, parity check and installed checks.
