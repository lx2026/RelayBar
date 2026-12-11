import Foundation

/// How far a copy from a host has got, in the words RelayBar and the mobile app share (Tasks 109 and 117).
public enum TransferProgress {
  /// Shown over a video while its original is fetched for playback.
  public static let loadingVideo = "Loading video…"

  /// "n% · x of y" in bytes, the percentage held at 99 until the copy ends; what has arrived so far when there is no
  /// total.
  public static func describe(_ completed: Int64, of total: Int64?) -> String {
    let done = ByteCountFormatter.string(fromByteCount: completed, countStyle: .file)
    guard let total else { return done }
    let all = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    guard total > 0 else { return "\(done) of \(all)" }
    let percent = min(Int(Double(min(max(completed, 0), total)) / Double(total) * 100), 99)
    return "\(percent)% · \(done) of \(all)"
  }
}

/// A folder on a host that fails to open, as RelayBar and the mobile app show it (Tasks 109 and 117).
public enum RemoteFolderFailure {
  public static let title = "Remote folder unavailable"
  public static let retry = "Retry"
  public static let removeFromRecents = "Remove from Recents"
  public static let dismiss = "Dismiss"
}
