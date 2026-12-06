import BridgeProtocol
import Foundation
import PreviewSupport

/// One recent folder as the start page lists it, with the files last read in it.
public struct StartLibrary: Sendable {
  /// The folder's row: its name, `host · path` or its abbreviated path, and how it opens.
  public let row: QuickOpenRow
  public let library: QuickOpenRow.Library
  /// Its key in Task 094's recent files.
  let key: String
  /// Remembered files, last read first, as the recent files keep them (relative to a local folder, absolute on a
  /// host). A local file that no longer exists is left out.
  let files: [String]
  /// What a remembered path starts with: nothing for a local folder, the root and a slash for a remote one.
  let prefix: String
}

/// What the start page lists for the text in its field.
public struct StartPageContent: Sendable {
  public var rows: [QuickOpenRow] = []
  /// The first file row, or the first row when there is none.
  public var firstSelection: String?
}

public enum StartPage {
  public static let folders = 4
  public static let filesPerFolder = 2
  public static let hosts = 6

  /// Add Path…'s Open: a host and an absolute path.
  public static func canAddPath(_ host: BridgeSource?, _ path: String) -> Bool {
    host != nil && FrameBridgeEnvironment.validPath(path)
  }

  /// With an empty field, four folders (all when `expanded`) with their two files last read, and six hosts. With
  /// text, Task 094's rule over every remembered file, folder name and host name; a folder that does not match is
  /// kept as the heading of its matching files.
  public static func content(_ typed: String, libraries: [StartLibrary], hosts: [BridgeSource],
                             expanded: Bool) -> StartPageContent {
    typealias Row = QuickOpenRow
    let query = SearchMatching.Query(typed)
    var result = StartPageContent()
    var shown = 0
    for library in libraries {
      if query == nil && !expanded && shown == folders { break }
      var files: [Row] = []
      for (index, path) in library.files.enumerated() where path.hasPrefix(library.prefix) {
        let relative = String(path.dropFirst(library.prefix.count))
        guard !relative.isEmpty else { continue }
        let name = (relative as NSString).lastPathComponent
        let prepared = SearchMatching.Candidate(name: name, path: relative)
        let rank = query.flatMap(prepared.quickRank)
        if query != nil && rank == nil { continue }
        var row = Row(id: library.row.id + "\n" + path, title: name, detail: (relative as NSString).deletingLastPathComponent,
                      section: "Recent Folders", symbol: PhotoFormat.browsing(pathExtension: (name as NSString).pathExtension).symbol,
                      destination: .recentFile(library.library, path), prepared: prepared, tier: rank ?? 0)
        row.indented = true
        row.recent = index
        files.append(row)
      }
      let rank = query.flatMap { library.row.prepared?.quickRank($0) }
      if query == nil { files = Array(files.prefix(filesPerFolder)) }
      else {
        guard rank != nil || !files.isEmpty else { continue }
        files.sort(by: Row.order)
      }
      var folder = library.row
      folder.tier = rank ?? 0
      result.rows.append(folder)
      result.rows += files
      shown += 1
    }
    if query == nil && libraries.count > folders {
      result.rows.append(Row(id: "toggle-folders", title: expanded ? "Show Less" : "Show All Recent Folders…",
                             detail: "", section: "Recent Folders", symbol: "", destination: .toggleRecentFolders))
    }
    var hostRows: [Row] = []
    for source in hosts {
      let prepared = SearchMatching.Candidate(name: source.name, path: source.name)
      let rank = query.flatMap(prepared.quickRank)
      if query != nil && rank == nil { continue }
      hostRows.append(Row(id: "host:" + source.id, title: source.name, detail: "", section: "Recent Hosts",
                          symbol: "server.rack", destination: .host(source), prepared: prepared, tier: rank ?? 0))
      if hostRows.count == Self.hosts { break }
    }
    result.rows += hostRows
    result.firstSelection = (result.rows.first { if case .recentFile = $0.destination { true } else { false } } ?? result.rows.first)?.id
    return result
  }
}

extension LibraryStore {
  /// Whether the start page shows its title, Recent Hosts, Add Path… and Browse in RelayBar….
  public var startPageShowsRemote: Bool { showsRemoteFolders && relayBarInstalled() }

  /// The recent folders on this Mac and the remote folders RelayBar's catalog offers, in the palette's order, with
  /// the folder last on show first. Local files are checked on disk here, once each time the page asks.
  public func startLibraries() -> [StartLibrary] {
    let preferences = previews.preferences.store
    let recent = preferences.isLoaded ? preferences.value.recentFiles : [:]
    let catalog = previews.library.catalog
    var libraries = recentFolders.map { folder -> StartLibrary in
      let key = folder.id.uuidString
      let files = folder.available ? catalog?.existingFiles(folder.id, paths: recent[key] ?? []) ?? [] : []
      let detail = folder.available ? ((folder.path ?? folder.parentPath) as NSString).abbreviatingWithTildeInPath
                                    : "Unavailable · locate folder"
      let row = QuickOpenRow(id: "recent:" + key, title: folder.name, detail: detail, section: "Recent Folders",
        symbol: folder.available ? "folder" : "folder.badge.questionmark", destination: .recent(folder.id), prepared: folder.searchName)
      return StartLibrary(row: row, library: .local(folder.id), key: key, files: files, prefix: "")
    }
    if startPageShowsRemote {
      for (location, name, prepared) in quickLocations {
        let root = RemoteFolderIndex.normalize(location.path)
        let key = RelayRemoteClient.rootID(location.source.id).uuidString + ":" + root
        let row = QuickOpenRow(id: "remote:" + location.id, title: name, detail: location.source.name + " · " + location.path,
          section: "Recent Folders", symbol: "folder", destination: .remote(location), prepared: prepared)
        libraries.append(StartLibrary(row: row, library: .remote(location), key: key, files: recent[key] ?? [],
                                      prefix: root == "/" ? "/" : root + "/"))
      }
    }
    if let last = preferences.isLoaded ? preferences.value.lastLibrary : nil,
       let index = libraries.firstIndex(where: { $0.key == last }), index > 0 {
      libraries.insert(libraries.remove(at: index), at: 0)
    }
    return libraries
  }

  /// The catalog hosts available to the start page.
  public var startHosts: [BridgeSource] { startPageShowsRemote ? remoteHosts : [] }

  /// Opens a remembered file's folder as a library, then shows the file in Files mode by the route a search result
  /// takes. When the file has gone, the folder stays open and the reader says the file is missing.
  func openRecentFile(_ library: QuickOpenRow.Library, path: String) async {
    let rootID: UUID
    let url: URL
    switch library {
    case .local(let id):
      await openRecent(id)
      guard activeRootID == id, !isRemote, !rootUnavailable, let rootURL else { return }
      url = rootURL.appendingPathComponent(path)
      rootID = id
    case .remote(let location):
      await openQuickLibrary(location)
      rootID = RelayRemoteClient.rootID(location.source.id)
      guard remoteSource == location.source, remoteFolders?.rootPath == RemoteFolderIndex.normalize(location.path), remoteError == nil else { return }
      url = RelayRemoteClient.remoteURL(source: location.source.id, path: path)
    }
    let name = (path as NSString).lastPathComponent
    let folder = (path as NSString).deletingLastPathComponent
    let id = FavoriteRecord.makeKey(rootID: rootID, relativePath: path)
    let missing = PhotoItem(id: id, rootID: rootID, url: url, relativePath: path, folderRelativePath: folder, name: name,
                            format: .browsing(pathExtension: (name as NSString).pathExtension), fileSize: 0,
                            createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    openSearchFile(id: id, folder: folder, missing: missing)
  }

  /// Keeps the library last on show, for the start page's order.
  func rememberShownLibrary() {
    let preferences = previews.preferences.store
    guard let key = recentLibraryKey, preferences.isLoaded, preferences.value.lastLibrary != key else { return }
    try? preferences.update { $0.lastLibrary = key }
  }
}
