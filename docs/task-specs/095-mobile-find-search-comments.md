# Task 095: Find, text search, Quick Open matching and comments on iPhone and iPad

Status: Active
Depends on: Tasks 090 to 094
Ledger: [UX parity](../system-specs/shared/ux-parity.md)

## Outcome

What Frame gained in Tasks 090 to 094 is in the mobile app: find in the document being read, search that reaches the text of Markdown and plain-text files, the same forgiving name matching with recent files first, and comments on a passage saved in the same `.frame/comments` files on the host, so a comment made on the Mac shows on the iPad and the reverse. The rules live once, in the shared package.

## Other apps

- Frame: unchanged in behaviour; code it shares moves to the shared package.
- RelayBar: no change. Its Remote Files is a file manager that hands documents to Frame, its Markdown preview may not carry scripts or handlers, and it has no library search. The ledger says so in each row.

## Delivery Boundary

Included: `Apps/RelayBarMobile`; moving Frame's find script, comment script, comments file format, anchoring and line mapping, and the reserved-folder rule into `Packages/AppComposition`; write operations in `Packages/RelayTransport`'s SFTP client; the ledger, the system specs and build numbers as needed; one hardening of Frame's quit.

Excluded: running commands on the host from the mobile app; comments on images and video; replies written in the app; search inside HTML, JSON or code; an App Store or TestFlight release.

## Work

1. **One definition.** The find and marking script, the comments script, the comments file model and JSON reader, quote anchoring and line mapping, and the `.frame` rule move from `FrameKit` into the shared package with their tests, and Frame uses them from there with no change a person can notice. Shared fixture cases cover the comments file round trip and anchoring, run by the Mac and mobile tests.
2. **Reserved folder.** The mobile app never lists, counts, indexes or searches `.frame`, as Frame does. RelayBar's Remote Files keeps showing it under Show, because a file manager must be able to reveal and remove it.
3. **Find in the document.** The reader finds text in rendered Markdown, Source, text, JSON and HTML documents with a match count, next and previous, and every match marked. Find is in the reader's menu, and Command-F, Command-G and Command-Shift-G work with a hardware keyboard. Use the system's find interaction where it gives all of that; otherwise the shared script and a bar in the app's style.
4. **Text search.** File Search also finds Markdown and plain-text files by their content, under the shared rule: every word in the name, path and text taken together. The app keeps a bounded text index beside its name index, for the same folders: files of at most 2 MiB, at most 2,000 files and 32 MiB per host, newest first, read four at a time and giving way to whatever the person is reading, saved on the device per profile and host key, and re-read only when a file's size or time changes. A text result shows the first matching line. Opening it shows the document scrolled to the match with the words marked until the search is cleared. The search says how much is indexed while indexing runs and when a limit stopped it.
5. **Name matching and recents.** File Search adopts the letters-in-order rule and ordering that Quick Open uses on the Mac, with the matched letters emphasised, and shows the files last read on that host when the field is empty. Command-O with a hardware keyboard goes to File Search.
6. **Comments.** In the reader, selecting text offers Comment in the edit menu. It opens an editor with the quote and a multi-line field. Commented passages are marked; tapping one shows its comment. A comments control in the reader shows the number open and lists each comment with its quote, body, time, replies and state; each can be edited, resolved or reopened, and deleted; resolved comments are collapsed; Copy All and Share give the same Markdown as on the Mac. "Passage changed", "Comments file can't be read" and the 2,000-character limit behave as on the Mac. The layout suits iPhone (sheets) and iPad (popovers) and follows the app's existing screens.
7. **Saving on the host.** The SFTP client gains what a save needs: create a directory, open for exclusive creation, write, sync where the server offers it, rename over the old file, and remove the temporary file. The app uses them only to write `<document's folder>/.frame/comments/<file name>.json`: it refuses any other path, refuses when `.frame` or `comments` is a symbolic link, writes a temporary file beside the target and renames it, and before renaming checks that the file in place still has the size and time it read. When it does not, the app reads the file again, applies its one change by id and tries once more. A file it cannot read as version 1 is never overwritten. New directories are private to the account. The app reads the comments file again when the document reloads, when the app returns to the foreground and every fifteen seconds while the reader is in front.
8. **Frame's quit.** Frame's quit waits for its cleanup with no limit, and a running Frame ignored two quit requests during an install with no record of why. Frame logs the duration of each cleanup step, and when cleanup has not finished ten seconds after everything was cancelled it logs the step it is waiting on and quits. Quit proceeds while the palette, the find bar, a comment editor or a comments list is open.
9. **Tests and records.** Transport tests for each new SFTP operation against the test server, including refusals. Mobile tests for the reserved folder, find, the text index and its bounds and resumption, the search rule and emphasis, recents, comments from selection to file bytes, the conflict retry, the unreadable-file rule and the path refusals. The mobile gallery is regenerated for every changed or new screen and looked at on iPhone and iPad sizes, light and dark. The ledger rows for find, text search, name matching, comments and the reserved folder are brought to `Same`, or to `Different on purpose` with the reason. Update the mobile, transport, security and Frame system specs and the unreleased notes.

## Acceptance

- A comment made in Frame on a document of a linked host appears in the mobile reader on that document, marked on the same passage; a comment made on the iPad appears in Frame; an edit made on one side while the other saves is kept.
- In the reader, find reports the same number of matches for a phrase as Frame does on the same file.
- A word that occurs only in the body of a Markdown file in an indexed folder finds that file, with its line, and opening it shows the word marked.
- `rpmd` finds `report.md` on the phone as it does in Frame, with the letters emphasised.
- No save can write outside a document's comments file: tests cover another path, a traversal, a symbolic link at `.frame` and at `comments`, and a file changed since it was read.
- `.frame` appears in no folder screen, count, index or search result in the mobile app.
- Quitting Frame with a comment editor open ends the process within ten seconds.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix and no row resting at `Frame only`, the mobile app builds for the iOS SDK, and `git diff --check` is clean.

## Manual evidence

Selection, the edit menu, the keyboard shortcuts and the two-device comment round trip are checked by the owner on a device.
