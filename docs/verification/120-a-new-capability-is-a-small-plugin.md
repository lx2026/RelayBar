# Task 120 verification — Lean shared architecture and plugin boundaries

## Build 55, 2026-12-11

This round used the working tree on `codex/phase-1b-2b-sleeps-and-store-cleanup` at `869d2285`. The results for earlier builds below describe those builds only. The subsequent audit of installed build 54 also passed 176 interface rows and left the same 14 unproven.

### Performance and behavior

- After the library index has been read, each new scan batch adds only its files to the index. A replacement clears obsolete entries. Selection observers stayed quiet on unrelated changes and updated when the selected file changed, disappeared or returned. Search keystrokes and transfer progress also passed the redraw tests.
- In `StoreObservationTests.testIncrementalScanExtendsAnAlreadyUsedIndex`, 199 batches of 100 files with a lookup between batches took a median 130.85 ms before and 28.58 ms after the change over five local debug runs each. This measures index maintenance and lookup, excluding filesystem enumeration and rendering.
- One live reader item plus 200 refreshes of its folder retained two listing snapshots. After 200 small folders and sixteen folders of 4,000 entries, the broker retained 11 snapshots with 40,001 entries including the held item. The entries alone occupied 3,840,096 inline bytes. The path cache budgets 128 folders, 40,000 entries and an estimated 12 MiB of payload, always keeping the newest folder. Live references can outlast cache eviction. These limits apply to cached data. Total process memory includes other allocations. Long names exercised the byte limit. A delayed response preserved its caller’s snapshot without overwriting a newer result.
- Comment state, one retry after a confirmed write conflict, comment rows, WebKit configuration, link classification, PDF controls and document search sources now use shared implementations. The first suite run exposed a mobile comment timestamp mismatch. The SFTP path now returns the representation decoded from the exact bytes it writes. Turning Comments off clears the active attachment and guards against late work.
- Core services with a shared lifetime mount together. Formats with independent switches, limits or live sessions retain their own lifetimes. The tests still cover cancellation, retirement and reactivation. The debug-only mechanism for removing a node exercises those lifecycles. The sample file kind remains a behavioral fixture without imposing a zero-edit extension contract. Both action-placement goldens passed. The four ordinary and extended Markdown pictures in light and dark appearance matched byte for byte.
- Fixtures cover build 44’s saved preferences, plugin choices, search index and comment data, preservation of unknown settings, and per-host cleanup. The disposable remote preview is deliberately rebuilt on a new session. `RemotePreviewTests.testPreviewFileWrittenByBuild44IsIgnoredSoThePreviewIsMadeAgain` covers that exception.
- The larger reader test opened and scanned 50,000 files. The document test switched 200 times between Markdown and HTML in 6.04 seconds using one WebKit view. Test process peak RSS was 314,998,784 bytes after 100 switches and 316,768,256 bytes after 200.

### Production Swift

The count includes every `.swift` file under `Apps/*/Sources` and `Packages/*/Sources`. The current tree contains **70,493 lines in 364 files**, down 5,151 from the Task 120 peak at `a277a317` and 2,695 from `2bda51d4`. Earlier work moved 2,050 lines out of production into tools and test support. Those lines count toward the reduction without being deleted. The final pass adds 103 lines versus build 54, including explicit listing lifetimes, cache bounds and iPad interaction changes. The full feature set still uses 7,245 more lines than the pre-task tree at `cf63478`.

### Automated checks

- `RELAYBAR_BUILT_APP=/Applications/RelayBar.app SWIFT_JOBS=2 nice -n 12 ./scripts/test.sh all` exited 0 on the rerun. Python ran 22 tests, RelayTransport 48, AppComposition 269 (4 skipped), RelayBar 467 (38 skipped), ReaderKit 576 (18 skipped), and mobile 9 XCTest and 188 Swift Testing tests. The previously failing `openSSHContinueReading` passed. All 11 WebViewCheck probes passed.
- `./scripts/test.sh parity` reported 64 rows, 36 of 36 fixture cases covered and zero rows to fix. The notebook and table fallback and shared Comments text rows are closed. Both app property lists passed `plutil -lint`. The shell test runner passed `bash -n`, and `git diff --check` passed.
- The iOS Simulator build and the signed Release build for device testing both succeeded. Swift package tests and WebKit checks ran on the Mac. The simulator UI tests used the existing iPad without parallel clones.

### iPhone and iPad

On the iPhone 18 Pro simulator the demo home screen showed Continue. On the iPad Pro 11-inch (M5) simulator the initial PDF search timed out under load. The three existing UI tests then passed together, covering Continue, rendering the first PDF page, search, rotation and hidden-file state. After the motion changes, the new interaction test passed separately. It hid and showed the sidebar, swiped the document both ways, opened Run monitor alongside the report, moved the divider by 100 points within a 12-point tolerance, closed the second pane and found the report again. Both existing simulators ended shut down. No devices or runtimes were created.

After the owner unlocked the physical 13-inch iPad Pro (M4) on iPadOS 27.2.1 (24B156), the Release run of `FolderInteractionTests.testReaderMotionOnIPad` passed in 34.649 seconds. In each of two measured iterations, the reader hid the sidebar, swiped up, showed the sidebar and swiped down. XCTest recorded zero hitches, zero seconds of hitch time and a zero ms/s hitch ratio in both iterations. Outside the measured interval, the test opened Run monitor beside the report, dragged the divider 100 points within a 12-point tolerance and closed the second pane. The divider disappeared and the report remained visible.

The [device checklist](mobile-device-checklist.md) tracks the remaining manual coverage, including restoration, Reduce Motion and the per-host Comments switch. No physical iPhone was tested.

### Installed RelayBar 2.0.0 (55)

The build 54 backup passed verification before the app quit normally. The universal binary and dSYM UUIDs matched for both architectures. Apple accepted the local build. The installed executable matched the signed copy and passed strict signature, stapled ticket, Gatekeeper and all three `ProductNameTests` checks. RelayBar relaunched in the background. Both preference JSON files retained their hashes. Nothing was published.

The installed `--check-remote-files` command exited 0 on a live SSH host through the helper. It listed home and the target, uploaded 4,128 bytes, found them, matched the fetched and downloaded bytes, deleted the file and confirmed its absence.

The installed `--check-interface --pictures .build/interface-check/55` waited for 301 seconds of idle time and exited 0 in 64 seconds once started. The result was **176 passed, 0 failed, 14 unproven**. Pictures remain under `.build/`.

### All 14 unproven interface rows

The harness could not operate the system popover.

1. The status item shows the popover.
2. Remote Files opens the file window from the popover.
3. The popover closes after Remote Files.
4. The status item opens and closes the popover on a later visit.

The isolated copy had no host.

5. Add Path opens a file’s folder or keeps the error.
6. Add Path works over an open host folder.
7. Back cancels a folder being opened.
8. Command-Z undoes a deletion on a host.
9. Download Folder works from a host folder row.
10. Video fetch shows percentage and bytes and allows cancellation.
11. A failed folder offers Remove from Recents and Dismiss.
12. The host row expands and collapses with the arrow keys and shows the note.

The last two need a link click in WebKit and a file with no preview.

13. A refused link shows its notice.
14. Double-clicking a file with no preview works as expected.

<details>
<summary>Build 55 installed interface output, with the checkout path shortened</summary>

```text
waiting: the keyboard or pointer was used 70 s ago; the check starts after 300 s without use, or at once with --now
started: idle 301 s, screen unlocked, display awake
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
files     a file row gives its date and size       passed  it reads Dec 11, 2026 at 3:07 PM · 176 bytes; not drawn: the column is 204 points wide, too narrow beside the name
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
passed: 176 rows, 14 skipped as unproven
ended: 64 s, idle 366 s at the end; pictures in .build/interface-check/55
```

</details>

## Historical results through build 48

State on 2026-12-10: RelayBar build 48 (`071d4190`) is installed with viewers, PDF, file actions, search sources and comments as plugins, the smaller kernel and layers, and the lighter tests. Signature, ticket, Gatekeeper and `--check-remote-files` (eight steps) passed and the owner's data was unchanged; all four packages' tests pass and parity has 0 rows to fix. Its interface check exited 1 with 171 of 190 rows passed, 5 failed and 14 skipped; the five failures were two problems older than this task. Build 49 (`2bbe3d12`, Task 122) closed both: its installed interface check exited 0 with 176 passed, none failed and 14 skipped. Build 50 (`a8ab8e3c`) followed the same day with a fix for an abort on macOS 14 and 15 and with tests that no longer depend on timing; its installed interface check gave the same result. The owner opened a PDF in the installed build and saw its pages draw. The mobile app (1.0.0, build 3) was built from `d4e9c247` and installed on the owner's iPad on 2026-12-10 as a development copy; the iPad was locked then. Once it was unlocked the same day, the two UI tests below ran on the iPad itself with `--demo-host`, on data of their own: their pictures from the device show the Markdown document under its bar of controls and the PDF's two pages with "Page 1 of 2". The first run there showed "The file doesn't exist." because the demo host listed its bundled files by a path that is spelled differently on a device; it now lists them relative to their folder. Nothing was typed or tapped by a person, and the owner's own hosts were not opened. Launched with `--demo-host` in an iPad simulator on iOS 27 with no window on screen, it drew its start page with the demo host's places, websites and recent files, and a UI test there tapped Continue and saw the reader draw a Markdown document (headings, a table, a code block, a formula and an image) under its bar of controls. A second UI test found the demo host's two-page PDF by name and saw iOS's own PDF view draw its pages with "Page 1 of 2" beneath. Find, the outline and zoom in a PDF were not exercised there. Its off-screen gallery, run on 2026-12-10, draws a PDF's pages, find with matches marked and the outline on the phone and iPad boards (there the Mac draws the pages as pictures, so the device's own PDF view is unseen). Adding PDF at the task's start meant edits at 73 places in 26 existing files; now it is PDF's own folders and one mounting line in each app (`11bec4b4` removes exactly those). Production Swift is 9,396 lines above the task's start at `8e6d4d5`, so the code did not get smaller; the owner accepted that as the cost of the plugin system and the new abilities, and no further reduction is planned.

## The join

`base/joined` is the file actions line (94e072b) with the sixth round (885f196) and the store's parts (2d5d93e) merged in, each as a merge commit.

- **Sixth round.** The mobile tests' package dependencies and the host workspace's new `questions` argument collided; both lines kept. The kind scan's lists were re-keyed by hand to the declarations the file actions moved.
- **Store parts.** Both lines had moved the same members: the store's to its parts, the file actions' into `LibraryActions`. The actions now read the parts (`store.mutations`, `store.transfers` and the rest). The store's panels go through the file actions' `ScreenEffects` seam, and the store line's own panel code was dropped. ReaderCore's `FileExporting` and `FileRemoval` share their names with ReaderKit's store protocols, so they are written qualified. A view that lists the file actions observes the parts the actions read. `ReaderColumn`, `IconsWorkspace` and `IconsRow` still observe their parts, but their bodies read them through `store`, so the file actions golden can read those views without a window. The kind scan's lists and four action-name allowances were re-keyed to the parts' files.
- **Goldens.** Both `viewer-answers.jsonl` files are unchanged from 8e6d4d5. No line left either `file-actions.txt`. The store's behaviour and redraw goldens are unchanged from 2d5d93e.
- **Checks on the tip.** `./scripts/test.sh all` exited 0:
  - Python: 22 tests.
  - Transport: 48 tests.
  - Shared: 11, 59, 55 and 193 tests.
  - RelayBarTests: 475 tests, 41 skipped.
  - ReaderKitTests: 645 tests, 19 skipped.
  - Mobile: 8 XCTest tests, and 207 swift-testing tests with the 2 known issues.
  - WebViewCheck passed.
- **Parity and builds.** Parity has 0 rows to fix. The Release build of the Mac app and the mobile simulator build both succeeded.
- **Not run.** No app was launched or installed.

## Viewers behind one slot

- **What moved.** Both reader screens now ask the kind catalog for the file's viewer definition and show the view that viewer's plugin contributes. They no longer switch over the viewer. Each plugin declares its viewer, and `makeSession` returns a real session:
  - mobile: `DocumentSession` for pages, images and video, and `PDFViewerSession` for PDF;
  - Mac: `StageSession`, `PageViewerSession` and `PDFViewerSession`.
- **Chrome and keys.** The bar, outline, source switch, find, comments, keys, readiness and held picture come from the definition's capabilities or from the session on show. Actions receive that session.
- **Contracts.** Added `KindCatalog.viewer(_:)`, `ReaderExtension(viewers:)`, the `.placeInFolder` capability and `ViewerContext`. Removed the unused session members and types, `ThumbnailRequest`, `ViewerChrome.split` and `width`, and the two viewer keys. The viewer code itself moved unchanged.
- **Tests.**
  - shared: 176 tests, 3 skipped;
  - mobile: 195 tests;
  - RelayBar: 644 tests, 19 skipped;
  - 0 failures in all three.
  - The test-plugin expected failures now pass without their marks. Both `viewer-answers.jsonl` files are unchanged.
- **Unproven.** No app was launched. These need a real click, key or tap:
  - switching between viewers;
  - the held picture during the swap;
  - outline and source toggles;
  - PDF outline jumps;
  - keys on a web page;
  - place-in-folder on an image.
- **Not merged.** The `feat/viewer-step-0` tests need a renamed contracts module and six API ports, which is more than the half-hour box. They are left on their branch.

## Paying the code back (deletions only)

- **Removed.** ReaderCore contracts nothing gave or read: details sections, interface-check rows, gallery boards and `ViewerFileAccess`. Also removed: the runtime's record of outside reads, unused kernel members, and the structure checks `OfferReaders`, `ShippedModules`, the own-test-file check, `PartBoundaryTests` and `StoreForwardingTests`.
- **Net.** Production Swift −252 lines, tests and fixtures −987. Nothing a person sees changed. Both `viewer-answers.jsonl` files are unchanged.
- **Tests.** Run with three jobs:
  - shared: 298;
  - RelayBar: 1095;
  - mobile: 192 + 8;
  - 0 failures; parity unchanged.
- **Builds.** The Mac Release and iOS Simulator builds compile.
## PDF as a plugin

- **Where it lives.** `ReaderCore/Plugins/PDF` holds the shared kind, reading, fit and page capsule. `ReaderKit/Plugins/PDF` and `ReaderViews/Plugins/PDF` hold the Mac's format, text search, plugin, session and view. `MobileCore/Plugins/PDF` holds mobile's plugin, session, model and pane. Each app mounts it with one line.
- **General questions in place of PDF.** The core now asks the kind and the viewer instead of naming PDF: the kind's type name and tile picture (`drawsTile`), the catalog's Settings rows, and the viewer's rail, tile policy, held drawing, viewing limit, offline limit and capabilities. Views arrive as `ViewerViewContribution` parts. The `pdf` cases are gone from `ReaderViewer`, `PhotoFormat` and mobile's `Format`.
- **Proof.** `11bec4b4` deletes the four folders, the two mount lines and the plugin's four test files (16 files, 3,433 deletions, no other file). Shared, Mac and mobile all built and their tests passed without it. `70789ccf` reverts it exactly.
- **Test changes before the proof.** `b59922d6` adapted tests that used PDF as a sample. The preference tests take Markdown as the known kind. The search-source lists expect `pdf` only while its plugin is mounted. `file-actions.txt` and the needs checks behind the PDF row skip without the plugin.
- **Saved data.** Saved preference files still load: a `pdf` choice is kept as written, with or without the plugin. Both `viewer-answers.jsonl` files are unchanged.
- **Lines.** Production Swift against `9050f950` is +703 / −619 (net +84). Outside the plugin folders it is +366 / −499 (net −133).
- **Tests at `70789ccf`:**
  - transport: 48;
  - shared: 10, 59, 55 and 176, with 5 skipped;
  - RelayBarTests: 471, 41 skipped;
  - ReaderKitTests: 644, 19 skipped;
  - mobile: 8 XCTest and 194 swift-testing tests;
  - WebViewCheck passed and the script tests are OK.
  - 0 failures. Parity has 0 rows to fix.
- **Builds.** The Mac Release build and the mobile simulator build succeeded.
- **Unproven.** No app was launched. A real click or tap must still prove that a PDF opens, pages, zooms, finds, shows its outline, details, tile and Settings row, on this Mac and from a host, in both apps, and with PDF off.
## Actions written once (`feat/actions-written-once`)

- **Fix.** A field inside a page counts as typing only while its web view has the keyboard (`ReaderKeyRoute`). Tested: Mac ⇧F through the window's key handler with the field still focused in the page and the list focused; mobile and shared by the rule.
- **Actions.** Each action is a plugin in its own file. The six shared ones are mounted by one line in each app. Reserved keys come from the mounted plugins; `PluginKeys.shipped` is gone. `MadeUpAction` (test-only) is in RelayBar's Media menu and answers ⌃⌥⌘K there, and is in mobile's More with its shortcut.
- **Changed for a hypothetical plugin only.** A key only the other app's own plugin takes, such as Escape when nothing took it, is no longer held in this app. The `escapeUnhandled` probe is removed.
- **Tests.** Shared 176 (3 skipped); transport 48; RelayBar 471 + 645 (60 skipped); mobile 196 and WebViewCheck. 0 failures. The release and iOS Simulator builds compile. Both `file-actions.txt` and both `viewer-answers.jsonl` files are unchanged.
- **Unproven.** No app was launched. These need a real event: typing in a page field, then clicking the list and pressing ⇧F; the same on iPad; ⌃⌥⌘K from iPad's More.

## Installed as build 45

On 2026-12-09 build 45 (`52bc20c0`) was notarized, stapled and installed over build 44. Signature, ticket and Gatekeeper passed; `--check-remote-files` passed its eight steps from the installed copy; the owner's data was unchanged. The interface check had not run, so the viewer slot, the PDF plugin and the actions are unproven on screen.


## Search sources as plugins (branch `feat/search-source-plugins`)

- **What.** The earlier search sources work merged on the current base. Both apps read every source on `ReaderKeys.SearchTextSources`. Prompt Search is one shared plugin with one node and one source. A search's access now gives only a companion's bytes (`companionBytes`), so neither app's search names a source. Mobile's index finds its documents by the budget with first claim.
- **Cost proof.** `SampleSearchSource` is one test-only file. Each app's tests mount it with one line, and it is found on this Mac and on a host in both apps.
- **Not shared.** Document text is still two sources: RelayBar's (this Mac only; on a host RelayBar finds documents through the helper's search) and File Search's on mobile. PDF text is RelayBar's, on this Mac only, in its PDF plugin folder.
- **Net production Swift.** About +1,256 lines, almost all from the merged branch: mobile's multi-source index and RelayBar's host search walk and reads.
- **Tests.** Shared 300, RelayBar 1,101, mobile 224 and transport 48 tests passed. WebViewCheck and the script tests passed, parity has 0 rows to fix, and the golden answers are unchanged. The Mac Release build and the mobile simulator build succeeded.
- **Unproven.** No app was launched. A real search on a host is still needed in both apps (`prompt` text, document text and the status line), plus Prompt Search off and on.

## Keys at window open and typing after ⌘F (branch `fix/keys-at-window-open`)

- **Keys missing after the window opened (build 45's check).** Two causes in `ReaderMenus`: before the reader's plugins load, its menus held no items, so ⇧⌘O at once had none; and each reopening drew new menus that `refill()` left empty, as its record of what was drawn still matched, so ⌘W and ⌘Z were gone. The menus now draw from the actions the plugins that are on declare until the reader has started, and each new drawing is filled.
- **⌘F in the viewer, then typing at once.** The check's picture shows the field focused and empty, not part of the word. Likely cause, not seen on screen: when the hold ended with the page holding the focus (the 1.5 s limit passing while the viewer left full screen), the letters were posted to the page and lost. They now go into the find field whenever it is drawn.
- **Tests.** One test each in `AppKeysTests` and `FieldTypeAheadTests`, failing before and passing after. Unproven until `--check-interface` runs on screen.
## Comments as a tool on a page (branch `feat/comments-as-page-tool`)

- **What.** Comments is one plugin in each app, mounted by one line. Its reader part declares a page tool (`CommentsTool` in the shared package: script, which pages take comments, the button's symbol and label, the opening rule for tables and notebooks). Each app has one file for the tool (`DocumentComments`, `ReaderComments`) and one for its views. Pages run every mounted tool's script and ask `PageTools` for the button, overlay, notice, menu, typing and leave guard; no viewer or reader screen names comments.
- **Unmount proof.** `acb29c35` removes both mount lines and the plugin's own tests, and every suite passed; `65a7eaa3` is its exact revert.
- **Kept different.** The Mac hides the button with no comments and has an in-page editor, "Add Comment", a once-a-second file check and a leave guard; mobile shows the count, uses popovers, says "Comment", refreshes every 15 s, has no leave guard and no switch.
- **Net production Swift.** +177: core −75, the Comments plugin +252 (mostly views moved from the screens and the tool conformances).
- **Tests.** Shared 298, RelayBar 1,102, mobile 211 and transport 48 tests passed, plus WebViewCheck and the script tests; parity has 0 rows to fix; the golden answers are unchanged; the Mac Release and iOS simulator builds succeeded.
- **Unproven.** No app was launched. Adding, editing and deleting a comment by hand, its marks, a host's comments and the context menu still need a real click or tap in each app.

## Installed as builds 46 and 47

Build 45's interface check exited 1 (167 passed, 9 failed, 14 skipped of 190); the four new failures were menu keys missing right after the window opened or reopened, fixed in `fix/keys-at-window-open`. On 2026-12-10 build 47 (`d7a1c3bc`) is installed with every plugin piece of this task: viewers, PDF, file actions, search sources and comments. Signature, ticket, Gatekeeper and `--check-remote-files` (eight steps) passed and the owner's data was unchanged. The interface check refused on a locked screen (exit 3), so nothing in build 47 is proven on screen.

## Smaller foundations (branch `chore/smaller-foundations`, from `5184d245`)

- **What.** The kernel loses optional needs, contribution claims, refusals and leases, the app-key reservation and the launch-time plugin needs check; the store's parts hold the store in place of four context protocols and six single-use service protocols. These only caught programmer mistakes no shipped plugin makes.
- **Net Swift against `5184d245`.** Production −1,216, tests −2,470.
- **Tests.** Shared 279, RelayBar 1,080 and mobile 202 (plus its XCTest cases) passed with warnings as errors; parity has 0 rows to fix; the golden answers are unchanged.
- **Kept.** The Plugins window's legend still lists Refused, though no feature reaches it now. No app was built for release, installed or launched.

## Smaller layers (branch `chore/smaller-layers`, from `e0c57b23`)

- **What.** The Plugins screens lose their drawing recorder, the unreachable Refused state (legend and mark) and two duplicate state enums; the screen-effect refusal reporter and its exit check go (a refusal is recorded and logged); the reader's six remote contracts become one (`RemoteFilesServing`, one service key); test-only queries go (`ViewerSessions`, `unmetNeeds`, `plugins(declaring:)`, `isOnMap`, `isExporting`).
- **Net Swift against `e0c57b23`.** Production −290, tests −286. The −1,500 target was not reached: what is left in the named layers is behaviour with real users.
- **Seen by a person.** The Plugins legend no longer lists Refused; nothing else.
- **Tests.** Shared 277, RelayBar 1,077, mobile 199 plus 14 XCTest cases passed with warnings as errors; parity has 0 rows to fix. No app was built for release, installed or launched.

## Revised Task 120 execution (2026-12-11, build 54)

Executed on feature branch `codex/phase-1b-2b-sleeps-and-store-cleanup` (based on `origin/main` `2bda51d4`) against the revised 2026-12-11 Task 120 specification.

- **Changes landed in this slice:**
  1. `LibraryStore` migrated to Swift `@Observable` with `OperationActivity` and manual forwarding removed; `StoreObservationTests` verifies search keystrokes, scan batches, and transfer progress ticks do not redraw unrelated views. Local folder children unified on `localFolders.results` and `FolderTreeBuilder` retired.
  2. Confirmed-dead code and unused kernel primitives removed (`TypingFields`, `Slot.drained`, `ActionNeed.session`/`FileActionHost.session`, `PluginDescriptor.requires`, `Plugin.settings`, `PreferenceStore.settings/update`, dead `ReaderScanningFeature.scan`, unread `HostAssetResult.companions` in Swift and Python helper).
  3. Cross-app sharing and internal deduplication landed for `DocumentReview` (`CommentsFile.mutated`, `CommentPageReport` anchoring/report helpers), `HouseStyle` (`Hairline`, `HouseClipboard`), `PreviewSupport` (`ImageThumbnail`), `ReaderCore` (`PDFReading` helpers, `KeyShortcut`/`SearchMatching` emphasis), `ObsidianMarkdownCompatibility.swift` (before/after WebKit rendered PNGs under `.build/markdown-check/{before,after}` for `ordinary-{light,dark}.png` and `extended-{light,dark}.png` are byte-for-byte identical, `diff -rq` exit 0), Mobile `HostWorkspace`/`PadWorkspace`, and Mac UI/tunnel/SFTP modules (with saved-tunnel JSON decode compatibility test).
  4. Both open UX parity rows closed: mobile notebook/table files fall back to plain text when their preview node fails, and Comments uses one shared switchable `CommentsTool.descriptor` / `SharedPlugins.comments` in both apps (per-host `CommentAccess` on mobile, with `ReviewAccess` identity guarding and live page re-attach when toggled while a document is open).
  5. `RemoteFileBroker` retains listings and libraries in memory for the opening session's lifetime (dropping 32-entry / 1-hour eviction while preserving all listing-authority checks and session scoping), and `RelayRemoteClient` drops stale-renewal/retry and 16-listing batch-split churn.
  6. `ActionPlacementGoldenTests` captured against the prior `GiveActions` fibers before replacing static built-in action fibers with `FeatureRuntime.registerStatic`, then extended to assert zero `actions.*` fibers exist and to cover both root (`at: nil`) and `"reader"` (`at: "reader"`) mounts (switchable plugin actions remain dynamic); seven `Session*` keys collapsed into one `RelaySession`; single-implementation `PageTools` replaced with direct Comments wiring gated by the Comments plugin.
- **Production Swift LOC (`Sources/`):**
  - `cf63478` (pre-Task-120): 63,248 lines (253 files)
  - `a277a317` (Task-120 peak): 75,644 lines (386 files)
  - `origin/main` (PR #43): 73,188 lines (367 files)
  - Current working tree (build 54 + mobile review fix): **70,390 lines (358 files)** — **−5,254 lines vs `a277a317`** (−2,798 lines vs `origin/main`).
- **Automated checks (all exit 0, 0 failures):**
  - `./scripts/test.sh all`: Python 22; `RelayTransport` 48; shared (`ReaderCoreTests` 11, `MarkdownRenderingTests` 59 with 2 skipped, `DocumentReviewTests` 55, `CompositionTests` 144 with 2 skipped); `RelayBarTests` 464 (39 skipped); `ReaderKitTests` 576 (18 skipped); `MobileCoreTests` 9 XCTest + 188 Swift Testing; `WebViewCheck` 11/11 PASS.
  - `./scripts/test.sh parity`: 2 definitions, 36/36 fixture cases, 64 ledger rows, **0 rows to fix**.
  - `plutil -lint Apps/RelayBar/Packaging/Info.plist Apps/RelayBarMobile/App/Info.plist`: OK.
  - `git diff --check`: clean.
  - iOS Simulator build (`xcodebuild -project Apps/RelayBarMobile/RelayBarMobile.xcodeproj -scheme RelayBarMobile -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/mobile-ios CODE_SIGNING_ALLOWED=NO build`): **BUILD SUCCEEDED**.
- **Local install (RelayBar 2.0.0 build 54):**
  - Notarized (`Accepted` by Apple with `AC_NOTARY`), stapled, backed up build 53 under `.build/app-backups/`, quit build 53 normally, installed into `/Applications/RelayBar.app`, and relaunched in background. (Follow-up edits after build 54 installation touch only MobileCore/MobileUI, comment text, tests, and docs; RelayBar compiled code is unchanged.)
  - Verified on installed bundle: `codesign --verify --deep --strict` OK, `xcrun stapler validate` OK, `spctl --assess --type execute` accepted (`Notarized Developer ID`), `RELAYBAR_BUILT_APP=/Applications/RelayBar.app` `ProductNameTests` 3/3 passed, owner `com.lx2026.RelayBar` defaults SHA-256 unchanged and preference files untouched.
  - Installed `--check-remote-files` against a live host: all 8 steps passed (home 0.90 s, list 0.07 s answered through helper, upload 0.52 s, find 0.06 s, fetch 0.24 s bytes match, download 0.09 s bytes match, delete 0.06 s, gone 0.06 s; exit 0). Against `nonexistent.invalid /tmp`: failed cleanly with exit 1.
- **Outstanding when build 54 was installed (see build 55 above for the follow-up).**
  - **Work 3 remaining:** Comments session controllers (`DocumentComments` vs `ReaderComments`) and comment row views, WebKit configuration/link routing (`ReaderLink` remains mobile-only), and PDF controllers (`PDFReaderModel` vs `ReaderPDF`) are still separate per app beyond the shared helpers extracted in this slice.
  - **Work 6 remaining:** `ReaderComposition.swift` still keeps its 23 core `FeatureNode` wrappers; flattening non-switchable core services into direct setup remains open.
  - `/Applications/RelayBar.app/Contents/MacOS/RelayBar --check-interface --pictures .build/interface-check/54` was not started while the owner was active at the Mac (HID idle 0 s) and remains unproven on build 54 until run under its 5-minute idle rule.
  - Physical iPhone/iPad UI checks on the revised tree (notebook/table text fallback, per-host Comments toggle, and direct Comments wiring) have not been run on a device.
