import CoreGraphics
import Foundation
import PreviewSupport

/// Which viewer shows a file. An open identifier: a plugin may declare a viewer of its own.
public struct ViewerID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }

    public static let page: ViewerID = "page"
    public static let image: ViewerID = "image"
    public static let video: ViewerID = "video"
    public static let pdf: ViewerID = "pdf"
}

/// The closed list both apps switch over today, read from the open identifier while the switches remain; it goes
/// once every switch reads a definition instead.
public extension ReaderViewer {
    init?(_ id: ViewerID) { self.init(rawValue: id.rawValue) }
    var id: ViewerID { ViewerID(rawValue: rawValue) }
}

/// What a viewer can do for a kind it shows.
public struct ViewerCapabilities: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// The find bar and Command-F.
    public static let find = Self(rawValue: 1 << 0)
    /// Page tools may attach.
    public static let comments = Self(rawValue: 1 << 1)
    /// "On this page".
    public static let outline = Self(rawValue: 1 << 2)
    /// Rendered or Source may show; the session says whether it does.
    public static let sourceToggle = Self(rawValue: 1 << 3)
    /// Reading progress in the top row.
    public static let readingProgress = Self(rawValue: 1 << 4)
    /// Back and Forward within the page.
    public static let history = Self(rawValue: 1 << 5)
    /// Refresh reads the file on show again.
    public static let refreshReloads = Self(rawValue: 1 << 6)
    /// A tile shows a picture of the file.
    public static let thumbnails = Self(rawValue: 1 << 7)
    /// Play and Pause, and Space in the viewer.
    public static let playback = Self(rawValue: 1 << 8)
    /// "Original" for a host's image.
    public static let originals = Self(rawValue: 1 << 9)
}

/// Its own column (a page, a PDF) or the media stage with the details rail.
public enum ViewerPresentation: Sendable { case column, stage }
/// When a viewer lifts the picture of the viewer before it: once it has drawn, as soon as it has opened (a video on
/// mobile), or never by itself, so the picture lifts when the wait for a spinner ends (a video on the Mac).
public enum ViewerReadiness: Sendable { case afterDrawing, whenOpened, afterWait }
/// How the picture of the viewer before covers it while it gets ready: hidden, or faint for a viewer that draws while
/// held (a PDF).
public enum HeldDrawing: Sendable { case hidden, faint }
/// Which Show/Hide Details flag the rail follows.
public enum RailKind: String, Sendable { case outline, document, media }

/// How a file on a host reaches the viewer.
public struct RemoteLoadPolicy: Sendable {
    public enum Fetch: Sendable { case renderer, wholeOriginal, playerFile, thumbnailOnly }
    /// A cached original is keyed by its content (it outlives a new listing) or by the listing it came from.
    public enum CacheVersion: Sendable { case content, listing }
    public var fetch: Fetch
    public var cacheVersion: CacheVersion
    /// The most of one file kept for offline reading, when less than what may be read.
    public var keepsOfflineAtMost: Int?
    public init(fetch: Fetch, cacheVersion: CacheVersion, keepsOfflineAtMost: Int? = nil) {
        self.fetch = fetch; self.cacheVersion = cacheVersion; self.keepsOfflineAtMost = keepsOfflineAtMost
    }
}

/// What a tile shows for a file of the viewer's kinds.
public struct TilePolicy: Sendable {
    public enum Picture: Sendable { case page, thumbnail, glyph }
    public var local: Picture
    public var remote: Picture
    /// Over this many bytes a host's file shows the glyph in place of a thumbnail.
    public var remoteThumbnailLimit: Int64?
    /// The kind chip on a media tile.
    public var chip: Bool
    public init(local: Picture, remote: Picture, remoteThumbnailLimit: Int64? = nil, chip: Bool = false) {
        self.local = local; self.remote = remote; self.remoteThumbnailLimit = remoteThumbnailLimit; self.chip = chip
    }
}

/// Over what size a host's file is not shown and Export Exact Copy… is offered instead.
public enum RemoteViewingLimit: Sendable, Equatable {
    /// Never: a host's file of this viewer is always shown, as an image is from its original.
    case none
    /// A size of the viewer's own, as a video's.
    case fixed(Int64)
    /// The kind's limit in Settings, as a PDF's.
    case settings
    /// The limit the viewer runs at now, as the page's, which follows the Settings limit of the document it shows.
    case viewer
}

public struct ViewerLimits: Sendable {
    /// The defaults Settings may lower, by kind.
    public var maximumBytes: [FileKindID: Int64]
    public var remoteViewing: RemoteViewingLimit
    public init(maximumBytes: [FileKindID: Int64], remoteViewing: RemoteViewingLimit = .settings) {
        self.maximumBytes = maximumBytes; self.remoteViewing = remoteViewing
    }
}

public struct ThumbnailRequest: Sendable {
    public let file: ViewerFile
    public let access: any ViewerFileAccess
    public let maxPixels: Int
    public init(file: ViewerFile, access: any ViewerFileAccess, maxPixels: Int) {
        self.file = file; self.access = access; self.maxPixels = maxPixels
    }
}

/// A viewer as an extension declares it: the kinds it shows, what it can do with each, how it is presented and loaded,
/// and how it opens a file into a session.
public struct FileViewerDefinition: Identifiable, Sendable {
    public let id: ViewerID
    public let kinds: [FileKindID]
    /// The page viewer's answers differ by kind.
    public let capabilities: @Sendable (FileKindID) -> ViewerCapabilities
    public let presentation: ViewerPresentation
    public let readiness: ViewerReadiness
    public let heldDrawing: HeldDrawing
    public let rail: RailKind
    public let limits: ViewerLimits
    public let remote: RemoteLoadPolicy
    /// What a tile shows, by kind: on mobile a Markdown or text file shows its page and a JSON file its glyph.
    public let tiles: @Sendable (FileKindID) -> TilePolicy
    public let makeSession: @MainActor @Sendable (ViewerContext) throws -> any ViewerSession
    /// The first page, a poster frame or a downsampled image; nil for a viewer whose tiles are not pictures.
    public let thumbnail: (@Sendable (ThumbnailRequest) async throws -> CGImage?)?

    public init(id: ViewerID, kinds: [FileKindID], capabilities: @escaping @Sendable (FileKindID) -> ViewerCapabilities,
                presentation: ViewerPresentation, readiness: ViewerReadiness = .afterDrawing,
                heldDrawing: HeldDrawing = .hidden, rail: RailKind, limits: ViewerLimits, remote: RemoteLoadPolicy,
                tiles: @escaping @Sendable (FileKindID) -> TilePolicy,
                makeSession: @escaping @MainActor @Sendable (ViewerContext) throws -> any ViewerSession,
                thumbnail: (@Sendable (ThumbnailRequest) async throws -> CGImage?)? = nil) {
        self.id = id; self.kinds = kinds; self.capabilities = capabilities; self.presentation = presentation
        self.readiness = readiness; self.heldDrawing = heldDrawing; self.rail = rail; self.limits = limits
        self.remote = remote; self.tiles = tiles; self.makeSession = makeSession; self.thumbnail = thumbnail
    }
}

/// Why a viewer could not be made.
public struct ReaderCoreError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
