# Task 092: Comment on a passage and save it where an agent can read it

Status: Complete

## Outcome

While reading a document in Frame, the person selects a passage and attaches a comment to it. Comments show in place, survive reloads and later edits to the document, and are saved beside the document as a small JSON file that a coding agent, or a person with a terminal, can read and act on. Frame never lists those files.

## Delivery Boundary

Included: `Apps/Frame` for local libraries; opt-in source positions in the shared Markdown renderer; the reserved-folder rule.

Excluded: remote libraries (Task 093); images and video; replies written in Frame; showing comments in RelayBar or the mobile app; moving or removing a comments file when its document is renamed, moved, archived or deleted (it is left in place).

## Work

1. **The file.** Comments on `notes/report.md` are saved in `notes/.frame/comments/report.md.json`: UTF-8, indented, written atomically under the library's folder access. Version 1:

   ```json
   {
     "format": "frame-comments",
     "version": 1,
     "about": "Review comments made in Frame on the document below. Each comment quotes the passage it is attached to. Lines are 1-based lines of the document's source as it was when this file was last written.",
     "document": { "name": "report.md", "path": "../../report.md", "sha256": "…", "modified": "2026-11-24T20:09:14Z" },
     "comments": [
       {
         "id": "8F3A…",
         "created": "2026-11-24T20:11:02Z",
         "edited": "2026-11-24T20:15:40Z",
         "status": "open",
         "body": "This figure disagrees with table 2.",
         "quote": { "exact": "revenue grew 40%", "prefix": "In the third quarter ", "suffix": " year over year" },
         "lines": { "start": 42, "end": 42 },
         "view": "rendered",
         "replies": [ { "author": "agent", "created": "2026-11-24T21:02:00Z", "body": "Corrected to 34%." } ]
       }
     ]
   }
   ```

   `document.path` is relative to the comments file. `status` is `open` or `resolved`. `edited`, `lines` and `replies` are optional. `view` is `rendered` or `source`. Frame keeps every field it does not know, and shows `replies` without writing them. Limits: 1 MiB per file, 500 comments, 10,000 characters per body, 2,000 per quote and 64 each of prefix and suffix.
2. **Writing.** Frame writes only when the person adds, edits, resolves, reopens or deletes a comment. Each write reads the file again and applies that one change by id, so an edit made by an agent in the meantime is kept. It also refreshes the line ranges of the comments found in the document as displayed, and the document's hash and modified time. A file Frame cannot read as version 1 is never overwritten: the document shows "Comments file can't be read" and offers no editing until the file is fixed.
3. **Never listed.** `.frame` is a reserved folder name. Frame leaves it out of the tree, the grid, the hidden-items count, scans, search and change baselines, in local and remote libraries, whether the plugin is on or off. RelayBar and the mobile app keep treating it as a dot name; the ledger records that.
4. **Anchors.** A comment stores the quoted text with the text before and after it as read on the page, and the source lines when Frame can determine them:
   - Rendered Markdown: the shared renderer gains an opt-in that emits block source positions. Frame maps them to the file's own lines, which differ where the Obsidian pass rewrites front matter, footnotes and display maths, by aligning the file's text with the pass's output. Files with CRLF line endings count lines correctly.
   - Source, text and JSON: exact, from the text.
   - Rendered HTML: when the quote occurs exactly once in the file's text.
5. **Showing.** A script in Frame's isolated world finds each quote, using the surrounding text and the line range to choose between repeats, and marks it with the CSS Custom Highlight API. Comment bodies never enter the page; the script posts selection and click reports through a handler validated as the outline's is. Clicking a marked passage opens its comment. A comment made in one view is marked in the other where its quote is found. A comment whose quote is no longer found is kept and listed as "Passage changed". Comments are located again whenever the document reloads; that alone never writes the file. On macOS 14.0 and 14.1, which lack the highlight API, the list works without marks.
6. **Adding.** Selecting text shows a Comment button by the selection. Edit ▸ Add Comment (Option-Command-M) and the page's context menu do the same. It opens an editor anchored to the passage, with the quote, a multi-line field, Save (Command-Return) and Cancel (Escape). A selection over 2,000 characters cannot be commented and the button says so.
7. **Reading and managing.** When a document has comments the reader's top row shows a comments button with the number open. It opens a list of each comment's quote, body, time, replies and state. Choosing one scrolls to its passage. Each can be edited, resolved or reopened, and deleted. Resolved comments are collapsed under one disclosure and are not marked in the page. Copy All puts the open comments on the clipboard as Markdown with the document's path, the quotes and the lines.
8. **Keyboard safety.** The editor is its own kind of field for the typing guard: Return adds a line, nothing typed reaches a single-key shortcut, Command-Z undoes typing and never the last Trash, and closing it returns the focus to the document.
9. **Plugin.** Comments is a plugin, on by default. Off, its controls, marks and list go; the files stay, and `.frame` stays hidden.
10. **Tests and records.** Cover the file format round trip including unknown fields and a concurrent external edit; the unreadable-file rule; hiding in every listing, count, scan and search; line mapping through front matter, footnotes, display maths and CRLF; anchoring, repeats and "Passage changed"; the isolated world; and the typing guard. Update the Frame, Markdown preview, composition and security system specs, the ledger and the unreleased notes.

## Acceptance

- Selecting a sentence in a rendered Markdown file and saving a comment creates `.frame/comments/<name>.json` beside the document, holding the quote, the comment and the sentence's line in the file, including in a file with front matter above it.
- Quitting and reopening shows the passage marked and the comment in the list. Editing the file elsewhere so the passage moves keeps it marked; rewriting the passage lists the comment as "Passage changed".
- A reply or a `resolved` status added to the file by another program appears in Frame without a restart, and survives the next comment Frame saves.
- `.frame` appears in no tree, grid, count, Subfolders listing or search result, with the plugin on or off.
- A page-world script in an HTML document can read no comment body and finds no element or attribute added by Frame.
- Typing a comment that contains every single-key shortcut, then pressing Backspace and Command-Z, changes no file in the library.
- A comments file with a different `version`, or that is not valid JSON, is left byte for byte as it was.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean.

[Verification record](../../verification/092-frame-inline-comments.md)
