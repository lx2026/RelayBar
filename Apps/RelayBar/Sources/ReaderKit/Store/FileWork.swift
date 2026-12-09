import Combine

/// Whether a file operation or a copy is running: the one busy state Move to Trash, Delete, Archive, Restore, Undo,
/// Upload, Download Folder and Export Exact Copy… on a host share, and every other command waits on. `FileMutations`
/// and `Transfers` both hold it; neither holds the other's state.
@MainActor public final class FileWork: ObservableObject {
  /// True while a file operation or a copy runs.
  @Published public internal(set) var isFileOperation = false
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
}
