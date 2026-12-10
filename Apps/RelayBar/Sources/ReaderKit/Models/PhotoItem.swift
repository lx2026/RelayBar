import PreviewSupport
import Foundation
import ReaderCore

public enum PhotoFormat: String, Codable, CaseIterable, Sendable {
  case jpeg = "JPEG"
  case png = "PNG"
  case additionalImage = "Image"
  case mp4 = "MP4"
  case mov = "MOV"
  case m4v = "M4V"
  case markdown = "Markdown"
  case html = "HTML"
  case text = "Text"
  case file = "File"

  /// The format a file of these facts was before kinds were open: a kind no built-in format names is a file.
  init(facts: KindFacts, name: String) {
    let ext = (name as NSString).pathExtension.lowercased()
    self = Self.kinds.contains(facts.id) ? Self(rawValue: facts.definition.typeName(ext)) ?? .file : .file
  }

  private static let kinds = Set(allCases.map(\.kind))

  /// The kind this format is. What a file of a kind shows is read from the catalog of the mounted plugins, through the
  /// file's facts (`PhotoItem.facts`), never from this closed list.
  public var kind: FileKindID {
    switch self {
    case .jpeg, .png, .additionalImage: "image"
    case .mp4, .mov, .m4v: "video"
    case .markdown: "markdown"
    case .html: "html"
    case .text: "text"
    case .file: .file
    }
  }
  public static let textExtensions = BuiltInKinds.text.extensions

}

public struct PhotoItem: Identifiable, Hashable, Sendable {
  private struct FileInfo: Hashable, Sendable {
    let id: String
    let rootID: UUID
    let url: URL
    let relativePath: String
    let folderRelativePath: String
    let name: String
    let fileSize: Int64
    let createdAt: Date?
    let modifiedAt: Date?
    let fileIdentifier: String?
    let searchName: SearchMatching.Candidate
  }
  /// Immutable payload shared by value copies in the scan, sorted lists and search hits.
  private final class Stored<Value: Hashable & Sendable>: Hashable, Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
    static func == (a: Stored, b: Stored) -> Bool { a === b || a.value == b.value }
    func hash(into hasher: inout Hasher) { hasher.combine(value) }
  }
  private let info: Stored<FileInfo>
  public var id: String { info.value.id }
  public var rootID: UUID { info.value.rootID }
  public var url: URL { info.value.url }
  public var relativePath: String { info.value.relativePath }
  public var folderRelativePath: String { info.value.folderRelativePath }
  public var name: String { info.value.name }
  public var fileSize: Int64 { info.value.fileSize }
  public var createdAt: Date? { info.value.createdAt }
  public var modifiedAt: Date? { info.value.modifiedAt }
  public var fileIdentifier: String? { info.value.fileIdentifier }
  var searchName: SearchMatching.Candidate { info.value.searchName }
  /// What the file is, decided from its name once, at listing, by the catalog of the mounted plugins, with
  /// everything a file asks of its kind worked out in advance.
  public private(set) var facts: KindFacts
  /// What the file is, as the catalog of kinds names it.
  public var kind: FileKindID { facts.id }
  /// The closed list of formats the reader had before kinds were open, worked out once from `facts`: a kind no
  /// built-in format names is a file. Kept while the places that switch over it move to the kind.
  public private(set) var format: PhotoFormat
  /// Shows the file as another kind of the same catalog, as More Image Formats off shows an image it adds as a file.
  public mutating func show(as facts: KindFacts) {
    self.facts = facts
    format = PhotoFormat(facts: facts, name: name)
  }
  /// The details' Type row: what its kind calls a file of its extension, as "JPEG", "Markdown" or "PDF".
  public var typeName: String { facts.definition.typeName((name as NSString).pathExtension.lowercased()) }
  public var isImage: Bool { facts.viewer == .image }
  public var isVideo: Bool { facts.viewer == .video }
  public var isMedia: Bool { isImage || isVideo }
  public var companions: [AssetFile]
  /// The first JSON supplies the generation summary; every companion remains in the group.
  public var sidecar: AssetFile? { companions.first { $0.url.pathExtension.lowercased() == "json" } }
  public var archiveID: UUID?
  private var storedArchiveManifest: Stored<AssetFile>?
  public var archiveManifest: AssetFile? {
    get { storedArchiveManifest?.value }
    set { storedArchiveManifest = newValue.map(Stored.init) }
  }
  private var storedRemote: Stored<RemoteAssetReference>?
  public var remote: RemoteAssetReference? {
    get { storedRemote?.value }
    set { storedRemote = newValue.map(Stored.init) }
  }
  public var companionOwnerID: String?
  public var favoriteID: String { archiveID == nil ? id : FavoriteRecord.makeKey(rootID: rootID, relativePath: relativePath) }

  public var mediaFile: AssetFile { AssetFile(url: url, relativePath: relativePath, size: fileSize,
    modifiedAt: modifiedAt, identifier: fileIdentifier) }
  public var exportMembers: [AssetFile] { [mediaFile] + companions }
  public var fileMembers: [AssetFile] { exportMembers + (archiveManifest.map { [$0] } ?? []) }
  public var metadataContentID: String { contentID + "|" + companions.map(\.contentID).joined(separator: "|") }

  public var contentID: String { "\(id)|\(modifiedAt?.timeIntervalSince1970 ?? 0)|\(fileSize)|\(remote?.listingID.uuidString ?? "")" }
  /// The file itself, as the image cache knows it: where it is, when it changed and its size. Unlike `contentID` it stays
  /// the same when a host's folder is listed again and the file has not changed.
  public var fileStamp: String { "\(id)|\(modifiedAt?.timeIntervalSince1970 ?? 0)|\(fileSize)" }

  public init(
    id: String,
    rootID: UUID,
    url: URL,
    relativePath: String,
    folderRelativePath: String,
    name: String,
    kind: KindFacts,
    fileSize: Int64,
    createdAt: Date?,
    modifiedAt: Date?,
    fileIdentifier: String?,
    companions: [AssetFile] = [],
    archiveID: UUID? = nil,
    archiveManifest: AssetFile? = nil
  ) {
    info = Stored(FileInfo(id: id, rootID: rootID, url: url, relativePath: relativePath,
      folderRelativePath: Self.native(folderRelativePath), name: Self.native(name), fileSize: fileSize,
      createdAt: createdAt, modifiedAt: modifiedAt, fileIdentifier: fileIdentifier,
      searchName: SearchMatching.Candidate(name: name, path: relativePath)))
    facts = kind
    format = PhotoFormat(facts: kind, name: name)
    self.companions = companions
    self.archiveID = archiveID
    self.archiveManifest = archiveManifest
  }
}

extension PhotoItem {
  /// A file of the library on this Mac as its library root and its path below it, so every folder between them is
  /// checked; its own folder and name when the two do not meet.
  package var libraryPlace: (root: URL, path: String) {
    let parts = (try? DocumentResources.components(relativePath)) ?? []
    var root = url
    for _ in parts { root = root.deletingLastPathComponent() }
    let path = parts.joined(separator: "/")
    if !parts.isEmpty, root.appendingPathComponent(path).standardizedFileURL.path == url.standardizedFileURL.path {
      return (root, path)
    }
    return (url.deletingLastPathComponent(), url.lastPathComponent)
  }

  static func native(_ value: String) -> String {
    var value = value
    value.makeContiguousUTF8()
    return value
  }
}

public struct FolderNode: Identifiable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let relativePath: String
  let quickName: QuickName
  public let photoCount: Int
  public let children: [FolderNode]

  public init(
    id: String, name: String, relativePath: String, photoCount: Int, children: [FolderNode]
  ) {
    quickName = QuickName(relativePath)
    self.id = id
    self.name = name
    self.relativePath = relativePath
    self.photoCount = photoCount
    self.children = children
  }
}

public enum PhotoFilter: String, CaseIterable, Identifiable, Sendable {
  case all = "All"
  case favorites = "Favorites"
  case notFavorited = "Hide favorites"
  case archive = "Archive"

  public var title: String {
    switch self {
    case .favorites: return "Pinned"
    case .notFavorited: return "Hide pinned items"
    default: return rawValue
    }
  }

  public var id: String { rawValue }
}

public enum FileTypeFilter: String, CaseIterable, Identifiable, Sendable {
  case all = "All files"
  case images = "Images"
  case videos = "Videos"
  case documents = "Documents"
  case other = "Other files"

  public var id: String { rawValue }
  /// The group of kinds it shows; nil for every file.
  public var group: FileTypeGroup? {
    switch self {
    case .all: nil
    case .images: .images
    case .videos: .videos
    case .documents: .documents
    // A PDF was another file before it had a viewer of its own, and its kind stays in this group.
    case .other: .other
    }
  }
  public func includes(_ facts: KindFacts) -> Bool { group.map { facts.group == $0 } ?? true }
  public func includes(_ photo: PhotoItem) -> Bool { includes(photo.facts) }
  /// The filter of a kind's group.
  public static func of(_ group: FileTypeGroup) -> FileTypeFilter {
    switch group {
    case .images: .images
    case .videos: .videos
    case .documents: .documents
    case .other: .other
    }
  }
  /// Counts a file of these facts under each filter that includes it: every file, and its group's.
  public static func count(_ facts: KindFacts, by: Int = 1, into counts: inout [FileTypeFilter: Int]) {
    counts[.all, default: 0] += by
    counts[of(facts.group), default: 0] += by
  }
}
