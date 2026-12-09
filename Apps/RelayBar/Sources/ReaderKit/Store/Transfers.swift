import AppKit
import RemoteHostContracts
import Combine
import Composition
import Foundation
import PreviewSupport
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

  public init(chooseUploadFile: @escaping @MainActor () -> URL?,
              confirmUploadReplacement: @escaping @MainActor (String) -> Bool,
              chooseFolderDownload: @escaping @MainActor (String) -> URL?,
              chooseExportFile: @escaping @MainActor (PhotoItem) -> URL?,
              chooseExportFolder: @escaping @MainActor (PhotoItem) -> URL?,
              confirmExportReplacement: @escaping @MainActor ([String]) -> Bool) {
    self.chooseUploadFile = chooseUploadFile; self.confirmUploadReplacement = confirmUploadReplacement
    self.chooseFolderDownload = chooseFolderDownload; self.chooseExportFile = chooseExportFile
    self.chooseExportFolder = chooseExportFolder; self.confirmExportReplacement = confirmExportReplacement
  }

  /// The upload and download panels, the replace alerts and the export panels. In a test process each is refused
  /// before anything reaches the screen (`ScreenEffectRefusals`): it answers as a person who cancelled, and the
  /// refusal is recorded, so a test that forgot to give its own answers can never put a panel on the screen.
  public static var live: ReaderPanels {
    ReaderPanels(chooseUploadFile: {
      guard ScreenEffectRefusals.allows("NSOpenPanel: Choose a file to upload") else { return nil }
      let panel = NSOpenPanel()
      panel.title = "Choose a file to upload"
      panel.prompt = "Choose"
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.resolvesAliases = true
      panel.allowsMultipleSelection = false
      return panel.runModal() == .OK ? panel.url : nil
    }, confirmUploadReplacement: { name in
      guard ScreenEffectRefusals.allows("NSAlert: Replace “\(name)” on the remote server?") else { return false }
      let alert = NSAlert()
      alert.messageText = "Replace “\(name)” on the remote server?"
      alert.informativeText = "RelayBar stages the complete upload before replacing this named item. "
        + "Another remote client can still change that name during the final check."
      alert.alertStyle = .warning
      alert.addButton(withTitle: "Replace")
      alert.addButton(withTitle: "Cancel")
      return alert.runModal() == .alertFirstButtonReturn
    }, chooseFolderDownload: { name in
      guard ScreenEffectRefusals.allows("NSOpenPanel: Choose where to download \(name)") else { return nil }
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
      guard ScreenEffectRefusals.allows("NSSavePanel: Export \(photo.name)") else { return nil }
      let panel = NSSavePanel()
      panel.title = "Export"
      panel.prompt = "Export"
      panel.nameFieldStringValue = photo.name
      panel.canCreateDirectories = true
      panel.isExtensionHidden = false
      panel.allowedContentTypes = [UTType(filenameExtension: (photo.name as NSString).pathExtension) ?? .data]
      return panel.runModal() == .OK ? panel.url : nil
    }, chooseExportFolder: { photo in
      guard ScreenEffectRefusals.allows("NSOpenPanel: Export \(photo.name) with its companions") else { return nil }
      let panel = NSOpenPanel()
      panel.title = "Export"
      panel.message = "Includes \(photo.companions.count) companion files."
      panel.canChooseDirectories = true; panel.canChooseFiles = false
      panel.canCreateDirectories = true; panel.prompt = "Export Here"
      return panel.runModal() == .OK ? panel.url : nil
    }, confirmExportReplacement: { names in
      guard ScreenEffectRefusals.allows("NSAlert: Replace exported files?") else { return false }
      let alert = NSAlert()
      alert.messageText = "Replace exported files?"
      alert.informativeText = "These files and all their metadata will be replaced:\n" + names.joined(separator: "\n")
      alert.addButton(withTitle: "Replace"); alert.addButton(withTitle: "Cancel")
      return alert.runModal() == .alertFirstButtonReturn
    })
  }
}

/// Upload…, Download Folder… and Export Exact Copy…: the strip of the transfer on show, its Retry and Cancel, and the
/// panels behind them. It holds the busy state every other command waits on (`FileWork`) while a copy runs. What it
/// needs of the window it asks through `TransfersContext`; it writes no state of the window's. A call that arrives
/// after the window has gone does nothing.
@MainActor public final class Transfers: ObservableObject {
  private weak var context: (any TransfersContext)?
  /// The busy state shared with the file operations: a copy holds it while it runs, and waits while another holds it.
  private let work: FileWork
  private weak var scanState: (any ScanActivity)?
  private var began: AnyCancellable?
  init(work: FileWork) {
    self.work = work
    // A file operation that begins clears the strip of a copy that failed.
    began = work.operationBegan.sink { [weak self] in self?.dismissTransfer() }
  }
  /// `scans`: no copy starts while the folder on show is being read.
  func attach(_ context: any TransfersContext, scans: any ScanActivity) {
    self.context = context; scanState = scans
  }
  /// Ends the transfer that is running, as the window closes.
  func stop() { transferTask?.cancel() }

  /// An upload or a download: what the strip shows while it runs, and after it failed until Retry or Dismiss.
  @Published public internal(set) var transfer: FileTransfer?
  private var transferID: UUID?
  private var transferTask: Task<Void, Never>?
  /// Retry for the failed transfer on show, with the reason the host gave for the failure.
  private var transferRetry: (@MainActor () -> Void)?
  /// The panels and alerts the reader's file commands show; tests answer them instead.
  public var panels = ReaderPanels.live
  /// Reveal in Finder, after an export or a download; replaceable so tests leave Finder alone, and refused in a test
  /// process that did not replace it.
  public var revealInFinder: @MainActor (URL) -> Void = { url in
    guard ScreenEffectRefusals.allows("Reveal in Finder: \(url.lastPathComponent)") else { return }
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }
  @Published public internal(set) var isExporting = false

  /// Whether the library's files are copied through its host.
  private var throughHost: Bool { context?.folderIndex?.capabilities.transfersThroughHost == true }

  public var canExport: Bool {
    guard let host = context else { return false }
    return host.previews.files.canExport && host.hasAvailableSelection && host.visibleSelectedPhoto != nil && (!throughHost || (host.libraryIsReachable && host.previews.files.canRemoteTransfer)) && host.selectedPhoto?.companionOwnerID == nil && !isExporting &&
      (host.viewMode == .inspect || (host.batchSelection.ids.count == 1 && host.batchSelection.ids.contains(host.selectionID ?? "")))
  }

  /// The folder on show of a library copied through its host: where Upload… puts a file and what Download Folder…
  /// copies.
  public var transferFolder: String? {
    guard let host = context, let index = host.folderIndex, index.capabilities.transfersThroughHost else { return nil }
    let folder = host.selectedFolderPath.isEmpty ? host.folderOnShow : host.selectedFolderPath
    return index.contains(folder) ? folder : nil
  }
  private var canTransfer: Bool { canTransferNow && transferFolder != nil }
  private var canTransferNow: Bool {
    guard let host = context else { return false }
    return !host.isClosing && throughHost && host.libraryIsReachable && host.previews.files.canRemoteTransfer
      && scanState?.isScanning != true && !work.isFileOperation && !isExporting && host.filter != .archive && !host.showsOpenChooser
  }
  /// Download Folder… on a folder row of the tree, which need not be the folder on show (Task 109).
  public func canDownloadFolder(at folder: String) -> Bool {
    guard canTransferNow, let index = context?.folderIndex else { return false }
    return !index.isTopOfDisk(folder) && index.contains(folder)
  }
  /// Upload…, for the folder on show of a library on a host. Absent for a folder on this Mac.
  public var canUpload: Bool { canTransfer }
  /// Download Folder…, for the folder on show of a library on a host, unless it is the top of the host's disk.
  public var canDownloadFolder: Bool {
    guard canTransfer, let folder = transferFolder, let index = context?.folderIndex else { return false }
    return !index.isTopOfDisk(folder)
  }

  /// Upload…: one file chosen on this Mac goes into the folder on show. A file of the same name is replaced only
  /// after the window's confirmation; a folder of that name is never replaced.
  public func uploadFile() {
    guard canUpload, let file = panels.chooseUploadFile() else { return }
    upload(file)
  }

  func upload(_ file: URL) {
    guard let host = context, canUpload, let index = host.folderIndex, let source = index.place.source,
          let folder = transferFolder else { return }
    let name = file.lastPathComponent
    if index.childFolders(at: folder).contains(where: { ($0 as NSString).lastPathComponent == name }) {
      host.showError("RelayBar will not replace a remote folder or symbolic link.")
      return
    }
    var replacing = false
    if (index.cachedFiles(at: folder) ?? []).contains(where: { $0.name == name }) {
      guard panels.confirmUploadReplacement(name) else { return }
      replacing = true
    }
    startUpload(file, source: source, folder: folder, replacing: replacing)
  }

  private func startUpload(_ file: URL, source: HostSource, folder: String, replacing: Bool) {
    guard let feature = context?.previews.files.remoteTransfers else { return }
    let name = file.lastPathComponent
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    runTransfer(FileTransfer(kind: .upload, name: name, progress: RemoteTransferProgress(completed: 0, total: size)),
      retry: { [weak self] reason in
        guard let self, let host = self.context else { return }
        guard host.folderIndex?.place.source == source else {
          host.showError("Return to the original remote folder and choose Upload again.")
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
    guard let host = context, !host.isClosing, let index = host.folderIndex, index.place.source == source else { return }
    do {
      let result = try await index.list(folder, force: true)
      guard !host.isClosing, host.folderIndex === index else { return }
      host.installDirectory(folder, result)
    } catch { host.showError(error.localizedDescription) }
    let path = (folder == "/" ? "" : folder) + "/" + name
    if let item = host.photos.first(where: { $0.relativePath == path }) ?? host.files(in: folder).first(where: { $0.relativePath == path }) {
      host.selectFile(item, keepingSelection: false)
    }
    host.showNotice("Uploaded \(name)", action: nil, reveal: nil)
  }

  /// Download Folder…: the folder on show, copied whole to a place chosen on this Mac.
  public func downloadFolder(_ chosen: String? = nil) {
    guard let host = context, chosen.map(canDownloadFolder(at:)) ?? canDownloadFolder, let source = host.folderIndex?.place.source,
          let folder = chosen ?? transferFolder, let feature = host.previews.files.remoteTransfers else { return }
    let name = (folder as NSString).lastPathComponent
    guard let destination = panels.chooseFolderDownload(name) else { return }
    download(FileTransfer(kind: .download, name: name, progress: RemoteTransferProgress(completed: 0, total: nil)),
             files: [(folder, destination, nil)], directory: true, source: source, feature: feature,
             notice: "Downloaded \(name)", reveal: destination)
  }

  /// Export Exact Copy… of a remote file: copied straight from the host to the chosen place, whatever its size.
  /// With its companions, into a chosen folder.
  func exportRemote(_ photo: PhotoItem) {
    guard canExport, let remote = photo.remote, let feature = context?.previews.files.remoteTransfers else { return }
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
    }, done: { [weak self] in self?.context?.showNotice(notice, action: nil, reveal: reveal) })
  }

  /// Runs one transfer behind the strip: its bytes while it runs; on success `done`; on Cancel the strip goes and
  /// the notice says so; on failure the strip stays with the reason, Retry and Dismiss.
  private func runTransfer(_ value: FileTransfer, retry: @escaping @MainActor (HostError.Reason?) -> Void,
                           work copy: @escaping @MainActor (_ progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void,
                           done: @escaping @MainActor () async -> Void) {
    guard let host = context else { return }
    let id = UUID()
    transferID = id; transfer = value; transferRetry = nil
    work.beginCopy()
    let report: @Sendable (RemoteTransferProgress) -> Void = { [weak self] progress in
      Task { @MainActor in self?.transferProgressed(id, progress) }
    }
    transferTask = try? host.presentation.task { [weak self] in
      do {
        try await copy(report)
        guard let self, let host = self.context, transferID == id else { return }
        work.end(); transfer = nil; transferRetry = nil; transferTask = nil
        if !host.isClosing { await done() }
      } catch {
        guard let self, let host = self.context, transferID == id else { return }
        work.end(); transferTask = nil
        let cancelled = transfer?.phase == .cancelling || error is CancellationError
        if host.isClosing || cancelled {
          transfer = nil; transferRetry = nil
          if !host.isClosing { host.showNotice("Canceled \(value.name)", action: nil, reveal: nil) }
        } else {
          transfer?.phase = .failed(error.localizedDescription)
          let reason = (error as? HostError)?.reason
          transferRetry = { retry(reason) }
        }
      }
    }
    if transferTask == nil { work.end(); transfer = nil; transferRetry = nil }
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

  public func canExport(_ photo: PhotoItem) -> Bool {
    guard let host = context else { return false }
    return host.canActOnRow && host.previews.files.canExport && photo.companionOwnerID == nil && (!throughHost || host.previews.files.canRemoteTransfer)
  }
  /// Export Exact Copy… on a row.
  public func exportFile(_ photo: PhotoItem) {
    guard let host = context, canExport(photo) else { return }
    host.showFile(photo, keepingSelection: false)
    exportSelected()
  }

  public func exportSelected() {
    guard let host = context else { return }
    host.validateSourceAvailability()
    guard canExport, let photo = host.selectedPhoto else { return }
    if photo.remote != nil { exportRemote(photo); return }
    presentExport(photo)
  }

  private func presentExport(_ photo: PhotoItem) {
    guard let host = context, !host.isClosing, host.previews.files.canExport else { return }
    if !photo.companions.isEmpty { exportPaired(photo); return }
    // The same panel as for a host's file, so a test's panels answer it.
    guard let url = panels.chooseExportFile(photo) else { return }
    // Looked at as soon as the panel returns: only the file there now may be replaced.
    let destination = ExportDestination(chosen: url)
    // The task holds the window, as it did when the store ran it.
    _ = try? host.presentation.task { [self, host] in _ = host; await export(photo, to: destination) }
  }

  private func exportPaired(_ photo: PhotoItem) {
    guard let host = context, !host.isClosing, !isExporting else { return }
    guard let destination = panels.chooseExportFolder(photo) else { return }
    guard !host.isClosing, let feature = host.previews.files.exporter, feature.isActive else { return }
    let sourceRoot = host.rootURL
    isExporting = true
    do {
      try host.presentation.task { [self, host] in
        defer { isExporting = false }
        do {
          let plan = try await feature.plan(photo, root: sourceRoot, folder: destination)
          try Task.checkCancellation()
          guard !host.isClosing, feature.isActive else { return }
          if !plan.replacementNames.isEmpty { guard panels.confirmExportReplacement(plan.replacementNames) else { return } }
          try Task.checkCancellation()
          guard !host.isClosing else { return }
          try await feature.export(plan, root: sourceRoot)
          if !host.isClosing { host.showNotice("Exported to \(destination.lastPathComponent)", action: nil, reveal: destination) }
        } catch { if !host.isClosing { host.showError(error.localizedDescription) } }
      }
    } catch { isExporting = false; if !host.isClosing { host.showError(error.localizedDescription) } }
  }

  /// Exports an exact copy. Only the file the person agreed to replace may be replaced; any other file found at the
  /// name is reported, not replaced.
  public func export(_ photo: PhotoItem, to destination: ExportDestination) async {
    guard let host = context, !host.isClosing, !isExporting else { return }
    isExporting = true
    let sourceRoot = host.rootURL
    defer { isExporting = false }
    do {
      try await host.previews.start()
      guard !host.isClosing, let feature = host.previews.files.exporter else { return }
      try await feature.copy(photo, root: sourceRoot, to: destination.url, replacing: destination.replacing)
      if !host.isClosing { host.showNotice("Exported exact copy to \(destination.url.lastPathComponent)", action: nil, reveal: destination.url) }
    } catch { if !host.isClosing { host.showError("Could not export \(photo.name): \(error.localizedDescription)") } }
  }
}

/// What `Transfers` needs of the window: whether it may act, where the library is and what is selected, to list a
/// folder again and select the uploaded file, and to show a notice or an error.
@MainActor protocol TransfersContext: AnyObject {
  var isClosing: Bool { get }
  var previews: ReaderComposition { get }
  var presentation: EffectScope { get }
  var showsOpenChooser: Bool { get }
  var folderIndex: (any FolderIndex)? { get }
  /// The library can be acted on: on this Mac always, on a host while RelayBar offers it.
  var libraryIsReachable: Bool { get }
  /// The folder on show, in the index's form of path.
  var folderOnShow: String { get }
  var rootURL: URL? { get }
  var filter: PhotoFilter { get }
  var selectedFolderPath: String { get }
  var selectedPhoto: PhotoItem? { get }
  var visibleSelectedPhoto: PhotoItem? { get }
  var hasAvailableSelection: Bool { get }
  var selectionID: PhotoItem.ID? { get }
  var batchSelection: MediaSelection { get }
  var viewMode: ReaderViewMode { get }
  var canActOnRow: Bool { get }
  var photos: [PhotoItem] { get }
  func files(in path: String) -> [PhotoItem]
  func installDirectory(_ path: String, _ result: ScanResult)
  func selectFile(_ photo: PhotoItem, keepingSelection: Bool)
  func showFile(_ photo: PhotoItem, keepingSelection: Bool)
  func showNotice(_ message: String, action: String?, reveal: URL?)
  func showError(_ message: String)
  func validateSourceAvailability()
}
