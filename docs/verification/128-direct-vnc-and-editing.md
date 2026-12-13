# Task 128 — Direct VNC and editing

## Shared viewer

- The final focused AppComposition run passed 29 tests with warnings treated as errors. The new cases cover view-only input, a single solicited clipboard reply, ignoring unrelated server text, stale callbacks after Control ends, Latin-1 paste and line endings, a 64 KiB paste, Unicode keysyms and refusal to type pasted line breaks as Return.
- The native Mac surface accepted a focused keystroke, kept marked text local until commit, sent Backspace, Shift-Left and Command-A, then rejected input after window deactivation. The test uses synthetic events inside the test window and a private in-memory clipboard fixture. It does not read or change the owner’s clipboard.
- The layout test supplied horizontal and vertical division regions with unequal margins. Both rectangles stayed outside the hinge. The trackpad test checked relative motion, bounds, scroll, secondary click and release during drag on loss of Control. Ten thousand pointer updates with press and release produced 18 pending bytes.
- A disposable OpenSSH server accepted two successive connections. Each delivered a tap, the two typed characters, the text clipboard packet followed by its paste shortcut, and a resize request while waiting for an idle framebuffer. The test checked the bytes at the receiving socket. No personal VNC session was used. Server clipboard integration, terminal bindings and input method support still depend on the actual remote application.
- Evidence is under `.build/128/` in `sharedMini.log`, `input.log` and `ssh.log`. Parity reported 36 of 36 fixtures and 72 rows with none outstanding.

## Mobile

The physical 13-inch iPad Pro M4 reported 1.0.0 (12) after the first Release run. Login refusal, dismissal, zoom and confirmed resize passed. The editing test initially matched both the operating system’s and the viewer’s Hide keyboard buttons. With the viewer’s identifier it passed, including showing the keyboard, typing sample text with a deletion, Tab, dismissing the keyboard, opening the edit menu, Select All and switching Control off. The captured key strip sat above the keyboard. Build 12 predates the mini keyboard.

The existing iPhone Duo simulator on iOS 27.2 (24B91016s) passed the login and regular editing tests. No new simulator or runtime was created. UI checks used the demo host and in-process desktop.

On the same Duo simulator the regular keyboard and the mini keyboard tests passed on build 13. The mini test opened **Edit remote desktop → Mini Keyboard & Trackpad**, reached the leftmost and rightmost letters, used Shift, A, Space, 123, 2 and ABC, swiped and tapped the trackpad, closed it and disconnected. Inspected the outer-screen captures in `.build/128/duoPics/`. This run used the manual mode on the outer display. Hinge placement is covered by geometry tests. The test did not measure physical Duo performance, check live typing on a personal desktop or change the user’s pasteboard. The simulator returned to Shutdown.

Release build 13 passed all four VNC UI tests on the physical 13-inch iPad Pro M4. These covered connecting and dismissing, editing, the mini keyboard and trackpad, and zoom and remote resolution. The device reported 1.0.0 (13) after the run. The dark appearance capture shows the full mini keyboard and trackpad beneath the desktop. See `.build/128/ipad13.log` and `.build/128/ipad13pics/`. The input tests used the demo desktop.

## Installed Mac 2.0.0 (61)

Apple accepted the local universal Developer ID submission `f1b2e959-aba0-4b5f-82c2-36690a1451d2`. SHA-256 of the stapled archive was `6e3f287ce9c7fbac49a444d32b76c90ca89505fae6f19465dfccdc703509610a`. The clean extraction and installed bundle passed strict signing, ticket verification and Gatekeeper. The installed arm64 and x86_64 UUIDs matched the dSYM. Highlighter, SwiftMath and third-party notices were present.

Build 60 was backed up to `.build/app-backups/RelayBar-build60-20261211-233819.app` and quit normally. Build 61 started from Applications in the background. Both preference files retained their original hashes. Nothing was published.

The 35 focused Mac tests passed with warnings treated as errors and `RELAYBAR_BUILT_APP=/Applications/RelayBar.app`. A click in the offscreen popover’s footer invoked VNC with the single running local forward. The test sends both mouse events directly to that window because AppKit exposed no accessibility children for the offscreen host. Other cases verified multiple route labels, filtering, same-window reuse, tunnel shutdown, socket cancellation and the installed product. See `.build/128/mac61b.log`.

### Installed broker

The installed app ran `--check-remote-files <test-host> /tmp` and confirmed removal of the temporary file.

```text
home      passed 0.84 s   61 folders listed
list      passed 0.05 s   answered through the helper
upload    passed 0.48 s   4128 bytes
find      passed 0.06 s   listed
fetch     passed 0.19 s   bytes match
download  passed 0.16 s   bytes match
delete    passed 0.05 s   deleted
gone      passed 0.06 s   no longer listed
passed: 8 steps
```

### Installed interface

The installed app ran `--check-interface --pictures .build/interface-check/61` after 304 idle seconds. It exited 0 in 71 seconds with 177 passed, zero failed and 14 skipped as unproven. The VNC capture showed the test host, local port 5900, an empty password field and the view-only explanation before connecting.

Four popover checks, eight checks requiring a host, a web-view link and a file without a preview remain unproven in this run. The direct VNC footer click was tested offscreen. The log below names every skipped row. The two truncated titles refer to “Add Path… opens a file’s folder or keeps the error” and “failed folder: Remove from Recents, Dismiss”.

```text
waiting: the keyboard or pointer was used 0 s ago; the check starts after 300 s without use, or at once with --now
started: idle 304 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.1 s
opened    ⇧⌘O at once after the window opened      passed  a folder panel is shown; the menu sent Open Folder…
opened    menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
opened    ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
opened    ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
opened    menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
opened    menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
opened    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
opened    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
opened    Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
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
folder    menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; full screen: false
folder    ⌘F in the viewer, then typing at once    passed  the find field holds relay, full screen: true; the menu sent Find…
folder    ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
folder    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
folder    Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
folder    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
folder    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
folder    ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
folder    ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
folder    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
folder    ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
folder    a PDF shows its pages and find counts in passed  the find bar shows 1 of 2
popover   status item opens and closes the popover skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
popover   menu bar after SwiftUI's menu is set aga passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
popover   ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
popover   ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
popover   menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
popover   menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
popover   menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
popover   ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
popover   ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
popover   ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
popover   ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
popover   ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
popover   ⌘R Refresh Folder                        passed  the file tree lists added-popover.md; the menu sent Refresh Folder
popover   ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
popover   ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
popover   ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
popover   ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
popover   menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; full screen: false
popover   ⌘F in the viewer, then typing at once    passed  the find field holds relay, full screen: true; the menu sent Find…
popover   ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
popover   Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
popover   Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
popover   ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
popover   ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
popover   ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
popover   ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
popover   ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
popover   ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
settings  Settings…: RelayBar active, key          passed  active: true, frontmost: RelayBar, key window: RelayBar Settings (RelayBar.SettingsWindow), after 0.1 s
settings  menu bar with Settings key               passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: RelayBar Settings (RelayBar.SettingsWindow); active: true
settings  Plugins…: RelayBar active, Plugins key   passed  active: true, frontmost: RelayBar, key window: Plugins (NSWindow), after 0.1 s
settings  Plugins can be minimised                 passed  its yellow button is enabled
settings  menu bar with Plugins key                passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: Plugins (NSWindow); active: true
settings  ⌘O Open Quickly…                         passed  the file window is key, its Open field has the focus; the menu sent Open Quickly…
settings  menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
settings  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
settings  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
settings  menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
settings  menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
settings  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
settings  ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
settings  ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
settings  ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
settings  ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
settings  ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
settings  ⌘R Refresh Folder                        passed  the file tree lists added-settings.md; the menu sent Refresh Folder
settings  ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
settings  ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
settings  ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
settings  ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
settings  menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; full screen: false
settings  ⌘F in the viewer, then typing at once    passed  the find field holds relay, full screen: true; the menu sent Find…
settings  ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
settings  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
settings  Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
settings  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
settings  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
settings  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
settings  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
settings  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
settings  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
returned  opening RelayBar again: active, window k passed  active: true, frontmost: RelayBar, key window: the file window, after 0.0 s
returned  menu bar holds the reader's menus        passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘O Open Quickly…                         passed  the Open field has the focus; the menu sent Open Quickly…
returned  ⇧⌘O Open Folder…                         passed  a folder panel is shown; the menu sent Open Folder…
returned  ⌘, Settings…                             passed  Settings is key; the menu sent Settings…
returned  menu bar after Settings closed           passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘H Hide RelayBar                         passed  RelayBar is hidden; the menu sent Hide RelayBar
returned  menu bar after hide and show             passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘M Minimize                              passed  the file window is minimized; the menu sent Minimize
returned  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true
returned  ⌘F Find…                                 passed  the find field has the focus; the menu sent Find…
returned  ⌘G Find Next                             passed  the find bar shows 2 of 5; the menu sent Find Next
returned  ⇧⌘G Find Previous                        passed  the find bar shows 1 of 5; the menu sent Find Previous
returned  ⌘A Select All                            passed  all 5 characters of the find field are selected; the menu sent Select All
returned  ⇧⌘F Search Library…                      passed  the library search field has the focus; the menu sent Search Library…
returned  ⌘R Refresh Folder                        passed  the file tree lists added-returned.md; the menu sent Refresh Folder
returned  ⌥⌘M Add Comment                          passed  the comment field has the focus; the menu sent Add Comment
returned  ⌘Z Undo Trash                            passed  the comment's typing was undone; ReaderCommentField took the key before the menu, as it handles that key itself
returned  ⇧⌘Z Redo Typing                          passed  the comment reads check again; ReaderCommentField took the key before the menu, as it handles that key itself
returned  ⌃⌘F Full Screen Viewer                   passed  the file window is full screen; the menu sent Full Screen Viewer
returned  menu bar after full screen and back      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; full screen: false
returned  ⌘F in the viewer, then typing at once    passed  the find field holds relay, full screen: true; the menu sent Find…
returned  ⇧⌘E Export Exact Copy…                   passed  an export panel is shown; the menu sent Export Exact Copy…
returned  Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
returned  Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
returned  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
returned  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
returned  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
returned  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
returned  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
files     the folder header shows the folder's pat passed  the header shows ~/Library
files     a file row gives its date and size       passed  it reads Dec 11, 2026 at 11:54 PM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
files     a file row offers Open, Export, Move to  passed  Open, Export Exact Copy…, Move to Trash
files     ⌘↓ opens the folder row                  passed  Folder is expanded and shown; ReaderFileTree took the key before the menu, as it handles that key itself
files     ⌘[ goes back to the folder before        passed  the folder's top is shown again; the menu sent Back
files     Add Path… opens a file's folder or keeps skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     Add Path… over a folder on a host        skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     Back cancels a folder being opened       skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     ⌘Z undoes a delete on a host             skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     Download Folder… on a host folder row    skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     percentage and bytes, video fetch Cancel skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     failed folder: Remove from Recents, Dism skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     host row expands with → and ←; the note  skipped  unproven: needs a host, and the check's copy has none; the tests cover it off screen
files     a refused link shows its notice          skipped  unproven: it needs a click on a link inside the web view, which draws in its own process; the tests cover it off screen
files     double-click a file with no preview      skipped  unproven: the check's folder has no such file; the tests cover it off screen
returned  ⌘W Close                                 passed  closed; the menu sent Close
closed    closing the window leaves no Dock icon   passed  RelayBar is not in the Dock and the reader is kept
closed    Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
closed    Return opens the kept folder as it was l passed  the folder is back with its undo history (0)
source    ⌘W Close                                 passed  closed; the menu sent Close
source    Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
source    Return opens the kept folder as it was l passed  the folder is back with its undo history (0)
source    close and reopen: Source still chosen    passed  Source is still chosen for Notes.md; Source was chosen by the switch's own call
trash     ⌘W Close                                 passed  closed; the menu sent Close
trash     Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
trash     Return opens the kept folder as it was l passed  the folder is back with its undo history (1)
trash     close, reopen and undo a Trash with ⌘Z   passed  picture.png is back in the folder; the menu sent Undo Trash 1 Assets
export    close during an export and see it finish passed  the export ran with the window closed and the copy is there
export    Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
export    Return opens the kept folder as it was l passed  the folder is back with its undo history (0)
export    its notice is there when the window come passed  the window shows Exported exact copy to exported-Notes.md
export    its notice offers Reveal in Finder       passed  Exported exact copy to exported-Notes.md with Reveal in Finder
closed    VNC shows the selected host              passed  the viewer shows the test host before connecting
passed: 177 rows, 14 skipped as unproven
ended: 71 s, idle 375 s at the end; pictures in .build/interface-check/61
```
