# Task 105 — Choosing a folder on a host by browsing

Status: Implemented; installed as RelayBar 2.0.0 (41) on 2026-12-07; pointer use in the installed app open

## Outcome

In Add Path…, a person picks a folder on a host from a list that starts at the host's home folder. Today the sheet asks for an exact absolute path, so a folder that has not been opened before has to be remembered or looked up in a terminal. Typing or pasting a path still works as it does today.

## Delivery Boundary

Included: the Add Remote Path sheet, one new call on `RemoteFileHost` for a host's home folder, the broker behind it on hosts with and without Python 3, the installed check, tests, the reader's system spec, the security boundaries and the parity ledger.

Excluded: the start page itself, Quick Open, and opening a host's home folder as a library. No new window, no new label other than the ones named below.

The mobile app gets nothing: its Home already lists the host's home folder and goes into folders, and Go to takes a typed path. The ledger gets a row that says so.

## Work

1. **Home folder.** `RemoteFileHost` gains `home(sourceID:)`, which returns the login's home folder on a saved host as an absolute path. The broker answers it the same way on a host with Python 3 and on one without, in the smallest way that is correct for both. It lists nothing and opens no library.

2. **The sheet.** Add Remote Path keeps its title, the Host picker, Add Host…, the Remote path field, Cancel and Open. Its line under the title becomes "Choose an SSH host and a folder."
   - When the sheet opens, and when the host changes, the field is filled with the host's home folder and a closing slash. A path the person has typed is never replaced.
   - Under the field is a list of folders, about seven rows high, that scrolls. It shows the folders in the folder the field names: the text up to its last slash. The text after the last slash narrows the list by the rule Quick Open already uses for names, and the best match is selected. A folder whose whole name was typed is always the best match.
   - Folders are in name order. A name that begins with a full stop is left out unless the typed text begins with one. The list shows what the reader's own listing of that folder calls a folder, files left out.
   - A click selects a folder. A double click, Tab or ⌘↓ goes into the selected folder: the field becomes its path with a closing slash. A button beside the field, and ⌘↑, go to the enclosing folder; its help and accessibility label are "Enclosing Folder" and it is disabled at `/`. ↑ and ↓ move the selection.
   - Open, and ↩, open the selected folder; with no folder selected they open the path in the field, as today. So a pasted path opens with one ↩ whether or not the list has loaded.
   - While a listing is on its way the list shows a progress indicator. A listing that fails shows the failure's own words with Retry. A folder with no folders inside says "No folders"; typed text that matches nothing says "No matches". None of these stops a typed path from being opened.
   - The field's hint "Enter an absolute path beginning with /" shows only while the text is not an absolute path.
   - A listing is asked for only when the folder part of the text changes, and a newer one replaces an older one that has not answered. The home folder is asked for once per host while the sheet is open.

3. **The rule in one place.** What the list shows, what is selected and what Open opens are pure functions beside `StartPage.canAddPath`, tested without a view. The sheet holds no rule of its own.

4. **The installed check.** `--check-remote-files` gains a first step, `home`, that asks for the host's home folder and lists it. It prints how many folders it found and never the path.

5. **Records.** The reader's system spec describes the sheet as built. The security boundaries say what `home` returns and that the list is the reader's own listing. The ledger gets a row for choosing a folder on a host: RelayBar lists folders from the home folder in Add Path… and takes a typed path; the mobile app lists them from Home and takes a typed path in Go to.

## Acceptance

- Add Path… for a reachable host shows the folders of its home folder without anything typed, and a folder two levels down can be opened with the pointer alone.
- Typing narrows the list; ↩ opens the selected match; a pasted absolute path opens with one ↩.
- A host that does not answer shows the failure with Retry, and the sheet stays usable.
- A host without Python 3 behaves the same.
- Unit tests cover the rule; broker tests cover `home` on both kinds of host; the reader's snapshot set has the sheet with a list; the opt-in live test asks a real host for its home folder and lists it.
- From `/Applications`, `--check-remote-files` passes with its `home` step on a live host.
- `./scripts/test.sh parity` reports no row to fix.
