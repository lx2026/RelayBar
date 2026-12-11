# Task 115 verification — The reader and the broker agree by type, not by wording

Branch `fix/typed-seam-reasons`, made from `f985495`, 2026-12-08. Everything below ran off screen on the owner's Mac: no visible or key window, no app activation, no Dock icon, no pointer or key events. The only SSH server used was the disposable loopback `sshd` that `scripts/verify-live-loopback.py` starts on 127.0.0.1. Nothing was installed, notarized or published, no version or build number changed, and the installed app was not started; the interface check was not run. The acceptance lines that need the installed app are open (last section).

The spec's Evidence came from reading the code, with nothing run. Before each change a test was written and run against the code as it was; each section says what it showed and where the reading was wrong.

## Commits

| Commit | Work item |
| --- | --- |
| `de73051` | 1. Typed reasons: the delete after a stale listing (with `HostError.Reason` itself) |
| `7584024` | 1. A fetch or a preview after a stale listing |
| `3be03f6` | 1. An archive after a stale listing |
| `67c6ad2` | 1. An upload or a download after a stale listing |
| `eed1e5c` | 1. Retry after an upload conflict |
| `40663ef` | 2. The ninth host |
| `2d7efa2` | 3. One definition of an SSH master's options and control folder |
| `9454c1d` | 4. Small removals |
| the commit that adds this record | 5. Records |

## 1. Typed reasons

**The reading held.** The reader decided five things by comparing a message with its own copy of the broker's sentence: `RelayRemoteClient.listed` (fetch and preview, "Refresh this remote folder before downloading."), `mutate` (archive, same sentence), `delete` ("Refresh this remote folder before deleting."), `RemoteTransfers.transfer` (upload and download, each with its own sentence) and `LibraryStore+Transfers` (Retry after "A remote item with this name already exists."). Each failed closed. Two details the reading missed: the upload conflict did not reach the reader as a `HostError` at all but as RelayBar's `RemoteFileError.uploadConflict`, read by its text; and the broker's upload sentence was a literal in `Session.upload`, not one of the private statics.

**Change.** `HostError` carries `reason: HostError.Reason?` (`staleDelete`, `staleDownload`, `staleUpload`, `uploadConflict`, `busy`) beside `message`. The broker sets it at every place it throws those sentences (nine `staleDownload` sites, two `staleDelete`, one `staleUpload`, two `busy`), and turns the service's upload conflict into a `HostError` with the same sentence and `uploadConflict`. The reader's five compares read the reason; its own copies of the sentences are gone. The transfer strip's Retry is handed the reason of the failure it shows (`transferRetry` is set when the transfer fails). No sentence changed.

**Tests.** `TypedRefusalTests` (10, reader) words each refusal differently from the broker and expects the same retry, and gives RelayBar's own words without the reason and expects no retry. Run before each compare was changed, every one of them failed (the delete test crashed on the missing second send); each passed after its commit. `RemoteTransferTests.testRetryAfterAnUploadConflictAsksBeforeReplacingWhateverTheWords` and `...WithoutTheConflictReasonNeverReplaces` failed before `eed1e5c` (the first did not ask, the second asked) and pass after. On the broker side `RemoteFileBrokerTests`, `BrokerPathBytesTests` (helper and SFTP paths) and `ReaderTransferTests` now also assert the reason of each refusal. `testADeleteAfterAStaleListingIsResentOnlyWhenEveryEntryAndCompanionIsUnchanged` changes an entry, a companion, adds a companion, and removes the entry before the relisting; each refuses with "The remote asset changed. Refresh before deleting." and sends nothing more. The fixtures that stood in for the broker (`RemoteBatchDeleteTests`, `RemoteTests`) now give the reason, as the broker does.

**Open.** `busy` has no reader that decides by it; it is set for completeness and asserted by the item 2 test.

## 2. The ninth host

**The reading held.** With eight services held and no work running, `service(_:)` retired them and still threw busy; and because retirement then set `serviceRetirement`, the next call was refused too until the shutdown finished, so "works on the second try" held only once the retirement was done.

**Change.** `service(_:)` is `async`. When eight are held, nothing runs and no retirement is under way, it retires them, waits until their services (and SSH masters) have shut down, and serves the call; if RelayBar stopped meanwhile the call gets "RelayBar is closing.", and if another call made this host's service meanwhile it uses that one. While work runs a ninth host still answers busy. No more than eight masters are ever held; while the eight shut down, calls for other hosts are refused as busy, as before. Shutting a service down is bounded: SIGTERM, then SIGKILL after the force-stop delay.

**Tests.** `ReaderHostLifecycleTests.testANinthHostListsOnTheFirstCallWhenIdleAndAnswersBusyWhileWorkRuns`: ten saved hosts, eight listed; while a listing on the first is held the ninth answers "Remote viewer is busy. Retry shortly." with `.busy`, makes no service and retires nothing; once idle the ninth lists on its first call, and the ledger shows all eight closed before the ninth was made; a tenth then joins. It failed before `40663ef` (busy on the idle first call, no reason) and passed six runs in a row after.

**The mobile app** has no such limit: it opens one `SSHSession` per host workspace (`TransportConnection`), with no count of hosts and no busy refusal. `WebRoutePool`'s `busy` is a lock that serialises its own work, not a limit. Nothing to fix there and no parity row: a person opening a ninth host sees it open in both apps.

## 3. One definition of an SSH master

**The reading held, with two corrections.** The 11 identical lines were the `-N -T -M -S` head and the seven `-o` options; the file session also passes `-a -x`, and the tunnel its `StreamLocalBindMask`, `StreamLocalBindUnlink=no` and, with a remote SOCKS rule, `PermitRemoteOpen`. The pointers were about five lines off (`RemoteFileSSHSession` 260 to 289 and 487 to 522; `TunnelProfileRuntime` 248 to 271 and 819 to 841). The tunnel made its folder by name (`RelayBar-SSH-` and twelve hex digits), removed any existing path of that name, then created it with mode 0700 by `FileManager`; the file session used `mkdtemp`. A removal could happen only on a collision of the random name, so no test can show it on the old code; the test below shows the new folder's origin and mode instead.

**Change.** `SSHMaster` (RelayBar target) holds the master's head and shared options (`arguments`), the control folder (`makeControlFolder`: `mkdtemp` in the temporary folder, `RelayBar-SSH.XXXXXXXX`, socket `s`, the path budget) and its removal (`removeControlFolder`, by prefix). Both callers build their arguments through it, each adding its own options in the same place as before, so each launches with the same argument list. The tunnel's folder is now made by `mkdtemp` and never removes an existing path. Each side keeps its own timeouts (startup polling, control-operation timeout, force-stop delay) and its own error sentences: a path too long is still "The private SSH control path is too long for macOS."; a folder that cannot be made is worded as `FileManager` worded it (checked with a read-only folder: the same "You don’t have permission to save the file “…” in the folder “…”." from both); the file session still says "RelayBar could not create a private SSH session."

**Tests.** `TunnelStoreIntegrationTests.testMasterKeepsItsOptionsAndItsControlFolderIsFreshAndPrivate` compares the tunnel master's whole argument list with the list the old code built, and checks the folder is `RelayBar-SSH.*`, a directory, mode 0700, owned by the user, and gone after Stop (passed three runs in a row). `RemoteFilesTests` keeps its checks of the file master's arguments and folder. Loopback, against a real OpenSSH server on 127.0.0.1 (`python3 scripts/verify-live-loopback.py`): all 12 `LiveLoopbackTests` passed, none skipped, exit 0, fixture removed, servers stopped. Among them `testInstallsRulesCarriesTrafficAndRestartsAgainstRealSSH` reaches running, installs a local and an allocated remote forward, carries HTTP through the forward, stops and restarts, and now also checks that every control folder it made is mode 0700 and owned by the user; the eleven remote-file tests reach the host through `RemoteFileSSHSession` (listing, fetch, delete, archive, upload cancelled at shutdown, search and comments).

## 4. Small removals

**Change.**
- `HostAssetInput` moved from `RemoteFileProtocol` into the RelayBar target (`ReaderRemoteHelper.swift`), internal; only RelayBar builds or reads it.
- The reader's session key (`ReaderServices.RelaySession`) now has the type `RemoteSessionServing`, the composition of `RemoteAssetServing`, `RemoteTransferServing` and `RemoteHostServing`. The transfers and hosts features take it, so their two `as?` casts are gone; the sentences those guards gave remain for a feature whose context has gone. `RemoteTransferServing` and `RemoteHostServing` stay as protocols, since the test fixtures supply each on its own; the shell's facade (`ComposedRemoteAccess`) keeps `RemoteAssetServing` and gained nothing.
- Two re-checks of values RelayBar builds itself were removed: the source returned by Add SSH Host (its id is a SHA-256 digest; `RemoteServerCatalog.add` guarantees a name of 1 to 1,024 bytes), and the path a fetched original was moved to (the broker moves it to the reader's folder under the name the reader gave). The fetched file's size, which is the host's, is still checked.

**Where the reading was wrong.** It counted about ten lines of such re-checks. Two of the candidates are not broker-built in the sense that matters: the catalog's names come from the owner's `~/.ssh/config`, forwarding profiles and stored history, which the broker does not constrain to the reader's rules, so the catalog check (four lines) stays; removing it would change what a person sees for an odd name. Every check of data from a host stays: the listing, document statistics, the archive, search, the names index, the home folder, `resolvedFolder` and each delete outcome. Nothing in the listing handles, the renewal of a stale listing or the companion grouping changed.

## 5. Records

`reader.md` (session failures and typed reasons, the eight-host bound, the shared master options and folder), `process-lifecycle.md` (the tunnel master's launch and folder, the ninth host), `tunnel-management.md` (a profile's master shares the reader's definition) and `security-boundaries.md` (both kinds of control folder are made by `mkdtemp`, no existing path removed). The tunnel master's launch is described in `process-lifecycle.md`, not `ssh-transport.md`; `ssh-transport.md` describes RelayTransport, the mobile app's SSH client, which this task does not touch, so it is unchanged.

## Checks

| Check | Result |
| --- | --- |
| `./scripts/test.sh all` (warnings are errors) | First run: one failure, `TunnelStoreIntegrationTests.testStartAllKeepsIndependentOutcomesWhenOneMemberFailsItsRules` (its 4-second wait for two fake masters ran out during the parallel run while another build was loading the Mac). It then passed 10 runs alone and 3 runs of its class, and the second full run exited 0. Not root-caused beyond that: it starts two fake-ssh masters, each of which runs Python for its log, under a fixed 4-second wait. |
| Counts in the passing run | Script tests 21; RelayTransport 48; AppComposition 59 + 14 + 101 (4 skipped); RelayBar 422 (38 skipped) and ReaderKit 434 (14 skipped); mobile 6 + 91, WebViewCheck 11 PASS |
| `./scripts/test.sh parity` | 48 rows, 0 to fix |
| `git diff --check` | clean |
| Loopback OpenSSH (`scripts/verify-live-loopback.py`) | 12 of 12 passed, exit 0 |
| Mobile app for the iOS SDK | Not built: the only shared file changed is `RemoteFileProtocol/RemoteFileWire.swift`, which is macOS-only and which the mobile package does not link |
| Production lines | +199, −195 (the spec expected 60 to 120 fewer: the two master callers lost 87 lines and `SSHMaster` added 63, and the typed reasons, the ninth host's wait, the tunnel's error wording and the moved type with its comments added about as much as items 1 and 4 removed) |

## Review after the build

A second reading of the nine commits, with nothing run, looked for an action reaching another file, a retry newly sent or newly stopped, and a tunnel started differently. It found none: every thrown stale or conflict sentence carries its reason and no other sentence does; nothing between the broker and the reader rebuilds a `HostError`; the two removed re-checks compared values that no host can influence; both argument lists are in the old order; nothing depends on the tunnel's old folder or socket name. It also noted that a host's helper can no longer cause a relisting and a resent delete by printing the stale sentence, which the text compare allowed.

Two things it did find, both fixed after it:

- The limit of four calls at once was checked before the wait for the retired services and not after, so a fifth could start in a narrow window. `service(_:)` now makes the check again after the wait.
- `reader.md` still described the ninth host as refused when idle.

Left as they are: the wait for the retired services cannot be cancelled (they are forced out after two seconds); and when the tunnel cannot make its control folder, its message names the folder's pattern, `RelayBar-SSH.XXXXXXXX`, where it used to name the folder.

## Open

- The installed RelayBar: `--check-remote-files` against a live host, and the interface check. Not run here.
- The two stale sentences a person reads are unchanged, so nothing on screen shows this task; whether Retry, Refresh and the replace question behave as before in the running app is proven by the tests above, not by a person's click.
