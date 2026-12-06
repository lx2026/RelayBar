# Task 100: One file window

Status: Proposed
Depends on: Task 099

## Outcome

The reader does everything the Remote Files window did, and the Remote Files window is gone. RelayBar has one place for files.

## Delivery Boundary

Included: the reader, the remote file service it reaches in process, removal of the Remote Files window with its model, feature and tests, the system specs, the ledger and the local install.

Excluded: Settings organisation, internal renames, website and release tooling (Task 101); any published release.

## Other apps

- **Mobile.** No change. Rows the reader's new abilities touch are updated; anything mobile then lacks gets a follow-up spec named in its row.

## Work

1. **Upload.** Files and folders into the remote folder on show, by a command and by dropping onto the reader, with the replace confirmation, progress, Cancel and retry the Remote Files window has. Progress uses the reader's operation strip.
2. **Download.** A file or a whole folder to a chosen place with no size limit. The 100 MiB limit stays for showing a file, and the reader offers Download where it stops.
3. **Hosts without Python 3.** Listing and fetching fall back to SFTP. Search, comments and the other helper-only abilities say they need Python 3 on the host, once, where they are used.
4. **Large folders.** A folder over 10,000 entries lists as the Remote Files window lists it.
5. **Hosts and history.** Add SSH Host and the saved hosts on the start page; the reader writes the one history RelayBar keeps.
6. **Delete.** One behaviour for remote deletion, with the five-second Undo.
7. **JSON.** The structured JSON view as a preview the reader offers.
8. **Removal.** Delete the Remote Files window, its model and feature, "Upload and Download…" and "Open in Viewer", and the tests that covered only them, once the reader's tests cover each ability above. With them go RelayBar's own preview features and limits, thumbnail and listing paths, resources and settings that only that window used. Where the window and the reader each had an implementation of the same thing, one remains.

## Acceptance

- Each ability in items 1 to 7 works in the reader on a live host, and on a host without Python 3 for items 2 to 4.
- No Remote Files window exists in the code or the installed app; Remote Files… still opens the start page.
- RelayBar's production code is smaller than before the task by about the size of the removed window (roughly 4,500 lines) less what the reader gained; the verification record gives the counts.
- The suites, parity and `git diff --check` pass; the installed app is tested as `AGENTS.md` says.
