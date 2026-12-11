import Composition
import DocumentReview
import Foundation
import PreviewSupport

/// Comments as both apps share it: its switchable plugin descriptor, the files a host keeps comments for, its button
/// and how a table or notebook with comments opens. The comments file, its rules and the page script are in
/// `DocumentReview`.
public enum CommentsTool {
    public static let id = "comments"

    /// The shared switchable plugin descriptor used by both RelayBar and RelayBarMobile.
    public static let descriptor = PluginDescriptor(
        id: id,
        title: "Comments",
        summary: "Attach comments to passages of a document. They are saved beside it, for a coding agent or a person with a terminal to read.",
        symbol: "text.bubble",
        isOnByDefault: true,
        group: .pages,
        position: 60
    )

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

public extension SharedPlugins {
    /// Comments as shared across RelayBar and RelayBarMobile: one descriptor and one declaration needing the
    /// place's `comments` node.
    static let comments = Plugin(
        describedBy: CommentsTool.descriptor,
        declares: [.declare(ReaderDeclarations.Comments.self, true, needs: "comments")]
    )
}
