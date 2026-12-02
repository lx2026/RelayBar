# Inline comment verification

Verified on the Mac on 2026-11-24.

| Observable result | Evidence |
| --- | --- |
| A selection in rendered Markdown is saved and restored | `CommentsPageTests` selected a passage in WebKit, saved it, reopened the file and checked its highlight. Moving the passage retained its anchor. Rewriting it produced “Passage changed”. |
| The JSON identifies the source passage | `CommentLinesTests`, `SourcePositionTests` and `CommentsFileTests` cover source lines with front matter, CRLF, footnotes, math and repeated passages, together with the document reference, quote, context and version. |
| Other writers’ changes survive | Page and storage tests added external replies and status changes, observed them in the reader, then saved another edit. The storage round trip preserved the existing about paragraph and unknown JSON fields. The page test checked that Copy All starts with the relative sidecar path and reply instructions and carries the comment ID beside its source line. Malformed, oversized and unsupported files stayed untouched. |
| Review files stay hidden | `ReservedFolderTests` checked tree, grid, counts, scan and search with Comments enabled and disabled, including remote listings. `DocumentFindTests` rejected access to review JSON through the document resource loader, including mixed-case folder names. |
| The page cannot access a comment body | WebKit isolation checks compared the authored DOM before and after marking. Frame draws ranges and sends quote context to its own world. The editor, replies and body stay native. |
| Editing is safe from library shortcuts | `CommentEditorKeysTests` exercised typing, Backspace, Return and Undo in the native editor. |
| Editor and list remain legible | Native light and dark snapshots include the selected quote, multiline editor, Save, Cancel, a reply, a changed passage and the resolved disclosure. |

The full repository run and host checks are recorded in the [paired verification](093-remote-search-and-comments.md).
