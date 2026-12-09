# UX parity

Read across for current behaviour in RelayBar and the mobile app. The last column records the direction of change. A dash means the app has no corresponding surface.

### Browsing and opening files

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Folder order | Newest first within folders and files | Same by default, with a saved Name option also used for image positions in Recent | [Folder listing] | Same | Break ties by natural name order. |
| Hidden entries | Count and Show in local and remote folders | Count and Show | [Folder listing] | Same | Show reveals dot names for the current visit. Its accessibility label includes the count in both apps. |
| The reader's reserved folder | `.relaybar` excluded from listings, counts and search | `.relaybar` excluded from listings, counts, pinned places and search | [Reserved names], [Scanner], [Mobile search] | Same | Both document readers reserve the name through one definition. |
| Comments on documents | Passage editor and list, local or on a host, with linked-host operations run by RelayBar's helper; only `.relaybar/` is read | Passage editor and list over SFTP, with attributed replies, source lines and one resolved group; only `.relaybar/` is read | [Reader comments], [Mobile comments], [Helper] | Same | Both readers share anchoring, the file format and Markdown export. Since Task 112 both record a passage's position, find it by one rule that never marks another occurrence by a guess, and draw one mark with an underline. The Mac editor is a card beside the passage; mobile keeps its sheet or popover on purpose, sized for touch. Since Task 113 both split and compare document paths by byte, so a document whose name starts with a combining mark takes comments in both, on a host too. |
| Keeping an item | Pin / Unpin | Pin / Unpin | [Sidebar], [Screen], [Website browser] | Same | Use the pin glyph. |
| Markdown extensions | md, markdown, mdown, mkd | md, markdown, mdown, mkd | [Preview policy], [Grouping] | Same | Group and render all four extensions. |
| Image formats | JPEG and PNG plus More Image Formats | JPEG and PNG plus More Image Formats | [Preview policy] | Same | More Image Formats starts enabled. |
| Video formats | MP4, MOV, M4V | MP4, MOV, M4V | [Preview policy] | Same | Use the same list for opening and labelling video. |
| Companion files | The scanner and the host helper attach ranked sidecars by owner name | Folder row holds the same ordered companions | [Helper], [Grouping], [Reader pairs], [Mobile reader] | Same | Keep folder boundaries, ambiguous stems and independent documents in the shared cases. Since Task 113 both group by the owner's own bytes: a sidecar in another Unicode spelling of its owner's name is not its companion, and two owners whose names differ only in spelling get none; the host helper compares names by code point and never joined the spellings. |
| Size of remote listings | 10,000 entries | 10,000 entries | [Preview policy], [Listing], [Helper], [Transport] | Same | Enforce the shared entry limit. |
| Finding files by name | Library search: every file's name and path in the library; ties newest first | File Search: names and paths in Places; also matches visited titles, with recent files first within a tier | [Search rule], [Reader search], [Mobile search] | Same | Fold case and diacritics, require every word, rank name prefix, word prefix, contains, then path. Since Task 113 both cut a library's or place's root off a path by byte, so a name that starts with a combining mark is found under its own name; mobile keeps two folders whose names differ only in Unicode spelling apart in its index. A hit's id is still its path as characters in both apps, so two such paths give one hit, the better ranked. |
| Start screen | Remote Files… opens the reader on its start page, as does opening RelayBar again while its window is closed; with the window open the folder on show closes, and after the window was closed that folder is kept behind the page, listed first, and comes back as it was left. The field leads; Recent Files (two per folder, up to eight), Recent Folders (this Mac and hosts in one list, newest first, both kinds among the first four, unavailable ones dimmed and last) and Recent Hosts with their count of recent paths, each expanding to its paths with its chevron or → and ←, then the note that recent paths stay on this Mac; each row shows where it is after its name, a host before its path; Add Path…, Open Folder… and the key hints in a bar at the bottom | Home shows Continue reading, Recent, Go to, Places and Websites for one host | [Start page], [Start page view], [Mobile workspace] | Different on purpose | The Mac page spans libraries and hosts; mobile Home belongs to the selected host and includes Places and Websites. Of Task 111's items, mobile already has Recent files as its own section (2) and each place's path under its name (3, on a second line, on purpose for touch); since Task 111 an iPhone Recent row also shows the folder its file is in, as iPad cards already did. Mobile has no unavailable place (4) and no recent paths per host (5): its host row shows the last document read instead. Its typed matches follow the same rule (7). Mobile has no window to close, so Task 110's kept folder has no counterpart there. |
| Choosing a folder on a host | Add Path… lists the folders of the host's home folder, narrows them as a name is typed, goes into and out of folders, and takes a typed or pasted path; a path to a file opens its folder with the file on show; Open waits with a spinner and a failure stays in the sheet with the reason; File ▸ Add Path… and the folder header's menu open it over the folder on show | Home lists the host's home folder and goes into folders; Go to takes a typed path; a path to a file opens its folder with the file on show over it, so Back returns to the folder; a path that fails keeps Go to open with what was typed and the reason | [Start page], [Start page view], [Mobile workspace] | Different on purpose | The Mac start page spans hosts, so the list sits in Add Path…; mobile Home already belongs to one host. The mobile app gets nothing from Task 105. Of Task 109's Add Path… items, Go to already belongs to the screen on show and keeps it; since Task 117 a path to a file and a failure that stays with its reason are the same in both apps. |
| Quick Open | ⌘O finds ordered letters in a bounded names index and recalls recently read files; rows show where each is after its name | ⌘O opens File Search with ordered-letter matching, accented matches in names and snippets, and recents per host | [Search rule], [Quick Open], [Mobile search] | Same | Both pickers share the name tiers, tie breaks and emphasis offsets. Since Task 111 both, and the Mac start page, list letters-in-order matches only while fewer than five names contain the typed text (`SearchMatching.quickMatches`). Since Task 113 the Mac palette and start page cut a host library's root off by byte, as mobile File Search does; both offer one row for two paths that differ only in Unicode spelling, the first listed (Mac) or better ranked (mobile), since a row's id takes them as one. |
| Searching document text | Searches Markdown and plain text locally or, with bounded host searches, on a linked host. Local documents are read before image prompts. Editing capitalization or surrounding spaces during a read preserves all matches in the final results | Indexes Markdown and plain text in Places, displays a matching line and reveals the match | [Reader text], [Mobile search], [Helper] | Same | Both readers require every word across the path, name and body, with a 2 MiB file limit. |
| Find in the open document | Find bar with count, marks and wrapping navigation | Document find with count, marks and wrapping navigation. The website browser also offers WebKit find | [Reader find], [Mobile find], [Website browser] | Same | Both document readers use the same isolated script with ⌘F, ⌘G and ⇧⌘G. Since Task 116 both find bars drive the page through one contract, `FindableViewer`, with its WebKit half shared; the Mac keeps its library marks and WebKit's native find for a page the script cannot count. |
| Going back | Back in the folder header and View ▸ Back (⌘[) step through the folders opened in the window; from the first, the start page; Back cancels a folder being read | The navigation bar's back button returns to the screen before | [Reader library store], [Mobile workspace] | Same | Back returns to what was on show before. Mobile's stack is the system's own. |
| A file row's details | The tree shows each file's date and size when the column has room, and VoiceOver reads them on every row; the folder header shows the folder's path | Folder rows show the date changed and size; the screen's title is the folder | [Sidebar], [Folder] | Same | Name first; date and size beside or under it. |
| A row's actions | Right-click or the row's accessibility actions: Open, Export Exact Copy… or Download Folder…, then Move to Trash or Delete, which VoiceOver announces; ⌘↓ opens the selected row; a double click on a file with no preview offers Export Exact Copy… | A row's context menu: Open for each companion, Pin, Follow log and Delete… | [Sidebar], [Folder], [Mobile delete] | Different on purpose | Mobile saves no copies to the device (see Upload and download), so its menu has no export. Both menus act on the row they were opened on. |
| A folder that fails to open | Remote folder unavailable with Retry, Remove from Recents for a recent folder, and Dismiss back to what was shown before; a host that does not answer gives up after 75 s | Remote folder unavailable with the reason, Retry, Unpin for a folder among the host's Places, and Dismiss back to what was shown before | [Reader library store], [Remote client], [Mobile hosts], [Shared transfer words] | Same | One set of words in `RemoteFolderFailure`. Mobile keeps no recent folders, only Places, so its remembered folder is removed with Unpin where RelayBar offers Remove from Recents (Task 117). The 75 s listing limit belongs to RelayBar's helper; mobile lists over its own SFTP session. |
| Fetching a video from a host | Played from the downloaded original up to 512 MiB; while it is fetched, "Loading video…" with the percentage and bytes, and Cancel | Streams with no size limit; "Streaming is slow. Download and play" downloads it, and while it does, "Loading video…" with the percentage and bytes, and Cancel | [Preview policy], [Remote client], [Mobile workspace], [Shared transfer words] | Same | One `TransferProgress` line in both apps since Task 117. Streaming needs no limit, so mobile keeps none on purpose. |
| A link the reader will not open | A short notice says why it was not opened | The same notice for seven seconds; HTTP, HTTPS and email links go to the system and a link to a file beside the page opens it, as in RelayBar | [Reader renderer], [Mobile reader], [Link notice] | Same | One `ReaderLinkNotice` in both apps since Task 117. |

### Changing remote files

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Deleting remote files | Delete waits 5 seconds with Undo in the notice for any selection, then the broker sends one batch; deleting more restarts the wait; leaving the library or quitting sends nothing, and closing the window leaves the wait running | One file from its context menu, after a confirmation naming the path; Undo for 5 seconds, cancelled when the scene goes inactive or the view leaves; the plugin is off by default | [Reader delete], [Mobile delete] | Different on purpose | Both wait five seconds with Undo and send nothing if the reader goes away. RelayBar's reader does not go away when its window closes (Task 110), so the wait runs on there; mobile has no window to close. Mobile's file menu acts on one file and it has no multiple selection, so it asks first and lacks deleting several files at once. |
| Upload and download | Upload… and Download Folder… for the remote folder on show, Export Exact Copy… with no size limit, one strip with bytes, Cancel and Retry, carried out by the broker | — | [Reader transfers], [Broker] | Same | Uploads are staged on the host and committed whole. The strip shows a percentage with the bytes when the size is known (Task 109). Mobile downloads only a video, for local playback, and has no upload. |
| Adding and removing hosts | Add Path… offers the Add SSH Host sheet, which checks the host; host rows offer Remove Saved Host…, which removes the host with its recent paths | Hosts adds a host, an account endpoint or a pasted SSH command; a host row's menu offers Remove Saved Host…, which removes the host with its places, recents, website tabs, saved password, host key, website data, cached copies and search index | [Start page view], [Broker], [Mobile hosts], [Mobile host removal] | Same | Both ask “Remove this saved host?” and confirm with Remove Saved Host. Nothing on the host changes. |
| Folder history | One history of hosts and folders, which the start page reads. Opening a remote folder records it once; refreshing or moving inside the library does not. Remove from Recents on a recent folder, and Clear Recent Locations… on a remote one or a host row, in the start page and the palette | Recent lists files read on the selected host | [Reader library store], [Broker] | Different on purpose | Mobile Home belongs to one host and recalls files rather than folders. Mobile's Recent has no Remove from Recents; whether it needs one is the owner's call. |
| A host without Python 3 | The broker lists, fetches, uploads, downloads and deletes over SFTP alone and refuses what needs the helper. One notice per host; tiles show file icons, the image on show comes from its original; search covers loaded folder names; comments and archive disabled | Browses, searches and comments over its own SFTP client, which needs no Python | [Broker], [Reader library store] | Different on purpose | Mobile never uses the helper, so a host without Python 3 is like any other there. |
| Archive | Archive and Restore move a file and its companions into a managed `Archive` folder on this Mac or on a host and back | — | [Archive service], [Helper] | Different on purpose | Mobile moves no files into an archive; it reads and comments. A host folder RelayBar archived into appears there as an ordinary folder named Archive. |
| JSON view | Up to 2 MiB pretty-printed, keys sorted, coloured as a JSON code block; larger or invalid JSON as its own text | Same, through the same shared page; JSON over 2 MiB, up to 10 MiB, or invalid JSON as its own text | [Reader page], [Shared JSON], [Shared JSON page], [Mobile reader] | Same | Both readers show `MarkdownRenderer.jsonDocument`. Both take the 2 MiB rule from `MarkdownRenderer.prettyJSON`. |

### Reading and image details

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Markdown layout | Shared renderer | Shared renderer | [Reader page], [Mobile reader] | Same | Keep the common document cases. CRLF and CR line endings are read as LF in both. The Mac reader alone asks for block source positions, which change nothing visible. |
| Images in Markdown | Resolves relative assets | Resolves relative assets through the host file service | [Reader renderer], [Document scheme], [Mobile reader] | Same | Both document readers serve relative images from the document's folder. |
| Rendered Markdown colours | Reader paper and green accents | Reader paper and green accents | [Document paper] | Same | Use the shared light and dark rules. |
| Plain-text page | Escaped text on reader paper | Escaped text on reader paper | [Document paper], [Reader page], [Mobile reader] | Same | Follow the selected appearance for text and source. |
| Markdown size | 10 MiB | 10 MiB | [Preview policy] | Same | Apply the document limit. |
| HTML size | 10 MiB | 10 MiB | [Preview policy] | Same | Apply the document limit. |
| HTML page assets | 32 MiB per asset, 64 MiB total, 128 distinct requests | Same budgets | [Preview policy], [Reader resources], [Document scheme] | Same | Bound resources per page. |
| PNG text | Shared Swift reader; on a host, the helper reads text with Pillow | Shared Swift reader | [Helper], [PNG reader] | Same | Read Latin-1 and international text, including compressed chunks. |
| Embedded PNG text limits | 1 MiB per chunk, 2 MiB per image | Same | [Preview policy], [PNG reader], [Helper] | Same | Bound decompressed text. |
| Image details | Prompt, negative prompt, settings, camera; on a host the helper supplies text and EXIF | Same | [Image details], [Reader metadata], [Mobile reader] | Same | Use the shared labels and field order. |
| Graph in the Prompt field | Suppresses object-shaped prompt text; the helper forwards raw metadata | Suppresses node graphs for display and prompt search | [Helper], [Reader metadata], [Mobile reader], [Observers], [Screen] | Same | Keep workflow graphs out of the prompt. |
| Companion text budget | 32 files, 2 MiB each, 256,000 characters total | Same limits | [Preview policy], [Helper], [Reader metadata], [Mobile reader] | Same | Clip decoded text to the remaining budget. |
| Notebooks and tables | Notebook Preview and Table Preview, on by default: cells and saved output, or a CSV or TSV table, rendered on the reader's paper with Rendered/Source, find and comments; a table needs "Text files" and a notebook "Other files" on too. A file over 2 MiB, one the page refuses (bad quoting, more than 100,000 cells, an invalid, pre-v4 or over-2,048-cell notebook), or one whose plugin is off reads as text as before, with no error | Notebook Preview and Table Preview, on by default: the same pages; a table over 2 MiB shows the preview limit error and one the page refuses shows its parse error; with Table Preview off a table reads as text | [Structured reader], [Preview policy], [Reader page], [Mobile reader] | Different on purpose | One `StructuredPreview` page and one pair of plugin descriptors (`PreviewPlugins.notebook`, `PreviewPlugins.table`) since Task 116. Two differences stay on purpose: RelayBar lays the page on its paper palette, which the mobile page has not had, and falls back to text for a file it cannot render, because before it rendered tables it showed every such file as text and refusing one now would be a regression; mobile always rendered these and was left unchanged. Since the review of Task 116 (finding C), both apps record a comment's exact line on a rendered table or notebook from the shared page's cell and line marks, and both open a table or notebook in Source when an open comment only its text holds would read "Passage changed" rendered; one `StructuredPreview.opensAsText` decides it for both. |
| Which viewer opens a file | One `ReaderViewer` value (page, image, video) read from the format; every site switches over it with no default | The same value, read from the document's format | [Viewer value] | Same | A new viewer, such as Task 118's PDF, is a case the compiler asks for at each site in both apps. |
| Motion between states | One definition: 0.12 s for a small change, 0.18 s for content, 0.24 s for a part that takes space, 0.3 s before a spinner; arriving eases out, leaving eases in; Reduce Motion keeps fades and drops movement; one switch turns motion off for tests and the interface check | The same definition, timings and Reduce Motion reading | [Motion], [Content swap] | Same | Tune the numbers in `Motion` only. Since Task 119 both apps fade thumbnails in, slide the find bar, fade notices, Go to or Open Quickly in rising a little, and scroll the page smoothly to a heading or a find match out of view. |
| A file replacing another | The file before stays until the next is drawn, then the next fades in over it; after 0.3 s the file before fades out and the spinner fades in; the top row changes at once; a Markdown page's outline does not blink | On iPad the same hold and fade for documents and images, with the top row arriving with the content; a Markdown page appears at its reading position, never its top first, on iPhone and iPad | [Content swap], [Reader renderer], [Mobile workspace], [Screen] | Different on purpose | The mobile reader's top row carries the title read from the file, so it cannot change before the file is read; iPhone opens each file with a navigation push, which keeps the system's motion. |

### PDFs

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Viewing a PDF | A PDF on this Mac or a host shows its pages in one continuous column on the reader's paper, light and dark, with 20 points of paper at the sides and between pages and 16 above the first; it opens at the top of its first page; the "PDF" chip and the `doc.richtext` glyph; "PDF" in Settings switches it per kind, and off it shows "No text preview." as before; its details (Type, File size and the rest) beside the pages, under the outline when it has one | The same column of pages on the reader's paper with PDFKit's own narrow paper around them, built in as video is; the `doc.richtext` glyph in rows and tiles; "Page N of M" also at the head of "On this page", where a Markdown file shows its minutes left | [PDF reading], [PDF viewer], [Mobile PDF], [Viewer value] | Different on purpose | One `PDFReading` in both apps since Task 118. Mobile has no kind chips, so it shows the glyph alone, and keeps PDFKit's narrow paper on a phone's width. The Source switch and comments are offered for a PDF in neither app. |
| Find in a PDF | The find bar, its keys and its wording drive the PDF through `FindableViewer`: count, wrapping steps and marks; the search runs off the main thread, the next keystroke or leaving the file stops it, and a query overtaken never answers; while it runs the bar counts nothing and the marks before are gone, and Return or Shift-Return then goes to the first or last match once it answers; page text read is kept for the next query | The same through its own find bar | [PDF reading], [Reader find], [Mobile find] | Same | One `PDFFind` in both apps, ignoring case and accents as the page's find does, stopping at 5,000. |
| A PDF's outline | In "On this page", with the rail's rows; a nested entry is indented as a third-level heading is; choosing a row goes to its place; hidden when the PDF has none | In "On this page" (beside the page on a wide iPad, a panel or popover otherwise), with its rows indented by level | [PDF reading], [PDF viewer], [Mobile PDF] | Same | Each app keeps the nesting its rail gives headings: RelayBar's rail has one indent, mobile indents by level. |
| A PDF's size limit | 100 MiB, counted in the bytes read; a host's PDF comes through the download of originals and its disk cache; over the limit, "Can’t display this PDF" with "This file exceeds the PDF preview limit.", Export Exact Copy… for a host's file, and Open in Default App; a local file that changes while it is read says "File is changing. Retry shortly." | 100 MiB, read whole; a PDF of at most 64 MiB is kept in the document cache so a saved one opens offline, a larger one opens only while connected; over the limit, "File exceeds the reading limit." as for any file too large | [Preview policy], [Reader formats], [Mobile reader] | Same | One `PreviewLimits.pdf`; each app words a file too large as it already did. The 64 MiB offline rule is mobile's own: RelayBar has no offline cache of a host's PDF. |
| A locked or damaged PDF | "Can’t display this PDF" with "This PDF is protected by a password." or "The file may be damaged or unavailable.", Retry, as the page viewer offers for any document that failed, and Open in Default App; Refresh tries a PDF that failed again | The same message in place of the pages, with Share file and Save to Files in the reader's menu | [PDF reading], [PDF viewer], [Mobile PDF] | Same | One `PDFReadingFailure`; no password field in either app. Retry follows each app's reader: RelayBar's page viewer offers it for any document, the mobile reader for no kind of file. |
| A PDF's text in file search and its first page in tiles | While PDF is on in Settings, a PDF in a folder on this Mac is searched by its text (at most 100 MiB read, 2,000 pages, 2 MiB of text, off the main thread, nothing read of a locked or damaged file) and its tile shows its first page, kept and redone as an image's is; a PDF on a host shows the glyph and is searched by name | A PDF is searched by name and shows the glyph | [Reader text], [Reader formats], [Folder] | Different on purpose | Either for a host would fetch every PDF whole: host search runs on the host and mobile indexes only text files it has read (Task 118, Delivery Boundary). |
| Links in a PDF | A clicked link is taken as a link in a host's page: HTTP, HTTPS and email links open at once in the system's app, without asking, any other gets the notice; nothing opens by itself, and actions other than links (Launch, JavaScript, SubmitForm, a link to another file PDFKit cannot name) are taken away when the PDF is read | The same; PDFKit's own long press on a page's annotations is switched off | [PDF reading], [Link notice] | Same | `PDFReading.neutralize` in both apps. |
| A PDF's zoom | Each PDF opens fitted to the width of its column, whatever the one before was zoomed to; a change of width fits it again until the person zooms it; zoom runs from a quarter of the fit to eight times actual size | The same, by pinch | [PDF fit], [PDF viewer], [Mobile PDF] | Same | One `PDFFit` in both apps since the review of Task 118. |
| The page on show | "Page 3 of 12" at the bottom centre of the pages when the page changes, by a scroll, a find step or an outline row, and once as a PDF of more than one page opens; it fades 1.5 seconds after the last change, never shows for a single page and takes no clicks; VoiceOver reads it as the pages' value | The same | [Page capsule], [PDF viewer], [Mobile PDF] | Same | One `PageCapsule` in both apps; it fades with the small-state timing, only fades under Reduce Motion and comes and goes at once with motion off. |
| A PDF that changes or is replaced | Read again only when the file itself changes, keeping page, zoom and find's match; a change elsewhere in the folder or Refresh leaves it; another PDF in its place holds the one before as a picture that takes no clicks or keys, find lets go of it, and the spinner with the fetch's progress comes after the wait; ready once its first page is drawn, or after the spinner's wait at most | The same: an unchanged file is not read again, a changed one keeps its page and zoom, the screen before is held, and ready once the first page is drawn or after the wait | [PDF viewer], [Mobile PDF], [Content swap] | Same | Task 119's swap in both apps. |

### Websites and connections

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Web service noun | Website Labels | Website Labels | [Preview policy], [Tunnel list], [Website browser] | Same | Use Website for the page and tunnel for the forwarding rule. |
| Website name | Known product, then page title | Known product, then page title | [Website name policy] | Same | Use the same recognition order and title limit. |
| Host-key failure | Distinct changed and untrusted key messages, in the popover and the reader | Same | [Connection failures], [SFTP], [Transport] | Same | Verify the fingerprint before trusting the key. |
| Connection failure | Title and recovery for each recognized cause, in the popover and the reader | Same for recognized causes | [Connection failures], [SFTP], [Transport], [Website browser] | Same | Keep generic reachability wording when SSH reports no specific cause. |
| Shared plugin text | One catalog: Website Labels, Prompt Search, Comments and appearance among them | Website Labels, Prompt Search and appearance | [Preview policy], [Paper appearance] | Same | Use one title and summary per shared plugin, including More Image Formats. The appearance summary names no app. Since Task 114 Prompt Search, More Image Formats, Notebook Preview, Table Preview and Paper Appearance are each one descriptor in both apps, so their icons match too (Prompt Search is `text.magnifyingglass`); Website Labels keeps one title, summary and icon but two ids, `services` on the Mac and `service-labels` on mobile, because no plugin id changes. |

### Plugins

| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|
| Plugins screen | Plugins… in the RelayBar menu: the list with the system switch, row summaries and Retry on a plugin in trouble; the Feature Map with the legend of five states; an inspector with the feature's state, needs, offers, what unloads with it and Show on Map | iPhone: the grouped list with a status line per plugin, per-host choices and the host filter, and each plugin's page; iPad: the list, the Feature Map with the same five states and Plugin, and the inspector; a failed feature offers Retry on both | [Composer], [Plugin map], [Plugin inspector], [Mac plugins], [Mobile plugins] | Different on purpose | Since Task 114 one map canvas, one inspector and one legend in `CompositionUI` draw both apps, each in its own style, and each plugin's “Turning it off” list names every node its switch loads or reloads, from the descriptor's `features` and `reconfigures`. The Mac keeps one window without groups, status lines, per-host choices or a host filter, because RelayBar holds no per-host plugin choice; mobile keeps its touch layouts. |

### Counting rules

**Definitions.** Count one per backticked source excerpt in the inventory below that still exists in the linked file. Count a format registry, switch or named extension set as one table, a light/dark palette as one palette, and a PNG extraction implementation as one reader (including Pillow). Count each separately set byte or count budget listed below, including equal values in different definitions. The inventory tracks cross-app preview, directory and label policies. A lookup, an individual format check inside a renderer, and a transport implementation detail add no entry. When a definition moves or is shared, update the inventory. A missing excerpt prints a diagnostic.

| Kind | Source | Definitions |
|---|---|---|
| PNG | [Helper] | `im.text if im.format == 'PNG'` |
| Limit | [Structured reader] | `static let limit = 2 << 20` |

**Fixture coverage.** The grouping and Markdown counts include one case per named entry in [Grouping fixtures] and one per HTML reference page alongside [ordinary] and [extended]. Count a grouping case in the numerator when both the [Mac grouping test] and [mobile grouping test] enumerate the whole fixture array. Count a Markdown case when both the [Mac Markdown test] and [mobile Markdown test] select its name in their fixture loops. This measures test wiring. The mobile Markdown test checks the complete stylesheet and paper palette before comparing the fixture markup.

The browsing cases in [Browsing fixtures] cover both sort orders, hidden names, image metadata and connection failures. The [Mac browsing test] and [mobile grouping test] run those cases and read every PNG in the fixture directory. The Mac suite also sends those PNGs through the host helper when Pillow is configured.

The search cases in [Search fixtures] cover the rank tiers, every word, diacritics, quotes and a blank query. A case counts when both the [Mac search test] and [mobile search test] loop over the whole fixture enum.

**Outstanding rows.** Count each behaviour whose Status cell reads “To fix”. The total line repeats the three measures together. The check fails for a missing linked file, or for a behaviour table whose columns are not Behaviour, RelayBar, Mobile, Where decided, Status and Direction.

[Listing]: ../../../Apps/RelayBar/Sources/RelayBar/RemoteFile.swift
[Helper]: ../../../Apps/RelayBar/Sources/RelayBar/ReaderRemoteHelper.swift
[SFTP]: ../../../Apps/RelayBar/Sources/RelayBar/SFTPRemoteFileService.swift
[Relay labels]: ../../../Apps/RelayBar/Sources/RelayBar/ServiceLabels.swift
[Tunnel list]: ../../../Apps/RelayBar/Sources/RelayBar/RelayBarRootView.swift
[Composer]: ../../../Packages/AppComposition/Sources/CompositionUI/PluginComposer.swift
[Plugin map]: ../../../Packages/AppComposition/Sources/CompositionUI/FeatureMapCanvas.swift
[Plugin inspector]: ../../../Packages/AppComposition/Sources/CompositionUI/FeatureInspector.swift
[Mac plugins]: ../../../Packages/AppComposition/Sources/CompositionUI/PluginComposerView.swift
[Mobile plugins]: ../../../Packages/AppComposition/Sources/CompositionUI/MobilePluginsWorkspace.swift
[Relay plugins]: ../../../Apps/RelayBar/Sources/RelayBar/RelayPlugins.swift
[Scanner]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/FileScanner.swift
[Sidebar]: ../../../Apps/RelayBar/Sources/ReaderViews/Views/FolderSidebar.swift
[Photo format]: ../../../Apps/RelayBar/Sources/ReaderKit/Models/PhotoItem.swift
[Reader formats]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/ReaderComposition.swift
[Reader page]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/DocumentHTML.swift
[Reader renderer]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/DocumentRenderer.swift
[Reader resources]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/DocumentResources.swift
[Reader pairs]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/AssetPairing.swift
[Reader metadata]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/ImageMetadataReader.swift
[Reader sidecars]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/SidecarReader.swift
[Remote client]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/RelayRemoteClient.swift
[Reserved names]: ../../../Packages/AppComposition/Sources/DocumentReview/ReaderReservedNames.swift
[Archive service]: ../../../Apps/RelayBar/Sources/ReaderKit/Services/ArchiveService.swift
[Reader comments]: ../../../Apps/RelayBar/Sources/ReaderKit/Comments/DocumentComments.swift
[Folder]: ../../../Apps/RelayBarMobile/Sources/MobileUI/FolderScreen.swift
[Screen]: ../../../Apps/RelayBarMobile/Sources/MobileUI/ReaderScreen.swift
[Mobile reader]: ../../../Apps/RelayBarMobile/Sources/MobileCore/Reader.swift
[Document scheme]: ../../../Apps/RelayBarMobile/Sources/MobileCore/DocumentScheme.swift
[Observers]: ../../../Apps/RelayBarMobile/Sources/MobileCore/Registries.swift
[Transport]: ../../../Apps/RelayBarMobile/Sources/MobileCore/TransportAdapter.swift
[Mobile labels]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ServiceLabels.swift
[Website browser]: ../../../Apps/RelayBarMobile/Sources/MobileUI/ServiceBrowser.swift
[Grouping]: ../../../Packages/AppComposition/Sources/AssetGrouping/AssetCompanionNames.swift
[Grouping fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/CompanionGroupingFixtures.swift
[Mac grouping test]: ../../../Apps/RelayBar/Tests/ReaderKitTests/AssetTests.swift
[Mobile grouping test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/RemainingReadersTests.swift
[Mac Markdown test]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferenceOutputTests.swift
[Mobile Markdown test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/MobileTests.swift
[ordinary]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferencePages/ordinary.html
[extended]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferencePages/extended.html
[Preview policy]: ../../../Packages/AppComposition/Sources/PreviewSupport/PreviewPolicy.swift
[Website name policy]: ../../../Packages/AppComposition/Sources/PreviewSupport/WebsiteName.swift
[Document paper]: ../../../Packages/AppComposition/Sources/HouseStyle/DocumentPaper.swift
[Motion]: ../../../Packages/AppComposition/Sources/HouseStyle/Motion.swift
[Content swap]: ../../../Packages/AppComposition/Sources/HouseStyle/ContentSwap.swift
[Viewer value]: ../../../Packages/AppComposition/Sources/PreviewSupport/ReaderViewer.swift
[Structured reader]: ../../../Packages/AppComposition/Sources/DocumentReview/StructuredPreview.swift
[Paper appearance]: ../../../Packages/AppComposition/Sources/HouseStyle/PaperAppearance.swift
[Folder listing]: ../../../Packages/AppComposition/Sources/PreviewSupport/FolderListing.swift
[Shared transfer words]: ../../../Packages/AppComposition/Sources/PreviewSupport/TransferProgress.swift
[Link notice]: ../../../Packages/AppComposition/Sources/MarkdownRendering/ReaderLinkNotice.swift
[PNG reader]: ../../../Packages/AppComposition/Sources/PreviewSupport/PNGTextReader.swift
[Image details]: ../../../Packages/AppComposition/Sources/PreviewSupport/ImageDetails.swift
[Connection failures]: ../../../Packages/AppComposition/Sources/PreviewSupport/ConnectionFailure.swift
[Browsing fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/BrowsingFixtures.swift
[Search rule]: ../../../Packages/AppComposition/Sources/PreviewSupport/SearchMatching.swift
[Start page]: ../../../Apps/RelayBar/Sources/ReaderKit/Search/StartPage.swift
[Quick Open]: ../../../Apps/RelayBar/Sources/ReaderKit/Search/QuickOpen.swift
[Search fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/SearchRuleFixtures.swift
[Reader search]: ../../../Apps/RelayBar/Sources/ReaderKit/Search/LibrarySearch.swift
[Reader text]: ../../../Apps/RelayBar/Sources/ReaderKit/Search/DocumentTextSource.swift
[Mobile search]: ../../../Apps/RelayBarMobile/Sources/MobileCore/FileSearch.swift
[Mac search test]: ../../../Apps/RelayBar/Tests/ReaderKitTests/LibrarySearchEngineTests.swift
[Mobile search test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchTests.swift
[Mac browsing test]: ../../../Apps/RelayBar/Tests/RelayBarTests/ReaderRemoteHelperTests.swift

[Reader find]: ../../../Apps/RelayBar/Sources/ReaderKit/Search/DocumentFind.swift
[Mobile find]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ReaderFind.swift
[Mobile comments]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ReaderComments.swift
[Reader delete]: ../../../Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+RowActions.swift
[Reader library store]: ../../../Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore.swift
[Reader transfers]: ../../../Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+Transfers.swift
[Broker]: ../../../Apps/RelayBar/Sources/RelayBar/RemoteFileBroker.swift
[Start page view]: ../../../Apps/RelayBar/Sources/ReaderViews/Views/StartPageView.swift
[Shared JSON]: ../../../Packages/AppComposition/Sources/MarkdownRendering/CodeHighlighter.swift
[Shared JSON page]: ../../../Packages/AppComposition/Sources/MarkdownRendering/MarkdownRenderer.swift
[Mobile workspace]: ../../../Apps/RelayBarMobile/Sources/MobileUI/HostWorkspace.swift
[Mobile hosts]: ../../../Apps/RelayBarMobile/Sources/MobileUI/MobileScreen.swift
[Mobile host removal]: ../../../Apps/RelayBarMobile/Sources/MobileCore/CompositionTree.swift
[Mobile delete]: ../../../Apps/RelayBarMobile/Sources/MobileCore/FilePlugins.swift
[PDF reading]: ../../../Packages/AppComposition/Sources/DocumentReview/PDFReading.swift
[PDF viewer]: ../../../Apps/RelayBar/Sources/ReaderViews/Views/PDFReader.swift
[Mobile PDF]: ../../../Apps/RelayBarMobile/Sources/MobileUI/PDFPane.swift
[PDF fit]: ../../../Packages/AppComposition/Sources/DocumentReview/PDFFit.swift
[Page capsule]: ../../../Packages/AppComposition/Sources/HouseStyle/PageCapsule.swift
