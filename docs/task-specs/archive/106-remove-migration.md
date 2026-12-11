# Task 106 — Removing the migration from the earlier beta

Status: Complete; installed as RelayBar 2.0.0 (41) on 2026-12-07

## Outcome

RelayBar holds no code for what the earlier two-app beta left behind. The owner's decision on 2026-12-07: the beta had no users to migrate, so the renaming of earlier names on disk (Task 103) and the carry-over of the earlier reader's data (Task 099) are unnecessary. RelayBar reads and writes only its own names, and the earlier app's name appears nowhere in source, tests or resources.

## Delivery Boundary

Included: the earlier-names table and rule on this Mac, on hosts and in the mobile app; the one-time carry-over and its start-up call; their tests; the names check; the system specs, the changelog's unreleased notes and Task 103's spec.

Excluded: RelayBar's own names on disk, which stay as Task 103 set them (`.relaybar/`, `relaybar-comments`, `.relaybar-archive`, `.relaybar-asset.json`, `.relaybar-remote`). Data already carried over on a Mac stays where it is and keeps working. Nothing on disk is deleted or renamed by this task: a folder or marker under an earlier name is simply no longer looked for. History stays as written: archived task specs, verification records and released changelog entries.

Nothing a person sees in either app changes, so the ledger gets no row. The mobile app loses the same rule in the same change.

## Work

1. **Earlier names.** Remove `EarlierNames` and every use: comments files accept and write only `relaybar-comments`, the comments folder is only `.relaybar`, the archive is recognised only by its current marker and record names, the split view reads only its current autosave name, and the `names` log category goes. On hosts, remove the helper's earlier-names table and `settle`, and reserve only the current names. In the mobile app, remove the same rule from the review path.

2. **Carry-over.** Remove `ReaderCarryOver`, its call before the composition is made and its done key. RelayBar starts from its own preferences, plugins, defaults and catalog.

3. **The names check.** `ProductName` keeps no identifiers and no earlier names: the check fails on the earlier app's name anywhere outside archived specs, verification records and released changelog entries.

4. **Records.** The system specs describe only what is built: no earlier names, no carry-over. The unreleased changelog notes drop both. Task 103 is marked complete as built with its renaming rule removed by this task, and archived.

## Acceptance

- A search of sources, tests and resources for the earlier app's name finds nothing, and the names check passes with no exceptions in code.
- Comments, archive and the split view work on new and existing RelayBar data on this Mac and on a host with and without Python 3; a folder that holds comments only under the earlier name shows no comments and is left untouched.
- The full suites pass with warnings as errors, with the opt-in suites, the live host and the loopback check; the mobile app builds for the simulator and for a device.
- The installed app starts with the owner's existing recent folders, favourites and settings unchanged.
