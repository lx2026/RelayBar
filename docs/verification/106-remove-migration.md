# Task 106 verification

RelayBar no longer renames what the earlier two-app beta wrote, and no longer carries the earlier reader's data over at launch ([Task 106](../task-specs/archive/106-remove-migration.md)). What RelayBar 40 itself wrote keeps opening as it did; the parts of the read path that its data still needs were kept, and are listed under Kept for RelayBar 40's data.

## Acceptance

| Criterion | Evidence | State |
|---|---|---|
| A search of sources, tests and resources for the earlier app's name finds nothing, and the names check passes with no exceptions in code. | `ProductNameTests` passes. Its records are unchanged; its one entry outside records is `kept = ["frame-comments"]`, the comments `format` still read (below). A search outside the records finds that format and the ordinary word "Frame rate" only. | Met, with the one kept format |
| Comments, archive and the split view work on new and existing RelayBar data on this Mac and on a host with and without Python 3; a folder that holds comments only under the earlier name shows no comments and is left untouched. | `CommentsFileTests`, `ReservedFolderTests`, `ReviewAidsTests`, `CommentsSnapshotTests`, `ReaderRemoteHelperTests`, `NoPythonHostTests`, the mobile `ReviewWriteTests` and the loopback run. Comments under another folder name are neither read nor changed, also when a comment is then saved: `testCommentsUnderAnotherFolderNameAreNeitherReadNorChanged` (this Mac), `testCommentsUnderAnotherFolderNameOnAHostAreNeitherReadNorChanged` (the helper), `commentsUnderAnotherFolderNameAreNeitherReadNorChangedOverSFTP` (mobile). A comments file in the earlier `format` inside `.relaybar/comments/` is read and saved over: `testAFileInTheEarlierFormatIsReadAndTheNextChangeWritesTheCurrentOne`, `testACommentsFileInTheEarlierFormatIsReadAndSavedOver`. | Met |
| The full suites pass with warnings as errors, with the opt-in suites, the live host and the loopback check; the mobile app builds for the simulator and for a device. | See Commands. | Met |
| The installed app starts with the owner's existing recent folders, favourites and settings unchanged. | `RelayBar40DataTests` opens a preference document and a catalog in the form RelayBar 40 writes and finds every value and row, the recent folder listed and available; opening the document changes no byte of it, and a save keeps every key. `CatalogUpgradeTests` and `CatalogRelocationTests` stay. The installed app is under Installed app. | Met |

## Kept for RelayBar 40's data

The owner asked that nothing RelayBar 40 wrote stops opening. Three things on that path were kept although the spec listed them for removal:

- **Bookmark relocation in the catalog.** RelayBar 40's carry-over copied the earlier app's bookmarks into its catalog as they were; each is remade in the catalog's own form the first time it is used. A root not yet used since then, such as one hidden from Recents, still holds the earlier bookmark, so `ReaderCatalogStore.resolve` keeps finding its folder without a security scope and from the bookmark's record of its path. The log lines keep the category `carry-over`.
- **The earlier comments `format`.** RelayBar 40 renamed `.frame` folders to `.relaybar` in place and left the files inside as they were, so a file there that was not saved since still says `frame-comments`. Such a file is read on this Mac, by the helper on a host and in the mobile app, and its next save writes `relaybar-comments`. The earlier default `about` paragraph is no longer replaced at that save; it stays as the file has it. A file still under `.frame/` is not looked for.
- **`importedDocumentLayouts` in the preference document.** RelayBar 40 decodes the key as required, so a document without it would not open in RelayBar 40 again. The key is read and written as before and set in a new document; nothing reads it, and the layout import it guarded is gone.

What was removed reads only what the earlier app wrote: the import of display preferences from `UserDefaults` keys that no RelayBar build writes, the one-time layout import, the carry-over of preferences, plugin choices, defaults and catalog, the renaming of `.frame` folders, archive markers and records on this Mac and on hosts, the split view's earlier autosave key, and the app group entitlement.

## Signing

`./scripts/build-app.sh` builds and signs RelayBar 41 with no entitlements file; its strict deep signature check passes. `codesign -d --entitlements - .build/RelayBar.app` prints only the executable's path: the app has no entitlements. The release script's team is now a fixed value, the team in the signing identity.

## Output

The headless check from the built bundle against a live host, given the host's home folder:

```
list      passed 0.78 s   answered through the helper
upload    passed 0.47 s   4128 bytes
find      passed 0.06 s   listed
fetch     passed 0.28 s   bytes match
download  passed 0.08 s   bytes match
delete    passed 0.05 s   deleted
gone      passed 0.07 s   no longer listed
passed: 7 steps
exit=0
```

A host that does not resolve:

```
list failed in 0.01 s: the host did not answer (The host could not be found. Check the host address and network connection, then retry.)
exit=1
```

## Commands

Run on this commit's tree with `READER_HELPER_PYTHON` set to a Python 3.12 with Pillow, `RELAYBAR_SNAPSHOT_DIR` and `READER_SNAPSHOT_DIR` set to scratch folders, `RELAYBAR_BUILT_APP` set to the bundle below, and `RELAYBAR_LIVE_TEST=1 RELAYBAR_REMOTE_FILES_LIVE_TEST=1` with a live host and its home folder.

| Command | Result |
|---|---|
| `./scripts/build-app.sh` | Built and signed `.build/RelayBar.app`, build 41, warnings as errors; strict deep signature check passed. |
| `./scripts/test.sh all` | Exit 0. Script tests 21 passed. Transport 47 passed. Shared packages 151 run, 4 skipped (the composer and Markdown snapshot captures, run below, and the Markdown performance measurement, which needs its own sources). RelayBar 372 run, 15 skipped (the eight loopback tests, run by the next command, five opt-in performance claims, the disposable loopback transfer and the flexible tunnel test). Reader 354 run, 1 skipped (the local library probe, which needs a library of the owner's). Mobile 5 XCTest and 77 Swift Testing tests passed. |
| `COMPOSITION_SNAPSHOT_DIR=… MARKDOWN_SNAPSHOT_DIR=… swift test --package-path Packages/AppComposition --filter 'MarkdownSnapshotTests\|ComposerSnapshotTests'` | Exit 0; 10 composer and 4 Markdown images written. |
| `python3 scripts/verify-live-loopback.py` | Test exit 0; fixture removed, servers stopped, system SSH configuration unchanged. |
| The check against the live host and a host that does not resolve | As in Output above. |
| `./scripts/test.sh parity` | 39 rows, 0 to fix. |
| `xcodebuild … -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (Release) | Build succeeded. |
| `xcodebuild … -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` (Debug) | Build succeeded. |
| `git diff --check` | Clean. |

## Installed app

On 2026-12-07 at 23:12 RelayBar 2.0.0 (41) replaced build 40 in `/Applications` ([the install and its check](105-choose-a-host-folder-by-browsing.md#installed-app)). `--check-remote-files` from the installed copy passed its eight steps against a live host.

**The owner's data.** Counts and SHA-256 hashes were taken before the install and again with build 41 running, and every one is the same:

| What | Before and after |
|---|---|
| The reader's preference document | The same bytes |
| RelayBar's preference document, which holds the plugin choices | The same bytes |
| Catalog | 11 folders, 4 favourites, 2 opened marks, 4,405 folder baselines |
| Saved tunnels | 9, unchanged |
| Saved hosts for remote files | 1, unchanged |
| Recent hosts and recent remote folders | 2 and 3, unchanged |
| Recent folders the owner hid | 3, unchanged |

The signed app has no entitlements, and the log of its start holds no error from RelayBar's own subsystem. The done key the carry-over wrote is still in the defaults domain; nothing reads it.
