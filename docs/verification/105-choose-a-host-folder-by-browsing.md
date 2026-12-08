# Task 105 verification

Add Path… lists the folders of a host's home folder, narrows them as a name is typed, goes into and out of folders, and still opens a typed or pasted path ([Task 105](../task-specs/105-choose-a-host-folder-by-browsing.md)). The mobile app is unchanged; the ledger row says why.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| Add Path… for a reachable host shows the folders of its home folder without anything typed, and a folder two levels down can be opened with the pointer alone. | `StartPageTests.testAddPathSheetGoesTwoFoldersDownFromTheHomeFolder`: the field is filled with the home folder and a closing slash, the first folder in name order is entered with Tab, the next with ⌘↓, ⌘↑ goes back up, and ↩ opens the folder two levels down. Name order and the dot folder left out are checked in `testAddPathRule`. The snapshots `add-path` (light and dark) show the sheet with its list. Clicks and double clicks on the list's rows are not automated: the rows are SwiftUI views, which the off-screen test cannot press. | Keys met; pointer and installed app open |
| Typing narrows the list; ↩ opens the selected match; a pasted absolute path opens with one ↩. | `testAddPathRule` (the pure rules: folder and name parts, name order, dot names, Quick Open ranking, a whole name winning, "No folders" and "No matches", entering, the enclosing folder and `/`, what Open opens, when home fills the field, when the hint shows) and `testAddPathSheetOpensTheBestMatchForWhatIsTyped`; `testAddPathSheetOpensOnlyAnAbsolutePathOnTheChosenHost` opens a typed path with ↩. | Tests met; installed app open |
| A host that does not answer shows the failure with Retry, and the sheet stays usable. | `testAddPathSheetStaysUsableWhenTheHostDoesNotAnswer`: the failure's words show with Retry (snapshot `add-path-failed`), home is asked for once, and a typed path still opens. A press of Retry is not automated: it is a SwiftUI button, which the off-screen test cannot reach. | Tests met; Retry press open |
| A host without Python 3 behaves the same. | `home` runs one SFTP `pwd` on every host. `NoPythonHostTests.testTheHomeFolderComesOverSFTP` and `ReaderSessionTests.testTheHomeFolderComesOverSFTPOnAHostWithTheHelper` cover both kinds of host; the list is the reader's ordinary listing, already covered on both. The loopback run asks a real OpenSSH server without Python for its home folder and lists it. | Met |
| Unit tests cover the rule; broker tests cover `home` on both kinds of host; the reader's snapshot set has the sheet with a list; the opt-in live test asks a real host for its home folder and lists it. | As above, plus `SFTPListingParserTests.testTheHomeFolderIsReadFromPwd` (one `Remote working directory:` line naming a valid absolute path, nothing else accepted). `RemoteFilesCheckTests.testTheCheckPassesOnALiveHost` runs the check's `home` step against a live host and finds the home path in no line of its output. | Met |
| From `/Applications`, `--check-remote-files` passes with its `home` step on a live host. | From the built bundle, below. | Built bundle met; installed app open |
| `./scripts/test.sh parity` reports no row to fix. | 40 rows, 0 to fix; the new row is "Choosing a folder on a host". | Met |

## Output

The headless check from the built bundle against a live host:

```
home      passed 2.06 s   61 folders listed
list      passed 0.06 s   answered through the helper
upload    passed 0.48 s   4128 bytes
find      passed 0.06 s   listed
fetch     passed 0.20 s   bytes match
download  passed 0.08 s   bytes match
delete    passed 0.06 s   deleted
gone      passed 0.16 s   no longer listed
passed: 8 steps
exit=0
```

A host that does not resolve:

```
home failed in 0.02 s: the host did not answer (The host could not be found. Check the host address and network connection, then retry.)
exit=1
```

The `home` line prints a count and never the path; a search of both outputs for the host's home path finds nothing.

## Commands

Run on this commit's tree with `READER_HELPER_PYTHON` set to a Python 3.12 with Pillow, `RELAYBAR_SNAPSHOT_DIR` and `READER_SNAPSHOT_DIR` set to scratch folders, `RELAYBAR_BUILT_APP` set to the bundle below, and `RELAYBAR_LIVE_TEST=1 RELAYBAR_REMOTE_FILES_LIVE_TEST=1` with a live host and its home folder.

| Command | Result |
|---|---|
| `./scripts/build-app.sh` | Built and signed `.build/RelayBar.app`, build 41, warnings as errors; strict deep signature check passed. |
| `./scripts/test.sh all` | Exit 0. Script tests 21 passed. Transport 47 passed. Shared packages 151 run, 4 skipped. RelayBar 375 run, 15 skipped (the eight loopback tests, run by the next command, five opt-in performance claims, the disposable loopback transfer and the flexible tunnel test). Reader 358 run, 1 skipped (the local library probe). Mobile 5 XCTest and 77 Swift Testing tests passed. |
| `python3 scripts/verify-live-loopback.py` | Test exit 0, 8 tests passed; fixture removed, servers stopped, system SSH configuration unchanged. |
| The check against the live host and a host that does not resolve | As in Output above. |
| `./scripts/test.sh parity` | 40 rows, 0 to fix. |
| `xcodebuild … -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (Release) | Build succeeded. |
| `xcodebuild … -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` (Debug) | Build succeeded. |
| `git diff --check` | Clean. |

## Installed app

Open. To be done after review: notarize and install RelayBar 41, run `--check-remote-files` from `/Applications` and see its `home` line, then in Remote Files… choose Add Path… for a reachable host, go two folders down with the pointer and open it, type part of a name and open the match with ↩, paste a path and open it with ↩, and press Retry on a host that does not answer.
