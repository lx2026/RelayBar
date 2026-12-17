# Task 143 — Pin folders

Status **Complete** · [Verification](../../verification/143-pin-folders.md)

## Outcome

Keep frequently used folders within reach on the reader’s start page and in Quick Open.

## Delivery Boundary

RelayBar supports local folders and folders on a host. iPhone and iPad already offer Pin and Unpin through Pinned Places. Each device keeps its own choices. File pins and their filters stay unchanged.

## Work

Offer Pin Folder and Unpin Folder on the folder being viewed, folder rows and tiles, and remembered folders. Reuse local bookmarks and resolve host pins against the current catalog. Keep shortcuts separate from history.

## Acceptance

- Pin a root or subfolder without changing the file, selection or folder on show. The folder shows a pin and offers Unpin Folder.
- After reopening the reader, find and open local and remote pins from Pinned Folders and by typing. A pin takes one folder row, outside the recent-folder limit.
- Removing or clearing history leaves pins intact. Unpinning leaves the folder and its history intact. Removing a saved host forgets its pins.
- Check mobile Pinned Places, parity and the installed Mac app, including the folder action and the SSH broker.
