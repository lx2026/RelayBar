# Task 093: Search and comments for libraries on a remote host

Status: Complete
Depends on: Task 091 (results list and matcher), Task 092 (comments file and storage interface)

## Outcome

A library opened through RelayBar is searched whole, by name and by Markdown and plain-text content, in one bounded search run on the host. Comments on its documents are read from and saved to the same `.frame/comments` files that local libraries use.

## Delivery Boundary

Included: additive bridge operations and a capability list (the wire stays version 7); RelayBar's broker and embedded helper with its Python tests; Frame's remote search and remote comment storage; the consent wording; the security, Frame and composition system specs; build numbers as needed.

Excluded: a wire version change; writing any file other than a document's comments file; search in RelayBar's own Remote Files; the mobile app; a search index kept on the host.

## Work

1. **Capabilities.** RelayBar’s catalog and its reply that opens a library list the optional operations it supports: `search` and `comments`. Frame offers a remote feature only when it is listed. With an older RelayBar the session works as before: search keeps Task 091's interim scope with the line "Update RelayBar to search the whole library", and remote documents have no comments.
2. **Host search.** One read-only helper run per query. It walks the library root without following symlinks; skips dot names, the managed Archive and the shared skipped-folder list; stops at 3,000 folders, 20,000 files, 64 MiB of text read or the helper's time limit; matches names and paths for every file and the text of Markdown and plain-text files up to 2 MiB each. It returns at most 200 hits, each with the fields a listing entry has, whether the name or the text matched, and for a text match the first matching line and its number, together with the counts covered and the reason if the search was incomplete. The helper folds case and diacritics by the shared matcher's rule, proven by running the shared fixture cases against both. A newer query cancels the job of an older one.
3. **Reading comments.** One helper run returns the text of a document's comments file, to 1 MiB, with its fingerprint, or reports that there is none.
4. **Saving comments.** The request names a document and carries the new text and the fingerprint Frame last read, or "none". The broker accepts it only for a primary document inside the session's root. The helper requires the document to exist, requires the text to be UTF-8 JSON of at most 1 MiB with the `frame-comments` format, creates `.frame/comments` through no-follow directory handles, writes a temporary file exclusively, syncs it, checks that the file in place still has the expected fingerprint, and renames. On a mismatch nothing is written and Frame reads the file again, applies its one change and tries once more. No path outside that one file can be written.
5. **Consent and promises.** The consent alert for a new link reads "view, comment on, archive and permanently delete". Existing links gain comment saving, which is narrower than the deletion they already allow; the security spec records that decision. The Frame spec's statement that there is no upload endpoint becomes: the only file Frame can write on the host is a document's comments file.
6. **Frame.** Remote search feeds the same results list. Image companion text stays limited to folders already listed. Remote comment storage sits behind Task 092's storage interface in a `remote/comments` feature that is withdrawn with the session; a failed save is reported and never retried on reconnect.
7. **Tests and records.** Python tests for the walk's bounds and skips, symlink and traversal refusal, the comments path rule, the conflict check and the size limits. Broker tests for both operations and their path rules. Wire tests against a peer without the capability list. Frame tests with remote fixtures for search results, comment reading, saving and the conflict retry. Update the system specs, the ledger and the unreleased notes.

## Acceptance

- On a remote library, a word from the body of a Markdown file in a folder never listed returns that file with its matching line, and choosing it opens it with the word marked.
- A search over a tree larger than the limits returns results with a notice that it was incomplete.
- A comment saved on a remote document creates `.frame/comments/<name>.json` beside it on the host; changing that file on the host and saving another comment keeps both changes.
- A save aimed at a path outside a document's comments file, through a symlinked `.frame`, or for a missing document is refused and writes nothing.
- Frame built from this task linked to a RelayBar without the capability list browses, previews, archives and deletes as before, shows the update line in search and offers no comments.
- `./scripts/test.sh all` passes with warnings as errors, the helper's Python tests pass, and `git diff --check` is clean.

## Manual evidence

The read-only search is run against a live host. Saving a comment on a live host writes a file there, so it is run only with the owner's go-ahead.

[Verification record](../../verification/093-remote-search-and-comments.md)
