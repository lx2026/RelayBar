# Task 141 — Duo layout with the sidebar hidden

[Verification](../verification/141-duo-sidebar-layout.md)

## Outcome

Hiding the sidebar gives the document more width without taking away height. Home uses the available pane with equal margins on both sides.

## Delivery Boundary

This affects mobile windows with a system side toolbar. Keep the horizontal iPad controls, compact phone navigation and Mac window toolbar unchanged.

## Work

- Place Show sidebar in the existing side toolbar. Keep Hide sidebar in the open sidebar.
- Size both the Home page and temporary Home overlay to the visible pane.
- Arrange destinations beside Recent when there is room. Keep the last file across both columns and align the nested corners of the cards, file symbols and list rows.

## Acceptance

- Compare the reader viewport with the sidebar pinned and hidden. Verify the same top edge and height, then reopen the sidebar and navigate to a folder.
- Check the margins and host control on Home and dismiss the Home overlay back to the same reader.
- Check the wide, cover and large-text layouts. Review the corners, spacing and column alignment in light and dark appearances.
- Run the mobile, parity and expanded navigation tests on the development Mac. Check the system toolbar and folding on a physical Duo.
