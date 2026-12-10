import DocumentReview
import Foundation
import PreviewSupport

/// Comments, a tool on a page, as both apps have it: its script, the files a host keeps comments for, its button and
/// how a table or notebook with comments opens. The comments file, its rules and the page script are in
/// `DocumentReview`. Each app's Comments plugin makes the tool and draws its views; the reader screens never name it.
public enum CommentsTool {
    public static let id = "comments"
    public static let script = PageScript(source: CommentsScript.source, message: CommentsScript.message)

    /// The reader part that declares the tool, made by `make` for each reader screen.
    public static func part(make: @escaping @MainActor @Sendable (PageToolContext) -> any PageTool) -> ReaderExtension {
        ReaderExtension(id: id, pageTools: [PageToolDefinition(id: id, script: script, make: make)])
    }

    /// Whether a host keeps comments for a file at `path`: a document of a kind comments are kept for.
    public static func takesComments(path: String) -> Bool {
        PreviewFileTypes.commentDocuments.contains((path as NSString).pathExtension.lowercased())
    }

    /// The Comments button's symbol and what it says to a screen reader.
    public static func symbol(unreadable: Bool) -> String { unreadable ? "exclamationmark.bubble" : "text.bubble" }
    public static func label(open: Int, unreadable: Bool) -> String {
        unreadable ? CommentsFile.unreadableMessage : "Comments, \(open) open"
    }

    /// How long a table or notebook being opened waits for its comments once its bytes are read; without them by then
    /// it opens rendered.
    public static let openingWait: Duration = .milliseconds(400)

    /// A table or notebook being opened shows as text when one of its open comments is found in the file's text but not
    /// on the rendered page (`StructuredPreview.opensAsText`). Its comments are read from now, and waited for at most
    /// `limit` once the bytes are in.
    @MainActor public static func opening(within limit: Duration = openingWait,
                                          _ read: @escaping @MainActor @Sendable () async -> [ReaderComment]?)
        -> @MainActor @Sendable (Data, String, String) async -> Bool {
        let comments = Task { @MainActor in await read() }
        return { data, ext, text in
            guard let open = await value(of: comments, within: limit), open.contains(where: { $0.status == .open }) else {
                return false
            }
            return await Task.detached { StructuredPreview.opensAsText(data, extension: ext, text: text, comments: open) }.value
        }
    }

    /// The task's value, or nil when it has none within `limit`.
    @MainActor private static func value(of task: Task<[ReaderComment]?, Never>, within limit: Duration) async -> [ReaderComment]? {
        final class Once {
            var continuation: CheckedContinuation<[ReaderComment]?, Never>?
            func finish(_ value: [ReaderComment]?) { continuation?.resume(returning: value); continuation = nil }
        }
        let once = Once()
        return await withCheckedContinuation { continuation in
            once.continuation = continuation
            Task { @MainActor in once.finish(await task.value) }
            Task { @MainActor in try? await Task.sleep(for: limit); once.finish(nil) }
        }
    }
}
