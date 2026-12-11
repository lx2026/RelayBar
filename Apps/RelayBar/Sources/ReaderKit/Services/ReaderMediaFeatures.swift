import AppKit
import RemoteHostContracts
import Combine
import Composition
import ReaderCore

/// What a media reader may ask of the session. Every call, including a cache read, is rejected once
/// the owning feature has been withdrawn, before and after it runs.
@MainActor
final class MediaRemoteAccess: RemoteFileReading, RemotePreviewServing {
    private weak var context: FeatureContext?
    private let session: ReaderRelaySession
    init(_ context: FeatureContext, session: ReaderRelaySession) { self.context = context; self.session = session }
    // Inline, not an owned run: every caller already runs inside its feature's owned work.
    private func use<Value>(_ body: (ReaderRelaySession) async throws -> Value) async throws -> Value {
        guard let context else { throw CancellationError() }
        try context.checkActive()
        let value = try await body(session)
        try context.checkActive()
        return value
    }
    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        try await use { try await $0.files.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority) }
    }
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
        try await use { try await $0.files.documentStats(source: source, root: root, paths: paths) }
    }
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? {
        try? await use { await $0.files.cachedMedia(photo) }
    }
    func companionText(_ photo: PhotoItem) async -> [HostCompanionText] {
        (try? await use { await $0.files.companionText(photo) }) ?? []
    }
    func companionBytes(_ photo: PhotoItem, companion: HostEntry, limit: Int) async throws -> Data {
        try await use { try await $0.files.companionBytes(photo, companion: companion, limit: limit) }
    }
    func pin(_ photo: PhotoItem?) async {
        try? await use { await $0.files.pin(photo) }
    }
    func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> HostPreview {
        try await use { try await $0.previews.preview(photo, pixels: pixels, priority: priority) }
    }
}

struct ReaderMediaOperations: Sendable {
    var image: @Sendable (PhotoItem, Int, Int, Bool, ImageRepository) async -> CGImage? = {
        await $4.image(for: $0, maxPixelSize: $1, priority: $2, cacheImage: $3)
    }
    var metadata: @Sendable (PhotoItem, (any RemoteFileReading)?, (any RemotePreviewServing)?, VideoMetadataReader) async -> ImageMetadata = {
        await ImageMetadataReader.read(photo: $0, remoteClient: $1, remotePreview: $2, videoMetadata: $3)
    }
}

@MainActor
final class ReaderThumbnailsFeature {
    private weak var context: FeatureContext?
    private let work: ReaderFeatureWork
    private let repository: ImageRepository
    private let operations: ReaderMediaOperations
    private let remote: Bool
    var isActive: Bool { context?.isActive == true }
    init(_ context: FeatureContext, source: ReaderMediaSource, operations: ReaderMediaOperations) {
        self.context = context; remote = source.isRemote; self.operations = operations
        work = ReaderFeatureWork(context, access: source.access)
        repository = ImageRepository(remoteClient: source.session.map { MediaRemoteAccess(context, session: $0) })
    }
    private func authorize() throws {
        guard let context else { throw CancellationError() }
        try context.checkActive()
    }
    func image(_ photo: PhotoItem, pixels: Int, priority: Int = 0, cacheImage: Bool = true) async throws -> CGImage? {
        try authorize()
        guard (photo.remote != nil) == remote else { throw CompositionError("Thumbnail location changed.") }
        let operation = operations.image, repository = repository
        let value = try await work.run(roots: remote ? [] : [photo.url], rootID: photo.rootID) { await operation(photo, pixels, priority, cacheImage, repository) }
        try Task.checkCancellation(); try authorize()
        return value
    }
    func invalidate() async { await repository.invalidate() }
    func cancel() { work.cancel() }
}

@MainActor
final class ReaderMetadataFeature {
    private weak var context: FeatureContext?
    private let work: ReaderFeatureWork
    private let reader: VideoMetadataReader
    private let client: (any RemoteFileReading)?
    private let previewClient: (any RemotePreviewServing)?
    private let operations: ReaderMediaOperations
    private let remote: Bool
    /// RelayBar's helper reads images only; videos go to the plain reader.
    let readsImagesOnly: Bool
    var isActive: Bool { context?.isActive == true }
    /// Identifies this instance to the UI, which reloads when a replacement appears.
    var generation: UInt64? { isActive ? context?.generation : nil }
    init(_ context: FeatureContext, source: ReaderMediaSource, helper: Bool = false, operations: ReaderMediaOperations) {
        self.context = context; remote = source.isRemote; self.operations = operations; readsImagesOnly = helper
        work = ReaderFeatureWork(context, access: source.access)
        let client = source.session.map { MediaRemoteAccess(context, session: $0) }
        previewClient = helper ? client : nil
        self.client = client; reader = VideoMetadataReader(remoteClient: client)
    }
    private func authorize() throws {
        guard let context else { throw CancellationError() }
        try context.checkActive()
    }
    private func roots(_ photo: PhotoItem) throws -> [URL] {
        try authorize()
        guard (photo.remote != nil) == remote else { throw CompositionError("Metadata location changed.") }
        return remote ? [] : photo.fileMembers.map(\.url)
    }
    func read(_ photo: PhotoItem) async throws -> ImageMetadata {
        let roots = try roots(photo), operation = operations.metadata, reader = reader, client = client, preview = previewClient
        let value = try await work.run(roots: roots, rootID: photo.rootID) { await operation(photo, client, preview, reader) }
        try Task.checkCancellation(); try authorize()
        return value
    }
    func videoInfo(_ photo: PhotoItem) async throws -> VideoInfo {
        let roots = try roots(photo), reader = reader
        let value = try await work.run(roots: roots, rootID: photo.rootID) { await reader.info(for: photo) }
        try Task.checkCancellation(); try authorize()
        return value
    }
    func invalidate() async { await reader.invalidate() }
    func cancel() { work.cancel() }
}

@MainActor
final class ReaderPlaybackFeature {
    private weak var context: FeatureContext?
    private let access: ReaderLocalAccessFeature
    /// This Mac's plain metadata reader, read as a video is prepared; nil while its feature is not running.
    private let metadata: @MainActor () -> ReaderMetadataFeature?
    let controller: PlaybackController
    init(_ context: FeatureContext, controller: PlaybackController, access: ReaderLocalAccessFeature,
         metadata: @escaping @MainActor () -> ReaderMetadataFeature?) {
        self.context = context; self.controller = controller; self.access = access; self.metadata = metadata
    }
    func prepare(_ photo: PhotoItem, downloadOriginal: Bool,
                 resolve: @escaping @MainActor (PhotoItem) async throws -> PhotoItem) throws {
        guard let context else { throw CancellationError() }
        try context.checkActive()
        guard let metadata = metadata() else { throw CompositionError("Media information is unavailable.") }
        let lease = photo.remote == nil ? try access.acquire([photo.url], rootID: photo.rootID) : nil
        controller.prepare(photo, downloadOriginal: downloadOriginal, release: { lease?.release() }) { [weak context] photo in
            guard let context else { throw CancellationError() }
            try context.checkActive()
            let local = try await resolve(photo)
            try context.checkActive()
            let info = try await metadata.videoInfo(local)
            try context.checkActive()
            return (local, info)
        }
    }
    func stop() { controller.clear() }
    func finishStopping() async { await controller.finishStopping() }
}

@MainActor
final class ReaderOriginalsFeature {
    private weak var context: FeatureContext?
    private let session: any RemoteFileReading
    var isActive: Bool { context?.isActive == true }
    init(_ context: FeatureContext, session: any RemoteFileReading) {
        self.context = context; self.session = session
    }
    func resolve(_ photo: PhotoItem) async throws -> PhotoItem {
        guard let context else { throw CancellationError() }
        let session = session
        return try await context.perform { try await session.resolve(photo, allowVideo: true) }
    }
    func pin(_ photo: PhotoItem?) async throws {
        guard let context else { throw CancellationError() }
        let session = session
        try await context.perform { await session.pin(photo) }
    }
}

// Thumbnails and metadata are written once against the realm's media source and mounted in both
// worlds. The player is shared: it follows the selection, local or remote.

struct ThumbnailsFeature: Feature {
    @Constant var operations: ReaderMediaOperations
    @Need(ReaderServices.MediaSource.self) var source
    @Offer(ReaderServices.Thumbnails.self) var thumbnails

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderThumbnailsFeature(context, source: source, operations: operations)
        try context.effect("thumbnails", cancel: { feature.cancel() }) { await feature.invalidate() }
        thumbnails.set(feature)
    }
}

struct MetadataFeature: Feature {
    @Constant var operations: ReaderMediaOperations
    @Need(ReaderServices.MediaSource.self) var source
    @Contribute(ReaderServices.MetadataSources.self) var sources

    /// The plain reader's id among a place's metadata sources; the player reads video details through it.
    static let plain = "metadata"

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderMetadataFeature(context, source: source, operations: operations)
        try context.effect("metadata", cancel: { feature.cancel() }) { await feature.invalidate() }
        try sources.add(feature, id: Self.plain, order: 1)
    }
}

/// Remote image metadata read through RelayBar's helper, given ahead of the plain reader. Optional: without it image
/// and video metadata still work.
struct HelperMetadataFeature: Feature {
    @Constant var operations: ReaderMediaOperations
    @Need(ReaderServices.MediaSource.self) var source
    @Contribute(ReaderServices.MetadataSources.self) var sources

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderMetadataFeature(context, source: source, helper: true, operations: operations)
        try context.effect("helper metadata", cancel: { feature.cancel() }) { await feature.invalidate() }
        try sources.add(feature, id: "metadata-helper", order: 0)
    }
}

struct OriginalsFeature: Feature {
    @Need(ReaderServices.RelaySession.self) var session
    @Offer(ReaderServices.Originals.self) var originals

    func run(_ context: FeatureContext) async throws {
        originals.set(ReaderOriginalsFeature(context, session: session.files))
    }
}

struct PlaybackFeature: Feature {
    @Constant var controller: PlaybackController
    @Need(ReaderServices.LocalAccess.self) var access
    @Collect(ReaderServices.MetadataSources.self) var sources
    @Offer(ReaderServices.Playback.self) var playback

    func run(_ context: FeatureContext) async throws {
        let sources = sources
        let feature = ReaderPlaybackFeature(context, controller: controller, access: access,
                                            metadata: { sources[MetadataFeature.plain] })
        // The player reads video details through the plain metadata reader: when that reader goes, the video on show
        // stops, and none is prepared until it comes back.
        let reader = sources.observe { all in
            if !all.contains(where: { $0.id == MetadataFeature.plain }) { feature.stop() }
        }
        try context.effect("metadata reader", cancel: { reader.cancel() }) {}
        try context.effect("player", cancel: { feature.stop() }) { await feature.finishStopping() }
        playback.set(feature)
    }
}

/// The shell's view of the media readers in both worlds.
@MainActor
public final class ReaderMediaFeatures {
    let operations: ReaderMediaOperations
    private var runtime: FeatureRuntime?
    var thumbnails: ReaderThumbnailsFeature? { runtime?.service(ReaderServices.Thumbnails.self) }
    var remoteThumbnails: ReaderThumbnailsFeature? { runtime?.service(ReaderServices.Thumbnails.self, realm: remoteRealm) }
    /// Each place's plain metadata reader, as its metadata feature gives it among the place's sources.
    var metadata: ReaderMetadataFeature? { runtime?.contributions(ReaderServices.MetadataSources.self)[MetadataFeature.plain] }
    var remoteMetadata: ReaderMetadataFeature? {
        runtime?.contributions(ReaderServices.MetadataSources.self, realm: remoteRealm)[MetadataFeature.plain]
    }
    var originals: ReaderOriginalsFeature? { runtime?.service(ReaderServices.Originals.self) }
    public var canResolveOriginal: Bool { originals?.isActive == true }
    public init() { operations = ReaderMediaOperations() }
    init(operations: ReaderMediaOperations) { self.operations = operations }
    private var remoteRealm = "remote"
    func attach(_ runtime: FeatureRuntime, remoteRealm: String) { self.runtime = runtime; self.remoteRealm = remoteRealm }
    /// The place's best metadata reader for `photo`: the first that is running and reads its kind.
    private func metadataFeature(for photo: PhotoItem) -> ReaderMetadataFeature? {
        guard let runtime else { return nil }
        let sources = runtime.contributions(ReaderServices.MetadataSources.self, realm: photo.remote == nil ? nil : remoteRealm)
        let readers = sources.entries.filter { photo.isImage || !$0.readsImagesOnly }
        return readers.first { $0.isActive } ?? readers.first
    }
    func metadataGeneration(for photo: PhotoItem) -> String? {
        guard let feature = metadataFeature(for: photo), let generation = feature.generation else { return nil }
        return "\(ObjectIdentifier(feature)):\(generation)"
    }
    public func readMetadata(_ photo: PhotoItem) async throws -> ImageMetadata {
        guard let feature = metadataFeature(for: photo) else { throw CompositionError("Media information is unavailable.") }
        return try await feature.read(photo)
    }
    public func videoInfo(_ photo: PhotoItem) async throws -> VideoInfo {
        guard let feature = photo.remote == nil ? metadata : remoteMetadata else { throw CompositionError("Media information is unavailable.") }
        return try await feature.videoInfo(photo)
    }
    public func resolveOriginal(_ photo: PhotoItem) async throws -> PhotoItem {
        guard let originals else { throw CompositionError("Original download is unavailable.") }
        return try await originals.resolve(photo)
    }
    public func pin(_ photo: PhotoItem?) async { try? await originals?.pin(photo) }
    public func invalidate() async {
        await thumbnails?.invalidate(); await remoteThumbnails?.invalidate()
        for realm in [nil, remoteRealm] {
            for source in runtime?.contributions(ReaderServices.MetadataSources.self, realm: realm).entries ?? [] { await source.invalidate() }
        }
    }
}
