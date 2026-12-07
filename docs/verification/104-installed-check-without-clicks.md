# Task 104 verification

`RelayBar --check-remote-files <ssh-host> <remote-folder>` tests the reader's remote files against a host from a terminal without starting the app, and the reader's host logs each time the file window is asked for ([Task 104](../task-specs/104-installed-check-without-clicks.md)). The build number stays 40. Nothing was notarized, installed or published by this change. The remote home is written `<remote home>` below.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| Run from the built bundle against a live host, the check passes and leaves the remote folder and the Mac as they were. A run against a host that does not answer exits 1 with one clear line. | `.build/RelayBar.app/Contents/MacOS/RelayBar --check-remote-files spark-422e.local <remote home>` printed seven passed steps through the helper and exited 0 (output below). Its entries, their kinds and the sizes of its files were the same before and after. A folder in that home changes its own time every few seconds whether the check runs or not, so times are not compared. On the Mac the temporary folder held the same number of entries afterwards and no `relaybar-check-` folder, and the set of `ssh` processes was the same. Against `relaybar-check.invalid` it printed one line and exited 1. In tests: `RemoteFilesCheckTests` passes on a host without Python 3 and compares the folder's bytes before and after. After a copy fails it still deletes its file. A host that does not resolve gives one line with no line break. On the live host through the helper, `testTheCheckPassesOnALiveHost` passes. | Passed. |
| With RelayBar running, a run changes nothing in its preferences file, its support folder or its windows. | The installed RelayBar 39 was running throughout. Before and after the live run, the same values: its process id, one LaunchServices entry for its bundle identifier (also polled every 0.1 s during the run), three windows (one on screen) owned by its process, the size, modification time and inode of its preferences file, and a digest of size, modification time and inode for every item in its support folder. Only metadata was read, never contents. | Passed. |
| The file-window line appears for each of the three ways of asking. | `ReaderHostTests.testEachWayOfAskingForTheFileWindowIsLogged`: the popover's Remote Files… logs `shown asked=popover`. Opening RelayBar again logs `shown asked=reopen`, with the reader open and with it closed. Open Quickly… logs `shown asked=menu`. No line holds a path or a host. In the app the lines go to the system log under RelayBar's identifier, category `file-window`. | Passed in tests; the installed app is open below. |
| The suites, parity and `git diff --check` pass, and the installed app is tested with the command. | See Commands. The installed app is open below. | Suites: see Commands. Installed app: open. |

## Output

The live host:

```
list      passed 0.37 s   answered through the helper
upload    passed 0.40 s   4128 bytes
find      passed 0.06 s   listed
fetch     passed 0.25 s   bytes match
download  passed 0.09 s   bytes match
delete    passed 0.05 s   deleted
gone      passed 0.06 s   no longer listed
passed: 7 steps
exit=0
```

A host that does not resolve:

```
list failed in 0.01 s: the host did not answer (The host could not be found. Check the host address and network connection, then retry.)
exit=1
```

With the flag and one argument it prints `usage: RelayBar --check-remote-files <ssh-host> <remote-folder>` and exits 64.

## Decisions the spec left open

- **The file it makes** is a Markdown document named `relaybar-check-<uuid>.md`. The first live run used a `.txt` file, which the reader's delete through the helper refuses, because it deletes only media and documents. That run's delete and its cleanup failed. The one file it had made was removed by hand, by its exact name. The SFTP-only path deletes any listed file, so the fake host in the tests had not shown this. The live test now covers the helper path, and a test checks that the name is one the reader's delete takes.
- **The entry point** is a small `@main` enum, `RelayBarMain`, that runs the check when the first argument is the flag and otherwise calls `RelayBarApp.main()`. The check runs on the main actor while the main run loop turns. A 300-second timer ends a run that never finishes, with exit 1; a run ended that way skips the cleanup.
- **The host** is added to an in-memory catalog through the session's own Add SSH Host, named by the host as given; RelayBar's saved hosts, recent locations and defaults are not read or written.
- **The menu's way of asking** is Open Quickly…, the one menu command that brings the file window forward. It reaches the host through `ReaderMenus.broughtForward`.
- **The line is logged when the window is asked for.** In tests the window itself is not shown.

## Commands

Run on this commit's tree with `READER_HELPER_PYTHON` set to a Python 3.12 with Pillow, `RELAYBAR_SNAPSHOT_DIR` and `READER_SNAPSHOT_DIR` set to scratch folders, `RELAYBAR_BUILT_APP` set to the bundle below, and `RELAYBAR_LIVE_TEST=1 RELAYBAR_REMOTE_FILES_LIVE_TEST=1 RELAYBAR_LIVE_SSH_HOST=spark-422e.local RELAYBAR_LIVE_REMOTE_PATH=<remote home>`.

| Command | Result |
|---|---|
| `./scripts/build-app.sh` | Built and signed `.build/RelayBar.app`, build 40, warnings as errors; strict deep signature check passed. |
| `./scripts/test.sh all` | Exit 0. Script tests 21 passed. Transport 47 passed. Shared packages 151 passed, 4 skipped. RelayBar 384 passed, 15 skipped (the eight loopback tests, run by the next command, five opt-in performance claims and two other opt-in tests). The live tests `testTheCheckPassesOnALiveHost` and `testEarlierNamesAreRenamedOnALiveHost` passed. Reader 365 passed, 1 skipped. Mobile 77 passed and 5 XCTest cases passed, then all eleven `WebViewCheck` checks passed. |
| `python3 scripts/verify-live-loopback.py` | Test exit 0; fixture removed, servers stopped, system SSH configuration unchanged. |
| The check against the live host and a host that does not resolve | As in Output above. |
| `./scripts/test.sh parity` | 0 rows to fix. |
| `git diff --check` | Clean. |

## Installed app
