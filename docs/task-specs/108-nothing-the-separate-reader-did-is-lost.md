# Task 108 — Nothing the separate reader did is lost

Status: Proposed

## Outcome

RelayBar does everything the separate reader app did at its last build, the same way, and each such thing is proven in the installed app. The owner should never be the one who finds a difference.

## Delivery Boundary

Included: a list of everything a person could do in the separate reader app at commit `5193d0c` and in the Remote Files window RelayBar had at that commit; the state of each row in RelayBar today; a row of the interface check ([Task 107](107-the-app-checks-its-own-interface.md)) for each; a fix for every row that differs.

Excluded: new behaviour. A difference the owner chose (one Settings page, one Plugins window, no second app) is a row marked as chosen, with the task that chose it. The mobile app is unchanged by the list itself; a fix that changes a behaviour both apps have follows the UX parity rule.

## Work

1. **The list.** `docs/system-specs/shared/reader-behaviours.md` has one row for each thing a person could do: every menu item and its key, every key in each view, every button, context menu, drag, gesture, setting and window behaviour, and what each does. Two inventories are made independently, one of the tree at `5193d0c` and one of the current tree, then joined; a third reading by another model checks the join against both sources.
2. **The state of each row.** `Same`, `Different`, `Missing` or `Chosen`, and how it is proven: the id of its check row, or `Unproven`. A row read only in code, or run only in a window that is not shown, is `Unproven`.
3. **The loop.** Add check rows until none is `Unproven`; fix each `Different` or `Missing` row with a check that fails first; install; run the whole check from `/Applications`. Repeat until no row fails and none is unproven. Each pass records three counts: proven in the installed app, failing, unproven.
4. **The gate.** `./scripts/test.sh parity` also counts the rows of this list and fails on a `Different`, `Missing` or `Unproven` row.

## Acceptance

- The list covers the separate reader's menus, keys, views, settings and windows at `5193d0c`, and the earlier Remote Files window; the independent reading finds no row left out.
- No row is `Different`, `Missing` or `Unproven`.
- From `/Applications`, the interface check passes every row.
- The owner is told the counts for each pass, and what, if anything, only they can judge.
