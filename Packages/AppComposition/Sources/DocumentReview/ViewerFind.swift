import WebKit

/// What a viewer answers to a query or a step of the find bar: how many matches (at most `limit`) and which one is
/// current, from 1; 0 when there is none.
public struct FindTally: Equatable, Sendable {
    public static let limit = 5000
    public let count: Int
    public let position: Int
    public init(count: Int, position: Int) { self.count = count; self.position = position }
}

/// A viewer's answer to the find bar.
public enum FindReply: Equatable, Sendable {
    /// The viewer counted the matches.
    case tally(FindTally)
    /// The viewer cannot count in this page (the Mac then asks WebKit's own find whether there is a match).
    case uncounted
    /// No answer: the page went away, or the answer made no sense.
    case none
}

/// The contract between the find bar and whatever viewer is on screen, in RelayBar and in the mobile app: a query,
/// a step, and the count and position they report. Each app's find bar keeps its own field, keys, wording and the
/// order of replies; the viewer only answers. A page in WebKit adopts it through `WebPageFind`.
@MainActor public protocol FindableViewer: AnyObject {
    /// Finds `query` from the top; `literal` matches the file's own text (a plain text page) rather than words. The
    /// request reaches the viewer before this returns; `reply` comes later, on the main actor.
    func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void)
    /// Moves to the next (`1`) or the previous (`-1`) match, wrapping.
    func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void)
    /// Marks the words a library search found, nearest `line`, and scrolls to them when `scroll`; replies how many
    /// were marked, `-1` when the page cannot mark, nil with no answer.
    func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int?
    /// Takes the library search's marks off.
    func clearLibraryMarks()
}

/// A page in WebKit as a findable viewer, through the shared find script (`DocumentFindScript`) in the reader's
/// own content world.
@MainActor public final class WebPageFind: FindableViewer {
    public private(set) weak var web: WKWebView?
    public init(web: WKWebView) { self.web = web }

    public func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void) {
        tally("return window.readerFind?.query(text, literal)", ["text": query, "literal": literal], reply)
    }

    public func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void) {
        tally("return window.readerFind?.step(delta)", ["delta": delta], reply)
    }

    public func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int? {
        guard let web else { return nil }
        let reply = try? await web.callAsyncJavaScript("return window.readerFind?.library(words, hint, literal, scroll)",
            arguments: ["words": words, "hint": line, "literal": literal, "scroll": scroll],
            in: nil, contentWorld: .defaultClient)
        return reply as? Int
    }

    public func clearLibraryMarks() {
        web?.evaluateJavaScript("window.CSS?.highlights?.delete('reader-library-hit')", in: nil, in: .defaultClient) { _ in }
    }

    private func tally(_ script: String, _ arguments: [String: Any], _ reply: @escaping @MainActor (FindReply) -> Void) {
        guard let web else { reply(.none); return }
        web.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .defaultClient) { result in
            guard case .success(let value) = result else { reply(.none); return }
            reply(Self.reading(value))
        }
    }

    /// The script's `[count, position]`; a negative count is a page the script cannot search.
    static func reading(_ value: Any?) -> FindReply {
        guard let pair = value as? [Int], pair.count == 2 else { return .none }
        if pair[0] < 0 { return .uncounted }
        guard pair[0] <= FindTally.limit, (0...pair[0]).contains(pair[1]) else { return .none }
        return .tally(FindTally(count: pair[0], position: pair[1]))
    }
}
