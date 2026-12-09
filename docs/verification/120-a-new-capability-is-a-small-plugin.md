# Task 120 verification

## Work item 4 — the seam between the reader and RelayBar

Branch `refactor/host-contracts`, from `1f25eb1`.

### Design note (written before the code)

**Where the seam goes.** `RemoteFileProtocol` leaves `Packages/AppComposition` and becomes the target
`RemoteHostContracts` in `Apps/RelayBar/Package.swift`. It depends on `Composition` only (for its service keys).
`ReaderKit` depends on it and on nothing of RelayBar's; `RelayBar` implements it. The mobile app never imported it.

It holds the values the reader sees (`HostSource`, `HostLocation`, `HostEntry` with `modified` as a `Date?`,
`HostCatalog`, `HostListing`, `HostArchive`, `HostStoredAsset`, `HostNames`, `HostSearchResult`, `HostComments`,
`HostDeleteTarget`, `HostDeleteOutcome`, `HostCompanionText`, `HostChange`), the new preview value `HostPreview`
(fingerprint, unchanged, image bytes, metadata, text, sidecar, companions: what a preview reply carries and nothing
else), the typed error `HostError` with its `Reason` (the Task 115 reasons, plus `ended` in place of
`HostSessionFailure`), `RemoteFileRules`, and the six contracts. The helper's own request and reply
(`HostAssetInput`, the full `HostAssetResult`) are private to RelayBar.

**The six contracts** (all `@MainActor`, each a small protocol; RelayBar's broker session conforms to all six):

| Contract | Methods |
|---|---|
| `RemoteCatalogServing` | `catalog()`, `addHost(name:sshHost:)`, `removeHost(sourceID:)`, `recordOpen(sourceID:path:)`, `removeRecent(id:)`, `clearRecents()` |
| `RemoteBrowsingServing` | `home(sourceID:)`, `list(sourceID:path:openLibrary:recheck:)`, `documentStats(sourceID:root:paths:)` |
| `RemoteMediaPreviewServing` | `preview(listingID:name:path:pixels:fingerprint:) -> HostPreview` |
| `RemoteAssetMutationServing` | `change(_:sourceID:root:listingID:name:path:recordID:)`, `archived(sourceID:root:)`, `delete(sourceID:root:targets:)` |
| `RemoteTransferServing` | `fetch(listingID:name:path:into:progress:)`, `upload(_:sourceID:folder:replacing:progress:)`, `download(sourceID:path:directory:to:progress:)` |
| `RemoteReviewServing` | `names(libraryID:)`, `search(libraryID:query:)`, `comments(libraryID:document:text:expected:)` |

`close()` leaves the protocol: a session's end is its feature unloading.

**Who offers and who needs.** Each contract has a service key in `RemoteHostServices` (in `RemoteHostContracts`).

- RelayBar's `ReaderHostFeature` (node `reader/host`, as today) owns the broker and offers `RelayServices.Broker`.
- RelayBar's new `ReaderHostSessionFeature` (node `reader/host.session`) needs the broker, opens one broker session
  for each load and offers all six keys from it; unloading closes the session (its libraries are forgotten and its
  work stops, as `close()` did). It is in the tree while the reader shows remote folders, so hiding and showing them
  ends a session and starts a new one, as the link did.
- The reader's `RemoteSessionFeature` (node `reader/relay.link`, id kept) needs the six keys, makes the
  `RelayRemoteClient` over them and offers the reader-side keys its features use. It replaces
  `ReaderRemoteLink.Connector`, the connector closure, the `ended` callback and the `check()` probe. The link object
  keeps only what views read (whether a session is there, and the words they show).
- The reader's remote features need only the reader-side key they use, so a test offers that key with a small
  double; `PartialRemoteSession` and `FixedRemoteSession` go. `HostFixture` is replaced by one small double per
  contract.

**Where the listing authority lives.** RelayBar's broker keeps its record of what it listed (ids, entries, expiry):
every call is still checked against it, and that does not change. On the reader's side one store, `RemoteListings`,
owned by the session, replaces the client's `latestListings`, `DocumentResources.directories` and
`RemoteFolderIndex`'s cache: each asks it for a listing no older than it needs. The date is parsed once, in RelayBar,
and passed as a `Date`.

**One SSH session for many hosts.** `RemoteFileSSHSession` holds a master per connection identity, at most eight,
and evicts the least recently used idle one for a ninth; the broker holds one `SFTPRemoteFileService` in place of a
pool of eight.

**Order of commits.** (1) The target moves out of the shared package. (2) The six contracts, `HostPreview`, the
helper's types private to RelayBar, the preview cache without base64, small doubles for `HostFixture`. (3) Direct
edges through the runtime; the link's connector and probe go; `PartialRemoteSession` goes. (4) One SSH session for
many hosts. (5) One listing authority, the date as a date, the timeout and slot layers unified. (6) The audit's Tier 1
and Tier 2 items still open. (7) Specs and this record. Each commit passes `./scripts/test.sh all` and `parity`.

**Changes to the note made while building.** `HostEntry` keeps the helper's `modified` text, which the reader shows
as "Remote modified" and which a `Date` cannot reproduce, and gains the parsed date beside it (commit 5).
`HostPreview` has no `companions`: nothing in the reader reads them from a preview. A fixture session offers every
reader key, refusing for a capability the test does not give, because a key that is missing would leave features
unmounted where the old partial fixture let them load and refuse.

### Commits

**1. `acea50a` — the target moves.** `RemoteFileWire.swift` moved by `git mv` from the shared package to
`Apps/RelayBar/Sources/RemoteHostContracts/`, its `#if os(macOS)` removed; `RemotePathValidationTests` moved with it
into `ReaderKitTests`. The shared package lost the product, the target and the test dependency; the Xcode project's
package product now points at RelayBar's package. Shared tests 105 (2 skipped), RelayBar's 488 → reader and RelayBar
bundles pass. The mobile app's package does not name the product and is unchanged.

**2. `eb5f326` — six contracts and a small preview.** `RemoteFileHost` (20 methods) is replaced by the six contracts
above; `RemoteFileBroker.Session` conforms to all six; the client holds a `RemoteHost` of six references. The
reader's own protocols that shared names with RelayBar's (`RemoteTransferServing`, `RemoteReviewServing`) were
renamed `RemoteTransferring` and `RemoteReviewing`. `HostAssetResult` (16 fields) is RelayBar's own; the reader is
given `HostPreview`. `HostSessionFailure` is gone; `HostError.Reason.ended` replaces it. The preview cache writes a
`.preview` file: a four-byte length, the preview's fields as JSON without the picture, then the picture's bytes. A
file in any other shape is never read, so a cache written by build 44 is ignored and the preview made again; the
cache is per session and cleared at start, so in practice there is none to read.
- Tests: `HostFixture` (one class answering all 20 methods) became `HostDoubles.swift`, one small double per
  contract (`CatalogDouble`, `BrowsingDouble`, `PreviewDouble`, `MutationDouble`, `TransferDouble`, `ReviewDouble`)
  with the same closures and the same refusal words ("No listing expected." and the rest). Every call site was
  rewritten mechanically; no assertion was removed. `error.sessionFailure == .unavailable` became
  `error.reason == .ended` (`RemoteTests`). Added: the preview file round trip, with no base64 copy of the picture,
  and that build 44's JSON shape, an empty file and a short frame decode to nothing.
- Reader bundle 490 (17 skipped), RelayBar bundle 431 (38 skipped), 0 failures; parity 0 rows to fix.
- A first full run had one failure, `PDFViewerTests.testAPDFsFirstPageIsKeptAsAnImagesIsAndRedoneWhenTheFileChanges`
  (resident image bytes 0 before and after). It passed alone three times and in the next full run (0.037 s against
  1.08 s when it failed). The cause: that run overlapped a full compile of the package that I started by mistake,
  and `NSCache` drops what it holds under memory pressure, which the test reads as "not kept". No later run
  overlapped a build.

**3. Direct edges through the runtime.** `ReaderRemoteLink.Connector`, `Connection`, the connector closure, the
`ended` callback, the `check()` catalog probe, `withdraw(_:)`, `FixedRemoteSession` and the
`RemoteSessionServing`, `RemoteAssetServing` and `RelaySession` names are gone. RelayBar's tree mounts
`host.session` (`ReaderHostSessionFeature`) under `reader` while `reader.composition.wantsRemoteSession`; it needs
the broker, opens one session per load, offers the six keys and closes the session when it unloads. The reader's
`relay.link` (`RemoteSessionFeature`) needs the six keys and offers seven reader keys (`SessionLibrary`,
`SessionFiles`, `SessionPreviews`, `SessionActions`, `SessionTransfers`, `SessionHosts`, `SessionReview`) from one
client. `RemoteComments` and `RemoteLibraryFeature` need `SessionReview` instead of casting the session with `as?`;
`MediaSource.remote` carries `ReaderRemoteMedia` (files and previews). `ComposedRemoteAccess` is narrowed to the three
calls a document reads with (`RemoteDocumentReading`: list, resolve, document stats); the other ten had no
production caller. The broker's `openSession` takes no callback and its `stop()` tells no one.
- What changes for a person: nothing they can act on. The session now exists from the reader's start while remote
  folders are shown, not from the first remote request; opening it asks nothing of any host (the probe read the SSH
  configuration, the session does not). "Connecting…" can no longer show, because there is no wait to describe.
  The probe's two refusals cannot reach a person any more: "RelayBar is closing." only arises after the reader has
  unloaded, and "Invalid remote location catalog." is raised nowhere (`35b161e` removed it; corrected in the review
  fixes below, which also restore "RelayBar is closing."). No call ends a session now: in production a call failed
  with the `ended` reason only after the broker had stopped, which the runtime now orders after the reader's features
  unload.
- Tests: `PartialRemoteSession` and `FixedRemoteSession` became `SessionDoubles` (offers the seven reader keys;
  a capability not given refuses with the old words, "Remote library is unavailable." and the rest) and
  `HostOffer` (RelayBar's side: offers the six contracts while the reader asks, one session per load; `withdraw()`
  clears its slots at once, as the old slot did, then takes the node away). Tests that drove `link.withdraw("…")`
  or a fixture's `.ended` failure now call `offer.withdraw()` and `offer.restore()`. Assertions moved or removed:
  - `RemoteTests.testOnlyAFailureMarkedUnavailableEndsTheSession` asserted that an `ended` failure told the link
    once and a file error did not. Removed with the callback; the test now asserts that both failures reach the
    caller with their words and their reason (`testAFailureReachesTheCallerWithItsMessageAndReason`).
  - `RemoteFileBrokerTests`: `told == ["RelayBar is closing."]` after `stop()`, "stopping twice tells a session
    once", and "an ended session is not told again" were removed with the callback; added that after one and after
    two stops an open session is refused with "RelayBar is closing." and the reason `ended`.
  - `ReaderSessionTests`: `ended.isEmpty` and the `XCTFail` callbacks in `NoPythonHostTests`,
    `BrokerPathBytesTests`, `ReaderTransferTests` and `ReaderSessionTests` went with the callback.
  - `RemoteCompositionTests.testAuthenticatedCapabilities…`: "no remote library after start" became "the remote
    library is there after start and the host was asked for nothing"; the rest of the test is unchanged.
  - `RemoteCompositionTests.testShutdownDrains…`: the held call is now a catalog call through the session, as the
    probe no longer exists; the assertions about draining and late requests are unchanged.
  - `RemoteCompositionTests.testEndedSessionHiddenFoldersAndHelperAbsence` and
    `DocumentPreviewTests.testComposedRemoteDocumentFreezes…`: the session ends by RelayBar withdrawing its side in
    place of a call failing with `ended`; every assertion after that point is unchanged.
  - `RemoteCompositionTests.testTheAppEndingTheSession…`: the connector's opened and closed sessions became
    `HostOffer(open:)`'s; the same assertions on opened, closed and requested operations hold.
  - `PreviewPluginTests`: the waiting status read "Needs SessionFiles from relay.link"; the review fixes restore
    "Needs RelaySession from relay.link".

**4. One SSH session for many hosts.** `RemoteFileSSHSession` keeps a master per connection identity (at most eight)
in place of one `Master?`. A new identity beyond eight stops the least recently used master that is ready and held
by nothing. A call holds every master it is handed, through a task-local scope opened by `holding`, until it ends, so
the steps of a checked delete or a staged upload keep one connection and a ninth host cannot take it between them.
Holding connects nothing early, so an operation's failures keep their own words. The broker keeps one
`SFTPRemoteFileService`, made on first use and shut down when the broker stops, in place of a pool of eight retired
together for a ninth host; the four-call limit and its "Remote viewer is busy. Retry shortly." (reason `busy`) are
unchanged.
- What changes for a person: a ninth host is served on its first call even while another host's call runs, where
  build 44 answered "Remote viewer is busy. Retry shortly."; the hosts used most recently keep their connections.
- Tests: `ReaderHostLifecycleTests.testANinthHostListsOnTheFirstCallWhenIdleAndAnswersBusyWhileWorkRuns` (Task 115's
  test) became `testANinthHostIsServedOnItsFirstCallEvenWhileWorkRuns`. Removed with the behaviour they described:
  the ninth host's busy refusal while work runs, "busy makes no service", "busy retires nothing", and "every idle
  master is gone before the ninth starts". Kept: the ninth and the tenth host are served on the first call; added
  that one service serves every host, that no host retires it, and that stopping the broker closes it. Which master
  goes is now asserted at the SSH session with the fake `ssh`: `testANinthHostEvictsOnlyTheLeastRecentlyUsedMaster`
  and `testAMasterAnOperationHoldsIsNotEvicted` (without holds the held master would be the one evicted, and the
  test fails). The fake `sftp` answers for `shared1` to `shared9` as for `shared`.
- Results: reader bundle 490 (17 skipped), RelayBar bundle 433 (38 skipped), 0 failures; parity 0 rows to fix;
  `git diff --check` clean.

**5. One listing authority, the time as a date, one gate, failures by kind.** The audit counts four listing caches:
`RemoteFileBroker.listings`, `RelayRemoteClient.latestListings`, `RemoteFolderIndex.cache` and
`DocumentResources.directories`. The broker's is the record every call is checked against and stays. The reader's
three are one store, `RemoteListings` (`ReaderKit/Services/RemoteListings.swift`), owned by the session's client and
handed to each tree (`ReaderRemoteLibrary.makeIndex`) and, through `RemoteDocumentReading.listing(source:path:notBefore:)`,
to a document's resources.
- Who writes: a tree after it installs a folder, a document's resources after they list one, and the client after it
  lists a folder again for a listing RelayBar forgot. Who reads: a tree (a folder it loaded, made within the last
  minute, less files a person removed), a document's resources (made since the document began or a resource changed),
  and the client's check before a download, preview or change (the latest listing, however old).
- Kept as before: freshness of one minute for a tree, in-flight loads shared per folder, Refresh drops what a tree
  shows (now "set aside", still read by the download check as `latestListings` kept it), removal hides files from a
  tree's listing until the folder is listed again, folders keyed by bytes. The bound is 128 folders or 40,000 files
  (least recently used first, newest kept) in place of 64/20,000 for a tree, 64/20,000 for a document (cleared whole)
  and 32/20,000 for the client: less held at worst than the three together, and each reader keeps what it had.
- A tree is shown again only folders it loaded itself, so a second tree of the same host still adds its own nodes
  (the first build of this commit served a new tree another tree's listing without adding nodes, and
  `StartPageTests.testFileOpensInsideItsLibraryAndVanishedFileShowsMissing` caught it).
- What changes for a person: nothing to see. A document's picture whose folder a tree listed since the document began
  is not listed a second time; a folder listed only for a path field's completion is no longer kept for the download
  check, which then uses the item's own listing as for any folder not kept.
- The time: `HostEntry` gains `date`, parsed once in its initialiser or when decoded from the helper's JSON (never
  written); the text stays for "Remote modified". RelayBar's SFTP listing passes its parsed date (to the second, as the
  text it formats) with the text instead of formatting it for the reader to parse back. `ChangeTracking.parse` and its
  memo table go; `HostTime.parse` (in `RemoteHostContracts`) holds the same rules. The sort of folders reads the date in
  place of parsing two texts per comparison.
- One gate: the client's two `RemoteReadSlots` (two reads, one listing) are one `RemoteGate` with two lanes, and the
  three hand-written acquire/release blocks are one `gated` helper. Kept, with their reasons: the client's deadline
  race (`within` and `ReplyRace`), which must answer at the deadline while the call it gives up on drains, which a
  structured task group cannot; the broker's four-call limit, which bounds RelayBar as a whole rather than one reader
  client; and the SSH and SFTP process timeouts, which stop a stuck process. A person's deadlines are unchanged.
- Failures by kind: `SFTPRemoteFileService.failure(from:)` reads what `ssh` or `sftp` printed into `SSHFailure`. Two
  places compared our own sentences: the helper's "is this a connection failure" test
  (`ConnectionFailure.allCases.contains { $0.message == message }`) and the master's exit test
  (`message == "The remote operation failed."`). Both now decide by kind; every message is the same.
- Tests: `ReviewAidsTests.testRemoteListingTimesAreRead` asserts `HostTime.parse` on the same four texts (the memo
  equality assertion went with the memo table) and adds that an entry parses its time once, round-trips through JSON
  and never writes the date. New: `RemoteListingsTests` (7 tests: freshness, byte keys, set aside, removal and relisting,
  least recently used with the newest kept, trees sharing the store but loading their own nodes, a document served a
  kept listing or listing and recording), `SFTPRemoteFileServiceTests.testFailuresAreClassifiedByKind`. Tests that
  called `ComposedRemoteAccess.list` call a test-only `list` beside the other test-only calls in `ReaderTestHost`.
  No assertion was removed apart from the memo equality.
- Results (`./scripts/test.sh all`, exit 0): transport and shared packages pass; RelayBar bundle 434 (38 skipped),
  reader bundle 497 (17 skipped), 0 failures; the mobile package and its WebKit check pass; parity 0 rows to fix;
  `git diff --check` clean.

**6. The audit's Tier 1 and Tier 2 items still open.** Each bullet of audit section 1A, checked against the code at
this commit:
- `RemoteUploadPhase`, `RemoteUploadUpdate.phase` and `.isStagingComplete`: done. No production code read them (the
  broker passes on bytes only). An update now carries bytes; the publishing and cleanup updates, which repeated the
  bytes already reported, go.
- `RemotePathLoadResult` / `loadPath`: kept here, replaced by `statFile` in the review fixes. Production callers `RemoteFileBroker.swift:594` (the SFTP stat standing in
  for the helper's before a fetch) and `RemoteFileBroker.swift:606` (document stats on a host without Python 3) read
  the `.file` case; a stat-only call would be a second listing path beside `listingOutput`, not less code.
- `RemotePath.validationMessage(for:)`: done, as `RemotePath.isValid(_:)`. Every production caller tested `== nil`;
  its four sentences were shown nowhere.
- `Record` / `LocationRecord` mirrors: `Record` done (`RemoteServer` is `Codable` with the same four keys). Kept:
  `LocationRecord`, which holds `openedAt` and normalises the path (`RemoteServerCatalog.swift:104`), fields
  `RemoteLocation` does not have. `RemoteLocation.key` and `RemoteFileEntry.id`: already gone before this task.
- `prepareOriginal`: kept here, folded into `download` in the review fixes. Production caller `RemoteFileBroker.swift:314`. It holds the checks on a name from a reply
  (one component, the path's own last component) and the private folder the original lands in; folding it into
  `download` would move those checks, which this item must not change.
- `HostAssetInput` / `HostAssetResult` private to RelayBar and `HostPreview`: commit 2. `HostSessionFailure`: already
  gone. `HostLocation.id`: done. It is RelayBar's `UUID`, and `HostCatalog.opened` is keyed by it, so
  `RemoteTransfers.removeRecent` no longer parses it back from text; a folder the reader names itself gets a new id.
- `ComposedRemoteAccess` narrowed: commit 3. `ReaderRemotePreviews-v1` purge: already gone.
- Connector, multi-host SSH session, the date: commits 3, 4 and 5.
- Local-peer re-checks: the client's re-check of the catalog (64-hex sources, valid paths) is done; RelayBar made
  both. `addHost`'s re-check and the fetched URL's path equality were already gone. The `validPath` checks left in the
  client check data from a host (`home` at `RelayRemoteClient.swift:117`, listing entries, archive records, search
  hits and names) or a path a person typed, refused with its own sentence (`list`, `upload`, `download`), and stay.
- English sentences: none matched anywhere in the seam (commit 5 for the last two, inside RelayBar).
- `as?` across the seam: none. Eight casts of a thrown error to `HostError` remained, not the two this line first
  named: `RelayRemoteClient.swift:327,407,438`, `RemoteTransfers.swift:65`, `LibraryStore.swift:966,971,1097` and
  `LibraryStore+Transfers.swift:299`. The review fixes remove the four in the client.
- The client also keeps a folder listed again for a refused upload or download (`RemoteTransfers.transfer`), as it
  keeps a renewed listing; in build 44 every client listing went into `latestListings`.
- Tests: the upload tests assert bytes in place of phases. Removed: the phase order "staging, publishing, cleaning up",
  "a publishing update is sent", and the `isStagingComplete` flags. Kept or moved: bytes start at 0, pass 3, end at 7
  and only grow, the whole file is reported once, a failed measurement leaves `[0, 7]`, cancelling leaves 3 of 7 as the
  last report, and the command order `ls, quit, put, ls, ln, rm`. `RemotePathTests` asserts that a path of 32 KiB plus
  one byte is refused and one of 32 KiB is accepted, in place of the sentence "The remote path is too long.". Tests
  name locations by a word through a test-only initialiser that makes a fixed `UUID` from it. New:
  `RemoteServerCatalogTests.testHostsAndFoldersSavedByEarlierBuildsStillLoad` reads hosts and folders in the JSON
  earlier builds saved and checks that saved hosts keep the same four keys.
- Results (`./scripts/test.sh all`, exit 0): RelayBar bundle 435 (38 skipped), reader bundle 497 (17 skipped), shared
  package 105 (2 skipped), 0 failures; the mobile package and its WebKit check pass; parity 0 rows to fix;
  `git diff --check` clean.

**Item 4 at its end (branch `refactor/host-contracts`, commits `acea50a` to `35b161e` and this record).**
- Builds: the Release build of RelayBar (`xcodebuild … -configuration Release -destination "generic/platform=macOS"
  CODE_SIGNING_ALLOWED=NO build`) and the mobile app's build against the iOS Simulator SDK, as
  `build-and-release.md` gives it, both succeed. `RemoteListings.swift` is in `ReaderKit`, a package target the Xcode
  project takes as a product, so the project file needed no new entry; no file was added under `Sources/RelayBar`.
- The mobile app: no file under `Apps/RelayBarMobile` changed. The shared package lost the `RemoteFileProtocol`
  target, its file and its test (`Package.swift`, `RemoteFileWire.swift`, `RemotePathValidationTests.swift`); the
  mobile app never used it. Its package suite and WebKit check pass.
- Production Swift (`Apps/RelayBar/Sources` and `Packages/AppComposition/Sources`): 48,438 lines before the item,
  48,535 after (+97). Largest cuts: `ReaderRemoteLink.swift` −144, `ChangeTracking.swift` −41, `RemoteServerCatalog`
  −26, `RemoteFile.swift` −24, `RemoteFileBroker.swift` −21. Largest additions: the six contracts and the reader's
  preview value (`RemoteHostContracts.swift`, +98), the one listing store (`RemoteListings.swift`, +94), a master per
  host in the SSH session (+79) and the preview file's framing with its old-file check (+27). Nothing a person can do
  was cut to shorten it.
- `ux-parity.md`: no row changed. A ninth host now answering where build 44 said "Remote viewer is busy. Retry
  shortly." while work ran is RelayBar only; the mobile app has no broker and connects to each host itself.
- Not exercised in a running app (unproven): `--check-remote-files` against a live host, a ninth live host while
  another's work runs, a document's pictures shown from a tree's listing, the preview cache written by installed build
  44 being ignored and made again on a real Mac, and an upload's progress in the strip. These rest on the tests above.

### Merged onto the golden answers and the shared engines

Branch `merge/host-contracts`, from `8d06d8a` (Work items 5 first part and 7 done). The seven commits above were
cherry-picked in order, keeping their messages.

- **Where the path rules live.** Item 7 moved the remote path and name rules out of `RemoteFileWire` into
  `DocumentReview` (`isValidRemotePath`, `isValidRemoteName` in `PathBytes.swift`) and made `RemoteFileProtocol` depend
  on `DocumentReview`. This item moves `RemoteFileWire` into RelayBar's package, which the mobile app does not depend on,
  so the rules stay in `DocumentReview` in the shared package, the one copy both apps check by, and
  `RemoteHostContracts` now depends on `Composition` and `DocumentReview` (not on `Composition` only, as the design
  note above says). `RemoteFileRules.validPath` and `validName` remain the shared rules under their old names.
- Conflicts: `Packages/AppComposition/Package.swift` drops the `RemoteFileProtocol` product, target and test
  dependency and keeps `ReaderCore` and its tests; `Apps/RelayBar/Package.swift` uses `RemoteHostContracts` in place of
  the `RemoteFileProtocol` product and keeps `ReaderCore`; `RemoteFileWire.swift` keeps `import DocumentReview` with the
  item's removal of `#if os(macOS)`; `RemotePreviewCache.swift` keeps `ContentDigest.sha256Hex` in place of CryptoKit
  and the item's own `.preview` file shape; this record keeps every section, in work-item order.
- One file not in conflict needed the move too: RelayBar's `ViewerAnswersGoldenTests` imported `RemoteFileProtocol`
  and now imports `RemoteHostContracts`. Its record is unchanged.
- Each commit built with RelayBar's tests, warnings as errors. After the last: `./scripts/test.sh all` exit 0
  (scripts 21; transport 48; ReaderCore 5; Markdown rendering 59, 2 skipped; DocumentReview 51; Composition 121,
  2 skipped; RelayBar 435, 38 skipped; reader 504, 17 skipped; mobile 6 and 119, and its WebKit check; 0 failures),
  `./scripts/test.sh parity` 0 rows to fix,
  both golden answers tests pass unchanged, `XcodeProjectSourcesTests` passes, the RelayBar Release build and the
  mobile app's iOS Simulator build succeed. No defect was found in either piece.

### Onto the reviewed kernel, and the seam review's fixes

Branch `fix/seam-and-engines-review`, from `8e6d4d5` (Work item 5's review fixes). The nine commits
`8d06d8a..merge/host-contracts` were cherry-picked in order, keeping their messages (`f680e7f` to `3f87eec`).

- Conflicts, each against Work item 5's catalog of kinds, which the client now takes:
  - `ReaderComposition.swift`: the seam's `init(mount:plugins:settings:preferencesURL:…)` with no link or connector,
    importing `ReaderCore` and `RemoteHostContracts`; `link.kinds = kinds` went, and `relay.link` mounts
    `RemoteSessionFeature(link:kinds:)`.
  - `ReaderRemoteLink.swift`: the seam's file; the link lost `kinds`, and `RemoteSessionFeature` holds the catalog as a
    constant and makes `RelayRemoteClient(kinds:host:progress:)`.
  - `RelayRemoteClient.swift`: `init(kinds:host:cacheRoot:…)`, keeping item 5's `modifiedAt` and `kind` on each
    listed file.
  - `ReaderWindow.swift`, `RelayBarComposition.swift`: `ReaderSession(mount:plugins:storage:settings:)` with
    `RelayBarComposition.readerPlugins`.
  - Tests: `ReaderTestHost`'s convenience init has both `plugins:` (item 5) and `host:`/`offer:` (the seam); the
    seam's tests gained `kinds: BuiltInKinds.catalog`; `ViewerAnswersGoldenTests` uses `SessionDoubles()` in place of
    `FixedRemoteSession(PartialRemoteSession())`; `BuiltInListing.swift` imports `RemoteHostContracts`.
  - This record merged without conflict, in work-item order.
- After the nine: RelayBar's tests 511 and the mobile app's 435 pass, warnings as errors; parity 0 rows to fix.

Each finding of the seam review, with its commit:

1. **A deleted file came back in the grid** (`238031f`). Reproduced first: `RemoteListingsTests` has a document's
   resources read a listing asked for before a delete, which put the deleted file back into the tree's grid. The
   store (`RemoteListings`) now keeps, per folder, the newest listing with when it was asked and made, each tree's
   shown listing, and each removal with its date. A listing asked before a newer one never replaces it; one asked
   before a removal does not bring the removed file back; each tree shows only what it loaded itself, so another
   writer neither changes its grid nor sends it a change. One test per writer: the client's renewal, a document's
   resources, the transfer relist, and another tree.
2. **The English-sentence match** (`4158804`). A missing remote path is `RemoteFileError.notFound`, with the same
   words; the broker answers it by type. Test: `NoPythonHostTests.testAMissingResourceIsKnownByItsKindNotItsWords`.
3. **Idle masters** (`87d196b`). Releasing a held master trims idle ones back to the limit (eight), not seven; a
   new master still makes room for itself. Tests: `testReleasingAHeldMasterTrimsBackToTheLimitAndNoFurther` (fails on
   the old code) and, at the broker, `testAFetchHoldsItsConnectionAcrossItsStepsWhileAnotherHostIsCalled`: a fetch's
   stat, size check and copy run as one held call while another host's call opens a master.
4. Declined items, now done:
   - `loadPath` → `statFile` (`4179e4b`): the same listing and checks, nil for a folder.
   - `prepareOriginal` folded into `download(…maximumBytes:)` (`9bad713`): the broker checks the one-component name
     and the size, makes the 0700 folder and removes it on failure, before the copy; the seven test services lost
     their second copy method. `ReaderSessionTests` checks the folder is removed.
   - Timeout and slot layers (`4366878`): `RemoteCallGate` holds the client's lanes and its deadline; `RemoteGate`,
     `within` and `ReplyRace` are gone. Every deadline (the 75-second listing, the default call deadline, none for a
     transfer or the catalog) and the broker's four-call limit and its message are unchanged; the broker's process
     timeouts stay, as they bound SSH, not the reader. Test: time queued in a lane does not count toward a deadline.
   - Repeated checks on values RelayBar made (`790501e`): the folder tree's own `validPath` went; its check that a
     load stays inside the tree stays. Kept: the broker's `validPath` on a listing (`--check-remote-files` passes a
     folder typed on the command line) and the client's check of `home` (a host's answer). A path with a newline
     inside a tree's root now gets the client's sentence, "Choose a saved host and enter an absolute remote folder
     path."; no interface reaches it, as the store checks first.
   - Typed errors (`2245664`): the six contracts are `throws(HostError)`. The broker wraps everything it lets across
     (`HostError.across`): its own refusals as they are, a cancellation as the reason `cancelled`, anything else
     with its `localizedDescription`, the words a person read before. The client returns a refusal as
     `Result<_, HostError>` and turns `cancelled` back into `CancellationError` (or "Remote change was
     interrupted…" for a change, as before). The four casts in the client went, and `RemoteFilesCheck`'s. Four
     stay, each on an error that reaches the store through the reader's own untyped layers (the folder tree,
     `ReaderRemoteAccess.perform`, a transfer's task), not across the seam: `LibraryStore.swift:975,980` (a folder
     that failed, by `resolvedFolder`), `:1106` (the same when opening a remote folder) and
     `LibraryStore+Transfers.swift:299` (a refused upload's reason). Test:
     `TypedRefusalTests.testACancelledCallReachesTheReaderAsItsOwnCancellationAndARefusalKeepsItsReason`.
5. **Wording** (`9053a85`). "RelayBar is closing.": a call refused with `ended` makes the link say RelayBar's words
   and tell the window, as the separate reader app did, in place of "Remote folders are unavailable. Retry in a
   moment."; a late word from an earlier session is ignored. The seven session keys carry one name, so the Plugins
   window reads "Needs RelaySession from relay.link" again. Tests:
   `RemoteCompositionTests.testASessionRelayBarEndsIsShownInRelayBarsWords`, `PreviewPluginTests`.
6. **Record corrections.** Made above in place: "Invalid remote location catalog." is raised nowhere (`35b161e`
   removed it). A damaged file of saved folders now loads none of them and says nothing; a record that fails a check
   is left out on its own. Eight casts remained, not two. Saved folders now load, and are kept, by the reader's rule
   (`f1496a9`, `RemoteFileRules.validPath`: at most 16 KiB, no `.` or `..`), the rule `recordOpen` already required,
   so only a file changed outside RelayBar holds one that fails it, and the reader could not open that folder;
   test `RemoteServerCatalogTests.testASavedFolderLoadsOnlyByTheReadersPathRule`. `reader.md` no longer lists a
   connecting state.

- A test that failed now and then: `PDFViewerTests.testAPDFLeftWhileTheOneBeforeWasHeldOverItIsNeverPictured` failed
  1 run in 6 at `8e6d4d5`, before any of this. A stack taken at the failure showed PDFKit's tile pool drawing B off
  the main thread with the view out of its window. The fix (`15715a8`) takes the view's room away once A's picture is
  taken; 15 runs, 0 failures. The commits before it each passed their own runs.

## Work item 5, first part: golden answers, ReaderCore and the built-in kinds

Branch `feat/reader-core`, from `1f25eb1`. Built from the ReaderCore design's sections 1 and 3 (steps 0 and 1) and its
risk notes R1, R6 and R7.

### Golden answers (design §3 step 0), recorded at `1f25eb1`

Each app has `ViewerAnswersGoldenTests` and a record in `Tests/Golden/viewer-answers.jsonl` (RelayBar 2,623 cases,
mobile 357). The test computes every answer live and compares it with the record line by line; `READER_GOLDEN_RECORD=1`
writes the record again. The record was written by the first commit, before any kind or format lookup changed, and
every later commit passes it unchanged.

- RelayBar asks about 59 names: every extension of `PreviewFileTypes`, none, `xyz`, `out`, and `JPG`, `Md` and `PDF` in
  capitals. Per name: format found by a scan and by browsing, viewer, image/video/media, symbol, chip, words, Type row,
  the type filters that include it, the tile's thumbnail source, file facts only, capture header, Rendered/Source
  switch, first tile chip, first-page tile, find, Refresh reloading the page, cache key by content, host comments,
  pairing as media with More Image Formats on and off, a host original's limit, its Settings kinds, its structured
  plugin and the missing-picture symbol in each place. Then for each of 15 settings (default; each of the seven
  Settings > Previews kinds off; PDF at 40 MiB; text at 1 MiB; More Image Formats, Notebook Preview, Table Preview,
  Prompt Search and Comments off) and each place (this Mac, a host, a host without Python 3): the registry kind and
  limit, the Settings limit, the preview kind, shows PDF, may render structured, the Show/Hide Details flag, the file
  view's place, reading progress, Comments button, page history, page tile, glyph tile, and "exceeds the viewing
  limit" and "has no preview" at 0, 11, 50, 150 and 600 MiB.
- Mobile asks per format: viewer, offline limit, HTML, Comments button, find bar, ready when opened, and its
  registration with More Image Formats on and off; per name (61): folder glyph with More Image Formats on and off,
  listed as a document, document, can follow, held faintly, reports ready, pairing, comment document; and for 5
  settings of the demo host (default; More Image Formats, Notebook Preview, Table Preview and HTML Scripts off for
  that host) the host realm's and the root's registration, the format a saved document reads as with no live realm,
  the plugin a document or image needs, and More Image Formats.
- Mobile reads only from hosts, so its record has no "this Mac" place.

To make each answer callable, the questions asked inline in a view or a store were moved, unchanged, into named
functions that the view or store now calls: `LibraryStore.infoFlag(for:)` (one place for Show/Hide Details' flag,
used by `showsInfo` and `toggleInfo`), `findsText(in:)`, `refreshReloadsPage(_:)`; `ReaderComposition`
`showsSourceSwitch`, `showsReadingProgress`, `showsCommentsButton`, `showsPageHistory`, `drawsPageTile`,
`drawsGlyphTile`, `firstTileChip`, `missingPictureSymbol`, `tileIsFirstPage`; `FileView.place(_:previews:)`;
`DetailsRail.captureHeader`; `ImageMetadataReader.readsFileFactsOnly`; `ImageRepository.thumbnailSource`;
`RelayRemoteClient.keysByContent`; mobile `ReaderScreen.takesComments`, `findsText`, `readyWhenOpened` and
`MobileComposition.savedFormat`. `ThumbnailCard` and mobile `FileKind` lost `private` so the tests reach them. The
view-builder switches that are a plain function of the viewer (the media stage's content, mobile's caption, bar,
Find menu and share preparation) are covered by the viewer answer and by `ViewerChoiceTests`. `ViewerChoiceTests`'
count of switch sites on the Mac went from 16 to 14: Show/Hide Details' two switches became one, and the kind words
read the catalog. The mobile count stays 11.

### ReaderCore (design §1)

`Packages/AppComposition/Sources/ReaderCore`, 11 files, 1,054 lines, with `ReaderCoreTests` (decoding of old kind
names, catalog lookups, a contribution living exactly as long as its feature). Built by the shared package, RelayBar's
package and the mobile package (Swift 6 tools) with warnings as errors; the target enables strict concurrency
checking. Every contract of §1 is there: `FileKindID` and `ViewerID` with legacy decoding (values and dictionary
keys), `FileKindDefinition`, `KindCatalog`, `FileViewerDefinition` with capabilities, presentation, readiness, held
drawing, rail, limits, remote policy and tiles, `ViewerSession`, `ViewerFile`, `ViewerFileAccess`, `ViewerPhase`,
`OutlineModel`, `HeldPicture`, `ViewerContext`, `ViewerViewContribution`, `ViewerChrome`, the page tool
(`PageToolContribution`, `PageTool`, `PageToolHost`, `CommentAnchoring`, `LeaveGuard`, `ToolMenuItem`,
`TypingField`), the file action (`FileActionContribution`, `FileActionContext`, `FileActionHost`, `KeyShortcut`,
`FileActionPlacement`, and `FileActionRegistry` answering a place's items in order), the search text source, the
details section, `ReaderExtension`, `ReaderPlugin`, `PreviewSetting`, `ReaderPlace`, `ReaderKeys`, and the check and
gallery board contributions.

Where this differs from the design, and why:

- **Contributions (R1).** `feat/plugin-kernel` had no commits when this was built, so ReaderCore's keys conform to
  `ReaderContributionKey` and are collected by `ReaderContributions`, both in `ReaderContributions.swift` and nowhere
  else. The collector keeps an entry while its feature runs and refuses a second entry of one id, as §0 asks. When the
  kernel lands, that file becomes a thin alias of its key and port.
- **`KindCatalog` is an immutable `Sendable` class, not a `@MainActor` `ObservableObject`.** `PhotoFormat` is asked
  from listing and scanning work off the main actor, so the catalog must answer from any thread. A catalog that
  follows runtime contributions is made from `ReaderContributions.entries`.
- **`FileKindDefinition.title`** is added: mobile's registrations have titles ("Json", "PDF") that are neither a
  Settings row nor the Type row.
- **`ViewerContext.find` is `any ViewerFindHost`**, a one-method protocol, because the shared `FindController` (§6.1)
  is a later piece; that controller will conform to it.
- **`ReaderLink` is named `ViewerLink`**: mobile already has a `ReaderLink` type.
- **`ReaderPlugin` and every contribution are `Sendable`** with `@MainActor @Sendable` closures, which the Swift 6
  mobile target needs for a list of plugins kept as a constant (found by the mobile test-only plugin).
- **Strict concurrency (R6).** The shared package's tools version (5.9) cannot set the Swift 6 language mode on one
  target, so ReaderCore enables strict concurrency checking; the mobile package's Swift 6 test target compiles against
  it, which is where the `Sendable` gap above showed.
- The built-in viewers' `makeSession` throws "not on the stage yet": sessions are §3 step 2, a later piece.

### Built-in kinds (design §3 step 1)

`ReaderKit/Models/BuiltInKinds.swift` and `MobileCore/BuiltInKinds.swift` declare each app's kinds, viewers and
built-in extensions (RelayBar's carry the Settings > Previews rows; mobile's notebook and table extensions carry
Notebook Preview and Table Preview). `PhotoFormat` reads its viewer, symbol, scan and browse decisions from the catalog
and gains `kind` and `definition`; `PhotoItem.kind`, the kind chip and words and the type filter read the catalog.
Mobile `Format` reads its viewer, registration (extensions, title, limit) and offline limit from the catalog.
`ReaderViewer` is read from the kind's `ViewerID`. `BuiltInKindsTests` in each app holds each declaration to the live
answers (capabilities against find, Refresh, progress, Comments, history and Rendered/Source; presentation, held
drawing, readiness, rail, tiles and chip on the Mac; find, Comments, readiness, held drawing, offline limit and player
fetch on mobile; each kind's folder glyph against mobile's folder rows), checks RelayBar's declared Settings rows
against `ReaderComposition.descriptors`, and reads saved data: every `PhotoFormat` value as written by build 44 reads
as its kind; a `reader-preferences.json` of build 44's shape with a choice for all seven kinds opens with every choice
and unchanged; every mobile format name is its kind. Mobile writes no kind name to disk.

R7: `ReaderPreferenceDocument.validate()` now keeps a Settings > Previews choice for a kind this build does not have,
instead of refusing the whole document; a known kind's choice is still checked. Tested with a document holding such a
choice, which loads and keeps it through a save.

### Test-only plugin (design §8.5, amendment A2)

`SampleKindPlugin` in each app's tests declares the kind `test-sample-kind` (extension `smpl`) as its extension's
static kind and through a feature contributing it to `ReaderContributions`. The catalog of the built-in extensions
plus the plugin answers it, takes nothing else, and the built-in catalog does not have it; the contributed kind leaves
with its feature; and a scan of each app's `Sources` finds no file naming the plugin, its kind or its extension. It is
the start of the acceptance plugin: its page tool, file action and search source join it as those contracts get their
hosts in later pieces.

### Counts

Production Swift lines at `1f25eb1` and now: RelayBar 36,230 → 36,407; mobile 12,217 → 12,326; shared 12,208 →
13,262 (ReaderCore 1,054). Nothing a person can see or do changed; no `ux-parity.md` row changed.

### Checks run

- `./scripts/test.sh all`, exit 0, no failures: the shared package's bundles (ReaderCoreTests 5, MarkdownRenderingTests
  59 with 2 skipped, DocumentReviewTests 40, and the rest), RelayBar's runs of 431 (38 skipped), 492 (17 skipped) and
  108 (2 skipped) tests, and the mobile package's 48 and 117 tests (113 before this piece, plus its four
  `BuiltInKindsTests`). Both golden tests and both test-only plugins passed. Skips are the opt-in suites that need a
  live host or a display, as before this piece.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 shared fixture cases, 61 ledger
  rows, 0 to fix.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched. Every answer is held by the golden records and tests, not by a
look at the reader on screen; the reader on screen is unproven for this piece.

## Work item 5, review of the first part: fixes

An independent review of `1f25eb1..c3ff0e8` found gaps in the golden record, the contracts and the test-only plugin.
Each finding, where it is fixed, and what the record says now. Commits: `a974c4d` (E), `0f724b5` (A), `7b92185` (D),
then the contracts (B) and the mounted test-only plugin (C).

### Golden record (A)

New answers recorded in both apps' `viewer-answers.jsonl`:

- Mac: which sources library search reads a file's text from (`searchReads`, at 0, 1, 2 and 3 MiB, by place and under
  every configuration, so the PDF setting and Prompt Search's plugin show), and for an archived file, a companion and a
  file with a companion; the readiness each viewer reports (`readiness`), read from `FileView.readiness`, the function
  the stage now uses; and which picture the content swap holds (`heldPicture`), read from `FileView.heldPicture(for:)`.
- Mobile: the captions image, which reader bar controls show, whether the outline is offered (by HTML, entries and
  source), what a share hands over, whether the gallery shows a picture, whether Prompt Search records a prompt,
  whether a file is read for the player, and the folder tile with More Image Formats on and off. Each is a function
  the screen now calls (`ReaderScreen.captionsImage`, `barControl`, `offersOutline`, `sharedFile`,
  `MobileGallery.showsPicture`, `PromptSearchFeature.recordsPrompt`, `Reader.readsForPlayer`, `FolderTile`), so the
  record and the screen read one answer.
- `BuiltInKindsTests` in each app now checks each viewer's declared limits, fetch, cache key and tiles against the
  app: the Mac's held drawing and readiness against `FileView`, the fetch route by place, `exceedsViewingLimit` at
  several sizes against the declared `RemoteViewingLimit` (none for a host's image, which never exceeds it; the
  Settings limit for PDF; the renderer's own limit for a page; a fixed limit for video), and each kind's tiles;
  mobile's fetch, cache key, presentation, prompt recording, gallery picture and folder tile per kind.

The B1 record built every file as `.browsing`, so its "more-images off" rows showed WebP, HEIC, HEIF, GIF, TIFF, TIF
and BMP on the image stage, which RelayBar never does: with More Image Formats off the store shows such a file as
another file (`LibraryStore.displayed`). The test now lists each file through that same function. Against the B1
record, exactly those 21 lines changed (7 extensions × 3 places, config "more-images off"); `git diff 1f25eb1 HEAD`
shows `displayed` itself unchanged by B1, so the app's behaviour did not change, only the test's setup. Mobile's
existing lines did not change.

`ViewerChoiceTests` counts 14 switch sites on the Mac: 15 once the stage's readiness became a named answer, 14 once a
file's Settings kind is resolved by the catalog's one fallback function instead of a switch over its viewer.

### Saved data (E)

`validate()` again refuses a size limit at or below zero for every key, known to this build or not; only the upper
cap needs a known kind. Tested with 0 and −1 for `pdf`, `image` and a kind no build has.

### Kinds and the catalog (B, kinds; D)

- More Image Formats is a `KindAddition` its extension contributes to the image kind, not a flag on the kind. A file
  is listed with every addition; `KindCatalog.resolve` is the one function deciding what it is shown as: an addition
  that is off first, then a kind whose viewer is off falls back (PDF off → another file) until a viewer that is on.
- Kinds are static on the extension, read before any feature loads; the runtime key `ReaderKeys.FileKinds` is gone.
- `KindFacts` holds everything a file asks of its kind (viewer, group, media, scanned, symbol, glyph), made once per
  kind and addition. `PhotoItem` stores its facts from listing (`kind` reads them; `format` is derived once, while the
  places that switch over the closed list remain); mobile `ReadDocument` stores its `kind`. The type filter, its
  counts, `isMedia`/`isImage`/`isVideo` and search's counts read the stored facts: no lookup per question, and the
  double and quadruple lookups the review named (`LibraryStore` counts and filter, `+Scans`, `PhotoQuery`) are gone.
  `catalog.groups` holds each kind's group.
- `ReaderComposition` builds its catalog from the plugins it is given and hands it to everything that lists files off
  the main actor: the scan walker and relist, `FileScanner`, `LocalFolderIndex`, the archive feature
  (`ArchiveService.load`), `RelayRemoteClient` (each session is opened with the catalog), host search results, quick
  open, the start page, companions; `ImageRepository` draws a tile from the kind the file was listed as. What still
  reads the built-in catalog in production: `PhotoFormat`'s own helpers, which only name built-in formats.
- R5 benchmark (`KindFactsBenchmarkTests`, 100,000 files, debug build, best of 3), stored facts against B1's way
  through the format's definition: listing 71 ms against 198 ms; type counts 42 ms against 174 ms; type filter 23 ms
  against 38 ms; media test 30 ms against 39 ms. The test fails if the stored way is slower.

### Contracts (B)

Each contract can now express today's feature, proven by an adapter in the tests that compiles against ReaderCore and
is checked against today's code, without a cast and without ReaderCore naming the feature; the features stay where
they are (`ContractAdapterTests` on the Mac, `MobileContractAdapterTests` on mobile):

- Search source: `SearchFile` carries archived and companion state, its companions and a group stamp;
  `SearchTextResult` keeps `isComplete`; `SearchTextAccess` reads bytes, text and a host's companion text through the
  app; a source may give a batch reader made once per search. Document text and Prompt Search are written as sources;
  their `reads` match today's features on the same files, and their text and completeness match today's reads,
  including an incomplete host read.
- Details section: content is blocks (prompt boxes, rows, files to open, disclosures) with an optional Copy text, read
  from `FileMetadata`, which the app's metadata helper fills once per file. Generation (JSON and embedded, with their
  titles) and Sidecar are written as sections.
- Page tool: a contribution draws its overlay, its top-row control (which can carry its own popover, as Comments
  does) and mobile sheets, each typed to the tool it made (`PageToolViews<Tool>`, `MadePageTool`). Comments on the
  Mac (button with list popover, editor overlay) and on mobile (editor and list sheets) are written as tools.
- File action: a confirmation asked before it runs and `FileActionContext.confirm` for one asked part way; a checked
  state; typed services reached through the feature that contributes the action, and a viewer's own sessions through
  `ViewerSessions<Session>`, which holds each for as long as its feature runs. `service<S>` is gone. Show Sidecar
  Files (checked), removing a saved host (asked first), Export (asked part way) and a viewer's own action are written
  and run.
- Check probe: `CheckFindProbe` opens the find bar, sets a query and reads its count and status; the Mac's
  `DocumentFind` is that probe as it stands, and the interface check's PDF row is written as a plugin's row.

### Test-only plugin mounted (C)

`ReaderComposition(plugins:)` and `MobileComposition(readerPlugins:)` are the reader's plugins input. Production
passes its own list (`RelayBarComposition.readerPlugins`, `MobileComposition.readerPlugins`); tests mount
`SampleKindPlugin` through the same input (`TestPluginMountTests` in each app). On the Mac a `notes.smpl` in a library
is listed as the plugin's kind with its chip (SMPL), words (SMPL sample), symbol and glyph, and is counted as a
document; without the plugin it is another file. On mobile a host's `notes.smpl` gets the plugin's glyph through the
reader's `kind(of:)`, the function folder rows call. Each test fails if a production source names the plugin.

Expected failures, each for a later piece, and no others:

- Mac `TestPluginMountTests`: the stage shows the file in the plugin's viewer (`XCTExpectFailure`), Task 120 stage
  step 2 (design §3).
- Mobile `TestPluginMountTests`: opening the file reads it with the plugin's kind and viewer (`withKnownIssue`; today
  it says "No preview for this format"), Task 120 stage step 2 (design §3).

The plugin's earlier runtime-contributed kind is gone with the runtime key: kinds are static.

### Counts

Production Swift lines at `a974c4d` and now: RelayBar 36,409 → 36,550; mobile 12,326 → 12,402; shared 13,262 →
13,599 (ReaderCore 1,054 → 1,391). Nothing a person sees or does changed; no `ux-parity.md` row changed.

### Checks run

- `./scripts/test.sh all` with warnings as errors, after each item: exit 0. Last run: shared 48 (Swift Testing) and
  108 (XCTest, 2 skipped), RelayBar 431 (38 skipped), ReaderKit 499 (17 skipped), mobile 121 in 3 suites with 1
  known issue (the stage step above). The Mac expected failure is recorded as `Expected failure` in
  `TestPluginMountTests` and counts as no failure. Both golden tests passed after every commit.
- `./scripts/test.sh parity`: 61 rows, 0 to fix; 2 definitions, 36/36 fixture cases.
- Release build of RelayBar (`xcodebuild … -configuration Release -destination "generic/platform=macOS"
  CODE_SIGNING_ALLOWED=NO build`) and the mobile app against the iOS Simulator SDK: both `BUILD SUCCEEDED`.
- `git diff --check`: clean.

Unproven here: the installed app, the interface check, the mobile UI tests on a simulator and a device, and the live
host. None was run, as this part changes nothing a person sees; the owner's install and interface check cover them.

## Work item 7: shared engines (6.1, 6.3 to 6.6, 6.8 and the small helpers)

Branch `refactor/shared-engines`, from `c3ff0e8`. Built from the ReaderCore design's section 6 in its move order. The
comments controller (6.2) is left to the piece that builds §4's hosts, as the design orders; 6.7 is the
`ViewerFileAccess` contract of item 5 and has no shared code. What each engine now does, and the differences each app
keeps as a parameter, are in [Composition](../system-specs/shared/composition.md#shared-engines).

### What moved, and what stays in each app

- **6.5 Search text** (`PreviewSupport/KeyedSearchTextCache.swift`). RelayBar's cache made generic over its key; RelayBar
  keeps `SearchTextCache` as its name for the file-id cache, as its test files import both modules. The mobile
  `IndexedBody` keeps only its saved shape; a test reads a file in the shape build 44 wrote. The mobile index keeps
  texts uncompressed (`compact: false`): compressed, its name-query median rose from about 60 ms to 105–110 ms and
  failed `FileSearchPerformanceTests`; uncompressed it measured 48 ms (names) and 46 ms (texts) against 100 ms and
  300 ms targets. On the working branch the shared cache is `dcf99a3`, which on its own compresses the mobile texts and
  fails `FileSearchPerformanceTests`; `f2b05f2`, two commits later, keeps them uncompressed and passes (corrected in
  the review fixes below: this line first cited `e12cbb5` and `b9b90dd`, which are not on the branch).
- **6.6 Image details** (`PreviewSupport/ImageFileDetails.swift`). `ImageMetadataReader`, the prompt search, the remote
  client's companion texts and the mobile reader read size, camera fields and companions through it.
- **6.8 Website probe** (`PreviewSupport/HTTPServiceProbe.swift`). RelayBar's loopback probe and the mobile title fetch;
  the mobile fetch now also refuses cookies, cache and stored credentials and awaits its session's teardown, which
  nothing on screen shows. The test server moved to `CompositionFixtures`.
- **Helpers.** `ContentDigest.sha256Hex` replaced six copies; `AsyncSemaphore` replaced RelayBar's decode slots, its
  video readers' and probes' slots, the mobile thumbnail slots and the web route pool's turn. Not replaced, as they are
  not the same thing: the remote client's priority-ordered read slots, the mobile preview slots (cancellable waiters)
  and local root access (a count of holders). The remote path and name rules moved to `DocumentReview`;
  `RemoteFileProtocol` now depends on `DocumentReview` (a merge note for `refactor/host-contracts`, which moves that
  target). The mobile listing now refuses a name over 4,096 bytes and review paths over 16,384 bytes, as RelayBar's
  wire already did.
- **6.1 Find** (`DocumentReview/FindController.swift`). One state and request-token engine with `Rules` for the
  differences. RelayBar's `DocumentFind` keeps the viewer on show, its library marks and revealing the source; the
  mobile `ReaderFind` is the shared controller with its page scripts. The mobile count is now optional, read as 0 in
  its views, so its bar looks as before. Not built as the design listed: the reveal-source hook stays in RelayBar, the
  only app with a source view to reveal.
- **6.3 Page builder** (`DocumentReview/DocumentPageBuilder.swift`). Both apps' Markdown, HTML, JSON, text, notebook
  and table pages; `DocumentHTML` keeps RelayBar's 10 MiB check, its palette words and its public names, which its
  tests call. Reading bytes as text and the messages stay each app's. The design's `build(bytes:ext:kind:options)`
  takes the text as well and no extension: RelayBar maps the extension to a kind (the shared file types live in
  `PreviewSupport`, which `DocumentReview` does not import), the mobile app its format.
- **6.4 Scheme handler** (`DocumentReview/DocumentSchemeHandler.swift`). The task map, stopping and
  cancelling, a failure hook, `SchemePolicy` (scheme, headers, meta policy, budget, response) and
  `DocumentResourceSource`. As first built, the request check and the budget stayed in each app and the policy's
  budget was read by nothing; the review fixes below moved both into the handler. RelayBar's renderer answers through a subclass that holds it weakly, in place of its weak
  wrapper; the mobile handler is a subclass with the same initializer. Each app's content security policy is
  unchanged, byte for byte.

### Counts

Production Swift lines at `c3ff0e8` and now: RelayBar 36,407 → 35,916; mobile 12,326 → 12,222; shared 13,262 → 14,377.
The shared copies are longer than either app's because they carry both apps' rules and their comments.

### Checks run

- `./scripts/test.sh all`, exit 0, no failures: CompositionTests 124 (2 skipped), DocumentReviewTests 51,
  MarkdownRenderingTests 59 (2 skipped), ReaderCoreTests 5, RelayBar's 492 (17 skipped) and 431 (38 skipped), the
  mobile package's 119 and 48 Swift tests and 6 XCTest cases. New shared tests: `SearchTextCacheTests` (6),
  `ImageFileDetailsTests` (4), `HTTPServiceProbeTests` (3), `SharedUtilityTests`, `RemotePathRuleTests`,
  `FindControllerTests` (4), `DocumentPageBuilderTests` (3), `DocumentSchemeHandlerTests` (2). No existing test was
  changed; both golden records are unchanged and their tests passed.
- `FileSearchPerformanceTests` run twice with nothing else building: medians 48 ms and 49 ms (names, target 100 ms),
  46 ms twice (texts, target 300 ms).
- `READER_SNAPSHOT_DIR` set for `SearchSnapshotTests`, `JSONDocumentTests` and `PDFViewerTests/testPictureAPDF`: 9 tests
  passed off screen; the find-in-document and page-marks pictures, light and dark, show the count "1 of 2", the
  current match, the other match and the library mark as before.
- `./scripts/test.sh parity`, exit 0: 2 definitions outside AppComposition, 36/36 fixture cases, 61 rows, 0 to fix.
- RelayBar Release build (`CODE_SIGNING_ALLOWED=NO`) and the mobile app for the iOS Simulator SDK: both succeeded.
- `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed and no live host was used. The find bar, the
pages, the scheme's answers and the website labels on screen in either app are unproven for this piece; the mobile app
was built, not run.

### The engines review's fixes

On `fix/seam-and-engines-review`, after the seam's fixes above.

1. **Scheme budget and resource source** (`bcac30a`). `DocumentSchemeHandler` now holds the app's `SchemePolicy`. It
   checks each request against the page's source (scheme, source host, no user, password or port, GET, and a path the
   source accepts through `DocumentResourceSource.path(of:)`), and reads every file through the source within
   `policy.budget`: a file asked for again counts once, a read may take no more than the bytes left, a new page
   (`beginPage()`) starts afresh. Gone: RelayBar's count and 64 MiB guards in `DocumentResources.data` and its request
   check in `DocumentRenderer`, and the mobile `DocumentScheme.response` with its count and byte checks. RelayBar's
   document read before the page is shown goes through the same budget, as it did. Kept as they were: each app's
   limits (128 files, 64 MiB), headers, status codes and content security policy. The mobile Markdown page, which had
   no budget, keeps none (`MobileScheme.markdownPolicy`). The refusal for an over-budget request is now the shared
   `PageBudgetExceeded` in both apps (the mobile app's was `URLError(.dataLengthExceedsMaximum)`); WebKit fails the
   request either way and neither app shows it. Tests: `DocumentSchemeHandlerTests.testThePolicysBudgetIsWhatLimitsAPage`
   (the same requests pass or fail as each budget says), `testARequestIsCheckedAgainstThePagesSourceBeforeItIsRead`,
   RelayBar's `SchemePolicyTests` and the mobile `theMobileSchemeKeepsItsPolicyAndPlainAnswers` (policy, headers and
   answers byte for byte).
2. **Find** (`752bc0a`). RelayBar's rule runs WebKit's own find only while the page has the bar. Test:
   `DocumentFindRulesTests`, which fails with the rule left open.
3. **Mobile speed** (`3739b43`, `ec1c42f`). Each document's text is folded in the task that read it. Test:
   `FileSearchPerformanceTests.testFileSearchAnswersQuicklyWhileTheFirstIndexReadsText` queries every few milliseconds
   while the first index reads sixteen 2 MiB documents; 90% of queries must take under 50 ms. Fixed: slowest 15–22 ms
   over six runs. Old code: 90th percentile 83 ms, failed.
4. **RelayBar speed** (`64f304c`). The page text for a library mark's line is decoded in a detached task again.
5. **Record.** Corrected above: the commits cited, and the shared cache's first commit failing the speed test on its
   own. `FileSearch.swift`'s comment now says the texts are kept uncompressed. Still untested, as before this piece: the
   mobile title fetch and `enrichmentCountsFileBytes`.

### Checks run on the branch

- `./scripts/test.sh all`: every package passed except one mobile Swift Testing test,
  `breadthFirstResumeAndDeferredSearch`, which missed its 3-second wait. RelayBar 523 (17 skipped) and 439 (38
  skipped), Composition 121 (2 skipped), mobile 124 Swift tests and 7 XCTest cases. During this run another session ran
  the mobile suite 50 times beside eight `yes` processes, at a load average of 28 to 49. The same test fails 2 times in
  14 in that session's tree, which has none of these changes. Alternating six runs with and six without the new
  speed test under that load, it failed in 2 with and 1 without, together with `listingYieldsToForegroundPage`, which
  that session also sees, so it does not come from these changes: under eight busy cores the index's background walk
  misses the test's 3-second wait. `webKitAssetCallbacksAndStop` missed its 2-second wait once in a full run under the
  same load and passed 15 times out of 15 on its own. Once the load ended, `./scripts/test.sh mobile` passed twice
  (124 Swift tests, 7 XCTest cases). Both deadline tests are left as they are for the session reproducing them.
- `./scripts/test.sh parity`: 0 rows to fix. RelayBar Release build and the mobile app for the iOS Simulator: succeeded.
  `git diff --check` clean.

Not exercised in a running app: nothing was launched or installed. The scheme's answers to a real WebKit page, the
find bar over a PDF, "RelayBar is closing." and the Plugins window's wording on screen are unproven.

## Items 4 and 7: second round of review fixes

On `fix/seam-and-engines-review-2`, from `fix/seam-and-engines-review`. "Before" means `8e6d4d5`.

- **S1, mobile speed test** (`90811c1`). Found: the test asserted a wall-clock 90th percentile, which a loaded Mac can
  fail at random. Changed: `NameIndex` takes its folding step as a parameter (default: the same folding as before).
  `FileSearchPerformanceTests.testANameQueryIsAnsweredWhileADocumentIsBeingFolded` passes a fold that blocks its
  thread on a gate, waits until the fold is reached, sends a name query with the gate closed and requires the answer
  (the hit and "Indexing…"); folding on the index would leave the query waiting until a 120-second guard. The timing
  is kept as a printed figure only (`testMeasureNameQueriesWhileTheFirstIndexReadsText`); one run on this Mac: 176
  queries during the first index, median 0.16 ms, 90th percentile 10.9 ms, slowest 21.2 ms.
- **S2, deadline tests** (`90811c1`). `breadthFirstResumeAndDeferredSearch` now waits for the fixture to say the paused
  folder was asked for (`SearchFixture.waitUntilListed`), and `webKitAssetCallbacksAndStop` for the task's own finish
  or failure callback (`AssetTask.done`); each has only a 60-second guard against a hang. Runs: see Checks below.
- **S3, a deleted file in a second window** (`5527d3b`). Found: the removal guarantee held within one tree only. A
  second window's load asked before a delete and landing after it brought the file back; and `RemoteListings.clear()`
  forgot removals. `clear()` runs only from the client's `shutdown()`, while windows can still be open. Also found: a
  Refresh in one window set the folder aside for every window, emptying another window's folder, a regression from
  before, where each tree kept its own listings. Changed: every load registers the time it was asked
  (`RemoteListings.asking`, settled when its flight lands or is cancelled); a removal is kept while any load of its
  folder asked before it is in flight, also across `clear()`; a removal evicted past the cap raises a floor below which
  no older listing is shown; Refresh sets aside only that window's listing. Tests, written failing first:
  `RemoteListingsTests.testADeletedFileStaysOutOfASecondWindowWhoseLoadWasInFlight`,
  `testRefreshingInOneWindowLeavesAnotherWindowsFolderShown`,
  `testARemovalHoldsAcrossClearingTheListingsWhileALoadIsInFlight`, `testARemovalIsForgottenOnlyOnceNoOlderLoadIsInFlight`.
- **S4, the budget's words.** Found: the spec said an over-budget page fails with "Page resources exceed 64 MiB.".
  `read` passes the smaller of the file's limit and the bytes left as the source's limit, so the source refuses first,
  in its own words. Changed: [Composition](../system-specs/shared/composition.md#shared-engines) names each source's
  words and calls the handler's sentence a backstop. No code changed.
- **S5, one gate** (`60e3725`). Changed: `RemoteCallGate.pass` is the one entry: it waits untimed for room in the lane,
  then races the call against the deadline on an injected clock. Kept: 75 seconds for a listing and the home folder,
  180 for other calls, none for transfers, two reads and one listing at once, and the broker's four calls. Tests on a
  `ManualClock`, with no sleeping: `RemoteCallGateTests` (both deadlines, queued time untimed, no deadline for a
  transfer).
- **S6, a ninth host** (`ea48ee0`). Before: with eight services and a call running, a ninth host was refused with
  "Remote viewer is busy. Retry shortly."; with no call running all eight were retired and the ninth was served. After
  the reorganisation a ninth started past the limit when every master was held. Now: an idle master is replaced (the
  least recently used), so a ninth is served while other work runs, a change a person can notice; with all eight held
  or starting the new host is refused in the same words with the reason `busy`, and nothing is started. Through the
  broker at most four calls run, so all eight held cannot arise there today. Tests on the real SSH session type with
  the fake `ssh`: `SFTPRemoteFileServiceTests.testWithEveryMasterHeldANewHostIsRefusedAsBusyAndServedOnceOneIsReleased`;
  through the broker: `ReaderHostLifecycleTests.testAHostTheSSHSessionHasNoRoomForIsRefusedAsBusy`.
- **S7, idle masters across steps** (`ea48ee0`).
  `SFTPRemoteFileServiceTests.testAFetchKeepsItsMasterAcrossItsStepsAndUnheldStepsReconnectAfterAnEviction`: a fetch
  holds its master across its steps while other hosts come and go, and an unheld master evicted between steps is
  connected again.
- **S8, "RelayBar is closing."** (`2f2f1bc`). Before: the words appeared at once when RelayBar stopped the broker, which
  told each open session it had ended; no call was needed. After the reorganisation they appeared only once a call
  was refused. Now: when RelayBar withdraws the session while the reader is not stopping, the link says "RelayBar is
  closing." at once. Test: `RemoteCompositionTests.testRelayBarWithdrawingTheSessionIsShownAtOnceInItsWords`.
- **S9, "Connecting…"** (`66d91ca`). Before: "Connecting…" was the link's message only while its first catalog probe ran,
  answered from RelayBar's own records in milliseconds; a person could see it only as the detail of a failure in that
  moment. With no session, "Remote folders are unavailable.". Now: the link says "Connecting…" while it waits for its
  session and "Remote folders are unavailable." when RelayBar offers none. Tests: the S8 test records the states
  (unavailable, connecting, connected); `testASessionRelayBarEndsIsShownInRelayBarsWords`.
- **S10, layers** (`e0f2be8`). Removed: `ComposedRemoteAccess` and `RemoteAccessFeature` (the session feature offers
  `RemoteAccess`, so each document read is its own work and drains before the client shuts down; the link answers the
  renderer); `validSource` in the client's `home`, `list`, `upload` and `download` (the source is RelayBar's own catalog
  value, built only in `RemoteFileBroker`; the path checks stay); `LocationRecord` (`RemoteLocation` is `Codable` with
  `openedAt`, same JSON keys). Not removed: the broker's ISO-8601 formatting (`RemoteFileBroker`, `modified`). It is the
  "Remote modified" text the image info panel shows for a host without Python, the same text build 44 showed, and the
  cache key's version for an entry with no fingerprint. The parse back to a date was already gone (`HostEntry.date`).
  Build 44's saved folders: `testHostsAndFoldersSavedByEarlierBuildsStillLoad`, with a folder saved without
  `openedAt`.
- **S11, untested shared behaviour** (`9e1c9cf`). `WebsiteTitleTests.aWebsiteTitleComesOnlyFromAWholeSuccessfulHTMLAnswer`
  (mobile, loopback fixture): a 2xx HTML title is named; a redirect is not followed; a 404, a non-HTML answer, a body
  cut short and a title carrying the app's user-agent token name nothing; the user agent is sent.
  `DocumentPageBuilderTests.testEnrichmentCountsTheFileBytesOnlyWhenAsked`: a Markdown file whose text is at the limit
  with a byte order mark is enriched when the text is counted (RelayBar) and plain when the file is (mobile). Both
  pin what the code did before; neither file changed since then.

### Checks run (second round)

- S2, mobile suite under load (`swift test` in `Apps/RelayBarMobile`, off screen, while the RelayBar Release build ran
  again and again beside it, load average 13 to 30). First set, 50 runs: 48 passed. Neither of S2's tests failed;
  the two failures were two other tests: `selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied` (its WebKit
  selection was not reported within a 6-second limit) and `switchingDataSaverChangesWhatItsPageNames` (`readers` and
  `search.files` reload once `files` offers again, after `settle`'s 50 ms quiet moment). One run of a second set also
  failed `testFileSearchRespondsAtTheNameAndDocumentLimits`, whose 100 ms median was wall-clock time (median 101 ms).
  Root cause in each: a wall-clock limit on work a loaded Mac delays; nothing in the product. Changed: the review
  test waits for the comments script's attach and then for the selection; the plugin test waits for every node the
  page names to load again, then settles and compares for equality as before; the limits test holds the same budgets
  to the processor time the process spends per query (54 ms and 52 ms median here) and prints the wall-clock time;
  the waits in `listingYieldsToForegroundPage`, `ReaderFindTests.until` and the service browser test keep only a
  60-second guard. Second set with these changes, 50 runs under the same load: 50 passed.
- RelayBar Release build: succeeded (20 times as the load above). Mobile app for the iOS Simulator: succeeded.
- `./scripts/test.sh all`, warnings as errors: passed. Transport 54 and 48 Swift tests; Composition 121 (2 skipped) and
  59 (2 skipped); RelayBar 441 (38 skipped) and 529 (17 skipped), with the one expected failure
  (`TestPluginMountTests`, the stage step); mobile 125 Swift tests with the one known issue (the same step) and 8
  XCTest cases; WebViewCheck passed. A first run had `RemoteCallGateTests.testTimeQueuedInALaneDoesNotCountTowardTheDeadline`
  fail once: the gate starts a call and its timer together, so the test saw the timer before the host double had
  recorded the call. The tests now also wait for the double's own record (`Silent.waitUntilAsked`); 10 runs of the
  suite on its own then passed. `./scripts/test.sh parity`: 0 rows to fix. Both `Tests/Golden/viewer-answers.jsonl`
  files unchanged. `git diff --check` clean.

Not exercised in a running app or against a live host: nothing was launched or installed and no real host was used.
"Connecting…", "RelayBar is closing.", the busy refusal for a ninth host, a second window's folder after a delete or
a Refresh, and a website title in the mobile service browser are proven only by tests.

