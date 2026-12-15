# Application Shell

RelayBar is a native SwiftUI `MenuBarExtra` application for macOS 14 or newer. It also hosts the reader, which was once a
separate app, in its own process; see Reader window below.

## Contract

- The app runs as a menu-bar accessory with no Dock icon (`LSUIElement`), except while Files or Screen is open.
- Clicking the menu bar icon after a hidden launch shows the popover on the first click.
- The popover is a 380 × 500 point window containing the tunnel list, Keep
  Awake or the profile editor. Its size, header height and icon-button shape are defined
  once, in `RelayBarPopoverLayout`.
- The popover, the Settings window and the Plugins window draw with the shared house palette ([House style](../shared/house-style.md)):
  paper behind the popover, ink and muted text, line hairlines and fill for
  hover. Paper Appearance, on by default, chooses the warm paper form or the
  standard macOS colours; switching it redraws open windows at once and keeps
  every view's state.
- Each screen starts with a 44-point header bar and a hairline below it. The
  list's header has "RelayBar" in 13-point semibold 16 points from the leading
  edge, then a 12-point secondary summary ("All stopped" when no tunnel is
  starting, retrying or running, "N active" otherwise, nothing when there are
  no tunnels), then, when any tunnel has failed, a red warning triangle with
  "1 issue" or "N issues". The trailing controls are Settings (gear) and Add (plus). The title, summary and issue count form one
  accessibility header element labelled, for example, "RelayBar, 5 active, 1
  issue". The profile editor's header has the Back button (`chevron.left`) 9
  points from the leading edge and its title in 13-point semibold.
- Header icon buttons are 26-point rounded squares (radius 7) with no resting
  fill, a faint fill under the pointer and a stronger one while pressed. A
  row's buttons are 24-point versions of the same shape. The footer uses compact text buttons with icons for Files, Screen and Keep Awake. Hover fills and
  hover-revealed controls are cleared when their window stops being key, so
  nothing is still highlighted when the popover next opens.
- With no tunnels, Get started shows two equally prominent choices, **Browse
  Remote Files…** and **Add Tunnel…**. The 46-point footer keeps **Files** and **Screen** at the left even with no tunnels. Keep Awake, when enabled, and Quit stay on the right.
- The list has no cards or dividers. Its content is inset 4 points at the top,
  6 at each side and 16 at the bottom. Named group headers are 28 points high
  with 6 points of extra space above every header but the first; rows are 48
  points high with an 8-point corner radius, and the row under the pointer has
  a faint rounded fill. The list fades out over its last 16 points through an
  alpha mask; at the end of the list the bottom inset keeps the last row clear
  of the fade. Six rows and three group headers fit without scrolling. Row and
  group-header contents are described in
  [Tunnel management](tunnel-management.md).
- Every popover scroll view (the list and the profile editor) scrolls only
  vertically. It uses the thin overlay scroller whatever the system "Show
  scroll bars" setting, and applies it again when
  `NSScroller.preferredScrollerStyleDidChangeNotification` is posted and
  whenever its document is laid out, so the viewport is normally the full
  width. Under either scroller style the document is exactly as wide as the
  clip view: the popover's width less the width the scroller is measured to
  take, which is zero on the overlay scroller. Its content is that width
  minus balanced insets (16 points in the editor, 6 in the list) and never
  wider, so long text, focus rings and intrinsically wide controls cannot
  create a horizontal scroll range or shift content against an edge, and on
  a legacy scroller the content narrows rather than running underneath it.
  The backing scroll view has no horizontal scroller or horizontal
  elasticity. It corrects horizontal drift once per bounds change. Nested
  notifications during that correction leave the clip view alone. Field labels
  appear once; native picker labels are hidden where a custom field label is
  present. The editor's form keeps its cards and its circular rule buttons.
- The menu-bar glyph is the Route mark, drawn in code as an 18 × 18 point
  template image: at 45% alpha when no tunnel is starting, retrying, running or
  failed; at full strength when any tunnel is starting, retrying or running;
  and, when any tunnel has failed, at full strength followed by an exclamation
  mark (25 × 18 points). A failure takes precedence. The status item shows the
  icon only; its accessibility label names the app and the counts, for example
  "RelayBar, 2 tunnels active, 1 failed", and is carried by the image's
  accessibility description, which is what the menu bar reads.
- Both remote files buttons open the reader on its start page
  ([Reader](reader.md#start-page)), close the popover and bring RelayBar
  forward with the file window key. The help reads “Connect to an SSH host
  or open a folder” and the accessibility hint reads “Opens the Remote Files window”.
- Settings has a Plugins row whose button opens or focuses the Plugins window described in [Composition](../shared/composition.md).
- Settings in the header’s **…** menu, or Command-comma while the popover is
  open, opens the **RelayBar Settings** window, or focuses it when it is already
  open, and brings RelayBar forward over the app in front. The Plugins window
  does the same; it can be minimised, and when the reader is not running it
  starts it with its window closed, so the reader's plugins are on the map. The window is titled and closable, not
  resizable, 480 points wide and always exactly as tall as its content: it
  grows and shrinks, keeping its title bar in place, when a Launch at Login
  note or an update status line appears, and it never
  scrolls. Command-W and Escape close it. It is created the first time it
  opens, not created when the app runs without windows, and closed on quit.
- It is one page with no pane switch. Top to bottom: a General box (Launch at
  Login, Automatic Updates, SSH Retry Limit, Plugins), the retry caption, a box
  with the reader's Show remote folders switch, a Previews box with one row per
  reader format (its name, a Size limit pop-up of 1, 2, 5, 10, 20, 50 or 100
  MiB up to the format's own maximum, and a switch; Video has no limit), an
  About box, and a bottom row with "Uses macOS SSH" and the Website and GitHub
  links. The reader's rows are bound to `ReaderPreferences`, so they work with the
  reader closed or open; while the open reader runs a file operation the Show
  remote folders switch is held still, and a format's limit is dimmed while
  the format is off. A RelayBar document saved while Settings had RelayBar's
  own Previews box still holds its `previews` key, which is read past and
  dropped at the next save. Boxes are rounded 10-point cards with a
  hairline edge on the panel-coloured window; rows are inset 14 points with
  dividers inset on both sides; every toggle is a small switch.
- The Launch at Login switch registers or unregisters the main app as the current user's login item through `SMAppService.mainApp` — no helper executable, launch daemon or elevated privilege. Its approval, not-found and error notes appear under its description.
- The General box's second row is **Automatic Updates**. It controls
  the preference document's scheduled-check choice, imported once from Sparkle's
  native preference and applied only after a successful save. It defaults off, checks at
  a seven-day interval when enabled, and cannot enable automatic download or
  installation. Settings and application activation do not initiate checks.
- The General box's **SSH Retry Limit** number field and stepper set 0–100
  retries globally for forwarding profiles, defaulting to 10. Its caption
  explains that 0 disables retries; supporting text describes exponential
  waiting from 5 seconds to 5 minutes and a reset after 1 minute connected. A
  stepper click is persisted immediately; a typed number is persisted only
  when committed with Return or by leaving the field, clamped into 0–100, so
  intermediate digits never reach running tunnels. Closing the window or
  switching away from it ends editing first, so a typed number is kept. The
  value is exposed to accessibility as a retry count or Off.
- The system login-item status is authoritative; no second enabled flag is persisted. Approval-required and not-found states keep the toggle off, while an operation error remains visible without overriding the system-reported toggle state, so failed changes stay truthful and retryable. Approval-required links to the macOS Login Items settings, and the displayed state refreshes when the app becomes active.
- A login launch opens the same menu-bar-only app; saved forwarding profiles stay stopped until the user starts them.
- The standard About panel and Settings show the marketing version, such as
  “Version 2.0.0”. If the version is absent, Settings shows the available build
  or “Version unavailable”. Its copy button includes the name, version and
  build for diagnostics and shows a checkmark for 1.5 seconds. Its
  **Check for Updates…** button exposes only transient
  checking/current/error text, on a line under the version, and starts one
  user-initiated Sparkle check; a found update continues in that same check's
  standard Sparkle window. The bottom row's links open the canonical website
  and GitHub repository. Closing Settings clears inline claims.
- Updater state never changes the menu-bar glyph, tunnel-list header, Settings
  button, or list content. Before an update-driven relaunch, active tunnels
  produce a modal decision naming their count: stop them and install, or keep
  them running and defer installation until they are stopped. A deferred
  install remains visible in Settings with its current tunnel count, and the
  installer is resumed only after termination callbacks confirm every managed
  SSH master and control helper has exited. Stop sends SIGTERM, then escalates
  a surviving child to SIGKILL after a bounded grace period so update relaunch,
  quit, logout, and shutdown cannot wait indefinitely.
- A maintainer-only `--maintainer-update-feed` launch argument can override the
  bundled production feed only for an explicit-port, plain-HTTP loopback URL
  on `127.0.0.1`, `localhost`, or `::1`. The override is process-scoped and is
  not persisted. An invalid requested override prevents the updater from
  starting; an ordinary launch uses the signed HTTPS production feed.
- Quit stops all managed SSH processes before terminating the app.
- Quit has one path. The reader, when running, with its window open or
  closed, shuts down first by its own protocol (10 seconds after its work was cancelled at most), then RelayBar's
  features unload within their 20-second bound, and AppKit gets one reply.
  Quit RelayBar chosen from the menu bar, or Command-Q, while any tunnel is
  starting, retrying or running asks once: "Quit RelayBar?", "Running tunnels
  will stop.", Cancel and Quit. The popover's Quit and quitting at logout do
  not ask.
- The executable's entry point (`RelayBarMain`) looks at its first argument before anything else: `--check-remote-files` runs the headless remote files check and `--check-interface` the interface check ([Build and release](../operations/build-and-release.md#commands)); neither starts the app in its own process. The check's copy is started with `--interface-check-driver`, which only a bundle whose identifier ends in `.interface-check` accepts; it starts the app as usual with no update service and no login item change, and drives it. Any other arguments start RelayBar as before.
- Only Debug builds recognize the explicit preview-window launch mode. Release builds always enable normal configuration
  persistence, regardless of preview-looking arguments or
  the containing folder's name.

## Keep Awake

The built-in plugin is enabled under System and starts without a session. Its first choice is **Normal** unless the Mac already has system sleep disabled. Click the cup in the footer, choose a duration and click a mode. **Keep System Awake** prevents idle system sleep and lets the display sleep. **Keep System & Display Awake** prevents idle display and system sleep. It leaves the screen saver, lock, brightness and explicit sleep controls alone. Use an unlocked Mac for desktop UI tests.

The footer shows the time remaining, **Awake** for an indefinite session or **Paused** on battery. The panel shows the end time. Back returns to the list without stopping. **Normal** ends the session immediately.

Duration defaults to one hour. The other choices are 15 or 30 minutes, 2, 4 or 8 hours and **Until Stopped**. Changing duration starts a fresh interval. Switching modes preserves the deadline. **Only on AC power** releases the assertion on battery and resumes when AC returns if time remains. Sleep and time on battery count. The choices last until the plugin is unloaded or RelayBar quits. No session restarts at launch.

**Closed-Lid Mode** is the fourth choice. It reads the Mac’s current `SleepDisabled` flag from the I/O Registry when the service starts, when the footer appears, while the panel is visible and after a change. The footer shows **Sleep off** while enabled. **No Session** replaces **Normal** and stops only the session. A display session can run alongside the override. Its timer, AC-only switch, expiry, plugin removal and quitting RelayBar leave the system setting alone.

Selecting the fourth row shows the exact command, administrator requirement and effect on all users, including battery operation and persistence after restarting. Cancel and Back make no request. Confirming asks macOS to run `/usr/bin/pmset -a disablesleep 1` or, for **Restore Sleep…**, `/usr/bin/pmset -a disablesleep 0`. RelayBar receives no password. It checks the flag again before and after authorization, blocks duplicate requests, and disables the control if the flag is unreadable. A cancelled or failed operation has an inline message. Restoration can put a closed Mac to sleep immediately. The override has no effect on the screen lock policy.

## Screen window

**Screen** opens one resizable window with a search field, saved desktops and **Add Desktop…**. Each [provider](server-viewers.md) supplies its own form. The footer raises the same window, including from the Dock, without resetting the search, selection or draft. A row shortcut can select a specific forward. The sidebar hides during an embedded session and returns on disconnect. Closing Screen releases its forms and embedded session. The tunnel and external clients remain running.

Screen and Files have separate window controllers. The key window determines the menus. Screen supplies Close, text editing and the standard Window menu. Switching back to Files restores the reader commands. The popover can dismiss independently.

## Reader window

The reader's root view (`ReaderRootView`) is hosted by `ReaderWindowController`
in an AppKit window: hidden title bar with the window controls placed by the
reader's own chrome, title "RelayBar", 1280 × 800 by default, at least 960 ×
640 below the title bar, frame saved under "RelayBar Reader", no tabs. Launch,
including at login, never opens it. Dropping a folder on it opens the folder.
The reader's store acts on this window, not on whichever of RelayBar's windows
is key.

- RelayBar has a Dock icon while either Files or Screen is open. Closing the last of those windows restores menu-bar-only operation.
- Closing the window (Command-W, the red button, File ▸ Close) hides it and
  nothing more ([Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md)):
  the reader keeps running until RelayBar quits, as the separate reader app
  went on after its window closed (`RelayBarComposition.readerWindowClosed()`).
  The window's views go with it and a new window draws what the reader kept:
  the folder on show and its selected file, Rendered or Source, the find and
  library search text, Select mode's selection, the Trash undo history and a
  comment being written. An export, upload, download, folder scan or remote
  delete that was running finishes; a notice that arrives meanwhile waits
  and starts its seven seconds when the folder is on show again. Video and
  sound pause, and a remote document is not polled while the window is
  closed. The reader's broker and its SSH services stay. Settings and
  Plugins act on the running reader at once.
- Opening RelayBar again raises Screen if it is the last active workspace and still open. Otherwise it shows
  the file window. An open one comes forward with its chooser (the start
  field, or Quick Open over a folder); a closed one comes back on its start
  page by the same path as the popover’s Files button
  (`RelayBarComposition.reopen()`), with the folder that was on show kept
  behind it ([Reader](reader.md#start-page)). Each way of
  showing the file window, Open Quickly… included, brings RelayBar forward
  over the app in front (`activate(ignoringOtherApps:)`, as the separate
  reader app did), so the keyboard goes to the window.
- Each time the file window is asked for, the system log gets one line under
  RelayBar's identifier, category `file-window`: `shown asked=popover`
  (Remote Files…), `shown asked=reopen` (opening RelayBar again) or
  `shown asked=menu` (Open Quickly…). It names no path and no host.
- While it is open RelayBar has a menu bar, built with AppKit
  (`RelayBarMainMenu`), installed as the app's main menu each time the reader
  window opens and kept there while it is open. SwiftUI treats the app's menu as its
  own: it sets its own main menu again when the popover closes, rewrites the
  items of whatever menu is the main menu when the app is shown again after
  Hide, and sets its own Services menu. `MainMenuKeeper` watches the app's
  main, Window, Services and Help menus, the menu bar's own items and the app
  menu's items, and puts RelayBar's back after any such change; it also puts
  back each top item's submenu, the app menu's items and the Services item's
  submenu as the app menu is about to open, since some changes announce
  nothing. In the running app `servicesMenu` reads back as another, empty menu
  even right after RelayBar's was set, while AppKit fills RelayBar's; the
  keeper sets it again only when something has changed it since. The previous menu returns when both workspace windows close. The app menu has About RelayBar, Settings… (Command-comma),
  Plugins…, Services (the app's `servicesMenu`, which AppKit fills), Hide,
  Hide Others, Show All and Quit RelayBar (Command-Q). File,
  Edit, View and Media are the reader's (`ReaderMenus`): Open Quickly…
  (Command-O), Open Folder… (Shift-Command-O), Close (Command-W, which closes
  the window and leaves RelayBar and the reader running); Undo (or Undo and Redo Typing
  while a comment is typed), the pasteboard items, Add Comment
  (Option-Command-M, while Comments is on), and one Find group (Find…,
  Find Next, Find Previous, Search Library…); Parent Folder (Command-Up Arrow,
  remote folders) and Refresh Folder (Command-R); and the Media commands. Each
  item is one of the reader's file actions at its `.appMenu` placement, drawn from
  the reader's registry (`ReaderKeys.FileActions`) and redrawn when a plugin
  adds or removes one; its key equivalent is the action's shared shortcut, and an
  item the focused view carries out, such as Copy, sends the selector RelayBar maps
  its `StandardCommand` to; its title, state and visibility follow the reader
  whenever AppKit validates it. No two items answer one key equivalent: a plugin
  whose action takes one another action holds fails on the Plugins screen. View also shows Enter Full Screen, which AppKit adds itself.
  The Window menu is the standard one. The Help menu is the app's `helpMenu`,
  so AppKit gives it the search field that finds menu items. Debug builds add
  the reader's Verification menu. Settings… and Plugins… open RelayBar's own
  windows.
- RelayBar is not sandboxed. Its Info.plist gives the reason macOS shows before
  it first reads Documents, Desktop, Downloads, removable volumes or network
  volumes: "RelayBar shows the folders you open from …".
- App-wide state the reader needs is set once at launch: the overlay scroller
  for WebKit's document scroll bars (the popover keeps its own overlay
  scroller either way) and a clean folder for the reader's session files,
  cleared again when the app terminates.

## Ownership

- `RelayBarApp` owns application lifecycle.
- `RelayBarRootView` owns popover navigation between the list and the editor.
- `RelaySettingsWindowController` owns the Settings window; `RelayBarComposition`
  creates it on first use and releases it when the app stops.
- `StatusItemGlyph` draws the menu-bar glyph and derives its state and
  accessibility label from the tunnels' phases.
- `RelayBarComposition` supplies the tunnel store and owns the feature runtime;
  each profile context owns its process lifecycle.
- `LaunchAtLoginModel` owns login-item state behind the injected `LoginItemServicing` boundary.
- `UpdateModel` owns the Settings-facing state behind a feature-owned
  `UpdateServicing` boundary. The Xcode app supplies Sparkle; SwiftPM tests
  supply an inert or injected service and cannot contact the update feed.
- `ApplicationAboutModel` owns bundle metadata, version copying, and canonical
  project-link routing.
- `ReaderHostFeature` (`reader/host`) supplies the reader's remote files
  through `RemoteFileBroker` while the reader runs, its window open or closed.
