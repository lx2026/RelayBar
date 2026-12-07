import Darwin
import Foundation
import OSLog

/// The names RelayBar writes in a person's folders and its own defaults, each with the name an earlier build wrote in
/// its place, and the one rule for what an earlier build left there. The helper's Python holds the same for hosts
/// (`ReaderRemoteHelper.namesScript`).
///
/// The rule: the current name is looked for first. If only the earlier name is there, it is renamed in place to the
/// current one (and a marker gets its current text), then the current name is used. If that rename fails, the earlier
/// item is used where it is and nothing else changes. If both are there, the current one is used and the earlier one
/// is left alone. Nothing is copied and then deleted, and nothing is replaced.
public enum EarlierNames {
  /// Current name or text → what an earlier build wrote. Only this type reads it.
  private static let table: [String: String] = [
    // The comments folder beside a document, the comments file's `format`, and its default `about` paragraph.
    ".relaybar": ".frame",
    "relaybar-comments": "frame-comments",
    "Review comments made in RelayBar on the document below. Each comment quotes the passage it is attached to. Lines are 1-based lines of the document's source as it was when this file was last written. Set a comment’s status to `resolved` or append a reply with `author`, `created` and `body` to its `replies`, leaving every other field as it is.":
      "Review comments made in Frame on the document below. Each comment quotes the passage it is attached to. Lines are 1-based lines of the document's source as it was when this file was last written. Set a comment’s status to `resolved` or append a reply with `author`, `created` and `body` to its `replies`, leaving every other field as it is.",
    // The reader's archive on this Mac: its marker, the marker's text and each record.
    ".relaybar-archive": ".frame-archive",
    "RelayBar Archive 1\n": "Frame Archive 1\n",
    ".relaybar-asset.json": ".frame-asset.json",
    // The split view's autosave name.
    "Reader.Workspace.Sidebar.v2": "Frame.Workspace.Sidebar.v2",
  ]

  /// What an earlier build wrote in place of `current`, if anything.
  public static func earlier(_ current: String) -> String? { table[current] }

  /// `current` and, after it, the earlier name: what is recognised or reserved under either.
  public static func both(_ current: String) -> [String] { [current] + (table[current].map { [$0] } ?? []) }

  public enum Step: Equatable, Sendable {
    /// Use this name: it is there, or nothing is and it is the name to create.
    case use(String)
    /// Only the earlier name is there: rename it to the current one without replacing anything, then use the current
    /// one; if the rename fails, use the earlier one where it is.
    case rename(String, to: String)
  }

  /// The rule, given which names are there.
  public static func step(_ current: String, present: (String) -> Bool) -> Step {
    guard !present(current), let earlier = table[current], present(earlier) else { return .use(current) }
    return .rename(earlier, to: current)
  }

  // MARK: On this Mac

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", category: "names")

  /// Applies the rule to an entry of the folder open at `folder`, by its descriptor: the name to use. Only a folder
  /// or a regular file is renamed, never a link, and never onto anything that exists. With `text`, the entry is a
  /// marker whose earlier text is replaced by `text` after the rename; one with other text is left as it is. With
  /// `move` false nothing changes and the name found is returned. `kind` names the item in the log.
  public static func settle(_ current: String, in folder: Int32, kind: String, text: String? = nil, move: Bool = true) -> String {
    switch step(current, present: { exists($0, in: folder) }) {
    case .use(let name): return name
    case .rename(let earlier, let current):
      guard move else { return earlier }
      return rename(from: (folder, earlier), to: (folder, current), kind: kind, text: text) ? current : earlier
    }
  }

  /// Moves the earlier folder's file `name` into the current folder when the current folder has none for it, so both
  /// folders being there hides no document's comments. Returns the folder that holds the file to use. With `move`
  /// false nothing changes.
  public static func settleFile(_ name: String, from earlier: Int32, into current: Int32, kind: String, move: Bool = true) -> Int32 {
    guard !exists(name, in: current), exists(name, in: earlier) else { return current }
    guard move else { return earlier }
    return rename(from: (earlier, name), to: (current, name), kind: kind, text: nil) ? current : earlier
  }

  /// Moves values AppKit saved under keys that hold the earlier name to the keys with the current one, when nothing
  /// is saved under the current key. A default cannot be renamed, so the value is set under the current key and the
  /// earlier key removed, in the same domain.
  public static func moveDefaults(_ current: String, keys: [(String) -> String], in defaults: UserDefaults, kind: String) {
    guard let earlier = table[current] else { return }
    var moved = 0
    for key in keys where defaults.object(forKey: key(current)) == nil {
      guard let value = defaults.object(forKey: key(earlier)) else { continue }
      defaults.set(value, forKey: key(current))
      defaults.removeObject(forKey: key(earlier))
      moved += 1
    }
    if moved > 0 { logger.notice("\(kind, privacy: .public) result=moved") }
  }

  private static func exists(_ name: String, in folder: Int32) -> Bool {
    var info = stat()
    return fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT
  }

  private static func rename(from source: (Int32, String), to target: (Int32, String), kind: String, text: String?) -> Bool {
    func fail(_ reason: String) -> Bool {
      logger.notice("\(kind, privacy: .public) result=kept-earlier reason=\(reason, privacy: .public)")
      return false
    }
    var info = stat()
    guard fstatat(source.0, source.1, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return fail("errno=\(errno)") }
    let type = info.st_mode & S_IFMT
    guard type == S_IFDIR || type == S_IFREG else { return fail("type") }
    var marker: Int32 = -1
    defer { if marker >= 0 { close(marker) } }
    if let text {
      guard type == S_IFREG, let earlierText = table[text] else { return fail("type") }
      marker = openat(source.0, source.1, O_RDWR | O_NOFOLLOW | O_NONBLOCK)
      guard marker >= 0 else { return fail("errno=\(errno)") }
      var buffer = [UInt8](repeating: 0, count: 1_024)
      let count = pread(marker, &buffer, buffer.count, 0)
      guard count >= 0, Array(buffer[..<count]) == Array(earlierText.utf8) else { return fail("text") }
    }
    guard renameatx_np(source.0, source.1, target.0, target.1, UInt32(RENAME_EXCL)) == 0 else { return fail("errno=\(errno)") }
    if let text {
      let bytes = Array(text.utf8)
      // The current text is longer than the earlier one, so a failed write leaves the earlier text whole.
      guard pwrite(marker, bytes, bytes.count, 0) == bytes.count, ftruncate(marker, off_t(bytes.count)) == 0, fsync(marker) == 0 else {
        let code = errno
        if renameatx_np(target.0, target.1, source.0, source.1, UInt32(RENAME_EXCL)) == 0 { return fail("errno=\(code)") }
        logger.notice("\(kind, privacy: .public) result=failed errno=\(code, privacy: .public)")
        return true
      }
    }
    logger.notice("\(kind, privacy: .public) result=moved")
    return true
  }
}
