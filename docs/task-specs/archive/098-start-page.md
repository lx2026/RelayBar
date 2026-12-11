# Task 098: A start page behind Remote Files…

Status: Complete as built (RelayBar 36 and the reader app 35); its start page stays, and Task 099 replaced the request between two apps, so the click check it left open is made in the one app
Depends on: Tasks 050, 052 and 094

## Outcome

The popover's Remote Files… button opens one page that lists the folders and files a person was last reading, on any host or on this Mac. Choosing one opens Frame as it is today, in that folder. Nothing is renamed, the popover does not change, and the Remote Files window keeps every function.

```
Remote Files

[ Open a file or folder                                  ]

RECENT FOLDERS
  nightly                          gpu-box · ~/runs/nightly
      summary.md                                 2026-12-03    <- selected
      eval-report.html                           2026-12-03
  reports                            staging · /srv/reports
      weekly.html
  Notes                                             ~/Notes
      todo.md
  Show All Recent Folders…

RECENT HOSTS
  gpu-box
  staging

[Add Path…] [Open Folder…]  Browse in RelayBar…   ↑ ↓ Navigate   ↩ Open
```

## Delivery Boundary

Included: `Apps/Frame` (the page, its Add Path… sheet and the request that shows it); `Apps/RelayBar` (where the Remote Files… button goes); the smallest addition to the shared bridge code that lets RelayBar ask Frame for the page; the system specs, the parity ledger, the unreleased notes and build numbers as needed.

Excluded: any change to the Remote Files window; putting Frame inside RelayBar's bundle; upload, whole-folder download and files over 100 MiB in Frame; searching a host before one of its folders is open; the Quick Open palette while a folder is on show; a new way for Frame to gain access to RelayBar; any published release.

## Other apps

- **RelayBar.** The Remote Files window is unchanged. It is what the button opens whenever Frame cannot show the page, and Browse in RelayBar… opens it from Frame.
- **Mobile.** No change. Its Home already opens on Continue reading, Recent and the Go to field. Add a ledger row for the start screen as `Different on purpose`: the phone app's Home belongs to one host and also carries Places and Websites, and the Mac page spans hosts and the folders on this Mac.

## Work

1. **When the page shows.** In Frame, whenever no folder is on show, in place of today's welcome view and of the palette that opens over it; and when RelayBar asks for it (item 8). File ▸ Open Quickly… with no folder on show puts the focus in the page's field. With a folder on show the palette, the root row's Open… and every menu command behave as now. Launch and Dock reopen keep restoring the last folder. Dropping a folder on the window still opens it.
2. **Layout.** One centred column about 600 points wide on the paper colour, which scrolls when it is taller than the window. It uses the house palette, Task 094's search field, the existing section labels and the palette's row metrics. In order: the title; the field with the placeholder "Open a file or folder", focused when the page appears; Recent Folders; Recent Hosts; then one row with Add Path… (the prominent button), Open Folder…, the plain action Browse in RelayBar…, and at the trailing edge the hints "↑ ↓ Navigate" and "↩ Open". The selected row is filled with the accent and drawn in white, as in the palette. A section with no rows and no status line shows no label.
3. **Recent Folders.** One list of the recent local folders Frame keeps and the remote folders RelayBar's catalog offers, with their existing unavailable, loading and error states and Remove from Recents. The folder last on show comes first; the others keep the order the palette gives them today. Four folders, then "Show All Recent Folders…" and "Show Less". A folder row has the folder glyph, the name in semibold and, at the trailing edge, `host · path` for a remote folder or the abbreviated path for a local one. Under each folder, indented, are the two files last read in it, from Task 094's recent files, each with its subfolder at the trailing edge. A local file that no longer exists is left out.
4. **Opening.** A folder row opens that folder as a library, as the palette does. A file row opens its folder as a library and then shows the file in Files mode with the tree revealed to it, by the route a search result takes. When the file has gone, the folder still opens and the existing missing-file state says so. The first file row is selected when the page appears, so Return goes back to the document last read. Up and Down move through every row; Return or a click opens.
5. **Typing.** The field narrows the page with Task 094's matching rule and emphasis. It matches the remembered recent files of every folder (all twenty, not only the two shown), folder names and host names. A folder that does not match stays as the heading of its matching files. While text is in the field the line "Open a folder to find files in every folder." shows under the list, because nothing connects to a host from this page. Nothing found shows "No matches". Escape clears the field. The field is the palette's kind for the typing guard.
6. **Recent Hosts and Add Path….** Recent Hosts lists up to six hosts from RelayBar's catalog, in its order. A host row opens Add Path… with that host chosen. Add Path… is a sheet with the copy RelayBar's own sheet has: "Add Remote Path", "Choose an SSH host and enter an exact absolute path.", a Host picker, a "Remote path" field with "Enter an absolute path beginning with /", Cancel and Open. Open is enabled only for a host and an absolute path, and opens that folder as a library by the existing remote route. While the catalog offers no host, Add Path… is disabled. Hosts are still added in RelayBar.
7. **Without RelayBar.** The title "Remote Files", Recent Hosts, Add Path… and Browse in RelayBar… show only while remote folders are shown and RelayBar is installed. Otherwise the page has no title and lists local folders only. The lines the palette shows today for loading, a catalog error with Retry, and a missing RelayBar appear under Recent Folders.
8. **The Remote Files… button.** In RelayBar the button asks Frame for the page when all of these hold: Open in Frame is running, a verified Frame that has the page is installed, and Frame already has its access grant. In every other case it opens the Remote Files window as today. The request names no host, path or file, passes the checks a handoff passes, and grants nothing. Frame comes forward and shows the page. If a file operation is running or a comment is being written, Frame only comes forward. The button's label is unchanged; its help and accessibility hint name what it will open.
9. **Browse in RelayBar….** The action opens the Remote Files window, from the page and from the palette, whether or not RelayBar is already running.
10. **Tests and records.** Tests for the page's rows, order and sections; the two files per folder for local and remote libraries and the missing local file; typing, emphasis, the kept folder heading, hosts and "No matches"; the keys, the first selection and Escape; opening a file into its folder; the Add Path… sheet; every state of item 7; the typing guard; each condition of item 8 and its fallback; refusal of a malformed request; work in progress being left alone; and each app paired with the other from before this task. Snapshots of the page (at rest, typing, no matches, local only, catalog error) and of the sheet, looked at in light and dark, with every window kept off screen. Update the Frame and Remote Files system specs, the ledger and the unreleased notes, and write the verification record.

11. **Install and test.** Raise both build numbers above the published Beta 6 builds (RelayBar 35, Frame 34). Notarize and staple both apps, back up the installed pair, install into `/Applications` and relaunch, RelayBar first. Test the installed pair: signature, ticket and Gatekeeper; Frame reading RelayBar's catalog over the bridge; Browse in RelayBar…'s request opening the Remote Files window; and the popover's Remote Files… bringing Frame forward on the page. Nothing is published.

## Acceptance

- With no folder on show Frame shows the page with the first file selected; Return opens that file inside its folder with the tree revealed, for a local folder and for one on a linked host.
- Each recent folder lists the files last read in it, at most two, and a deleted local file is absent.
- Typing part of the name of a file read earlier in another folder leaves that file under its folder, with the matched letters emphasised and the line about opening a folder. Escape brings the whole page back.
- Add Path… with a host and an absolute path opens that folder. A relative path cannot be opened.
- With Open in Frame running and Frame allowed in, the popover's Remote Files… brings Frame forward on the page. With the plugin off, Frame missing, a Frame from before this task, or no grant, it opens the Remote Files window as before.
- The request cannot open a path or gain access: malformed forms are refused, and a Frame not yet allowed in shows no remote folders.
- While a comment is being written in Frame, Remote Files… brings Frame forward and the document stays.
- Browse in RelayBar… opens the Remote Files window, which uploads, downloads and deletes as before; RelayBar's Remote Files tests pass unchanged.
- The notarized pair is installed in `/Applications`, passes Gatekeeper and runs, and the installed checks of item 11 are recorded.
- `./scripts/test.sh all` passes with warnings as errors, `./scripts/test.sh parity` reports no rows to fix, and `git diff --check` is clean.

## Manual evidence

The click from the popover, where the focus lands, Browse in RelayBar… opening the Remote Files window, and the look of the page in light and dark are checked by the owner in an installed pair. Focus and drawing faults have not shown in off-screen snapshots before, and the tests call the two request handlers directly, so only an installed pair shows the system delivering the requests. The automated evidence is in the [verification record](../../verification/098-start-page.md).
