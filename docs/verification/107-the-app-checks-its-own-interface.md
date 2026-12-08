# Task 107 verification

RelayBar checks its own interface: `RelayBar --check-interface` drives a copy of the built or installed bundle on screen, on its own data, and judges each row by what the interface shows ([Task 107](../task-specs/107-the-app-checks-its-own-interface.md)).

## Before the fix

The check was run through its idle gate, never with `--now`, on RelayBar 41 built from this tree before the fix. The build carried the check as it stands in this commit, except four later changes. Capital key equivalents are now matched as AppKit matches them; before, Services items with Shift-Command-M and Shift-Command-A were named on the Command-M and Command-A rows once SwiftUI's items had replaced RelayBar's, and those rows failed either way. A failed press now writes its state to the copy's log. The copy's preferences are now removed by their files. The reopen event is now sent from another thread, which may change the `opening RelayBar again` row; that row's result below is from the event sent on the main thread.

The check exited 1. The output, with the pictures folder shortened to its place in the repository:

```
started: idle 790 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win failed  active: false, frontmost: another app, key window: none, after 5.0 s
opened    menu bar holds the reader's menus        failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
opened    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
opened    ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
opened    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
opened    menu bar after Settings closed           failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
opened    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
opened    menu bar after hide and show             failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
opened    ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
opened    menu bar after minimize and restore      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
opened    Help menu is the app's help menu         failed  no Help menu; the menu bar held RelayBar, File, Edit, View, Media, Window
opened    Services in the app menu                 failed  the app menu holds About RelayBar, Settings…, Plugins…, Hide RelayBar, Hide Others, Show All, Quit RelayBar
opened    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
opened    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
opened    ⌘X Cut (by item)                         passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘C Copy (by item)                        passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
opened    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
opened    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
folder    a folder opens with a document shown     passed  Notes.md is shown
folder    menu bar holds the reader's menus        failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
folder    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
folder    ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
folder    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
folder    menu bar after Settings closed           failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
folder    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
folder    menu bar after hide and show             failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
folder    ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
folder    menu bar after minimize and restore      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
folder    ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
folder    ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
folder    ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
folder    ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
folder    ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
folder    ⌘R Refresh Folder                        passed  the file tree lists added-folder.md; the menu sent Refresh Folder
folder    ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
folder    ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it keeps its own undo
folder    ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it keeps its own undo
folder    ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
folder    menu bar after full screen and back      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
folder    ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
folder    Help menu is the app's help menu         failed  no Help menu; the menu bar held RelayBar, File, Edit, View, Media, Window
folder    Services in the app menu                 failed  the app menu holds About RelayBar, Settings…, Plugins…, Hide RelayBar, Hide Others, Show All, Quit RelayBar
folder    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
folder    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
folder    ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
folder    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
folder    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
popover   status item opens and closes the popover skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
popover   menu bar after SwiftUI's menu is set aga failed  another menu: RelayBar, Edit, View, Window, Help; key window: the file window; active: true
popover   menu bar holds the reader's menus        failed  another menu: RelayBar, Edit, View, Window, Help; key window: the file window; active: true
popover   ⌘O                                       failed  no item has ⌘O; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⇧⌘O                                      failed  no item has ⇧⌘O; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⌘,                                       failed  no item has ⌘,; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   menu bar after Settings closed           failed  another menu: RelayBar, Edit, View, Window, Help; key window: the file window; active: true
popover   ⌘H Hide RelayBar                         failed  the menu bar holds Hide RelayBar (enabled: false) but the menu sent nothing; the window did not show RelayBar hidden; file window key: true; first responder: NSWindow
popover   menu bar after hide and show             failed  another menu: RelayBar, Edit, View, Window, Help; key window: the file window; active: true
popover   ⌘M Open man Page in Terminal             failed  the menu bar holds Open man Page in Terminal (enabled: true) but the menu sent nothing; the window did not show the window minimized; file window key: true; first responder: NSWindow
popover   menu bar after minimize and restore      failed  another menu: RelayBar, Edit, View, Window, Help; key window: the file window; active: true
popover   ⌘F                                       failed  no item has ⌘F; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⌘G                                       failed  no item has ⌘G; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⇧⌘G                                      failed  no item has ⇧⌘G; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⌘A Search man Page Index in Terminal     failed  the menu bar holds Search man Page Index in Terminal (enabled: true) but the menu sent nothing; the window did not show the find field's text is selected; file window key: true; first responder: NSTextView
popover   ⇧⌘F                                      failed  no item has ⇧⌘F; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⌘R                                       failed  no item has ⌘R; the menu bar held RelayBar, Edit, View, Window, Help; key window: the file window
popover   ⌥⌘M Minimize All                         failed  the menu sent Minimize All but the window did not show: the comment field has the focus; first responder: none
popover   ⌃⌘F                                      failed  no item has ⌃⌘F; the menu bar held RelayBar, Edit, View, Window, Help; key window: none
popover   menu bar after full screen and back      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
popover   ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
popover   Help menu is the app's help menu         failed  no Help menu; the menu bar held RelayBar, File, Edit, View, Media, Window
popover   Services in the app menu                 failed  the app menu holds About RelayBar, Settings…, Plugins…, Hide RelayBar, Hide Others, Show All, Quit RelayBar
popover   ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
popover   ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
popover   ⌘X Cut (by item)                         passed  in the menu bar, disabled, receiver: false; not pressed: it writes the person's pasteboard
popover   ⌘C Copy (by item)                        passed  in the menu bar, disabled, receiver: false; not pressed: it writes the person's pasteboard
popover   ⌘V Paste (by item)                       passed  in the menu bar, disabled, receiver: false; not pressed: it reads the person's pasteboard into the window
popover   ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, disabled, receiver: false; not pressed: it reads the person's pasteboard
popover   ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
settings  Settings…: RelayBar active, key          passed  active: true, frontmost: RelayBar, key window: RelayBar Settings (RelayBar.SettingsWindow), after 0.0 s
settings  menu bar with Settings key               failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: RelayBar Settings (RelayBar.SettingsWindow); active: true
settings  Plugins…: RelayBar active, Plugins key   passed  active: true, frontmost: RelayBar, key window: Plugins (NSWindow), after 0.0 s
settings  menu bar with Plugins key                failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: Plugins (NSWindow); active: true
settings  ⌘O Open Quickly…                         passed  the file window is key, its Open field has the focus; the menu sent Open Quickly…
settings  menu bar holds the reader's menus        failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
settings  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
settings  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
settings  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
settings  menu bar after Settings closed           failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
settings  ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
settings  menu bar after hide and show             failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
settings  ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
settings  menu bar after minimize and restore      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
settings  ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
settings  ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
settings  ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
settings  ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
settings  ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
settings  ⌘R Refresh Folder                        passed  the file tree lists added-settings.md; the menu sent Refresh Folder
settings  ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
settings  ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it keeps its own undo
settings  ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it keeps its own undo
settings  ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
settings  menu bar after full screen and back      failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
settings  ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
settings  Help menu is the app's help menu         failed  no Help menu; the menu bar held RelayBar, File, Edit, View, Media, Window
settings  Services in the app menu                 failed  the app menu holds About RelayBar, Settings…, Plugins…, Hide RelayBar, Hide Others, Show All, Quit RelayBar
settings  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
settings  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
settings  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
settings  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
settings  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
returned  opening RelayBar again: active, window k failed  active: true, frontmost: RelayBar, key window: the file window, after 5.0 s
returned  menu bar holds the reader's menus        failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
returned  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
returned  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
returned  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
returned  menu bar after Settings closed           failed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window; key window: the file window; active: true
returned  ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
returned  menu bar after hide and show             failed  RelayBar's menu: RelayBar, View, Window, Help; key window: NSToolbarFullScreenWindow; active: true
returned  ⌘M                                       failed  no item has ⌘M; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  menu bar after minimize and restore      failed  RelayBar's menu: RelayBar, View, Window, Help; key window: the file window; active: true
returned  ⌘F                                       failed  no item has ⌘F; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘G                                       failed  no item has ⌘G; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⇧⌘G                                      failed  no item has ⇧⌘G; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘A Search man Page Index in Terminal     failed  the menu bar holds Search man Page Index in Terminal (enabled: true) but the menu sent nothing; the window did not show the find field's text is selected; file window key: true; first responder: NSTextView
returned  ⇧⌘F                                      failed  no item has ⇧⌘F; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘R                                       failed  no item has ⌘R; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌥⌘M Minimize All                         failed  the menu sent Minimize All but the window did not show: the comment field has the focus; first responder: none
returned  ⌃⌘F                                      failed  no item has ⌃⌘F; the menu bar held RelayBar, View, Window, Help; key window: none
returned  menu bar after full screen and back      failed  RelayBar's menu: RelayBar, View, Window, Help; key window: the file window; active: true
returned  ⇧⌘E                                      failed  no item has ⇧⌘E; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
returned  Services in the app menu                 passed  Services present; the app's services menu: this one
returned  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
returned  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
returned  ⌘X (by item)                             failed  no item has ⌘X; the menu bar held RelayBar, View, Window, Help
returned  ⌘C (by item)                             failed  no item has ⌘C; the menu bar held RelayBar, View, Window, Help
returned  ⌘V (by item)                             failed  no item has ⌘V; the menu bar held RelayBar, View, Window, Help
returned  ⌥⇧⌘V (by item)                           failed  no item has ⌥⇧⌘V; the menu bar held RelayBar, View, Window, Help
returned  ⌘↑ (by item)                             failed  no item has ⌘↑; the menu bar held RelayBar, View, Window, Help
returned  ⌘W Close                                 passed  closed; the menu sent Close
failed: 65 of 148 rows, 4 skipped as unproven
ended: 168 s, idle 958 s at the end; pictures in .build/interface-check/before-pictures-4
```

What the lines show:

- **The shortcuts are lost when SwiftUI takes the menu bar back.** At `popover` the main menu SwiftUI gave the app before the reader opened (`RelayBar, Edit, View, Window, Help`) was set again, as SwiftUI sets it when the popover closes. Nothing put RelayBar's back: the file window was already key. Command-O, Shift-Command-O, Command-comma, Command-F, Command-G, Shift-Command-G, Shift-Command-F, Command-R and Control-Command-F found no item. At `returned` SwiftUI did it unasked: after Hide and showing the app again, RelayBar's own menu object held SwiftUI's items `RelayBar, View, Window, Help`, and every reader shortcut after it found no item.
- **RelayBar does not come forward.** `Remote Files… makes RelayBar active` failed: five seconds after the file window was asked for while another app was in front, RelayBar was not active and no window of it was key. Opening RelayBar again with a reopen event also failed the row within five seconds.
- **There is no Help menu and no Services.** Every point's Help and Services rows failed.
- **Unproven: the popover.** No event in the copy shows the popover (the four `skipped` rows). The copy's log has the evidence: a posted click and one sent through `NSApplication.sendEvent` reach `NSStatusBarButton` in its `NSStatusBarWindow`, and the button's own `performClick` runs, yet no window appears. On this macOS the status item carries scene, replicant and expanded-interface-session state (`NSStatusItem` instance variables `_expandedInterfaceDelegate`, `_expandedInterfaceSession`; methods `_connectScene:`, `_willPresentContent:cancellationHandler:`): the menu bar is drawn by the system and a person's click reaches the app through that scene, not as an event. That the popover stays open after Remote Files… was not reproduced by the check.

## The cause

SwiftUI treats the app's menu bar as its own. The app's only scene is the `MenuBarExtra`, and SwiftUI sets its own main menu again when the popover closes, rewrites the items of whatever menu is the main menu when the app is shown again after Hide, and sets its own Services menu. RelayBar installed its menu when the reader opened and again only when the file window became key, so a change made while the window was already key stayed, and every reader shortcut beeped. Separately, every way of showing a window called the cooperative `activate()` since the windows were merged, which leaves another app in front when the request comes from the status item.

## The fix

- `MainMenuKeeper` keeps RelayBar's menu bar while the file window is open. It observes the app's main, Window, Services and Help menus and the menu bar's own items, and puts RelayBar's back after any change, on the main actor once the change has returned. When the reader closes, the menus the app had before come back and nothing is kept.
- The menu bar has a Help menu set as the app's `helpMenu` and a Services menu in the app menu set as its `servicesMenu`.
- Remote Files…, opening RelayBar again, Settings…, Plugins…, the update window and Open Quickly… bring RelayBar forward over the app in front, as the separate reader app did.
- Remote Files… closes the popover.

## First fix, on screen

The first fix watched only the main menu itself. The check was run on that build (RelayBar 42, `.build/interface-check/after-pictures-1`) and exited 1:

```
started: idle 960 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.1 s
opened    menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
opened    ⇧⌘O Open Folder…                         failed  the menu bar holds Open Folder… (enabled: true) but the menu sent nothing; the window did not show a folder panel; file window key: true; first responder: NSTextView
opened    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
opened    menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
opened    menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘M Open man Page in Terminal             passed  the file window is minimized; the menu sent Minimize
opened    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
opened    Services in the app menu                 failed  Services present; the app's services menu: another or none
opened    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
opened    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
opened    ⌘X Cut (by item)                         passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘C Copy (by item)                        passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
opened    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
opened    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
folder    a folder opens with a document shown     passed  Notes.md is shown
folder    menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
folder    ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
folder    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
folder    menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
folder    menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘M Open man Page in Terminal             passed  the file window is minimized; the menu sent Minimize
folder    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
folder    ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
folder    ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
folder    ⌘A Search man Page Index in Terminal     passed  all 5 characters of the find field are selected; the menu sent Select All
folder    ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
folder    ⌘R Refresh Folder                        passed  the file tree lists added-folder.md; the menu sent Refresh Folder
folder    ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
folder    ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it keeps its own undo
folder    ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it keeps its own undo
folder    ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
folder    menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
folder    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
folder    Services in the app menu                 failed  Services present; the app's services menu: another or none
folder    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
folder    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
folder    ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
folder    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
folder    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
popover   status item opens and closes the popover skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
popover   menu bar after SwiftUI's menu is set aga passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
popover   ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
popover   ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
popover   menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
popover   menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘M Open man Page in Terminal             failed  the menu bar holds Open man Page in Terminal (enabled: true) but the menu sent nothing; the window did not show the window minimized; file window key: true; first responder: NSWindow
popover   menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
popover   ⌘G Find Next                             failed  the menu bar holds Find Next (enabled: false) but the menu sent nothing; the window did not show the count moves to 2; file window key: true; first responder: NSTextView
popover   ⇧⌘G Find Previous                        failed  the menu bar holds Find Previous (enabled: false) but the menu sent nothing; the window did not show the count moves back to 1; file window key: true; first responder: NSTextView
popover   ⌘A Search man Page Index in Terminal     passed  all 5 characters of the find field are selected; the menu sent Select All
popover   ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
popover   ⌘R Refresh Folder                        passed  the file tree lists added-popover.md; the menu sent Refresh Folder
popover   ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
popover   ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it keeps its own undo
popover   ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it keeps its own undo
popover   ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
popover   menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
popover   Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
popover   Services in the app menu                 failed  Services present; the app's services menu: another or none
popover   ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
popover   ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
popover   ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
popover   ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
popover   ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
settings  Settings…: RelayBar active, key          passed  active: true, frontmost: RelayBar, key window: RelayBar Settings (RelayBar.SettingsWindow), after 0.0 s
settings  menu bar with Settings key               passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: RelayBar Settings (RelayBar.SettingsWindow); active: true
settings  Plugins…: RelayBar active, Plugins key   passed  active: true, frontmost: RelayBar, key window: Plugins (NSWindow), after 0.0 s
settings  menu bar with Plugins key                passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: Plugins (NSWindow); active: true
settings  ⌘O Open Quickly…                         passed  the file window is key, its Open field has the focus; the menu sent Open Quickly…
settings  menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
settings  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
settings  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
settings  menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘H Hide RelayBar                         failed  the menu bar holds Hide RelayBar (enabled: false) but the menu sent nothing; the window did not show RelayBar hidden; file window key: true; first responder: NSWindow
settings  menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘M Open man Page in Terminal             failed  the menu bar holds Open man Page in Terminal (enabled: true) but the menu sent nothing; the window did not show the window minimized; file window key: true; first responder: NSWindow
settings  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
settings  ⌘G Find Next                             failed  the menu bar holds Find Next (enabled: false) but the menu sent nothing; the window did not show the count moves to 2; file window key: true; first responder: NSTextView
settings  ⇧⌘G Find Previous                        failed  the menu bar holds Find Previous (enabled: false) but the menu sent nothing; the window did not show the count moves back to 1; file window key: true; first responder: NSTextView
settings  ⌘A Search man Page Index in Terminal     passed  all 5 characters of the find field are selected; the menu sent Select All
settings  ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
settings  ⌘R Refresh Folder                        passed  the file tree lists added-settings.md; the menu sent Refresh Folder
settings  ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
settings  ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it keeps its own undo
settings  ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it keeps its own undo
settings  ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
settings  menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
settings  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
settings  Services in the app menu                 failed  Services present; the app's services menu: another or none
settings  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
settings  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
settings  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
settings  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
settings  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
returned  opening RelayBar again: active, window k failed  active: true, frontmost: RelayBar, key window: the file window, after 5.0 s
returned  menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
returned  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
returned  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
returned  menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
returned  menu bar after hide and show             failed  RelayBar's menu: RelayBar, View, Window, Help; key window: NSToolbarFullScreenWindow; active: true
returned  ⌘M                                       failed  no item has ⌘M; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  menu bar after minimize and restore      failed  RelayBar's menu: RelayBar, View, Window, Help; key window: the file window; active: true
returned  ⌘F                                       failed  no item has ⌘F; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘G                                       failed  no item has ⌘G; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⇧⌘G                                      failed  no item has ⇧⌘G; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘A Search man Page Index in Terminal     failed  the menu bar holds Search man Page Index in Terminal (enabled: true) but the menu sent nothing; the window did not show the find field's text is selected; file window key: true; first responder: NSTextView
returned  ⇧⌘F                                      failed  no item has ⇧⌘F; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌘R                                       failed  no item has ⌘R; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  ⌥⌘M Minimize All                         failed  the menu sent Minimize All but the window did not show: the comment field has the focus; first responder: none
returned  ⌃⌘F                                      failed  no item has ⌃⌘F; the menu bar held RelayBar, View, Window, Help; key window: none
returned  menu bar after full screen and back      failed  RelayBar's menu: RelayBar, View, Window, Help; key window: the file window; active: true
returned  ⇧⌘E                                      failed  no item has ⇧⌘E; the menu bar held RelayBar, View, Window, Help; key window: the file window
returned  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
returned  Services in the app menu                 passed  Services present; the app's services menu: this one
returned  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
returned  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
returned  ⌘X (by item)                             failed  no item has ⌘X; the menu bar held RelayBar, View, Window, Help
returned  ⌘C (by item)                             failed  no item has ⌘C; the menu bar held RelayBar, View, Window, Help
returned  ⌘V (by item)                             failed  no item has ⌘V; the menu bar held RelayBar, View, Window, Help
returned  ⌥⇧⌘V (by item)                           failed  no item has ⌥⇧⌘V; the menu bar held RelayBar, View, Window, Help
returned  ⌘↑ (by item)                             failed  no item has ⌘↑; the menu bar held RelayBar, View, Window, Help
returned  ⌘W Close                                 passed  closed; the menu sent Close
failed: 31 of 150 rows, 4 skipped as unproven
ended: 158 s, idle 1118 s at the end; pictures in .build/interface-check/after-pictures-1
```

What passed: RelayBar came forward with the file window key after Remote Files…, with Settings key and with Plugins key; the Help menu at every point; the menu bar rows at `opened`, `folder`, `popover` (after SwiftUI's menu was set again) and `settings`. What failed:

- at `returned`, every row after Hide: SwiftUI rewrote the items of RelayBar's own menu, which a watch on the main menu alone does not see;
- Services at every point: SwiftUI had set its own Services menu;
- opening RelayBar again, as before the fix;
- Shift-Command-O at `opened`, with the Open field still focused;
- at `popover` and `settings`, Command-M, Command-G and Shift-Command-G, and at `settings` Command-H: the items read as disabled or the key sent nothing. The cause was not found; the copy's log now records the app's state at such a failure. The keeper was extended to the menu bar's items and to the Services, Help and Window menus. `testTheKeeperPutsRelayBarsMenuBackWhateverReplacesIt` replaces the main menu three times, rewrites its items to SwiftUI's titles and sets another Services menu, and finds RelayBar's back each time.

## Second fix, on screen

Run on 2026-12-08 from the installed, notarized RelayBar 2.0.0 (42): `/Applications/RelayBar.app/Contents/MacOS/RelayBar --check-interface --pictures .build/interface-check/42`. It started after 302 s without use, ran 102 s and exited 1. The run is incomplete: the check's copy crashed after the `settings` stage, so the `returned`, `files`, `closed`, `source`, `trash` and `export` rows never ran. Of the 121 rows that did run, 105 passed, 12 failed and 4 were skipped. The first fix had 31 failed rows.

| Failed row | Stage | What the check saw |
| --- | --- | --- |
| ⇧⌘O Open Folder… | opened | The item is enabled, the menu sent nothing and no folder panel showed; the Open field's editor had the focus. The same key passed in the other three stages. |
| Services in the app menu | all four | Services is present, but the app's services menu is another menu or none. |
| ⌘M Minimize, ⌘G Find Next, ⇧⌘G Find Previous | popover | The items are disabled with the file window key. |
| ⌘H Hide RelayBar, ⌘M Minimize, ⌘G Find Next, ⇧⌘G Find Previous | settings | The items are disabled with the file window key. |

The four skipped rows are the popover's: the check cannot show it.

Causes, read from the code, the copy's log, the pictures and the crash report. None was confirmed by running anything:

- **The crash is the check's.** `leftAndReturned` sends the reopen event to its own process from a detached task; an event an app sends to itself is handled on the sending thread, so the window was ordered front off the main thread and the copy trapped ("Must only be used from the main thread"). A reopen from the Dock arrives on the main thread. The check should have another process send it.
- **⇧⌘O in `opened` is the check's.** Open Folder… is disabled until the reader's catalog and scanning have started; the pictures of this stage show the start page's Open Folder… button grey until the row after. The check pressed the key in that first second and read the item's state four seconds later. A person meets it only by pressing ⇧⌘O in about the first second after the window first opens in a launch.
- **⌘M, ⌘G, ⇧⌘G and ⌘H in `popover` and `settings` are the check's, likely.** The ⌃⌘F row asked to leave full screen while the window was still entering it, macOS ignored that, and the window stayed in full screen: the pictures of the rows from ⌃⌘F on are screen-sized. Minimize is disabled in full screen, and the find field was empty when ⌘G was pressed because the typing fell in the animation that ⌘F starts when it leaves the viewer. Not explained: ⌘H passed in `popover` in the same state. Whether a person who presses ⌘F in the full-screen viewer and types at once loses the first letters is not known.
- **Services is probably the app's, and how is not known.** The Services item's submenu is not the menu AppKit fills. The row does not say which of the two was replaced. If it is real, RelayBar ▸ Services is empty; one look at that menu with the file window open settles it.

### Real events on the installed app

After the check, with the Mac still idle, pointer and key events were posted to the installed RelayBar itself, each click after a hit test:

```
frontmost before: com.apple.ActivityMonitor
== real click on the status item
clicked 1291,16
popover has Remote Files…: present: Remote Files…
== real click on Remote Files…
clicked 1345,455
frontmost after: frontmost: RelayBar com.lx2026.RelayBar
info: pid 9237 active=true policy=0 (0 regular, 1 accessory)
menu bar: menu bar titles: Apple | RelayBar | File | Edit | View | Media | Window | Help
popover still has Remote Files…: absent: Remote Files…
picture shots/42-start-page.png (window 40181)
== Command-O as the keyboard
sent o+cmd+hid as the keyboard
asked=menu lines: 1
== open and close the popover with the window open
clicked 1291,16
clicked 1291,16
menu bar after popover: menu bar titles: Apple | RelayBar | File | Edit | View | Media | Window | Help
activate: true
menu bar after activate: menu bar titles: Apple | RelayBar | File | Edit | View | Media | Window | Help
== Command-O again
sent o+cmd+hid as the keyboard
asked=menu lines: 1
picture shots/42-after-popover.png (window 40181)
== close the window
close: 0
windows after close: pid 9237 active=false policy=1 (0 regular, 1 accessory)
back to Activity Monitor: true
```

So, in the installed app, by real events: a click on the status item shows the popover; a click on Remote Files… brings RelayBar to the front with its seven menus and closes the popover; ⌘O reaches the menu; opening and closing the popover with the file window open leaves the seven menus, and ⌘O still reaches the menu; closing the window returns RelayBar to a menu bar app. The start page in the picture showed Recent Files, Recent Folders and Recent Hosts under the field, with the bar at the bottom.

### The run's output

```
waiting: the keyboard or pointer was used 0 s ago; the check starts after 300 s without use, or at once with --now
started: idle 302 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.1 s
opened    menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
opened    ⇧⌘O Open Folder…                         failed  the menu bar holds Open Folder… (enabled: true) but the menu sent nothing; the window did not show a folder panel; file window key: true; first responder: NSTextView
opened    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
opened    menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
opened    menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
opened    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
opened    Services in the app menu                 failed  Services present; the app's services menu: another or none
opened    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
opened    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
opened    ⌘X Cut (by item)                         passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘C Copy (by item)                        passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
opened    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
opened    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
folder    a folder opens with a document shown     passed  Notes.md is shown
folder    menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
folder    ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
folder    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
folder    menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
folder    menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
folder    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
folder    ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
folder    ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
folder    ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
folder    ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
folder    ⌘R Refresh Folder                        passed  the file tree lists added-folder.md; the menu sent Refresh Folder
folder    ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
folder    ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
folder    ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
folder    ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
folder    menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
folder    ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
folder    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
folder    Services in the app menu                 failed  Services present; the app's services menu: another or none
folder    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
folder    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
folder    ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
folder    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
folder    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
popover   status item opens and closes the popover skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
popover   menu bar after SwiftUI's menu is set aga passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
popover   ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
popover   ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
popover   menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
popover   menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘M Minimize                              failed  the menu bar holds Minimize (enabled: false) but the menu sent nothing; the window did not show the window minimized; file window key: true; first responder: NSWindow
popover   menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
popover   ⌘G Find Next                             failed  the menu bar holds Find Next (enabled: false) but the menu sent nothing; the window did not show the count moves to 2; file window key: true; first responder: NSTextView
popover   ⇧⌘G Find Previous                        failed  the menu bar holds Find Previous (enabled: false) but the menu sent nothing; the window did not show the count moves back to 1; file window key: true; first responder: NSTextView
popover   ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
popover   ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
popover   ⌘R Refresh Folder                        passed  the file tree lists added-popover.md; the menu sent Refresh Folder
popover   ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
popover   ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
popover   ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
popover   ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
popover   menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
popover   Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
popover   Services in the app menu                 failed  Services present; the app's services menu: another or none
popover   ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
popover   ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
popover   ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
popover   ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
popover   ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
settings  Settings…: RelayBar active, key          passed  active: true, frontmost: RelayBar, key window: RelayBar Settings (RelayBar.SettingsWindow), after 0.0 s
settings  menu bar with Settings key               passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: RelayBar Settings (RelayBar.SettingsWindow); active: true
settings  Plugins…: RelayBar active, Plugins key   passed  active: true, frontmost: RelayBar, key window: Plugins (NSWindow), after 0.0 s
settings  Plugins can be minimised                 passed  its yellow button is enabled
settings  menu bar with Plugins key                passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: Plugins (NSWindow); active: true
settings  ⌘O Open Quickly…                         passed  the file window is key, its Open field has the focus; the menu sent Open Quickly…
settings  menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
settings  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
settings  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
settings  menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘H Hide RelayBar                         failed  the menu bar holds Hide RelayBar (enabled: false) but the menu sent nothing; the window did not show RelayBar hidden; file window key: true; first responder: NSWindow
settings  menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘M Minimize                              failed  the menu bar holds Minimize (enabled: false) but the menu sent nothing; the window did not show the window minimized; file window key: true; first responder: NSWindow
settings  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
settings  ⌘G Find Next                             failed  the menu bar holds Find Next (enabled: false) but the menu sent nothing; the window did not show the count moves to 2; file window key: true; first responder: NSTextView
settings  ⇧⌘G Find Previous                        failed  the menu bar holds Find Previous (enabled: false) but the menu sent nothing; the window did not show the count moves back to 1; file window key: true; first responder: NSTextView
settings  ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
settings  ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
settings  ⌘R Refresh Folder                        passed  the file tree lists added-settings.md; the menu sent Refresh Folder
settings  ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
settings  ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
settings  ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
settings  ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
settings  menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
settings  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
settings  Services in the app menu                 failed  Services present; the app's services menu: another or none
settings  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
settings  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
settings  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
settings  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
settings  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
ended: 102 s, idle 404 s at the end; pictures in .build/interface-check/42
```

## The owner's data

Hashed before and after each run: the contents of RelayBar's Application Support folder, its preferences file, the reader's session folder, the saved window state and the running RelayBar's process. Before the run of the unfixed build and after the run of the first fix, they were the same:

```
application support: 3bf6c7f1fe6cc200 (7 files)
preferences plist:   f3592bac4558bc32
session folder:      eb4bd64f7014f7d4
saved state:         0
running RelayBar:    34156
```

The only line that changed between hashes counts the check's own preferences domain `com.lx2026.RelayBar.interface-check`. Before the cleanup was changed to remove the files, an emptied file of that domain stayed after a run; it is the copy's, not the owner's, and was removed.

## Isolation and the idle gate

- `CFFIXED_USER_HOME` moves the copy's files but not its `UserDefaults`, which macOS keeps by bundle identifier, so the copy gets its own identifier, signed ad hoc after the change.
- Posted events do not count as use: during the unfixed run the idle count rose from 790 s to 958 s over 168 s of driving; in an earlier run from 303 s to 528 s.
- A run stops when the person comes back: an earlier run printed `interrupted: the keyboard or pointer was used (idle 873.6 s, then 0.2 s); the copy's windows are closed` and exited 4.
- Behind a locked screen or with the display asleep the check refuses (exit 3). That such a run would be invalid is reasoned, since the login window then holds the keyboard; it was not shown by experiment.

## Tests

`./scripts/test.sh` with warnings as errors, per package: RelayTransport 47 tests, AppComposition 85, RelayBar 384 (33 skipped), the reader's libraries 358 (10 skipped), the mobile app 5 and 77 with its WebKit check passing, and the 21 script tests. `./scripts/test.sh parity`: 0 rows to fix. `git diff --check` is clean.

The mobile app gets nothing: the fault is in how the Mac app keeps its menu bar and comes forward, and the mobile app has neither. No row of the UX parity ledger changes: Open Quickly and find already claim both apps, and the menu bar, Help, Services and the popover exist only in RelayBar.

## Unproven

- The causes given for the twelve failed rows and for the crash: read, not run.
- The stages after `settings` (`returned`, `files`, `closed`, `source`, `trash`, `export`) in the installed build 42: they never ran.
- The popover, in every run: no event in the copy shows it, so the rows that open, close and use it are skipped, and Remote Files… and Settings were asked for through the calls their buttons make. That SwiftUI replaces the menu when the popover closes was done by setting its menu directly, not by closing the popover. That the popover closes after Remote Files… was seen once by a real click on the installed build 42, not by the check.
- Whether the in-process key path matches a real key press. The check's keys are made by the system from key codes, as a keyboard's are, and posted to the copy's own queue; that is the path from `NSApplication.sendEvent` on, but not the window server's delivery to the app. A run of the installed RelayBar 41 with real pointer and key events saw the same loss.
- Opening RelayBar again was driven by a reopen Apple Event the copy sent to itself, not by the Dock.
- Hide Others, Quit, Cut, Copy, Paste and Paste and Match Style are checked by their items, not pressed.
- The pictures are drawn by the app from its own views; WebKit content draws in its own process and may be blank in them.
- Every row not named above as seen by a real event rests on the check's in-process keys.
