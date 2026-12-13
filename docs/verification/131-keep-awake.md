# Task 131 — Keep Awake

## Installed Mac build

RelayBar 2.0.0 (62), 12 December 2026. Apple accepted submission `71be3bfa-ecd8-4736-be82-84a8ae1785bd`. The universal app in Applications passed deep strict signature verification, ticket validation and Gatekeeper. Build 61 was backed up under `.build/app-backups/`, quit normally and replaced. The app relaunched in the background. All nine saved profiles had the same checksum. The idle forward closed on quit. Its saved profile remains available.

The installed broker ran `--check-remote-files <test-host> /tmp`. Eight checks passed, including byte-for-byte fetch and download, deletion and confirmation of removal.

## Session behavior

- 41 focused Mac tests passed with warnings treated as errors. These include seven Keep Awake cases, plugin composition, popover and VNC controls, the interface checker and the reader’s keyboard handling. The separate snapshot harness rendered the light and dark menu and footer. The checks use isolated test data.
- For both modes the test read the assertion type from IOKit and saw the assertion in the active list for the process. With a two-second native timeout each disappeared from the list and was released. The original level can remain in the per-ID properties after timeout, so that field alone cannot prove activity.
- A controlled clock and power supply exercised starting on battery, AC arrival, duplicate notifications, unplugging, expiry while disconnected, changing the duration, preserving the deadline on a mode switch and recovering from assertion failure. The real AC source was present. The cable was not physically cycled.
- A loaded plugin stopped its indefinite session on withdrawal. Stale controls could not restart it. The next instance started in Normal and released its assertion at app shutdown. Selecting Normal releases only RelayBar’s assertion. Xcode and other processes can have their own.
- The plugin uses [IOKit assertion types](https://developer.apple.com/documentation/iokit/iopmlib_h/iopmassertiontypes) and [power source notifications](https://developer.apple.com/documentation/iokit/1523868-iopsnotificationcreaterunloopsou). The SDK’s IOPMLib.h states that preventing idle display sleep also prevents idle system sleep. This does not turn on an already sleeping display or override closing the lid. [Lock Screen settings](https://support.apple.com/en-am/guide/mac-help/mh11784/27/mac/27) remain in effect.

## Brightness experiment

Tested the built-in display on one Apple silicon MacBook Pro. The public IODisplay brightness read returned no usable value for this panel. A temporary diagnostic in `.build/131/` used private DisplayServices only for the experiment. It saved the reported level, held a timed idle display assertion, checked readback every half second, watched for input and used a second process to restore the previous level if interrupted. No private brightness code ships in RelayBar. A readback of zero establishes the setting only. Neither light output nor backlight lifetime was measured.

The saver was configured for 1,200 seconds. The loginwindow log records a real screen saver start at 17:03:22 and stop on unlock at 17:37:28 local time. During this interval the display reported awake, the session reported locked and the installed Mac checker refused to start with exit 3. This checks a saver already running. No screen saver, password, lock or sleep setting was changed. Other processes already held system assertions, so these observations do not isolate physical sleep timing.

| Application | Original brightness | Zero brightness |
|---|---|---|
| RelayBar Mobile, iPhone 17e simulator, iOS 27.2 | First connection passed with the Mac locked and screen saver running. | Same test passed under the same lock. XCTest inspected and tapped controls, opened examples and settings, typed a bad address and corrected it, entered a username and verified that the next button enabled. Four reviewed captures show the expected content. |
| Native SwiftUI test app, Apple Vision Pro simulator, visionOS 27.0 | Inspected the field, entered “Sage”, tapped Apply, checked “Saved Sage” and captured the result during the Mac lock. | A repeat on the unlocked Mac stayed at zero for all 56 samples. It passed and the PNG matched the original byte for byte. An earlier run with an unlock before capture was excluded. |
| RelayBar 62, macOS, unlocked | 181 passes, 14 unproven, zero failures in 69 seconds. | Same outcomes in 71 seconds with all 142 readings at zero. |

The iPhone test finished at 17:34:59. The brightness guard restored the original level while xcodebuild was finishing its report, after 132 zero samples. The outer guard returned 7 to flag that distinction. The test itself passed and all four captures fell inside the measured interval. These are simulator-native input and captures. They do not establish control of the Mac login window or a physical device.

Local logs and captures are in `.build/131/`. The test images use generated data. Nothing was published.


## Installed interface

Both checks used the installed executable with `--check-interface --pictures` and waited for five minutes without keyboard or pointer activity. Both exited 0 with the same outcomes. The generated library lives in a separate test home. The power rows show the installed menu content in a test window, locate buttons by accessibility label and send mouse events to that window. The test entered both modes and returned to Normal. Find, comment typing, undo and redo also passed. These are in-process AppKit events. The checks do not establish that every external desktop automation tool works.

The first external capture helper exited before taking a picture. Initializing AppKit in that helper fixed it. ScreenCaptureKit then produced five images of the test copy at zero and five at the original brightness. The reviewed images show readable text, selection and file content. The helper filtered windows by the test copy’s bundle identifier. The app’s own images are in `.build/interface-check/62/` and `.build/interface-check/62-baseline/`. The Normal panel images matched byte for byte. The active sessions show different end times.

At the end, the panel reported its original brightness of 1.0. The Mac’s sleep, display and screen saver intervals were unchanged. No RelayBar or test assertion remained. Both existing simulators were shut down. The temporary visionOS test app and runner were removed. Parity reported 36/36 fixtures and 73 rows with none to fix. `git diff --check` passed.

**Practical guidance.** Use system-only for builds. For desktop tests choose the display mode and start with an awake, unlocked Mac. The zero setting worked on this panel. It is an optional manual adjustment, without a guarantee for different displays or overnight sessions. Keep the Mac physically secure. Simulator-native XCTest remained usable during the observed lock. The installed desktop checker requires an unlocked Mac.

### Unproven in both runs

- The menu bar status item showing the popover, Remote Files opening its window from that popover, the popover closing after Remote Files, and the status item opening and closing it. Posted events did not operate the system menu bar.
- Eight rows needed a configured host in the isolated library. These are Add Path opening a file’s folder or retaining the error, Add Path on a host folder, Back during opening, undoing a remote delete, Download Folder, progress and video cancellation, removing or dismissing a failed recent folder, and expanding or collapsing a host row with the arrow keys and checking its note.
- A refused link in a separate web process and a double-click on a file without a preview were outside the fixture.

### Installed output at zero brightness

```text
started: idle 339 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.2 s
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
files     a file row gives its date and size       passed  it reads Dec 12, 2026 at 5:47 PM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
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
power     Keep Awake                               passed  Normal
power     Keep System Awake                        passed  Keep System Awake
power     Keep System & Display Awake              passed  Keep System & Display Awake
power     Normal                                   passed  Normal
passed: 181 rows, 14 skipped as unproven
ended: 71 s, idle 410 s at the end; pictures in .build/interface-check/62
```
