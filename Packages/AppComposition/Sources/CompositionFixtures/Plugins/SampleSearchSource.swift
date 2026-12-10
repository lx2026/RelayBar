import Composition
import Foundation
import ReaderCore

/// A search text source only the tests define, written once for both apps: a plugin whose node, placed by the shared
/// site rule wherever the reader's search reads (`ReaderSite`: this Mac, and every host in either app), gives a source
/// for files of its own extension. Each app's tests mount it through the app's plugins input and find the same file by
/// its text; no line of either app's search code names it, and nothing decides what search shows but its answers.
public enum SampleSearchSource {
    public static let ext = "smps"
    public static let sourceID = "test-sample-search"
    public static let descriptor = PluginDescriptor(
        id: "test-sample-search", title: "Sample Search", summary: "A search source only the tests define.",
        symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 20)
    /// What it may read on a host: a source has a budget there only by declaring one.
    public static let budget = SearchReadBudget(
        source: sourceID, title: descriptor.title, noun: "notes", files: 100, bytes: 1 << 20)
    public static let plugin = Plugin(describedBy: descriptor, declares: [
        .declare(ReaderDeclarations.SearchReads.self, budget, needs: "test-sample-search.text"),
    ], nodes: [
        .at(ReaderSite.self) { _ in [FeatureNode("test-sample-search.text") { SampleSearchSourceFeature() }] }
    ])
}

/// The plugin's feature: a source that reads files of its extension as text, through the search's own access, each
/// read owned by the feature as the place runs it.
struct SampleSearchSourceFeature: Feature {
    @Need(ReaderKeys.SearchReads.self) var place
    @Contribute(ReaderKeys.SearchTextSources.self) var sources
    @MainActor func run(_ context: FeatureContext) async throws {
        let reads = try place.reads(for: context)
        try sources.add(SearchTextSourceContribution(
            id: SampleSearchSource.sourceID, order: 5,
            reads: { ($0.file.name as NSString).pathExtension == SampleSearchSource.ext && !$0.isArchived },
            asks: .extensions([SampleSearchSource.ext]),
            read: { file, access in
                try await reads.run { try await access.text(of: file.file).map { SearchTextResult(text: $0) } }
            }), order: 5)
    }
}

/// One tree of a host's files that both apps' host searches are given, with what each query must find there: a file
/// only the sample source reads, an image found by its companion's prompt in a folder nobody has opened, and an image
/// with no companion, which no source reads. Each app's test puts the tree where its search reaches and finds the same
/// files, by their paths within the tree.
public enum SearchSourceTree {
    /// Each file by its path within the tree. An image's bytes are never read on a host.
    public static let files: [String: Data] = [
        "notes/field." + SampleSearchSource.ext: Data("Notes on a quokka seen at dawn".utf8),
        "samples/heron.png": Data("png".utf8),
        "samples/heron.json": Data(#"{"prompt": "a grey heron by the weir", "steps": 30}"#.utf8),
        "samples/plain.png": Data("png".utf8),
    ]
    /// Each query, and the files it finds by the text the sources give, by path within the tree.
    public static let found: [(query: String, paths: [String])] = [
        ("quokka", ["notes/field." + SampleSearchSource.ext]),
        ("heron by the weir", ["samples/heron.png"]),
    ]
}
