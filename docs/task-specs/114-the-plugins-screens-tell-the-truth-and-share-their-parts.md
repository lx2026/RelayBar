# Task 114 — The Plugins screens tell the truth and share their parts

Status: Implemented; installed as RelayBar 2.0.0 (44) on 2026-12-08. The owner first agreed to what Delivery Boundary leaves out and then withdrew that agreement the same day, 2026-12-08; [Task 120](120-a-new-capability-is-a-small-plugin.md) builds it. The interface check has not run on this build and nothing was tried in the installed app.

## Outcome

In RelayBar and the mobile app, the Feature Map and each plugin's "Turning it off" list show everything that plugin changes, a plugin shared by both apps has one title, summary and icon, and the two Plugins screens draw their map, inspector and legend from one definition while keeping their own layouts. This is the second of the reorganisation tasks the owner asked for on 2026-12-08, cut down to what the code supports.

## Evidence

The plan's second phase was read against the code on 2026-12-08, with nothing run:

- The plugin model, the map layout and the map drawing are already shared in `Packages/AppComposition`, and both Plugins screens are already SwiftUI. Every feature a plugin declares is mounted today, in all 6 Mac and 15 mobile plugins.
- What a person can see that is wrong:
  1. **Data Saver (mobile).** Its page says "Nothing else would unload", but each host's files and file search reload when it is switched.
  2. **More Image Formats.** On the Mac its row does nothing when clicked and has no Show on Map. On mobile its page says "No feature loaded" while it is on, and a per-host value is honoured that no screen can set.
  3. **Table Preview (mobile).** Switching it also reloads the formats node, which its lists do not show.
  4. **Paper Appearance.** No node on the Mac's map, two on mobile's.
  5. **Prompt Search.** A different icon in each app.
- The map canvas, the inspector and the legend are written twice, about 107, 113 and 15 lines on the Mac and 79, 88 and 5 on mobile.
- Only the Mac has Retry on a plugin in trouble and a legend of all five states. Only mobile has groups, a status line per plugin, per-host choices and a host filter; the Mac reader has one realm for all hosts, so per-host choices have no place there.
- `excluding(plugins:where:)` has no caller outside its tests.
- The plan's kernel additions do not hold up: a collector key would rewrite the runtime's one-provider rule to save about 45 mobile lines and has no third consumer before the viewer contracts of Task 116; an optional need would cover two of Data Saver's five readers and risks extra reloads at start; the subtree mount has one user and would move where errors are shown; per-plugin settings would change the shape of saved preference files for a claim that is false (there are 13 per-host dictionaries, several of them core data, already cleared when a host is forgotten). Replacing the Mac window with the mobile workspace would lose Retry, the five-state legend, Show on Map, row summaries, selectable text and the system switch.

## Delivery Boundary

Included: the five faults above in both apps, one descriptor per shared plugin, shared map canvas, inspector and legend, Retry and the five-state legend on mobile, and the removal of the unused exclusion.

Cut from the plan, each for the reason under Evidence: the collector key (moved to Task 116, where viewers and search sources need it), the optional need, the subtree mount, per-plugin settings, binding plugins to tree nodes, and one Plugins workspace for both platforms. No saved file changes shape and no plugin id changes.

Not included: groups, status lines, per-host choices or a host filter on the Mac.

## Work

1. **Ownership through the composer.** The views ask `PluginComposer` what a plugin owns instead of matching ids themselves; "can be chosen per host" stays as it is decided today.
2. **Unused exclusion removed**, with its test and its sentence in `composition.md`.
3. **A test** that every feature a plugin declares is mounted while the plugin is on, for both apps' catalogs.
4. **One descriptor per shared plugin.** Paper Appearance's mobile copy goes; Prompt Search uses `text.magnifyingglass` in both apps.
5. **The lists tell the truth**, one plugin per commit, in both apps: each of Data Saver, More Image Formats, Table Preview and Paper Appearance shows on the map and in "Turning it off" every node it changes. More Image Formats and, on the Mac, Paper Appearance get a node of their own. The palette is still applied before the first window, so nothing flashes.
6. **More Image Formats per host (mobile).** It offers the per-host choice Notebook and Table have, since the readers already honour one.
7. **Shared parts.** One map canvas, one inspector with Retry and selectable text, one legend of five states, used by the Mac window and both mobile layouts. Each commit is compared by eye from before and after pictures in both appearances.
8. **Records.** A Plugins row in `ux-parity.md`; `composition.md` and `mobile-app.md` say what is true.

## Acceptance

- Pictures, before and after, of the Mac window and the iPhone and iPad Plugins screens in light and dark: the Mac window differs only where Work says, and mobile shows Retry and five states.
- For each of the four plugins, a test that switching it changes exactly the nodes its list names.
- The preference files written before this task load unchanged in both apps; a test reads a file of today's shape.
- `./scripts/test.sh all` passes and `./scripts/test.sh parity` reports 0 rows to fix.
- The installed RelayBar: the interface check exits 0 with no row failed, and the Plugins window opens with every plugin's switch where it was.
