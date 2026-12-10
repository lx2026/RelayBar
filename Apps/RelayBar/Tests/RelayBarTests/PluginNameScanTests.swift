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
        "DocumentReview/CommentsFile.swift:CommentsFile.folder:\"comments\"": "the folder comments files are kept in",
        // Kind ids, read with every plugin of the list: saved data, the fallback kind, and words of the same spelling.
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"image\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"video\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"markdown\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"html\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"text\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"file\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.legacy:\"pdf\"": "a kind's name in a file build 44 wrote",
        "ReaderCore/FileKinds.swift:FileKindID.file:\"file\"": "the fallback kind every catalog has",
        "ReaderCore/FileKinds.swift:KindCatalog.defaultFile:\"page\"": "the fallback kind's viewer when no plugin gives one",
        "CompositionFixtures/PluginNameScan.swift:PluginNameScan.textExtensions:\"html\"": "a file extension the scan reads",
        "CompositionFixtures/BrowsingFixtures.swift:BrowsingFixture.expected:\"file\"": "a fixture file's name",
        "CompositionFixtures/BrowsingFixtures.swift:BrowsingFixture.observed:\"file\"": "a fixture file's name",
        "DocumentReview/StructuredPreview.swift:StructuredPreview.notebook:\"markdown\"": "a notebook cell's type",
        "DocumentReview/StructuredPreview.swift:StructuredPreview.notebook:\"text\"": "a notebook output's field",
        "DocumentReview/StructuredPreview.swift:NotebookPlaces.init:\"text\"": "a notebook output's field",
        "DocumentReview/StructuredSourceChoice.swift:StructuredPreview.notebookText:\"text\"": "a notebook output's field",
        "DocumentReview/ViewerFind.swift:WebPageFind.find:\"text\"": "a field of the page's find message",
        "MarkdownRendering/CodeHighlighter.swift:CodeHighlighter.aliases:\"html\"": "a code block's language",
        "MarkdownRendering/CodeHighlighter.swift:CodeHighlighter.aliases:\"markdown\"": "a code block's language",
        "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.markdown:\"markdown\"": "a file extension",
        "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.html:\"html\"": "a file extension",
        "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.text:\"text\"": "a file extension",
        "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.pdf:\"pdf\"": "a file extension",
        "PreviewSupport/WebsiteName.swift:WebsiteName.recognizing:\"html\"": "a content type",
    ]

    /// Where RelayBar's sources still name a particular plugin or kind outside its own files, each with the stage of
    /// Task 120 that removes it. A hit not listed here or in `allowed` fails, and an entry that no longer matches a hit
    /// fails, so the list can only shrink. No entry may be a tree builder. Task 120 ends with this list empty: the
    /// builder of its last stage deletes it, and `PluginNameScan.sharedLater` with it.
    static let later: [String: String] = [
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"image\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"video\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"markdown\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"html\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"text\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.kind:\"pdf\"":
            "viewer stage (item 6): the Mac's closed `PhotoFormat` list, each case's kind",
        "ReaderKit/Models/PhotoItem.swift:PhotoFormat.textExtensions":
            "viewer stage (item 6): the closed `PhotoFormat` list reads the text kind's extensions",
        "ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.reads:\"pdf\"":
            "PDF stage (item 9): PDF's search text source, which PDF's plugin will bring",
        "ReaderKit/Search/DocumentTextSource.swift:ReaderPDFText.source:\"pdf\"":
            "PDF stage (item 9): PDF's search text source, which PDF's plugin will bring",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"image\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"video\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"markdown\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"html\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"text\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"pdf\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors:\"file\"":
            "viewer stage (item 6): the closed list of Settings > Previews rows, which the plugins' reader parts already carry",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors":
            "viewer stage (item 6): the Images row's extensions read from the image kind and More Image Formats' addition",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.enabledKinds":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.kind":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.showsPDF:\"pdf\"":
            "PDF stage (item 9): the reader asks whether a file is shown in the PDF viewer",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.pdf:\"pdf\"":
            "PDF stage (item 9): the reader opens a PDF through its format by name",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.playbackSettingsID:\"playback.video\"":
            "viewer stage (item 6): the video viewer's playback named by its node and kind",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.playbackSettingsID:\"video\"":
            "viewer stage (item 6): the video viewer's playback named by its node and kind",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.preparePlayback:\"video\"":
            "viewer stage (item 6): the video viewer's playback opened by its kind",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferenceDocument.defaultPreview":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferenceDocument.validate":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferenceDocument.validate:\"image\"":
            "viewer stage (item 6): the Images row's limit is checked apart by name",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.maximumBytes":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.setMaximumBytesStored":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderPreferences.swift:ReaderPreferences.updatePreview":
            "viewer stage (item 6): reads the closed list of Settings > Previews rows",
        "ReaderKit/Services/ReaderSites.swift:ReaderFormatsSite.format":
            "viewer stage (item 6): a plugin's format reads its row from the closed list of Settings > Previews rows",
        "ReaderKit/Store/LibraryStore+Hosts.swift:LibraryStore.exceedsViewingLimit:\"pdf\"":
            "store split (item 8): the store reads PDF's limit by name; the PDF stage may not edit the store",
        "ReaderViews/Views/MainWorkspace.swift:VideoStage.body:\"video\"":
            "viewer stage (item 6): the main window asks whether the Video row is on by name",
        "RelayBar/SettingsView.swift:ReaderSettingsSection.body":
            "viewer stage (item 6): Settings lists the closed list of Settings > Previews rows",
    ]

    /// Every site RelayBar's plugins use, each with an environment that builds every node a plugin brings there: a
    /// running reader's preference document with every Settings > Previews row on, comment storage, and RelayBar's
    /// environment. A shared plugin's nodes for a host's realm, which the Mac has not, are read as well.
    @MainActor
    static func sites() throws -> [PluginSiteEnvironment] {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PluginNameScan-\(UUID().uuidString)"))
        let environment = RelayBarEnvironment(
            defaults: defaults, catalog: RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")),
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            showsWindows: false, recoveryEvents: NoEvents(), recoveryDebounce: .milliseconds(50),
            serviceProbe: NoProbe())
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
        let all = Self.allowed.merging(Self.later) { a, _ in a }
        let unexplained = PluginNameScan.unexplained(hits, allowed: all)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(all, hits: hits), [], "allowed but no longer named")

        // The shared sources, read with RelayBar's own plugins' names.
        let shared = try PluginNameScan.hits(in: Self.shared, names: names)
        let sharedAllowed = PluginNameScan.sharedAllowed.merging(Self.inShared) { a, _ in a }
            .merging(PluginNameScan.sharedLater) { a, _ in a }
        let unexplainedShared = PluginNameScan.unexplained(shared, allowed: sharedAllowed)
        XCTAssertEqual(unexplainedShared, [], "A RelayBar plugin named in shared code:\n" + unexplainedShared.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(Self.inShared, hits: shared), [], "allowed but no longer named")
        XCTAssertEqual(PluginNameScan.unused(PluginNameScan.sharedLater, hits: shared), [], "listed for later but no longer named")
        XCTAssertEqual(all.keys.filter { key in Self.treeBuilders.contains { key.contains(":" + $0) } }, [],
                       "a tree builder names no plugin")
    }

    /// A plugin is constructed only in its own file, under a `Plugins` folder.
    func testNoMacCodeOutsideAPluginsFileConstructsAPlugin() throws {
        XCTAssertEqual(try PluginNameScan.constructionsOutsidePluginFiles(in: Self.sources).map(\.description), [])
    }
}

/// Doubles that only let the scan build RelayBar's plugin nodes: nothing runs them.
private struct NoEvents: RecoveryEvents { func events() -> AsyncStream<Void> { AsyncStream { $0.finish() } } }
private struct NoProbe: ServiceProbing { func probe(_ url: URL) async -> ServiceLabel { ServiceLabel(name: nil, isResponding: false) } }
