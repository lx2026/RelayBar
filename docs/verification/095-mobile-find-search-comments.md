# Task 095 verification — mobile document find, search and comments

Task 095 is active. The automated checks use macOS, offscreen WebKit, the existing scripted SFTP peer and disposable loopback OpenSSH. The physical selection menu, hardware keyboard and Mac-to-iPad comment exchange still need the owner.

## Acceptance evidence

| Acceptance | Evidence and result |
| --- | --- |
| A comment travels in both directions, with the same marked passage and a concurrent edit preserved | Both clients round-trip the same version 1 fixture, including its anchor and unknown fields. The mobile WebKit test selects a passage, saves it over SSH, verifies the highlight and parses the installed file. A second writer adds a different ID between read and installation. The mobile save detects the change, applies its edit again and preserves both. Frame's linked-host test independently covers marking and external edits. The two installed clients on one host still require an owner check. A writer that races the final rename is discussed below. [Mobile selection and conflict](../../Apps/RelayBarMobile/Tests/MobileCoreTests/ReviewWriteTests.swift) · [Frame linked reader](../../Apps/Frame/Tests/FrameKitTests/RemoteReviewTests.swift) |
| Identical find count on the same file | Both clients report two matches for `cafe noir` in identical Markdown containing inline emphasis and decomposed accents. The mobile HTML test also verifies both highlight ranges, hidden text exclusion, previous/next wrapping and clearing. [Frame](../../Apps/Frame/Tests/FrameKitTests/DocumentFindTests.swift) · [Mobile](../../Apps/RelayBarMobile/Tests/MobileCoreTests/ReaderFindTests.swift) |
| Body-only Markdown result, line and opening mark | The index finds a term present only in the body of `report.md`, returns the first matching line and combines name and body terms. Opening a rendered Markdown page highlights the exact word inside a strong element and scrolls down to it. A plain-text test verifies the mark at line 201 and its removal. [Index](../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchTests.swift) · [Opening the result](../../Apps/RelayBarMobile/Tests/MobileCoreTests/ReaderFindTests.swift) |
| Ordered letters and emphasis | The shared rule supplies the offsets for `rpmd` in `report.md`. File Search tests literal-before-ordered ranking, the empty query, recency and host isolation. Both gallery sizes show the ordered-letter result. [Matching tests](../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchTests.swift) |
| SFTP write confinement | Loopback tests reject a different target, traversal, a metadata path, symlinks at both directory levels and an unreadable version. They verify directory and file modes, unchanged invalid bytes, conflict detection and temporary-file cleanup. The client checks each path and rechecks the destination immediately before rename. Generic SFTP cannot guarantee confinement through a hostile directory swap or exclude a write between the final check and rename. [Loopback tests](../../Apps/RelayBarMobile/Tests/MobileCoreTests/ReviewWriteTests.swift) · [Security boundaries](../system-specs/shared/security-boundaries.md) |
| Reserved folder excluded from mobile browsing, counts, index and search | The real listing filters entries before its truncation budget and checks the resolved directory. The shared folder result filters fixture and cached inputs. Tests cover hidden counts, completions, indexed roots, results and reading history. RelayBar's file manager can reveal the folder under Show. [Listing](../../Apps/RelayBarMobile/Sources/MobileCore/TransportAdapter.swift) · [Reserved-folder tests](../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchTests.swift) |
| Frame exits within ten seconds with the editor open | A separate test process mounted the editor offscreen and sent a normal AppKit termination request. It exited in 0.016, 0.024 and 0.024 seconds on three successive runs. The suite also mounts the palette, find bar and comments list and checks one quit response per surface. A separate test holds cleanup past the ten-second deadline. [Surface test](../../Apps/Frame/Tests/FrameKitTests/CommentsPageTests.swift) · [Deadline test](../../Apps/Frame/Tests/FrameKitTests/WindowReopenTests.swift) |
| Warnings-as-errors suite, parity, iOS SDK and diff | Counts below. The ledger has zero rows to fix and zero rows with status `Frame only`. The generic iOS product is arm64, version 1.0.0, build 3. |

## Builds and checks

Run from the repository root. The final suite counts individual XCTest and Swift Testing cases, Python tests and the eleven assertions printed by WebViewCheck. Skipped tests are counted separately.

| Suite within `./scripts/test.sh all` | Passed | Failed | Skipped |
| --- | ---: | ---: | ---: |
| Python script tests | 17 | 0 | 0 |
| RelayTransport | 47 | 0 | 0 |
| AppComposition packages | 130 | 0 | 4 |
| RelayBar | 442 | 0 | 38 |
| Frame | 310 | 0 | 10 |
| Mobile, XCTest and Swift Testing | 72 | 0 | 0 |
| Mobile WebViewCheck | 11 | 0 | 0 |
| Total | 1,029 | 0 | 52 |

The skipped cases use opt-in snapshot, benchmark, key-window, helper or live-integration environments. The mobile SFTP tests ran with disposable loopback servers in the default suite.

```sh
./scripts/test.sh all
./scripts/test.sh parity
git diff --check
swift run --disable-automatic-resolution --package-path Apps/RelayBarMobile ScreenGallery .build/screens
xcodebuild -project Apps/RelayBarMobile/RelayBarMobile.xcodeproj -scheme RelayBarMobile -destination 'generic/platform=iOS' -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGNING_ALLOWED=NO build
./Apps/Frame/Scripts/build-app.sh release
```

Parity reported four definitions outside AppComposition, 36 of 36 shared fixture cases covered and zero ledger rows to fix. The reviewed ledger gives RelayBar's file management exception its own reason. The iOS SDK build succeeded and strict deep signature verification passed for the arm64 Frame Release build.

## Failures investigated and repeated

- A Frame Quick Open task could outlive its test catalog and crash SwiftData during a later test. Palette work now belongs to its presentation scope. The fixture waits for completion and holds its catalog through teardown. Five successive runs of the three Quick Open tests passed.
- The first index-change fixture supplied identical time and size after editing, correctly reusing its cached body. Its changed-size case now checks invalidation, and the separate unchanged case still asserts no extra read. The legacy Markdown reference comparison now selects the unpositioned rendering it describes. Separate tests exercise the positioned rendering.
- The first loopback comparison exposed subsecond times in the returned mobile model even though version 1 persists whole seconds. The writer now returns the model decoded from the committed bytes.
- The Markdown scrolling probe initially reused a reader with its own active find query. The script gives that query scroll priority. Using a fresh reader for opening a File Search result exercised that navigation path and kept the exact-word and scroll assertions. Three successive filtered runs passed all seven cases, including both loopback tests.
- A process probe reproduced AppKit holding the main actor after the old deferred quit reply. Frame now cancels the initial termination request, completes or times out cleanup, and terminates on the next request. The offscreen process timings above measure actual exits. They do not establish the cause of the earlier installed build 29 incident.

The repeated checks can be run from the repository root.

```sh
swift test --package-path Apps/Frame -Xswiftc -warnings-as-errors --filter QuickOpenTests
swift test --package-path Apps/RelayBarMobile -Xswiftc -warnings-as-errors --filter 'ReaderFindTests|textIndexMatchesAcrossFieldsResumesAndReplacesChangedFiles|macReaderFixtures|openSSHContinueReading|selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied'
```

The standalone quit probe used the built FrameKit test bundle and the following invocation. Each run had its own temporary directory named with the prefix `FrameQuitProbe-`. The parent measured from the editor's `quit-requested` marker to process exit.

```sh
TMPDIR="$probe_dir/" FRAME_QUIT_PROCESS_PROBE=1 xcrun xctest -XCTest FrameKitTests.CommentsPageTests/testQuitFinishesWithEachReaderSurfaceActive "$test_bundle"
```

## Gallery and device

ScreenGallery wrote 172 PNGs at 390 × 844 for phone and 1376 × 1032 for iPad under `.build/screens`. The mobile polish pass compared these light and dark views with the saved Frame references in `Apps/Frame/.build/task094`.

| Surface | Phone / iPad capture stems | Visual checks |
| --- | --- | --- |
| Comments | `Comments` / `PadComments`, plus `CommentsEmpty` / `PadCommentsEmpty` | Leading quote bar, body, date and line, indented reply, changed-passage chip, Resolve and menu, one resolved group and empty list |
| Editor | `CommentEditor` / `PadCommentEditor`, `CommentEditing` / `PadCommentEditing` | Same quote style, field directly below, placeholder or existing text, Save state, unobstructed trailing edge |
| File Search | `FileSearch` / `PadFind`, `FileSearchLetters` / `PadLetters`, `FileSearchRecent` / `PadRecent`, and phone `FileSearchLimit` | Literal and ordered-letter emphasis, body snippets, recent files and limit message. The real phone field inherits the text colour. The grey typed query came from the gallery's placeholder stand-in. |
| Reader | `ReaderFind` / `PadReaderFind`, `SearchPassage` / `PadSearchPassage` | Count and step controls, current and secondary find marks, open comment count, quoted passage and the mark produced by opening a body result |

The search, find, list and new-comment editor captures also have `-xxxLarge` variants for the largest standard Dynamic Type size. At that size the phone list scrolls to its lower actions. The iPad editor uses a 420 × 300 preferred size and leaves the document alongside it. The phone editor offers medium and large heights. These offscreen captures use AppKit to host the shared SwiftUI views and approximate the presentation bounds. Keyboard-driven height changes, native menu placement, VoiceOver speech and physical touch still require a device.

The mobile polish checks passed 76 mobile package tests, 11 WebViewCheck assertions and 130 shared package tests. Four opt-in shared cases were skipped. Each package command also passed 17 Python tests. The added presentation tests exercise three-line truncation, quote alignment, a 44-point symbol target, the Save predicate and literal and ordered emphasis runs. Parity covered 36 of 36 shared cases with zero rows to fix. The generic unsigned iOS SDK build succeeded. [Presentation tests](../../Apps/RelayBarMobile/Tests/MobileCoreTests/ReaderPresentationTests.swift)

CoreDevice reported no available physical iPhone or iPad tunnel during the polish pass. No mobile build was installed.

During the earlier Task 095 Mac verification, Frame 2.0.0 (31) was signed, installed in Applications and relaunched in the background. Build 30 exited in 0.354 seconds and the verified backup is under `.build/app-backups/2026-11-24-Frame-build-30/`. RelayBar continued running 2.0.0 (34). [Installation record](../system-specs/operations/build-and-release.md)

On a physical iPhone and iPad, select a passage with touch, use Comment from the native edit menu, type with the keyboard visible, tap the marked passage and exercise Command-F, Command-G, Command-Shift-G and Command-O. On the paired iPad and Mac, open the same linked Markdown file, add a comment on each side and check the marked quote, replies and state after foregrounding or the next refresh. The phone sheet covers more of the source than the iPad popover. Keyboard overlap, touch accuracy and perceived performance still need device evidence.

## SFTP review priorities

1. Trace the accepted input from the active document through canonical path validation to the derived `.frame/comments/<filename>.json`. The API takes a document and one comment change. Review the lstat and realpath checks on the document, both directory components and the existing target. [Mobile writer](../../Apps/RelayBarMobile/Sources/MobileCore/SFTPReview.swift)
2. Review exclusive creation, requested modes 0700 and 0600, bounded writes, optional fsync, close and sibling rename. New-file installation uses ordinary non-replacing rename. Replacement prefers the OpenSSH extension. Refusal on a server without replacement support leaves the existing file intact. [SFTP primitives](../../Packages/RelayTransport/Sources/RelayTransport/SFTPClient.swift) · [Scripted peer tests](../../Packages/RelayTransport/Tests/RelayTransportTests/SFTPProtocolTests.swift)
3. Check the version 1 parse before mutation, the final size, time and byte comparison, reapplication by ID and limit of one retry. Rename makes the file replacement atomic. Comparison and rename are distinct requests and directory operations use paths. A disconnected session can leave a private temporary file. [Security boundaries](../system-specs/shared/security-boundaries.md)
