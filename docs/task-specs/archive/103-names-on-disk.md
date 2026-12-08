# Task 103 — RelayBar's names on disk

Status: Complete as built (RelayBar 2.0.0 (40), 2026-12-06): RelayBar's own names on disk stay; the renaming of earlier names was removed by [Task 106](../106-remove-migration.md)

## Outcome

Nothing RelayBar or the mobile app writes into a person's folders, onto a host or into its own defaults carries the earlier app's name. What an earlier build wrote there is moved to the new name where it stands, so every comment and every archive is still there.

## Delivery Boundary

Included: the shared comments file (`DocumentReview`), the reader's comment storage and archive, the remote helper and the broker's reserved-folder rules, the mobile app's comments and sample data, the split view's saved sizes, tests, system specs, the ledger and the names check.

Excluded: the carry-over of Task 099, which still names the earlier bundle identifier and app group it reads; the text inside a comments file that is not being saved; the earlier app's own containers.

A build older than this one (the published betas, a mobile app not yet updated) does not see comments or an archive after this build has moved them. The move is one way.

## Work

1. **New names.**

   | Earlier | New |
   |---|---|
   | `.frame/` beside a document, holding `comments/<file>.json` | `.relaybar/` |
   | comments `format` `frame-comments` | `relaybar-comments` |
   | `Archive/.frame-archive` with the text `Frame Archive 1` | `Archive/.relaybar-archive`, `RelayBar Archive 1` |
   | the archive record `.frame-asset.json` | `.relaybar-asset.json` |
   | on a host, `.frame-remote` with the text `Frame Remote Assets 1` | `.relaybar-remote`, `RelayBar Remote Assets 1` |
   | the staging folder `.frame-archive-<id>` | `.relaybar-archive-<id>` |
   | the split view's autosave name `Frame.Workspace.Sidebar.v2` | `Reader.Workspace.Sidebar.v2` |

   Version numbers and everything else in these formats stay as they are.

2. **One rule for what is already there.** Wherever the code looks for one of these, it looks for the new name first. If only the earlier name is there, it renames it in place to the new name, and for a marker writes the new text, then carries on with the new name. If the rename fails, it uses the item where it is and changes nothing else. If both are there, the new one is used and the earlier one is left alone. Nothing is copied and then deleted, and nothing is overwritten. Each language holds the earlier names in one table that only this rule reads: Swift for the reader and the mobile app, Python for the helper. The helper's renames keep its existing guards: inside the granted root, no symbolic link followed, never across folders.

3. **Comments.** The folder is renamed when a document's comments in it are read or saved. If both folders exist, a document's earlier file is moved into the new folder when the new folder has none for it. A file with either `format` is read; every save writes `relaybar-comments`. An `about` paragraph that is the earlier default word for word becomes the current default on the next save; any other is kept as written. `.relaybar` and `.frame`, in any case, are both reserved: never listed, searched, scanned, counted, opened as a document or offered as a library.

4. **Archive.** A folder is the reader's archive when it holds either marker with its own text. An earlier marker is renamed and rewritten when the archive is next used; an earlier record is renamed when it is read. The same on a host through the helper.

5. **Saved sizes.** The split view's stored sizes move to the new autosave name once, so the sidebar keeps its width.

6. **Log.** The Mac app logs each local move under the category `names` with the kind and the outcome, and no path.

7. **The check.** `ProductNameTests` allows an earlier on-disk name only in the two tables of item 2 and in tests; everywhere else in sources it fails. Its `kept` list is otherwise the carry-over's identifiers.

8. **Records.** The reader's module spec, the security boundaries, the ledger's comments and archive rows (the same change in RelayBar and the mobile app, in this task), the unreleased notes and a verification record.

## Acceptance

- A folder with comments under `.frame/comments/` shows the same comments. After the reader has read them the folder is `.relaybar/` and holds the same files byte for byte, and a save writes `relaybar-comments`. The same holds on a host through the helper and in the mobile app over SFTP.
- An archive made by an earlier build lists, restores and takes new items; afterwards its marker and the records it read carry the new names. The same holds on a host.
- A read-only folder with earlier names is read where it is: nothing changes and nothing fails.
- With both names present the new one is used and the earlier one is untouched.
- The sidebar keeps its width across the change.
- The names check passes with the shorter list.
- The suites with the opt-in switches, the live-host tests, parity and `git diff --check` pass. The installed app is tested as `AGENTS.md` says, and on the owner's data its log shows what was moved.
