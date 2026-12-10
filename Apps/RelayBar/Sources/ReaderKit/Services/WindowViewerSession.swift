import AppKit
import Combine
import ReaderCore

/// A viewer's session as the reader's window holds it: the window pictures what is on show before a viewer of another
/// kind replaces it, and asks the session for what that picture leaves out.
@MainActor public protocol WindowViewerSession: ViewerSession {
    /// What the window's own picture leaves out of this viewer, drawn as the person saw it, and where it is in `root`.
    func heldPicture(in root: NSView) async -> (image: NSImage, frame: NSRect)?
}

/// The session of a viewer the window's own picture shows whole, such as the media stage's.
@MainActor public final class StageSession: WindowViewerSession {
    public let viewer: ViewerID
    public init(_ viewer: ViewerID) { self.viewer = viewer }
    public var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    public func heldPicture(in root: NSView) async -> (image: NSImage, frame: NSRect)? { nil }
}

extension ReaderComposition {
    /// The viewer that shows a file as the store shows it: its kind's, or with that kind's Settings row off, the viewer
    /// of the kind it falls back to, as a PDF is another file with PDF off.
    public func viewer(for photo: PhotoItem) -> FileViewerDefinition {
        kinds.viewer(kinds.definition(FileKindID(rawValue: kind(for: photo))).viewer) ?? BuiltInKinds.page
    }

    /// What the viewer of the kind the file is listed as can do for it, whatever Settings says: a PDF has the find bar
    /// with PDF off, as it had as another file.
    public func declaredCapabilities(for photo: PhotoItem) -> ViewerCapabilities {
        (kinds.viewer(photo.facts.viewer) ?? BuiltInKinds.page).capabilities(photo.kind)
    }

    /// What that viewer can do for the file's kind.
    public func capabilities(for photo: PhotoItem) -> ViewerCapabilities {
        viewer(for: photo).capabilities(FileKindID(rawValue: kind(for: photo)))
    }

    /// The session of the viewer that shows `photo`, made once from its definition and kept while the reader is open.
    public func session(for photo: PhotoItem) -> any WindowViewerSession {
        let definition = viewer(for: photo)
        if let session = viewerSessions[definition.id] { return session }
        let made = definition.makeSession(ViewerContext(services: [documentRenderer])) as? any WindowViewerSession
            ?? StageSession(definition.id)
        viewerSessions[definition.id] = made
        return made
    }
}
