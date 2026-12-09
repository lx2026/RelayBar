import Foundation

/// When the interface check runs a plugin's row.
public enum ReaderCheckPoint: Sendable { case folder }

public struct ReaderCheckResult: Sendable, Equatable {
    public let name: String
    public let passed: Bool
    public let detail: String
    public init(name: String, passed: Bool, detail: String = "") { self.name = name; self.passed = passed; self.detail = detail }
}

/// The find bar as a check row drives it: open it, type a query, read what it counts.
@MainActor public protocol CheckFindProbe: AnyObject {
    func open()
    func setQuery(_ query: String)
    /// The matches the bar counts for the query; nil before it has counted.
    var count: Int? { get }
    /// What the bar says, such as "1 of 2".
    var status: String { get }
    func close()
}

/// What the interface check's driver lets a plugin's row do.
@MainActor public protocol ReaderCheckProbe: AnyObject {
    func show(fileNamed name: String) async -> Bool
    /// The find bar of the viewer on show.
    var find: any CheckFindProbe { get }
    func wait(seconds: Double, until: @MainActor () -> Bool) async -> Bool
    func restoreSelection()
}

/// A plugin's part of RelayBar's interface check: the files it writes into the check's library and its row.
public struct ReaderCheckContribution: Identifiable, Sendable {
    public let id: String
    public let fixture: @Sendable (URL) throws -> Void
    public let row: @MainActor @Sendable (any ReaderCheckProbe) async -> ReaderCheckResult
    public let point: ReaderCheckPoint
    public init(id: String, fixture: @escaping @Sendable (URL) throws -> Void,
                row: @escaping @MainActor @Sendable (any ReaderCheckProbe) async -> ReaderCheckResult,
                point: ReaderCheckPoint = .folder) {
        self.id = id; self.fixture = fixture; self.row = row; self.point = point
    }
}

/// The mobile gallery's layouts.
public enum GalleryLayout: Hashable, Sendable { case phone, pad }

/// A board of the mobile screen gallery a plugin brings: a file opened by its viewer.
public struct GalleryBoardContribution: Identifiable, Sendable {
    public let id: String
    public let layouts: Set<GalleryLayout>
    /// nil with `error`: the reader's message.
    public let file: @Sendable () -> (path: String, bytes: Data)?
    /// A query, then one step.
    public let find: String?
    public let outlineOpen: Bool
    public let error: String?
    public let usesPicturesOnMac: Bool
    public init(id: String, layouts: Set<GalleryLayout>, file: @escaping @Sendable () -> (path: String, bytes: Data)?,
                find: String? = nil, outlineOpen: Bool = false, error: String? = nil, usesPicturesOnMac: Bool = false) {
        self.id = id; self.layouts = layouts; self.file = file; self.find = find; self.outlineOpen = outlineOpen
        self.error = error; self.usesPicturesOnMac = usesPicturesOnMac
    }
}
