# RelayBar mobile navigation

**Design guidance · Mobile development build 33** · [App comparison](media/155/mobile-build-33.html) · [Prototype study](media/155/top-bars.html) · [Verification](../verification/155-mobile-navigation.md)

A person opening a file, changing a host or sharing a screen should find the same actions in familiar places. Use these rules to review changes on iPhone, iPhone Duo and iPad. The app comparison uses simulator captures. The prototype study records the alternatives considered. The [mobile app specification](../system-specs/modules/mobile-app.md) describes the implementation.

## What should feel familiar

People should know how to leave a screen before they read it. They should also be able to tell which computer will receive their next action. Give each part of the interface one job.

1. **The leading control tells you how to leave.** A chevron returns through a hierarchy. A round × dismisses a presentation. A root page has no artificial exit. If leaving ends a session, ask what to do before ending it.
2. **The title tells you where you are.** Use the service name during setup and the destination during a session. Add the system title menu only when the title can change. A static title has no chevron.
3. **The trailing controls act on this view.** Put related tools together on the system glass background. Keep the most frequent actions visible. When space runs out, move lower-priority tools into More.
4. **The content owns the task.** Keep the login method, credentials and Connect together. A person can read from the destination through the fields to the action without searching the corners.

The practical test is to cover everything below the bar. You should still know what you are using, where to leave, and which actions are safe to tap repeatedly.

## Design for the hand holding the device

A [CHI study of thumb reach](https://www.netlab.tkk.fi/~oulasvir/pubs/paper2117.pdf#page=1) found that screen size, hand size and grip all affect the area reachable with one thumb. A diagram of one person’s reach cannot predict everyone’s. Follow [Apple’s Duo guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) and let the system choose the rail edge. Use the current window, reserved fold region and margins to place controls.

[One-handed tapping research](https://graphicsinterface.org/proceedings/gi2008/gi2008-8/) found that participants were most accurate at the edges, yet rated targets nearer the center more comfortable. They also performed differently with each hand. In RelayBar, that argues for predictable navigation at the edge and keeping repeated form actions close to the fields. The studies predate Duo. They help define what to test on a foldable.

- **Keep the next action nearby.** On the cover, leave Back, Search and the current page’s menu on the rail. On Home, show Search and Screen. If a sidebar already shows the host and Settings, remove the duplicates. Keep the folder menu anchored as files scroll.
- **Keep input and navigation together.** For ports, show digits and the system Next or Go key on the same keyboard. Next advances one field. Go opens a valid website. Match those actions on hardware Return and leave space for the form by omitting an accessory bar.
- **Avoid a reach across the hinge.** In book position, keep all fields, recovery actions and the primary button together on the rail side. In tabletop position, prefer the lower pane. Show optional orientation or help in the other pane. If the keyboard crowds out the preferred pane, use the larger usable one. Keep the same editable controls alive as they move.
- **Protect the session.** Put the exit by itself, away from Display and Control. A mistaken tap while reaching for a tool must be reversible. Keep the destination visible at confirmation.
- **Test both hands.** Check that the same task works with a left or right rail, one thumb on the cover, two hands on the inner display and a keyboard in the lower pane. A simulator can show an overlap. Physical use is still needed to judge comfort.

### Check reach on a real Duo

Run the same short route with each hand on the cover, then with the inner display open. Start from the same folder and alternate which layout goes first.

| Route | What to observe |
| --- | --- |
| Scroll a long folder, filter it and clear the filter | Count wrong taps and grip changes. Note whether the thumb covers the result. |
| Open Screen, edit the port and switch back to Files | With the keyboard up, watch for reaching across the hinge, a field jumping or losing the draft. |
| Enter a sample desktop, open Display and return to the document | Check for accidental exits and whether the person can recover without reconnecting. |

Record completion, wrong taps, grip changes and a short comfort rating separately. Ask which action felt awkward before suggesting a different layout. Treat a faster route that causes unwanted disconnects as a regression.

## Match placement to consequences

| Surface | Leading | Title | Trailing | Result |
| --- | --- | --- | --- | --- |
| Hosts | Empty | Hosts | Screen and Settings, grouped | Open the selected destination. Keep the address draft. |
| Folder pushed on a stack | Back | Folder name | Search and Folder menu in the workspace bar or rail | Return one level with the scroll position and selection intact. |
| Settings with immediate changes | Close | Settings | Empty | Leave with the changes already applied. |
| Edit a DCV bookmark in place | Close Screen | Amazon DCV | Empty | Save Changes updates the bookmark. Cancel Edit leaves the saved entry intact. |
| Screen setup | Close | Screen Sharing or Amazon DCV, with a menu | Empty | Return to the previous workspace. Close opens no connection. |
| Connecting | Cancel | Destination | Empty | Cancel this connection attempt and return to the form. |
| Live desktop | Close, labelled Disconnect from the host | Host, static | Display and Control, grouped | Ask before ending the desktop. Keep its SSH connection open. |
| Private DCV in RelayBar | Close, labelled Disconnect from the host | Host, static | Only tools the web view supports | End the private browser session after confirmation. |
| Direct DCV in a browser | Browser controls | Browser controls | Browser controls | Returning to RelayBar shows the draft. Closing the draft cannot sign out of the external browser. |

Back and Close must never compete for the same level. In a pushed child inside a sheet, Back pops the child. Close returns when the sheet root returns. A pane-local × closes just that pane. The existing Home gesture and floating file location bar stay in their respective surfaces. A second toolbar must not repeat Back, Search or Settings.

Give sign-in, the website picker and comment drafts the same neutral Cancel control. Keep the next step directly below the fields. Show the fingerprint and sign-in methods before Trust and connect. Let the whole column scroll at large text sizes. Use the same blue focus ring for address, username, password and port cards.

For a draft editor use the native cancel and confirm roles. On a system that renders those roles as × and ✓, name the buttons **Cancel editing** and **Save changes** for VoiceOver. Omit Save on an auto-saving page. Reserve Done above a keyboard for dismissing the keyboard.

## Returning to a file

Use one tappable card across iPhone, Duo and iPad. The leading symbol tells the reader whether the next tap resumes a document, opens an image or plays a video. Keep the title and location together. Show the saved heading for a document, or a short excerpt when the heading is missing. The entire card is one action. The arrow is a cue and has no separate hit area.

Keep the title and position easy to scan. When time and action cannot share a line, place the time below the action. At accessibility sizes, let the words use the space of both symbols and let the path wrap. In Recent, show the location and time without repeating the excerpt. Check a long filename beside a short one in the same row. Both titles should have room to wrap.

## Screen, from opening to leaving

### Choose a service

Use a single inline navigation title with a native title menu containing **Screen Sharing** and **Amazon DCV**. Check the current choice. Hide the menu when only one service is available. The title and menu move together. Keep the trailing slot empty during setup.

The cost is one more tap to discover the alternate service on iPad. The alternative with a visible service picker puts two different choices above the credentials or pushes the login method into an extra row. The title menu leaves one visible choice adjacent to the fields it changes. Check this with a first-time DCV user before rollout. Someone without an SSH connection should start on DCV.

| State | First content | Next choice | Main action |
| --- | --- | --- | --- |
| Screen Sharing | Computer name and SSH state | Mac User or VNC Password | Connect |
| Amazon DCV | Open a desktop and a short destination hint | Direct or Via SSH, only when available | Open in Browser or Open over SSH |
| Sign-in failure | Same computer and fields | Inline explanation with Mac setup help when applicable | Try again |
| Saved login | Same computer and method | Using saved password with a separate Forget action | Connect |

Keep Address and Name visible on populated DCV fields. Name is optional. Save Desktop is secondary and explicit. Preserve the DCV address when switching services. Retain the Screen Sharing method, port and account on the same host and clear typed secrets. Opening the provider menu, editing a field and restoring a saved login initiate no network activity.

### Connect in place

Use one stable presentation and one session owner across loading, sign-in, the first frame and the live desktop. Keep the title slot and leading target stable. Move the form out when the first frame arrives, let the canvas use the available area and show the destination name. Give the live bar a dark appearance continuous with the canvas. The title loses its menu. Display and Control join the trailing group. Start view-only and distinguish control with a filled symbol, tint and accessibility value.

On iPad, a sheet that closes just as a full-screen viewer opens introduces a second presentation and a focus transition. The current viewer ties its lifetime to its view. Keep the same presentation when the window resizes or a Duo folds. Changes in available width should update layout only.

### Leave safely

Keep the × in the same semantic position. During a live session, its accessible name is **Disconnect from Studio Mac**. Tapping it opens a native confirmation anchored to the button. The confirmation asks **Disconnect from Studio Mac?** and explains **Your SSH connection stays open.** Disconnect ends the desktop and returns to setup. Cancel or dismissing the confirmation keeps the desktop, zoom and control state. Restore focus to the previous target. Announce the transition to assistive technology.

Both the symbol and the extra step matter. A power symbol can imply shutting down the other computer. Placing it between Display and Control makes it easy to hit accidentally. A deliberate disconnect costs one confirmation. Every ordinary tool remains a single tap.

Escape should cancel a confirmation before leaving a screen. With remote input focused, preserve Escape as a remote key. Provide a keyboard-accessible local exit through the toolbar. Apply the same confirmation to any local dismissal gesture while live. Network loss returns to setup with an explanation and no confirmation.

## Materials and geometry

The measurements below are RelayBar design targets. The operating system owns the bar, outer insets, safe areas, corner radii, glass grouping and placement. Measure the rendered result in points.

| Element | Intended treatment |
| --- | --- |
| Navigation buttons | Native SwiftUI toolbar items. Prefer the built-in close, cancel and confirm roles. Use default symbol weight and sizing. Let the system supply Liquid Glass. |
| Shared actions | One native group for up to two frequent tools. Give a destructive action its own confirmation. Never draw separate effects inside a glass group. |
| Title | Inline system navigation title, centered in the available pane on horizontal bars when space allows. Do not add an invisible balancing button. Use a short display name with an accessible full name for long hosts. |
| Hit regions | At least 44 × 44 pt for each action. Measure hit frames separately from visible icon bounds. Prevent overlap and make each segmented choice individually accessible. |
| Form | Use 20 pt side insets where they fit. Cap the readable width around 410 pt on phone and 484 pt on a wide tablet. Start 24 pt below the navigation safe area on phone and 12 pt in a short window. On a wide iPad, use about 8% of the available height, capped at 92 pt. |
| Rhythm | Leave 12–14 pt within a related group, 20 pt between groups. Use a 48 pt host mark alongside title and status at ordinary sizes. Omit it if it crowds larger text. |
| Credentials | Opaque HouseStyle card, 18 pt radius, 16 pt horizontal padding and 54 pt minimum rows. Align editable values to the same leading edge. Use the same spacing for direct DCV. |
| Primary action | Native large glass-prominent button using the app accent and a contrasting label. One per task. Follow the form width. Keep supplementary actions visually secondary. |
| Desktop | Dark live chrome, system glass controls and an unbroken canvas. Keep controls off remote pixels when they would block interaction. |

Use the [shared palette](../system-specs/shared/house-style.md) and [motion settings](../system-specs/shared/motion.md). The [Apple button guidance](https://developer.apple.com/design/human-interface-guidelines/buttons) gives the touch target baseline. [SwiftUI toolbar grouping](https://developer.apple.com/documentation/swiftui/toolbarcontent/sharedbackgroundvisibility(_:)) explains the shared glass background. Apply a glass button style directly only outside a toolbar that already provides it. Use the system's response to Reduce Transparency and Reduce Motion.

### Color and emphasis

Use HouseStyle paper, ink, secondary text and opaque fields. Set a field’s hint in the secondary text color and entered text in ink. Write a cleared port as an example (“e.g. 5900”) so the person can tell it is empty. Keep the field name when the hint disappears. At larger sizes, stack labels above values and shorten the hint while preserving its full accessible name.

The action color is deep blue in light appearance (`#2456A6`) and pale blue in dark appearance (`#91B8FA`). Use it for links, selection and the one enabled primary action. Pair it with light or dark ink for the label. Use neutral symbols for dismissal and utility actions. Reserve destructive styling for the action that causes the loss. Supply a text or shape cue for every state that color conveys.

Use [WCAG contrast guidance](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) as a measurement target. Check normal text at 4.5∶1 against the rendered surface. For [essential graphics and control boundaries](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html) use 3∶1. A passing palette sample alone says little about pixels on glass. Inspect both appearances, disabled buttons, large text and reduced transparency.

## When space changes

- **Compact phone.** Preserve the exit first. Move secondary tools to More before shortening the destination. Keep the title menu tappable. In landscape or with the keyboard visible, collapse the descriptive line before reducing the separation between controls.
- **Duo.** Use the system's current toolbar edge. When it supplies a side rail, the first rail position is the exit. Allow the system to align the title to the content edge. Keep the form and action in a single usable pane. Never pin an additional × above the form. Test both poses and transitions.
- **iPad.** Use the available window width. A narrow split window uses the compact rules. In a wide window keep the form aligned on a single axis. Preserve the same session through resizing, including keyboard ownership and zoom.
- **Compact Home.** At accessibility sizes, group the mark and chevron with the first line of the computer name. Keep the account and connection state below, with the full width available to each. The whole block switches hosts. Use “Search or open” on the tall phone layout and keep the longer spoken address hint.
- **Start and its sidebar.** Give the header its measured height. Keep the Screen button at least 8 pt clear of the Search field. When the title needs space, use the round display button and keep the spoken name “Open Screen”. At accessibility sizes, stack account and connection status. Place a website’s port on a single line under its name before the digits start wrapping.
- **Larger text and localization.** Replace the segmented choice with an accessible labelled menu when the choices no longer fit. Put labels above values. Allow helper copy and errors to wrap. Make the final action reachable by scrolling and keep focus visible. Use leading and trailing anchors in right-to-left languages.
- **VoiceOver and keyboard.** Order focus by task. Exit, title or service menu, tools, fields and the primary action should form a predictable sequence. Expose state in words for Control, saved credentials and the connected destination. A keyboard dismissal cannot trigger Connect or Save.

## What the prototype established

The [navigation study](media/155/top-bars.html) compares SwiftUI screens with synthetic destinations on iPhone, Duo and iPad. It covers the two Duo displays separately. The native close role keeps a round × on horizontal toolbars and uses the system rail on Duo. A labelled confirmation disambiguates leaving a live desktop. The title menu preserves the first visible row for the destination and lets each task keep one visible choice.

An early iPad prototype paired light text with a pale button at about 2.1∶1. Changing the label with the surface improved the sampled contrast to about 7.2∶1 in light mode and 7.8∶1 in dark mode. These are prototype measurements. Check the shipping control separately after a material or tint change.

## Review one change at a time

1. Open Hosts, a folder, Settings, Edit Desktop and Screen. Confirm that only a root has no exit. Check each exit's visible state, accessible name and result. Check that cancelling a bookmark edit preserves the saved destination.
2. Switch services on a 320 pt test layout, a typical phone, Duo, a split iPad and a wide iPad. Verify the same navigation order. Inspect safe areas, right-to-left layout, large text, a long hostname, a refused login, the keyboard and both appearances.
3. Compare the enabled button label with its actual rendered background in both appearances. Target at least 4.5:1 for ordinary text. Include Increase Contrast and Reduce Transparency. Check the disabled control alongside the next available action.
4. Connect, toggle Control, open Display and cancel a disconnect. There should be one live viewer, one exit, no duplicate SSH login and no lost input focus. Confirm Disconnect once, then close setup. Confirm that the SSH workspace still opens files.
5. Use the same HouseStyle controls in a new form. Start with `MobileFormPage`, `MobileFieldRow`, `MobilePrimaryButton` and `MobileSecondaryButton`. Leave system toolbar grouping to SwiftUI. Check Hosts, Settings, the Reader, website consent and both Screen services together.

The Mac keeps its native window buttons. Explain which session ends before disconnecting. The offline sample should always identify itself as a sample.
