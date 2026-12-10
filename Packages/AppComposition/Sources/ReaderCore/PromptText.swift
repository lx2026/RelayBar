import Foundation
import PreviewSupport

/// Prompt Search's text for an image or a video, written once for both apps: the text of its companion files, then a
/// PNG's own text chunks, within the companion budgets. RelayBar reads it for library search through the search's
/// access (`ReaderPromptSearch`); the mobile app reads it for File Search through the same source on a host
/// (`hostSource`), and from an image it opened, for its `prompt:` places. A companion that could not be read, or a read
/// cancelled part way, makes the text incomplete.
public enum PromptText {
    /// Companion characters read per file.
    public static let budget = PreviewLimits.companionCharacters

    public static func isPNG(_ name: String) -> Bool { (name as NSString).pathExtension.lowercased() == "png" }

    /// Images and videos with something to read: companions, or a PNG's own text.
    public static func reads(_ file: SearchFile, kinds: KindCatalog) -> Bool {
        kinds.facts(file.file.kind).isMedia && !file.isArchived && (!file.companions.isEmpty || file.fileExtension == "png")
    }

    /// Whether a read on a host can give any text: only an image's companions are read there, so an image without
    /// companions has none, and a search does not spend a read on it.
    public static func givesHostText(_ file: SearchFile) -> Bool { !file.companions.isEmpty }

    /// Each companion's text by `read`, in order, within the budget, then the PNG text chunks `chunks` gives, in key
    /// order, within what is left. `read` throws for a companion it could not read and gives nil for one with no text; `chunks` is
    /// nil for a file that is not a PNG.
    public static func read<Companion>(
        companions: [Companion], read: (Companion) async throws -> String?,
        chunks: (() async throws -> [String: String])?, isolation: isolated (any Actor)? = #isolation
    ) async -> SearchTextResult {
        var remaining = budget
        var complete = true
        var parts = await CompanionText.read(companions, remaining: &remaining) { companion in
            do { return try await read(companion) } catch {
                complete = false
                return nil
            }
        }.map(\.text)
        if let chunks, remaining > 0 {
            // In key order, so the same file always gives the same text.
            do {
                let text = try await chunks().sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n")
                parts.append(String(text.prefix(remaining)))
            } catch {
                complete = false
            }
        }
        return SearchTextResult(text: parts.joined(separator: "\n"), isComplete: complete)
    }

    /// The text a host gave for each companion, nil for one it could not read.
    public static func host(_ companions: [String?]) -> SearchTextResult {
        SearchTextResult(text: companions.compactMap { $0 }.joined(separator: "\n"),
                         isComplete: !Task.isCancelled && !companions.contains { $0 == nil })
    }
}
