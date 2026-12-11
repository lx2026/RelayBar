import Foundation

/// The rules for the marker on files changed since they were last opened in the reader. Only file times are compared,
/// never the Mac's clock, so a remote host whose clock differs neither hides nor invents markers.
public enum ChangeTracking {
  /// A file is changed when its modification time is later than its folder's baseline and later than the
  /// modification time it had when it was last shown. Without a baseline nothing is marked.
  public static func isChanged(modified: Date?, baseline: Date?, opened: Date?) -> Bool {
    guard let modified, let baseline else { return false }
    return modified > max(baseline, opened ?? baseline)
  }

  /// A folder's baseline: the newest modification time among the files listed in it. An empty folder's baseline
  /// is the distant past, so anything added to it later is marked.
  public static func baseline(of files: [PhotoItem]) -> Date {
    files.compactMap(modificationDate).max() ?? .distantPast
  }

  /// The modification time a file's marker is judged by: the scan's on this Mac, the listing's for a remote file.
  public static func modificationDate(of photo: PhotoItem) -> Date? {
    if let remote = photo.remote { return remote.entry.date }
    return photo.modifiedAt
  }
}
