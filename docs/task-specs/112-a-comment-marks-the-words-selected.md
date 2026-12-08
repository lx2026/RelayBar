# Task 112 — A comment marks the words selected

Status: Proposed

## Outcome

A comment's mark is on exactly the words the person selected, and adding one never hides the text being commented on. The owner reported marks on the wrong text and a poor adding flow on 2026-12-08, saw the mock and called it an improvement.

## Evidence so far

Measured on 2026-12-08, off screen, by `CommentAccuracyTests` (off by default; `READER_COMMENT_ACCURACY=1`): 20 documents and views, 11,057 selections recorded as a comment would be and found again. 9,334 (84.4%) came back on the selected range; the same after a reload and after switching Rendered and Source. The misses:

| Miss | Count | Cause |
| --- | ---: | --- |
| Marked on another occurrence | 977 | `locate()` looks at the first 500 occurrences only; a common word or character past them is never considered |
| Marked on another occurrence | 52 | the 64 characters either side are identical, the score ties and the first occurrence wins; the line hint cannot tell places inside one block apart |
| Mark shorter or longer than the selection | 114 | the page text keeps white space such as U+3000 (the Chinese paragraph indent) and U+2009, while `collapse()` turns every kind into a plain space |
| Not found | 580 | the same white-space difference inside the quote; 2 end inside half an emoji |

A further 447 selections were over 2,000 characters; the reader says "Selection too long to comment" and that limit stays. No miss in prose, tables, code, maths, Chinese without U+3000, an HTML page or JSON. After the passage is reworded or removed, 50 of 184 comments are marked on another occurrence of the old words. Not measured: pointer events, the mobile app, remote files, files from older builds.

In RelayBar 2.0.0 (41), by pointer and keys: the Comment button covers the line above the selection; the editor covers the text around the passage; after Save the selection stays over the new mark; the mark is faint in dark appearance.

## Delivery Boundary

Included: how a passage is recorded and found again; the Comment button, the editor and the mark in the reader; the same rule for finding a passage, and the same mark, in the mobile app.

Excluded: replies, resolving, the comments list and the file's place beside the document. The mobile app keeps its own way of showing the editor.

## Work

1. **The measurement becomes the check.** `CommentAccuracyTests` asserts its counts: every usable selection found at its own range, in every document and view, and the cases of item 3 as stated. Its report goes in the verification record.
2. **Find the passage by where it was, then by its words.** A comment records the position of its passage in the page's text as well as the quote and the text around it. When the text at that position is still the quote, that is the passage. Otherwise the words and their surroundings decide, as now. When two places fit equally well, none is marked and the comment reads "Passage changed"; a mark is never put on a different occurrence by a guess. Every occurrence is considered, not the first 500. White space is treated one way when the passage is recorded and when it is found, so U+3000, thin and non-breaking spaces neither shorten the mark nor lose it, and a passage never ends inside half a character. Files written this way are still read by RelayBar 2.0.0 (41), by the mobile app and by the helper, and older files are read as before.
3. **After the document changes**: text added before the passage, or the same phrase added earlier, leaves the mark on the original passage; a passage reworded or removed reads "Passage changed" and no other occurrence of the old words is marked.
4. **The Comment button** sits in the margin beside the first line of the selection. In a window too narrow for a margin it sits below the selection. It never covers the selection or the line above it.
5. **The editor** is a small card in the same place, with the quote on one line and a field that grows from two lines to eight. Cancel (Escape) and Save (⌘↩) stay. Text typed is kept for that passage until Cancel or Save, also after a click elsewhere.
6. **What is marked is shown before saving.** While the editor is open the passage carries the mark it will keep, found by the rule of item 2, in place of the selection.
7. **After Save** the selection is cleared and the new mark shows in the chosen tint, then settles.
8. **The mark** is a stronger tint with an underline, readable in light and dark and over selected text; its contrast is measured and recorded.

## Acceptance

- `CommentAccuracyTests` passes with its assertions on: 0 of the 11,057 selections missed, and every case of item 3 as stated.
- In the installed app, by the interface check ([Task 107](107-the-app-checks-its-own-interface.md)) with pointer events: select, add, and the mark's rectangles equal the selection's, for a repeated word, bold text, a table cell, a list item, maths, source view and an HTML page; pictures of the three steps at a wide and at the smallest window.
- A comments file written by the new build opens in RelayBar 2.0.0 (41) and in the mobile app.
- The owner has tried it on one of their own documents.
