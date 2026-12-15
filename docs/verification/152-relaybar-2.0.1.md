# Task 152 — RelayBar 2.0.1 for Mac

## Earlier candidates

[PR 44](https://github.com/lx2026/RelayBar/pull/44) contains the Mac and shared changes. Build 78 comes from [0100a5ab](https://github.com/lx2026/RelayBar/commit/0100a5abc275efa7a98beaf57822917373a2e640). The release tree matched `678a2ce547337b5878a9e3c7ddc360e49d6091dd`. The feature branch began in sync with its upstream and the publishing branch. The mobile app and the unrelated icon script stayed outside the release.

Build 76 first ran on the development Mac. Review found that opening a host at a linked start folder could fail before the first listing. The corrected broker validates the resolved path, follows it once and saves a host only after the listing succeeds. Tests cover the physical root, unsafe targets, repeated resolution and host removal during the listing. Build 77 also updated the parity ledger and the Keep Awake tests. A hosted Swift 6.2 error in the login picker required a new build. Neither earlier candidate was published.

## Build 78 archive and privacy

Apple accepted notarization `0a29742f-d576-440e-bd32-adb2e15076e9`. The stapled universal ZIP is 12,815,282 bytes. Its SHA-256 is `a8ae1ffb5762d0fee92fd9ab7b5d89ef3491ae5fdc6174fb969be4b1016e6db0`. A clean extraction passed strict Developer ID and nested signature checks, hardened runtime, timestamp, empty entitlements, stapled ticket, Gatekeeper, macOS 14 minimum, app identity, renderer resource and license checks. The arm64 and x86_64 executable UUIDs matched the dSYM.

Gitleaks found no credentials in the release diff, commits, notes, extracted app or binary strings. The source and extracted app contained no matching configured hostnames, local username or home directory. The ZIP excluded preferences, test output and debug symbols.

## Build 78 on the development Mac

The development Mac backed up build 76, quit the app normally and installed 2.0.1 build 78 in Applications. The executable matched the archive. Signature, ticket, Gatekeeper, relaunch and saved forwarding preference checks passed. A separate official 2.0.0 copy upgraded through a private signed Sparkle feed. Its executable matched build 78 and passed Gatekeeper and strict signature checks.

The installed reader passed all eight broker checks on the development SSH host. The test uploaded its own file, compared the bytes on both read paths, deleted it and confirmed removal.

```text
home      passed 0.66 s   24 folders listed
list      passed 0.11 s   answered through the helper
upload    passed 1.16 s   4128 bytes
find      passed 0.16 s   listed
fetch     passed 0.55 s   bytes match
download  passed 0.15 s   bytes match
delete    passed 0.20 s   deleted
gone      passed 0.11 s   no longer listed
passed: 8 steps
```

All 52 focused tests passed with the installed app path, a temporary snapshot destination and the live SSH check enabled. These include the linked-folder regressions, Keep Awake, Screen, Keychain and SSH host key checks. The parity check covered 36 of 36 fixtures. [Task 147](../task-specs/147-mobile-mac-user.md) tracks mobile sign-in and saved password follow-up. A real Mac account sign-in and a live EC2 DCV session remain unverified.

## Test revisions

The full suite for [build 77](https://github.com/lx2026/RelayBar/commit/728e57ae3e350d94440e3d8ce86e4ae4a79343a7) finished after build 78 was installed. It passed 22 script checks, 249 Swift Testing cases and 11 WebKit checks. XCTest reported 1,410 cases, 63 skipped and no failures. The build 78 rerun uses a separate snapshot of the corrected picker and version metadata. Its tree matches the notarized source.

Build 78 passed 22 script checks, 249 Swift Testing cases and 11 WebKit checks. XCTest reported 1,410 cases with 63 skipped and no failures. The installed interface exited 0 with 192 passed and 14 unproven. The [hosted compiler](https://github.com/lx2026/RelayBar/actions/runs/49597349691/job/152730823633) then reported a naming conflict between the login method dictionary and the Keychain adapter. Build 78 stayed local.

## Build 79

[912c9631](https://github.com/lx2026/RelayBar/commit/912c9631548a43a681c5e828dbce7e4494eca78c) gives the dictionary and the adapter distinct names. The existing preferences key is unchanged. The frozen source tree is `d9476c7e52d88fa19b6660f9341eee3ba53c4881`. All 36 parity fixtures passed. The initial focused run had 20 passes and one live SSH check skipped.

## Build 79 archive and installation

Apple accepted notarization `ca03bb03-1c61-4ad2-a539-af1c5ea13566`. The final stapled ZIP is 12,815,262 bytes. Its SHA-256 is `a8be3c7a79be589ad13b598db9161947aaffb926be106c68839af89bc037c681`. A fresh extraction passed strict and nested signatures, macOS 14 minimum, app identity, hardened runtime, timestamp, empty entitlements, Gatekeeper, ticket, license, renderer resource and both dSYM UUID checks. The release diff, commits, extracted app and executable strings passed credential scans. The configured hosts, username and home path check found no matches in source or app.

A private signed Sparkle feed upgraded a separate official 2.0.0 copy to build 79. The development Mac backed up build 78, quit normally, installed the new app in Applications and relaunched it. The executable matched the distribution ZIP, the saved forwarding preferences retained their checksum and the installed app passed signature, Gatekeeper and ticket checks.

The installed broker passed all eight checks on the development SSH host.

```text
home      passed 0.63 s   24 folders listed
list      passed 0.19 s   answered through the helper
upload    passed 1.11 s   4128 bytes
find      passed 0.13 s   listed
fetch     passed 0.45 s   bytes match
download  passed 0.15 s   bytes match
delete    passed 0.12 s   deleted
gone      passed 0.15 s   no longer listed
passed: 8 steps
```

All 52 focused checks passed with the installed app and development SSH host supplied. This run exercised the live host key check skipped in the initial run, the linked-folder regressions, Screen and Keychain. No SSH or desktop password was recorded. A real Mac account sign-in and EC2 DCV session still need manual confirmation.

## Installed interface for build 79

The installed app ran `--check-interface --pictures .build/interface-check/79` after 527 seconds of inactivity. It exited 0 with 192 passes and no failures. These 14 checks remain unproven.

- The test could not drive four system menu bar interactions. They cover showing the popover from the status item, opening Files from the popover, dismissing it after the action and toggling the popover with the status item.
- The isolated test library has no SSH host. It could not prove Add Path for a file or its error, Add Path over a host folder, Back during opening, undoing a remote deletion, downloading a folder from its row, video transfer progress and cancellation, removing or dismissing a failed recent folder, or keyboard expansion and collapse of a host row.
- Two additional cases need a web view click to show the refused-link notice and a double-click on a file without a preview.

<details>
<summary>Installed interface output</summary>

```text
started: idle 527 s, screen unlocked, display awake
copy: com.lx2026.RelayBar.interface-check, in a new home with a generated library
opened    status item shows the popover            skipped  unproven: no event in this process shows it. A posted click and one sent through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu bar is drawn by the system, whose click reaches the app another way
opened    Remote Files… opens the file window      skipped  unproven: the popover could not be shown; its button's own call opens the window instead
opened    the popover closes after Remote Files…   skipped  unproven: the popover could not be shown
opened    Remote Files… makes RelayBar active, win passed  active: true, frontmost: RelayBar, key window: the file window, after 0.1 s
opened    ⇧⌘O at once after the window opened      passed  a folder panel is shown; the menu sent Open Folder…
opened    first use focuses the SSH address        passed  ready to type a host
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
opened    Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
opened    ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
opened    ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
opened    ⌘X Cut (by item)                         passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘C Copy (by item)                        passed  in the menu bar, disabled, receiver: true; not pressed: it writes the person's pasteboard
opened    ⌘V Paste (by item)                       passed  in the menu bar, disabled, receiver: true; not pressed: it reads the person's pasteboard into the window
opened    ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, disabled, receiver: true; not pressed: it reads the person's pasteboard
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
returned  Services in the app menu                 passed  the Services item shows RelayBar's own; RelayBar's own has 39 items; the app's servicesMenu reads another menu "Services" with 0 items (SwiftUI.AppKitApplication)
returned  ⌥⌘H Hide Others (by item)                passed  in the menu bar, enabled, receiver: true; not pressed: it hides the person's other apps
returned  ⌘Q Quit RelayBar (by item)               passed  in the menu bar, enabled, receiver: true; not pressed: the spec checks Quit by its item
returned  ⌘X Cut (by item)                         passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘C Copy (by item)                        passed  in the menu bar, enabled, receiver: true; not pressed: it writes the person's pasteboard
returned  ⌘V Paste (by item)                       passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard into the window
returned  ⌥⇧⌘V Paste and Match Style (by item)     passed  in the menu bar, enabled, receiver: true; not pressed: it reads the person's pasteboard
returned  ⌘↑ Parent Folder (by item)               passed  in the menu bar, hidden, receiver: true; not pressed: it is for remote folders and hidden for a local one
files     the folder header shows the folder's pat passed  the header shows ~/Library
files     a file row gives its date and size       passed  it reads Dec 15, 2026 at 9:19 AM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
files     a file row offers Open, Export, Move to  passed  Open, Export Exact Copy…, Move to Trash
files     Pin Folder adds a shortcut without navig passed  row changed: true, in Quick Open: true, selection kept: true
files     Unpin Folder removes the shortcut        passed  row offers Pin Folder again: true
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
closed    Screen opens on a stopped forward        passed  One Screen action, SSH stayed stopped
closed    Mac User sign-in                         passed  username and secure password available
closed    Screen returns to the same window        passed  search retained
closed    Screen recalls the saved account         passed  fixture account shown, SSH stayed stopped
closed    Forget saved login                       passed  fixture removed, save option restored
dcv       DCV opens without a running tunnel       passed  Screen shows DCV without connecting
dcv       Open desktop hands off the session       passed  one HTTPS URL captured locally
power     Keep Awake                               passed  Normal
power     Keep System Awake                        passed  Keep System Awake
power     Keep System & Display Awake              passed  Keep System & Display Awake
power     Normal                                   passed  Normal
power     Closed-Lid Mode                          passed  expected Disable Sleep…, system sleep unchanged: true
power     Cancel                                   passed  expected Closed-Lid Mode, system sleep unchanged: true
passed: 192 rows, 14 skipped as unproven
ended: 68 s, idle 595 s at the end; pictures in .build/interface-check/79
```

</details>

## Full suite for build 79

The full test run started from the same source tree as the signed build. SwiftPM added the BigInt 5.7.0 pin in the mobile package lockfile in the disposable test copy. The release source stayed clean. On the development Mac with Xcode 27.3 and Swift 6.4.4, the suite exited 0. It passed 22 script checks, 249 Swift Testing cases and 11 WebKit checks. XCTest reported 1,410 cases with 63 skipped and zero failures.

## CI and local Release build

GitHub [cancelled the first attempt](https://github.com/lx2026/RelayBar/actions/runs/49600434164/job/152741923385) at `912c9631` because it could not allocate an arm64 Mac. No compilation ran. The [retry on the same commit](https://github.com/lx2026/RelayBar/actions/runs/49600434164/job/152755535879) completed checkout and Xcode selection and reached the test script.

The unsigned Release build succeeded locally using Xcode 27.3 (27C47) and Swift 6.4.4 with signing disabled and separate derived data. The source tree remained unchanged and the final signed ZIP still matched the recorded SHA-256. That run provides no Swift 6.2 result.

The hosted retry linked RelayBarPackageTests at 17:53 UTC. It produced no further test output before cancellation at 19:11 UTC. GitHub reported terminating an orphaned `xctest`. The last test could not be identified. The optional hosted check was pending at merge. Local tests and the unsigned build passed on the exact release tree. The hosted suite has no passing result for this revision.

## Published 15 December 2026

[PR 44](https://github.com/lx2026/RelayBar/pull/44) merged as [020b0256](https://github.com/lx2026/RelayBar/commit/020b0256). Its tree matched the signed build. The annotated [v2.0.1 tag](https://github.com/lx2026/RelayBar/releases/tag/v2.0.1) points to `912c9631`. GitHub marked it latest and stable with one [RelayBar.zip](https://github.com/lx2026/RelayBar/releases/download/v2.0.1/RelayBar.zip). An unauthenticated download matched every byte, the size and SHA-256 above. A clean extraction passed the signature, ticket, Gatekeeper, architecture, dSYM, metadata, resource and license checks.

The [signed feed](https://github.com/lx2026/RelayBar/commit/a0a42eef) retained all five earlier entries. The production feed matched the committed bytes and all six enclosures verified. Sparkle upgraded a separate official 2.0.0 installation through the production feed. Its executable matched build 79 and passed signature, staple and Gatekeeper checks.

The [website and README](https://github.com/lx2026/RelayBar/commit/d51ffaa2) and [Homebrew cask](https://github.com/lx2026/homebrew-tap/commit/30b91fe8ef749f485bacb858d45c4224a0343851) matched the public asset and OS requirement. Homebrew style, strict online audit and livecheck passed. In an isolated prefix, a 2.0.0 upgrade with `--no-quit` and a fresh install both produced the expected executable. Each passed strict code signature, ticket and Gatekeeper checks. Homebrew’s uninstall routine removed both copies with quitting disabled.

The installed app had an active tunnel. Its process and SSH connection stayed running throughout the Homebrew tests. Automatic quit and relaunch on upgrade and quitting during uninstall remain unverified. The 14 interface skips above, live Mac account sign-in and a live EC2 DCV session remain unproven.
