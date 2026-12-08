# Task 113 — One Mac package, and the confirmed defects

Status: Proposed

## Outcome

The Mac app is one Swift package, the shared package no longer carries macOS 13 code, and the defects an audit of 2026-12-08 found and a second reading confirmed are fixed. This is the first of four reorganisation tasks the owner asked for on 2026-12-08 (113 to 116). Apart from the two fixes named under "What a person can notice", nothing a person can see or do changes.

## What the second reading found

The audit's claims were read against the source before this spec was written.

| Audit claim | Finding | In this task |
| --- | --- | --- |
| Paper Appearance says "standard macOS colours" on iPhone and iPad | Real, visible and read out by VoiceOver | Yes |
| Mobile splits paths on the character "/" | Partly: no escape, but a file whose name starts with a combining mark gets its comments stored in a different place by the mobile app than by the Mac, and an HTML page's image under such a name does not load | Yes |
| The details rail reads up to 32 companion files it never shows | Real; on a host without Python each is downloaded first | Yes |
| The broker regroups the whole listing for every preview | Real; cost not measured | Yes |
| Two `ls -la` per file when deleting on a host without Python | Real | Yes |
| The runtime keeps every port | Partly: the ports left behind are empty; about twelve small objects per host opened | Yes |
| The tunnel's control path check ignores OpenSSH's 17-byte suffix | Partly: the real path is 82 bytes against a limit of 86; only the message would differ | Yes |
| Mobile applies the palette twice | Real, no effect | Yes |
| The scan index keeps a second copy of the files | Partly: about 80 bytes a file; used by tests | No |
| The mobile test fixture can hang in `waitUntilExit()` | Unproven | With the shared fixture, item 6 |
| Building a feature twice leaks subscriptions | Not real: each is cancelled when its object is freed | No |
| Mobile find lacks optional chaining | Not real on iOS 27 | No |
| Mobile comments cast a number wrongly | Not real | No |
| Mobile's title probe lacks hardening | Not real: one request in a throwaway session | No |

Of the audit's "dead code", these are in use and stay: `prepareOriginal`, `HostAssetInput`, `HostSessionFailure`, `HostLocation.id`, the stored `Record` and `LocationRecord`, `loadPath`, `LibraryStore.rootFolder`, `FolderTreeBuilder`, `startPageShowsRemote`, `availableFilters`, `ReaderColors` and `ReaderPalette`. The audit counted 49 views with `@HouseTracking`; there are 43 declarations. Its estimate for this phase (1,100 to 1,400 production lines) rested on those items and will not be reached; the real number is recorded when the task is done.

## Delivery Boundary

Included: the fixes marked Yes; the reader's targets inside `Apps/RelayBar`; the records of the separate reader app in a new home; AppComposition at macOS 14; code with no production caller; shared test helpers.

Excluded: anything a later task changes on purpose (Tasks 114 to 116); `docs/screenshots/remote-files-preview.png`, which is a live website address and waits for the owner; the scan index's second array.

## What a person can notice

- Paper Appearance reads "Turn it off for standard system colours." in RelayBar and in the mobile app.
- A file whose name starts with a combining mark keeps its comments beside it, at the same place in both apps. A comments file the mobile app wrote for such a name at the old place is no longer found; no migration.

- In the mobile app, for a name that starts with a combining mark: an HTML page's images load, a page at the host root gets the right address, and a document at the host root takes comments. An image whose folder is spelled in a different Unicode form from the page's folder is refused, as RelayBar's reader already refuses it.

Every other item changes speed or nothing. The mobile app gets both fixes in this task.

Found by a review after the build and still open: for a remote file directly in the opened folder whose name starts with a combining mark, RelayBar's broker still compares paths by character, so comments, document statistics, archive and delete refuse it where the mobile app now accepts it. Work item 8 closed it in RelayBar and found a hole in the listing parser: a host could list a name of `../` followed by a combining mark and the delete check would have passed it. Work item 9 does the same for the mobile app and the transport.

## Work

Each numbered item is one or more commits, and `./scripts/test.sh all` passes after each.

1. **Defects.** Each with the test named in the verification record where one exists.
   - The Paper Appearance summary, its test, `house-style.md` and row 15.4 of `reader-behaviours.md`.
   - `CommentsFile.path(for:)` and the four mobile path checks split and compare on UTF-8 bytes.
   - The details rail reads the one companion it shows; `ImageMetadata.companions` goes.
   - The broker keeps a listing's grouping after first use.
   - The delete on a host without Python checks the group only when it has more than one member.
   - The runtime forgets a realm's ports when the mobile app removes the host.
   - The control path has its own limit, equal to the one the file session uses; the forwarded-socket limit stays 103.
   - Mobile applies the palette once.
2. **Prove the fold first.** On a scratch branch: Xcode resolves a local package that is the project's own folder and has an executable product named as the app, and the release build passes. If it does not, stop and report; the fold is not replaced by something else without the owner's word.
3. **Fold.** One commit: `ReaderKit`, `ReaderViews` and `ReaderKitTests` move with `git mv` to `Apps/RelayBar/Sources` and `Apps/RelayBar/Tests`, each keeping its name and its own compiler settings (Swift 5, no strict concurrency); the reader's manifest, resolved file and Makefile go; the Xcode project, `scripts/test.sh`, the root Makefile, the mobile fixture path, the 24 links in `ux-parity.md`, `README.md` and `build-and-release.md` follow. The compiler flags of the three targets are compared before and after and are the same.
4. **Records.** `Apps/Reader/docs` and `Apps/Reader/Scripts` move to `history/reader/` at the repository root, which keeps their relative links and stays off the website; the `ProductNameTests` allowlist, `README.md` and `verification.md` follow. `Apps/Reader` is gone.
5. **macOS 14 for AppComposition.** The platform, the one deprecated `onChange`, the two availability checks; then `HouseTracking`, `LegacyForm`, `usesObservation`, the 43 declarations and the test of the macOS 13 path, which no longer exists. `house-style.md`, `composition.md`, `application-shell.md` and `verification.md` follow.
6. **Test helpers, no assertion removed.** One OpenSSH fixture in `RelayTransport` that both transport and mobile tests use, with the termination-handler wait; the reader's tests use the shared quiet window where the pictures come out identical; one `waitUntil` per kind with each call's own time limit; lock boxes become the system lock.
7. **Code nothing calls.** Checked again at that commit, after Tasks 109 to 112: the `ReaderRemotePreviews-v1` purge, `RemoteFolderIndex.Node.count`, `RemoteFileEntry.id`, `RemoteLocation.key`; then whatever of the upload phases, `startHosts`, `ReaderShutdown.request(reply:)`, `treeFiles`, `folderChoices`, the selection counts, `RemoteFolderIndex.rows` and `RemoteScanSnapshot.photos` those tasks did not take into use. Code only tests call moves to test support with its assertions; an assertion goes only when the thing it asserts is gone, and each is listed in the verification record.
8. **The broker compares remote paths by byte**, as the reader and the mobile app do: the comments, document statistics, archive and delete checks in `RemoteFileBroker.swift` and `RemoteFileRules.validPath`. No check may accept a path it refused before except a name that starts with a combining mark inside the opened folder; two Unicode spellings of one root no longer count as equal. Tests for each check, with a name that starts with a combining mark, a root in the other Unicode form, `.`, `..`, an empty part and a trailing slash.
9. **The same in the mobile app and the transport**, found while building item 8: `SFTPClient` in RelayTransport refuses a name that contains "/" by character, which misses a "/" followed by a combining mark, the hole item 8 closed in RelayBar's listing parser; the mobile file search filters its hits by a character prefix; and `AssetCompanionNames.groups`, shared by both apps, groups two names that differ only in Unicode spelling. Each compares by byte, with tests that fail before, and no check accepts what it refused except a name that starts with a combining mark.
10. **The remaining cuts by character.** Found by the review of item 8. A root is cut off a path by character count where the result is shown or matched: Open Quickly, library search results, the start page, the search matcher; and in the local folder index and the scanner, where a local file whose name starts with a combining mark directly in the opened folder gets its namesake's relative path. The mobile search index is keyed by character, so two folders that differ only in Unicode spelling share an entry. Each cuts and keys by byte through the shared helper, with a test; the mobile index's saved shape changes only if nothing saved has to be read back, else it is rebuilt.

## Acceptance

- `./scripts/test.sh all` and `./scripts/test.sh parity` pass, twice in a row, and `ReaderKitTests` and `RelayBarTests` each pass alone, since they now share one process.
- The release build passes from Xcode and from the build script; the app bundle's contents are the same list of files as the build before, apart from the version.
- The interface check ([Task 107](107-the-app-checks-its-own-interface.md)) passes on the installed app, and no row of [reader-behaviours.md](../system-specs/shared/reader-behaviours.md) changes state.
- With Settings, the popover and the Plugins window open in the installed app, switching Paper Appearance recolours all three; pictures before and after.
- The verification record gives production and test line counts before and after, and the count of test assertions before and after.
- Installed as described under Local install, and the mobile app builds and passes its tests.
