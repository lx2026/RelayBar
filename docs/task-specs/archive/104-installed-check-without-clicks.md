# Task 104 — Testing the installed app without a click

Status: Complete; installed as RelayBar 2.0.0 (40) on 2026-12-06

## Outcome

The installed RelayBar can prove its remote file work against a host from a terminal, with no window and no click, and its log says when the file window was shown and what asked for it. `AGENTS.md` asks every install to test the reader's remote files in the installed app. Since the reader moved inside RelayBar, that has needed clicks, which an automated install cannot make.

## Delivery Boundary

Included: RelayBar's entry point, a headless check that uses the broker the reader uses, one log line in the reader's host, `AGENTS.md`, the build and release guide, the security boundaries and tests.

Excluded: driving the interface. Nothing a person sees changes, so the ledger gets no row; the mobile app is tested on a device and has no such check.

## Work

1. **The check.** `RelayBar.app/Contents/MacOS/RelayBar --check-remote-files <ssh-host> <remote-folder>` runs without starting the app: no status item, no window, no Dock icon, and no change to saved hosts, recent locations, preferences or the catalog. It works beside a running RelayBar. Through a `RemoteFileHost` session made the way the reader's is, over a host list kept in memory, it:
   - lists the folder;
   - uploads a small file it generates, under a name the listing does not hold;
   - lists again and finds it;
   - fetches it and compares the bytes;
   - downloads it through the unlimited path and compares the bytes;
   - deletes it, lists again and finds it gone.

   It prints one line per step with the outcome and the time taken, says whether the host answered through the helper or over SFTP alone, removes its local temporary files and exits 0 only when every step passed. After a failure it still tries to delete what it uploaded. It never touches a remote item it did not create. With any other arguments the app starts as it does today.

2. **The log line.** The reader's host logs each time it shows the file window, with what asked: the popover, opening the app again, or the menu. It logs no path and no host name.

3. **Records.** `AGENTS.md` Local install names the command as the installed test of remote files. The build and release guide describes it, and the security boundaries say what it can reach: only what the person's own `ssh` configuration already reaches, and only a file it made.

## Acceptance

- Run from the built bundle against a live host, the check passes and leaves the remote folder and the Mac as they were. A run against a host that does not answer exits 1 with one clear line.
- With RelayBar running, a run changes nothing in its preferences file, its support folder or its windows.
- The file-window line appears for each of the three ways of asking.
- The suites, parity and `git diff --check` pass, and the installed app is tested with the command.
