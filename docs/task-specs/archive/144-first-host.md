# Task 144 — Connect to the first host

Status **Complete** · [Verification](../../verification/144-first-host.md)

## Outcome

Open a remote home folder from the Mac menu bar with one choice, an address and Return. Let people use a known SSH alias with one click.

## Delivery Boundary

RelayBar on Mac owns the popover, OpenSSH catalog and reader. iPhone and iPad already start with address entry, accept `user@host` and save after sign-in. They keep their own trust and login prompts. Only the Mac has a local OpenSSH configuration and forwarding profiles.

## Work

Give file browsing and tunnel creation equal prominence in the empty popover. Put a focused host field and local suggestions in the reader. Make a custom starting folder and display name optional. Accept a pasted `host:/path` as the start folder. Keep existing path browsing, local folders, search, pins and history accessible.

## Acceptance

- First use takes no host or path picker. Return opens home by default. An inline path takes precedence over the folder field. Choosing a known host uses its connection settings without creating a duplicate.
- Typing and browsing suggestions are local. Only an explicit request connects. A valid first listing saves a new host. Rejection or cancellation leaves no new host or recent path and permits retry.
- Verify the installed Mac interface, broker and shortcut, light and dark layouts, and the existing mobile behavior.
