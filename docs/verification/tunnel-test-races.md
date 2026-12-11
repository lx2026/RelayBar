# Tunnel test races — a child's last output lost to its own exit

Branch `fix/tunnel-test-races`, started at `abe61f1`, 2026-12-08. Everything ran off screen with the fake `ssh` fixture (`Apps/RelayBar/Tests/Fixtures/fake-ssh.sh`) only: no SSH connection to any host, no window, no installed app touched. Nothing was installed, notarized or published and no build number changed.

## What was observed

Looping `swift test --package-path Apps/RelayBar -Xswiftc -warnings-as-errors --skip-build --parallel --filter 'RelayBarTests\.TunnelStoreIntegrationTests'` failed now and then, more often under load:

1. `testStartAllKeepsIndependentOutcomesWhenOneMemberFailsItsRules`: the failed member's message was "SSH could not install a forwarding rule (status 23). Automatic retries are disabled.", without the fixture's "fake forwarding failure …" text from standard error.
2. `testAutomaticPortsClearOnStopAndChangeAfterRestart`: the automatic port was 47001 where 47000 was expected, then 47002 where 47001 was expected.

The baseline loop below also caught the same two failures in four other tests: `testRuleFailureRollsBackProfileAndStopsAfterConfiguredRetries` (message without the reason), `testInstallsMixedRulesSeparatelyAndMapsAutomaticPorts` (eight `ssh` invocations where five were expected, ports empty after four seconds), and `testMasterKeepsItsOptionsAndItsControlFolderIsFreshAndPrivate` (the first master's control folder no longer existed, because that first launch had failed and the profile was running on its retry).

## Mechanism: one fault in the app, behind both failures

Each `ssh` child RelayBar starts (the master, and one `ssh -O forward` helper per rule) writes into a pipe. The old code read each pipe in its readability handler, on a background thread, and posted the chunk to the main queue to be stored. The child's exit was reported separately: its termination handler, on another background thread, posted the finish to the main queue. Nothing ordered the two posts. When the finish ran first, it removed the operation, read the pipe to end of file (finding it already emptied by the handler) and completed with no output; the chunk's post then found no operation and was dropped. The comment on the handler claimed FIFO order with the termination dispatch, but the two posts come from different threads, so FIFO on the main queue says nothing about which is enqueued first.

- Lost standard error from a helper: the rule's failure is composed without SSH's reason, giving "SSH could not install a forwarding rule (status N)." — failure 1.
- Lost standard output from a helper that installs a remote port-`0` rule: the allocated port is missing, so startup fails with "OpenSSH did not report the allocated remote port …", the master is stopped and the profile retries. The retry's helper takes the next port from the fixture's counter. The test, waiting for Running, saw the retry's port — failure 2. The fixture counted correctly: there really were two masters and two forward requests.
- Lost standard error from the master: the same race in `appendMasterError`; when the master exits, its last lines (an authentication or connection failure) can be lost and the message falls back to "SSH exited with status 255.". No test caught this one in the loops; the forcing test below shows it.

### Evidence: traced natural failures

A temporary trace (not committed) was added to the unchanged runtime: each line is a monotonic time in microseconds, the thread, and the event. These are from looped runs under load that failed as observed.

Failure 1 (`testStartAllKeeps…`, fail spec `43271:127.0.0.1:80`):

```
…405650 bg   exit callback status 23, posting finish
…405562 bg   handler took 47 bytes of stderr: fake forwarding failure for 43271:127.0.0.1:80, posting append
…405919 main finish status 23: stdout "" stderr ""
…406080 main append 47 bytes: DROPPED, operation already finished
```

Failure 2 (`testAutomaticPortsClear…`):

```
…360410 main start ssh -O forward -R localhost:0:localhost:3000
…395285 bg   exit callback status 0, posting finish
…395084 bg   handler took 6 bytes of stdout: 47000, posting append
…396032 main finish status 0: stdout "" stderr ""
…396358 main append 6 bytes: DROPPED, operation already finished
…403577 main master exit status 0 startupFailure Optional("OpenSSH did not report the allocated remote port for Remote.")
```

In both, the handler had the chunk before the finish ran, yet the finish found nothing. In three failing traced runs, seven lost reasons were recorded, all of this shape; two more drops were the "Terminated: 15" line of a timed-out helper (harmless, the timeout message was already stored). A fourth traced run caught the port.

### Evidence: the ordering forced

`ChildOutputOrderingTests` (three tests) passes a test-only hook, `ChildOutput.TakeHook`, that runs on the handler's thread after a chunk is taken off the pipe and before it is stored. The hook holds the chunk until the child has exited and been reaped (polled with `kill(pid, 0)`, bounded at four seconds), then waits a bound of 200 ms for the exit report to reach the main queue. Every wait is a bound on a polled condition, so a broken runtime fails rather than hangs. With the same hook placed at the same point in the old runtime (between taking the chunk and posting it), the three tests fail on every run (three of three), with exactly the messages seen in the loops:

```
testForwardFailureKeepsSSHReason…  : SSH could not install a forwarding rule (status 23). Automatic retries are disabled.
testAutomaticPortIsKept…           : failed("OpenSSH did not report the allocated remote port for Remote. Automatic retry stopped after 1 attempt.")
                                     ports nil, not 47000; 2 masters, not 1
testMasterFailureKeepsSSHReason…   : SSH exited with status 255. Automatic retries are disabled.
```

With the fix they pass on every run.

## Old or new

The race dates from the first commit of the tunnel runtime in this repository (`cf3ae57`); the posting handler and its comment are unchanged since. Task 115's `2d7efa2` moved the master's arguments and control folder into `SSHMaster.swift` and did not touch the pipes, the handlers or the termination path.

Two measurements of the same loop:

**One after another**, 60 runs at each commit with a second copy of the loop beside it for load. The two commits were measured about an hour apart, so the Mac's other load differed:

| Commit | Measured loop | Load loop |
| --- | --- | --- |
| `40663ef` (`2d7efa2~1`) | 1 of 60 | 1 of 60 |
| `abe61f1` (start) | 11 of 60 | 6 of 60 |

That difference looked like Task 115, so the three commits were measured again **interleaved**: one run of each in turn, 60 rounds, with a load loop running the start commit throughout, so every commit saw the same load:

| Commit | Failures |
| --- | --- |
| `40663ef` (before Task 115) | 4 of 60 — three lost reasons, one port off by one |
| `2d7efa2` (Task 115 item 3) | 5 of 60 — lost reasons, ports off by one, the first master's folder gone |
| `abe61f1` (start) | 0 of 60 (its load loop failed 16 times meanwhile) |

Both failures, the port one included, occur before Task 115 at the same rate; the gap in the first table was the Mac's load, not the code.

Task 115 did not introduce or worsen the fault. It added `testMasterKeepsItsOptionsAndItsControlFolderIsFreshAndPrivate`, which has a remote port-`0` rule and so is one more test exposed to it.

## Fix

`ChildOutput` (in `TunnelProfileRuntime.swift`) is one pipe's bounded buffer. The readability handler takes a chunk off the pipe and stores it under the buffer's lock; collection after the child exits takes the same lock and then reads what is left in the pipe. So a chunk is either stored or still in the pipe when the exit is handled, never in between, and the order of the two reports no longer matters.

- A helper's two pipes each get one. When it exits, the handlers are detached and each pipe is read to end of file as before.
- The master's standard error gets one per launch (replacing the generation check, since a replaced launch's buffer is no longer referenced). When the master exits, its handler is detached and only what is already in the pipe is collected, without waiting for end of file, so a process the master left holding its standard error (a `ProxyCommand`, say) cannot hold up the main queue.
- Nothing else changed: the arguments passed to `ssh`, the timeouts, the output limits (64 KiB per helper pipe, 16 KiB of master standard error) and every message are as before.

`process-lifecycle.md` now describes this.

## After the fix

- The forcing tests: three of three pass on every run (fail on every run with the old runtime).
- 150 consecutive runs of the loop on `b91af96`: 0 failures, while a second copy ran beside it for load: 0 failures in its 150.
- `./scripts/test.sh all` (warnings are errors): passed, exit 0.
- `./scripts/test.sh parity`: 0 rows to fix.
- `git diff --check`: clean.

## Could a person have noticed

Yes, though rarely; the window is between a child's last write and its exit report, usually well under a millisecond, and the loop needed load to widen it.

- A forwarding rule that the server refuses (a port in use on the server, a forbidden forward) could fail without SSH's reason: "SSH could not install a forwarding rule (status 255)." instead of "Error: remote port forwarding failed for listen port …". With retries on, the retry would usually show the reason.
- A profile with a remote Automatic port could fail its first start with "OpenSSH did not report the allocated remote port", stop its master and connect again on the retry five seconds later (the same port request is made again, so the server sees two connections and two requests). With retries at 0 the profile failed outright and needed another start.
- A master that failed to connect (authentication, host key, an unreachable host) could show "SSH exited with status 255." instead of SSH's message.

The mobile app starts no processes and has no port forwarding, so it has no such surface; no parity row changes.

## What stays unproven

- How often this happened on the owner's Mac or with a real server: no real SSH connection was made. The loop rate (about one in ten under deliberate load) is for the fake fixture, whose children exit immediately after writing; real `ssh` also writes and exits at once, so the window is of the same kind.
- The installed app was not rebuilt, installed or exercised; this record covers tests only.
- The reader's remote-file master (`RemoteFileSSHSession`) stores its standard error in the handler directly, not through the main queue, so it does not have this race in the same form; its handler and its exit cleanup are not under one lock, which leaves a narrower window that was not measured.

## After the merge

- One change on top of the fix (`49e28fe`): the pipe's handler takes its chunk with the same non-waiting read the master's collection uses, not `availableData`, so nothing ever waits on a pipe while holding the lock the main queue needs to collect.
- 40 consecutive runs of `ChildOutputOrderingTests` and `TunnelStoreIntegrationTests` with that change in (39 tests a run): 0 failures.
- An independent read of the fix and the change, before and after, against seven questions (a stall on the main queue, blocking at exit, lost or doubled output, readers during the master's life, the spin at end of file, raw reads beside a `FileHandle`, anything a person could notice): no defect found. It confirmed that waiting for end of file on a control operation at exit is old behaviour, and that the master's standard error is read only after the master exits.
