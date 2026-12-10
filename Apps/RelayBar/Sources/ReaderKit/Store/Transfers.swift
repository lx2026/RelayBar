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
  @Published public internal(set) var transfer: FileTransfer? { didSet { work.transferShown(transfer != nil) } }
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
  /// True while Export Exact Copy… runs, kept in the shared busy state.
  private var isExporting: Bool {
    get { work.isExporting }
    set { work.isExporting = newValue }
  }

  /// What copies files across and exports them; absent with no library, or where it cannot.
  private var copying: (any FolderCopying)? { context?.folderIndex?.services.copying }
  private var exporting: (any FileExporting)? { context?.folderIndex?.services.exporting }

  public var canExport: Bool {
    guard let host = context else { return false }
    return exporting?.isAvailable == true && host.hasAvailableSelection && host.visibleSelectedPhoto != nil && host.libraryIsReachable && host.selectedPhoto?.companionOwnerID == nil && !isExporting &&
      (host.viewMode == .inspect || (host.batchSelection.ids.count == 1 && host.batchSelection.ids.contains(host.selectionID ?? "")))
  }

  /// The folder on show of a library whose files are copied across: where Upload… puts a file and what Download
  /// Folder… copies.
  public var transferFolder: String? {
    guard let host = context, let index = host.folderIndex, index.services.copying != nil else { return nil }
    let folder = host.selectedFolderPath.isEmpty ? host.folderOnShow : host.selectedFolderPath
    return index.contains(folder) ? folder : nil
  }
  private var canTransfer: Bool { canTransferNow && transferFolder != nil }
  private var canTransferNow: Bool {
    guard let host = context else { return false }
    return !host.isClosing && copying?.isAvailable == true && host.libraryIsReachable
      && scanState?.isScanning != true && !work.isFileOperation && !isExporting && host.filter != .archive && !host.showsOpenChooser
  }
  /// Download Folder… on a folder row of the tree, which need not be the folder on show (Task 109).
  public func canDownloadFolder(at folder: String) -> Bool {
    guard canTransferNow, let index = context?.folderIndex else { return false }
    return !index.isTopOfDisk(folder) && index.contains(folder)
  }
  /// Upload…, for the folder on show of a library whose files are copied across. Absent where they are not.
  public var canUpload: Bool { canTransfer }
  /// Download Folder…, for the folder on show of a library whose files are copied across, unless it is the top of
  /// the disk.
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
    guard let host = context, canUpload, let index = host.folderIndex, let copying = index.services.copying,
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
    startUpload(file, copying: copying, folder: folder, replacing: replacing)
  }

  private func startUpload(_ file: URL, copying: any FolderCopying, folder: String, replacing: Bool) {
    let name = file.lastPathComponent, peer = copying.peer
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    runTransfer(FileTransfer(kind: .upload, name: name, progress: RemoteTransferProgress(completed: 0, total: size)),
      retry: { [weak self] reason in
        guard let self, let host = self.context else { return }
        guard let now = host.folderIndex?.services.copying, now.peer == peer else {
          host.showError("Return to the original remote folder and choose Upload again.")
          return
        }
        // Someone made a file of that name meanwhile: the window asked before replacing it, and so does Retry.
        var replacing = replacing
        if reason == .uploadConflict, !replacing {
          guard panels.confirmUploadReplacement(name) else { return }
          replacing = true
        }
        startUpload(file, copying: now, folder: folder, replacing: replacing)
      },
      work: { progress in try await copying.send(file, into: folder, replacing: replacing, progress: progress) },
      done: { [weak self] in await self?.showUploaded(name, peer: peer, folder: folder) })
  }

  /// After an upload: the folder is listed again and the file selected.
  private func showUploaded(_ name: String, peer: AnyHashable, folder: String) async {
    guard let host = context, !host.isClosing, let index = host.folderIndex, index.services.copying?.peer == peer else { return }
    do {
      let result = try await index.list(folder, force: true)
      guard !host.isClosing, host.folderIndex === index else { return }
      host.folderRelisted(folder, result)
    } catch { host.showError(error.localizedDescription) }
    let path = (folder == "/" ? "" : folder) + "/" + name
    if let item = host.photos.first(where: { $0.relativePath == path }) ?? host.files(in: folder).first(where: { $0.relativePath == path }) {
      host.selectFile(item, keepingSelection: false)
    }
    host.showNotice("Uploaded \(name)", action: nil, reveal: nil)
  }

  /// Download Folder…: the folder on show, copied whole to a place chosen on this Mac.
  public func downloadFolder(_ chosen: String? = nil) {
    guard chosen.map(canDownloadFolder(at:)) ?? canDownloadFolder, let copying,
          let folder = chosen ?? transferFolder else { return }
    let name = (folder as NSString).lastPathComponent
    guard let destination = panels.chooseFolderDownload(name) else { return }
    copyFolder(copying, folder: folder, name: name, to: destination)
  }

  private func copyFolder(_ copying: any FolderCopying, folder: String, name: String, to destination: URL) {
    runTransfer(FileTransfer(kind: .download, name: name, progress: RemoteTransferProgress(completed: 0, total: nil)),
                retry: { [weak self] _ in self?.copyFolder(copying, folder: folder, name: name, to: destination) },
                work: { progress in try await copying.fetchFolder(folder, to: destination, progress: progress) },
                done: { [weak self] in self?.context?.showNotice("Downloaded \(name)", action: nil, reveal: destination) })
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
    return host.canActOnRow && exporting?.isAvailable == true && photo.companionOwnerID == nil
  }
  /// Export Exact Copy… on a row.
  public func exportFile(_ photo: PhotoItem) {
    guard let host = context, canExport(photo) else { return }
    host.showFile(photo, keepingSelection: false)
    exportSelected()
  }

  /// Export Exact Copy…: the file alone to a place chosen on this Mac, or with its companions into a chosen folder,
  /// replacing what is there only once the person agreed. A copy that crosses a connection runs in the strip.
  public func exportSelected() {
    guard let host = context else { return }
    host.validateSourceAvailability()
    guard canExport, let photo = host.selectedPhoto, let exporting else { return }
    if photo.companions.isEmpty {
      guard let url = panels.chooseExportFile(photo) else { return }
      // Looked at as soon as the panel returns: only the file there now may be replaced.
      export(photo, to: .file(ExportDestination(chosen: url)), through: exporting)
    } else {
      guard !isExporting, let folder = panels.chooseExportFolder(photo) else { return }
      export(photo, to: .folder(folder), through: exporting)
    }
  }

  /// Exports an exact copy to a place the person chose. Only the file the person agreed to replace may be replaced;
  /// any other file found at the name is reported, not replaced.
  public func export(_ photo: PhotoItem, to destination: ExportDestination) async {
    guard let host = context, !host.isClosing, !isExporting, let exporting else { return }
    isExporting = true
    await exportHere(photo, to: .file(destination), through: exporting, replaced: [])
  }

  /// Asks about what the copy would replace when that can be told at once, then runs it: across a connection in the
  /// strip, on this Mac while the commands wait. What must be worked out first (a file with companions on this Mac)
  /// is asked once it is.
  private func export(_ photo: PhotoItem, to target: ExportTarget, through exporting: any FileExporting) {
    guard let host = context, !host.isClosing, exporting.isAvailable else { return }
    let known = exporting.replacementsKnownNow(of: photo, at: target)
    if let known, !known.isEmpty, !panels.confirmExportReplacement(known) { return }
    if exporting.showsTransfer { copyAcross(photo, to: target, through: exporting); return }
    isExporting = true
    do {
      // The task holds the window, as it did when the store ran it.
      try host.presentation.task { [self, host] in _ = host; await exportHere(photo, to: target, through: exporting, replaced: known) }
    } catch { isExporting = false; if !host.isClosing { host.showError(error.localizedDescription) } }
  }

  /// The words of the notice after a copy, and the place Show in Finder reveals.
  private static func done(_ target: ExportTarget) -> (notice: String, reveal: URL) {
    switch target {
    case .file(let destination): ("Exported exact copy to \(destination.url.lastPathComponent)", destination.url)
    case .folder(let folder): ("Exported to \(folder.lastPathComponent)", folder)
    }
  }

  /// A copy on this Mac, with `isExporting` already set: the commands wait while it runs; a failure is the window's
  /// error. `replaced` nil: what it would replace is worked out and asked about first.
  private func exportHere(_ photo: PhotoItem, to target: ExportTarget, through exporting: any FileExporting,
                          replaced: [String]?) async {
    defer { isExporting = false }
    guard let host = context, !host.isClosing else { return }
    do {
      if replaced == nil {
        let names = try await exporting.replacements(of: photo, at: target)
        try Task.checkCancellation()
        guard !host.isClosing, exporting.isAvailable else { return }
        if !names.isEmpty { guard panels.confirmExportReplacement(names) else { return } }
        try Task.checkCancellation()
        guard !host.isClosing else { return }
      }
      try await exporting.export(photo, to: target) { _ in }
      let done = Self.done(target)
      if !host.isClosing { host.showNotice(done.notice, action: nil, reveal: done.reveal) }
    } catch {
      guard !host.isClosing else { return }
      if case .file = target { host.showError("Could not export \(photo.name): \(error.localizedDescription)") }
      else { host.showError(error.localizedDescription) }
    }
  }

  /// A copy across a connection: in the strip with its bytes, Cancel and Retry.
  private func copyAcross(_ photo: PhotoItem, to target: ExportTarget, through exporting: any FileExporting) {
    let total = exporting.size(of: photo, at: target), done = Self.done(target)
    runTransfer(FileTransfer(kind: .download, name: photo.name, progress: RemoteTransferProgress(completed: 0, total: total)),
                retry: { [weak self] _ in self?.copyAcross(photo, to: target, through: exporting) },
                work: { progress in try await exporting.export(photo, to: target, progress: progress) },
                done: { [weak self] in self?.context?.showNotice(done.notice, action: nil, reveal: done.reveal) })
  }
}

/// What `Transfers` needs of the window: whether it may act, the library's folder index (whose services copy and
/// export), what is selected; and where it reports what a copy did: a folder listed again, a file to select, a notice
/// or an error.
@MainActor protocol TransfersContext: AnyObject {
  var isClosing: Bool { get }
  var presentation: EffectScope { get }
  var showsOpenChooser: Bool { get }
  var folderIndex: (any FolderIndex)? { get }
  /// The library can be acted on: while it is offered (RelayBar's session for a host's).
  var libraryIsReachable: Bool { get }
  /// The folder on show, in the index's form of path.
  var folderOnShow: String { get }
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
  /// A copy listed this folder again: the window shows the listing.
  func folderRelisted(_ path: String, _ result: ScanResult)
  func selectFile(_ photo: PhotoItem, keepingSelection: Bool)
  func showFile(_ photo: PhotoItem, keepingSelection: Bool)
  func showNotice(_ message: String, action: String?, reveal: URL?)
  func showError(_ message: String)
  func validateSourceAvailability()
}
