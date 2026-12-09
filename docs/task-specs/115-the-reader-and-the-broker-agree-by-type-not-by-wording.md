# Task 115 — The reader and the broker agree by type, not by wording

Status: Implemented; installed as RelayBar 2.0.0 (44) on 2026-12-08. The owner first agreed to what Delivery Boundary leaves out and then withdrew that agreement the same day, 2026-12-08; [Task 120](120-a-new-capability-is-a-small-plugin.md) builds it. The interface check has not run on this build and nothing was tried in the installed app.

## Outcome

Inside RelayBar, the reader learns why the broker refused a call from a typed reason instead of comparing message text, a ninth host opens when nothing is running, and the two places that start an SSH master share their options. This is the third of the reorganisation tasks the owner asked for on 2026-12-08, cut down to what the code supports.

## Evidence

The plan's third phase was read against the code on 2026-12-08 at `d8a9c60`, with nothing run:

- **What is wrong today.**
  1. The reader decides four retries by comparing a message with a sentence it holds its own copy of: a delete after a stale listing, a fetch or preview, an archive, and an upload or download. A fifth compare decides whether Retry asks before replacing a file. Each fails closed, so rewording a sentence on one side silently stops the retry; none can send an action to another file.
  2. With eight hosts open, the first call to a ninth always answers "Remote viewer is busy. Retry shortly.", even when nothing is running; it works on the second try.
  3. The options for an SSH master are written twice, 11 identical lines, in the tunnel runtime and the remote-file session, and the two make their control folders differently.
  4. `HostAssetInput` sits in the shared module though only RelayBar uses it; two capability casts in the reader can never fail; about ten lines re-check values the broker built itself.
- **What the plan claims that the code does not bear out.**
  - *"IPC ghosts."* The envelopes, versions and serialisation went in Task 101. The listing handles and the renew-on-stale code that remain are what proves a file has not changed before a delete or a fetch.
  - *Six service keys in a new contracts module.* The reader already has seven focused protocols over the one session; six keys would add wiring and remove nothing.
  - *Edges in place of the connector.* It would save 40 to 70 lines and mount every remote feature when the reader starts instead of when a person first asks for a host.
  - *A multi-host session.* RelayBar already keeps one SSH master per host, up to eight; this would only move a map.
  - *Tiny test doubles.* The two fixtures are 117 and 82 lines and serve 26 test files; nothing smaller would do their work.
  - *The mobile app.* It has no broker and no helper, so a shared contract would not make one definition without rewriting its remote code.
  - *Lines.* The seam is about 2,000 lines; 60 to 120 can go, not 650 to 850.
- **What must not be touched.** The reader's checks of a listing, of document statistics, of an archive and of each delete outcome are the only validation of what the host's helper returns. The broker's companion groups decide which files a delete removes.

## Delivery Boundary

Included: the four faults above.

Cut from the plan, each for the reason under Evidence: the contracts module and its six keys, edges in place of the connector, the multi-host session, and new test doubles. The reader's validation of host data, the listing handles, the deadlines, the fallback for a host without Python, every message a person reads and `--check-remote-files` stay as they are.

The other app: the mobile app has no broker, so items 1, 3 and 4 have no surface there. Whether it limits the number of hosts open at once was not read; Work item 2 reads it and fixes the same fault if it is there.

## Work

1. **Typed reasons.** `HostError` carries a reason (stale for delete, stale for download, stale for upload, upload conflict, busy) beside its message. The broker sets it where it throws; the reader's five compares read it. The sentences a person sees do not change. One commit per compare, the delete one first, each with a test that rewording the sentence leaves the retry in place.
2. **The ninth host.** When eight services are held and nothing is running, the broker retires them and serves the call instead of refusing it. While work is running it still answers busy.
3. **One definition of an SSH master's options and control folder**, used by the tunnel runtime and the remote-file session, the folder made the safer way (a fresh private folder, never remove-then-create). Timeouts stay as each has them.
4. **Small removals.** `HostAssetInput` moves into the RelayBar target; the transfer and host protocols merge so the two casts that cannot fail go; the re-checks of broker-built values go. No check of data that came from a host is removed.
5. **Records.** `reader.md`, `ssh-transport.md` and `tunnel-management.md` say what is true.

## Acceptance

- For each of the five compares, a test that changes the broker's sentence and shows the same retry or question as before.
- A test that deletes after a stale listing still resends only when every entry and its companions are unchanged, and otherwise refuses.
- A test that a ninth host lists on the first call when idle, and answers busy while work runs.
- A loopback test that a tunnel and a remote-file session each still reach their host, and the tunnel's control folder is private to the user.
- `./scripts/test.sh all` passes and `./scripts/test.sh parity` reports 0 rows to fix.
- The installed RelayBar: `--check-remote-files` passes against a live host, and the interface check exits 0 with no row failed.
