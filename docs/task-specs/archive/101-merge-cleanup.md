# Task 101: After the merge

Status: Complete; installed as RelayBar 2.0.0 (39) on 2026-12-06
Depends on: Task 100

## Outcome

Nothing in the app, the repository or its records still describes two apps.

## Delivery Boundary

Included: Settings organisation, leftovers of the bridge, internal names and directories, repository documents, the website source, CI and release tooling, the ledger's shape and `AGENTS.md`.

Excluded: publishing the website or a release; archived task specs, verification records and the changelog's history, which stay as written.

## Other apps

- **Mobile.** No behaviour change. The ledger and `AGENTS.md` name two apps, RelayBar and the mobile app. The names check covers the mobile app's strings.

## Work

1. **Settings.** One page with no switch. Show remote folders and the reader's Previews (each format with its size limit) take the place RelayBar's own Previews section had, drawn in the Settings window's style. The General and Viewer panes and their labels go.
2. **Bridge leftovers.** Reduce the request and response layer between the reader and the remote file service to what an in-process call needs. The app-group entitlement stays for as long as the carry-over of Task 099 reads the old group container, and is removed only together with that carry-over.
3. **Dead code.** Whatever in either code base served only the second app or the removed window and is still present after Tasks 099 and 100 is removed: unused services, feature nodes, preference fields, defaults keys, resources, fixtures and tests. Two implementations of one thing become one.
4. **Names inside the code.** No module, target, directory, file, type, function or comment names an app or component Frame. `Apps/Frame` becomes `Apps/Reader`; the modules `FrameKit` and `Frame` become `ReaderKit` and `ReaderViews`; a `Frame…` identifier becomes `Reader…`, and where that collides with an existing name the clearer of the two is kept and the other renamed. Feature identifiers, preference files and their keys do not change. Kept as they are, because they are on a person's disks or name what the carry-over reads: `.frame/comments/`, `Archive/.frame-archive` and its marker text, the earlier app's bundle identifier and app group. System API names and the ordinary word (a frame rate, a view's frame) are not product names.
5. **Records.** README, system specs, `ux-parity.md` (the Frame column folds into RelayBar's), `AGENTS.md` (the reader's own instructions fold into the root file), the website source, CI, the Makefile and the release scripts describe one app that needs macOS 14.
6. **The check.** `ProductNameTests` grows into the standing check for item 4 and for every visible string in the Mac and mobile apps, with the allowlist of item 4 written in one place.

## Acceptance

- The check of item 6 passes, and a search of the repository outside the excluded records finds "Frame" only in the allowlist.
- Settings shows one page; every setting either app had is on it once.
- Across Tasks 099 to 101 the repository's production code is smaller than before Task 099; the verification record gives the totals by app and names what was removed.
- The suites, parity and `git diff --check` pass; the installed app is tested as `AGENTS.md` says.
