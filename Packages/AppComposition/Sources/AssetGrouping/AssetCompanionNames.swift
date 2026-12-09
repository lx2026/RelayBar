import PreviewSupport
import ReaderCore
import Foundation

/// Shared filename grouping, independent of companion extension or suffix vocabulary.
public enum AssetCompanionNames {
  public static func isDocument(_ path: String) -> Bool {
    let ext = (path as NSString).pathExtension.lowercased()
    return PreviewFileTypes.markdown.contains(ext) || PreviewFileTypes.html.contains(ext)
  }
  public static func isPrimary(_ path: String) -> Bool { isMedia(path) || isDocument(path) }
  /// Whether a file owns companions wherever every shipped kind addition is on: how archives, exports and a host's
  /// listing group files, which do not change with a place's plugins.
  public static func isMedia(_ path: String) -> Bool { isMedia(path, media: allMedia) }
  /// Whether a file owns companions in a place whose media extensions are `media` (`PlaceKinds.mediaExtensions`).
  public static func isMedia(_ path: String, media: Set<String>) -> Bool {
    media.contains((path as NSString).pathExtension.lowercased())
  }
  /// Images and video, with every shipped kind addition's extensions.
  private static let allMedia = PreviewFileTypes.coreImages.union(PreviewFileTypes.video)
    .union(KindAddition.shipped.flatMap(\.extensions))
  /// Extensions that could own companions when v1 archives were introduced.
  public static let originalArchiveMedia = PreviewFileTypes.coreImages.union(PreviewFileTypes.video)
  public static let originalArchivePrimaries = originalArchiveMedia.union(PreviewFileTypes.html).union(["md", "markdown"])

  public static func validArchiveMembers(_ paths: [String]) -> Bool {
    guard let owner = paths.first, isPrimary(owner) else { return false }
    let files = Array(paths.dropFirst())
    if groups(media: [owner], files: files)[owner, default: []].count == files.count { return true }
    guard originalArchiveMedia.contains((owner as NSString).pathExtension.lowercased()) else { return false }
    let legacy = groups(media: [owner], files: files) { path in
      originalArchivePrimaries.contains((path as NSString).pathExtension.lowercased())
    }
    return legacy[owner, default: []].count == files.count
  }

  /// Longest dot-delimited prefix wins. Full media filenames beat equal stems;
  /// ambiguous stems remain ungrouped. Paths include the folder, preventing cross-folder matches.
  public static func groups(media: [String], files: [String]) -> [String: [String]] {
    groups(media: media, files: files, excluding: isPrimary)
  }

  /// Names are matched as before, as Swift characters, and a match must then be the owner's own bytes: two Unicode
  /// spellings of one name are two files on the host. An owner whose name has another spelling among the owners is
  /// ambiguous and gets no companions, so a group, and anything deleted or archived with it, never takes a file that
  /// belongs to the other spelling. (A byte compare here rather than DocumentReview's `isSamePath`, which this target
  /// does not depend on.)
  private static func groups(media: [String], files: [String], excluding primary: (String) -> Bool) -> [String: [String]] {
    func sameBytes(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }
    let owners = media.filter(isMedia)
    let exact = Dictionary(grouping: owners) { $0 }
    let stems = Dictionary(grouping: owners) { ($0 as NSString).deletingPathExtension }
    var result: [String: [String]] = [:]
    for file in files where !primary(file) && exact[file] == nil && !(file as NSString).lastPathComponent.hasPrefix(".") {
      var prefix = file
      while !(prefix as NSString).pathExtension.isEmpty {
        prefix = (prefix as NSString).deletingPathExtension
        if let same = exact[prefix] {
          if same.allSatisfy({ sameBytes($0, prefix) }) { result[same[0], default: []].append(file) }
          break
        }
        if let owners = stems[prefix] {
          if owners.count == 1, sameBytes((owners[0] as NSString).deletingPathExtension, prefix) {
            result[owners[0], default: []].append(file)
          }
          break
        }
      }
    }
    for owner in Array(result.keys) {
      let stem = (owner as NSString).deletingPathExtension
      func rank(_ path: String) -> Int {
        guard (path as NSString).pathExtension.lowercased() == "json" else { return 3 }
        let base = (path as NSString).deletingPathExtension
        return base == owner ? 0 : base == stem ? 1 : 2
      }
      result[owner]?.sort { rank($0) == rank($1) ? $0 < $1 : rank($0) < rank($1) }
    }
    return result
  }
}
