# Task 133 — Closed-lid mode

## Second local installation

On 13 December 2026 the signing Mac installed the same build 64 from the private archive identified below. Its installed universal executable matched the development MacBook’s SHA-256 (`0fdc23793ba5184b65932ba7ca3b69b69f0bf6c9452101708ae1ecd6fe6bdf98`). Build 63 was backed up and verified under `.build/app-backups/`, then quit normally. The replacement passed deep strict signature verification for the expected identifier and team, stapler validation and Gatekeeper. It launched from Applications and remained running. Saved profile checksums matched before and after. The active local forward stopped on quit and required manual restart. The SSH broker and guarded interface results below are from the development MacBook.

## Development MacBook

RelayBar 2.0.0 (64), 13 December 2026. The new checkout started at `43432a7d` on the synchronized feature branch. Xcode 27.2 (27B52) passed the first-launch check. The Mac built and ran the Release target with Swift 6.4.2 and its lid closed. The signing Mac produced the universal bundle from matching application sources. The development Mac checked the source hashes, archive hash, both architectures, deep strict signature, stapled ticket and Gatekeeper. Apple accepted submission `86d6d887-b70b-4b6f-866a-f264d58991b3`. The private ZIP’s SHA-256 is `d35cba379c7b50c6e86688e5f7ac9a78d70c481ea400046f892bb0b2570151b4`.

Build 63 was backed up under `.build/app-backups/` and quit normally. Build 64 launched from Applications and matched the extracted executable. Saved profile data was unchanged. The owner chose to end the display session. A temporary display request covered the restart and the first installed interface check, then exited. System sleep remained disabled throughout. There was no publication.

## Verification

- The initial package suite passed on this Mac, including 22 script tests, 249 Swift Testing cases, 1,367 XCTest cases with 62 skipped, and 11 WebKit checks. The Mac package in that run preceded the new option. The iPhone 17e and iPad Pro 11-inch (M5) both passed the first-connection UI test with typing, validation and screenshots on iOS 27.2. Both simulators finished shut down.
- The final Mac and reader rerun supplied the installed app to the test script. All 22 script tests passed. Of 484 RelayBar cases and 577 reader cases, 1,004 passed and 57 were skipped, with no failures. The installed product naming check ran. Several AppKit test processes logged Contacts service connection messages over SSH without failing a case. No additional privacy permissions were granted.
- The new code passed 32 focused checks, including 10 Keep Awake cases, and all 36 parity fixtures. Reviewed light and dark snapshots show the administrator requirement, persistence notice, active state with a separate display timer, and footer. The installed review showed Restore Sleep, its command, and a warning about disconnecting a closed Mac.
- The two fixed AppleScript commands compiled. The popover tests used an injected authorization function to exercise enabling and restoring, and checked cancellation before any request. Controller tests covered cancellation during authorization, failure, mismatched readback, duplicate requests, unreadable status, external changes, expiry and plugin shutdown. No test supplied an administrator password. Actual administrator approval and the privileged writes remain unproven. The existing override was needed to keep this closed Mac reachable.
- The installed build 63 check on this Mac failed nine Find shortcut rows and the initial source build failed six. The checker now waits for the restored window to be key, on screen and no longer minimized before sending the next key. It still checks the menu action and visible result. Both development runs with this change passed all Find rows. The installed build 64 check exited 0 with 183 passed, 14 unproven and no failures. Its isolated copy opened and cancelled the real restore review without changing system sleep.

## Repeat without a display assertion

With the original session and temporary display request gone, a second installed run also exited 0 after 65 seconds. It produced 179 PNGs. The same 183 rows passed and the same 14 were unproven. All 12 samples, about six seconds apart, showed the lid closed, `SleepDisabled` on, the desktop unlocked, exactly one online display (built-in, active and awake), and zero `PreventUserIdleDisplaySleep` assertions. The check itself briefly selects both session modes near the end. The measurements cover the observed run, not an entire idle interval, a locked desktop or other hardware.

## Unproven interface rows

The four menu bar rows cover opening the popover, opening Remote Files from it, closing it after Remote Files and toggling it by the status item. Eight need a configured host in the generated library, covering both Add Path cases, Back during opening, remote delete undo, Download Folder, progress and cancellation, failed-folder recovery and the host disclosure keys. The final two are a refused link inside web content and opening a file without a preview. Each appears below. AppKit input goes to the test copy’s queue. These results cover an unlocked session.

## Installed broker

The installed executable ran `--check-remote-files` against a temporary OpenSSH server limited to loopback on the development Mac. The fixture used isolated keys, a temporary alias and a generated folder.

```text
home      passed 0.19 s   21 folders listed
list      passed 0.07 s   answered through the helper
upload    passed 0.11 s   4128 bytes
find      passed 0.07 s   listed
fetch     passed 0.15 s   bytes match
download  passed 0.02 s   bytes match
delete    passed 0.07 s   deleted
gone      passed 0.07 s   no longer listed
passed: 8 steps
Test daemon, temporary SSH alias, keys and folder removed.
```

## Installed interface output

`--check-interface --pictures .build/interface-check/64` used the five-minute idle guard. The local path prefix is omitted.

```text
started: idle 2389 s, screen unlocked, display awake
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
opened    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; restored: true
opened    Help menu is the app's help menu         passed  Help menu present; the app's help menu: this one
opened    Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 31 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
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
folder    menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; restored: true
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
folder    Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 31 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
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
popover   menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; restored: true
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
popover   Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 31 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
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
settings  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; restored: true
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
settings  Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 31 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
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
returned  menu bar after minimize and restore      passed  RelayBar's menu: RelayBar, File, Edit, View, Media, Window, Help; key window: the file window; active: true; restored: true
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
returned  Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 31 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
returned  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
returned  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
returned  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
returned  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
returned  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
files     the folder header shows the folder's pat passed  the header shows ~/Library
files     a file row gives its date and size       passed  it reads Dec 13, 2026 at 12:30 AM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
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
trash     ⌘W                                       passed  closed; the menu sent Close
trash     Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
trash     Return opens the kept folder as it was l passed  the folder is back with its undo history (1)
trash     close, reopen and undo a Trash with ⌘Z   passed  picture.png is back in the folder; the menu sent Undo Trash 1 Assets
export    close during an export and see it finish passed  the export ran with the window closed and the copy is there
export    Remote Files… shows the start page, fold passed  the start page is on show with library first in its list
export    Return opens the kept folder as it was l passed  the folder is back with its undo history (0)
export    its notice is there when the window come passed  the window shows Exported exact copy to exported-Notes.md
export    its notice offers Reveal in Finder       passed  Exported exact copy to exported-Notes.md with Reveal in Finder
closed    VNC shows the selected host              passed  the viewer shows the test host before connecting
power     Keep Awake                               passed  Normal
power     Keep System Awake                        passed  Keep System Awake
power     Keep System & Display Awake              passed  Keep System & Display Awake
power     No Session                               passed  Normal
power     Closed-Lid Mode                          passed  expected Restore Sleep…, system sleep unchanged: true
power     Cancel                                   passed  expected Closed-Lid Mode, system sleep unchanged: true
passed: 183 rows, 14 skipped as unproven
ended: 65 s, idle 2454 s at the end; pictures in .build/interface-check/64
```
