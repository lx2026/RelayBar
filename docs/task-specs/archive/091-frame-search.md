# Task 091: Find in the document and search the whole library

Status: Complete
Depends on: Task 090 (the progressive library scan)

## Outcome

Command-F finds text in the document on show. Command-Shift-F searches every file in the library by name, and Markdown and plain-text files by their content, with the results listed in the library column. Typing a search never changes or blanks what is being read.

## Cause

An audit of the current search, with each fault reproduced in a test, found:

- The scope is the folder of the file on show, and only folders that happen to have been listed; a file three folders down is found only after the tree was expanded or Icons mode had scanned.
- No document's text is ever read. Markdown, HTML, text and JSON match on file name alone.
- Files mode has no list of results: the reader jumps to the first match, goes blank when nothing matches, and the tree does not change.
- Command-F always focuses the library field, never the document. Command-Shift-F is not bound. Find in document does not exist.
- A running remote Subfolders scan cancels each pending search, counts and kind chips disagree during a search, and an edited file's old text stays in the cache.

## Delivery Boundary

Included: `Apps/Frame`; one matcher in `Packages/AppComposition` used by Frame and by the mobile app's File Search; the parity ledger.

Excluded: searching the content of HTML, JSON, CSV or code; regular expressions, case-sensitive and whole-word options, replace; a search index kept on disk; what Prompt Search reads for an image (its companions and PNG text), which is unchanged; search in RelayBar's Remote Files; whole-library search on a remote host, which is Task 093.

## Work

1. **One matcher.** The shared package defines the rule: fold case and diacritics, split the query on spaces, every word must appear. It also ranks a name match: name prefix, word prefix, contains, then path. The mobile app's File Search uses it with no change in behaviour, and shared fixture cases run on both sides.
2. **Scope.** A search covers the whole library, whatever folder is on show, whatever the tree has expanded, in either mode and with Subfolders on or off. The first search starts Task 090's scan if it has not run, and inherits its rules: dot names, the managed Archive, companions and skipped folders are not searched. Folder change events keep the index current.
3. **What matches.** Every file's name and its path within the library. The text of Markdown (`md`, `markdown`, `mdown`, `mkd`) and plain-text (`txt`, `text`) files up to 2 MiB each. With Prompt Search on, an image's companion and PNG text as today. A file matches when every word is found in its name, path and text taken together.
4. **Reading text.** At most six files at a time, off the main actor, cancelled when the query is superseded. Text is cached per path and replaced when the file's stamp changes, within the existing 16,000,000-character bound.
5. **Results.** While the query is not empty a results list replaces the tree; the field and the footer stay. Name matches come first in rank order, then text matches, newest first within equal rank, to at most 200 rows with a line saying that more exist. A row shows the kind icon, the name and the folder path; a text match adds the first matching line, trimmed around the match. A line above the list gives the count, "Searching…" with the number of files covered while the scan or the reading is still running, "No results", and any limit or skipped-folder notice. Results appear as they are found; a search starts 200 ms after the last change and a newer one supersedes it.
6. **Selection.** Typing never changes the file on show. Choosing a result shows it in Files mode and keeps the query and the list; a text match opens scrolled to its first match with the query's words marked until the search is cleared. Down Arrow from the field enters the list, Return opens the chosen row, and Escape clears the query and brings the tree back with the file on show selected. In Icons mode the grid shows the result files, and its count and kind chips describe the results. The kind and pinned filters narrow results. Previous and Next step through the results while a search is active. Actions still reach only what is shown.
7. **Find in document.** A find bar under the reader's top row serves everything the document view shows: rendered Markdown, HTML, Source, text and JSON. It has a field, "3 of 17" or "No matches", Previous, Next and Done. It matches the phrase as typed, ignoring case and diacritics, marks every match and the current one distinctly, and scrolls to the current one. Return or Command-G goes to the next match and Shift-Return or Command-Shift-G to the previous, wrapping. Escape or Done closes the bar, clears the marks and returns the focus to the document. The bar stays open across reloads and document changes and runs again. Counting stops at 5,000 ("5,000+").
8. **Isolation.** The find and marking script runs in Frame's isolated world beside the outline script, adds nothing to the page's DOM (CSS Custom Highlight API), and returns counts to native calls in that isolated world. Where the API is missing (macOS 14.0 and 14.1) the bar drives WebKit's own find: next and previous work, without a count or marks on every match.
9. **Commands.** Edit has one Find group: Find… (Command-F, also Shift-F while reading), Find Next (Command-G), Find Previous (Command-Shift-G) and Search Library… (Command-Shift-F), with no duplicates from the system's defaults. With an image, a video or nothing on show, Command-F searches the library. Both commands leave the full-screen viewer and reveal a hidden library column as Command-F does now. View ▸ Search Prompts is removed.
10. **Plugin boundary.** Name search, document-text search and find are core. Prompt Search adds only the text of images, and its shared description says so; with it off an image matches by name.
11. **Typing safety.** The find field and the results list are known to the typing guard. No key typed in either reaches a single-key shortcut, and closing either leaves the focus where Backspace deletes nothing.
12. **Remote libraries until Task 093.** A search covers names in the folders listed so far and the line above the results says "Names in opened folders only". Results update as a Subfolders scan delivers folders; the scan no longer cancels the search.
13. **Tests and records.** Replace the tests that encode the old behaviour. Add tests for nested scope, document text, the results list, the unchanged reader, find counts in each kind of view using an off-screen web view, the isolated world, key routing and the menu. Update the Frame system spec, add ledger rows for find in document, finding files by name and searching document text, and add the unreleased notes.

## Acceptance

- In a library with `a/b/c/deep.md` never expanded, typing a word from that file's name, or from its body, lists it in either mode; choosing it opens it with the word marked.
- A word found only in the body of an HTML or JSON file returns nothing; a word in that file's name returns it.
- While a Markdown file is on show, typing a query that it does not match leaves it on show, and a query with no results shows "No results" in the library column with the reader unchanged.
- Command-F on a rendered Markdown file, an HTML page, a Source view and a JSON file opens the find bar; the count equals the number of matches, Next and Previous wrap, and Escape removes every mark.
- A page-world script sees no find function, handler, added element or attribute.
- Command-Shift-F focuses the library field from the reader, from the full-screen viewer and with the column hidden.
- Typing in the find field or the results list, then closing it and pressing Backspace, deletes no file.
- The mobile app's File Search tests pass unchanged on the shared matcher.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean.

[Verification record](../../verification/091-frame-search.md)
