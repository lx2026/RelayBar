# Task 101 verification

The task was delivered in two packages. Package A (commit `ac7e865`, with `ace45f0`) put the reader's settings on the one Settings page, replaced the request envelope between the reader and the broker with the typed `RemoteFileHost` interface, and removed dead code. Package B renamed the reader's package, modules and types (commit `eb56e0c`, with the correction to the catalog's deadline) and made the check and the records describe one app (this change). Nothing was notarized, installed or published by the packages. The build number is 39.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| The check passes, and a search of the repository outside the excluded records finds the earlier app's name only in the allowlist. | `ProductNameTests.testNoTrackedFileNamesTheEarlierApp` lists every tracked path with `git ls-files` and reads every tracked UTF-8 file (sources of the Mac and mobile apps, shared packages, scripts, project files, property lists, the website and documents), and finds nothing outside `ProductName.kept` and `ProductName.records`. Appending "Open in Frame" to `docs/system-specs/shared/composition.md` made it fail with that line; the file was then restored. `testTheCheckFindsTheNameAndOnlyTheName` covers the forms (`Frame`, `FrameKit`, `FRAME_…`, `frameFind`, `frame-document:`) and what is not the name (frame rate, `iframe`, `setFrameSize`, `frame-src`, the kept names, links to records, the changelog's released sections, the website's marked downloads). `testTheBuiltAppNamesNoEarlierApp` scanned `.build/RelayBar.app`, build 39, built from this tree, and passed. | Passed. |
| Settings shows one page; every setting either app had is on it once. | Package A: `SettingsWindowTests.testOnePageHoldsEveryReaderSettingOnceWithTheReaderClosedOrOpen` and `ReaderHostTests.testReaderSettingsChangeWhileTheReaderIsClosedAndOpen`. | Passed in tests; the installed app is recorded under Installed app. |
| Across Tasks 099 to 101 the production code is smaller than before Task 099; the totals by app and what was removed are recorded. | See Line counts. | Passed. |
| The suites, parity and `git diff --check` pass; the installed app is tested as `AGENTS.md` says. | See Commands. The installed app is recorded under Installed app. | Suites passed; installed and checked on 2026-12-06. |

## Deadlines

The typed interface keeps each call's wait as it was before it. Before it, a listing, names, search or comments call waited at most 75 seconds for each reply and 180 seconds in all; the broker answered status polls within half a second, so the 75-second limit never fired and the effective wait was 180 seconds. It is 180 seconds now. Document stats, fetch, preview, archive and restore, archived, delete and the host and history changes had 180 seconds and still have. The catalog, answered from RelayBar's own records, had no deadline and again has none; upload, download and Export Exact Copy… have none.

## Names

| Before | Now |
|---|---|
| `Apps/Frame`, package `Frame` | `Apps/Reader`, package `Reader` |
| module `FrameKit`, `Sources/FrameKit` | `ReaderKit` |
| module `Frame`, `Sources/Frame` | `ReaderViews` |
| test target `FrameKitTests` | `ReaderKitTests` |
| module `BridgeProtocol`, `FrameBridgeWire.swift` | `RemoteFileProtocol`, `RemoteFileWire.swift` |
| `FrameBridgeBroker` | `RemoteFileBroker` |
| `FrameBridgeEnvironment` (path and name rules) | `RemoteFileRules` |
| `BridgeSource`, `BridgeEntry`, `BridgeError` and the other `Bridge…` message types | `HostSource`, `HostEntry`, `HostError` … |
| `FrameBridgeTests`, `BridgePathValidationTests`, `CountingBridgeService`, `WaitingBridgeService`, `BridgeServiceFixture`, `DocumentBridgeFixture` | `RemoteFileBrokerTests`, `RemotePathValidationTests`, `CountingBrokerService`, `WaitingBrokerService`, `BrokerServiceFixture`, `DocumentBrokerFixture` |
| other `Frame…` types, files and tests; `frameFind`, `frameComments` and the other script names; `frame-find`, `--frame-page`, `frame-document:`, `frame-remote:` | `Reader…`; `readerFind`, `readerComments` …; `reader-find`, `--reader-page`, `reader-document:`, `reader-remote:` |
| `FRAME_SNAPSHOT_DIR`, `FRAME_HELPER_PYTHON`, `FRAME_OPEN_PROBE_ROOT`, `FRAME_QUIT_PROCESS_PROBE`, `FRAME_BRIDGE_SFTP_PROOF_DIR` | `READER_SNAPSHOT_DIR`, `READER_HELPER_PYTHON`, `READER_OPEN_PROBE_ROOT`, `READER_QUIT_PROCESS_PROBE`, `READER_SFTP_PROOF_DIR` |
| `./scripts/test.sh frame`, `make test-frame` | `./scripts/test.sh reader`, `make test-reader` |
| `frame-viewer.md` | `reader.md` |

Collisions, where `Frame…` became a name already in use:

- `RelayServices.FrameHost`, the broker's service key, would have been `ReaderHost`, the name of `ReaderHostTests`' subject; it is `RelayServices.Broker`.
- The comment field's identifier `FrameCommentEditor` would have been the mobile app's `ReaderCommentEditor` view; it is `ReaderCommentField`.
- Temporary names in tests (`FrameReader-`, `FrameStartPage.`, `FrameComments-`) would have matched `ReaderLayout`, `ReaderStartPage` and the mobile `ReaderComments`; they are `ReaderLayout-`, `StartPageTests.` and `ReaderCommentsFile-`.
- `Bridge…` message types as `Remote…` would have met `RemoteArchive`, `RemoteComments`, `RemoteLocation`, `RemoteFileEntry` and `RemoteFileError`; they are `Host…`, which no existing name uses.

Nothing the mobile app shares was renamed except the in-page script and highlight names (`readerFind`, `readerComments`, `reader-find`, `reader-comment`), which both apps define in `DocumentReview` and rename together. Unchanged: feature identifiers, preference files and keys, defaults keys, the log subsystem and categories, the earlier app's bundle identifier and app group, and what is on hosts and disks (`.frame/comments/`, the `frame-comments` format and its about text, `Archive/.frame-archive` and its marker, `.frame-asset.json`, `.frame-remote` and its marker).

## Ledger

`ux-parity.md` compares RelayBar and the mobile app: each table's columns are Behaviour, RelayBar, Mobile, Where decided, Status and Direction, and the reader's column is folded into RelayBar's row by row. `scripts/parity.py` reads the columns by name and fails on a row of another shape; `scripts/tests/test_parity.py` checks the ledger, a row to fix, a third app column and a short row. 38 rows, 0 to fix.

## Line counts

Swift lines in tracked files.

| Tree | Before Task 099 (`5193d0c`) | Now | Change |
|---|---|---|---|
| RelayBar sources | 18,748 | 13,066 | −5,682 |
| Reader sources | 17,695 | 18,424 | +729 |
| AppComposition sources | 9,933 | 9,630 | −303 |
| **Production** | **46,376** | **41,120** | **−5,256** |
| RelayBar tests | 17,614 | 12,850 | −4,764 |
| Reader tests | 11,168 | 11,832 | +664 |
| AppComposition tests | 3,484 | 3,930 | +446 |
| **Tests** | **32,266** | **28,612** | **−3,654** |

Removed across the three tasks:

- Task 099: the separate app's entry point, bundle, icon script, verification library, settings window and window-reopen handling; the local socket bridge's framing, peer checks, protocol versions, capability list and its lifecycle tests.
- Task 100: the Remote Files window (its view, model and controller), RelayBar's own Markdown, HTML and video previews and their plugins, and their tests.
- Task 101: the request envelope, operation names, job ids and status polls between the reader and the broker; the reader's General and Viewer settings panes; the reader's own list of recent remote folders; and code that only those served.

The reader grew by what it took over from the Remote Files window in Task 100 (upload, download, delete with Undo, hosts, JSON and hosts without Python 3).

## Commands

Run on 2026-12-06 on this tree, off screen.

| Command | Result |
|---|---|
| `./scripts/test.sh all` | Python 21 tests OK (17 before, plus 4 parity tests). RelayTransport 58 (2 skipped). AppComposition 85 (2 skipped) and 8, Swift Testing 47. RelayBar 371 (32 skipped). Reader 352 (10 skipped). Mobile 5 and Swift Testing 76; WebViewCheck passed. No failures. |
| `./scripts/build-app.sh` | `.build/RelayBar.app`, build 39, Developer ID signed; strict verification of every nested boundary passed. |
| `RELAYBAR_BUILT_APP=.build/RelayBar.app RELAYBAR_SNAPSHOT_DIR=… swift test --package-path Apps/RelayBar` | 371 tests, 21 skipped, 0 failures; 69 snapshots; the built-app scan passed. |
| `READER_SNAPSHOT_DIR=… swift test --package-path Apps/Reader` | 352 tests, 1 skipped, 0 failures; 80 snapshots. |
| `python3 scripts/verify-live-loopback.py` | 8 live tests, 0 failures; fixture removed, servers stopped, SSH configuration unchanged. |
| `./scripts/test.sh parity` | 2 definitions, 36/36 fixture cases, 38 rows, 0 rows to fix. |
| `git diff --check` | Clean. |

Commit `eb56e0c` (the rename and the catalog's deadline) passed `./scripts/test.sh all` on its own, before this change: the same Swift suites with no failures and 17 Python tests.

Two small changes followed, and the whole tree was run again after them on 2026-12-06, off screen, with every switch and the live host:

- A new comments file now describes itself with "Review comments made in RelayBar…", for the Mac and the mobile app alike (one definition in `DocumentReview`). A file that already has an `about` paragraph keeps it as written. The text left the allowlist of the names check.
- The website's Remote Files picture shows the page that Remote Files… opens, in place of the removed window.

| Command | Result |
|---|---|
| `./scripts/build-app.sh` | Build 39, universal, no warnings. |
| `./scripts/test.sh all` with `READER_HELPER_PYTHON`, `RELAYBAR_SNAPSHOT_DIR`, `READER_SNAPSHOT_DIR`, `RELAYBAR_BUILT_APP` and the live-host switches | No failures. RelayBar 371 (15 skipped: benchmarks, two opt-in probes and the loopback suite its own script runs), reader 352 (1 skipped, a local-library probe), Swift Testing 47 and 76. The three live-host tests passed against a real host. All three names checks passed, the built bundle among them. 69 and 80 snapshots. |
| `python3 scripts/verify-live-loopback.py` | Passed on the commit before the comments wording change; not run again after it. |
| `./scripts/test.sh parity` | 0 rows to fix. |
| `git diff --check` | Clean. |

## Installed app

RelayBar 2.0.0 (39) was notarized, installed and launched on 2026-12-06; the whole installation is recorded in [Task 099's record](099-reader-inside-relaybar.md#installed-app).

For this task: `ProductNameTests` passed against `/Applications/RelayBar.app`, the signature, stapled ticket and Gatekeeper checks passed on the installed copy, and the app-group entitlement is still present for the carry-over. The Settings page and the Plugins window were not opened in the installed app; their tests and snapshots are above, and how they look is the owner's to see.
