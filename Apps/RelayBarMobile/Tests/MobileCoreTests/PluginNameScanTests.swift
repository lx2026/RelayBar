import ReaderCore
import PreviewSupport
import Composition
import CompositionFixtures
import Foundation
import Testing

@testable import MobileCore

/// The repository's folders this scan reads, from this file's place.
private let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let sources = repository.appending(path: "Apps/RelayBarMobile/Sources")
private let shared = repository.appending(path: "Packages/AppComposition/Sources")
/// The app's own files beside its sources: its property list.
private let app = repository.appending(path: "Apps/RelayBarMobile/App")

/// Where the mobile app's sources name a plugin on purpose, outside a plugin's own file, each declaration with its
/// reason. A key is the file and the exact declaration, `Type.member`, whose extent the scan finds by its braces; a
/// literal adds its text. A plugin's own file, under a `Plugins` folder, names it freely: its descriptor, id, title,
/// declarations, settings key and nodes. The tree that places plugins names none, and no entry may allow it.
private let allowed: [String: String] = [
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
  // The document that saves the choices: setting one checks the plugin is one the app mounts.
  "MobileCore/Stores.swift:Preferences.set": "setting a choice reads the plugins the app mounts",
  // The place the app lists the plugins it mounts: the plugins, the reader extensions, and the tree that places them.
  "MobileCore/CompositionTree.swift:MobileComposition.plugins": "the one list of the plugins the app mounts",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions, More Image Formats' included",
  "MobileUI/MobileScreen.swift:MobileApplication.core": "the app mounts its plugins",
  // Words that are also an id or a title, used for something else.
  "MobileCore/CompositionTree.swift:MobileComposition.init:\"file-search\"": "the name of the search index's cache folder",
  "MobileCore/Registries.swift:BuiltInEntries.run:\"services\"": "the Websites start section's id",
  "MobileCore/Stores.swift:Visit.following:\"Log Follow\"": "the excerpt a followed log's history row shows",
  "MobileUI/HostWorkspace.swift:HostWorkspace.body:\"File Search\"": "the hidden Command-O button's name, which opens the location field",
  "MobileCore/ServiceAddress.swift:ServiceAddress.parse:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceAddress.swift:ServiceResolvers.run:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceApproval.swift:ServiceAddress.eligible:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:ServiceChoice.offer:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:LoopbackRules.rules:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:WebRoutePool.authorize:\"localhost\"": "the host name localhost",
  "MobileUI/ServiceBrowser.swift:ServiceBrowser.load:\"localhost\"": "the host name localhost",
  "WebViewCheck/main.swift:check:\"localhost\"": "the host name localhost",
  "Info.plist:\"localhost\"": "the transport security exception for the host name localhost",
  "MobileCore/FileSearch.swift:IndexedBody.source:\"text\"": "the name of the search index's body text source",
  "MobileCore/FileSearch.swift:NameIndex.prepare:\"text\"": "the extension of the search index's body text file",
  "MobileCore/FileSearch.swift:NameIndex.indexBodies:\"text\"": "the extension of the search index's body text file",
  "MobileCore/Workspace/study.ipynb:\"markdown\"": "a sample notebook's cell type",
  "MobileCore/Workspace/study.ipynb:\"text\"": "a sample notebook's output field",
  "MobileUI/MarkdownView.swift:MarkdownView.Coordinator.webView:\"text\"": "a field of the page's heading message",
  "MobileGallery/MobileGallery.swift:MobileGallery.render:\"table\"": "an HTML element the gallery's picture waits for",
  "MobileUI/VideoReader.swift:URL.replacingSchemeForPlayback:\"video\"": "the host name of the player's own address",
  // Tools that are not the app: the screen gallery draws each picture with chosen plugins, and the web view check
  // turns on what it checks. Each sets a saved choice and reads none back.
  "MobileGallery/MobileGallery.swift:MobileGallery.render":
    "the screen gallery sets Data Saver and The Host's Network for its pictures and draws a plugin's page",
  "WebViewCheck/main.swift:checkDestination": "the web view check turns on The Host's Network",
  "MobileGallery/MobileGallery.swift:MobileGallery.write": "the screen gallery mounts the app's reader plugins",
  "WebViewCheck/TLSCheck.swift:checkTLS": "the TLS check mounts the app's reader plugins",
]

/// Where the shared sources name one of the mobile app's own plugins: words its ids share there.
private let inShared: [String: String] = [
  "PreviewSupport/HTTPServiceProbe.swift:HTTPServiceProbe.loopbackHosts:\"localhost\"": "the host name localhost",
]

/// Where the mobile app's sources still know a particular kind outside its plugin files: each declaration with the
/// step of `viewer-stage-plan.md` part 4 that removes it, what it does and each word the scan finds there. A hit not
/// listed here or allowed fails, and a word no longer found fails, so the list can only shrink. No site is left to the
/// PDF stage. Task 120 ends with this list empty: the builder of its last stage deletes it, and
/// `PluginNameScan.sharedLater` with it.
private let later: [PluginNameScan.Later] = [
  .init("MobileCore/BuiltInKinds.swift:BuiltInKinds.imageLimit", 10, .readsASettingsRow, ["\"image\"", "imageLimit", "imageViewer"]),
  .init("MobileCore/BuiltInKinds.swift:BuiltInKinds.page", 15, .declaresAClosedList, [".page"]),
  .init("MobileCore/BuiltInKinds.swift:BuiltInKinds.viewers", 15, .declaresAClosedList, ["imageViewer", "pdfViewer", "videoViewer"]),
  .init("MobileCore/CompositionTree.swift:FormatFeature.run", 11, .rendersAPage, [".text", "Format.table"]),
  .init("MobileCore/CompositionTree.swift:MobileComposition.savedFormat", 11, .rendersAPage, [".notebook", ".text", "Format.rawValue"]),
  .init("MobileCore/CompositionTree.swift:MobileComposition.tree", 8, .drawsViewerChrome, ["HTMLScripts"]),
  .init("MobileCore/DocumentScheme.swift:MobileScheme.htmlPolicy", 11, .rendersAPage, ["htmlPolicy"]),
  .init("MobileCore/DocumentScheme.swift:MobileScheme.markdownPolicy", 11, .rendersAPage, ["markdownPolicy"]),
  .init("MobileCore/DocumentSchemeHandler.swift:DocumentSchemeHandler.init", 11, .rendersAPage, ["markdownPolicy"]),
  .init("MobileCore/FilePlugins.swift:LogFeature.page", 11, .decidesAnAction, ["\"log\""]),
  .init("MobileCore/FilePlugins.swift:canFollow", 11, .decidesAnAction, ["\"csv\"", "\"json\"", "\"md\"", "\"text\"", "\"tsv\"", "Format.text", "canFollow"]),
  .init("MobileCore/HTMLPreview.swift:HTMLPreview", 8, .isAViewersOwnCode, ["HTMLPreview", "htmlPolicy"]),
  .init("MobileCore/HTMLPreview.swift:HTMLScripts", 8, .isAViewersOwnCode, ["HTMLScripts"]),
  .init("MobileCore/HTMLPreview.swift:HTMLScriptsFeature", 8, .isAViewersOwnCode, ["HTMLScripts", "HTMLScriptsFeature"]),
  .init("MobileCore/PluginPresence.swift:MobileComposition.missingPlugin", 10, .routesAFile, ["\"image\""]),
  .init("MobileCore/Reader.swift:AssetFolder.read", 10, .readsASettingsRow, ["imageLimit"]),
  .init("MobileCore/Reader.swift:DocumentPreview.init", 11, .rendersAPage, ["markdown"]),
  .init("MobileCore/Reader.swift:Format", 15, .declaresAClosedList, [".html", ".image", ".json", ".markdown", ".notebook", ".pdf", ".table", ".text", ".video", "enum"]),
  .init("MobileCore/Reader.swift:Format.isDocument", 11, .rendersAPage, ["markdown"]),
  .init("MobileCore/Reader.swift:Format.palette", 11, .rendersAPage, [".json", ".markdown"]),
  .init("MobileCore/Reader.swift:Format.viewer", 15, .declaresAClosedList, [".page"]),
  .init("MobileCore/Reader.swift:ReadDocument.imageDetails", 10, .answersADetail, ["imageDetails"]),
  .init("MobileCore/Reader.swift:ReadDocument.imagePrompt", 10, .answersADetail, ["imageDetails", "imagePrompt"]),
  .init("MobileCore/MobileActions.swift:MobileActions.follow", 11, .decidesAnAction, ["canFollow"]),
  .init("MobileCore/Reader.swift:ReadDocument.isHTML", 11, .rendersAPage, [".html", "isHTML"]),
  .init("MobileCore/Reader.swift:ReadDocument.viewer", 15, .declaresAClosedList, [".page"]),
  .init("MobileCore/Reader.swift:Reader.load", 6, .choosesAViewer, ["\"text\"", ".image", ".page", ".pdf", ".video", "Format.rawValue", "Format.table", "isPNG", "readsForPlayer"]),
  .init("MobileCore/Reader.swift:Reader.preview", 11, .rendersAPage, ["\"markdown\"", "\"text\""]),
  .init("MobileCore/Reader.swift:Reader.readsForPlayer", 9, .readsFromAHost, ["Format.video", "readsForPlayer"]),
  .init("MobileCore/ReaderComments.swift:ReaderComments.attach", 11, .rendersAPage, [".html", ".markdown", ".text"]),
  .init("MobileCore/ReaderComments.swift:opensAsText", 11, .rendersAPage, [".notebook", ".table", "opensAsText"]),
  .init("MobileCore/ReaderFind.swift:FindController.mark", 11, .rendersAPage, ["CommentPageKind.markdown"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.Opened.reading", 15, .isAViewersOwnCode, ["PDFReading"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.document", 15, .isAViewersOwnCode, [".pdf"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.finder", 15, .isAViewersOwnCode, ["PDFFind"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.jump", 15, .isAViewersOwnCode, ["PDFOutlineEntry"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.load", 15, .isAViewersOwnCode, ["PDFFind", "PDFReading"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.outline", 15, .isAViewersOwnCode, ["PDFOutlineEntry"]),
  .init("MobileCore/ReaderPDF.swift:ReaderPDF.reading", 15, .isAViewersOwnCode, ["PDFReading"]),
  .init("MobileCore/Registries.swift:BuiltInEntries.run", 10, .routesAFile, ["\"image\""]),
  .init("MobileCore/Registries.swift:PromptSearchFeature.kept", 10, .filtersASearch, ["imagePrompt"]),
  .init("MobileCore/Registries.swift:PromptSearchFeature.recordsPrompt", 10, .filtersASearch, [".image", ".page", ".pdf", ".video", "recordsPrompt"]),
  .init("MobileCore/Registries.swift:PromptSearchFeature.run", 10, .filtersASearch, ["recordsPrompt"]),
  .init("MobileGallery/MobileGallery.swift:MobileGallery.htmlSnapshot", 15, .drawsACheckOrBoard, ["HTMLPreview"]),
  .init("MobileGallery/MobileGallery.swift:MobileGallery.render", 15, .drawsACheckOrBoard, ["\"HTML\"", "\"Image\"", "\"JSON\"", "\"Notebook\"", "\"PDF\"", "\"Table\"", "\"Text\"", "HTMLScripts", "PDFFixtures", "ReaderPDF", "imageFile", "imagePosition", "notebook", "pdf", "showsPicture", "video"]),
  .init("MobileGallery/MobileGallery.swift:MobileGallery.showsPicture", 15, .drawsACheckOrBoard, [".image", ".page", ".pdf", ".video", "showsPicture"]),
  .init("MobileUI/FolderScreen.swift:FileKind", 12, .drawsATile, ["enum"]),
  .init("MobileUI/FolderScreen.swift:FileKind.glyph", 12, .drawsATile, [".html", ".image", ".pdf", ".video"]),
  .init("MobileUI/FolderScreen.swift:FileKind.init", 12, .drawsATile, [".html", ".image", ".pdf", ".video", "imageFile", "pdf", "video"]),
  .init("MobileUI/FolderScreen.swift:FolderLine.count", 12, .drawsATile, [".page"]),
  .init("MobileUI/FolderScreen.swift:FolderScreen.item", 10, .routesAFile, ["\"image\"", "imageFile"]),
  .init("MobileUI/FolderScreen.swift:FolderTile.init", 12, .drawsATile, [".page", "imageFile"]),
  .init("MobileUI/FolderScreen.swift:HistoryLine.image", 10, .answersADetail, ["imageCaption", "imageFile", "imagePosition"]),
  .init("MobileUI/FolderScreen.swift:imageCaption", 10, .answersADetail, ["imageCaption"]),
  .init("MobileUI/FolderScreen.swift:imageFile", 12, .drawsATile, ["Format.image", "imageFile"]),
  .init("MobileUI/FolderScreen.swift:imagePosition", 10, .answersADetail, ["imageFile", "imagePosition"]),
  .init("MobileUI/FolderScreen.swift:smallImage", 12, .drawsATile, ["imageFile"]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.body", 10, .routesAFile, ["drawsWhileHeld", "reportsReady"]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.drawsWhileHeld", 6, .choosesAViewer, ["drawsWhileHeld", "pdf"]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.fresh", 11, .routesAFile, ["\"csv\"", "\"tsv\"", "Format.table"]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.reader", 8, .drawsViewerChrome, ["HTMLScripts"]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.relativeFolder", 10, .routesAFile, ["\"image\"", "\"log\""]),
  .init("MobileUI/HostWorkspace.swift:HostWorkspace.reportsReady", 10, .routesAFile, ["\"image\"", "reportsReady"]),
  .init("MobileUI/MarkdownView.swift:MarkdownView", 11, .isAViewersOwnCode, ["MarkdownView"]),
  .init("MobileUI/MarkdownView.swift:MarkdownView.Coordinator.parent", 11, .isAViewersOwnCode, ["MarkdownView"]),
  .init("MobileUI/MarkdownView.swift:MarkdownView.Coordinator.web", 11, .isAViewersOwnCode, ["MarkdownView"]),
  .init("MobileUI/PDFPane.swift:PDFPages", 15, .isAViewersOwnCode, ["PDFPages"]),
  .init("MobileUI/PDFPane.swift:PDFPages.Links.model", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileUI/PDFPane.swift:PDFPages.Links.observe", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileUI/PDFPane.swift:PDFPages.Links.pdfViewWillClick", 15, .isAViewersOwnCode, ["ReaderPDF", "pdfViewWillClick"]),
  .init("MobileUI/PDFPane.swift:PDFPages.ReaderPagesView.fit", 15, .isAViewersOwnCode, ["PDFFit"]),
  .init("MobileUI/PDFPane.swift:PDFPages.ReaderPagesView.gestureRecognizerShouldBegin", 15, .isAViewersOwnCode, ["isOnLink"]),
  .init("MobileUI/PDFPane.swift:PDFPages.ReaderPagesView.isOnLink", 15, .isAViewersOwnCode, ["PDFReading", "isOnLink"]),
  .init("MobileUI/PDFPane.swift:PDFPages.makeUIView", 15, .isAViewersOwnCode, ["PDFPlace"]),
  .init("MobileUI/PDFPane.swift:PDFPages.model", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileUI/PDFPane.swift:PDFPages.updateUIView", 15, .isAViewersOwnCode, ["PDFPlace"]),
  .init("MobileUI/PDFPane.swift:PDFPane", 15, .isAViewersOwnCode, ["PDFPane"]),
  .init("MobileUI/PDFPane.swift:PDFPane.body", 15, .isAViewersOwnCode, ["PDFPages", "PDFPictures"]),
  .init("MobileUI/PDFPane.swift:PDFPane.model", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileUI/PDFPane.swift:PDFPictures", 15, .isAViewersOwnCode, ["PDFPictures"]),
  .init("MobileUI/PDFPane.swift:PDFPictures.body", 15, .isAViewersOwnCode, ["PDFReading"]),
  .init("MobileUI/PDFPane.swift:PDFPictures.model", 15, .isAViewersOwnCode, ["ReaderPDF"]),
  .init("MobileUI/PadWorkspace.swift:PadSelection.markedFolder", 10, .routesAFile, ["\"image\"", "\"log\""]),
  .init("MobileUI/PadWorkspace.swift:PadStart.sections", 10, .routesAFile, ["imageFile"]),
  .init("MobileUI/PadWorkspace.swift:PadWorkspace.primaryPane", 10, .routesAFile, ["readerOwnsBar"]),
  .init("MobileUI/PadWorkspace.swift:PadWorkspace.readerOwnsBar", 10, .routesAFile, ["\"image\"", "readerOwnsBar"]),
  .init("MobileUI/ReaderActionServices.swift:ReaderActionServices.findsText", 6, .choosesAViewer, ["findsText"]),
  .init("MobileUI/ReaderActionServices.swift:ReaderActionServices.offersFind", 6, .choosesAViewer, ["findsText"]),
  .init("MobileUI/ReaderScreen.swift:ImagePage", 10, .isAViewersOwnCode, ["ImagePage"]),
  .init("MobileUI/ReaderScreen.swift:ImagePage.body", 10, .isAViewersOwnCode, ["imageDetails"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.barControl", 8, .drawsViewerChrome, [".image", ".page", ".pdf", ".video"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.actionHost", 6, .choosesAViewer, ["findsText"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.body", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video", "HTMLPreview", "ImagePage", "MarkdownView", "PDFPane", "VideoFetchStrip", "VideoLoader", "VideoReader", "captionsImage", "findsText", "imageCaption", "imagePosition", "isHTML", "offersOutline", "opensAsText", "pdf", "readyWhenOpened", "takesComments"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.captionsImage", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video", "captionsImage"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.entries", 6, .choosesAViewer, [".pdf", "pdf"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.findsText", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video", "findsText"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.galleryError", 6, .choosesAViewer, ["HTMLPreview"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.keyRoute", 8, .drawsViewerChrome, [".image", ".page", ".pdf", ".video", "isHTML"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.offersOutline", 6, .choosesAViewer, [".pdf", "isHTML", "offersOutline"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.outlineView", 6, .choosesAViewer, [".pdf", "pdf"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.pdf", 6, .choosesAViewer, ["ReaderPDF", "pdf"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.readyWhenOpened", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video", "readyWhenOpened"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.sharedFile", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video"]),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.takesComments", 6, .choosesAViewer, [".image", ".page", ".pdf", ".video", "takesComments"]),
  .init("MobileUI/VideoReader.swift:VideoFetchStrip", 9, .isAViewersOwnCode, ["VideoFetchStrip"]),
  .init("MobileUI/VideoReader.swift:VideoFetchStrip.body", 9, .isAViewersOwnCode, ["loadingVideo"]),
  .init("MobileUI/VideoReader.swift:VideoLoader", 9, .isAViewersOwnCode, ["VideoLoader"]),
  .init("MobileUI/VideoReader.swift:VideoReader", 9, .isAViewersOwnCode, ["VideoReader"]),
  .init("MobileUI/VideoReader.swift:VideoReader.body", 9, .isAViewersOwnCode, ["VideoFetchStrip"]),
  .init("MobileUI/VideoReader.swift:VideoReader.loader", 9, .isAViewersOwnCode, ["VideoLoader"]),
]

/// Where a kind's word in the mobile app's sources means something else, each place with its reason.
private let notKind: [String: String] = [
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:imageExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:moreImagesExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:notebookExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:pdfExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:tableExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:videoExtension": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.moreImages:moreImages": "the reader extensions the app mounts, listed where it lists its plugins",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:.images": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:.pdf": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:.video": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:htmlScripts": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:moreImageFormats": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:notebookPreview": "the plugins the app mounts, by their constants",
  "MobileCore/CompositionTree.swift:MobileComposition.plugins:tablePreview": "the plugins the app mounts, by their constants",
  "MobileCore/HTMLPreview.swift:HTMLPreview:.page": "a user script injected into the page world (`WKContentWorld.page`)",
  "MobileCore/Reader.swift:Reader.load:.text": "a key path to a value's text (`\\.text`)",
  "MobileCore/ReaderComments.swift:ReaderComments.markdown:markdown": "comments written out as Markdown text",
  "MobileCore/Stores.swift:Visit.following:\"log\"": "the excerpt a followed log's history row shows",
  "MobileUI/ReaderCommentViews.swift:ReaderCommentList.body:markdown": "comments written out as Markdown text",
  "WebViewCheck/main.swift:check:HTMLPreview": "the web view check opens a page in the app's HTML view to check its network",
  "WebViewCheck/main.swift:checkPreviewRTC:HTMLPreview": "the web view check opens a page in the app's HTML view to check its network",
]

/// The sites that know a kind where the scan cannot see it (surveyor ids from `viewer-stage-plan.md` part 1), each with
/// the step that removes it and why the scan misses it. `PluginNameScan.stale` fails on a place no longer declared.
private let handKept: [PluginNameScan.HandKept] = [
  .init("MobileCore/FileSearch.swift:NameIndex.apply", 13, .filtersASearch,
        "P17: which files' text is indexed is a shared extension set, `SearchTextMatch.extensions`, read by name"),
  .init("MobileCore/DocumentCache.swift:DocumentCache.thumbnailSourceLimit", 12, .drawsATile,
        "P18: the image kind's tile source limit, named for what it does"),
  .init("MobileCore/CompositionTree.swift:MobileComposition.savedDocument", 6, .routesAFile,
        "P11: reopens a saved page of the document kinds, named for the group"),
  .init("MobileCore/Stores.swift:Visit.plainTable", 11, .holdsPerKindState,
        "P9: the table kind's plain view kept per visit, named for what it shows"),
  .init("MobileUI/HostWorkspace.swift:Route.kind", 6, .routesAFile,
        "P26: a route carries a page kind as a string read at run time"),
  .init("MobileUI/HostWorkspace.swift:Route.plainTable", 11, .holdsPerKindState,
        "P9: the table kind's plain view kept per route"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.local", 6, .holdsPerKindState,
        "P19: the reader screen holds the video and image kinds' local file"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.playbackURL", 6, .holdsPerKindState,
        "P19: the reader screen holds the video kind's player address"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.preview", 6, .holdsPerKindState,
        "P19: the reader screen holds the HTML kind's preview"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.headings", 6, .holdsPerKindState,
        "P19: the reader screen holds the document kinds' outline"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.currentHeading", 6, .holdsPerKindState,
        "P19: the reader screen holds the document kinds' outline position"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.jump", 6, .holdsPerKindState,
        "P19: the reader screen holds the document kinds' outline jump"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.progress", 6, .holdsPerKindState,
        "P19: the reader screen holds a document's read position"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.fetched", 6, .holdsPerKindState,
        "P19: the reader screen holds the video kind's fetched bytes"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.source", 6, .holdsPerKindState,
        "P19: the reader screen holds the document kinds' source toggle"),
  .init("MobileUI/ReaderScreen.swift:ReaderScreen.outline", 6, .holdsPerKindState,
        "P19: the reader screen holds the document kinds' outline toggle"),
]

/// Every site the mobile app's plugins use, at the app's root and in a host's realm, each with the environment the tree
/// builds its nodes from. A plugin's nodes there are named by their ids.
@MainActor private func sites() -> [PluginSiteEnvironment] {
  let host = Profile(host: "example.invalid", account: "reader")
  let preferences = PreferenceStore<Preferences>(url: nil, initial: Preferences())
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  let policy = TransferPolicy()
  let place = { (host: Profile?) in
    MobilePluginPlace(
      host: host, choices: Preferences(), preferences: preferences, pins: pins, policy: policy,
      searchDirectory: FileManager.default.temporaryDirectory, kinds: MobileComposition.plugins.catalog)
  }
  return [
    .site(PluginSites.AppRoot.self), .site(PluginSites.EachHost.self, host.id),
    .site(MobileSites.AppFormats.self, place(nil)), .site(MobileSites.HostFormats.self, place(host)),
    .site(MobileSites.HostLocations.self, place(host)), .site(MobileSites.HostFiles.self, place(host)),
    .site(MobileSites.Host.self, place(host)), .site(ReaderSite.self, .host(host.id)),
  ]
}

@Test @MainActor func outsideItsOwnDeclarationsTheListAndThePluginsScreensNoMobileCodeNamesAPlugin() async throws {
  // Only the plugins' nodes are built on the main actor; the files are read off it, so the tests running beside this one
  // keep it.
  let words = try PluginNameScan.words(of: MobileComposition.plugins, at: sites())
  let (sources, app, shared) = (sources, app, shared)
  let (names, hits, sharedHits, treeExists) = try await Task.detached {
    let names = try PluginNameScan.names(of: MobileComposition.plugins, words: words, in: [sources, shared])
    return (names, try PluginNameScan.hits(in: sources, names: names) + PluginNameScan.hits(in: app, names: names),
     try PluginNameScan.hits(in: shared, names: names),
     try PluginNameScan.swiftFiles(in: sources).contains { file in
       SwiftOutline(try String(contentsOf: file, encoding: .utf8)).declarations.contains { $0.place == treeBuilder }
     })
  }.value
  #expect(names.ids.count > 15 && names.constants.count + names.members.count > 20)
  for word in ["pdf", "image", "video", "page", "markdown", "json", "notebook", "preview.notebook"] {
    #expect(names.ids.contains(word), "\(word)")
  }
  PluginNameScan.dumpIfAsked(hits, scope: "mobile")
  let allowedHere = allowed.merging(notKind) { a, _ in a }
  let all = allowedHere.merging(PluginNameScan.keys(of: later)) { a, _ in a }
  let unexplained = PluginNameScan.unexplained(hits, allowed: all)
  #expect(unexplained.isEmpty, "A plugin or a kind named outside its own declarations:\n\(unexplained.joined(separator: "\n"))")
  let unusedAllowed = PluginNameScan.unused(allowedHere, hits: hits)
  #expect(unusedAllowed.isEmpty, "Allowed but no longer named: \(unusedAllowed)")
  let unusedLater = PluginNameScan.unused(later, hits: hits, names: names)
  #expect(unusedLater.isEmpty, "Listed for later but no longer found: \(unusedLater)")
  let misfiled = PluginNameScan.misfiled(later)
  #expect(misfiled.isEmpty, "Left to the PDF stage, or listed twice: \(misfiled)")
  let staleKept = try PluginNameScan.stale(handKept, in: sources)
  #expect(staleKept.isEmpty, "Kept by hand but no longer declared: \(staleKept)")

  // The shared sources, read with the mobile app's own plugins' names and kinds.
  PluginNameScan.dumpIfAsked(sharedHits, scope: "shared-mobile")
  let sharedAllowed = PluginNameScan.sharedAllowed.merging(inShared) { a, _ in a }
    .merging(PluginNameScan.sharedNotKind) { a, _ in a }
  let sharedUnexplained = PluginNameScan.unexplained(
    sharedHits, allowed: sharedAllowed.merging(PluginNameScan.keys(of: PluginNameScan.sharedLater)) { a, _ in a })
  #expect(sharedUnexplained.isEmpty, "A mobile plugin or kind named in shared code:\n\(sharedUnexplained.joined(separator: "\n"))")
  let unusedInShared = PluginNameScan.unused(inShared, hits: sharedHits)
  #expect(unusedInShared.isEmpty, "Allowed but no longer named: \(unusedInShared)")
  let unusedNotKind = PluginNameScan.unused(PluginNameScan.sharedNotKind, hits: sharedHits)
    .filter { PluginNameScan.canFind($0, names: names) }
  #expect(unusedNotKind.isEmpty, "Allowed but no longer found: \(unusedNotKind)")
  let unusedShared = PluginNameScan.unused(PluginNameScan.sharedLater, hits: sharedHits, names: names)
  #expect(unusedShared.isEmpty, "Listed for later but no longer found: \(unusedShared)")

  // The tree names no plugin: what it still names is a kind, listed for later.
  #expect(treeExists, "\(treeBuilder) is a declaration the scan reads")
  let inTree = hits.filter { $0.place.contains(":" + treeBuilder + ":") || $0.place.hasSuffix(":" + treeBuilder) }
  let pluginsInTree = inTree.filter { !$0.isKind }.map(\.description)
  #expect(pluginsInTree.isEmpty, "The tree names no plugin: \(pluginsInTree)")
}

/// The declaration that builds the tree, which must exist in the sources the scan reads.
private let treeBuilder = "MobileComposition.tree"

/// A plugin is constructed only in its own file, under a `Plugins` folder, and no allowance names the tree.
@Test func noMobileCodeOutsideAPluginsFileConstructsAPluginAndTheTreeNamesNone() throws {
  let found = try PluginNameScan.constructionsOutsidePluginFiles(in: sources)
  #expect(found.isEmpty, "A plugin constructed outside its own file:\n\(found.map(\.description).joined(separator: "\n"))")
  #expect(!allowed.keys.contains { $0.contains(":" + treeBuilder) }, "no allowance names the tree")
}

/// A plugin for the scan's samples, standing for the app's real list.
private let sample = PluginDescriptor(
  id: "sample-saver", title: "Sample Saver", summary: "A plugin the samples name.", symbol: "leaf", isOnByDefault: true,
  group: PluginHeading(title: "Test", position: 100), position: 10)

/// Scans `files`, Swift by name or a resource otherwise, with the names of `sample` and the constants they hold.
private func scan(_ files: [String: String]) throws -> [PluginNameScan.Hit] {
  let swift = files.filter { $0.key.hasSuffix(".swift") }
  let names = try PluginNameScan.names(of: [sample], sources: Array(swift.values))
  return try files.sorted { $0.key < $1.key }.flatMap { file, text in
    file.hasSuffix(".swift") ? try PluginNameScan.hits(swift: text, file: file, names: names)
      : PluginNameScan.hits(resource: text, file: file, names: names)
  }
}

/// The scan finds a plugin named each way it looks for, so an empty result means none, not a pattern that matches
/// nothing.
@Test func theNameScanFindsEachWayAPluginIsNamed() throws {
  let hits = try scan([
    "Screen.swift": """
    struct Screen {
      func body() {
        if declarations.isActive(samplePlugin) {}
        let id = "sample-saver"
        let title = "Sample Saver"
      }
    }
    """,
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
  ])
  #expect(Set(hits.map(\.place)) == [
    "Screen.swift:Screen.body", "Screen.swift:Screen.body:\"sample-saver\"", "Screen.swift:Screen.body:\"Sample Saver\"",
    "Plugin.swift:samplePlugin", "Plugin.swift:samplePlugin:\"sample-saver\"", "Plugin.swift:samplePlugin:\"Sample Saver\"",
  ], "\(hits)")
}

/// A descriptor built anywhere is a hit, and so is each use of a constant holding one, whatever type holds it.
@Test func aDescriptorHeldInAnyTypeIsFoundWhereverItIsUsed() throws {
  let hits = try scan([
    "Hidden.swift": """
    enum X { static let p = PluginDescriptor(id: "other", title: "Other", summary: "", symbol: "", isOnByDefault: true, group: "") }
    struct Box { let held: Any }
    let box = Box(held: X.p)
    let pair = (1, box)
    """,
    "Screen.swift": """
    struct Screen {
      func body() { if declarations.isActive(X.p) {} }
      func other() { if declarations.isActive(X . p) {} }
      func third() { _ = pair }
    }
    """,
  ])
  let places = Set(hits.map(\.place))
  #expect(places.isSuperset(of: ["Hidden.swift:X.p", "Screen.swift:Screen.body", "Screen.swift:Screen.other",
                                 "Screen.swift:Screen.third", "Hidden.swift:box", "Hidden.swift:pair"]), "\(hits)")
}

/// A list of plugins written by their bare names inside the type that holds them is a plugin constant too, and a
/// parameter of the same name is not one.
@Test func aListOfSiblingPluginsIsFoundWhereverItIsUsed() throws {
  let hits = try scan([
    "Plugins.swift": """
    enum Plugins {
      static let saver = PluginDescriptor(id: "x", title: "X", summary: "", symbol: "", isOnByDefault: true, group: "")
      static let all = [saver]
      static func rename(saver: String) -> String { saver }
    }
    """,
    "Screen.swift": "struct Screen { func body() { _ = Plugins.all.count } }",
  ])
  let places = hits.map(\.place)
  #expect(places.contains("Plugins.swift:Plugins.all") && places.contains("Screen.swift:Screen.body"), "\(hits)")
  #expect(!places.contains("Plugins.swift:Plugins.rename"), "\(hits)")
}

/// Allowances name a declaration by its braces, so code written after an allowed declaration, however it is indented,
/// is placed in its own declaration.
@Test func indentationDoesNotMoveAHitIntoAnAllowedDeclaration() throws {
  let hits = try scan([
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
    "Tree.swift": """
    enum MobileComposition {
      static func tree() -> [Int] {
        [1,
         2]
      }
              static func sneaky() -> Bool { isActive(samplePlugin) }
    static func flat() -> Bool {
    isActive(samplePlugin)
    }
    }
    """,
  ])
  let tree = hits.filter { $0.place.hasPrefix("Tree.swift") }.map(\.place)
  #expect(tree == ["Tree.swift:MobileComposition.sneaky", "Tree.swift:MobileComposition.flat"], "\(hits)")
}

/// A property added to an allowed type is its own place: allowing `Preferences.set` does not allow a computed
/// property beside it.
@Test func aComputedPropertyOfAnAllowedTypeIsItsOwnPlace() throws {
  let hits = try scan([
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
    "Stores.swift": """
    struct Preferences {
      mutating func set(_ plugin: PluginDescriptor) {}
    }
    extension Preferences {
      var saves: Bool { plugins.isEnabled(samplePlugin) }
    }
    """,
  ])
  #expect(hits.filter { $0.place.hasPrefix("Stores.swift") }.map(\.place) == ["Stores.swift:Preferences.saves"],
          "\(hits)")
}

/// Resources and property lists are read: an id or title standing as a value there is a hit.
@Test func anIdInAPropertyListIsFound() throws {
  let hits = try scan([
    "Info.plist": "<dict>\n  <key>Feature</key>\n  <string>sample-saver</string>\n</dict>",
    "page.html": "<p data-plugin=\"Sample Saver\">x</p>",
  ])
  #expect(hits.map(\.place) == ["Info.plist:\"sample-saver\"", "page.html:\"Sample Saver\""], "\(hits)")
  #expect(hits.first?.line == 3)
}
