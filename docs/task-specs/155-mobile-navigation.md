# Task 155 — Mobile navigation and session controls

## Outcome

People can set up their first Mac, predict where to leave a page, reach frequent tools and use a desktop without accidentally disconnecting.

## Delivery Boundary

Apply the [mobile navigation guide](../designs/mobile-navigation.md) to iPhone, Duo and iPad. Start with Screen. Extend the same action roles to Hosts, Settings, editors and folder navigation without adding duplicate controls. The [illustrated setup guide](../guides/mac-screen-sharing.html) covers both apps. The Mac retains its system window controls and separate Screen window.

## Work

- Give the same control the same shape, minimum target and emphasis across the app. Keep supporting text and inputs legible in both appearances. Keep one clear primary action.
- Use native Liquid Glass toolbar roles. Give Close, Back, Cancel and Save a consistent placement and an accessible name appropriate to their effect.
- Put service selection in the title menu and the relevant choice above the form. Retain field labels, one primary action and a clear saved-login state.
- Keep the same viewer alive through the transition to a desktop and through changes in available space. Separate leaving from Display and Control. Confirm before a voluntary disconnect.
- Keep active tools on the Duo rail. Keep the host and Settings in a visible sidebar. Leave room for the fold and keep the fields with the action during keyboard and pose changes.
- Show a short offline Mac setup lesson from Connection examples, before SSH and on relevant failures. Let a user return to the same form.
- Adapt to a side rail, large type, the keyboard, a long name and a narrow window. Review [the visual examples](../designs/media/155/top-bars.html) alongside the actual implementation.

## Acceptance

- Open the illustrated guide and follow both device paths. Open the offline guide, return to the address and complete the demo first connection. Verify sorting and filtering from the folder menu and opening a website beside the reader.
- Verify each placement and action in the guide on iPhone, Duo and iPad, including a split window, both appearances, right-to-left text, VoiceOver and accessibility sizes.
- Check long folder names in a resized iPad window. Verify List opens first, Grid stays local to the chosen folder, large text wraps and the host clears the window controls.
- Verify cancellation preserves a live session and focus. Confirmed disconnect ends only the desktop. SSH files remain usable. Switching a service or opening the title menu starts no connection.
- Verify the enabled button contrast and hit regions on-device, review the resulting captures, and update system behavior and parity records with the implementation.
