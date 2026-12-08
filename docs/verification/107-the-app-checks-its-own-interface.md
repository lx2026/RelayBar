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
