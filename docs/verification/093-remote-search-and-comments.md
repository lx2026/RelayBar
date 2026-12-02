# Linked SSH search and comment verification

Verified on the Mac on 2026-11-24. The SSH transport check used a disposable library and OpenSSH server on `127.0.0.1`, with its own keys and known-hosts file.

| Check | Result |
| --- | --- |
| Search a never-opened host folder | RelayBar’s real SSH service found a Markdown passage three folders below the root and returned its snippet. Separately, `RemoteReviewTests` used the Frame window, bridge client and WebKit to open a never-listed hit, verify its highlight and confirm opening it did not repeat the walk. Listed-folder matches remained available for single ASCII letters and digits. A CJK character and an accented Latin letter each ran a host search. Superseding a pending query released its exact bridge job. |
| Honour search scope and limits | The fixed Python helper passed the shared name-ranking fixtures, filename-only and eligible body cases, companion and directory skips and capped folder, file and byte budgets. The Frame fixture displayed the host’s incomplete-search notice. |
| Save and handle conflicts | Over SSH, the helper created `.frame/comments/report.md.json` and the test verified its bytes on disk. An external edit caused a stale write to return a conflict. The current revision was read and the next save preserved the external update. The local helper test observed the published contents at directory fsync on creation and replacement. It verified mode 0600 on creation and 0640 after replacing a file with that mode. Frame’s integration test exercised the single retry and verified that both authors’ notes remained visible. |
| Restrict saves to the opened document | Broker tests exercised connection ownership and rejected outside paths and malformed save requests. Fixed-helper tests covered missing documents, path traversal, symlinked metadata, companion files, unsupported JSON and the size limit. |
| Handle older peers and disconnects | Legacy v7 fixtures omit the optional fields and retain ordinary browsing and listed-folder search. Frame shows the compatibility notice and exposes the comment editor only for capable roots. An inactive reader tick sent no stat request. An active tick reread comments only after their fingerprint changed. Session withdrawal cleared the library query, results and WebKit highlights while retaining the document find query. Existing preview, archive and deletion tests use the same v7 entry points. |

The cancellation test holds a real host walk in the disposable fixture, releases its authenticated broker job and verifies its PID exits before the hold expires. The live save and conflict check is `LiveLoopbackTests.testLiveFrameSearchAndCommentConflictInDisposableLibrary`. The repository’s `scripts/verify-live-loopback.py` provisions the isolated OpenSSH fixture for this test and the existing loopback suite. The integration test with an actual Frame window uses a fixture bridge peer. No external SSH account was used.

## Repository checks

- `./scripts/test.sh all` passed with warnings treated as errors. The run included 476 RelayBar tests (37 opt-in skips), 315 Frame tests (9 opt-in skips), 97 shared-package tests (2 skips), the transport suite, all 63 mobile tests and the mobile WebKit fixture checks.
- The live SSH test and the optional native snapshot, reader integration and reserved-folder checks were also run explicitly. The native snapshot and integration group ran 10 tests with zero failures.
- `./scripts/test.sh parity` reported 31 of 31 shared fixture cases covered and zero ledger rows to fix.
- The complete Frame suite passed again after routing Icons results from never-listed host folders through the same opening path as the library results list.

## Review build checks

RelayBar 33 and Frame 29 passed the full warnings-as-errors run on the Mac with Frame snapshots enabled. Of 1,057 checks, 1,014 passed and 43 were skipped. That includes 11 mobile WebKit checks. Parity covered all 31 shared fixture cases with zero rows to fix. All 44 added Swift files appeared in their package targets, and RelayBar built directly from its Release Xcode target.

The seven loopback tests passed on three consecutive fresh fixtures. The cancellation case checked that the host PID disappeared after RelayBar released the search. All three fixtures removed their temporary trees and stopped their servers. Earlier runs exposed a fixture wrapper that intercepted the connection master and an oversized control-socket message. The wrapper now instruments only a helper command, and RelayBar compresses the fixed command. The fixture’s port check permits ports in TIME_WAIT between runs.

Opening another library, closing it and withdrawing the session now clear the library highlights even when WebKit retains the last page. The two tests covering those transitions passed five consecutive runs after fixing stale page marks and observing session withdrawal. Light and dark captures of the find toolbar, page marks, comment list, editor and selection controls were inspected under `Apps/Frame/.build/review33/`.
