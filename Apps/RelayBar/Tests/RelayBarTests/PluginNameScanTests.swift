import PreviewSupport
import ReaderCore
import HouseStyle
import CompositionFixtures
import Foundation
import XCTest
import Composition
@testable import ReaderKit
@testable import RelayBar

/// Outside a plugin's own declarations, the place RelayBar lists the plugins it mounts, the kernel and the Plugins
/// window's composer, no Mac code names a plugin: screens and features ask what a place declares.
final class PluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let sources = repository.appendingPathComponent("Apps/RelayBar/Sources")
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")
    /// The app's files beside its sources: its property list.
    static let packaging = repository.appendingPathComponent("Apps/RelayBar/Packaging")

    /// Where RelayBar's sources name a plugin on purpose, outside a plugin's own file, each declaration with its
    /// reason. A key is the file and the exact declaration, `Type.member`, whose extent the scan finds by its braces; a
    /// literal adds its text. A plugin's own file, under a `Plugins` folder, names it freely; the trees that place
    /// plugins name none, and no entry may allow one.
    static let allowed: [String: String] = [
        // Words a plugin's own feature uses for its store or its search source.
        "ReaderKit/Comments/CommentsFeature.swift:CommentsFeature.run:\"comments\"": "Comments' own feature names its store",
        "ReaderKit/Comments/RemoteComments.swift:RemoteCommentsFeature.run:\"comments\"":
            "Comments' own feature names its store on a host",
        "ReaderKit/Services/ReaderPromptSearch.swift:ReaderPromptSearch.source:\"prompt-search\"": "Prompt Search's own search source",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
        // The one list of the plugins RelayBar mounts, and what is read from it as a whole.
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.plugins": "the plugins RelayBar mounts",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.mounted": "the reader's plugins, which RelayBar's list mounts whole",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.init": "the list is the default of the plugins input",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions, More Image Formats' included",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.readerKinds":
            "the remote helper lists, and the broker acts on, the kinds of the mounted plugins",
        "RelayBar/RelayPreferences.swift:RelayBarPreferences.init": "a file saved under a plugin's former id still loads",
        // Words that are also a title, used for something else.
        "ReaderViews/Views/CommentsViews.swift:CommentsButton.body:\"Comments\"": "the comments button's help, the panel's name",
        "ReaderViews/Views/CommentsViews.swift:CommentsList.body:\"Comments\"": "the comments panel's heading",
    ]

    /// The declarations that build the trees: none may be allowed to name a plugin.
    static let treeBuilders = ["RelayBarComposition.tree", "ReaderComposition.tree", "ReaderComposition.mediaNodes"]

    /// Where the shared sources name one of RelayBar's own plugins: words its ids share there.
    static let inShared: [String: String] = [
        "DocumentReview/CommentsFile.swift:CommentsFile.apply:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:CommentsFile.init:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:CommentsFile.update:\"comments\"": "the comments file's field",
    ]

    /// Where RelayBar's sources still know a particular kind outside its plugin files: each declaration with the step of
    /// `viewer-stage-plan.md` part 4 that removes it, what it does and each word the scan finds there. A hit not listed
    /// here or allowed fails, and a word no longer found fails, so the list can only shrink. No site is left to the PDF
    /// stage. Task 120 ends with this list empty: the builder of its last stage deletes it, and
    /// `PluginNameScan.sharedLater` with it.
    static let later: [PluginNameScan.Later] = [
        .init("ReaderKit/Actions/LibraryActionHost.swift:LibraryActionHost.offersExport", 3, .readsASettingsRow, ["exceedsViewingLimit"]),
        .init("ReaderKit/Actions/LibraryActionHost.swift:LibraryActionHost.offersExport", 9, .decidesAnAction, ["isVideo", "offersExport"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.openInDefaultApp", 8, .decidesAnAction, [".image", ".page", ".pdf", ".video"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.original", 10, .decidesAnAction, ["isImage"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.pageStep", 8, .drawsViewerChrome, ["showsPageHistory"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.play", 9, .decidesAnAction, ["isVideo"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.playOriginal", 9, .decidesAnAction, ["isVideo"]),
        .init("ReaderKit/Actions/LibraryActions.swift:LibraryActions.revealInFinder", 8, .decidesAnAction, [".image", ".video"]),
        .init("ReaderKit/Comments/DisplayedDocument.swift:DisplayedDocument.init", 11, .rendersAPage, [".html", ".markdown", ".text"]),
        .init("ReaderKit/Comments/DisplayedDocument.swift:DisplayedDocument.view", 11, .rendersAPage, [".text"]),
        .init("ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.viewers", 15, .declaresAClosedList, ["imageViewer", "pdfViewer", "videoViewer"]),
        .init("ReaderKit/Models/PhotoItem.swift:FileTypeFilter", 4, .declaresAClosedList, ["enum"]),
        .init("ReaderKit/Models/PhotoItem.swift:FileTypeFilter.group", 4, .declaresAClosedList, [".images", ".videos"]),
        .init("ReaderKit/Models/PhotoItem.swift:FileTypeFilter.of", 4, .declaresAClosedList, [".images", ".videos"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat", 15, .declaresAClosedList, ["enum"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.additionalImage", 4, .answersADetail, ["\"Image\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.file", 4, .answersADetail, ["\"File\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.html", 4, .answersADetail, ["\"HTML\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.init", 15, .declaresAClosedList, [".file"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind", 15, .declaresAClosedList, ["\"html\"", "\"image\"", "\"markdown\"", "\"pdf\"", "\"text\"", "\"video\"", ".file", ".html", ".jpeg", ".m4v", ".markdown", ".mov", ".mp4", ".pdf", ".png", ".text", "additionalImage"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.markdown", 4, .answersADetail, ["\"Markdown\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.pdf", 4, .answersADetail, ["\"PDF\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.text", 4, .answersADetail, ["\"Text\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoFormat.textExtensions", 15, .declaresAClosedList, [""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoItem.isImage", 10, .declaresAClosedList, [".image", "isImage"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoItem.isMedia", 14, .declaresAClosedList, ["isImage", "isMedia", "isVideo"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoItem.isVideo", 9, .declaresAClosedList, [".video", "isVideo"]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoItem.sidecar", 14, .pairsCompanions, ["\"json\""]),
        .init("ReaderKit/Models/PhotoItem.swift:PhotoItem.viewer", 15, .declaresAClosedList, [".page"]),
        .init("ReaderKit/Search/DocumentFind.swift:DocumentFind.applyLibraryMarks", 11, .rendersAPage, [".markdown", ".text"]),
        .init("ReaderKit/Search/DocumentFind.swift:DocumentFind.handOver", 11, .rendersAPage, [".text"]),
        .init("ReaderKit/Search/DocumentTextSource.swift:PDFTextFeature", 13, .filtersASearch, ["PDFTextFeature"]),
        .init("ReaderKit/Search/DocumentTextSource.swift:PDFTextFeature.run", 13, .filtersASearch, ["ReaderPDFText"]),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText", 13, .filtersASearch, ["ReaderPDFText"]),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.maximumBytes", 13, .filtersASearch, ["pdf"]),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.reads", 13, .filtersASearch, ["\"pdf\""]),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.source", 13, .filtersASearch, ["\"pdf\""]),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.text", 13, .filtersASearch, ["\"PDF\"", "PDFFileRead", "PDFReading"]),
        .init("ReaderKit/Search/LibrarySearch.swift:FileListSearch", 13, .filtersASearch, ["PDFFileRead"]),
        .init("ReaderKit/Search/LibrarySearch.swift:HostLibrarySearch.search", 14, .filtersASearch, ["isMedia"]),
        .init("ReaderKit/Search/SearchText.swift:LibrarySearchAccess.read", 13, .filtersASearch, ["PDFFileRead"]),
        .init("ReaderKit/Search/SearchText.swift:PhotoItem.searchFile", 13, .filtersASearch, ["PDFFileRead"]),
        .init("ReaderKit/Services/AssetExporter.swift:AssetExporter.plan", 14, .pairsCompanions, ["isMedia"]),
        .init("ReaderKit/Services/DocumentHTML.swift:DocumentHTML.markdown", 11, .rendersAPage, [".markdown", "markdown"]),
        .init("ReaderKit/Services/DocumentHTML.swift:DocumentPageBuilder.init", 11, .rendersAPage, ["\"tsv\"", ".html", ".json", ".markdown", ".text", "markdown"]),
        .init("ReaderKit/Services/DocumentHTML.swift:DocumentParser.opensAsText", 11, .rendersAPage, ["opensAsText"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.copyCode", 11, .rendersAPage, ["showsMarkdown"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.load", 11, .rendersAPage, ["opensAsText"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.receiveOutline", 11, .rendersAPage, ["showsMarkdown"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.schemeWork", 14, .pairsCompanions, ["isDocument"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.showsMarkdown", 11, .rendersAPage, ["showsMarkdown"]),
        .init("ReaderKit/Services/DocumentRenderer.swift:DocumentRenderer.webView", 14, .pairsCompanions, ["isMedia", "markdown", "showsMarkdown"]),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.read", 9, .answersADetail, ["VideoMetadataReader", "isVideo", "readsFileFactsOnly"]),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.readEmbedded", 9, .answersADetail, ["VideoMetadataReader", "isVideo", "video"]),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.readSynchronously", 10, .answersADetail, [".png"]),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.readsFileFactsOnly", 10, .answersADetail, [".image", ".page", ".pdf", ".video", "readsFileFactsOnly"]),
        .init("ReaderKit/Services/ImageRepository.swift:ImageRepository.ThumbnailSource", 12, .drawsATile, ["enum"]),
        .init("ReaderKit/Services/ImageRepository.swift:ImageRepository.image", 12, .drawsATile, [".image", "PDFReading", "isVideo"]),
        .init("ReaderKit/Services/ImageRepository.swift:ImageRepository.thumbnailSource", 12, .drawsATile, [".image", ".pdf", "isVideo"]),
        .init("ReaderKit/Services/PlaybackController.swift:PlaybackController.prepare", 9, .isAViewersOwnCode, ["VideoInfo", "isVideo"]),
        .init("ReaderKit/Services/ReaderComposition.swift:MoreImageFormatsFeature", 10, .isAViewersOwnCode, ["MoreImageFormatsFeature"]),
        .init("ReaderKit/Services/ReaderComposition.swift:PDFFileRead", 13, .filtersASearch, ["PDFFileRead"]),
        .init("ReaderKit/Services/ReaderComposition.swift:PDFPreviewFormat", 15, .isAViewersOwnCode, ["PDFPreviewFormat"]),
        .init("ReaderKit/Services/ReaderComposition.swift:PDFPreviewFormat.Opened.reading", 15, .isAViewersOwnCode, ["PDFReading"]),
        .init("ReaderKit/Services/ReaderComposition.swift:PDFPreviewFormat.run", 15, .isAViewersOwnCode, [".pdf", "PDFFileRead", "PDFReading", "pdf"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors", 3, .readsASettingsRow, ["", "\"HTML\"", "\"Markdown\"", "\"PDF\"", "\"Video\"", "\"file\"", "\"html\"", "\"image\"", "\"markdown\"", "\"pdf\"", "\"text\"", "\"video\"", "markdown", "moreImages", "pdf", "video"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.enabledKinds", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.image", 12, .drawsATile, ["tileIsFirstPage"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.kind", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.pdf", 5, .choosesAViewer, ["\"pdf\"", "pdf"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.playbackSettingsID", 3, .readsASettingsRow, ["\"playback.video\"", "\"video\""]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.preparePlayback", 9, .holdsPerKindState, ["\"video\"", "isVideo"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.showsPDF", 3, .readsASettingsRow, ["\"pdf\"", ".pdf", "showsPDF"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.tileIsFirstPage", 12, .drawsATile, [".pdf", "tileIsFirstPage"]),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderPreviewContent.pdf", 15, .declaresAClosedList, ["PDFReading", "pdf"]),
        .init("ReaderKit/Services/ReaderComposition.swift:VideoPlaybackFormat", 9, .isAViewersOwnCode, ["VideoPlaybackFormat"]),
        .init("ReaderKit/Services/ReaderComposition.swift:VideoPlaybackFormat.run", 9, .isAViewersOwnCode, ["isVideo"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMediaFeatures.metadataFeature", 10, .answersADetail, ["isImage", "readsImagesOnly"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMediaFeatures.videoInfo", 9, .answersADetail, ["VideoInfo", "videoInfo"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMediaOperations.metadata", 9, .answersADetail, ["VideoMetadataReader"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMetadataFeature.init", 9, .answersADetail, ["VideoMetadataReader"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMetadataFeature.init", 10, .answersADetail, ["readsImagesOnly"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMetadataFeature.reader", 9, .answersADetail, ["VideoMetadataReader"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMetadataFeature.readsImagesOnly", 10, .answersADetail, ["readsImagesOnly"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderMetadataFeature.videoInfo", 9, .answersADetail, ["VideoInfo", "videoInfo"]),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:ReaderPlaybackFeature.prepare", 9, .answersADetail, ["videoInfo"]),
        .init("ReaderKit/Services/ReaderPreferences.swift:ReaderPreferenceDocument.defaultPreview", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderPreferences.swift:ReaderPreferenceDocument.validate", 3, .readsASettingsRow, ["", "\"image\""]),
        .init("ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.maximumBytes", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.setMaximumBytesStored", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.updatePreview", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/ReaderPromptSearch.swift:ReaderPromptSearch.localText", 10, .filtersASearch, ["isPNG"]),
        .init("ReaderKit/Services/ReaderSites.swift:ReaderFormatsSite.format", 3, .readsASettingsRow, [""]),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RelayRemoteClient.key", 13, .readsFromAHost, ["keysByContent"]),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RelayRemoteClient.keysByContent", 13, .readsFromAHost, [".image", ".page", ".pdf", ".video", "keysByContent"]),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RelayRemoteClient.listDirectory", 14, .pairsCompanions, ["isMedia"]),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RelayRemoteClient.resolve", 9, .readsFromAHost, ["isVideo"]),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RemoteAssetReference.sidecar", 14, .pairsCompanions, ["\"json\""]),
        .init("ReaderKit/Services/SidecarReader.swift:SidecarReader.read", 14, .pairsCompanions, ["\"json\""]),
        .init("ReaderKit/Services/VideoMetadataReader.swift:VideoInfo", 9, .isAViewersOwnCode, ["VideoInfo"]),
        .init("ReaderKit/Services/VideoMetadataReader.swift:VideoMetadataReader", 9, .isAViewersOwnCode, ["VideoMetadataReader"]),
        .init("ReaderKit/Services/VideoMetadataReader.swift:VideoMetadataReader.cache", 9, .isAViewersOwnCode, ["VideoInfo"]),
        .init("ReaderKit/Services/VideoMetadataReader.swift:VideoMetadataReader.info", 9, .isAViewersOwnCode, ["VideoInfo"]),
        .init("ReaderKit/Services/VideoMetadataReader.swift:VideoMetadataReader.inspect", 9, .isAViewersOwnCode, [".video", "VideoInfo"]),
        .init("ReaderKit/Store/LibraryStore+Back.swift:LibraryStore.prepareSelection", 9, .holdsPerKindState, ["isVideo"]),
        .init("ReaderKit/Store/LibraryStore+RowActions.swift:LibraryStore.decidedOnceShown", 3, .readsASettingsRow, [".file", "exceedsViewingLimit"]),
        .init("ReaderKit/Store/LibraryStore+RowActions.swift:LibraryStore.exportIfNoPreview", 3, .readsASettingsRow, ["hasNoPreview"]),
        .init("ReaderKit/Store/LibraryStore+RowActions.swift:LibraryStore.hasNoPreview", 3, .readsASettingsRow, [".file", ".pdf", "exceedsViewingLimit", "hasNoPreview", "showsPDF"]),
        .init("ReaderKit/Store/LibraryStore+RowActions.swift:LibraryStore.hasNoPreviewOnceShown", 3, .readsASettingsRow, ["hasNoPreview"]),
        .init("ReaderKit/Store/LibraryStore+Hosts.swift:LibraryStore.exceedsViewingLimit", 3, .readsASettingsRow, ["\"pdf\"", ".image", ".page", ".pdf", ".video", "exceedsViewingLimit", "pdf", "showsPDF", "video"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.cancelVideoFetch", 9, .holdsPerKindState, ["cancelVideoFetch"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.findsText", 5, .choosesAViewer, [".image", ".page", ".pdf", ".video", "findsText"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.imageChoiceObservation", 3, .readsASettingsRow, ["imageChoiceObservation"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.infoFlag", 5, .choosesAViewer, [".image", ".markdown", ".page", ".pdf", ".video", "showsPDF"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.init", 3, .readsASettingsRow, ["imageChoiceObservation"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.inspect", 9, .holdsPerKindState, ["isVideo"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.preview", 9, .holdsPerKindState, ["isVideo"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.refresh", 5, .choosesAViewer, ["refreshReloadsPage"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.refreshReloadsPage", 5, .choosesAViewer, [".image", ".page", ".pdf", ".video", "refreshReloadsPage"]),
        .init("ReaderKit/Store/LibrarySearchState.swift:LibrarySearchState.searchSummary", 9, .holdsPerKindState, ["\"file\""]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.showsSearchableDocument", 5, .choosesAViewer, ["findsText"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.toggleContactSheet", 9, .holdsPerKindState, ["isVideo"]),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.togglePlayback", 9, .holdsPerKindState, ["isVideo"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:KindChips.body", 12, .drawsATile, ["\"Video\"", ".images", ".videos"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:MediaCell.configure", 12, .drawsATile, ["drawsGlyphTile", "drawsPageTile", "isVideo", "videoInfo"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ReaderComposition.drawsGlyphTile", 12, .drawsATile, [".pdf", "drawsGlyphTile", "drawsPageTile"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ReaderComposition.drawsPageTile", 12, .drawsATile, [".image", ".page", ".pdf", ".video", "drawsPageTile", "showsPDF"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ReaderComposition.firstTileChip", 12, .drawsATile, [".pdf", "isVideo"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ReaderComposition.missingPictureSymbol", 12, .drawsATile, [".pdf", "isVideo"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ThumbnailCard.Page", 12, .drawsATile, ["enum"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ThumbnailCard.Page.init", 12, .drawsATile, ["\"HTML\"", ".html", ".json", ".markdown", ".text"]),
        .init("ReaderViews/Views/ContactSheetWorkspace.swift:ThumbnailCard.drawPage", 12, .drawsATile, [".html", ".json", ".markdown", ".text"]),
        .init("ReaderViews/Views/DocumentPreview.swift:DocumentPreview.body", 11, .rendersAPage, [".html"]),
        .init("ReaderViews/Views/FolderSidebar.swift:KindFilterMenu.body", 4, .declaresAClosedList, ["FileTypeFilter.allCases"]),
        .init("ReaderViews/Views/MainWorkspace.swift:DocumentReader.body", 8, .drawsViewerChrome, [".markdown"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileRow.body", 8, .drawsViewerChrome, ["showsCommentsButton", "showsReadingProgress", "showsSourceSwitch"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.HeldPicture.window", 5, .choosesAViewer, ["pdfPages"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.Place", 5, .choosesAViewer, ["enum"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.body", 5, .choosesAViewer, [".pdf", "PDFReader"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.heldPicture", 5, .choosesAViewer, [".pdf", "pdfPages"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.hold", 5, .choosesAViewer, ["pdfPages"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.pdfPages", 5, .choosesAViewer, ["pdfPages", "pdfView"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.pdfView", 5, .choosesAViewer, ["ReaderPDFView", "pdfView"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.place", 5, .choosesAViewer, [".image", ".page", ".pdf", ".video", "showsPDF"]),
        .init("ReaderViews/Views/MainWorkspace.swift:FileView.readiness", 5, .choosesAViewer, [".image", ".page", ".pdf", ".video"]),
        .init("ReaderViews/Views/MainWorkspace.swift:LoadedImageView", 10, .isAViewersOwnCode, ["LoadedImageView"]),
        .init("ReaderViews/Views/MainWorkspace.swift:MediaStage.body", 5, .choosesAViewer, [".image", ".page", ".pdf", ".video", "LoadedImageView", "VideoStage", "isVideo"]),
        .init("ReaderViews/Views/MainWorkspace.swift:MediaStage.mediaSize", 10, .isAViewersOwnCode, ["isImage"]),
        .init("ReaderViews/Views/MainWorkspace.swift:NativeVideoPlayer", 9, .isAViewersOwnCode, ["NativeVideoPlayer"]),
        .init("ReaderViews/Views/MainWorkspace.swift:ReaderComposition.showsCommentsButton", 8, .drawsViewerChrome, [".image", ".page", ".pdf", ".video", "showsCommentsButton", "showsPDF"]),
        .init("ReaderKit/Actions/LibraryActions.swift:ReaderComposition.showsPageHistory", 8, .drawsViewerChrome, [".image", ".page", ".pdf", ".video", "showsPDF", "showsPageHistory"]),
        .init("ReaderViews/Views/MainWorkspace.swift:ReaderComposition.showsReadingProgress", 8, .drawsViewerChrome, [".image", ".page", ".pdf", ".video", "showsPDF", "showsReadingProgress"]),
        .init("ReaderViews/Views/MainWorkspace.swift:ReaderComposition.showsSourceSwitch", 8, .drawsViewerChrome, [".html", ".markdown", "showsSourceSwitch"]),
        .init("ReaderViews/Views/MainWorkspace.swift:VideoStage", 9, .isAViewersOwnCode, ["VideoStage"]),
        .init("ReaderViews/Views/MainWorkspace.swift:VideoStage.body", 9, .isAViewersOwnCode, ["\"video\"", "LoadedImageView", "NativeVideoPlayer", "cancelVideoFetch", "loadingVideo"]),
        .init("ReaderViews/Views/MediaKeyboardShortcuts.swift:MediaKeyboardShortcuts.route", 8, .drawsViewerChrome, [".html"]),
        .init("ReaderViews/Views/MetadataPanel.swift:DetailsRail.captureHeader", 10, .answersADetail, ["\"Video\"", ".image", ".page", ".pdf", ".video"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFLinkPolicy", 15, .isAViewersOwnCode, ["PDFLinkPolicy"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFLinkPolicy.pdfViewWillClick", 15, .isAViewersOwnCode, ["pdfViewWillClick"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFPages", 15, .isAViewersOwnCode, ["PDFPages"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFPages.makeNSView", 15, .isAViewersOwnCode, ["ReaderPDFView"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFPages.model", 15, .isAViewersOwnCode, ["PDFReaderModel"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFPages.updateNSView", 15, .isAViewersOwnCode, ["ReaderPDFView"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFRail", 15, .isAViewersOwnCode, ["PDFRail"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReader", 15, .isAViewersOwnCode, ["PDFReader"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReader.body", 15, .isAViewersOwnCode, ["PDFPages", "PDFReaderModel"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReader.model", 15, .isAViewersOwnCode, ["PDFReaderModel"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReader.rail", 15, .isAViewersOwnCode, ["PDFRail"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel", 15, .isAViewersOwnCode, ["PDFReaderModel"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.init", 15, .isAViewersOwnCode, ["PDFReaderModel"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.letGoOfHidden", 15, .isAViewersOwnCode, ["pdf"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.load", 15, .isAViewersOwnCode, ["PDFFind", "PDFPlace", "PDFReadingFailure", "pdf"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.mark", 15, .isAViewersOwnCode, ["PDFPlace"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.outline", 15, .isAViewersOwnCode, ["PDFOutlineEntry"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.reading", 15, .isAViewersOwnCode, ["PDFReading"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.session", 15, .isAViewersOwnCode, ["PDFFind"]),
        .init("ReaderViews/Views/PDFReader.swift:PDFReaderModel.view", 15, .isAViewersOwnCode, ["ReaderPDFView"]),
        .init("ReaderViews/Views/PDFReader.swift:ReaderPDFView", 15, .isAViewersOwnCode, ["ReaderPDFView"]),
        .init("ReaderViews/Views/PDFReader.swift:ReaderPDFView.fit", 15, .isAViewersOwnCode, ["PDFFit"]),
        .init("ReaderViews/Views/PDFReader.swift:ReaderPDFView.links", 15, .isAViewersOwnCode, ["PDFLinkPolicy"]),
        .init("ReaderViews/Views/PDFReader.swift:ReaderPDFView.model", 15, .isAViewersOwnCode, ["PDFReaderModel"]),
        .init("RelayBar/InterfaceCheck.swift:InterfaceCheck.LibraryNames.pdf", 15, .drawsACheckOrBoard, ["pdf"]),
        .init("RelayBar/InterfaceCheck.swift:InterfaceCheck.LibraryNames.pdfWord", 15, .drawsACheckOrBoard, ["pdfWord"]),
        .init("RelayBar/InterfaceCheck.swift:InterfaceCheck.writeLibrary", 15, .drawsACheckOrBoard, ["pdf", "writePDF"]),
        .init("RelayBar/InterfaceCheck.swift:InterfaceCheck.writePDF", 15, .drawsACheckOrBoard, ["writePDF"]),
        .init("RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.pdfRow", 15, .drawsACheckOrBoard, ["pdf", "pdfRow", "pdfWord"]),
        .init("RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.run", 15, .drawsACheckOrBoard, ["pdfRow"]),
        .init("RelayBar/ReaderRemoteHelper.swift:ReaderRemoteHelper.script", 13, .namesAnExtension, ["\"image\"", "\"text\"", "\"txt\"", "markdown", "video"]),
        .init("RelayBar/RemoteFileBroker.swift:RemoteFileBroker.Session.preview", 14, .pairsCompanions, ["isMedia"]),
        .init("RelayBar/RemoteFileBroker.swift:RemoteFileBroker.companionGroups", 14, .pairsCompanions, ["isMedia"]),
        .init("RelayBar/SettingsView.swift:ReaderSettingsSection.body", 3, .readsASettingsRow, [""]),
    ]

    /// Where a kind's word in RelayBar's sources means something else, each place with its reason.
    /// The sites that know a kind where the scan cannot see it (surveyor ids from `viewer-stage-plan.md` part 1), each
    /// with the step that removes it and why the scan misses it. `PluginNameScan.stale` fails on a place no longer
    /// declared, so the stage that removes a site deletes its entry here.
    static let handKept: [PluginNameScan.HandKept] = [
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.playback", 9, .holdsPerKindState,
              "M35: the player of the video kind, named for what it does"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.playbackRegistry", 9, .choosesAViewer,
              "M8: the registry only the video plugin fills, named for what it does"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.tree", 5, .choosesAViewer,
              "M10: the core playback, documents, search and originals nodes are built for particular kinds under service names"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.rendering", 5, .choosesAViewer,
              "M11: decides the rendered or source view of the document kinds through a setting key, no kind word"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.mayRenderStructured", 5, .choosesAViewer,
              "M11: decides which kinds have a rendered view, through `rendering`"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.showDocument", 5, .choosesAViewer,
              "M13: opens the document viewer, named for the document kinds as a group"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.clearPlayback", 9, .holdsPerKindState,
              "M13: stops the video kind's player"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.retireSelection", 5, .holdsPerKindState,
              "M13: retires the document and video viewers by name of what they hold"),
        .init("ReaderKit/Services/ReaderComposition.swift:ReaderComposition.documentRenderer", 5, .holdsPerKindState,
              "M37: the document kinds' renderer, reached from the core"),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.read", 4, .answersADetail,
              "M17: the Type row reads the closed list through a value, `photo.format.rawValue`"),
        .init("ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.rows", 4, .answersADetail,
              "M17: the Type row reads the closed list through a value, `photo.format.rawValue`"),
        .init("ReaderKit/Store/LibraryStore+Back.swift:LibraryStore.loadMetadata", 4, .answersADetail,
              "M55: the Type row reads the closed list through a value, `photo.format.rawValue`"),
        .init("ReaderViews/Views/FolderSidebar.swift:FileTree.Coordinator.outlineView", 4, .answersADetail,
              "M55: the tree's spoken type reads the closed list through a value, `format.rawValue`"),
        .init("ReaderViews/Views/SearchResultsList.swift:ResultCell.configure", 4, .answersADetail,
              "M55: a result's spoken type reads the closed list through a value, `format.rawValue`"),
        .init("ReaderKit/Services/RelayRemoteClient.swift:RelayRemoteClient.transfer", 13, .readsFromAHost,
              "M23: the size limit of a host read is chosen per kind through `PreviewLimits`, no kind word"),
        .init("ReaderKit/Search/DocumentTextSource.swift:ReaderDocumentText.source", 13, .filtersASearch,
              "M29: indexes the document kinds' text, named for the group"),
        .init("ReaderKit/Search/DocumentTextSource.swift:DocumentTextFeature", 13, .filtersASearch,
              "M29: the node that indexes the document kinds' text, named for the group"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.showsDocumentInfo", 8, .drawsViewerChrome,
              "M33: a store flag for the document kinds' info panel, named for the group"),
        .init("ReaderKit/Services/ReaderMediaFeatures.swift:OriginalsFeature", 13, .readsFromAHost,
              "M34: the originals node serves the kinds with companions, named for what it does"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.playback", 9, .holdsPerKindState,
              "M35: the store's reach to the video kind's player"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.togglePlayback", 8, .drawsViewerChrome,
              "M57: Play in the menus acts on the video kind"),
        .init("ReaderViews/ReaderMenus.swift:ReaderMenus.performCommand", 8, .drawsViewerChrome,
              "M57: the menu's Play command, named for what it does"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.revealFind", 8, .drawsViewerChrome,
              "M37: Find in a document, named for what it does"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.documentRenderer", 5, .holdsPerKindState,
              "M37: the store's reach to the document kinds' renderer"),
        .init("ReaderKit/Store/LibraryStore.swift:LibraryStore.openDocumentLink", 14, .pairsCompanions,
              "M37: follows a link between documents, named for the group"),
        .init("ReaderKit/Store/FileMutations.swift:FileMutations.canDelete", 8, .decidesAnAction,
              "M40: Delete is offered by the file, its kind decided upstream through the selection"),
        .init("ReaderViews/Views/DocumentPreview.swift:DocumentPreview.show", 5, .isAViewersOwnCode,
              "M54: the document viewer's own drawing, named for the group"),
        .init("ReaderKit/Services/DocumentFocus.swift:DocumentFocus.ownsKeys", 8, .drawsViewerChrome,
              "M56: the document viewer's claim on keys, named for the group"),
        .init("RelayBar/RemoteFileBroker.swift:RemoteFileBroker.originalLimit", 13, .readsFromAHost,
              "M59: the broker's per-kind limit through `PreviewLimits.original(named:)`, no kind word"),
        .init("RelayBar/RemoteFileBroker.swift:RemoteFileBroker.Session.comments", 13, .readsFromAHost,
              "M59: the broker reads comments only for the document kinds, named for the comments"),
    ]

    static let notKind: [String: String] = [
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.close:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.copy:\"c\"": "a key's letter",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.downloadFolder:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.addPath:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.openFolder:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.openQuickly:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Actions/LibraryActions.swift:LibraryActions.upload:.file": "the File menu (`AppMenu.file`)",
        "ReaderKit/Comments/DocumentComments.swift:DocumentComments.copyAll:markdown": "comments written out as Markdown text",
        "ReaderKit/Comments/DocumentComments.swift:DocumentComments.markdown:markdown": "comments written out as Markdown text",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions:imagesExtension": "the reader extensions the app mounts, listed where it lists its plugins",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions:moreImagesExtension": "the reader extensions the app mounts, listed where it lists its plugins",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions:pdfExtension": "the reader extensions the app mounts, listed where it lists its plugins",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions:videoExtension": "the reader extensions the app mounts, listed where it lists its plugins",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.moreImages:moreImages": "the reader extensions the app mounts, listed where it lists its plugins",
        "ReaderKit/Models/MediaKeyAction.swift:MediaKeyAction.ansi:\"c\"": "a key's letter",
        "ReaderKit/Models/MediaKeyAction.swift:MediaKeyAction.ansi:\"h\"": "a key's letter",
        "ReaderKit/Search/LibrarySearch.swift:FileListSearch.apply:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Search/LibrarySearch.swift:FileListSearch.prepare:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Search/LibrarySearch.swift:FileListSearch.textHit:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Search/QuickOpen.swift:LibraryStore.openQuickRow:.file": "Quick Open goes to a file, not a folder (`QuickOpen.Destination.file`)",
        "ReaderKit/Search/QuickOpen.swift:LibrarySearchState.quickOpenRows:.file": "Quick Open goes to a file, not a folder (`QuickOpen.Destination.file`)",
        "ReaderKit/Search/SearchModels.swift:SearchHit.isTextMatch:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Search/SearchText.swift:LibrarySearchAccess.hostCompanionText:.text": "a key path to a value's text (`\\.text`)",
        "ReaderKit/Search/SearchText.swift:PhotoItem.searchFile:.file": "a search reads a file, not a companion (`SearchFile.Kind.file`)",
        "ReaderKit/Services/LibraryPlaceServices.swift:LocalExporting.replacementsKnownNow:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Services/LibraryPlaceServices.swift:LocalExporting.export:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Services/LibraryPlaceServices.swift:HostExporting.files:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Store/Transfers.swift:Transfers.exportSelected:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Store/Transfers.swift:Transfers.export:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Store/Transfers.swift:Transfers.done:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Store/Transfers.swift:Transfers.exportHere:.file": "an export goes to a file, not into a folder (`ExportTarget.file`)",
        "ReaderKit/Services/ExactCopyExporter.swift:ExactCopyExporter:.file": "an export replaces a file (`ExactCopyExporter.Replacement.file`)",
        "ReaderKit/Services/ExactCopyExporter.swift:ExportDestination.init:.file": "an export replaces a file (`ExactCopyExporter.Replacement.file`)",
        "ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader.read:.file": "a byte count written in the file style (`ByteCountFormatter.CountStyle.file`)",
        "ReaderKit/Services/ImageMetadataReader.swift:ImageMetadataReader:.file": "a byte count written in the file style (`ByteCountFormatter.CountStyle.file`)",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.mounted:.images": "the reader plugins RelayBar mounts, by their constants",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.mounted:.pdf": "the reader plugins RelayBar mounts, by their constants",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.mounted:.video": "the reader plugins RelayBar mounts, by their constants",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.mounted:moreImageFormats": "the reader plugins RelayBar mounts, by their constants",
        "ReaderKit/Services/RemoteReview.swift:RelayRemoteClient.searchLibrary:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Store/LibraryStore+Back.swift:LibraryStore.loadMetadata:.file": "a byte count written in the file style (`ByteCountFormatter.CountStyle.file`)",
        "ReaderKit/Store/LibrarySearchState.swift:LibrarySearchState.searchMarks:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderKit/Store/LibraryStore.swift:LibraryStore.treeDetail:.file": "a byte count written in the file style (`ByteCountFormatter.CountStyle.file`)",
        "ReaderViews/ReaderMenus.swift:ReaderMenus.menus:.file": "the File menu (`AppMenu.file`)",
        "ReaderViews/Views/FolderSidebar.swift:ChangedDot.init:.image": "the accessibility role of a picture",
        "ReaderViews/Views/SearchResultsList.swift:ResultCell.applyColors:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "ReaderViews/Views/SearchResultsList.swift:ResultCell.configure:.text": "a search hit's text match (`SearchHit.Match.text`)",
        "RelayBar/InterfaceCheck.swift:InterfaceCheck.writeLibrary:.png": "a picture written as PNG",
        "RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.letterCodes:\"c\"": "a key's letter",
        "RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.letterCodes:\"h\"": "a key's letter",
        "RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.picture:.png": "a picture written as PNG",
        "RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.pointRows:\"c\"": "a key's letter",
        "RelayBar/InterfaceCheckDriver.swift:InterfaceCheckDriver.pointRows:\"h\"": "a key's letter",
        "RelayBar/MainMenu.swift:RelayBarMainMenu.expectedTitles:\"File\"": "the File menu's title",
        "RelayBar/MainMenu.swift:RelayBarMainMenu.init:\"h\"": "a key's letter",
        "RelayBar/RemoteFile.swift:SFTPListingParser.directFileEntry:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFile.swift:SFTPListingParser.parse:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFileBroker.swift:RemoteFileBroker.Session.download:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFileBroker.swift:RemoteFileBroker.Session.fetch:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFileBroker.swift:RemoteFileBroker.sftpDelete:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFileBroker.swift:RemoteFileBroker.sftpStats:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/RemoteFileBroker.swift:RemoteFileBroker.sftpUnchanged:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/SFTPRemoteFileService.swift:SFTPRemoteFileService.delete:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
        "RelayBar/SFTPRemoteFileService.swift:SFTPRemoteFileService.uploadWithProgress:.file": "a host entry that is a file, not a folder (`RemoteFileEntry.Kind.file`)",
    ]

    /// An environment RelayBar's root site builds its plugins' nodes from; nothing runs them.
    @MainActor
    static func environment() throws -> RelayBarEnvironment {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PluginNameScan-\(UUID().uuidString)"))
        return RelayBarEnvironment(
            defaults: defaults, catalog: RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")),
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            showsWindows: false, recoveryEvents: NoEvents(), recoveryDebounce: .milliseconds(50),
            serviceProbe: NoProbe())
    }

    /// Every site RelayBar's plugins use, each with an environment that builds every node a plugin brings there: a
    /// running reader's preference document with every Settings > Previews row on, comment storage, and RelayBar's
    /// environment. A shared plugin's nodes for a host's realm, which the Mac has not, are read as well.
    @MainActor
    static func sites() throws -> [PluginSiteEnvironment] {
        let environment = try environment()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = ReaderPreferences(url: folder.appendingPathComponent("reader.json")).store.value
        let kinds = RelayBarComposition.plugins.catalog
        let storage: @Sendable (URL) -> any CommentStorage = { LocalCommentStorage(root: $0) }
        return [ReaderPlace.localRoot, .remoteRealm].flatMap { place -> [PluginSiteEnvironment] in [
            .site(MacReaderSites.Formats.self, ReaderFormatsSite(place: place, kinds: kinds, document: document)),
            .site(MacReaderSites.Documents.self, ReaderDocumentsSite(place: place, commentStorage: storage, document: document)),
            .site(ReaderSite.self, place),
        ] } + [.site(MacReaderSites.RemoteSession.self), .site(PluginSites.AppRoot.self), .site(PluginSites.EachHost.self, UUID()),
               .site(RelayBarSites.Root.self, environment)]
    }

    @MainActor
    func testOutsideItsOwnDeclarationsTheListAndThePluginsWindowNoMacCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(of: RelayBarComposition.plugins, sites: Self.sites(),
                                             in: [Self.sources, Self.shared])
        XCTAssertGreaterThan(names.ids.count, 8)
        for word in ["pdf", "image", "video", "page", "reader-host-session", "preview.pdf", "search.pdf", "markdown"] {
            XCTAssertTrue(names.ids.contains(word), word)
        }
        let hits = try PluginNameScan.hits(in: Self.sources, names: names)
            + PluginNameScan.hits(in: Self.packaging, names: names)
        PluginNameScan.dumpIfAsked(hits, scope: "mac")
        let allowed = Self.allowed.merging(Self.notKind) { a, _ in a }
        let all = allowed.merging(PluginNameScan.keys(of: Self.later)) { a, _ in a }
        let unexplained = PluginNameScan.unexplained(hits, allowed: all)
        XCTAssertEqual(unexplained, [], "A plugin or a kind named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(allowed, hits: hits), [], "allowed but no longer named")
        XCTAssertEqual(PluginNameScan.unused(Self.later, hits: hits, names: names), [], "listed for later but no longer found")
        XCTAssertEqual(PluginNameScan.misfiled(Self.later), [], "an entry left to the PDF stage, or a word listed twice")
        XCTAssertEqual(try PluginNameScan.stale(Self.handKept, in: Self.sources), [], "kept by hand but no longer declared")

        // The shared sources, read with RelayBar's own plugins' names and kinds.
        let shared = try PluginNameScan.hits(in: Self.shared, names: names)
        PluginNameScan.dumpIfAsked(shared, scope: "shared-mac")
        let sharedAllowed = PluginNameScan.sharedAllowed.merging(Self.inShared) { a, _ in a }
            .merging(PluginNameScan.sharedNotKind) { a, _ in a }
        let unexplainedShared = PluginNameScan.unexplained(
            shared, allowed: sharedAllowed.merging(PluginNameScan.keys(of: PluginNameScan.sharedLater)) { a, _ in a })
        XCTAssertEqual(unexplainedShared, [], "A RelayBar plugin or kind named in shared code:\n" + unexplainedShared.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(Self.inShared, hits: shared), [], "allowed but no longer named")
        XCTAssertEqual(PluginNameScan.unused(PluginNameScan.sharedNotKind, hits: shared).filter { PluginNameScan.canFind($0, names: names) },
                       [], "allowed but no longer found")
        XCTAssertEqual(PluginNameScan.unused(PluginNameScan.sharedLater, hits: shared, names: names), [],
                       "listed for later but no longer found")

        // The trees name no plugin: what a tree builder still names is a kind, listed for later.
        let outlines = try PluginNameScan.swiftFiles(in: Self.sources).map { SwiftOutline(try String(contentsOf: $0, encoding: .utf8)) }
        for builder in Self.treeBuilders {
            XCTAssertTrue(outlines.contains { outline in outline.declarations.contains { $0.place == builder } },
                          "\(builder) is a declaration the scan reads")
        }
        let inTrees = hits.filter { hit in Self.treeBuilders.contains { hit.place.contains(":" + $0 + ":") || hit.place.hasSuffix(":" + $0) } }
        XCTAssertEqual(inTrees.filter { !$0.isKind }.map(\.description), [], "a tree builder names no plugin")
    }

    /// A plugin is constructed only in its own file, under a `Plugins` folder.
    func testNoMacCodeOutsideAPluginsFileConstructsAPlugin() throws {
        XCTAssertEqual(try PluginNameScan.constructionsOutsidePluginFiles(in: Self.sources).map(\.description), [])
    }
}

/// Doubles that only let the scan build RelayBar's plugin nodes: nothing runs them.
private struct NoEvents: RecoveryEvents { func events() -> AsyncStream<Void> { AsyncStream { $0.finish() } } }
private struct NoProbe: ServiceProbing { func probe(_ url: URL) async -> ServiceLabel { ServiceLabel(name: nil, isResponding: false) } }
