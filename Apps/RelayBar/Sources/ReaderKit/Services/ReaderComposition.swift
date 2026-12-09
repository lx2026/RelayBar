import AppKit
import Combine
import Composition
import DocumentReview
import HouseStyle
import PreviewSupport
import ReaderCore
import RemoteHostContracts
import SwiftData

/// One WebKit document renderer follows the selection in either world.
@MainActor
final class DocumentRendererOwner {
    let client: any RemoteDocumentReading
    private var current: DocumentRenderer?
    init(client: any RemoteDocumentReading) { self.client = client }
    var renderer: DocumentRenderer {
        if let current { return current }
        let renderer = DocumentRenderer(client: client); current = renderer; return renderer
    }
    func stop() { current?.stop() }
    func suspendRemote(_ message: String) { current?.suspendRemote(message) }
    func finishStopping() async { await current?.finishStopping() }
}

@MainActor
public struct ReaderPreviewContent {
    public var image: CGImage?
    public var document: DocumentRenderer?
    public var playback: PlaybackController?
    /// A PDF read whole and opened by the shared reader (Task 118).
    public var pdf: PDFReading?
}

@MainActor
public struct ReaderPreviewRequest {
    let photo: PhotoItem
    var pixels = 2048
    var priority = 0
    var cacheImage = true
    var location: DocumentLocation?
    var path: String?
    var downloadOriginal = true
    /// A notebook or a table whose plugin is on: the renderer shows it rendered if its bytes allow, else as text.
    var structured = false
    /// A PDF's first page as a picture for a tile, at `pixels`, rather than the PDF itself.
    var firstPage = false
}

// MARK: - Preview features, written once and mounted in both worlds

/// The registries the shell opens previews through. They outlive any feature; registrations come and go.
@MainActor
struct ReaderPreviewRegistries {
    let previews = ReaderComposition.Registry()
    let remotePreviews = ReaderComposition.Registry()
    let playback = ReaderComposition.Registry()
    let remotePlayback = ReaderComposition.Registry()
}

/// Collects this world's preview and playback formats into the registries the shell opens through. In the remote realm
/// it exists only while there is a session.
struct PreviewHostFeature: Feature {
    @Constant var registries: ReaderPreviewRegistries
    @Need(ReaderServices.MediaSource.self) var source
    @Collect(ReaderServices.PreviewFormats.self) var previews
    @Collect(ReaderServices.PlaybackFormats.self) var playback

    func run(_ context: FeatureContext) async throws {
        (source.isRemote ? registries.remotePreviews : registries.previews).follow(previews)
        (source.isRemote ? registries.remotePlayback : registries.playback).follow(playback)
    }
}

/// Video-poster previews. The descriptor is configuration: a new limit reloads this format alone.
struct MediaPreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.Thumbnails.self) var thumbnails
    @Need(ReaderServices.MediaSource.self) var source

    func run(_ context: FeatureContext) async throws {
        try Self.register(descriptor, previews: previews, thumbnails: thumbnails, remote: source.isRemote, in: context)
    }

    @MainActor static func register(_ descriptor: PreviewDescriptor, previews: Contributor<ReaderComposition.Format>, thumbnails: ReaderThumbnailsFeature,
                         remote: Bool, in context: FeatureContext) throws {
        try previews.register(descriptor, in: context) { request in
            try context.checkActive()
            guard (request.photo.remote != nil) == remote else { throw CompositionError("Preview location changed.") }
            let image = try await thumbnails.image(request.photo, pixels: request.pixels, priority: request.priority, cacheImage: request.cacheImage)
            try Task.checkCancellation()
            guard let image else { throw CompositionError("Preview unavailable for this file.") }
            return PreviewResource(ReaderPreviewContent(image: image))
        }
    }
}

/// Image previews: the kind's formats and the extensions each kind addition declared on in this place adds, read from
/// the catalog when the tree is planned, so switching an addition reloads this format alone and a plugin's node
/// loading late reloads nothing.
struct ImagePreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    /// The catalog of the reader's plugins.
    @Constant var kinds: KindCatalog
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.Thumbnails.self) var thumbnails
    @Need(ReaderServices.MediaSource.self) var source
    @Declared(ReaderDeclarations.KindAdditions.self) var additions

    func run(_ context: FeatureContext) async throws {
        let on = Set(additions), kinds = kinds
        let added = kinds.extensions(of: "image", additionIsOn: { !kinds.switchableAdditions.contains($0) || on.contains($0) })
        let current = PreviewDescriptor(id: descriptor.id, title: descriptor.title,
                                        extensions: added, maximumBytes: descriptor.maximumBytes)
        try MediaPreviewFormat.register(current, previews: previews, thumbnails: thumbnails, remote: source.isRemote, in: context)
    }
}

/// Markdown, HTML, text and other-file previews in the shared document renderer. A notebook or a table is served by
/// the format of its kind, text or other file, with that kind's limit; the request says whether to try it rendered.
struct DocumentPreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.Documents.self) var documents
    @Need(ReaderServices.LocalAccess.self) var access
    @Need(ReaderServices.MediaSource.self) var source
    /// The extensions Notebook Preview and Table Preview render here while they are on; read as each file opens, so a
    /// switch never reloads this format or the file on show.
    @Collect(ReaderServices.RenderedFormats.self) var rendered

    func run(_ context: FeatureContext) async throws {
        let remote = source.isRemote, documents = documents, access = access, limit = Int(descriptor.maximumBytes)
        let rendered = rendered
        try previews.register(descriptor, in: context) { request in
            try context.checkActive()
            guard (request.photo.remote != nil) == remote else { throw CompositionError("Preview location changed.") }
            guard let location = request.location, let path = request.path else { throw CompositionError("Choose a document location.") }
            let lease: ReaderLocalAccessLease?
            if case .local(let root) = location { lease = try access.acquire([root], rootID: request.photo.rootID) }
            else { lease = nil }
            let renderer = documents.renderer
            let ext = (path as NSString).pathExtension.lowercased()
            let structured = request.structured && rendered.entries.contains { $0.contains(ext) }
            renderer.show(path: path, location: location, maximumBytes: limit, structured: structured)
            return PreviewResource(ReaderPreviewContent(document: renderer), stop: { renderer.stop() },
                                   dispose: { await renderer.finishStopping(); lease?.release() })
        }
    }
}

/// A PDF, read whole and opened by the shared reader, which takes away its untrusted actions and names a lock: from this
/// Mac under the folder's access, from a host through the session's download of originals and its disk cache, the path
/// Open in Default App takes, never the document path. For a tile, the first page of a PDF on this Mac (Task 118).
struct PDFPreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.LocalAccess.self) var access
    @Need(ReaderServices.MediaSource.self) var source
    @Need(ReaderServices.Thumbnails.self) var thumbnails

    /// Opens on any thread; the reader is handed to the main actor once, and used only there after.
    private struct Opened: @unchecked Sendable { let reading: PDFReading }

    func run(_ context: FeatureContext) async throws {
        let remote = source.isRemote, session = source.session, access = access, thumbnails = thumbnails
        let limit = Int(descriptor.maximumBytes), title = descriptor.title
        try previews.register(descriptor, in: context) { request in
            try context.checkActive()
            let photo = request.photo
            guard photo.format == .pdf, (photo.remote != nil) == remote else { throw CompositionError("Preview location changed.") }
            if request.firstPage, remote { throw CompositionError("Preview unavailable for this file.") }
            let url: URL
            let place: (root: URL, path: String)
            let lease: ReaderLocalAccessLease?
            if remote {
                guard let session else { throw CompositionError("Preview location changed.") }
                url = try await session.files.resolve(photo, allowVideo: false).url
                place = (url.deletingLastPathComponent(), url.lastPathComponent)
                lease = nil
            } else {
                url = photo.url
                place = PDFFileRead.place(of: photo)
                lease = try access.acquire([photo.url], rootID: photo.rootID)
            }
            defer { lease?.release() }
            try context.checkActive()
            if request.firstPage {
                // A tile's first page is made as an image's thumbnail is: off the main thread, a few at a time, and
                // kept in the thumbnail cache by the file's path, date and size, so a changed file is drawn again.
                let image = try await thumbnails.image(photo, pixels: request.pixels, priority: request.priority,
                                                       cacheImage: request.cacheImage)
                try Task.checkCancellation()
                guard let image else { throw CompositionError("Preview unavailable for this file.") }
                return PreviewResource(ReaderPreviewContent(image: image))
            }
            let read = Task.detached(priority: .userInitiated) { () throws -> Opened in
                // Read whole, so the file is not held open or mapped while it is on show; by its real bytes, at most
                // the limit, stopping when the person moves on.
                let data = try PDFFileRead.read(root: place.root, path: place.path, limit: limit, title: title)
                try Task.checkCancellation()
                return Opened(reading: try PDFReading(data: data))
            }
            let opened = try await withTaskCancellationHandler { try await read.value } onCancel: { read.cancel() }
            try Task.checkCancellation()
            return PreviewResource(ReaderPreviewContent(pdf: opened.reading))
        }
    }
}

/// A PDF's bytes read for the viewer and for file search: opened as a Markdown file's bytes are
/// (`DocumentResources.descriptor`, refusing a symbolic link anywhere in the path and anything but a regular file,
/// never blocking on a FIFO), a megabyte at a time, stopping when the task is cancelled; refused once its real bytes
/// pass the limit, whatever size it was listed with; and refused when it changes while it is read, in the words a local
/// document uses. PDFKit is handed the bytes, never the path.
enum PDFFileRead {
    static let chunk = 1 << 20

    /// `path` below `root`, each component checked as the Markdown read checks it.
    static func read(root: URL, path: String, limit: Int, title: String) throws -> Data {
        let fd = try DocumentResources.descriptor(root: root, path: path)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let over = CompositionError("This file exceeds the \(title) preview limit.")
        let before = try DocumentResources.stamp(fd)
        guard before.1 <= limit else { throw over }
        var data = Data()
        data.reserveCapacity(min(limit, before.1))
        while true {
            try Task.checkCancellation()
            guard let part = try handle.read(upToCount: chunk), !part.isEmpty else { break }
            data.append(part)
            guard data.count <= limit else { throw over }
        }
        guard try DocumentResources.stamp(fd).0 == before.0, data.count == before.1 else {
            throw HostError("File is changing. Retry shortly.")
        }
        return data
    }

    /// The file at `url`, its own name checked: for a host's PDF in the session's cache.
    static func read(_ url: URL, limit: Int, title: String) throws -> Data {
        try read(root: url.deletingLastPathComponent(), path: url.lastPathComponent, limit: limit, title: title)
    }

    /// A file of the library on this Mac as its library root and its path below it, so every folder between them is
    /// checked; its own folder and name when the two do not meet.
    static func place(of photo: PhotoItem) -> (root: URL, path: String) {
        let parts = (try? DocumentResources.components(photo.relativePath)) ?? []
        var root = photo.url
        for _ in parts { root = root.deletingLastPathComponent() }
        let path = parts.joined(separator: "/")
        if !parts.isEmpty, root.appendingPathComponent(path).standardizedFileURL.path == photo.url.standardizedFileURL.path {
            return (root, path)
        }
        return (photo.url.deletingLastPathComponent(), photo.url.lastPathComponent)
    }
}

/// A plugin's kind additions in a place, as a node on the map. It offers nothing: whether a file lists as the added kind
/// is read from the declarations themselves by the features that list, show and search files, known before this loads.
/// As on mobile, the node only checks that the catalog holds each addition the plugin declares, and fails with a reason
/// when one is missing.
struct MoreImageFormatsFeature: Feature {
    let kinds: KindCatalog
    @Declared(ReaderDeclarations.KindAdditions.self) var additions
    func run(_ context: FeatureContext) async throws {
        for addition in additions { _ = try kinds.extensions(addedBy: addition) }
    }
    static func == (a: Self, b: Self) -> Bool { a.kinds === b.kinds }
}

/// Notebook Preview or Table Preview: adds the extensions it renders to the document formats of its place, which read
/// the file. Like those formats, this node waits in the remote realm for a session.
struct StructuredPreviewPlugin: Feature {
    let id: String
    let extensions: Set<String>
    @Need(ReaderServices.MediaSource.self) var source
    @Contribute(ReaderServices.RenderedFormats.self) var rendered
    func run(_ context: FeatureContext) async throws { try rendered.add(extensions, id: id) }
}

/// Video playback through the shared player. A remote video is fetched through the session first.
struct VideoPlaybackFormat: Feature {
    let descriptor: PreviewDescriptor
    @Contribute(ReaderServices.PlaybackFormats.self) var registry
    @Need(ReaderServices.Playback.self) var playback
    @Need(ReaderServices.MediaSource.self) var source

    func run(_ context: FeatureContext) async throws {
        let remote = source.isRemote, session = source.session, playback = playback
        try registry.register(descriptor, in: context) { request in
            try context.checkActive()
            guard request.photo.isVideo, (request.photo.remote != nil) == remote else {
                throw CompositionError("Choose a video at this location to play.")
            }
            try playback.prepare(request.photo, downloadOriginal: request.downloadOriginal) { photo in
                try context.checkActive()
                let local = try await session?.files.resolve(photo, allowVideo: true) ?? photo
                try context.checkActive()
                return local
            }
            return PreviewResource(ReaderPreviewContent(playback: playback.controller), stop: { playback.stop() },
                                   dispose: { await playback.finishStopping() })
        }
    }
}

struct DocumentsFeature: Feature {
    @Constant var owner: DocumentRendererOwner
    @Offer(ReaderServices.Documents.self) var documents

    func run(_ context: FeatureContext) async throws {
        let owner = owner
        try context.effect("document renderer", cancel: { owner.stop() }) { await owner.finishStopping() }
        documents.set(owner)
    }
}

/// The remote world's source: the session, while there is one.
struct RemoteSourceFeature: Feature {
    @Need(ReaderServices.SessionFiles.self) var files
    @Need(ReaderServices.SessionPreviews.self) var previews
    @Offer(ReaderServices.MediaSource.self) var source

    func run(_ context: FeatureContext) async throws { source.set(.remote(ReaderRemoteMedia(files: files, previews: previews))) }
}

// MARK: - The reader's features

@MainActor
public final class ReaderComposition: ObservableObject {
    public typealias Registry = FilePreviewRegistry<ReaderPreviewRequest, ReaderPreviewContent>
    typealias Format = PreviewFormat<ReaderPreviewRequest, ReaderPreviewContent>
    /// The app's runtime. The reader never sets its tree; it sets its own subtree through `mount`.
    public let runtime: FeatureRuntime
    /// Where the reader's features hang in the app's tree: set from `start()`, taken out by `stop()`.
    public let mount: SubtreeMount
    /// The remote realm's id in the app's runtime.
    public var remoteRealm: String { mount.realm("remote") }
    public let files: ReaderFileFeatures
    /// The reader's plugins, as the app mounts them: their kinds decide what every listed file is.
    public let plugins: [ReaderPlugin]
    /// The catalog of the plugins' kinds and additions, handed to everything that lists files.
    public let kinds: KindCatalog
    public let remoteLibrary = ReaderRemoteLibrary()
    public let library: ReaderLibraryFeatures
    /// The reader's preference document, owned by the app for its whole run; this opening observes it.
    public let preferences: ReaderPreferences
    public let link: ReaderRemoteLink
    public let media: ReaderMediaFeatures
    public let transfers: RemoteTransferState
    public let playback: PlaybackController
    private let registries = ReaderPreviewRegistries()
    public var registry: Registry { registries.previews }
    public var remoteRegistry: Registry { registries.remotePreviews }
    var playbackRegistry: Registry { registries.playback }
    var remotePlaybackRegistry: Registry { registries.remotePlayback }
    private let documentOwner: DocumentRendererOwner
    public var documentRenderer: DocumentRenderer { documentOwner.renderer }
    /// The comments on the document on show, while the Comments plugin is on.
    public var comments: DocumentComments {
        if let commentsController { return commentsController }
        let controller = DocumentComments(renderer: documentRenderer) { [weak self] target in
            guard let self else { return nil }
            return self.runtime.contributions(ReaderServices.CommentStores.self, realm: target?.remote != nil ? self.remoteRealm : nil).entries.first
        }
        commentsController = controller
        return controller
    }
    private var commentsController: DocumentComments?
    /// Where comments are kept; replaceable so tests can watch every write.
    var commentStorage: @Sendable (URL) -> any CommentStorage = { LocalCommentStorage(root: $0) }
    private let remoteAccess: ServicePort<ReaderRemoteAccess>
    /// Fixtures only: a node that offers the reader's session keys itself, mounted in place of the session made over
    /// RelayBar's contracts. Set before `start()`.
    var sessionFixture: FeatureNode?
    private var additionalFeatures: [FeatureNode]
    private var excluded: Set<String> = []
    private var started = false
    private var failureReports: AnyCancellable?
    private var hostFailureReports: AnyCancellable?
    /// The app's plugin choices, as last read from the app's preferences: the tree's input, read only by `tree`.
    private var pluginChoices = PluginChoices()
    public var enabledKinds: Set<String> {
        let document = preferences.store.value
        return Set(Self.descriptors.filter { document.preview($0.id).enabled }.map(\.id))
    }
    /// True while a session is available to the shell, from RelayBar or from a fixture.
    public var remoteAvailable: Bool { remoteAccess.value != nil }
    private var documentSession: PreviewSession<ReaderPreviewContent>?
    private var playbackSession: PreviewSession<ReaderPreviewContent>?
    let searchReadPriority = SearchReadPriority()
    private var documentTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var documentRetirement: Task<Void, Never>?
    private var playbackRetirement: Task<Void, Never>?
    private var documentGeneration = UUID()
    private var playbackGeneration = UUID()
    private var closing = false
    /// True while a change made through the reader is written: the reader applies it itself and the caller hears of
    /// an error, so the document's own observer leaves it alone.
    private var changingDirectly = false
    private var shutdownTask: Task<Void, Never>?
    private var shutdownComplete = false
    private var observations: Set<AnyCancellable> = []
    public var errorHandler: ((Error) -> Void)?
    public var remoteDidWithdraw: ((String) -> Void)?

    nonisolated public static let descriptors: [PreviewDescriptor] = [
        .init(id: "image", title: "Images", extensions: BuiltInKinds.image.extensions.union(BuiltInKinds.moreImages.extensions), maximumBytes: Int64(PreviewLimits.original)),
        .init(id: "video", title: "Video", extensions: PreviewFileTypes.video, maximumBytes: Int64.max),
        .init(id: "markdown", title: "Markdown", extensions: PreviewFileTypes.markdown, maximumBytes: Int64(PreviewLimits.document)),
        .init(id: "html", title: "HTML", extensions: PreviewFileTypes.html, maximumBytes: Int64(PreviewLimits.document)),
        .init(id: "text", title: "Text files", extensions: PhotoFormat.textExtensions, maximumBytes: Int64(PreviewLimits.document)),
        .init(id: "pdf", title: "PDF", extensions: PreviewFileTypes.pdf, maximumBytes: Int64(PreviewLimits.pdf)),
        .init(id: "file", title: "Other files", extensions: ["*"], maximumBytes: Int64(PreviewLimits.document))
    ]

    /// Remote folders come from RelayBar's six contracts, which the app offers through the runtime while the reader
    /// shows them (`wantsRemoteSession`). `preferences` defaults to a document of this opening's own at `preferencesURL`.
    /// `pluginChoices` publishes the app's plugin choices, the current ones first; without it every plugin is as by default.
    /// `runtime` is the app's; the reader's features hang under the node at `path` of its tree, at the root for nil.
    /// `plugins` is the app's mounting list (`RelayBarComposition.readerPlugins`).
    public init(runtime: FeatureRuntime, at path: String?, plugins: [ReaderPlugin],
                preferences: ReaderPreferences? = nil, preferencesURL: URL? = nil,
                pluginChoices: AnyPublisher<PluginChoices, Never>? = nil,
                fileFeatures: ReaderFileFeatures? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                libraryFeatures: ReaderLibraryFeatures? = nil, additionalFeatures: [FeatureNode] = []) {
        self.runtime = runtime
        mount = runtime.mount(at: path)
        self.plugins = plugins
        let kinds = KindCatalog(extensions: plugins.map(\.shared))
        self.kinds = kinds
        files = fileFeatures ?? ReaderFileFeatures()
        library = libraryFeatures ?? ReaderLibraryFeatures()
        media = mediaFeatures ?? ReaderMediaFeatures()
        self.preferences = preferences ?? ReaderPreferences(url: preferencesURL)
        let transfers = RemoteTransferState()
        let progress: @Sendable (String, String?) -> Void = { id, value in
            Task { @MainActor in transfers.messages[id] = value }
        }
        let link = ReaderRemoteLink(progress: progress)
        self.link = link; self.transfers = transfers
        self.additionalFeatures = additionalFeatures
        remoteAccess = runtime.port(ReaderServices.RemoteAccess.self)
        playback = PlaybackController()
        documentOwner = DocumentRendererOwner(client: link)
        files.attach(runtime); library.attach(runtime); media.attach(runtime, remoteRealm: mount.realm("remote"))
        remoteLibrary.attach(runtime)
        link.runtime = runtime
        library.kinds = kinds
        // A late request must never reopen a composition that has shut down; only an explicit start does.
        link.ensureStarted = { [weak self] in
            guard let self, !closing else { throw CancellationError() }
            try await start()
        }
        link.didWithdraw = { [weak self] message in
            guard let self else { return }
            documentOwner.suspendRemote(message); playback.withdrawRemote()
            transfers.messages.removeAll()
            remoteDidWithdraw?(message)
        }
        // Views observe this object; it republishes when features, preferences or the link change.
        for change in [runtime.objectWillChange, self.preferences.objectWillChange, link.objectWillChange,
                       transfers.objectWillChange, files.objectWillChange] {
            change.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &observations)
        }
        // A plugin switched in the app's Plugins window changes the reader's subtree at once, while it runs. The
        // publisher gives the current choices as it is subscribed to, before the reader starts.
        pluginChoices?.removeDuplicates().sink { [weak self] choices in
            guard let self else { return }
            self.pluginChoices = choices
            guard started, !closing else { return }
            do { try reconfigure() } catch { errorHandler?(error) }
        }.store(in: &observations)
        // A change to the preference document, from Settings or from the reader itself, applies at once while it runs.
        // The store publishes before it changes, so the tree is built from the document it publishes.
        self.preferences.store.$value.dropFirst().removeDuplicates().sink { [weak self] document in
            guard let self, started, !closing, !changingDirectly else { return }
            do { try reconfigure(document) } catch { errorHandler?(error) }
        }.store(in: &observations)
        // A feature that failed or is stuck is told to the user once, with its reason. The app reports its own.
        failureReports = mount.reportFailures { [weak self] id, reason in
            guard let self, !closing else { return }
            errorHandler?(CompositionError("\(id): \(reason)"))
        }
        // So are the app's own nodes below the reader's place, such as `reader/host`, as at build 44: the reader told
        // every failure under its place, and the app told the rest.
        if let path = mount.path {
            hostFailureReports = runtime.reportFailures(ofMount: nil) { [weak self] id, reason in
                guard let self, !closing, id.hasPrefix(path + "/") else { return }
                errorHandler?(CompositionError("\(id): \(reason)"))
            }
        }
        // The comments controller follows its feature as the plugin is switched or reloaded.
        runtime.$statuses.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.commentsController?.featureChanged() }.store(in: &observations)
    }

    /// What the plugins placed for files on this Mac or, with `remote`, for a host's declare: known from the moment
    /// the tree places them, before anything loads. The reader asks this, never a plugin by name.
    public func declarations(remote: Bool = false) -> PlaceDeclarations {
        guard started else { return tree(preferences.store.value).declarations(in: remote ? "remote" : nil) }
        return runtime.declarations(in: remote ? remoteRealm : nil)
    }

    /// The kinds of files on this Mac, as its plugins declare them.
    public func placeKinds(remote: Bool = false) -> PlaceKinds { PlaceKinds(kinds, declarations(remote: remote)) }

    /// The kind additions on for files on this Mac, by id: each built-in one, and each one a plugin placed here
    /// declares.
    public func activeAdditions() -> Set<String> { Self.additionsOn(placeKinds()) }

    private static func additionsOn(_ place: PlaceKinds) -> Set<String> {
        Set(place.catalog.additions.map(\.id).filter(place.additionIsOn))
    }

    /// Publishes the kind additions on, now and whenever a tree changes what is declared, without repeats. It reads
    /// the placements it is sent: a published value is sent before it is stored.
    public var activeAdditionChanges: AnyPublisher<Set<String>, Never> {
        // Before the runtime plans its first tree it has no placements; the tree the reader would set answers then.
        runtime.$placements.map { [weak self, kinds] placements in
            guard !placements.isEmpty else { return self?.activeAdditions() ?? [] }
            return Self.additionsOn(PlaceKinds(kinds, placements.declarations(in: nil)))
        }.removeDuplicates().eraseToAnyPublisher()
    }

    // MARK: Tree

    /// What the reader's tree builds its features from. The running reader passes its own; reading where the tree
    /// places each plugin before any opening exists passes none, and the same tree function then places the same plugin
    /// nodes with nothing else, so the places listed before the reader runs cannot differ from the running reader's.
    struct TreeParts {
        let document: ReaderPreferenceDocument
        let library: ReaderLibraryFeatures
        let files: ReaderFileFeatures
        let operations: ReaderMediaOperations
        let registries: ReaderPreviewRegistries
        let player: PlaybackController
        let owner: DocumentRendererOwner
        let storage: @Sendable (URL) -> any CommentStorage
        let link: ReaderRemoteLink
        let sessionFixture: FeatureNode?
        let additionalFeatures: [FeatureNode]
    }

    /// Thumbnails, metadata, the enabled preview formats and the plugins' nodes, More Image Formats, Notebook Preview,
    /// Table Preview, Prompt Search, then each plugin of the plugins input that runs features there: the same nodes at
    /// the root (this Mac) and inside the remote realm (RelayBar). Without parts, only the plugins' nodes.
    @MainActor @FeatureTreeBuilder
    static func mediaNodes(_ plugins: PluginChoices, readerPlugins: [ReaderPlugin], kinds: KindCatalog,
                           parts: TreeParts?, at place: ReaderPlace) -> [FeatureNode] {
        if let parts {
            let operations = parts.operations, registries = parts.registries
            FeatureNode("thumbnails") { ThumbnailsFeature(operations: operations) }
            FeatureNode("metadata") { MetadataFeature(operations: operations) }
            FeatureNode("previews") { PreviewHostFeature(registries: registries) }
            FeatureNode("search") { LibrarySearchFeature() }
            previewNodes(parts.document, kinds: kinds)
        }
        FeatureNode.plugin(ReaderPlugins.moreImages, enabled: plugins.isEnabled(ReaderPlugins.moreImages),
                           declares: readerPlugins.declarations(of: ReaderPlugins.moreImages)) {
            FeatureNode("preview.more-images") { [kinds] in MoreImageFormatsFeature(kinds: kinds) }
        }
        // Notebooks and tables, each rendered while its plugin is on (Notebook Preview, Table Preview). The file keeps
        // the kind it had before Task 116, a notebook another file and a table text, and is read with that kind's
        // limit; it renders only if its bytes are within `StructuredPreview.limit` and the page accepts them, else it
        // reads as text, as before. With that kind off in Settings the file has no preview, as before.
        for format in [(plugin: ReaderPlugins.notebook, feature: "preview.notebook", extensions: PreviewFileTypes.notebook),
                       (plugin: ReaderPlugins.table, feature: "preview.table", extensions: PreviewFileTypes.table)] {
            let id = format.plugin.id, extensions = format.extensions
            FeatureNode.plugin(format.plugin, enabled: plugins.isEnabled(format.plugin),
                               declares: extensions.sorted().map { .declare(ReaderDeclarations.Rendered.self, $0) }) {
                FeatureNode(format.feature) { StructuredPreviewPlugin(id: id, extensions: extensions) }
            }
        }
        FeatureNode.plugin(ReaderPlugins.promptSearch, enabled: plugins.isEnabled(ReaderPlugins.promptSearch)) {
            FeatureNode("prompt-search") { [kinds] in PromptSearchFeature(kinds: kinds) }
        }
        readerPlugins.placedFeatures(at: place, enabled: plugins.isEnabled)
    }

    /// The preview formats Settings > Previews has on.
    @MainActor
    private static func previewNodes(_ document: ReaderPreferenceDocument, kinds: KindCatalog) -> [FeatureNode] {
        var nodes: [FeatureNode] = []
        for base in Self.descriptors where document.preview(base.id).enabled {
            let current = document.descriptor(base)
            if base.id == "image" {
                nodes.append(FeatureNode("preview.image") { ImagePreviewFormat(descriptor: current, kinds: kinds) })
            } else if base.id == "video" {
                nodes.append(FeatureNode("preview.\(base.id)") { MediaPreviewFormat(descriptor: current) })
            } else if base.id == "pdf" {
                nodes.append(FeatureNode("preview.pdf") { PDFPreviewFormat(descriptor: current) })
            } else {
                nodes.append(FeatureNode("preview.\(base.id)") { DocumentPreviewFormat(descriptor: current) })
            }
            if base.id == "video" { nodes.append(FeatureNode("playback.video") { VideoPlaybackFormat(descriptor: current) }) }
        }
        return nodes
    }

    /// The reader's places for each plugin as they will be when it is mounted under the node at `path`: what an app's
    /// Plugins screen lists for the reader while no reader runs, read from the reader's own tree function.
    @MainActor
    public static func declaredPlacements(_ plugins: PluginChoices, readerPlugins: [ReaderPlugin],
                                          at path: String?) -> [PluginPlacement] {
        tree(plugins, readerPlugins: readerPlugins, kinds: readerPlugins.catalog, parts: nil).pluginPlacements.map { placement in
            PluginPlacement(plugin: placement.plugin, realm: placement.realm.map { realm in path.map { "\($0)/\(realm)" } ?? realm },
                            isEnabled: placement.isEnabled, isActive: placement.isActive,
                            declarations: placement.declarations)
        }
    }

    /// The whole tree, decided in one place from the plugin choices and, for the running reader, its parts: the
    /// preference document, whether the catalog is open, and what each feature is built from.
    @MainActor @FeatureTreeBuilder
    static func tree(_ plugins: PluginChoices, readerPlugins: [ReaderPlugin], kinds: KindCatalog,
                     parts: TreeParts?) -> [FeatureNode] {
        if let parts {
            let files = parts.files, library = parts.library, player = parts.player, owner = parts.owner
            FeatureNode("access") { LocalAccessFeature(operations: library.accessOperations) }
            if let data = library.data {
                FeatureNode("library.catalog") { CatalogFeature(data: data) }
                FeatureNode("library.favorites") { FavoritesFeature(data: data) }
                FeatureNode("library.scanning") { ScanningFeature(data: data) }
            }
            FeatureNode("files.trash") { TrashFeature(operations: files.operations, history: files.history) }
            FeatureNode("files.archive") { [kinds] in ArchiveFeature(operations: files.operations, kinds: kinds) }
            FeatureNode("files.export") { ExportFeature(operations: files.operations) }
            FeatureNode("playback") { PlaybackFeature(controller: player) }
            FeatureNode("documents") { DocumentsFeature(owner: owner) }
            FeatureNode("search.documents") { DocumentTextFeature() }
            // A PDF's text is searched on this Mac only while PDF is on, as before it had a viewer.
            if parts.document.preview("pdf").enabled {
                FeatureNode("search.pdf") { PDFTextFeature() }
            }
        }
        FeatureNode.plugin(ReaderPlugins.comments, enabled: plugins.isEnabled(ReaderPlugins.comments),
                           declares: [.declare(ReaderDeclarations.Comments.self, true)]) {
            if let storage = parts?.storage {
                FeatureNode("comments") { CommentsFeature(makeStorage: storage) }
            }
        }
        mediaNodes(plugins, readerPlugins: readerPlugins, kinds: kinds, parts: parts, at: .localRoot)

        if let parts {
            let link = parts.link
            if let sessionFixture = parts.sessionFixture {
                sessionFixture
            } else if parts.document.display.showsRemoteFolders {
                FeatureNode("relay.link") { [kinds] in RemoteSessionFeature(link: link, kinds: kinds) }
            }
        }
        FeatureNode.realm("remote", isolating: ReaderServices.isolatedInRemoteRealm) {
            if parts != nil {
                FeatureNode("source") { RemoteSourceFeature() }
            }
            mediaNodes(plugins, readerPlugins: readerPlugins, kinds: kinds, parts: parts, at: .remoteRealm)
            if let operations = parts?.operations {
                FeatureNode("metadata-helper") { HelperMetadataFeature(operations: operations) }
                FeatureNode("originals") { OriginalsFeature() }
                FeatureNode("library") { RemoteLibraryFeature() }
            }
            FeatureNode.plugin(ReaderPlugins.comments, enabled: plugins.isEnabled(ReaderPlugins.comments),
                               declares: [.declare(ReaderDeclarations.Comments.self, true)]) {
                FeatureNode("comments") { RemoteCommentsFeature() }
            }
            if parts != nil {
                FeatureNode("delete") { RemoteDeleteFeature() }
                FeatureNode("archive") { RemoteArchiveFeature() }
                FeatureNode("transfers") { RemoteTransfersFeature() }
            }
        }
        parts?.additionalFeatures ?? []
    }

    /// The running reader's tree from the preference document.
    private func tree(_ document: ReaderPreferenceDocument) -> [FeatureNode] {
        Self.tree(pluginChoices, readerPlugins: plugins, kinds: kinds, parts: TreeParts(
            document: document, library: library, files: files, operations: media.operations, registries: registries,
            player: playback, owner: documentOwner, storage: commentStorage, link: link, sessionFixture: sessionFixture,
            additionalFeatures: additionalFeatures))
    }

    /// Whether the reader asks for a session with RelayBar's remote files: from `start()` until `stop()`, while remote
    /// folders are shown. The app offers its contracts while this is true, and sets its tree again each time it changes
    /// (`remoteSessionWants`).
    public private(set) var wantsRemoteSession = false {
        didSet { if wantsRemoteSession != oldValue { sessionWants.send(wantsRemoteSession) } }
    }
    private let sessionWants = PassthroughSubject<Bool, Never>()

    /// Publishes `wantsRemoteSession` after each change, once the new value is in place.
    public var remoteSessionWants: AnyPublisher<Bool, Never> { sessionWants.eraseToAnyPublisher() }

    /// Sets the reader's subtree from the current state. Cheap when nothing changed; never after `stop()` begins. The
    /// app's contracts come before the session that needs them and go after it.
    private func reconfigure(_ document: ReaderPreferenceDocument? = nil) throws {
        guard !closing else { throw CancellationError() }
        let document = document ?? preferences.store.value
        let wants = sessionFixture == nil && document.display.showsRemoteFolders
        link.setHidden(sessionFixture == nil && !document.display.showsRemoteFolders)
        if wants { wantsRemoteSession = true }
        try mount.set(tree(document).excluding(excluded))
        if !wants { wantsRemoteSession = false }
    }

    private func apply() async throws {
        try reconfigure()
        await runtime.settled()
    }

    /// The preview format that serves the file: its kind. A notebook is another file and a table is text, whether or
    /// not its plugin renders it.
    public func kind(for photo: PhotoItem) -> String {
        // A kind with a Settings > Previews row that is off reads as the kind it falls back to, if it has one: with
        // PDF off a PDF is another file, as it was before it had a viewer. The file is already as the store shows it.
        let rows = Set(Self.descriptors.map(\.id)), enabled = enabledKinds
        return kinds.resolve(photo.facts, additionIsOn: { _ in true },
                             viewerIsOn: { !rows.contains($0.rawValue) || enabled.contains($0.rawValue) }).id.rawValue
    }

    /// True when a PDF is shown in the PDF viewer: PDF is on in Settings. Off, it is another file, as before Task 118.
    public func showsPDF(_ photo: PhotoItem) -> Bool { photo.format == .pdf && kind(for: photo) == "pdf" }

    /// Whether a plugin placed where the file is would render it, on or off: a notebook or a table. Nil for any other
    /// file; otherwise whether one that is on renders it there.
    func rendering(_ photo: PhotoItem) -> Bool? {
        let ext = (photo.name as NSString).pathExtension.lowercased()
        let place = declarations(remote: photo.remote != nil)
        guard place.placed(ReaderDeclarations.Rendered.self).contains(ext) else { return nil }
        return place.contains(ReaderDeclarations.Rendered.self, ext)
    }

    /// True when the reader tries the file rendered: a plugin placed where the file is declares it renders the file's
    /// extension and its kind is on in Settings. Whether it renders is known once its bytes are read
    /// (`DisplayedDocument.rendersStructured`).
    public func mayRenderStructured(_ photo: PhotoItem) -> Bool {
        rendering(photo) == true && enabledKinds.contains(kind(for: photo))
    }

    // MARK: Lifecycle

    public func start() async throws {
        if closing {
            guard shutdownComplete else { throw CancellationError() }
            closing = false; shutdownComplete = false; shutdownTask = nil; link.readerStopping = false
        }
        guard !started else { return }
        try preferences.load()
        try await apply()
        started = true
        preferences.composition = self
    }

    func bindLibrary(_ model: ModelContext) async throws {
        guard !closing else { throw CancellationError() }
        try library.bind(model)
        try await start()
        try await apply()
    }

    func updatePreferences(_ change: @escaping @MainActor (inout ReaderPreferenceValues) -> Void) async throws {
        guard !closing else { throw CancellationError() }
        try await start()
        let shown = preferences.store.value.display.showsRemoteFolders
        try changeDirectly { try preferences.store.update { change(&$0.display) } }
        try reconfigure()
        if preferences.store.value.display.showsRemoteFolders != shown { await runtime.settled() }
    }

    func connectLibrary() async throws -> ReaderRemoteLibraryFeature {
        guard !closing else { throw CancellationError() }
        try await start()
        if !remoteLibrary.isAvailable { try await link.connect() }
        guard let feature = remoteLibrary.feature, feature.isActive else { throw CompositionError("Remote library is unavailable.") }
        return feature
    }

    /// Leaves the named features (full ids, such as `remote/thumbnails`) out of the tree.
    func setExcluded(_ ids: Set<String>) async throws {
        guard !closing else { throw CancellationError() }
        try await start()
        excluded = ids
        try await apply()
    }

    /// Adds or removes one feature from the excluded set.
    func exclude(_ id: String, _ isExcluded: Bool = true) async throws {
        var ids = excluded
        if isExcluded { ids.insert(id) } else { ids.remove(id) }
        try await setExcluded(ids)
    }

    /// The feature's status while it is running, otherwise nil. `id` is relative to the reader's subtree.
    func active(_ id: String) -> FeatureStatus? { runtime.status(mount.id(id)).flatMap { $0.isActive ? $0 : nil } }

    func setAdditionalFeatures(_ features: [FeatureNode]) async throws {
        guard !closing else { throw CancellationError() }
        try await start()
        additionalFeatures = features
        try await apply()
    }

    // MARK: Settings

    /// Writes the document, which the reader observes, and waits for the features to follow.
    private func updatePreview(_ change: () throws -> Void) async throws {
        guard !closing else { throw CancellationError() }
        try await start()
        try changeDirectly(change)
        try await apply()
    }

    private func changeDirectly(_ change: () throws -> Void) throws {
        changingDirectly = true
        defer { changingDirectly = false }
        try change()
    }

    public func setEnabled(_ kind: String, _ enabled: Bool) async throws {
        try await updatePreview { try preferences.setEnabledStored(kind, enabled) }
    }

    public func maximumBytes(_ kind: String) -> Int64? { preferences.maximumBytes(kind) }

    public func setMaximumBytes(_ kind: String, _ bytes: Int64) async throws {
        try await updatePreview { try preferences.setMaximumBytesStored(kind, bytes) }
    }

    /// True while a plugin placed on this Mac declares comments, loaded or not, as build 44 showed the commands
    /// whenever the plugin was on: Add Comment is then offered, and enabled once a comment can be added. Before the
    /// reader has set its tree, as the tree it would set declares.
    public var offersComments: Bool { declarations().declares(ReaderDeclarations.Comments.self) }

    private func identity(_ photo: PhotoItem, feature: String, kind: String) -> String {
        let id = mount.id((photo.remote == nil ? "" : "remote/") + feature)
        let generation = runtime.status(id).flatMap { $0.isActive ? "\($0.generation)" : nil } ?? "unavailable"
        return "\(enabledKinds.contains(kind)):\(maximumBytes(kind) ?? 0):\(photo.remote == nil || remoteAvailable):\(generation)"
    }

    /// Changes whenever the feature serving this file's preview is replaced, so the view reloads.
    /// A notebook or a table also changes when its plugin is switched, so it goes between rendered and text; switching
    /// a plugin leaves any other file as it is.
    public func settingsID(for photo: PhotoItem) -> String {
        let kind = self.kind(for: photo)
        let rendering = self.rendering(photo).map { ":\($0)" } ?? ""
        return identity(photo, feature: "preview.\(kind)", kind: kind) + rendering
    }

    public func playbackSettingsID(for photo: PhotoItem) -> String {
        identity(photo, feature: "playback.video", kind: "video")
    }

    // MARK: Opening previews

    public func image(_ photo: PhotoItem, pixels: Int, priority: Int = 0, cacheImage: Bool = true) async throws -> PreviewSession<ReaderPreviewContent> {
        guard !closing else { throw CancellationError() }
        try await start()
        if photo.remote != nil, !remoteAvailable { throw CompositionError(link.message) }
        let previews = photo.remote == nil ? registry : remoteRegistry
        // A PDF's tile is its first page, read by the PDF format.
        return try await previews.open(filename: photo.name, bytes: photo.fileSize,
            request: ReaderPreviewRequest(photo: photo, pixels: pixels, priority: priority, cacheImage: cacheImage,
                                          firstPage: Self.tileIsFirstPage(photo)))
    }

    /// A tile asks the PDF format for the file's first page rather than for the file.
    static func tileIsFirstPage(_ photo: PhotoItem) -> Bool { photo.format == .pdf }

    /// Opens a PDF for the PDF viewer.
    public func pdf(_ photo: PhotoItem) async throws -> PreviewSession<ReaderPreviewContent> {
        guard !closing else { throw CancellationError() }
        try await start()
        if photo.remote != nil, !remoteAvailable { try await link.connect() }
        return try await (photo.remote == nil ? registry : remoteRegistry).open(kind: "pdf", bytes: photo.fileSize,
            request: ReaderPreviewRequest(photo: photo))
    }

    public func showDocument(_ photo: PhotoItem, path: String, location: DocumentLocation) {
        guard !closing else { return }
        stopDocument()
        let token = documentGeneration, previous = documentRetirement
        searchReadPriority.setOpening(true)
        documentTask = Task { [self] in
            defer { if documentGeneration == token { searchReadPriority.setOpening(false) } }
            await previous?.value
            do {
                guard documentGeneration == token else { return }
                try await start(); try Task.checkCancellation()
                if photo.remote != nil, !remoteAvailable { try await link.connect() }
                let session = try await (photo.remote == nil ? registry : remoteRegistry).open(kind: kind(for: photo), bytes: photo.fileSize,
                    request: ReaderPreviewRequest(photo: photo, location: location, path: path, structured: mayRenderStructured(photo)))
                guard documentGeneration == token, !Task.isCancelled, !session.isClosed else { await session.close(); return }
                documentSession = session
                session.onClose = { [weak self, weak session] in
                    guard let self, let session, documentSession === session else { return }
                    documentSession = nil
                    if photo.remote != nil, !remoteAvailable { session.content.document?.suspendRemote(link.message) }
                    else { session.content.document?.clearPreview() }
                }
            } catch is CancellationError {} catch {
                if documentGeneration == token {
                    if photo.remote != nil, !remoteAvailable {
                        documentOwner.renderer.connectionUnavailable(error.localizedDescription, location: location, path: path)
                    } else { documentOwner.renderer.showFailure(error.localizedDescription) }
                    errorHandler?(error)
                }
            }
        }
    }

    public func preparePlayback(_ photo: PhotoItem, downloadOriginal: Bool = true) {
        guard !closing else { return }
        clearPlayback()
        guard photo.isVideo else { return }
        let token = playbackGeneration, previous = playbackRetirement
        playbackTask = Task {
            await previous?.value
            do {
                guard playbackGeneration == token else { return }
                try await start(); try Task.checkCancellation()
                if photo.remote != nil, !remoteAvailable { try await link.connect() }
                let session = try await (photo.remote == nil ? playbackRegistry : remotePlaybackRegistry).open(kind: "video", bytes: photo.fileSize,
                    request: ReaderPreviewRequest(photo: photo, downloadOriginal: downloadOriginal))
                guard playbackGeneration == token, !Task.isCancelled, !session.isClosed else { await session.close(); return }
                playbackSession = session
            } catch is CancellationError {} catch { if playbackGeneration == token { errorHandler?(error) } }
        }
    }

    public func clearPlayback() {
        let task = playbackTask, previous = playbackRetirement
        playbackGeneration = UUID(); task?.cancel(); playbackTask = nil
        let old = playbackSession; playbackSession = nil; old?.invalidate(); playback.clear()
        playbackRetirement = Task {
            await previous?.value; await task?.value; await old?.close(); await playback.finishStopping()
        }
    }

    public func stopDocument() {
        searchReadPriority.setOpening(false)
        let task = documentTask, previous = documentRetirement
        documentGeneration = UUID(); task?.cancel(); documentTask = nil
        let old = documentSession; documentSession = nil; old?.invalidate(); documentOwner.stop()
        documentRetirement = Task {
            await previous?.value; await task?.value; await old?.close(); await documentOwner.finishStopping()
        }
    }

    public func retireSelection() async {
        stopDocument(); clearPlayback()
        await documentRetirement?.value; await playbackRetirement?.value
    }

    /// Takes the reader's subtree out of the app's tree and waits for it to unload. Never waits past the deadline;
    /// whatever did not finish is logged.
    public func stop() async {
        if let shutdownTask { await shutdownTask.value; return }
        closing = true
        link.readerStopping = true
        // From here a change in Settings is only stored; the next opening reads it.
        if preferences.composition === self { preferences.composition = nil }
        stopDocument(); clearPlayback()
        let document = documentRetirement, playback = playbackRetirement
        let task = Task {
            // The reader's subtree goes first, then RelayBar's session, which the runtime closes once nothing uses it.
            let unfinished = await mount.unmount(within: .seconds(20))
            wantsRemoteSession = false
            _ = await runtime.settled(within: .seconds(20))
            for status in unfinished { NSLog("Reader: %@ did not finish unloading: %@", status.id, "\(status.phase)") }
            await document?.value; await playback?.value
            started = false
            shutdownComplete = true
        }
        shutdownTask = task
        await task.value
    }
}
