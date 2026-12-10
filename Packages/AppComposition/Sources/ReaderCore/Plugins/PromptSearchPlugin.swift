import Composition
import Foundation
import PreviewSupport

extension PreviewPlugins {
    /// Image text for search, in both apps.
    public static let promptSearch = PluginDescriptor(
        id: "prompt-search", title: "Prompt Search",
        summary: "Lets search find images by the words in their prompts and notes.",
        symbol: "text.magnifyingglass", isOnByDefault: true, group: .pages, position: 30)
}

extension SharedPlugins {
    /// Prompt Search, one plugin in both apps: its search text source, given by its `prompt-search` node wherever the
    /// reader's search reads (each app's `ReaderSite`), and what it does, which needs that node. Mobile adds its
    /// `prompt:` places beside it in its own file.
    public static let promptSearch = Plugin(describedBy: PreviewPlugins.promptSearch, declares: [
        .declare(PluginEffect.self, "Finds images by their prompts", needs: "prompt-search"),
        .declare(ReaderDeclarations.SearchReads.self, PromptText.hostBudget, needs: "prompt-search"),
    ], nodes: [
        .at(ReaderSite.self) { _ in FeatureNode("prompt-search") { PromptSearchSourceFeature() } }
    ])
}

/// Prompt Search's source in one place, the same feature in both apps: on this Mac an image's companion files and a
/// PNG's text chunks, on a host its companions' text, each read owned by this feature.
struct PromptSearchSourceFeature: Feature {
    @Need(ReaderKeys.SearchReads.self) var place
    @Contribute(ReaderKeys.SearchTextSources.self) var search

    func run(_ context: FeatureContext) async throws {
        let source = PromptText.source(place, reads: try place.reads(for: context))
        try search.add(source, order: source.order)
    }
}

extension PromptText {
    /// Prompt Search's source in `place`, its reads run by `reads`. The text is read again when the image or any of its
    /// companions changes, or a companion is added, removed or renamed. A companion that could not be read, or a read
    /// cancelled part way, makes the text incomplete, so it is not kept.
    public static func source(_ place: any SearchReadPlace, reads: SearchReads) -> SearchTextSourceContribution {
        let kinds = place.kinds
        let own: @Sendable (@escaping @Sendable () async throws -> SearchTextResult) async throws -> SearchTextResult = { read in
            guard let text = try await reads.run({ try await read() }) else { throw CancellationError() }
            return text
        }
        if place.isOnHost { return hostSource(kinds: kinds, own: own, batch: reads.batch) }
        let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult = { file, access in
            guard !file.file.isOnHost else { throw CompositionError("Search location changed.") }
            return await localText(file, access)
        }
        return SearchTextSourceContribution(
            id: sourceID, order: sourceOrder, reads: { Self.reads($0, kinds: kinds) }, asks: asks(kinds),
            stamp: { $0.groupStamp },
            read: { file, access in try await own { try await read(file, access) } },
            batch: reads.batch.map { batch -> @Sendable (any SearchTextAccess) -> SearchTextBatch in
                { @Sendable access in { @Sendable files in try await batch(files) { file in try await read(file, access) } } }
            })
    }

    /// An image's text on this Mac: each companion's text as search reads a file, then a PNG's text chunks.
    static func localText(_ file: SearchFile, _ access: any SearchTextAccess) async -> SearchTextResult {
        await read(
            companions: file.companions, read: { try await access.text(of: $0) },
            chunks: !isPNG(file.file.name) ? nil : {
                // Lent bytes: the chunks are copied out as strings, and the bytes are dropped before this read returns.
                PNGTextReader.read(data: try await access.lentBytes(of: file.file, limit: Int(file.file.size)))
            })
    }

    /// Each of a host image's companions as search reads it, from its bytes as `bytes` gives them: within the companion
    /// budget, each turned into text by `companionText`; a companion larger than a companion may be, or not text, is
    /// left out, and nil stands for one that could not be read. The one function both apps' accesses use.
    public static func hostCompanionText(
        of file: SearchFile, bytes: (ViewerFile) async throws -> Data, isolation: isolated (any Actor)? = #isolation
    ) async -> [String?] {
        var remaining = PreviewLimits.companionCharacters
        var failed = Set<Int>()
        let read = await CompanionText.read(Array(file.companions.enumerated()), remaining: &remaining) { item -> String? in
            let (index, companion) = item
            guard companion.size <= Int64(PreviewLimits.companionBytes) else { return nil }
            do {
                return companionText(data: try await bytes(companion), name: companion.name)
            } catch {
                failed.insert(index)
                return ""
            }
        }
        return read.map { failed.contains($0.name.offset) ? nil : $0.text }
    }
}

/// Prompt Search's source on a host, written once for both apps.
extension PromptText {
    /// Prompt Search's source of search text on a host, the one both apps give: each image's or video's companions'
    /// text read from the bytes the search's access gives (`SearchTextAccess.companionBytes`), read again when the file or any of
    /// its companions changes. A host's image itself is not read, so a read costs its companions' bytes. `own` runs each
    /// read as owned work of the feature that gave the source, so it is joined before that feature finishes unloading.
    ///
    /// `batch`, where the place reads several files at once (RelayBar's host search, whose reads go to the host in
    /// one request), runs each file's read as `read` gives it; without it files are read one at a time.
    public static func hostSource(
        kinds: KindCatalog,
        own: @escaping @Sendable (@escaping @Sendable () async throws -> SearchTextResult) async throws -> SearchTextResult,
        batch: (@Sendable ([SearchFile], @escaping @Sendable (SearchFile) async throws -> SearchTextResult?) async throws
            -> [SearchTextResult?])? = nil
    ) -> SearchTextSourceContribution {
        let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult = { file, access in
            guard file.file.isOnHost else { throw CompositionError("Search location changed.") }
            return try await own { host(await hostCompanionText(of: file) { try await access.companionBytes($0, of: file) }) }
        }
        return SearchTextSourceContribution(
            id: sourceID, order: sourceOrder, reads: { reads($0, kinds: kinds) }, asks: asks(kinds),
            givesText: { givesHostText($0) },
            stamp: { $0.groupStamp }, cost: { hostCost($0) }, fetches: { hostFetches($0) },
            read: read,
            batch: batch.map { batch -> @Sendable (any SearchTextAccess) -> SearchTextBatch in
                { @Sendable access in { @Sendable files in try await batch(files) { file in try await read(file, access) } } }
            })
    }

    /// The kinds `reads` accepts: those that own companions, images and videos.
    static func asks(_ kinds: KindCatalog) -> SearchFileFilter {
        .kinds(Set(kinds.definitions.filter { $0.pairing == .media }.map(\.id)))
    }

    /// What Prompt Search may read on a host for search, per host: the companions of the 2,000 newest images that have
    /// any, 16 MiB in all. A companion is small (a prompt saved as text is a few kilobytes, a workflow saved as JSON
    /// tens), so 2,000 images with companions of about 8 KB fit; this Mac reads its own files with no budget.
    public static let hostBudget = SearchReadBudget(
        source: sourceID, title: PreviewPlugins.promptSearch.title, noun: "images", files: 2_000, bytes: 16 << 20)

    /// The id the search cache keeps Prompt Search's text under, and its place among a search's sources.
    public static let sourceID = PreviewPlugins.promptSearch.id
    public static let sourceOrder = 2

    /// The bytes a host read of `file` fetches: the companions read for it, each no larger than a companion may be.
    public static func hostCost(_ file: SearchFile) -> Int64 {
        hostFetches(file).lazy.map(\.size).reduce(0, +)
    }

    /// The companions a host read of `file` fetches: those within the companion budget's count and size.
    public static func hostFetches(_ file: SearchFile) -> [ViewerFile] {
        file.companions.prefix(PreviewLimits.companions).filter { $0.size <= Int64(PreviewLimits.companionBytes) }
    }
}

extension PromptText {
    /// A companion's text as a host search reads it from the companion's bytes: a JSON file pretty-printed with sorted
    /// keys, so escaped characters are searched as the characters they stand for;
    /// other text, or JSON that does not parse, as UTF-8; nil for bytes that hold a zero byte or are not UTF-8.
    public static func companionText(data: Data, name: String) -> String? {
        if (name as NSString).pathExtension.lowercased() == "json",
           let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) {
            return String(decoding: pretty, as: UTF8.self)
        }
        guard !data.contains(0) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
