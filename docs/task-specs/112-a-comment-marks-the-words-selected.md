# Task 112 — A comment marks the words selected

Status: Proposed

## Outcome

A comment's mark is on exactly the words the person selected, and adding one never hides the text being commented on. The owner reported marks on the wrong text and a poor adding flow on 2026-12-08, saw the mock and called it an improvement.

## Evidence so far

In RelayBar 2.0.0 (41), by pointer and keys on a test document: three comments were marked on the right words (part of a phrase, a phrase in a code block, the third of three identical phrases in Chinese). The wrong mark is not yet reproduced. Seen: the Comment button covers the line above the selection; the editor covers the text around the passage; after Save the selection stays over the new mark; the mark is faint in dark appearance.

## Delivery Boundary

Included: how a passage is recorded and found again; the Comment button, the editor and the mark in the reader; the same rule for finding a passage, and the same mark, in the mobile app.

Excluded: replies, resolving, the comments list and the file's place beside the document. The mobile app keeps its own way of showing the editor.

## Work

1. **Measure first.** An off-screen test loads each of a set of documents the way the reader shows them (Markdown rendered and as source, HTML with columns, hidden text, line breaks and nested inline elements, a table, a code block, maths, Chinese without spaces, phrases repeated many times, JSON, plain text), takes many selections in each, records each as a comment would and finds it again. A found passage must be the selected range, end to end. It reports the share that is not, with examples, before anything is changed, and the report goes in the verification record.
2. **Find the passage by where it was, then by its words.** A comment records the position of its passage in the page's text as well as the quote and the text around it. When the text at that position is still the quote, that is the passage. Otherwise the words and their surroundings decide, as now. When two places fit equally well, none is marked and the comment reads "Passage changed"; a mark is never put on a different occurrence by a guess. Files written this way are still read by RelayBar 2.0.0 (41), by the mobile app and by the helper, and older files are read as before.
3. **After the document changes** (text added before the passage, the passage reworded, the passage removed, the same phrase added earlier): the test of item 1 states the expected result for each and checks it.
4. **The Comment button** sits in the margin beside the first line of the selection. In a window too narrow for a margin it sits below the selection. It never covers the selection or the line above it.
5. **The editor** is a small card in the same place, with the quote on one line and a field that grows from two lines to eight. Cancel (Escape) and Save (⌘↩) stay. Text typed is kept for that passage until Cancel or Save, also after a click elsewhere.
6. **What is marked is shown before saving.** While the editor is open the passage carries the mark it will keep, found by the rule of item 2, in place of the selection.
7. **After Save** the selection is cleared and the new mark shows in the chosen tint, then settles.
8. **The mark** is a stronger tint with an underline, readable in light and dark and over selected text; its contrast is measured and recorded.

## Acceptance

- The test of item 1 reports every selection found at its own range, and every case of item 3 as stated.
- In the installed app, by the interface check ([Task 107](107-the-app-checks-its-own-interface.md)) with pointer events: select, add, and the mark's rectangles equal the selection's, for a repeated word, bold text, a table cell, a list item, maths, source view and an HTML page; pictures of the three steps at a wide and at the smallest window.
- A comments file written by the new build opens in RelayBar 2.0.0 (41) and in the mobile app.
- The owner has tried it on one of their own documents.
