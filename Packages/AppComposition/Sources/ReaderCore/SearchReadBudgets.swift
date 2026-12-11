import Composition
import Foundation

/// What a search text source may read on a host for search, per host: declared by the plugin that gives the source,
/// with the node that gives it (`ReaderDeclarations.SearchReads`). A source on a host reads only within its declared
/// budget; a source with no declaration reads nothing there. On this Mac no budget applies.
public struct SearchReadBudget: Hashable, Sendable {
    /// The source's id (`SearchTextSourceContribution.id`).
    public let source: String
    /// The name a notice gives the source when its limit is reached: its plugin's title.
    public let title: String
    /// What the files it reads are called, in a notice and on the Plugins page: "documents", "images".
    public let noun: String
    /// The most files whose text it reads per host, and the most bytes those reads fetch.
    public let files: Int
    public let bytes: Int64
    /// Read before every other source, and first within Data Saver's ceiling: File Search's own document text.
    public let firstClaim: Bool

    public init(source: String, title: String, noun: String, files: Int, bytes: Int64, firstClaim: Bool = false) {
        self.source = source; self.title = title; self.noun = noun; self.files = files; self.bytes = bytes
        self.firstClaim = firstClaim
    }

    /// The notice a search shows when the source's limit left files unread, with how many it read.
    public func limitNotice(_ count: Int) -> String { "\(title) limit reached · \(count) \(noun)" }

    /// The budget in plain words, as the Plugins page shows it.
    public var words: String {
        "Reads the text of up to \(Self.grouped(files)) \(noun) per host for search (\(Self.megabytes(bytes)) in all)"
    }

    static func megabytes(_ bytes: Int64) -> String { "\(bytes >> 20) MB" }
    /// A count with its thousands set apart, as the status line writes counts, whatever the language.
    static func grouped(_ count: Int) -> String {
        var digits = String(count), result = ""
        while digits.count > 3 { result = "," + digits.suffix(3) + result; digits.removeLast(3) }
        return digits + result
    }
}

extension ReaderDeclarations {
    /// A search text source's budget on a host (`SearchReadBudget`), declared with the node that gives the source.
    public enum SearchReads: DeclarationKey {
        public typealias Value = SearchReadBudget
        public static func describe(_ value: SearchReadBudget) -> String { value.words }
    }
}

/// Which files each source reads on a host, within the budgets its plugins declare: one rule for both apps' searches.
public enum SearchReadPlan {
    /// Data Saver's one ceiling for a host's search reads, what File Search read at build 44: 2,000 files and 32 MiB,
    /// shared by every source, with first claim to File Search's document text.
    public static let dataSaverFiles = 2_000
    public static let dataSaverBytes: Int64 = 32 << 20

    /// One file a source would read: the files its read fetches, by id and size. A file another chosen read already
    /// fetches costs nothing again.
    public struct Candidate: Sendable {
        public let fetches: [(id: String, size: Int64)]
        public init(fetches: [(id: String, size: Int64)]) { self.fetches = fetches }
        public init(_ file: SearchFile, source: SearchTextSourceContribution) {
            fetches = source.fetches(file).map { ($0.id, $0.size) }
        }
    }

    /// The candidates of each source chosen to be read, by index into that source's list, which the caller gives newest
    /// first; and the sources whose limit left a candidate unread. Sources with first claim choose first, then the
    /// rest in order; each within its own budget, and under Data Saver all within the one ceiling. A source with no
    /// budget chooses nothing and is not reported as limited.
    public static func choose(_ bySource: [[Candidate]], sources: [String], budgets: [SearchReadBudget], saving: Bool)
        -> (chosen: [[Int]], limited: Set<Int>)
    {
        let byID = Dictionary(budgets.map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
        var chosen = [[Int]](repeating: [], count: bySource.count)
        var limited = Set<Int>()
        var sharedFiles = dataSaverFiles, sharedBytes = dataSaverBytes
        var fetched = Set<String>()
        let order = sources.indices.sorted { a, b in
            let (x, y) = (byID[sources[a]]?.firstClaim == true, byID[sources[b]]?.firstClaim == true)
            return x != y ? x : a < b
        }
        for index in order where index < bySource.count {
            guard let budget = byID[sources[index]] else { continue }
            var files = budget.files, bytes = budget.bytes
            for (position, candidate) in bySource[index].enumerated() {
                let cost = candidate.fetches.lazy.filter { !fetched.contains($0.id) }.map(\.size).reduce(0, +)
                let fits = cost <= bytes && files > 0 && (!saving || (cost <= sharedBytes && sharedFiles > 0))
                guard fits else { limited.insert(index); continue }
                files -= 1; bytes -= cost
                if saving { sharedFiles -= 1; sharedBytes -= cost }
                for fetch in candidate.fetches { fetched.insert(fetch.id) }
                chosen[index].append(position)
            }
        }
        return (chosen, limited)
    }
}
