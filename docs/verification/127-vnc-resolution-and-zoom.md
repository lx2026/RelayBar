# Task 127 — VNC resolution, login and tunnel menu

## Shared viewer, 2026-12-11

All 22 shared viewer tests passed. The fixtures exercised older RFB versions, classic password authentication, raw and compressed rectangles, scrolling, partial reads and invalid sizes. A single screen kept its identifier and flags during resize. Multiple screens stayed viewable. A denial, a late response, a request without confirmation and a layout change by another client all left local viewing available. The window test reduced 201 measurements to one request and sent the latest change after the reply. Other checks covered pointer release before resizing, native display pixels, anchored zoom, panning and clicks at the image bounds.

The local OpenSSH test opened two successive viewer channels. Each delivered a tap and the expected 1920 × 1080 resize request while the reader waited for another frame. The two channels used a disposable server. No personal VNC credentials were used.

The Mac debug fixture decoded a 3840 × 2160 raw frame and created its image in 3.39 ms. With the preceding image held for display, 24 updates of 64 × 64 pixels took 0.38 ms at the median and 0.59 ms at the 95th percentile. These are local decode and image creation measurements. They exclude network and presentation time. Logs are in `.build/127/test-final.log` and `.build/127/ssh-final.log`.

## iPad 1.0.0 (11)

The physical 13-inch iPad Pro (M4) running iPadOS 27.2.1 passed both Release UI tests. The installed app reported build 11. The first test checked a secure field with no Remember in Keychain switch, a refused connection, the retry control and dismissal. The second used the in-process desktop fixture. It checked a 2048 × 1152 image, pinch, pan, Actual Pixels at 100%, a return to Fit to Window, then Apply and a confirmed 1920 × 1080 image. Disconnect returned to the form. Inspected the screenshots in `.build/127/ipad11-retry-pics/`. The log is `.build/127/ipad11-retry.log`.

The same viewer ships on iPhone. This run did not exercise an iPhone, measure a live stream or change a personal desktop. The app makes no VNC Keychain requests. Previously saved items and SSH authentication are unchanged.

## Mac 2.0.0 (60)

All 34 focused Mac tests passed with the product tests pointed at the installed app. The parity check covered all 36 fixtures with no outstanding rows. The run is recorded in `.build/127/mac-final.log`.

The hosted row menu for one running loopback rule showed **Open in Browser**, **Open VNC** (enabled) and **Copy Local Address** directly. The same menu for two rules showed **:5902 → 127.0.0.1:5902** and **:9000 → :8080** as submenus. The tests asked AppKit for the SwiftUI context menu in an offscreen window. The ellipsis uses the same menu definition. Other tests covered labeled routes, assigned ports, viewer eligibility, forwarding a connection, stopping the tunnel and the popover. The installed interface capture `.build/interface-check/60/server-vnc.png` showed the selected host, port, an empty secure field and Connect with no password storage controls.

Apple accepted the universal Developer ID build under submission `708c43f4-acd5-44d1-ad65-9c93e2deb1d2`. The stapled archive had SHA-256 `63f2da3746cbfb700a5201ffa2f02b1a4560831b3f951f9bff11185a07bcb32e`. Build 59 was backed up to `.build/app-backups/RelayBar-build59-20261211-221648.app` and quit normally. Build 60 launched in the background from Applications. Both preference files retained their hashes. The staged and installed app passed strict deep signature, ticket, Gatekeeper and resource checks. The executable UUIDs for arm64 and x86_64 matched the dSYM. Nothing was published.

### Installed broker

The installed executable ran `--check-remote-files <test-host> /tmp` and removed its test file.

```text
home      passed 1.39 s   61 folders listed
list      passed 0.06 s   answered through the helper
upload    passed 0.55 s   4128 bytes
find      passed 0.06 s   listed
fetch     passed 0.29 s   bytes match
download  passed 0.08 s   bytes match
delete    passed 0.08 s   deleted
gone      passed 0.05 s   no longer listed
passed: 8 steps
```

### Installed interface

The installed app ran `--check-interface --pictures .build/interface-check/60` after the idle interval. It exited 0 with 177 passed, zero failed and 14 unproven. Each skipped row is identified below.

```text
started: idle 393 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.0 s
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
files     a file row gives its date and size       passed  it reads Dec 11, 2026 at 10:17 PM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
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
ended: 69 s, idle 462 s at the end; pictures in .build/interface-check/60
```
