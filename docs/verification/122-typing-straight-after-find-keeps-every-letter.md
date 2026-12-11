# Task 122 — Typing straight after Find keeps every letter

Record of 2026-12-10. Installed as RelayBar 2.0.0 (49) from `2bbe3d12`.

## Where the letters went

The interface check was run on a local build with trace lines in the hold, the page view and the check, and its log read after each run.

1. **Before Find ran.** With the page focused, WebKit sends every key to the page's process and acts on a shortcut only when the answer is back. ⌘F and the five letters went that way together; the letters reached the page before Find had run and begun holding letters for its field. What a run kept depended on which answers came back after the hold began: one letter on build 48, none or all five on later runs.
2. **While the window left full screen.** With Find made to run at once, letters still waiting in the app's queue, and letters posted 60 ms apart during the animation, were never seen by any handler: a window leaving full screen drops the keys that arrive while it moves.

## What changed

- The page view hands a shortcut of one of the app's own commands (a menu item with a target) to the menu bar at once while it has the focus; Copy, Select All and the other editing keys stay WebKit's.
- ⌘F in the full-screen viewer shows the find bar above the page and stays full screen. The owner chose this on 2026-12-10 over leaving full screen and losing what is typed during the animation.
- The hold for letters typed before the field has the focus stays; it is what catches them once Find runs at once.
- The check: it brings Finder forward before it opens RelayBar again, and it waits for the undo's "Restored" notice before the export whose notice it reads. Its "opening RelayBar again" row had failed since it was written because a copy that only deactivates itself stays the active app with no key window and cannot make one key again; no person can bring that about.

## Evidence

- `FieldTypeAheadTests.testAnOwnShortcutRunsAtOnceWhileThePageHasTheFocus` fails without the page view's change.
- RelayBar's tests passed on `afbc6940` (0 failures), and the changed classes again after the merge that follows it.
- Installed build 49: `--check-interface` exited 0 with 176 rows passed, none failed and 14 skipped as unproven (the status-item popover, rows that need a host, a refused link, a file with no preview). `⌘F in the viewer, then typing at once` passed in all four stages with the window still full screen; `opening RelayBar again` passed; the export rows passed. Build 48 failed five rows.
- Signature, stapled ticket, Gatekeeper and `--check-remote-files` (eight steps against a live host, exit 1 for a host that does not exist) passed on the installed copy; the owner's preference documents and defaults were the same before and after.

## Unproven

- The check posts its keys. A person typing a word straight after ⌘F, in and out of the full-screen viewer, has not been watched.
- The mobile app has ⌘F on a keyboard through the shared Find action and no full-screen viewer to leave. Whether letters typed straight after ⌘F are lost on an iPad was not tried: no device was available.
