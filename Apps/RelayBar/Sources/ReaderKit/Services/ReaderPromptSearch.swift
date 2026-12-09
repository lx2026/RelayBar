import PreviewSupport
import RemoteFileProtocol
import Composition
import Foundation
import Darwin

/// Prompt Search for one realm, written once for both worlds: the text library search reads for an image or a video
/// besides its name. On this Mac that is its companion files and a PNG's text chunks; remotely it asks the realm's
/// session for companion text. The search caches what it reads; this feature reads and never writes anything.
@MainActor
final class ReaderPromptSearchFeature: BatchedSearchTextSource {
    /// Companion characters searched per asset.
    private nonisolated static let textBudget = PreviewLimits.companionCharacters

    private weak var context: FeatureContext?
    private let work: ReaderFeatureWork
    private let client: (any RemoteFileReading)?
    private let remote: Bool
    var isActive: Bool { context?.isActive == true }

    init(_ context: FeatureContext, source: ReaderMediaSource) {
        self.context = context
        remote = source.isRemote
        work = ReaderFeatureWork(context, access: source.access)
        client = source.session.map { MediaRemoteAccess(context, session: $0) }
    }

    func cancel() {
        work.cancel()
    }

    /// Images and videos with something to read: companions, or a PNG's own text.
    nonisolated static func reads(_ photo: PhotoItem) -> Bool {
        photo.isMedia && photo.archiveID == nil && (!photo.companions.isEmpty || photo.format == .png)
    }

    /// The text is read again when the asset, or any of its companions, changes size, modification time or file
    /// identity, or a companion is added, removed or renamed.
    nonisolated let rule = SearchTextRule(source: "prompt-search", reads: { ReaderPromptSearchFeature.reads($0) },
                                          stamp: { $0.metadataContentID })

    /// The asset's companion text and a PNG's text chunks, within the companion budgets. The whole call is owned by
    /// the feature, so it is joined before the feature finishes unloading; a withdrawn feature or a cancelled caller
    /// gets an error, never text. Text from a companion that could not be read, or from a read cancelled part way, is
    /// marked incomplete so it is not cached.
    func read(_ photo: PhotoItem) async throws -> SearchTextRead? {
        guard let context else { throw CancellationError() }
        guard (photo.remote != nil) == remote else { throw CompositionError("Search location changed.") }
        let client = client
        let roots = remote ? [] : photo.fileMembers.map(\.url)
        let read = try await context.perform("prompt search") { [work] in
            try await work.run(roots: roots, rootID: photo.rootID) { await Self.text(of: photo, client: client) }
        }
        try authorize()
        return read
    }

    var supportsBatches: Bool { !remote }

    func makeBatchReader() -> SearchBatchReader {
        // The pool belongs to this search. Once its workers join, all scratch pages
        // are returned together, including when the query or feature is cancelled.
        let pool = PromptBuffers()
        return { photos in
            guard !self.remote else { throw CancellationError() }
            let buffer = pool.available.popLast() ?? PNGSearchBuffer()
            defer { pool.available.append(buffer) }
            return try await self.work.readSearchBatch(photos) {
                { photo in Self.localText(of: photo, buffer: buffer) }
            }
        }
    }

    func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextRead?] {
        try await makeBatchReader()(photos)
    }

    private func authorize() throws {
        guard let context else { throw CancellationError() }
        try context.checkActive()
    }

    /// The text of each companion that could be read. A remote read that finished after its work was cancelled may
    /// be missing text, so it is incomplete.
    private nonisolated static func text(of photo: PhotoItem, client: (any RemoteFileReading)?) async -> SearchTextRead {
        guard let client else { return localText(of: photo) }
        let companions = await client.companionText(photo).map(\.text)
        let interrupted = Task.isCancelled
        let isComplete = !interrupted && !companions.contains(where: isUnreadable)
        return SearchTextRead(text: companions.filter(isText).joined(separator: "\n"), isComplete: isComplete)
    }

    /// The text of each companion file followed by a PNG's text chunks, within the budget. A companion that could not
    /// be read makes the result incomplete.
    /// The text one file on this Mac gives, read without a batch's buffer.
    nonisolated static func localText(of photo: PhotoItem) -> SearchTextRead { localText(of: photo, buffer: nil) }

    private nonisolated static func localText(of photo: PhotoItem, buffer: PNGSearchBuffer?) -> SearchTextRead {
        var remaining = textBudget
        var parts: [String] = []
        var isComplete = true
        parts = CompanionText.read(photo.companions, remaining: &remaining) { file in
            do { return try SidecarReader.searchableText(file) } catch {
                isComplete = false
                return nil
            }
        }.map(\.text)
        if photo.format == .png, remaining > 0 {
            do {
                let chunks: [String: String]
                if let buffer, photo.fileSize > 0, photo.fileSize <= PNGSearchBuffer.capacity {
                    chunks = try buffer.chunks(in: photo.mediaFile)
                } else {
                    try SearchReadTiming.measure("validation") { try photo.mediaFile.validate() }
                    let data = try SearchReadTiming.measure("read") { try Data(contentsOf: photo.url, options: .mappedIfSafe) }
                    chunks = SearchReadTiming.measure("prompt") { PNGTextReader.read(data: data) }
                }
                parts.append(String(chunks.values.joined(separator: "\n").prefix(remaining)))
            } catch {
                isComplete = false
            }
        }
        return SearchTextRead(text: parts.joined(separator: "\n"), isComplete: isComplete)
    }

    /// False for the sentences a session gives in place of a companion's text: one that could not be read,
    /// one too large, or one that is not text.
    private nonisolated static func isText(_ companion: String) -> Bool {
        !isUnreadable(companion) && companion != RelayRemoteClient.oversizedCompanionText
            && companion != SidecarReader.binaryCompanionText
    }

    /// True for the text given in place of a companion that could not be read; reading it again may succeed.
    private nonisolated static func isUnreadable(_ companion: String) -> Bool {
        companion.hasPrefix(RelayRemoteClient.unreadableCompanionPrefix)
    }
}

@MainActor private final class PromptBuffers {
    var available: [PNGSearchBuffer] = []
}

/// Checked out to exactly one serial batch worker at a time. Only pages actually read are
/// touched. Returning the region releases its pages independently of the heap allocator.
private final class PNGSearchBuffer: @unchecked Sendable {
    static let capacity = 32 << 20
    private var region: UnsafeMutableRawPointer?
    deinit {
        if let region { munmap(region, Self.capacity) }
    }

    func chunks(in file: AssetFile) throws -> [String: String] {
        let length = Int(file.size)
        let fd = open(file.url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        try SearchReadTiming.measure("validation") {
            try file.validate()
            // The descriptor must still identify the validated directory entry.
            var opened = stat(), listed = stat()
            guard fstat(fd, &opened) == 0, lstat(file.url.path, &listed) == 0,
                  opened.st_mode & S_IFMT == S_IFREG, opened.st_size == length,
                  opened.st_dev == listed.st_dev, opened.st_ino == listed.st_ino else {
                throw AssetError("Image changed since it was scanned.")
            }
        }
        let bytes = try SearchReadTiming.measure("read") {
            if region == nil {
                let address = mmap(nil, Self.capacity, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
                guard address != MAP_FAILED else { throw POSIXError(.ENOMEM) }
                region = address
            }
            guard let region else { throw POSIXError(.ENOMEM) }
            var offset = 0
            while offset < length {
                let count = Darwin.read(fd, region + offset, length - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw AssetError("Image could not be read completely.") }
                offset += count
            }
            return Data(bytesNoCopy: region, count: length, deallocator: .none)
        }
        return SearchReadTiming.measure("prompt") { PNGTextReader.read(data: bytes) }
    }
}

/// Prompt Search, written once against the realm's media source and mounted in both worlds while its plugin is on.
struct PromptSearchFeature: Feature {
    @Need(ReaderServices.MediaSource.self) var source
    @Contribute(ReaderServices.SearchTextSources.self) var search

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderPromptSearchFeature(context, source: source)
        try context.effect("prompt search", cancel: { feature.cancel() }) {}
        try search.add(feature, id: feature.rule.source, order: 2)
    }
}
