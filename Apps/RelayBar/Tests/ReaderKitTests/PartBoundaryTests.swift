import Foundation
import XCTest

/// What the store's parts may not know. They know the library only through its folder index, never which side it is
/// on (`isRemote`) or the index's concrete type; and they name no kind of file, asking the place's kind catalog
/// instead, so a new kind needs no edit to them.
final class PartBoundaryTests: XCTestCase {
  /// The parts' own files, and the part declarations kept elsewhere (Quick Open's rows of the search part).
  private static var partSources: [(name: String, text: String)] {
    get throws {
      let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Sources/ReaderKit").standardizedFileURL
      var found: [(String, String)] = []
      for name in ["Transfers", "FileMutations", "LibraryScans", "LibrarySearchState", "FileWork"] {
        found.append((name, try String(contentsOf: sources.appendingPathComponent("Store/\(name).swift"), encoding: .utf8)))
      }
      let quickOpen = try String(contentsOf: sources.appendingPathComponent("Search/QuickOpen.swift"), encoding: .utf8)
      found.append(("QuickOpen (search part)", extensions(of: "LibrarySearchState", in: quickOpen).joined(separator: "\n")))
      return found
    }
  }

  func testThePartsKnowTheLibraryOnlyThroughItsFolderIndex() throws {
    var found: [String] = []
    for (name, text) in try Self.partSources {
      found += Self.sideNames(in: text).map { "\(name): \($0)" }
    }
    XCTAssertFalse(try Self.partSources.last!.text.isEmpty, "Quick Open's part of the search was found")
    XCTAssertEqual(found, [], "A part names the side of the library or a concrete folder index")
  }

  func testThePartsNameNoKindOfFile() throws {
    var found: [String] = []
    for (name, text) in try Self.partSources {
      found += Self.kindNames(in: text).map { "\(name): \($0)" }
    }
    XCTAssertEqual(found, [], "A part names a kind of file")
  }

  // MARK: The checks check themselves

  func testTheSideCheckFindsEachForm() {
    XCTAssertEqual(Self.sideNames(in: "  guard host.isRemote else { return }"), ["isRemote"])
    XCTAssertEqual(Self.sideNames(in: "  let tree: RemoteFolderIndex? = nil"), ["RemoteFolderIndex"])
    XCTAssertEqual(Self.sideNames(in: "  var localFolders: LocalFolderIndex? { get }"), ["localFolders", "LocalFolderIndex"])
    XCTAssertEqual(Self.sideNames(in: "  if let tree = host.remoteFolders { }"), ["remoteFolders"])
    XCTAssertEqual(Self.sideNames(in: "  // isRemote, RemoteFolderIndex: a comment says what it likes"), [])
    XCTAssertEqual(Self.sideNames(in: "  let index = host.folderIndex; let caps = index?.capabilities"), [])
  }

  func testTheKindCheckFindsEachForm() {
    XCTAssertEqual(Self.kindNames(in: #"  return "Archive and delete are available for images and video.""#), ["image", "video"])
    XCTAssertEqual(Self.kindNames(in: "  if photo.format == .markdown || photo.viewer == .pdf { }"), [".markdown", ".pdf"])
    XCTAssertEqual(Self.kindNames(in: "  guard AssetCompanionNames.isPrimary(name) else { return }"), ["AssetCompanionNames"])
    XCTAssertEqual(Self.kindNames(in: "  let set = PreviewFileTypes.video"), ["PreviewFileTypes"])
    XCTAssertEqual(Self.kindNames(in: #"  let id: FileKindID = "html""#), ["html"])
    XCTAssertEqual(Self.kindNames(in: "  /// Markdown and HTML pages, in a comment"), [])
    XCTAssertEqual(Self.kindNames(in: "  case .text(_, let line) = hit.match; let photo = found.photo"), [])
    XCTAssertEqual(Self.kindNames(in: #"  "Companion files are managed with their \(owners)""#), [])
  }

  // MARK: The checks

  /// The names in `source`, outside comments, that tell which side a library is on or name a concrete index.
  static func sideNames(in source: String) -> [String] {
    let code = withoutComments(source)
    return matches(of: #"\b(isRemote|remoteFolders|localFolders|RemoteFolderIndex|LocalFolderIndex)\b"#, in: code)
  }

  /// The kinds of file `source` names outside comments: a kind's case, the tables of extensions by kind, or a kind's
  /// name in a string.
  static func kindNames(in source: String) -> [String] {
    let code = withoutComments(source)
    let members = matches(of: #"(?<![\w"])\.(markdown|pdf|image|video|page|html|notebook|table)\b"#, in: code, group: 0)
    let tables = matches(of: #"\b(AssetCompanionNames|PreviewFileTypes|BuiltInKinds)\b"#, in: code)
    var words: [String] = []
    for literal in matches(of: #""(?:[^"\\\n]|\\.)*""#, in: code, group: 0) {
      words += matches(of: #"(?i)\b(markdown|pdf|html|image|video|notebook)s?\b"#, in: literal).map { $0.lowercased() }
    }
    return members + tables + words
  }

  /// The bodies of every `extension <type>` in `source`.
  static func extensions(of type: String, in source: String) -> [String] {
    let ns = source as NSString
    let opening = try! NSRegularExpression(pattern: #"(?m)^\s*(?:public\s+)?extension\s+"# + type + #"\b"#)
    return opening.matches(in: source, range: NSRange(location: 0, length: ns.length)).compactMap { match in
      var index = match.range.location + match.range.length
      while index < ns.length, ns.character(at: index) != 123 { index += 1 }
      var level = 0, end = index
      while end < ns.length {
        let c = ns.character(at: end)
        if c == 123 { level += 1 } else if c == 125 { level -= 1; if level == 0 { break } }
        end += 1
      }
      return end < ns.length ? ns.substring(with: NSRange(location: index, length: end - index + 1)) : nil
    }
  }

  private static func matches(of pattern: String, in text: String, group: Int = 1) -> [String] {
    let regex = try! NSRegularExpression(pattern: pattern)
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: group)) }
  }

  private static func withoutComments(_ text: String) -> String {
    text.components(separatedBy: "\n").map { line -> String in
      guard let range = line.range(of: "//") else { return line }
      return String(line[..<range.lowerBound])
    }.joined(separator: "\n")
  }
}
