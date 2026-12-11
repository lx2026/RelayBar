import AppKit
import Combine
import Composition
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts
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

  // `live`, through the screen effects, is in ScreenEffects.swift.
}

extension LibraryStore {
  private enum ExportTarget {
    case file(ExportDestination)
    case folder(URL)
  }

  private var isExportAvailable: Bool {
    remoteFolders != nil ? (previews.files.canExport && previews.files.canRemoteTransfer)
      : (localFolders != nil && previews.files.canExport)
  }

  public var canExport: Bool {
    isExportAvailable && hasAvailableSelection && visibleSelectedPhoto != nil && libraryIsReachable
      && selectedPhoto?.companionOwnerID == nil && !isExporting &&
      (viewMode == .inspect || (batchSelection.ids.count == 1 && batchSelection.ids.contains(selectionID ?? "")))
  }

  /// The folder on show of a library whose files are copied across: where Upload… puts a file and what Download
  /// Folder… copies.
  public var transferFolder: String? {
    guard let index = remoteFolders else { return nil }
    let folder = selectedFolderPath.isEmpty ? folderOnShow : selectedFolderPath
    return index.contains(folder) ? folder : nil
  }
  private var canTransferNow: Bool {
    !isClosing && remoteFolders != nil && previews.files.canRemoteTransfer && libraryIsReachable
      && !isScanning && !isFileOperation && !isExporting && filter != .archive && !showsOpenChooser
  }
  /// Download Folder… on a folder row of the tree, which need not be the folder on show (Task 109).
  public func canDownloadFolder(at folder: String) -> Bool {
    guard canTransferNow, let index = remoteFolders else { return false }
    return !index.isTopOfDisk(folder) && index.contains(folder)
  }
  /// Upload…, for the folder on show of a library whose files are copied across. Absent where they are not.
  public var canUpload: Bool { canTransferNow && transferFolder != nil }
  /// Download Folder…, for the folder on show of a library whose files are copied across, unless it is the top of
  /// the disk.
  public var canDownloadFolder: Bool {
    guard canUpload, let folder = transferFolder, let index = remoteFolders else { return false }
    return !index.isTopOfDisk(folder)
  }

  /// Upload…: one file chosen on this Mac goes into the folder on show. A file of the same name is replaced only
  /// after the window's confirmation; a folder of that name is never replaced.
  public func uploadFile() {
    guard canUpload, let file = panels.chooseUploadFile() else { return }
    upload(file)
  }

  func upload(_ file: URL) {
    guard canUpload, let index = remoteFolders, let folder = transferFolder else { return }
    let name = file.lastPathComponent
    if index.childFolders(at: folder).contains(where: { ($0 as NSString).lastPathComponent == name }) {
      errorMessage = "RelayBar will not replace a remote folder or symbolic link."
      return
    }
    var replacing = false
    if (index.cachedFiles(at: folder) ?? []).contains(where: { $0.name == name }) {
      guard panels.confirmUploadReplacement(name) else { return }
      replacing = true
    }
    startUpload(file, source: index.source, folder: folder, replacing: replacing)
  }

  private func startUpload(_ file: URL, source: HostSource, folder: String, replacing: Bool) {
    let name = file.lastPathComponent
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    runTransfer(FileTransfer(kind: .upload, name: name, progress: RemoteTransferProgress(completed: 0, total: size)),
      retry: { [weak self] reason in
        guard let self else { return }
        guard let now = self.remoteFolders, now.source == source else {
          self.errorMessage = "Return to the original remote folder and choose Upload again."
          return
        }
        // Someone made a file of that name meanwhile: the window asked before replacing it, and so does Retry.
        var replacing = replacing
        if reason == .uploadConflict, !replacing {
          guard self.panels.confirmUploadReplacement(name) else { return }
          replacing = true
        }
        self.startUpload(file, source: source, folder: folder, replacing: replacing)
      },
      work: { [weak self] progress in
        guard let feature = self?.previews.files.remoteTransfers else { throw CancellationError() }
        try await feature.upload(file, source: source, folder: folder, replacing: replacing, progress: progress)
      },
      done: { [weak self] in await self?.showUploaded(name, source: source, folder: folder) })
  }

  /// After an upload: the folder is listed again and the file selected.
  private func showUploaded(_ name: String, source: HostSource, folder: String) async {
    guard !isClosing, let index = remoteFolders, index.source == source else { return }
    do {
      let result = try await index.list(folder, force: true)
      guard !isClosing, remoteFolders === index else { return }
      installDirectory(folder, result)
    } catch { errorMessage = error.localizedDescription }
    let path = (folder == "/" ? "" : folder) + "/" + name
    if let item = photos.first(where: { $0.relativePath == path }) ?? files(in: folder).first(where: { $0.relativePath == path }) {
      selectFile(item, keepingSelection: false)
    }
    showNotice("Uploaded \(name)", action: nil, reveal: nil)
  }

  /// Download Folder…: the folder on show, copied whole to a place chosen on this Mac.
  public func downloadFolder(_ chosen: String? = nil) {
    guard chosen.map(canDownloadFolder(at:)) ?? canDownloadFolder, let index = remoteFolders,
          let folder = chosen ?? transferFolder else { return }
    let name = (folder as NSString).lastPathComponent
    guard let destination = panels.chooseFolderDownload(name) else { return }
    copyFolder(source: index.source, folder: folder, name: name, to: destination)
  }

  private func copyFolder(source: HostSource, folder: String, name: String, to destination: URL) {
    runTransfer(FileTransfer(kind: .download, name: name, progress: RemoteTransferProgress(completed: 0, total: nil)),
                retry: { [weak self] _ in self?.copyFolder(source: source, folder: folder, name: name, to: destination) },
                work: { [weak self] progress in
                  guard let feature = self?.previews.files.remoteTransfers else { throw CancellationError() }
                  try await feature.download(source: source, path: folder, directory: true, to: destination, progress: progress)
                },
                done: { [weak self] in self?.showNotice("Downloaded \(name)", action: nil, reveal: destination) })
  }

  /// Runs one transfer behind the strip: its bytes while it runs; on success `done`; on Cancel the strip goes and
  /// the notice says so; on failure the strip stays with the reason, Retry and Dismiss.
  private func runTransfer(_ value: FileTransfer, retry: @escaping @MainActor (HostError.Reason?) -> Void,
                           work copy: @escaping @MainActor (_ progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void,
                           done: @escaping @MainActor () async -> Void) {
    let id = UUID()
    transferID = id; transfer = value; transferRetry = nil
    isFileOperation = true
    let report: @Sendable (RemoteTransferProgress) -> Void = { [weak self] progress in
      Task { @MainActor in self?.transferProgressed(id, progress) }
    }
    transferTask = try? presentation.task { [weak self] in
      do {
        try await copy(report)
        guard let self, transferID == id else { return }
        isFileOperation = false; transfer = nil; transferRetry = nil; transferTask = nil
        if !isClosing { await done() }
      } catch {
        guard let self, transferID == id else { return }
        isFileOperation = false; transferTask = nil
        let cancelled = transfer?.phase == .cancelling || error is CancellationError
        if isClosing || cancelled {
          transfer = nil; transferRetry = nil
          if !isClosing { showNotice("Canceled \(value.name)", action: nil, reveal: nil) }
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
    guard transferID == id, var current = transfer, current.phase == .running else { return }
    current.progress = RemoteTransferProgress(
      completed: max(progress.completed, current.progress.completed),
      total: progress.total ?? current.progress.total)
    transfer = current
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
    canActOnRow && isExportAvailable && photo.companionOwnerID == nil
  }

  /// Export Exact Copy… on a row.
  public func exportFile(_ photo: PhotoItem) {
    guard canExport(photo) else { return }
    showFile(photo, keepingSelection: false)
    exportSelected()
  }

  /// Export Exact Copy…: the file alone to a place chosen on this Mac, or with its companions into a chosen folder,
  /// replacing what is there only once the person agreed. A copy that crosses a connection runs in the strip.
  public func exportSelected() {
    validateSourceAvailability()
    guard canExport, let photo = selectedPhoto else { return }
    if photo.companions.isEmpty {
      guard let url = panels.chooseExportFile(photo) else { return }
      // Looked at as soon as the panel returns: only the file there now may be replaced.
      startExport(photo, to: .file(ExportDestination(chosen: url)))
    } else {
      guard !isExporting, let folder = panels.chooseExportFolder(photo) else { return }
      startExport(photo, to: .folder(folder))
    }
  }

  /// Exports an exact copy to a place the person chose. Only the file the person agreed to replace may be replaced;
  /// any other file found at the name is reported, not replaced.
  public func export(_ photo: PhotoItem, to destination: ExportDestination) async {
    guard !isClosing, !isExporting, folderIndex != nil else { return }
    isExporting = true
    await exportLocally(photo, to: .file(destination), askReplacements: false)
  }

  private func startExport(_ photo: PhotoItem, to target: ExportTarget) {
    guard !isClosing, isExportAvailable else { return }
    if remoteFolders != nil {
      if case .folder = target {
        let existing = remoteExportFiles(photo, target)
          .filter { FileManager.default.fileExists(atPath: $0.destination.path) }
          .map(\.destination.lastPathComponent)
        if !existing.isEmpty, !panels.confirmExportReplacement(existing) { return }
      }
      copyAcross(photo, to: target)
      return
    }
    let askReplacements: Bool
    if case .folder = target { askReplacements = true } else { askReplacements = false }
    isExporting = true
    do {
      try presentation.task { [self] in await exportLocally(photo, to: target, askReplacements: askReplacements) }
    } catch { isExporting = false; if !isClosing { errorMessage = error.localizedDescription } }
  }

  private static func exportDone(_ target: ExportTarget) -> (notice: String, reveal: URL) {
    switch target {
    case .file(let destination): ("Exported exact copy to \(destination.url.lastPathComponent)", destination.url)
    case .folder(let folder): ("Exported to \(folder.lastPathComponent)", folder)
    }
  }

  private func remoteExportFiles(_ photo: PhotoItem, _ target: ExportTarget) -> [(path: String, destination: URL, size: Int64?)] {
    guard let remote = photo.remote else { return [] }
    switch target {
    case .file(let destination): return [(remote.entry.path, destination.url, remote.entry.size)]
    case .folder(let folder):
      return ([remote.entry] + remote.companions).map { ($0.path, folder.appendingPathComponent($0.name), $0.size) }
    }
  }

  private func downloadRemoteExport(_ photo: PhotoItem, to target: ExportTarget,
                                    progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard let feature = previews.files.remoteTransfers, let source = photo.remote?.source else { throw CancellationError() }
    let files = remoteExportFiles(photo, target)
    let total = files.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
    var before: Int64 = 0
    for file in files {
      let offset = before
      try await feature.download(source: source, path: file.path, directory: false, to: file.destination) { step in
        progress(RemoteTransferProgress(completed: offset + step.completed, total: total))
      }
      before += file.size ?? 0
    }
  }

  /// A copy on this Mac, with `isExporting` already set: the commands wait while it runs; a failure is the window's
  /// error.
  private func exportLocally(_ photo: PhotoItem, to target: ExportTarget, askReplacements: Bool) async {
    defer { isExporting = false }
    guard !isClosing else { return }
    do {
      if remoteFolders != nil {
        try await downloadRemoteExport(photo, to: target) { _ in }
      } else {
        switch target {
        case .file(let destination):
          try await previews.start()
          guard let feature = previews.files.exporter else { throw CancellationError() }
          try await feature.copy(photo, root: rootURL, to: destination.url, replacing: destination.replacing)
        case .folder(let folder):
          guard let feature = previews.files.exporter, feature.isActive else { throw CancellationError() }
          let plan = try await feature.plan(photo, root: rootURL, folder: folder)
          try Task.checkCancellation()
          guard !isClosing, feature.isActive else { return }
          if askReplacements, !plan.replacementNames.isEmpty, !panels.confirmExportReplacement(plan.replacementNames) { return }
          try Task.checkCancellation()
          guard !isClosing, let exporter = previews.files.exporter else { return }
          try await exporter.export(plan, root: rootURL)
        }
      }
      let done = Self.exportDone(target)
      if !isClosing { showNotice(done.notice, action: nil, reveal: done.reveal) }
    } catch {
      guard !isClosing else { return }
      if case .file = target { errorMessage = "Could not export \(photo.name): \(error.localizedDescription)" }
      else { errorMessage = error.localizedDescription }
    }
  }

  /// A copy across a connection: in the strip with its bytes, Cancel and Retry.
  private func copyAcross(_ photo: PhotoItem, to target: ExportTarget) {
    let total = remoteExportFiles(photo, target).reduce(Int64(0)) { $0 + ($1.size ?? 0) }
    let done = Self.exportDone(target)
    runTransfer(FileTransfer(kind: .download, name: photo.name, progress: RemoteTransferProgress(completed: 0, total: total)),
                retry: { [weak self] _ in self?.copyAcross(photo, to: target) },
                work: { [weak self] progress in
                  guard let self else { throw CancellationError() }
                  try await self.downloadRemoteExport(photo, to: target, progress: progress)
                },
                done: { [weak self] in self?.showNotice(done.notice, action: nil, reveal: done.reveal) })
  }
}
