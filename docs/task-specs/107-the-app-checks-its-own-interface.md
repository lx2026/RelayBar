# Task 107 — The installed app checks its own interface

Status: In progress — item 5 is built on `fix/interface-check-finishes` and ran once on screen from a built bundle: the copy no longer crashes and the full-screen and Open Folder… failures are gone; the Services judgement, the held letters after ⌘F, the header path and ⌘[ wait for a run, and the installed build for its own (see the [verification record](../verification/107-the-app-checks-its-own-interface.md#third-round-the-check-finishes))

## Outcome

The installed RelayBar proves that what a person does in the file window works, and Command-O, Command-F and every other shortcut of the menu bar work again.

In RelayBar 2.0.0 (41) a menu shortcut pressed in the file window does nothing. The log line that Open Quickly… writes has not appeared since build 40 began writing it. No test caught this, because every test either runs in a window that is never shown or reads that a menu item has its key. Nothing presses the key in the running app.

## Delivery Boundary

Included: a check that runs from the built or installed bundle and drives the real interface, its first rows (the menu bar and its shortcuts), the cause of the lost shortcuts and its fix, `AGENTS.md`, the build and release guide, the verification guide and tests.

Excluded: the list of everything the separate reader app did and the rows that prove it ([Task 108](108-nothing-the-separate-reader-did-is-lost.md)). The mobile app is unchanged: the fault is in how the Mac app installs its menu bar, and the mobile app has no menu bar.

## Work

1. **The check.** `RelayBar.app/Contents/MacOS/RelayBar --check-interface` starts a second copy of the app as a person would start it, with the same scenes and the same delegate, and drives it.
   - It runs on its own data: an empty home for preferences, the catalog, defaults and saved window state, and a small library it generates (Markdown, JSON, text, an image, a folder inside). It never reads or writes the owner's preferences, catalog, defaults or files, starts none of the owner's tunnels, checks for no update and changes no login item. A running RelayBar is left as it is.
   - Keys and pointer presses are posted to the app's own event queue, so each takes the path an event from the keyboard takes from `NSApplication.sendEvent` on: the key window, the reader's key handling, then the menu bar. It needs no Accessibility or Screen Recording permission.
   - Each row is judged by what the interface shows: the main menu AppKit holds, the first responder, and what the window's views contain. A value in the store alone does not pass a row.
   - It prints one line per row with `passed`, `failed` or `skipped` and a reason, and exits 0 only when every row passed. `--pictures <folder>` writes a picture of the app's own window for each row, drawn by the app from its own views; a failed row always gets one.
   - It uses the screen and takes the keyboard while it runs. It starts only when the keyboard and pointer have been idle for five minutes, or at once with `--now`, and it stops and closes its windows the moment the person uses either.
2. **The menu rows.** For each item of the menu bar that has a key: the key reaches its command while the file window is key. The rows are run at each of these points: just after Remote Files… opened the window; with a folder open; after the popover was shown and closed again; after Settings or Plugins was key and the file window is key again; after the app was left and came back. At each point the menu bar holds the reader's menus. Quit is checked by its menu item, not pressed.
3. **The cause and the fix.** Find, with the check, why the shortcuts do not arrive, and fix it so that they arrive whatever else changes the app's menu bar. The check must fail on the tree before the fix, for the reason the owner saw.
4. **The rule.** `AGENTS.md` Local install runs the check from `/Applications` and counts a build as done only when no row fails. The verification guide says which claims need the check: a claim about a key, a menu, a click or what a window shows is proven only by a row of this check or by the owner, never by a test in a window that is not shown.
5. **What the run on build 42 showed** ([record](../verification/107-the-app-checks-its-own-interface.md#second-fix-on-screen)).
   - The reopen event is sent by another process, so the copy takes it on the main thread as it takes the Dock's; the stages after `settings` run.
   - A key row waits until its item can be enabled, updates the menu, and reports the item's state as it was when the key was pressed.
   - The ⌃⌘F row waits for the window to finish entering full screen before it leaves, and "after full screen and back" fails while the window is still in full screen. A row that types after ⌘F waits for the window to settle.
   - The Services row prints which menu the app holds as its services menu and which the item shows. RelayBar puts its services menu back when its app menu opens, not only when a change is announced.
   - Two things a person might meet are tried and, if real, fixed: ⇧⌘O in the first second after the window first opens, and typing at once after ⌘F in the full-screen viewer.

## Acceptance

- On the tree before the fix, the menu rows fail and their lines say what the menu bar held.
- From `/Applications`, the check passes every row; its output and pictures are in the verification record.
- The owner's preference documents, catalog, defaults and the running RelayBar are the same before and after a run.
- A run does not start while the person is using the Mac, and stops when they return.
- The suites, parity and `git diff --check` pass.
