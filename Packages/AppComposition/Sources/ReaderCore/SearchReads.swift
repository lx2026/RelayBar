import Composition
import Foundation

extension ReaderKeys {
    /// The place's way to run a search text source's reads, offered by each place a search reads in: RelayBar's folder
    /// on this Mac and its remote realm, and each host's realm on iPhone and iPad. A source a plugin gives, written once
    /// for both apps, needs it to know where its files are and to own its reads.
    public enum SearchReads: ServiceKey { public typealias Value = any SearchReadPlace }
}

/// One place's files as a search text source reads them.
public protocol SearchReadPlace: Sendable {
    /// The catalog of the plugins the app mounts: which files are images, videos and documents.
    var kinds: KindCatalog { get }
    /// Whether the place's files are on a host.
    var isOnHost: Bool { get }
    /// Reads owned by the feature whose context this is: each runs off the main actor, is cancelled when that feature
    /// is withdrawn and is joined before it finishes unloading, so a withdrawn feature or a cancelled caller gets an
    /// error, never text.
    @MainActor func reads(for context: FeatureContext) throws -> SearchReads
}

/// A feature's owned reads in one place.
public struct SearchReads: Sendable {
    /// Runs one file's read.
    public let run: @Sendable (@escaping @Sendable () async throws -> SearchTextResult?) async throws -> SearchTextResult?
    /// Runs a short run of files' reads in one owned worker, where the place reads several files at once; nil where
    /// each file is read on its own (a host).
    public let batch: (@Sendable ([SearchFile], @escaping @Sendable (SearchFile) async throws -> SearchTextResult?)
        async throws -> [SearchTextResult?])?

    public init(run: @escaping @Sendable (@escaping @Sendable () async throws -> SearchTextResult?) async throws -> SearchTextResult?,
                batch: (@Sendable ([SearchFile], @escaping @Sendable (SearchFile) async throws -> SearchTextResult?)
                    async throws -> [SearchTextResult?])? = nil) {
        self.run = run; self.batch = batch
    }
}
