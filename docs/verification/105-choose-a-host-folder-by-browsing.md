# Task 105 verification

Add Path… lists the folders of a host's home folder, narrows them as a name is typed, goes into and out of folders, and still opens a typed or pasted path ([Task 105](../task-specs/105-choose-a-host-folder-by-browsing.md)). The mobile app is unchanged; the ledger row says why.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| Add Path… for a reachable host shows the folders of its home folder without anything typed, and a folder two levels down can be opened with the pointer alone. | `StartPageTests.testAddPathSheetGoesTwoFoldersDownFromTheHomeFolder`: the field is filled with the home folder and a closing slash, the first folder in name order is entered with Tab, the next with ⌘↓, ⌘↑ goes back up, and ↩ opens the folder two levels down. Name order and the dot folder left out are checked in `testAddPathRule`. The snapshots `add-path` (light and dark) show the sheet with its list. Clicks and double clicks on the list's rows are not automated: the rows are SwiftUI views, which the off-screen test cannot press. | Keys met; pointer use in the installed app open |
| Typing narrows the list; ↩ opens the selected match; a pasted absolute path opens with one ↩. | `testAddPathRule` (the pure rules: folder and name parts, name order, dot names, Quick Open ranking, a whole name winning, "No folders" and "No matches", entering, the enclosing folder and `/`, what Open opens, when home fills the field, when the hint shows) and `testAddPathSheetOpensTheBestMatchForWhatIsTyped`; `testAddPathSheetOpensOnlyAnAbsolutePathOnTheChosenHost` opens a typed path with ↩. | Tests met; typing and pasting in the installed app open |
| A host that does not answer shows the failure with Retry, and the sheet stays usable. | `testAddPathSheetStaysUsableWhenTheHostDoesNotAnswer`: the failure's words show with Retry (snapshot `add-path-failed`), home is asked for once, and a typed path still opens. A press of Retry is not automated: it is a SwiftUI button, which the off-screen test cannot reach. | Tests met; Retry press open |
| A host without Python 3 behaves the same. | `home` runs one SFTP `pwd` on every host. `NoPythonHostTests.testTheHomeFolderComesOverSFTP` and `ReaderSessionTests.testTheHomeFolderComesOverSFTPOnAHostWithTheHelper` cover both kinds of host; the list is the reader's ordinary listing, already covered on both. The loopback run asks a real OpenSSH server without Python for its home folder and lists it. | Met |
| Unit tests cover the rule; broker tests cover `home` on both kinds of host; the reader's snapshot set has the sheet with a list; the opt-in live test asks a real host for its home folder and lists it. | As above, plus `SFTPListingParserTests.testTheHomeFolderIsReadFromPwd` (one `Remote working directory:` line naming a valid absolute path, nothing else accepted). `RemoteFilesCheckTests.testTheCheckPassesOnALiveHost` runs the check's `home` step against a live host and finds the home path in no line of its output. | Met |
| From `/Applications`, `--check-remote-files` passes with its `home` step on a live host. | From the built bundle, below, and from `/Applications` under Installed app. | Met |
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

On 2026-12-07 at 23:12 RelayBar 2.0.0 (41) replaced build 40 in `/Applications`. It holds Tasks 105 and 106 and the removal of the Markdown renderer's unused indexed links.

**Notarization and swap.** Submission `0c49768d-d5a3-4f39-aef8-552194ddf570` was accepted. The stapled ZIP's SHA-256 is `43affcbcf8260ed67eea5d4994d278b33ac7d6ff3b72b575306d1adb12632166`. The built bundle and the installed copy passed the strict deep signature check, the stapled-ticket check and Gatekeeper (`Notarized Developer ID`); the installed app is universal and is signed with no entitlements. Build 40 was copied to `.build/app-backups/2026-12-07-RelayBar-build-40/` and its copy verified. RelayBar was not running when the install began, so nothing was asked to quit; build 41 was started with `open -g` and stayed a menu bar app with no window.

**The check, from the installed copy,** with RelayBar running:

```text
$ /Applications/RelayBar.app/Contents/MacOS/RelayBar --check-remote-files <live host> <remote home>
home      passed 0.52 s   61 folders listed
list      passed 0.26 s   answered through the helper
upload    passed 0.42 s   4128 bytes
find      passed 0.14 s   listed
fetch     passed 0.16 s   bytes match
download  passed 0.07 s   bytes match
delete    passed 0.05 s   deleted
gone      passed 0.05 s   no longer listed
passed: 8 steps
exit 0

$ /Applications/RelayBar.app/Contents/MacOS/RelayBar --check-remote-files no-such-host.invalid /tmp
home failed in 0.01 s: the host did not answer (The host could not be found. Check the host address and network connection, then retry.)
exit 1
```

The `home` line gives a count and not the path. The running RelayBar kept its process and showed no window through both runs.

**Left for the owner, in Remote Files… → Add Path…:** go two folders down with the pointer and open the folder; type part of a name and open the match with ↩; paste a path and open it with ↩; press Retry on a host that does not answer. The sheet's rows and its Retry button are SwiftUI views that no off-screen test can press, and nothing was clicked in the installed app on the owner's screen.

**One limit of the list.** It shows what the reader's own listing calls folders, which leaves out symbolic links. A typed path whose last name is such a link opens as typed while no listed folder matches that name; when one does, the match is selected and ↩ opens it. A path that ends with a slash always opens as typed.
