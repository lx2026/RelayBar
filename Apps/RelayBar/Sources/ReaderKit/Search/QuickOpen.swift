import RemoteHostContracts
import DocumentReview
import Foundation
import ReaderCore
import PreviewSupport

public struct QuickOpenRow: Identifiable, Sendable {
  /// A library that is not on show: a recent folder on this Mac or a remote folder RelayBar offers.
  public enum Library: Hashable, Sendable { case local(UUID), remote(HostLocation) }
  public enum Destination: Sendable {
    case file(String), folder(String), recent(UUID), remote(HostLocation), choose
    /// A remembered file of a library that is not on show, by the path Task 094's recent files keep.
    case recentFile(Library, String)
    /// A host from RelayBar's catalog; the start page offers Add Path… for it.
    case host(HostSource), toggleRecentFolders
  }
  public let id: String
  public let title: String
  /// The part of the row's place that typing matches: a file's folder below its library, or a folder's path.
  public let detail: String
  public internal(set) var section: String
  public let symbol: String
  public let destination: Destination
  public internal(set) var prepared: SearchMatching.Candidate?
  public internal(set) var tier = 0
  var recent = Int.max
  var time = -Double.infinity
  /// The host the row's place is on, shown before the rest of it.
  public internal(set) var host: String?
  /// The start of the row's place that typing does not match, shown before `detail`: a file's library, or a host's
  /// count of recent paths.
  public internal(set) var lead = ""
  /// A recent folder that cannot be found, shown dimmed.
  public internal(set) var unavailable = false
  /// A host row with recent paths: whether they are listed under it. Nil when it has none (Task 109).
  public internal(set) var expandedHost: Bool?
  /// One of a host's recent paths, listed under its row.
  public internal(set) var nested = false

  /// Where the row's file or folder is, as shown after its name.
  public var place: String { lead + detail }
  /// What VoiceOver reads for the row: its name, then its host and place.
  public var spokenLabel: String {
    ([title, host, place.isEmpty ? nil : place] as [String?]).compactMap { $0 }.joined(separator: ", ")
  }

  static func order(_ a: Self, _ b: Self) -> Bool {
    SearchMatching.order(tier: a.tier, recent: a.recent, title: a.title, modified: a.time, path: a.id) <
      SearchMatching.order(tier: b.tier, recent: b.recent, title: b.title, modified: b.time, path: b.id)
  }
}

struct QuickName: Hashable, Sendable {
  let path: String
  let name: String
  let prepared: SearchMatching.Candidate
  init(_ path: String) {
    self.path = path
    name = (path as NSString).lastPathComponent
    prepared = .init(name: name, path: path)
  }
}

extension LibraryStore {
  var recentLibraryKey: String? {
    guard let id = activeRootID?.uuidString else { return nil }
    return remoteFolders.map { id + ":" + $0.rootPath } ?? id
  }

  func rememberQuickFile(_ photo: PhotoItem) {
    let preferences = previews.preferences.store
    guard let key = recentLibraryKey, preferences.isLoaded, photo.companionOwnerID == nil,
          preferences.value.recentFiles[key]?.first != photo.relativePath else { return }
    do {
      try preferences.update {
        let others = ($0.recentFiles[key] ?? []).filter { $0 != photo.relativePath }
        $0.recentFiles[key] = [photo.relativePath] + others.prefix(19)
      }
    } catch { errorMessage = error.localizedDescription }
  }

  func invalidateQuickNames() {
    namesRefresh += 1
    namesRequest = UUID()
    hostNames = nil
    namesIssue = nil
    fetchingNames = false
    namesRevision += 1
  }

  public func prepareQuickOpen(now: Date = Date()) async {
    guard isRemote else { requestLibraryScan(); return }
    guard let grant = remoteFolders?.reviewLibrary,
          let feature = previews.remoteLibrary.feature else { return }
    if let cache = hostNames, cache.grant == grant.id, now.timeIntervalSince(cache.time) < 300 { return }
    let token = UUID()
    namesRequest = token
    fetchingNames = true
    namesIssue = nil
    defer { if namesRequest == token { fetchingNames = false } }
    do {
      let index = try await feature.names(grant)
      let names = try await FileListSearch.offMain { (index.files.map(QuickName.init), index.folders.map(QuickName.init), Set(index.files)) }
      guard !Task.isCancelled, namesRequest == token, remoteFolders?.reviewLibrary == grant else { return }
      hostNames = (grant.id, now, index, names.0, names.1, names.2)
      namesRevision += 1
    } catch {
      if !Task.isCancelled, namesRequest == token { namesIssue = error.localizedDescription }
    }
  }

  /// The overlay owns this wait. Closing it releases the task and leaves the session cache available.
  public func maintainQuickIndex() async {
    repeat {
      await prepareQuickOpen()
      guard !Task.isCancelled, namesIssue == nil, let cache = hostNames,
            cache.grant == remoteFolders?.reviewLibrary?.id else { return }
      let remaining = max(0, cache.time.addingTimeInterval(300).timeIntervalSinceNow)
      do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
    } while showsOpenChooser
  }

  public var quickOpenStatus: String? {
    if isRemote {
      guard let grant = remoteFolders?.reviewLibrary else { return nil }
      if fetchingNames { return "Indexing host…" }
      return namesIssue ?? (hostNames?.grant == grant.id ? hostNames?.index.notice : nil)
    }
    if libraryScan.isScanning { return "Indexing… \(libraryScan.files.formatted()) files" }
    let notice = searchSummary.notices.joined(separator: " ")
    return notice.isEmpty ? nil : notice
  }

  public func quickOpenRows(_ typed: String) async throws -> [QuickOpenRow] {
    try await quickOpenRows(typed, files: searchFiles())
  }

  func quickOpenRows(_ typed: String, files: FileListSearch.Files) async throws -> [QuickOpenRow] {
    let query = SearchMatching.Query(typed)
    let localRoot = rootURL
    let cache = hostNames.flatMap { $0.grant == remoteFolders?.reviewLibrary?.id ? $0 : nil }
    let host = cache?.index
    let relisted = cache.flatMap { remoteFolders?.listed(since: $0.time) } ?? []
    let recent = recentLibraryKey.flatMap { previews.preferences.store.value.recentFiles[$0] } ?? []
    let history = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
    let recentLibraries = startLibraries(files: false).map(\.row)
    let remote = remoteFolders
    let remoteNodes = remote?.nodes
    let localChildren = localFolders?.results.values.flatMap { $0.rootFolder.children.map(\.quickName) } ?? []
    let preparedFolders = scanIndex.quickFolders
    let available = isSearchAvailable
    let kinds = previews.kinds
    return try await FileListSearch.offMain {
      typealias Row = QuickOpenRow
      var fileRows: [Row] = [], folderRows: [Row] = [], libraries: [Row] = []
      let prefix = files.root.isEmpty ? "" : files.root == "/" ? "/" : files.root + "/"
      let foldedPrefix = SearchMatching.fold(prefix)
      typealias Order = (Int, Int, Int, Double, String)
      var fileCutoff: Order?, folderCutoff: Order?
      // Keyed by `String`, not by byte: a row's id, the palette's selection and the store's file ids take two Unicode
      // spellings of one path as one, so offering both would list two rows with one id and open the first for either.
      // Until a file's identity is byte-exact everywhere, the first listed stands for both, as before item 10.
      var seen = Set<String>()
      func add(_ path: String, name: String, prepared: SearchMatching.Candidate, rank: Int?, folder: Bool, time: Double) {
        if query != nil && rank == nil { return }
        guard !path.isEmpty, seen.insert(path).inserted else { return }
        let full = prefix + path
        let visited = history[full] ?? Int.max
        if query == nil {
          if folder || visited == Int.max { return }
          if let localRoot, !FileManager.default.fileExists(atPath: localRoot.appendingPathComponent(path).path) { return }
        }
        let cutoff = folder ? folderCutoff : fileCutoff
        if let cutoff, (rank ?? 0) > cutoff.0 { return }
        let id = "item:" + full
        if let cutoff, SearchMatching.order(tier: rank ?? 0, recent: visited, title: name,
                                           modified: time, path: id) >= cutoff { return }
        let parent = (path as NSString).deletingLastPathComponent

        let row = Row(id: id, title: name, detail: parent, section: folder ? "Folders" : query == nil ? "Recent files" : "Files",
          symbol: folder ? "folder" : kinds.facts(forName: name).symbol,
          destination: folder ? .folder(full) : .file(full), prepared: prepared, tier: rank ?? 0, recent: visited, time: time)
        func retain(_ row: Row, in rows: inout [Row], cutoff: inout Order?) {
          rows.append(row)
          if rows.count == 100 {
            rows = Array(rows.sorted(by: Row.order).prefix(50))
            let last = rows[49]
            cutoff = SearchMatching.order(tier: last.tier, recent: last.recent, title: last.title,
                                          modified: last.time, path: last.id)
          }
        }
        if folder { retain(row, in: &folderRows, cutoff: &folderCutoff) }
        else { retain(row, in: &fileRows, cutoff: &fileCutoff) }
      }
      if available {
        let indexed = cache.flatMap { $0.index.notice == nil ? $0.paths : nil }
        var allowedFolders: [PathKey: Bool] = [:]
        for list in files.lists {
          for (index, photo) in list.enumerated() {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            let prepared = photo.searchName.below(foldedPrefix: foldedPrefix)
            let rank = query.flatMap(prepared.quickRank)
            if query != nil && rank == nil { continue }
            guard photo.archiveID == nil, photo.companionOwnerID == nil, photo.rootID == files.rootID,
                  !photo.name.hasPrefix("."), photo.relativePath.hasPathPrefix(prefix) else { continue }
            let path = prefix.isEmpty ? photo.relativePath : photo.relativePath.droppingPathPrefix(prefix)
            if query == nil && history[photo.relativePath] == nil { continue }
            let folder = photo.folderRelativePath
            if allowedFolders[folder.pathKey] == nil {
              allowedFolders[folder.pathKey] = FileListSearch.folder(folder, root: files.root, prefix: prefix, skipped: files.skipped) != nil
            }
            guard allowedFolders[folder.pathKey] == true else { continue }
            if let indexed, !indexed.contains(path), !relisted.contains(folder) { continue }
            add(path, name: photo.name, prepared: prepared, rank: rank, folder: false,
                time: ChangeTracking.modificationDate(of: photo)?.timeIntervalSince1970 ?? -.infinity)
          }
        }
        if let host, let cache {
          for (item, modified) in zip(cache.files, host.modified) {
            try Task.checkCancellation()
            if !relisted.isEmpty && relisted.contains(((prefix + item.path) as NSString).deletingLastPathComponent) { continue }
            add(item.path, name: item.name, prepared: item.prepared, rank: query.flatMap(item.prepared.quickRank), folder: false, time: modified)
          }
          for item in cache.folders {
            add(item.path, name: item.name, prepared: item.prepared, rank: query.flatMap(item.prepared.quickRank), folder: true, time: 0)
          }
        }
        if let query {
          let listed = remoteNodes.map { $0.values.map(\.quickName) } ?? Array(preparedFolders.values)
          for item in listed + localChildren where item.path.hasPathPrefix(prefix) {
            let full = item.path
            let path = prefix.isEmpty ? full : full.droppingPathPrefix(prefix)
            let prepared = item.prepared.below(foldedPrefix: foldedPrefix)
            guard let rank = prepared.quickRank(query), !files.skipped.contains(path),
                  !path.pathParts().contains(where: { $0.hasPrefix(".") || SkippedFolders.contains($0) }) else { continue }
            add(path, name: item.name, prepared: prepared, rank: rank, folder: true, time: 0)
          }
        }
      }
      // The start page's folder rows in its order: newest first, this Mac's and hosts' together, unavailable last.
      for (order, var row) in recentLibraries.enumerated() {
        let rank = query.flatMap { row.prepared?.quickRank($0) }
        if query != nil && rank == nil { continue }
        row.section = query == nil ? "Folders" : "Libraries"
        row.tier = rank ?? 0
        row.recent = order
        libraries.append(row)
      }
      if query != nil { libraries.sort(by: Row.order) }
      var rows = Array(fileRows.sorted(by: Row.order).prefix(query == nil ? 10 : 50))
      rows += folderRows.sorted(by: Row.order).prefix(50)
      rows += libraries.prefix(50)
      if query == nil {
        rows.append(Row(id: "choose", title: "Choose Folder…", detail: "", section: "Actions", symbol: "folder.badge.plus", destination: .choose))
        return rows
      }
      return SearchMatching.quickMatches(rows, rank: \.tier)
    }
  }

  @discardableResult public func openQuickRow(_ row: QuickOpenRow) -> Task<Void, Never>? {
    showsOpenChooser = false
    // The folder kept behind the start page comes back as it was left; its remembered files open in it.
    switch row.destination {
    case .recent(let id) where isCoveredLibrary(.local(id)): startPageCoversLibrary = false; return nil
    case .remote(let location) where isCoveredLibrary(.remote(location)): startPageCoversLibrary = false; return nil
    case .recentFile(let library, let path) where isCoveredLibrary(library):
      startPageCoversLibrary = false
      return try? presentation.task { [self] in await openRecentFile(library, path: path, opening: false) }
    default: break
    }
    switch row.destination {
    case .file(let path):
      guard let root = activeRootID else { return nil }
      clearSearch()
      openSearchFile(id: FavoriteRecord.makeKey(rootID: root, relativePath: path), folder: (path as NSString).deletingLastPathComponent)
    case .folder(let path): clearSearch(); selectFolder(path)
    case .recent(let id): return try? presentation.task { [self] in await openRecent(id) }
    case .remote(let location): return try? presentation.task { [self] in await openQuickLibrary(location) }
    case .choose: presentOpenPanel()
    case .recentFile(let library, let path):
      return try? presentation.task { [self] in await openRecentFile(library, path: path) }
    case .host, .toggleRecentFolders: break
    }
    return nil
  }
}
