# Task 126 — Motion and library icons

## Audit, 2026-12-11

The audit covered the tunnel popover, library, file transitions, reader controls, document scrolling, adaptive workspace and the VNC entry and dismissal flow. System navigation, sheets, fullscreen and window resizing retain platform behavior. Reader artwork and motion policy live in HouseStyle.

| Surface | Finding and change | Evidence |
|---|---|---|
| Tunnels and toolbar | Status, hover and editor changes used different feedback. The list and editor now fade in place. Press feedback scales the artwork while the hit target stays put. The connecting ring stops under Reduce Motion. | Popover sizing, scrolling, presentation, status glyph and motion tests. The installed check is recorded separately below. |
| Start and file selection | A sleep determined when the Mac replaced its split view. Animation completion now checks the latest destination. An interrupted mobile load keeps the last drawn page visible. Covered pages cannot receive touch or accessibility focus. | Start page tests, rapid selection, cancellation, timeout and held layer tests. |
| Mac photos | Switching from a wide blue image to a narrow orange image left a blue edge around the portrait. The incoming layer now includes its paper margins. Only a same-file resolution change waits for resize activity to settle. | Inspected light and dark frame sequences and captured the image transition again after the fix. |
| Library | The twelve drawings share a compact outline and a larger variant. Three pigments distinguish places, network items and media. Document types use neutral ink and differ in shape. Mac selection uses white linework. Mobile icons sit directly in their slots. Branding and standard action symbols stay unchanged. | Artwork tests cover selection, reuse, symbol aliases and plugin fallback. See the revision checks below. |
| Reader and comments | Scrolling examined every heading and paragraph. The generated article now searches by vertical position using live geometry. WebKit receives new HTML only for a new document. The saved mark fades on animation frames, with deadline and cancellation handling. | Large-document fixture, find, comments and preview tests. The geometry search assumes document order on a generated page. It does not apply to arbitrary websites. |
| Mobile workspace | The toolbar only stores changes at layout thresholds. The divider follows the finger directly. Loading feedback waits 300 ms. Custom panels fade the shade separately from the panel movement. | Physical iPad reader and divider measurements below. |
| Compact outline | An iPhone capture showed the location bar floating over the custom panel. The outline now uses a system sheet that can grow to full height. The screen gallery retains a static representation. | The test checks the location bar before, during and after presentation under all three app overrides. iOS owns the sheet animation. |
| Remote desktop | The VNC form uses the shared desktop icon. Incoming desktop images still replace each other directly. The existing 16 ms request interval limits the load on a busy stream. Touch and pointer coordinates stay tied to the fitted image. | Client tests cover incremental frames, resize and pointer event ordering. The UI tests exercise the form and dismissal after refusal. |
| Accessibility and pacing | An already visible view could retain an old motion preference. Views and document clients now receive changes. Fades remain under Reduce Motion. On iPhone the app opts into the [system-managed refresh range](https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays). | Observation, reduced motion and motion-off tests. The app setting does not override the system's own transitions. No fixed refresh rate is claimed. |

## Mac 2.0.0 (59)

- The first focused run passed 67 tests. It recorded 430 offscreen samples across light and dark appearances with full and reduced motion. The captures cover images, documents, changes between them, Find, folders and notices. WebKit content uses snapshots. These images show composition and ordering, not presented frame rates.
- Before the artwork revision, a second focused run passed 33 tests, including the 8 comment-page tests and 3 frame and artwork tests. It also checked the built bundle name. The runs overlap. The image capture includes 64 samples and a separate icon sheet. Local evidence is under `.build/126/` in `mac-frames.log`, `mac-last.log`, `frames/` and `final/`.
- The three opt-in Mac snapshot tests passed. They produced 20 captures under `.build/126/popovers/`. Inspected grouped lists in both appearances, the six-row dark list and the edit form. The six-row fixture fit above the footer. The editor and scrolling tests checked horizontal containment.
- The document fixture processed 10,000 entries in 0.353 s. Two hundred Markdown and HTML switches took 6.197 s with one web view. Test-process peak resident memory was 312,754,176 bytes at switch 100 and 314,720,256 at 200. These are single-run observations.
- The universal Release bundle passed strict deep signature verification using the Mac trust store. Both architecture UUIDs matched the dSYM. The bundle contains Highlighter, SwiftMath and third-party notices. The signed build passed all eight broker steps using a temporary file on the configured SSH host. Listing, upload, finding the file, both byte comparisons, deletion and confirmation of absence succeeded.

### Installed Mac

The first attempt could not access the notarization profile while the Mac was locked. After unlock Apple accepted the revised build under submission `b6c9a9a0-9c65-4417-91ae-dd6b68c44896`. The SHA-256 of the stapled archive was `b277eb3497e30cfff56643df160e21d8461104d25bb74e878059fa511f528d9e`. The clean extraction and installed app passed strict deep signing, ticket validation and Gatekeeper. Both installed UUIDs matched the release dSYM. SwiftMath, Highlighter and notices were present.

Build 58 was copied to `.build/app-backups/RelayBar-build58-20261211-212857.app` and verified. It quit normally. Build 59 started in the background and the hashes of both preferences files were unchanged. Nothing was published.

The revised artwork run passed 8 RelayBar tests and 32 reader tests. These included the build name, viewer, popover snapshots, Start, appearance, Quick Open and icon tests. The same cached icon was drawn into fresh bitmaps for Paper, Standard and Paper again. The color changed and returned exactly. Inspected the light and dark icon sheet, selection, the six-row popover and the dark article capture. Evidence is under `.build/126/ink/`.

#### Installed broker

The installed executable ran `--check-remote-files <test-host> /tmp` and removed its test file.

```text
home      passed 2.19 s   61 folders listed
list      passed 0.20 s   answered through the helper
upload    passed 0.84 s   4128 bytes
find      passed 0.15 s   listed
fetch     passed 0.45 s   bytes match
download  passed 0.14 s   bytes match
delete    passed 0.11 s   deleted
gone      passed 0.09 s   no longer listed
passed: 8 steps
```

#### Installed interface

The installed app ran `--check-interface --pictures .build/interface-check/59` after the idle interval. It exited 0 with 177 passed, zero failed and 14 unproven. Each skipped row is identified below.

```text
waiting: the keyboard or pointer was used 0 s ago; the check starts after 300 s without use, or at once with --now
started: idle 303 s, screen unlocked, display awake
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
files     a file row gives its date and size       passed  it reads Dec 11, 2026 at 10:15 PM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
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
ended: 69 s, idle 373 s at the end; pictures in .build/interface-check/59
```

## Mobile 1.0.0 (5) before the icon revision

- The installed app reported version 1.0.0 and build 5 after testing. The physical 13-inch iPad Pro (M4) on iPadOS 27.2.1 ran the Release build with the isolated demo account. The sidebar and scroll exercise hid the sidebar, swiped the report, restored the sidebar and swiped back. The second exercise opened an interactive demo dashboard beside the report and dragged the divider out and back. Each recorded two measured iterations with **0 hitches**, 0.000 s of hitch duration and 0.000 ms/s hitch time ratio. A second Release run confirmed the measurements. These measurements apply only to those interactions. The viewer also returned to the workspace after a demo connection refusal.
- The iPhone 18 Pro simulator on iOS 27.2 kept the report and its actions reachable through landscape and portrait. Open Location, the VNC form, refusal, retry affordance and dismissal passed. The final sheet passed under all three motion overrides. In the original capture the location controls overlapped the panel. The final capture shows the native sheet alone, and the test confirmed both controls were available again after dismissal.
- The iPhone Duo simulator on iOS 27.2 (24B91016s) exercised the outline and VNC form on the outer display. It skipped the two-page restoration case because the window was narrower than 652 points. After switching to the native sheet, the outer display passed the location bar and outline checks for full, reduced and disabled app motion. The final capture shows the sheet shielding the location bar with its controls clear of the status area. The simulator pose checks in [Task 125](125-adaptive-mobile-workspace.md) are earlier evidence.
- The 11-inch iPad Pro (M5) simulator kept the selected page at phone width. Expanding the workspace restored both the report text and the dashboard’s learning-rate chart. The divider moved and returned within the test tolerance. The restored view showed the table, illustration and all four charts.
- The simulator checks reused the existing devices one at a time. All three were shut down afterwards. Local captures are in `.build/126/phone-sheet-pics/`, `.build/126/duo-sheet-pics/` and `.build/126/resize-final-pics/`.
- There was no physical iPhone or Duo frame-rate measurement and no live VNC stream measurement. The simulator checks exercise behavior.

## Icon revision

On a 24-point grid the small drawings have 1.7-unit strokes and no wash. At 28 points or larger the outlines use 1.4 units with a single 12% tone. The folder and house use slate. Network items use pine. Images and movies use clay. The four paper symbols use the same muted ink. A mobile shortcut on glass and the Start navigation icon take the primary label color. Selection and plugin fallbacks remain distinct.

- Before the final simplification the physical iPad ran build 7 in Release after the intermediate build 6. All three tests passed. The two sidebar and two divider measurements on build 7 recorded zero hitches, 0.000 s total and 0.000 ms/s. The device reported build 7 installed. Inspected the dark Start page, its sidebar, Places, website tiles and VNC button.
- Local evidence for this revision is under `.build/126/ink/`. The interactive icon sheet uses exports drawn from the app code. Earlier captures under `.build/126/final/` and `.build/126/refinement/` predate the palette revision.

## Mobile glass and layout

- Both layouts use a shared reading card, a Continue action on glass and a viewer shortcut in the header. The last item no longer appears twice on Start. The content, search controls and floating sidebar use separate surfaces. The viewer test now checks that the shortcut is reachable without scrolling.
- On the existing iPhone Duo simulator (iOS 27.2, 24B91016s) build 8 passed Open Location, Open VNC, refusal and dismissal on the outer display. Continue opened the report. The outline passed with full motion, reduced motion and animations off. Inspected the light Home, reader, outline and login captures. The simulator was shut down. This run did not repeat the inner display pose checks or measure hardware frame rate.
- The physical 13-inch iPad Pro (M4), iPadOS 27.2.1, passed all four Release tests on both builds 8 and 9. The tests searched for and opened a PDF, scrolled the report while changing sidebar visibility, resized a live dashboard beside the report and opened and dismissed VNC after a demo refusal. In each build both measured sidebar runs and both measured divider runs recorded zero hitches, 0.000 s total duration and 0.000 ms/s. These figures apply only to those gestures. The installed app reported 1.0.0 (9).
- Build 8 truncated the Open a port subtitle and put one of three Places on a second row in portrait. Build 9 shows the host name by itself and uses the same minimum column width for Places and Websites. Verified both three-column groups in the dark Start capture. The search prompt is more legible. Long paths can still contract in the middle. Build 9's layout changes are to the expanded workspace. The compact reading time gained a VoiceOver label.
- Logs and captures are in `.build/126/ink/` under `duo8`, `duo-reading8`, `ipad8` and `ipad9` with the corresponding `-pics` directories. These are demo screens. No live desktop frame rate, iPhone hardware or VoiceOver session was measured.

## Automated checks

- Shared motion tests passed 13 checks including the held PDF drawing threshold and live preference changes. Viewer tests passed 16 checks. The optional Keychain tests for rotation and unlinking, and remembering and forgetting a password, were skipped.
- The mobile test script passed 22 repository checks, all 10 WebKit fixture checks and the loopback listener assertion. The mobile package passed 9 XCTest cases and 196 Swift Testing cases. An 8,192-heading and 8,192-paragraph fixture took at most 29 geometry reads for the heading and excerpt lookup. This counts layout reads only.
- `git diff --check` passed. The parity check covered 36 of 36 fixtures across 69 rows, with zero rows to fix.
