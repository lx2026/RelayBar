# Task 100: One file window

Status: Installed as RelayBar 2.0.0 (40) on 2026-12-06 and tested there on a live host without a click; what only the window shows is the owner's to see
Depends on: Task 099

## Outcome

The reader does everything the Remote Files window did, and the Remote Files window is gone. RelayBar has one place for files.

## Delivery Boundary

Included: the reader, the broker and the remote file service behind it, removal of the Remote Files window with its model, previews, settings and tests, the system specs, the ledger and the local install.

Excluded: Settings organisation, internal renames, website and release tooling (Task 101); any published release; abilities neither window has today (uploading a folder, dropping a file to upload it, folders over 10,000 entries, a collapsible JSON tree).

## Other apps

- **Mobile.** No mobile code changes here. Each ledger row that items 1 to 6 touch says what mobile has. Where mobile has the surface and lacks the improvement (the Undo on remote delete, a host without Python 3), the follow-up spec is written in this change and named in the row.

## Design rules

- **One of each.** Where the window and the reader both have something (previews, Markdown and HTML rendering, video, listing caches, the Add Path sheet, progress strips, delete), the reader's stays and the window's is deleted. The window's model and views are not ported.
- **Services stay, behind the broker.** The SFTP upload, download, listing and delete in the remote file service are kept and reached as requests on the reader's remote session, the way list and fetch are. The reader imports no RelayBar type.
- **One progress strip.** The reader's operation strip learns bytes, Cancel and Retry. No second strip.
- **Existing words only.** Commands reuse the labels the window and the reader have today. Every label added or moved is listed in the verification record.

## Work

1. **Upload.** The window's upload command for the remote folder on show, in the File menu and the folder menu of the sidebar: one regular file, with the replace confirmation, progress in bytes, Cancel and Retry the window has. The folder then refreshes and selects the file. The command is absent for a folder on this Mac.
2. **Download.** Export Exact Copy… has no size limit for a remote file: it copies to the chosen place with progress in bytes and Cancel. Where the reader stops at its limit for showing a file, it offers Export Exact Copy… beside Retry. The window's folder download command, for the remote folder on show, sits in the File menu and the folder menu, with the same choice of place and replace confirmation.
3. **Hosts without Python 3.** When the host has no Python 3 the broker answers listing, fetching, upload, download and delete over SFTP, as the window did. The reader shows the folder with file icons in place of thumbnails and opens files as usual. Search covers the names in loaded folders only; comments and archive on that host are unavailable, their controls disabled, and one notice says so, once per host. Pins and recents, which are kept on this Mac, work.
4. **Hosts and history.** The Add Path… sheet offers the window's Add SSH Host sheet and the removal of a saved host. Opening a remote folder in the reader records the host and the folder in the one history RelayBar keeps, which the start page already reads.
5. **Delete.** Remote deletion in the reader waits five seconds with Undo in its notice, for every selection the reader can delete today. Closing the reader or quitting during the wait cancels the deletion. Deletion on this Mac is unchanged.
6. **JSON.** A JSON file up to 2 MiB shows pretty-printed, keys sorted, with syntax colour, in the reader's document view. The AppKit JSON view goes.
7. **Removal.** Delete the Remote Files window: its view, model, window controller and feature, its preview features and their Markdown, HTML and video views, the Previews section of Settings with its stored limits, "Upload and Download…" on the start page, "Open in Viewer", the parts of the remote file service and catalog only the window called, and the tests and snapshot harness sections that covered only them. The start page keeps Add Path… and Open Folder….
8. **Tests.** For each of items 1 to 6, through the in-process session against the loopback host: success, Cancel, Retry where it exists, the replace confirmation, an interrupted transfer leaving no partial file, the five-second Undo and its cancellation on close, the SFTP path with the helper made unavailable, history written once per open. Snapshots of the strip while uploading and downloading, the notice with Undo, and the line for a host without Python 3, light and dark. Live host: items 1, 2, 4, 5 and 6; item 3 with Python 3 hidden from the helper's path.
9. **Records and install.** System specs (`remote-files.md` folds into the reader's), the ledger, the unreleased notes, the verification record with line counts, and the local install as `AGENTS.md` says.

## Acceptance

- Each ability in items 1 to 6 works in the installed app on a live host.
- No Remote Files window exists in the code or the installed app; Remote Files… opens the start page.
- Production code in RelayBar and the reader together is at least 4,000 lines smaller than before the task, and test code is smaller too; the verification record gives the counts.
- The suites, parity and `git diff --check` pass.
