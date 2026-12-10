# Task 122 — Typing straight after Find keeps every letter

Status: Active — built and installed as build 49; the owner's own typing and the iPad result are open ([record](../verification/122-typing-straight-after-find-keeps-every-letter.md))

## Outcome

In RelayBar's full-screen viewer, a person who presses ⌘F and types at once finds every letter in the find field. The find bar shows above the page and the window stays full screen (the owner's choice of 2026-12-10).

## Evidence

- The installed interface check on build 48 (2.0.0 Beta 7) fails the row `⌘F in the viewer, then typing at once` in four stages: the menu sends Find…, the field takes the focus, and of the five letters typed only the first is in it. The same row failed on builds 42 and 45.
- Two fixes were made without seeing the fault happen (holding typed letters until the field has the focus, then sending held letters to the field whenever it is on screen). Neither changed the row.
- Beta 7's release notes list it as a known issue.

## Delivery Boundary

Included: the find field of RelayBar's viewer, in and out of full screen. The mobile app is checked for the same loss on an iPad with a keyboard and fixed in this task if it shows it; if it does not, the task says so.

Excluded: the five-second report after opening RelayBar again, which is a separate row.

## Work

1. Reproduce the row on screen and record where each letter goes (the page, the list or the field) before changing code.
2. Fix the cause, and remove the two earlier fixes if they are not part of it.
3. Keep one test that fails without the fix.

## Acceptance

- The interface check's `⌘F in the viewer, then typing at once` row passes in every stage on the installed build.
- A person typing a word straight after ⌘F, in and out of full screen, sees the whole word in the field.
- The iPad result is recorded.
