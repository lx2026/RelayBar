import ReaderCore
import DocumentReview
import PreviewSupport
import Foundation

public struct ScanResult: Sendable {
  public var reviewLibrary: RemoteReviewLibrary?
  /// The host has no Python 3: RelayBar listed this folder over SFTP alone, and nothing that needs its helper (host
  /// search, comments, archive, thumbnails) is offered for it.
  public var limitedHost = false
  public let photos: [PhotoItem]
  public let rootFolder: FolderNode
  public let warnings: [String]
  public let files: [PhotoItem]

  public init(photos: [PhotoItem], rootFolder: FolderNode, warnings: [String] = [], files: [PhotoItem]? = nil) {
    self.photos = photos
    self.rootFolder = rootFolder
    self.warnings = warnings
    self.files = files ?? photos
  }
}

public enum FileScanner {
  /// One directory of metadata. No document contents, image decoding or recursive walk.
  /// Lists one folder. `kinds` is the catalog of the reader's plugins, which decides what each file is.
  public static func directory(rootURL: URL, rootID: UUID, path: String, kinds: KindCatalog) throws -> ScanResult {
    let folder = path.isEmpty ? rootURL : try AssetPaths.below(rootURL, relativePath: path)
    guard !ReaderReservedNames.isReserved(path: folder.path) else { throw CocoaError(.fileReadNoPermission) }
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
      .contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey]
    let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [])
    var photos: [PhotoItem] = [], extras: [AssetFile] = [], children: [FolderNode] = []
    var folderDates: [String: Date] = [:]
    for url in urls {
      try Task.checkCancellation()
      let values = try url.resourceValues(forKeys: keys)
      if values.isSymbolicLink == true || ReaderReservedNames.isReserved(url.lastPathComponent) { continue }
      let relative = path.isEmpty ? url.lastPathComponent : path + "/" + url.lastPathComponent
      if values.isDirectory == true {
        if relative == "Archive", ArchiveService.isManaged(url) { continue }
        folderDates[relative] = values.contentModificationDate
        children.append(FolderNode(id: relative, name: url.lastPathComponent, relativePath: relative, photoCount: 0, children: []))
      } else if values.isRegularFile == true {
        let file = AssetFile(url: folder.appendingPathComponent(url.lastPathComponent, isDirectory: false),
          relativePath: relative, size: Int64(values.fileSize ?? 0), modifiedAt: values.contentModificationDate,
          identifier: values.fileResourceIdentifier.map { String(describing: $0) })
        if let facts = kinds.scannedFacts(forExtension: url.pathExtension) {
          photos.append(item(file, rootID: rootID, kind: facts))
        } else { extras.append(file) }
      }
    }
    photos = AssetPairing.pair(photos, sidecars: extras).sorted(by: newestFirst)
    return ScanResult(photos: photos, rootFolder: FolderNode(id: path, name: folder.lastPathComponent,
      relativePath: path, photoCount: photos.count, children: children.sorted {
        FolderListing.precedes(($0.name, true, folderDates[$0.id]?.timeIntervalSince1970),
                               ($1.name, true, folderDates[$1.id]?.timeIntervalSince1970))
      }),
      files: allFiles(photos: photos, extras: extras, rootID: rootID, kinds: kinds))
  }
  public static func item(_ file: AssetFile, rootID: UUID, kind: KindFacts) -> PhotoItem {
    PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: file.relativePath), rootID: rootID,
      url: file.url, relativePath: file.relativePath, folderRelativePath: (file.relativePath as NSString).deletingLastPathComponent,
      name: file.url.lastPathComponent, kind: kind, fileSize: file.size, createdAt: nil,
      modifiedAt: file.modifiedAt, fileIdentifier: file.identifier)
  }
  static func newestFirst(_ a: PhotoItem, _ b: PhotoItem) -> Bool {
    FolderListing.precedes((a.name, false, a.modifiedAt?.timeIntervalSince1970),
                           (b.name, false, b.modifiedAt?.timeIntervalSince1970))
  }

  static func allFiles(photos: [PhotoItem], extras: [AssetFile], rootID: UUID, kinds: KindCatalog) -> [PhotoItem] {
    let owners = Dictionary(photos.flatMap { photo in photo.companions.map { ($0.relativePath, photo.id) } }, uniquingKeysWith: { first, _ in first })
    return (photos + extras.map { file in
      var value = item(file, rootID: rootID, kind: kinds.facts(forExtension: file.url.pathExtension))
      value.companionOwnerID = owners[file.relativePath]
      return value
    }).sorted(by: newestFirst)
  }
}
