import RemoteHostContracts
import DocumentReview
import Foundation
import ReaderCore
import PreviewSupport

/// One recent or pinned folder as the start page lists it, with the files last read in it.
public struct StartLibrary: Sendable {
  /// The folder's row: its name, its host and path or its abbreviated path, and how it opens.
  public let row: QuickOpenRow
  public let library: QuickOpenRow.Library
  /// Its key in Task 094's recent files.
  let key: String
  /// Remembered files, last read first, as the recent files keep them (relative to a local folder, absolute on a
  /// host). A local file that no longer exists is left out.
  let files: [String]
  /// What a remembered path starts with: nothing for a local folder, the root and a slash for a remote one.
  let prefix: String
  /// When the folder was last opened; nil when it is not known.
  var opened: Date?
  var isRecent = true

  var isRemote: Bool { if case .remote = library { true } else { false } }
}

/// What the start page lists for the text in its field.
public struct StartPageContent: Sendable {
  public var rows: [QuickOpenRow] = []
  /// The first match, starting with a pinned folder when one matches.
  public var firstSelection: String?
}

public enum StartPage {
  public static let folders = 4
  public static let filesPerFolder = 2
  /// Recent Files with an empty field: two files from each folder, newest folder first, up to eight.
  public static let files = folders * filesPerFolder
  public static let hosts = 6

  /// Add Path…'s Open: a host and an absolute path.
  public static func canAddPath(_ host: HostSource?, _ path: String) -> Bool {
    host != nil && RemoteFileRules.validPath(path)
  }

  /// Recent folders newest first, this Mac's and the hosts' in one list: the folder last on show first, then by when
  /// each was last opened (a folder with no time keeps its place after those with one), and unavailable folders last.
  static func ordered(_ libraries: [StartLibrary], last: String?) -> [StartLibrary] {
    libraries.enumerated().sorted { a, b in
      func key(_ item: (offset: Int, element: StartLibrary)) -> (Int, Int, Double, Int) {
        (item.element.row.unavailable ? 1 : 0, item.element.key == last ? 0 : 1,
         -(item.element.opened?.timeIntervalSince1970 ?? -.infinity), item.offset)
      }
      return key(a) < key(b)
    }.map(\.element)
  }

  /// The folders shown before Show All Recent Folders…: the first four, with the newest folder of the other kind in
  /// the last place when the four are all on this Mac or all on hosts and the other kind exists.
  static func firstShown(_ libraries: [StartLibrary]) -> [StartLibrary] {
    var shown = Array(libraries.prefix(folders))
    if shown.count == folders, Set(shown.map(\.isRemote)).count == 1,
       let other = libraries.dropFirst(folders).first(where: { $0.isRemote != shown[0].isRemote }) {
      shown[folders - 1] = other
    }
    return shown
  }

  /// With an empty field: pinned folders, up to eight recent files, four recent folders (all when expanded)
  /// and six Recent Hosts with their count of recent paths. With text: every remembered file, folder and host that
  /// matches by Task 094's rule, best first within each section, and letters-in-order matches only while fewer than
  /// five names contain the text.
  /// `kinds` gives each file row its kind's symbol.
  public static func content(_ typed: String, libraries: [StartLibrary], hosts: [HostSource],
                             expanded: Bool, expandedHosts: Set<String> = [], kinds: KindCatalog) -> StartPageContent {
    typealias Row = QuickOpenRow
    let query = SearchMatching.Query(typed)
    var files: [Row] = []
    var position = 0
    for library in libraries {
      var taken = 0
      for path in library.files where path.hasPathPrefix(library.prefix) {
        let relative = path.droppingPathPrefix(library.prefix)
        guard !relative.isEmpty else { continue }
        if query == nil && taken == filesPerFolder { break }
        position += 1
        let name = (relative as NSString).lastPathComponent
        let prepared = SearchMatching.Candidate(name: name, path: relative)
        let rank = query.flatMap(prepared.quickRank)
        if query != nil && rank == nil { continue }
        let folder = (relative as NSString).deletingLastPathComponent
        let root = library.row.detail
        var row = Row(id: library.row.id + "\n" + path, title: name, detail: folder, section: "Recent Files",
                      symbol: kinds.facts(forName: name).symbol,
                      destination: .recentFile(library.library, path), prepared: prepared, tier: rank ?? 0)
        row.host = library.row.host
        row.lead = folder.isEmpty ? root : root == "/" ? root : root + "/"
        row.recent = position
        files.append(row)
        taken += 1
      }
    }
    if query == nil { files = Array(files.prefix(Self.files)) } else { files.sort(by: Row.order) }

    let unpinned = libraries.filter { $0.row.pinOrder == nil }
    let shown = query != nil || expanded ? unpinned : firstShown(unpinned)
    var folderRows: [Row] = []
    for (order, library) in shown.enumerated() {
      let rank = query.flatMap { library.row.prepared?.quickRank($0) }
      if query != nil && rank == nil { continue }
      var row = library.row
      row.section = "Recent Folders"
      row.tier = rank ?? 0
      row.recent = order
      folderRows.append(row)
    }
    if query != nil { folderRows.sort(by: Row.order) }
    if query == nil && unpinned.count > folders {
      folderRows.append(Row(id: "toggle-folders", title: expanded ? "Show Less" : "Show All Recent Folders…",
                            detail: "", section: "Recent Folders", symbol: "", destination: .toggleRecentFolders))
    }

    var hostRows: [Row] = []
    for source in hosts {
      let prepared = SearchMatching.Candidate(name: source.name, path: source.name)
      let rank = query.flatMap(prepared.quickRank)
      if query != nil && rank == nil { continue }
      var row = Row(id: "host:" + source.id, title: source.name, detail: "", section: "Recent Hosts",
                    symbol: "server.rack", destination: .host(source), prepared: prepared, tier: rank ?? 0)
      let paths = libraries.filter { library in
        if case .remote(let location) = library.library { return library.isRecent && location.source.id == source.id }
        return false
      }
      row.lead = paths.isEmpty ? "" : paths.count == 1 ? "1 recent path" : "\(paths.count) recent paths"
      // A host with recent paths expands to list them under it, as in the Remote Files window (Task 109).
      let open = query == nil && expandedHosts.contains(source.id)
      if !paths.isEmpty, query == nil { row.expandedHost = open }
      hostRows.append(row)
      if open {
        for library in paths {
          guard case .remote(let location) = library.library else { continue }
          var nested = Row(id: "host-path:" + source.id + "\n" + location.id.uuidString, title: location.path, detail: "",
                           section: "Recent Hosts", symbol: "arrow.turn.down.right", destination: .remote(location))
          nested.nested = true
          nested.pinOrder = library.row.pinOrder
          hostRows.append(nested)
        }
      }
      if hostRows.count(where: { !$0.nested }) == Self.hosts { break }
    }

    var result = StartPageContent()
    result.rows = pinnedRows(libraries, matching: query) + files + folderRows + hostRows
    if query != nil { result.rows = SearchMatching.quickMatches(result.rows, rank: \.tier) }
    result.firstSelection = result.rows.first?.id
    return result
  }

  static func pinnedRows(_ libraries: [StartLibrary], matching query: SearchMatching.Query?) -> [QuickOpenRow] {
    libraries.compactMap { library -> QuickOpenRow? in
      var row = library.row
      guard let order = row.pinOrder else { return nil }
      let rank = query.flatMap { row.prepared?.quickRank($0) }
      if query != nil && rank == nil { return nil }
      row.section = "Pinned Folders"
      row.tier = rank ?? 0
      row.recent = order
      return row
    }.sorted(by: QuickOpenRow.order)
  }
}

/// What Add Path…'s list shows for the text in its field and the folders listed in the folder it names.
public struct AddPathList: Sendable {
  /// The folders shown, in name order.
  public var rows: [QuickOpenRow] = []
  /// The best match for the text after the last slash; nothing while that text is empty.
  public var selection: String?
  /// What the list says when it shows no folder: "No folders" or "No matches".
  public var empty: String?
}

extension StartPage {
  /// Add Path…'s field split at its last slash: the folder the text up to it names, and the text after it. Nil when
  /// that folder is not an absolute path.
  public static func pathParts(_ text: String) -> (folder: String, name: String)? {
    guard let slash = text.lastIndex(of: "/") else { return nil }
    let folder = "/" + text[...slash].split(separator: "/").joined(separator: "/")
    guard text.hasPrefix("/"), RemoteFileRules.validPath(folder) else { return nil }
    return (folder, String(text[text.index(after: slash)...]))
  }

  /// The rows for `folders`, the folders listed in `folder`: in name order, a name beginning with a full stop only when
  /// `name` does, and narrowed by `name` with Quick Open's rule. The best match is selected; a folder whose whole name
  /// was typed always is.
  public static func pathList(_ folders: [String], folder: String, name: String) -> AddPathList {
    let query = SearchMatching.Query(name)
    var list = AddPathList()
    var best: (rank: Int, length: Int)?
    let shown = folders.filter { !$0.hasPrefix(".") || name.hasPrefix(".") }
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    for folderName in shown {
      let prepared = SearchMatching.Candidate(name: folderName, path: folderName)
      let rank = folderName == name ? -1 : query.flatMap(prepared.quickRank)
      if query != nil && rank == nil { continue }
      let path = (folder == "/" ? "/" : folder + "/") + folderName
      list.rows.append(QuickOpenRow(id: path, title: folderName, detail: "", section: "Folders", symbol: "folder",
                                    destination: .folder(path), prepared: prepared, tier: max(rank ?? 0, 0)))
      guard let rank, query != nil || rank < 0 else { continue }
      if best.map({ (rank, folderName.count) < ($0.rank, $0.length) }) ?? true {
        best = (rank, folderName.count)
        list.selection = path
      }
    }
    if list.rows.isEmpty { list.empty = shown.isEmpty ? "No folders" : "No matches" }
    return list
  }

  /// The selected folder: the one the person chose by click or ↑ ↓ while it is listed, else the best match.
  public static func pathSelection(_ list: AddPathList, chosen: String?) -> String? {
    chosen.flatMap { id in list.rows.contains { $0.id == id } ? id : nil } ?? list.selection
  }

  /// What Open and ↩ open: the selected folder, or with none the path in the field.
  public static func pathToOpen(_ text: String, selected: String?) -> String { selected ?? text }

  /// The field's text for going into a folder: its path and a closing slash.
  public static func entering(_ path: String) -> String { path == "/" ? "/" : path + "/" }

  /// The field's text for the folder enclosing the one the field names; nil at `/` and while the text names none.
  public static func enclosing(_ text: String) -> String? {
    guard let folder = pathParts(text)?.folder, folder != "/" else { return nil }
    return entering((folder as NSString).deletingLastPathComponent)
  }

  /// Whether a host's home folder may fill the field: it is empty or holds only what the sheet put there.
  public static func fillsHome(_ text: String, filled: String?) -> Bool { text.isEmpty || text == filled }

  /// Whether the field shows its hint: while its text is not an absolute path.
  public static func showsPathHint(_ text: String) -> Bool { !RemoteFileRules.validPath(text) }
}

extension LibraryStore {
  /// Whether the start page shows its title, Recent Hosts and Add Path….
  public var startPageShowsRemote: Bool { showsRemoteFolders }

  /// The recent folders on this Mac and the remote folders RelayBar's catalog offers in the start page's order (see
  /// `StartPage.ordered`), each with the files last read in it when `files` is true. Local files are checked on disk
  /// here, once each time the page asks.
  public func startLibraries(files: Bool = true) -> [StartLibrary] {
    let preferences = previews.preferences.store
    let recent = preferences.isLoaded ? preferences.value.recentFiles : [:]
    let catalog = previews.library.catalog
    let pins = folderPins
    let recentIDs = Set(recentFolders.map(\.id))
    let local = recentFolders + pinnedLocalFolders.filter { !recentIDs.contains($0.id) }
    var libraries = local.map { folder -> StartLibrary in
      let key = folder.id.uuidString
      let isRecent = recentIDs.contains(folder.id)
      let remembered = files && isRecent && folder.available ? catalog?.existingFiles(folder.id, paths: recent[key] ?? []) ?? [] : []
      let detail = folder.available ? ((folder.path ?? folder.parentPath) as NSString).abbreviatingWithTildeInPath
                                    : "Unavailable · locate folder"
      var row = QuickOpenRow(id: "recent:" + key, title: folder.name, detail: detail, section: "Recent Folders",
        symbol: folder.available ? "folder" : "folder.badge.questionmark", destination: .recent(folder.id), prepared: folder.searchName)
      row.unavailable = !folder.available
      row.pinOrder = pins.firstIndex(of: .local(folder.id))
      return StartLibrary(row: row, library: .local(folder.id), key: key, files: remembered, prefix: "", opened: folder.opened, isRecent: isRecent)
    }
    if startPageShowsRemote {
      func append(_ location: HostLocation, name: String, prepared: SearchMatching.Candidate, isRecent: Bool) {
        let root = RemoteFolderIndex.normalize(location.path)
        let key = Self.remoteRecentKey(location)
        var row = QuickOpenRow(id: "remote:" + location.id.uuidString, title: name, detail: location.path,
          section: "Recent Folders", symbol: "folder", destination: .remote(location), prepared: prepared)
        row.host = location.source.name
        row.pinOrder = pins.firstIndex(of: .remote(host: location.source.id, path: root))
        libraries.append(StartLibrary(row: row, library: .remote(location), key: key, files: files && isRecent ? recent[key] ?? [] : [],
                                      prefix: root == "/" ? "/" : root + "/", opened: remoteOpened[location.id], isRecent: isRecent))
      }
      for (location, name, prepared) in quickLocations {
        append(location, name: name, prepared: prepared, isRecent: true)
      }
      let listed = Set(libraries.compactMap(\.row.pinOrder))
      for (index, pin) in pins.enumerated() where !listed.contains(index) {
        guard case .remote(let host, let path) = pin, let source = remoteHosts.first(where: { $0.id == host }),
              RemoteFileRules.validPath(path), !ReaderReservedNames.isReserved(path: path) else { continue }
        let name = (path as NSString).lastPathComponent
        let location = HostLocation(id: RelayRemoteClient.rootID(host + ":" + path), source: source, path: path)
        append(location, name: name, prepared: .init(name: name, path: name), isRecent: false)
      }
    }
    return StartPage.ordered(libraries, last: preferences.isLoaded ? preferences.value.lastLibrary : nil)
  }

  /// Add Path…: the home folder of a saved host.
  public func hostHome(_ source: HostSource) async throws -> String {
    try await previews.connectLibrary().home(source)
  }

  /// Add Path… opens while the catalog answers, with no hosts too: its Add Host… adds the first.
  public var canAddPath: Bool { !isClosing && showsRemoteFolders && remoteCatalogError == nil }

  /// Add Path…, from the start page, File ▸ Add Path… or the folder's menu: the same sheet over whatever is on show,
  /// which stays until a path opens (Task 109). `host` is chosen first.
  public func presentAddPath(host: HostSource? = nil) {
    guard canAddPath, addPathRequest == nil else { return }
    addPathRequest = AddPathRequest(host: host)
    // With a folder on show the catalog may not have been read yet; the sheet's host list follows it.
    if remoteHosts.isEmpty { _ = try? presentation.task { [self] in await refreshRemoteLocations() } }
  }

  /// Add Path…: the names of the folders in `path` on a host, as the reader's own listing of it calls folders.
  public func hostFolders(_ source: HostSource, path: String) async throws -> [String] {
    try await previews.connectLibrary().folders(source, path: path)
  }

  /// Opens a remembered file's folder as a library, then shows the file in Files mode by the route a search result
  /// takes. When the file has gone, the folder stays open and the reader says the file is missing.
  /// With `opening` false the folder is already open, kept behind the start page, and only the file is shown.
  func openRecentFile(_ library: QuickOpenRow.Library, path: String, opening: Bool = true) async {
    let rootID: UUID
    let url: URL
    switch library {
    case .local(let id):
      if opening { await openRecent(id) }
      guard activeRootID == id, !isRemote, !rootUnavailable, let rootURL else { return }
      url = rootURL.appendingPathComponent(path)
      rootID = id
    case .remote(let location):
      if opening { await openQuickLibrary(location) }
      rootID = RelayRemoteClient.rootID(location.source.id)
      guard remoteSource == location.source, remoteFolders?.rootPath == RemoteFolderIndex.normalize(location.path), remoteError == nil else { return }
      url = RelayRemoteClient.remoteURL(source: location.source.id, path: path)
    }
    let name = (path as NSString).lastPathComponent
    let folder = (path as NSString).deletingLastPathComponent
    let id = FavoriteRecord.makeKey(rootID: rootID, relativePath: path)
    let missing = PhotoItem(id: id, rootID: rootID, url: url, relativePath: path, folderRelativePath: folder, name: name,
                            kind: previews.kinds.facts(forName: name), fileSize: 0,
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

/// Add Path…'s sheet as asked for: the host it shows first, if any.
public struct AddPathRequest: Identifiable, Equatable {
  public let id = UUID()
  public let host: HostSource?
  public init(host: HostSource?) { self.host = host }
}
