# Task 101: After the merge

Status: Proposed
Depends on: Task 100

## Outcome

Nothing in the app, the repository or its records still describes two apps.

## Delivery Boundary

Included: Settings organisation, leftovers of the bridge, internal names and directories, repository documents, the website source, CI and release tooling, the ledger's shape and `AGENTS.md`.

Excluded: publishing the website or a release.

## Other apps

- **Mobile.** No behaviour change. The ledger and `AGENTS.md` name two apps, RelayBar and the mobile app.

## Work

1. **Settings.** One arrangement of the combined Settings window, with no pane that repeats another.
2. **Bridge leftovers.** Reduce the request and response layer between the reader and the remote file service to what an in-process call needs; the app-group entitlement stays for as long as the carry-over of Task 099 reads the old group container, and is removed only together with that carry-over.
3. **Dead code.** Whatever in either code base served only the second app or the removed window and is still present after Tasks 099 and 100 is removed: unused services, feature nodes, preference fields, defaults keys, resources, fixtures and tests. Two implementations of one thing become one.
4. **Names inside the code.** Rename modules, targets and directories that still say Frame where that is mechanical and safe; keep the on-disk names Task 099 keeps.
5. **Records.** README, system specs, `ux-parity.md` (the Frame column folds into RelayBar's), `AGENTS.md`, the website source, CI, the Makefile and the release scripts describe one app.

## Acceptance

- A search of the repository outside archived specs, verification records and the changelog's history finds "Frame" only in the kept on-disk names.
- Across Tasks 099 to 101 the repository's production code is smaller than before Task 099; the verification record gives the totals by app and names what was removed.
- The suites, parity and `git diff --check` pass; the installed app is tested as `AGENTS.md` says.
