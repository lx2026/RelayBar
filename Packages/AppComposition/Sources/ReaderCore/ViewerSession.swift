import Combine
import Composition
import CoreGraphics
import DocumentReview
import Foundation
import HouseStyle

/// A file as every viewer sees it, the same in both apps. Each app builds it from its own listing in one adapter.
public struct ViewerFile: Hashable, Sendable, Identifiable {
    public enum Place: Hashable, Sendable {
        case local(rootID: UUID, root: URL, path: String)
        case host(source: String, path: String)
    }
    public let id: String
    public let name: String
    public let kind: FileKindID
    public let place: Place
    public let size: Int64
    public let modified: Date?
    /// A host's content fingerprint, where known.
    public let fingerprint: String?
    /// What the file is as last listed: a viewer reads it again only when this changes.
    public var stamp: String

    public init(id: String, name: String, kind: FileKindID, place: Place, size: Int64, modified: Date?,
                fingerprint: String? = nil, stamp: String) {
        self.id = id; self.name = name; self.kind = kind; self.place = place; self.size = size
        self.modified = modified; self.fingerprint = fingerprint; self.stamp = stamp
    }

    public var isOnHost: Bool { if case .host = place { true } else { false } }
}

/// How a viewer reaches bytes. Each app implements it once; every check on data from a host stays in that
/// implementation, never in a viewer.
public protocol ViewerFileAccess: Sendable {
    /// The whole file, at most `limit` bytes counted as read, cancelled with the task.
    func read(_ file: ViewerFile, limit: Int, keepsOfflineAtMost: Int?, progress: (@Sendable (Int64) -> Void)?) async throws -> Data
    /// A local file for a player or an app that needs a path.
    func localFile(_ file: ViewerFile, limit: Int, progress: (@Sendable (Int64) -> Void)?) async throws -> URL
    /// The file as it is now.
    func stat(_ file: ViewerFile) async throws -> ViewerFile
}

public struct OutlineEntry: Hashable, Sendable {
    public let title: String
    public let level: Int
    public init(title: String, level: Int) { self.title = title; self.level = level }
}

/// "On this page": the rows, the one being read, and going to one. A page's headings and a PDF's outline both answer it.
@MainActor public protocol OutlineModel: AnyObject {
    var entries: [OutlineEntry] { get }
    var active: Int? { get }
    /// "Page 3 of 12", "4 min left".
    var label: String? { get }
    func go(_ index: Int)
    var changes: AnyPublisher<Void, Never> { get }
}

/// Rendered or Source, shown only while a session offers one.
@MainActor public protocol SourceToggle: AnyObject {
    var showsSource: Bool { get }
    func setShowsSource(_ value: Bool)
}

/// Back and Forward within what a viewer shows, such as links followed on a page.
@MainActor public protocol PageHistory: AnyObject {
    var canGoBack: Bool { get }
    var canGoForward: Bool { get }
    func goBack()
    func goForward()
}

/// One viewer while it is on stage, made from its definition by the reader screen of each app, which hands it the file
/// on show in that app's own terms and asks it, never the file's type, what the screen draws around it.
@MainActor public protocol ViewerSession: AnyObject {
    var viewer: ViewerID { get }
    /// The outline, the source toggle or the history changed.
    var changes: AnyPublisher<Void, Never> { get }
    /// "On this page", offered only when non-nil.
    var outline: (any OutlineModel)? { get }
    /// Shown only when non-nil.
    var sourceToggle: (any SourceToggle)? { get }
    var history: (any PageHistory)? { get }
    /// The page on show takes its own keys, as a file's own web page does.
    var takesOwnKeys: Bool { get }
    /// The picture held over the stage while the next viewer gets ready, drawn as the person saw it, in the window's
    /// coordinates; nil leaves the window's own picture alone.
    func heldPicture() async -> HeldPicture?
    func close()
}

public extension ViewerSession {
    var outline: (any OutlineModel)? { nil }
    var sourceToggle: (any SourceToggle)? { nil }
    var history: (any PageHistory)? { nil }
    var takesOwnKeys: Bool { false }
    func heldPicture() async -> HeldPicture? { nil }
    func close() {}
}

/// A picture of a viewer and where it is, in the viewer's own coordinates.
public struct HeldPicture: @unchecked Sendable {
    public let image: CGImage
    public let frame: CGRect
    public init(image: CGImage, frame: CGRect) { self.image = image; self.frame = frame }
}

/// What a viewer is given when its session is made: the app's services it may ask for, each found by its type.
@MainActor public struct ViewerContext {
    public let services: [Any]
    public init(services: [Any] = []) { self.services = services }
    public func service<Service>(_ type: Service.Type) -> Service? { services.lazy.compactMap { $0 as? Service }.first }
}
