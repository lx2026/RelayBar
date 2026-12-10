import Combine

/// Whether a file operation or a copy is running: the one busy state Move to Trash, Delete, Archive, Restore, Undo,
/// Upload, Download Folder and Export Exact Copy… share, and every other command waits on. `FileMutations` and
/// `Transfers` both hold it; neither holds the other's state. It changes only as work begins and ends, never with a
/// copy's progress, so a view that only needs to know whether work is running observes this and not the copies.
@MainActor public final class FileWork: ObservableObject {
  /// True while a file operation or a copy runs.
  @Published public internal(set) var isFileOperation = false
  /// True while Export Exact Copy… runs.
  @Published public internal(set) var isExporting = false
  /// True while the strip shows a transfer: from its start until it ends, or after it failed until Retry or Dismiss.
  @Published public private(set) var showsTransfer = false
  private let began = PassthroughSubject<Void, Never>()
  /// Sent when a file operation (not a copy) begins, so the strip of a copy that failed gives way to it.
  var operationBegan: AnyPublisher<Void, Never> { began.eraseToAnyPublisher() }
  init() {}

  /// A file operation begins: the window is busy until `end`.
  func beginOperation() {
    began.send()
    isFileOperation = true
  }
  /// A copy begins: the window is busy until `end`.
  func beginCopy() { isFileOperation = true }
  /// The operation or the copy ended.
  func end() { isFileOperation = false }
  /// A transfer appeared on the strip or left it; told only when that changes.
  func transferShown(_ shown: Bool) { if showsTransfer != shown { showsTransfer = shown } }
}
