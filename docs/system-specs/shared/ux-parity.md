# UX parity

Read across for current behaviour. The last column records the direction of change. A dash means the app has no corresponding surface.

### Browsing and opening files

| Behaviour | RelayBar | Frame | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|---|
| Folder order | Newest first within folders and files | Same | Same by default, with a saved Name option also used for image positions in Recent | [Folder listing] | Same | Break ties by natural name order. |
| Hidden entries | Count and Show | Count and Show in local and remote folders | Count and Show | [Folder listing] | Same | Show reveals dot names for the current visit. Its accessibility label includes the count in all three apps. |
| Frame’s reserved folder | Show reveals the metadata folder for file management | Excluded from listings, counts and search | Excluded from listings, counts, pinned places and search | [Reserved names], [Scanner], [Mobile search] | Different on purpose | RelayBar’s file manager can reveal and remove metadata. Both document readers reserve the folder. |
| Comments on documents | Provides the linked-host operations for Frame | Passage editor and list, local or linked | Passage editor and list over SFTP, with attributed replies, source lines and one resolved group | [Frame comments], [Mobile comments], [Helper] | Same | Both readers share anchoring, the file format and Markdown export. RelayBar hands documents to Frame. |
| Keeping an item | — | Pin / Unpin | Pin / Unpin | [Sidebar], [Screen], [Website browser] | Same | Use the pin glyph. |
| Markdown extensions | md, markdown, mdown, mkd | md, markdown, mdown, mkd | md, markdown, mdown, mkd | [Preview policy], [Grouping] | Same | Group and render all four extensions. |
| Image formats | JPEG and PNG plus More Image Formats | JPEG and PNG plus More Image Formats | JPEG and PNG plus More Image Formats | [Preview policy] | Same | More Image Formats starts enabled. |
| Video formats | MP4, MOV, M4V | MP4, MOV, M4V | MP4, MOV, M4V | [Preview policy] | Same | Use the same list for opening and labelling video. |
| Companion files | Bridge groups by owner name | Scanner attaches ranked sidecars | Folder row holds the same ordered companions | [Helper], [Grouping], [Frame pairs], [Reader] | Same | Keep folder boundaries, ambiguous stems and independent documents in the shared cases. |
| Size of remote listings | 10,000 entries | 10,000 entries | 10,000 entries | [Preview policy], [Listing], [Helper], [Transport] | Same | Enforce the shared entry limit. |
| Finding files by name | — | Library search: every file's name and path in the library; ties newest first | File Search: names and paths in Places; also matches visited titles, with recent files first within a tier | [Search rule], [Frame search], [Mobile search] | Same | Fold case and diacritics, require every word, rank name prefix, word prefix, contains, then path. |
| Start screen | Remote Files… opens the reader on its start page, never the folder last on show, as does opening RelayBar again while the reader is closed; Upload and Download… there opens the Remote Files window | Recent folders and files span hosts and this Mac | Home shows Continue reading, Recent, Go to, Places and Websites for one host | [Start page], [Quick Open] | Different on purpose | The Mac page spans libraries. Mobile Home belongs to the selected host and includes Places and Websites. |
| Quick Open | Supplies a bounded names index to Frame | ⌘O finds ordered letters and recalls recently read files | ⌘O opens File Search with ordered-letter matching, accented matches in names and snippets, and recents per host | [Search rule], [Quick Open], [Mobile search] | Same | Both pickers share the name tiers, tie breaks and emphasis offsets. |
| Searching document text | Runs bounded host searches for Frame | Searches Markdown and plain text locally or on a linked host. Local documents are read before image prompts. Editing capitalization or surrounding spaces during a read preserves all matches in the final results | Indexes Markdown and plain text in Places, displays a matching line and reveals the match | [Frame text], [Mobile search], [Helper] | Same | Both readers require every word across the path, name and body, with a 2 MiB file limit. |
| Find in the open document | Remote Files hands documents to Frame | Find bar with count, marks and wrapping navigation | Document find with count, marks and wrapping navigation. The website browser also offers WebKit find | [Frame find], [Mobile find], [Website browser] | Same | Both document readers use the same isolated script with ⌘F, ⌘G and ⇧⌘G. |

### Changing remote files

| Behaviour | RelayBar | Frame | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|---|
| Deleting remote files | The Remote Files window waits with its own Undo until Task 100 removes it | Delete waits 5 seconds with Undo in the notice for any selection, then sends one batch; deleting more restarts the wait; leaving the library, closing the reader or quitting sends nothing | One file from its context menu, after a confirmation naming the path; Undo for 5 seconds, cancelled when the scene goes inactive or the view leaves; the plugin is off by default | [Frame delete], [Mobile delete] | Different on purpose | All wait five seconds with Undo and send nothing if the reader goes away. Mobile's file menu acts on one file and it has no multiple selection, so it asks first and lacks deleting several files at once. |
| Upload and download | Remote Files window: Upload…, Download…, Download Folder… | Upload… and Download Folder… for the remote folder on show, Export Exact Copy… with no size limit, one strip with bytes, Cancel and Retry | — | [Frame transfers], [Broker] | Same | The reader uses the window's staged upload and download. Mobile downloads only a video, for local playback, and has no upload. |
| Adding and removing hosts | Add SSH Host checks the host; a saved host can be removed with its recent paths | Add Path… offers the same Add SSH Host sheet, checked by RelayBar; host rows offer Remove Saved Host… | Hosts adds a host, an account endpoint or a pasted SSH command; a host row's menu offers Remove Saved Host…, which removes the host with its places, recents, website tabs, saved password, host key, website data, cached copies and search index | [Start page view], [Broker], [Mobile hosts], [Mobile host removal] | Same | All three ask “Remove this saved host?” and confirm with Remove Saved Host. Nothing on the host changes. |
| Folder history | One history of hosts and folders, which the start page reads | Opening a remote folder records it once; refreshing or moving inside the library does not | Recent lists files read on the selected host | [Frame library store], [Broker] | Different on purpose | Mobile Home belongs to one host and recalls files rather than folders. |
| A host without Python 3 | The broker lists, fetches, uploads, downloads and deletes over SFTP alone, and refuses what needs the helper | One notice per host; tiles show file icons, the image on show comes from its original; search covers loaded folder names; comments and archive disabled | Browses, searches and comments over its own SFTP client, which needs no Python | [Broker], [Frame library store] | Different on purpose | Mobile never uses the helper, so a host without Python 3 is like any other there. |
| JSON view | Remote Files window: native JSON view up to 2 MiB until Task 100 removes it | Up to 2 MiB pretty-printed, keys sorted, coloured as a JSON code block; larger or invalid JSON as its own text | Same, through the same shared page; JSON over 2 MiB, up to 10 MiB, or invalid JSON as its own text | [Frame page], [Shared JSON], [Shared JSON page], [Reader] | Same | Both readers show `MarkdownRenderer.jsonDocument`. Mobile takes the 2 MiB rule from `MarkdownRenderer.prettyJSON`; Frame still has its own copy of that rule. |

### Reading and image details

| Behaviour | RelayBar | Frame | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|---|
| Markdown layout | Shared renderer | Shared renderer | Shared renderer | [Relay Markdown], [Frame page], [Reader] | Same | Keep the common document cases. CRLF and CR line endings are read as LF in all three. Frame alone asks for block source positions, which change nothing visible. |
| Images in Markdown | Placeholder for a relative image | Resolves relative assets | Resolves relative assets through the host file service | [Relay Markdown], [Frame renderer], [Document scheme], [Reader] | Different on purpose | Preserve RelayBar’s self-contained preview and the readers’ file-backed images. |
| Rendered Markdown colours | Reader paper and green accents | Reader paper and green accents | Reader paper and green accents | [Document paper] | Same | Use the shared light and dark rules. |
| Plain-text page | — | Escaped text on reader paper | Escaped text on reader paper | [Document paper], [Frame page], [Reader] | Same | Follow the selected appearance for text and source. |
| Markdown size | 10 MiB | 10 MiB | 10 MiB | [Preview policy] | Same | Apply the document limit. |
| HTML size | 10 MiB | 10 MiB | 10 MiB | [Preview policy] | Same | Apply the document limit. |
| HTML page assets | 32 MiB per asset, 64 MiB total, 128 distinct requests | Same budgets | Same budgets | [Preview policy], [Relay HTML], [Frame resources], [Document scheme] | Same | Bound resources per page. |
| PNG text | Bridge reads text with Pillow | Shared Swift reader | Shared Swift reader | [Helper], [PNG reader] | Same | Read Latin-1 and international text, including compressed chunks. |
| Embedded PNG text limits | 1 MiB per chunk, 2 MiB per image | Same | Same | [Preview policy], [PNG reader], [Helper] | Same | Bound decompressed text. |
| Image details | Helper supplies text and EXIF to Frame | Prompt, negative prompt, settings, camera | Same | [Image details], [Frame metadata], [Reader] | Same | Use the shared labels and field order. |
| Graph in the Prompt field | Helper forwards raw metadata | Suppresses object-shaped prompt text | Suppresses node graphs for display and prompt search | [Helper], [Frame metadata], [Reader], [Observers], [Screen] | Same | Keep workflow graphs out of the prompt. |
| Companion text budget | 32 files, 2 MiB each, 256,000 characters total | Same limits | Same limits | [Preview policy], [Helper], [Frame metadata], [Reader] | Same | Clip decoded text to the remaining budget. |

### Websites and connections

| Behaviour | RelayBar | Frame | Mobile | Where decided | Status | Direction |
|---|---|---|---|---|---|---|
| Web service noun | Website Labels | — | Website Labels | [Preview policy], [Tunnel list], [Website browser] | Same | Use Website for the page and tunnel for the forwarding rule. |
| Website name | Known product, then page title | — | Known product, then page title | [Website name policy] | Same | Use the same recognition order and title limit. |
| Host-key failure | Distinct changed and untrusted key messages | Receives the RelayBar message | Same | [Connection failures], [SFTP], [Transport] | Same | Verify the fingerprint before trusting the key. |
| Connection failure | Title and recovery for each recognized cause | Receives the RelayBar message | Same for recognized causes | [Connection failures], [SFTP], [Transport], [Website browser] | Same | Keep generic reachability wording when SSH reports no specific cause. |
| Shared plugin text | One catalog with the reader's plugins: Website Labels, Prompt Search, Comments and appearance | Listed in RelayBar's catalog | Website Labels, Prompt Search and appearance | [Preview policy], [Paper appearance] | Same | Use one title and summary per shared plugin, including More Image Formats. The appearance summary names no app. |

### Counting rules

**Definitions.** Count one per backticked source excerpt in the inventory below that still exists in the linked file. Count a format registry, switch or named extension set as one table, a light/dark palette as one palette, and a PNG extraction implementation as one reader (including Pillow). Count each separately set byte or count budget listed below, including equal values in different definitions. The inventory tracks cross-app preview, directory and label policies. A lookup, an individual format check inside a renderer, and a transport implementation detail add no entry. When a definition moves or is shared, update the inventory. A missing excerpt prints a diagnostic.

| Kind | Source | Definitions |
|---|---|---|
| PNG | [Helper] | `im.text if im.format == 'PNG'` |
| Limit | [Relay JSON] | `maximumByteCount = 2 *` |
| Limit | [Relay video] | `maximumByteCount: Int64 = 512 *` |
| Limit | [Structured reader] | `static let limit = 2 << 20` |

**Fixture coverage.** The grouping and Markdown counts include one case per named entry in [Grouping fixtures] and one per HTML reference page alongside [ordinary] and [extended]. Count a grouping case in the numerator when both the [Mac grouping test] and [mobile grouping test] enumerate the whole fixture array. Count a Markdown case when both the [Mac Markdown test] and [mobile Markdown test] select its name in their fixture loops. This measures test wiring. The mobile Markdown test checks the complete stylesheet and paper palette before comparing the fixture markup.

The browsing cases in [Browsing fixtures] cover both sort orders, hidden names, image metadata and connection failures. The [Mac browsing test] and [mobile grouping test] run those cases and read every PNG in the fixture directory. The Mac suite also sends those PNGs through the bridge helper when Pillow is configured.

The search cases in [Search fixtures] cover the rank tiers, every word, diacritics, quotes and a blank query. A case counts when both the [Mac search test] and [mobile search test] loop over the whole fixture enum.

**Outstanding rows.** Count each behaviour whose Status cell reads “To fix”. The total line repeats the three measures together. Only a missing linked file makes the check fail.

[Bridge]: ../../../Apps/RelayBar/Sources/RelayBar/FrameBridgeBroker.swift
[Listing]: ../../../Apps/RelayBar/Sources/RelayBar/RemoteFile.swift
[Helper]: ../../../Apps/RelayBar/Sources/RelayBar/FrameRemoteHelper.swift
[Relay formats]: ../../../Apps/RelayBar/Sources/RelayBar/RemotePreviewPlugins.swift
[Relay Markdown]: ../../../Apps/RelayBar/Sources/RelayBar/MarkdownPreview.swift
[Relay HTML]: ../../../Apps/RelayBar/Sources/RelayBar/HTMLPreview.swift
[Relay JSON]: ../../../Apps/RelayBar/Sources/RelayBar/RemoteFilesModel.swift
[Relay video]: ../../../Apps/RelayBar/Sources/RelayBar/RemoteVideoPreview.swift
[SFTP]: ../../../Apps/RelayBar/Sources/RelayBar/SFTPRemoteFileService.swift
[Relay labels]: ../../../Apps/RelayBar/Sources/RelayBar/ServiceLabels.swift
[Tunnel list]: ../../../Apps/RelayBar/Sources/RelayBar/RelayBarRootView.swift
[Relay plugins]: ../../../Apps/RelayBar/Sources/RelayBar/RelayPlugins.swift
[Scanner]: ../../../Apps/Frame/Sources/FrameKit/Services/FileScanner.swift
[Sidebar]: ../../../Apps/Frame/Sources/Frame/Views/FolderSidebar.swift
[Photo format]: ../../../Apps/Frame/Sources/FrameKit/Models/PhotoItem.swift
[Frame formats]: ../../../Apps/Frame/Sources/FrameKit/Services/FrameComposition.swift
[Frame page]: ../../../Apps/Frame/Sources/FrameKit/Services/DocumentHTML.swift
[Frame renderer]: ../../../Apps/Frame/Sources/FrameKit/Services/DocumentRenderer.swift
[Frame resources]: ../../../Apps/Frame/Sources/FrameKit/Services/DocumentResources.swift
[Frame pairs]: ../../../Apps/Frame/Sources/FrameKit/Services/AssetPairing.swift
[Frame metadata]: ../../../Apps/Frame/Sources/FrameKit/Services/ImageMetadataReader.swift
[Frame sidecars]: ../../../Apps/Frame/Sources/FrameKit/Services/SidecarReader.swift
[Remote client]: ../../../Apps/Frame/Sources/FrameKit/Services/RelayRemoteClient.swift
[Reserved names]: ../../../Packages/AppComposition/Sources/DocumentReview/FrameReservedNames.swift
[Frame comments]: ../../../Apps/Frame/Sources/FrameKit/Comments/DocumentComments.swift
[Folder]: ../../../Apps/RelayBarMobile/Sources/MobileUI/FolderScreen.swift
[Screen]: ../../../Apps/RelayBarMobile/Sources/MobileUI/ReaderScreen.swift
[Reader]: ../../../Apps/RelayBarMobile/Sources/MobileCore/Reader.swift
[Document scheme]: ../../../Apps/RelayBarMobile/Sources/MobileCore/DocumentScheme.swift
[Observers]: ../../../Apps/RelayBarMobile/Sources/MobileCore/Registries.swift
[Transport]: ../../../Apps/RelayBarMobile/Sources/MobileCore/TransportAdapter.swift
[Mobile labels]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ServiceLabels.swift
[Website browser]: ../../../Apps/RelayBarMobile/Sources/MobileUI/ServiceBrowser.swift
[Grouping]: ../../../Packages/AppComposition/Sources/AssetGrouping/AssetCompanionNames.swift
[Grouping fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/CompanionGroupingFixtures.swift
[Mac grouping test]: ../../../Apps/Frame/Tests/FrameKitTests/AssetTests.swift
[Mobile grouping test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/RemainingReadersTests.swift
[Mac Markdown test]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferenceOutputTests.swift
[Mobile Markdown test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/MobileTests.swift
[ordinary]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferencePages/ordinary.html
[extended]: ../../../Packages/AppComposition/Tests/MarkdownRenderingTests/ReferencePages/extended.html
[Preview policy]: ../../../Packages/AppComposition/Sources/PreviewSupport/PreviewPolicy.swift
[Website name policy]: ../../../Packages/AppComposition/Sources/PreviewSupport/WebsiteName.swift
[Document paper]: ../../../Packages/AppComposition/Sources/HouseStyle/DocumentPaper.swift
[Structured reader]: ../../../Apps/RelayBarMobile/Sources/MobileCore/StructuredPreview.swift
[Paper appearance]: ../../../Packages/AppComposition/Sources/HouseStyle/PaperAppearance.swift
[Folder listing]: ../../../Packages/AppComposition/Sources/PreviewSupport/FolderListing.swift
[PNG reader]: ../../../Packages/AppComposition/Sources/PreviewSupport/PNGTextReader.swift
[Image details]: ../../../Packages/AppComposition/Sources/PreviewSupport/ImageDetails.swift
[Connection failures]: ../../../Packages/AppComposition/Sources/PreviewSupport/ConnectionFailure.swift
[Browsing fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/BrowsingFixtures.swift
[Search rule]: ../../../Packages/AppComposition/Sources/PreviewSupport/SearchMatching.swift
[Start page]: ../../../Apps/Frame/Sources/FrameKit/Search/StartPage.swift
[Quick Open]: ../../../Apps/Frame/Sources/FrameKit/Search/QuickOpen.swift
[Search fixtures]: ../../../Packages/AppComposition/Sources/CompositionFixtures/SearchRuleFixtures.swift
[Frame search]: ../../../Apps/Frame/Sources/FrameKit/Search/LibrarySearch.swift
[Frame text]: ../../../Apps/Frame/Sources/FrameKit/Search/DocumentTextSource.swift
[Mobile search]: ../../../Apps/RelayBarMobile/Sources/MobileCore/FileSearch.swift
[Mac search test]: ../../../Apps/Frame/Tests/FrameKitTests/LibrarySearchEngineTests.swift
[Mobile search test]: ../../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchTests.swift
[Mac browsing test]: ../../../Apps/RelayBar/Tests/RelayBarTests/FrameRemoteHelperTests.swift

[Frame find]: ../../../Apps/Frame/Sources/FrameKit/Search/DocumentFind.swift
[Mobile find]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ReaderFind.swift
[Mobile comments]: ../../../Apps/RelayBarMobile/Sources/MobileCore/ReaderComments.swift
[Frame delete]: ../../../Apps/Frame/Sources/FrameKit/Store/LibraryStore.swift
[Frame library store]: ../../../Apps/Frame/Sources/FrameKit/Store/LibraryStore.swift
[Frame transfers]: ../../../Apps/Frame/Sources/FrameKit/Store/LibraryStore+Transfers.swift
[Broker]: ../../../Apps/RelayBar/Sources/RelayBar/FrameBridgeBroker.swift
[Start page view]: ../../../Apps/Frame/Sources/Frame/Views/StartPageView.swift
[Shared JSON]: ../../../Packages/AppComposition/Sources/MarkdownRendering/CodeHighlighter.swift
[Shared JSON page]: ../../../Packages/AppComposition/Sources/MarkdownRendering/MarkdownRenderer.swift
[Mobile hosts]: ../../../Apps/RelayBarMobile/Sources/MobileUI/MobileScreen.swift
[Mobile host removal]: ../../../Apps/RelayBarMobile/Sources/MobileCore/CompositionTree.swift
[Mobile delete]: ../../../Apps/RelayBarMobile/Sources/MobileCore/FilePlugins.swift
