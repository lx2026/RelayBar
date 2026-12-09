import AppKit
import RemoteFileProtocol
import Foundation
import PreviewSupport
import ReaderCore
import UniformTypeIdentifiers

/// An upload or a download, as the operation strip shows it.
public struct FileTransfer: Equatable, Sendable {
  public enum Kind: Sendable { case upload, download }
  public enum Phase: Equatable, Sendable { case running, cancelling, failed(String) }
  public let kind: Kind
  /// The file or folder being copied.
  public let name: String
  public var progress: RemoteTransferProgress
  public var phase: Phase
  public init(kind: Kind, name: String, progress: RemoteTransferProgress, phase: Phase = .running) {
    self.kind = kind; self.name = name; self.progress = progress; self.phase = phase
  }
  /// The words a transfer shows while it runs and when it ends.
  public var title: String {
    switch (kind, phase) {
    case (.upload, .running): "Uploading \(name)"
    case (.download, .running): "Downloading \(name)"
    case (_, .cancelling): "Canceling \(name)"
    case (.upload, .failed): "Couldn’t upload \(name)"
    case (.download, .failed): "Couldn’t download \(name)"
    }
  }
  /// "n% · x of y" in bytes, or what has arrived so far when a folder has no total.
  public var bytes: String { Self.describe(progress.completed, of: progress.total) }
  /// How far a copy has got, as the Remote Files window said it (Task 109): the percentage, held at 99 until the copy
  /// ends, then the bytes.
  public static func describe(_ completed: Int64, of total: Int64?) -> String {
    TransferProgress.describe(completed, of: total)
  }
  public var failure: String? { if case .failed(let message) = phase { return message }; return nil }
}

/// The panels and alerts behind the reader's file commands. Each returns nil, or false, when the person cancels.
@MainActor
public struct ReaderPanels {
  /// Upload…: one regular file, no folders.
  public var chooseUploadFile: @MainActor () -> URL?
  /// Upload… onto a remote file of the same name.
  public var confirmUploadReplacement: @MainActor (_ name: String) -> Bool
  /// Download Folder…: a parent folder, then the replace alert when the folder is already there. Returns the copy's
  /// own place.
  public var chooseFolderDownload: @MainActor (_ name: String) -> URL?
  /// Export Exact Copy… of one file.
  public var chooseExportFile: @MainActor (_ photo: PhotoItem) -> URL?
  /// Export Exact Copy… of a file with its companions: a folder.
  public var chooseExportFolder: @MainActor (_ photo: PhotoItem) -> URL?
  /// Export Exact Copy… into a folder that already has some of the files.
  public var confirmExportReplacement: @MainActor (_ names: [String]) -> Bool
  /// The question a file action asks before it goes on, as the replace alerts ask: a warning with the action's own
  /// button first, drawn as destructive for a destructive action, and Cancel. Unless given, it answers no without
  /// showing anything, as a test's panels do.
  public var confirmAction: @MainActor (_ question: ActionConfirmation) -> Bool

  public init(chooseUploadFile: @escaping @MainActor () -> URL?,
              confirmUploadReplacement: @escaping @MainActor (String) -> Bool,
              chooseFolderDownload: @escaping @MainActor (String) -> URL?,
              chooseExportFile: @escaping @MainActor (PhotoItem) -> URL?,
              chooseExportFolder: @escaping @MainActor (PhotoItem) -> URL?,
              confirmExportReplacement: @escaping @MainActor ([String]) -> Bool,
              confirmAction: @escaping @MainActor (ActionConfirmation) -> Bool = { _ in false }) {
    self.chooseUploadFile = chooseUploadFile; self.confirmUploadReplacement = confirmUploadReplacement
    self.chooseFolderDownload = chooseFolderDownload; self.chooseExportFile = chooseExportFile
    self.chooseExportFolder = chooseExportFolder; self.confirmExportReplacement = confirmExportReplacement
    self.confirmAction = confirmAction
  }

  /// The upload and download panels, the replace alerts and the export panels.
  public static var live: ReaderPanels {
    ReaderPanels(chooseUploadFile: {
      let panel = NSOpenPanel()
      panel.title = "Choose a file to upload"
      panel.prompt = "Choose"
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.resolvesAliases = true
      panel.allowsMultipleSelection = false
      return panel.runModal() == .OK ? panel.url : nil
    }, confirmUploadReplacement: { name in
      let alert = NSAlert()
      alert.messageText = "Replace “\(name)” on the remote server?"
      alert.informativeText = "RelayBar stages the complete upload before replacing this named item. "
        + "Another remote client can still change that name during the final check."
      alert.alertStyle = .warning
      alert.addButton(withTitle: "Replace")
      alert.addButton(withTitle: "Cancel")
      return alert.runModal() == .alertFirstButtonReturn
    }, chooseFolderDownload: { name in
      let panel = NSOpenPanel()
      panel.title = "Choose where to download \(name)"
      panel.prompt = "Choose"
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.canCreateDirectories = true
      panel.allowsMultipleSelection = false
      guard panel.runModal() == .OK, let parent = panel.url else { return nil }
      let destination = parent.appendingPathComponent(name, isDirectory: true)
      if FileManager.default.fileExists(atPath: destination.path) {
        let alert = NSAlert()
        alert.messageText = "Replace “\(name)”?"
        alert.informativeText = "RelayBar will keep the existing folder until the new download finishes."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
      }
      return destination
    }, chooseExportFile: { photo in
      let panel = NSSavePanel()
      panel.title = "Export"
      panel.prompt = "Export"
      panel.nameFieldStringValue = photo.name
      panel.canCreateDirectories = true
      panel.isExtensionHidden = false
      panel.allowedContentTypes = [UTType(filenameExtension: (photo.name as NSString).pathExtension) ?? .data]
      return panel.runModal() == .OK ? panel.url : nil
    }, chooseExportFolder: { photo in
      let panel = NSOpenPanel()
      panel.title = "Export"
      panel.message = "Includes \(photo.companions.count) companion files."
      panel.canChooseDirectories = true; panel.canChooseFiles = false
      panel.canCreateDirectories = true; panel.prompt = "Export Here"
      return panel.runModal() == .OK ? panel.url : nil
    }, confirmExportReplacement: { names in
      let alert = NSAlert()
      alert.messageText = "Replace exported files?"
      alert.informativeText = "These files and all their metadata will be replaced:\n" + names.joined(separator: "\n")
      alert.addButton(withTitle: "Replace"); alert.addButton(withTitle: "Cancel")
      return alert.runModal() == .alertFirstButtonReturn
    }, confirmAction: { question in
      let alert = NSAlert()
      alert.messageText = question.title
      alert.informativeText = [question.subject, question.message].filter { !$0.isEmpty }.joined(separator: "\n")
      alert.alertStyle = .warning
      alert.addButton(withTitle: question.confirm).hasDestructiveAction = question.isDestructive
      alert.addButton(withTitle: "Cancel")
      return alert.runModal() == .alertFirstButtonReturn
    })
  }
}

extension LibraryStore {
  // MARK: Transfers

  /// The remote folder on show: where Upload… puts a file and what Download Folder… copies.
  public var transferFolder: String? {
    guard isRemote, let tree = remoteFolders else { return nil }
    let folder = selectedFolderPath.isEmpty ? remotePath : selectedFolderPath
    return RemoteFolderIndex.contains(folder, in: tree.rootPath) ? folder : nil
  }
  private var canTransfer: Bool { canTransferNow && transferFolder != nil }
  private var canTransferNow: Bool {
    !isClosing && isRemote && hasRemoteAuthority && previews.files.canRemoteTransfer
      && !isScanning && !isFileOperation && !isExporting && filter != .archive && !showsOpenChooser
  }
  /// Download Folder… on a folder row of the tree, which need not be the folder on show (Task 109).
  public func canDownloadFolder(at folder: String) -> Bool {
    guard canTransferNow, let tree = remoteFolders else { return false }
    return folder != "/" && RemoteFolderIndex.contains(folder, in: tree.rootPath)
  }
  /// Upload…, for the remote folder on show. Absent for a folder on this Mac.
  public var canUpload: Bool { canTransfer }
  /// Download Folder…, for the remote folder on show, unless it is the host's root.
  public var canDownloadFolder: Bool { canTransfer && transferFolder != "/" }

  /// Upload…: one file chosen on this Mac goes into the folder on show. A file of the same name is replaced only
  /// after the window's confirmation; a folder of that name is never replaced.
  public func uploadFile() {
    guard canUpload, let file = panels.chooseUploadFile() else { return }
    upload(file)
  }

  func upload(_ file: URL) {
    guard canUpload, let source = remoteSource, let folder = transferFolder, let tree = remoteFolders else { return }
    let name = file.lastPathComponent
    if tree.nodes[folder]?.children.contains(where: { ($0 as NSString).lastPathComponent == name }) == true {
      errorMessage = "RelayBar will not replace a remote folder or symbolic link."
      return
    }
    var replacing = false
    if tree.files(at: folder).contains(where: { $0.name == name }) {
      guard panels.confirmUploadReplacement(name) else { return }
      replacing = true
    }
    startUpload(file, source: source, folder: folder, replacing: replacing)
  }

  private func startUpload(_ file: URL, source: HostSource, folder: String, replacing: Bool) {
    guard let feature = previews.files.remoteTransfers else { return }
    let name = file.lastPathComponent
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    runTransfer(FileTransfer(kind: .upload, name: name, progress: RemoteTransferProgress(completed: 0, total: size)),
      retry: { [weak self] reason in
        guard let self else { return }
        guard remoteSource == source, remoteFolders != nil else {
          errorMessage = "Return to the original remote folder and choose Upload again."
          return
        }
        // Someone made a file of that name meanwhile: the window asked before replacing it, and so does Retry.
        var replacing = replacing
        if reason == .uploadConflict, !replacing {
          guard panels.confirmUploadReplacement(name) else { return }
          replacing = true
        }
        startUpload(file, source: source, folder: folder, replacing: replacing)
      },
      work: { progress in try await feature.upload(file, source: source, folder: folder, replacing: replacing, progress: progress) },
      done: { [weak self] in await self?.showUploaded(name, source: source, folder: folder) })
  }

  /// After an upload: the folder is listed again and the file selected.
  private func showUploaded(_ name: String, source: HostSource, folder: String) async {
    guard !isClosing, remoteSource == source, let tree = remoteFolders else { return }
    tree.invalidate(folder)
    do {
      let result = try await tree.load(folder)
      guard !isClosing, remoteSource == source, remoteFolders === tree else { return }
      installDirectory(folder, result)
    } catch { errorMessage = error.localizedDescription }
    let path = (folder == "/" ? "" : folder) + "/" + name
    if let item = photos.first(where: { $0.relativePath == path }) ?? files(in: folder).first(where: { $0.relativePath == path }) {
      selectFile(item)
    }
    showNotice("Uploaded \(name)")
  }

  /// Download Folder…: the folder on show, copied whole to a place chosen on this Mac.
  public func downloadFolder(_ chosen: String? = nil) {
    guard chosen.map(canDownloadFolder(at:)) ?? canDownloadFolder, let source = remoteSource,
          let folder = chosen ?? transferFolder, let feature = previews.files.remoteTransfers else { return }
    let name = (folder as NSString).lastPathComponent
    guard let destination = panels.chooseFolderDownload(name) else { return }
    download(FileTransfer(kind: .download, name: name, progress: RemoteTransferProgress(completed: 0, total: nil)),
             files: [(folder, destination, nil)], directory: true, source: source, feature: feature,
             notice: "Downloaded \(name)", reveal: destination)
  }

  /// Export Exact Copy… of a remote file: copied straight from the host to the chosen place, whatever its size.
  /// With its companions, into a chosen folder.
  func exportRemote(_ photo: PhotoItem) {
    guard canExport, let remote = photo.remote, let feature = previews.files.remoteTransfers else { return }
    let members = [remote.entry] + remote.companions
    let files: [(String, URL, Int64?)]
    let notice: String
    let reveal: URL
    if members.count == 1 {
      guard let url = panels.chooseExportFile(photo) else { return }
      files = [(remote.entry.path, url, remote.entry.size)]
      notice = "Exported exact copy to \(url.lastPathComponent)"
      reveal = url
    } else {
      guard let folder = panels.chooseExportFolder(photo) else { return }
      let existing = members.map(\.name).filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
      if !existing.isEmpty, !panels.confirmExportReplacement(existing) { return }
      files = members.map { ($0.path, folder.appendingPathComponent($0.name), $0.size) }
      notice = "Exported to \(folder.lastPathComponent)"
      reveal = folder
    }
    let total = files.reduce(Int64(0)) { $0 + ($1.2 ?? 0) }
    download(FileTransfer(kind: .download, name: photo.name, progress: RemoteTransferProgress(completed: 0, total: total)),
             files: files, directory: false, source: remote.source, feature: feature, notice: notice, reveal: reveal)
  }

  /// Copies each file in turn; the strip counts the bytes of all of them.
  private func download(_ transfer: FileTransfer, files: [(path: String, destination: URL, size: Int64?)], directory: Bool,
                        source: HostSource, feature: ReaderRemoteTransfersFeature, notice: String, reveal: URL) {
    runTransfer(transfer, retry: { [weak self] _ in
      self?.download(transfer, files: files, directory: directory, source: source, feature: feature, notice: notice,
                     reveal: reveal)
    }, work: { progress in
      var before: Int64 = 0
      for file in files {
        let offset = before
        try await feature.download(source: source, path: file.path, directory: directory, to: file.destination) { step in
          progress(RemoteTransferProgress(completed: offset + step.completed, total: transfer.progress.total))
        }
        before += file.size ?? 0
      }
    }, done: { [weak self] in self?.showNotice(notice, reveal: reveal) })
  }

  /// Runs one transfer behind the strip: its bytes while it runs; on success `done`; on Cancel the strip goes and
  /// the notice says so; on failure the strip stays with the reason, Retry and Dismiss.
  private func runTransfer(_ value: FileTransfer, retry: @escaping @MainActor (HostError.Reason?) -> Void,
                           work: @escaping @MainActor (_ progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void,
                           done: @escaping @MainActor () async -> Void) {
    let id = UUID()
    transferID = id; transfer = value; transferRetry = nil
    isFileOperation = true
    let report: @Sendable (RemoteTransferProgress) -> Void = { [weak self] progress in
      Task { @MainActor in self?.transferProgressed(id, progress) }
    }
    transferTask = try? presentation.task { [weak self] in
      do {
        try await work(report)
        guard let self, transferID == id else { return }
        isFileOperation = false; transfer = nil; transferRetry = nil; transferTask = nil
        if !isClosing { await done() }
      } catch {
        guard let self, transferID == id else { return }
        isFileOperation = false; transferTask = nil
        let cancelled = transfer?.phase == .cancelling || error is CancellationError
        if isClosing || cancelled {
          transfer = nil; transferRetry = nil
          if !isClosing { showNotice("Canceled \(value.name)") }
        } else {
          transfer?.phase = .failed(error.localizedDescription)
          let reason = (error as? HostError)?.reason
          transferRetry = { retry(reason) }
        }
      }
    }
    if transferTask == nil { isFileOperation = false; transfer = nil; transferRetry = nil }
  }

  private func transferProgressed(_ id: UUID, _ progress: RemoteTransferProgress) {
    guard transferID == id, transfer?.phase == .running else { return }
    transfer?.progress = RemoteTransferProgress(completed: max(progress.completed, transfer?.progress.completed ?? 0),
                                                total: progress.total ?? transfer?.progress.total)
  }

  /// Cancel, in the strip: the transfer stops and leaves nothing behind.
  public func cancelTransfer() {
    guard transfer?.phase == .running else { return }
    transfer?.phase = .cancelling
    transferTask?.cancel()
  }

  /// Retry, in the strip after a failure.
  public func retryTransfer() {
    guard transfer?.failure != nil, let retry = transferRetry else { return }
    transfer = nil; transferRetry = nil
    retry()
  }

  /// Dismiss, in the strip after a failure.
  public func dismissTransfer() {
    guard transfer?.failure != nil else { return }
    transfer = nil; transferRetry = nil
  }

  /// Where the reader stops showing a file at its limit, it offers Export Exact Copy… instead.
  public func exceedsViewingLimit(_ photo: PhotoItem) -> Bool {
    guard photo.remote != nil else { return false }
    switch photo.viewer {
    case .video: return photo.fileSize > Int64(PreviewLimits.video)
    case .page: return photo.fileSize > Int64(documentRenderer.documentLimit)
    case .pdf:
      guard previews.showsPDF(photo) else { return photo.fileSize > Int64(documentRenderer.documentLimit) }
      return photo.fileSize > (previews.maximumBytes("pdf") ?? Int64(PreviewLimits.pdf))
    case .image: return false
    }
  }

  // MARK: Hosts

  /// Add SSH Host, from Add Path…: RelayBar checks and saves the host; the catalog is read again.
  public func addHost(name: String, sshHost: String) async throws -> HostSource {
    let feature = try await previews.connectLibrary()
    let source = try await feature.addHost(name: name, sshHost: sshHost)
    await refreshRemoteLocations()
    return source
  }

  /// Remove Saved Host…, on the start page's host rows.
  public func removeHost(_ source: HostSource) async {
    do {
      let feature = try await previews.connectLibrary()
      try await feature.removeHost(source)
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// Remove from Recents on a remote folder: RelayBar's history loses it, and so do the files the reader
  /// remembers reading there.
  public func removeRemoteRecent(_ location: HostLocation) async {
    do {
      let feature = try await previews.connectLibrary()
      try await feature.removeRecent(location)
      forgetRemoteFiles { $0 == Self.remoteRecentKey(location) }
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// Clear Recent Locations: RelayBar's history of remote folders is emptied with the files remembered in them.
  /// Saved hosts and folders on this Mac stay.
  public func clearRemoteRecents() async {
    do {
      let feature = try await previews.connectLibrary()
      let keys = Set(remoteLocations.map(Self.remoteRecentKey))
      try await feature.clearRecents()
      forgetRemoteFiles { keys.contains($0) }
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// The key Task 094's recent files use for a remote folder.
  static func remoteRecentKey(_ location: HostLocation) -> String {
    RelayRemoteClient.rootID(location.source.id).uuidString + ":" + RemoteFolderIndex.normalize(location.path)
  }

  private func forgetRemoteFiles(_ matches: (String) -> Bool) {
    let preferences = previews.preferences.store
    guard preferences.isLoaded, preferences.value.recentFiles.keys.contains(where: matches) else { return }
    do { try preferences.update { $0.recentFiles = $0.recentFiles.filter { !matches($0.key) } } }
    catch { errorMessage = error.localizedDescription }
  }
}
