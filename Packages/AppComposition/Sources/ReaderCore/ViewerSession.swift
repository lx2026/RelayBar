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

public enum ViewerPhase: Equatable, Sendable {
    /// Nothing of the wanted file on show yet.
    case waiting
    /// Drawn, or for a viewer ready when opened, opened.
    case ready(fileID: String)
    case failed(ViewerFailure)
}

public struct ViewerFailure: Equatable, Sendable {
    public let title: String
    public let message: String
    /// False for a file that reading again cannot help, such as a locked PDF.
    public let retries: Bool
    /// Over the viewing limit: Export Exact Copy… is offered.
    public let offersExport: Bool
    public init(title: String, message: String, retries: Bool = true, offersExport: Bool = false) {
        self.title = title; self.message = message; self.retries = retries; self.offersExport = offersExport
    }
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

/// The find bar as a viewer sees it: the shared find controller sets the viewer it asks.
@MainActor public protocol ViewerFindHost: AnyObject {
    func show(viewer: (any FindableViewer)?)
}

/// One viewer while it is on stage. It shows one file at a time; the stage tells it which.
@MainActor public protocol ViewerSession: AnyObject {
    var viewer: ViewerID { get }
    var phase: ViewerPhase { get }
    /// Phase, outline, source toggle or find availability changed.
    var changes: AnyPublisher<Void, Never> { get }
    var find: (any FindableViewer)? { get }
    var outline: (any OutlineModel)? { get }
    /// Shown only when non-nil.
    var sourceToggle: (any SourceToggle)? { get }
    var history: (any PageHistory)? { get }
    /// Where page tools attach.
    var pageHost: (any PageToolHost)? { get }
    /// The stage's aspect.
    var contentSize: CGSize? { get }
    /// Shows `file`; returns when it is ready, failed or replaced. `token` says whether it is still wanted.
    func show(_ file: ViewerFile, token: ViewerToken) async
    /// Reads the file on show again, keeping place where it can.
    func reload(_ reason: ReloadReason) async
    /// A viewer of another kind replaces this one. The picture is taken before this is called.
    func leave()
    /// The picture held over the stage while the next viewer gets ready, drawn as the person saw it; nil leaves the
    /// window's own picture alone.
    func heldPicture() async -> HeldPicture?
    func close() async
}

/// A picture of a viewer and where it is, in the viewer's own coordinates.
public struct HeldPicture: @unchecked Sendable {
    public let image: CGImage
    public let frame: CGRect
    public init(image: CGImage, frame: CGRect) { self.image = image; self.frame = frame }
}

public struct ViewerToken: Sendable {
    public let isCurrent: @MainActor @Sendable () -> Bool
    public init(isCurrent: @escaping @MainActor @Sendable () -> Bool) { self.isCurrent = isCurrent }
}

public enum ReloadReason: Sendable { case refresh, folderRead, fileChanged, retry, settingsChanged }

/// A link a person followed in a viewer, handled as a host page's links are.
public struct ViewerLink: Hashable, Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }
}

/// What a viewer is given when its session is made.
@MainActor public struct ViewerContext {
    public let access: any ViewerFileAccess
    public let find: any ViewerFindHost
    public let tools: [PageToolContribution]
    /// Paper Appearance.
    public let paper: @MainActor () -> HouseForm
    public let links: @MainActor (ViewerLink) -> Void
    /// A host fetch's progress line, by id.
    public let progress: @MainActor (String, String?) -> Void
    /// The current Settings limit of a kind.
    public let limit: @MainActor (FileKindID) -> Int64
    /// The session ends with the feature that made it.
    public let scope: FeatureContext

    public init(access: any ViewerFileAccess, find: any ViewerFindHost, tools: [PageToolContribution],
                paper: @escaping @MainActor () -> HouseForm, links: @escaping @MainActor (ViewerLink) -> Void,
                progress: @escaping @MainActor (String, String?) -> Void, limit: @escaping @MainActor (FileKindID) -> Int64,
                scope: FeatureContext) {
        self.access = access; self.find = find; self.tools = tools; self.paper = paper; self.links = links
        self.progress = progress; self.limit = limit; self.scope = scope
    }
}
