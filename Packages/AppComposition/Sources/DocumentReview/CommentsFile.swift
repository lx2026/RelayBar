import Foundation

public enum CommentStatus: String, Equatable, Sendable { case open, resolved }

/// How the document was drawn when the passage was chosen.
public enum CommentView: String, Equatable, Sendable { case rendered, source }

/// The passage a comment is attached to, with the text read just before and after it on the page.
public struct CommentQuote: Equatable, Sendable {
  public var exact: String
  public var prefix: String
  public var suffix: String
  public init(exact: String, prefix: String = "", suffix: String = "") {
    self.exact = exact; self.prefix = prefix; self.suffix = suffix
  }
}

/// 1-based lines of the document's own source, both ends included.
public struct CommentLineRange: Equatable, Hashable, Sendable {
  public var start: Int
  public var end: Int
  public init(start: Int, end: Int) { self.start = start; self.end = max(start, end) }
}

/// Where a passage was in the page's text when it was chosen, in the view the comment records: UTF-16 offsets into
/// the text as the reader reads it (each run of white space one space, a space between blocks), and, among the places
/// with the same words and the same text around them, how many there were and which one it was, from 0.
public struct CommentPosition: Equatable, Sendable {
  public var start: Int
  public var end: Int
  public var matches: Int
  public var match: Int
  public init(start: Int, end: Int, matches: Int = 1, match: Int = 0) {
    self.start = start; self.end = end; self.matches = matches; self.match = match
  }
  /// Nil unless the four numbers can describe a place.
  public init?(_ values: [Int]) {
    guard values.count == 4, values[0] >= 0, values[1] > values[0], values[2] >= 1, values[3] >= 0, values[3] < values[2] else { return nil }
    self.init(start: values[0], end: values[1], matches: values[2], match: values[3])
  }
  public var values: [Int] { [start, end, matches, match] }
}

/// A reply another program added. The reader shows replies and never writes them.
public struct CommentReply: Equatable, Sendable {
  public let author: String?
  public let created: Date?
  public let body: String
}

public struct ReaderComment: Identifiable, Equatable, Sendable {
  public let id: String
  public var created: Date?
  public var edited: Date?
  public var status: CommentStatus
  public var body: String
  public var quote: CommentQuote
  public var lines: CommentLineRange?
  public var view: CommentView
  /// Where the passage was in `view` when it was chosen; nil in files written before positions were recorded.
  public var position: CommentPosition?
  public var replies: [CommentReply]
  public init(id: String = UUID().uuidString, created: Date? = Date(), edited: Date? = nil, status: CommentStatus = .open,
              body: String, quote: CommentQuote, lines: CommentLineRange? = nil, view: CommentView = .rendered,
              position: CommentPosition? = nil, replies: [CommentReply] = []) {
    self.id = id; self.created = created; self.edited = edited; self.status = status; self.body = body
    self.quote = quote; self.lines = lines; self.view = view; self.position = position; self.replies = replies
  }
}

/// What the reader records about the document a comments file belongs to.
public struct CommentDocumentFacts: Equatable, Sendable {
  public var name: String
  public var sha256: String?
  public var modified: Date?
  public init(name: String, sha256: String? = nil, modified: Date? = nil) {
    self.name = name; self.sha256 = sha256; self.modified = modified
  }
}

/// One change the person made. Each write applies exactly one, by id, to the file as it is on disk then.
public enum CommentChange: Equatable, Sendable {
  case add(ReaderComment)
  case edit(id: String, body: String)
  case setStatus(id: String, CommentStatus)
  case delete(id: String)
}

public enum CommentsError: Error, Equatable, LocalizedError {
  /// The file is not a version 1 comments file the reader can read. It is never overwritten.
  case unreadable
  /// Another program removed the comment since it was shown.
  case missingComment
  case limit(String)
  public var errorDescription: String? {
    switch self {
    case .unreadable: return CommentsFile.unreadableMessage
    case .missingComment: return "This comment was removed by another program."
    case .limit(let message): return message
    }
  }
}

/// A version 1 comments file. Fields the reader does not know, at every level, are kept as they were read.
public struct CommentsFile: Equatable, Sendable {
  public static let format = "relaybar-comments"
  /// The `format` an earlier build wrote. RelayBar 40 moved such files into the comments folder without rewriting
  /// them, so they are still read; a save writes `format`.
  public static let earlierFormat = "frame-comments"
  public static let version = 1
  public static let answerInstructions = "Set a comment’s status to `resolved` or append a reply with `author`, `created` and `body` to its `replies`, leaving every other field as it is."
  public static let about = "Review comments made in RelayBar on the document below. Each comment quotes the passage it is attached to. Lines are 1-based lines of the document's source as it was when this file was last written. " + answerInstructions
  public static let unreadableMessage = "Comments file can't be read"
  public static let maximumBytes = 1 << 20
  public static let maximumComments = 500
  public static let maximumBody = 10_000
  public static let maximumQuote = 2_000
  public static let maximumContext = 64
  /// The reserved folder beside a document, and the folder inside it that holds comments.
  public static let folder = ".relaybar"
  public static let subfolder = "comments"

  public private(set) var json: CommentsJSON
  public private(set) var comments: [ReaderComment]

  /// Reads a file another program may have written. Anything that is not a version 1 comments file, in either `format`,
  /// is refused.
  public init(data: Data) throws {
    guard data.count <= Self.maximumBytes, let json = try? CommentsJSON.parse(data) else { throw CommentsError.unreadable }
    guard json.isObject, let format = json["format"]?.string, [Self.format, Self.earlierFormat].contains(format),
          json["version"]?.integer == Self.version,
          json["document"].map(\.isObject) ?? true, json["about"].map({ $0.string != nil }) ?? true else { throw CommentsError.unreadable }
    let items = json["comments"].map { $0.array } ?? []
    guard let items, items.count <= Self.maximumComments else { throw CommentsError.unreadable }
    var seen = Set<String>()
    comments = try items.map { item in
      let comment = try Self.comment(item)
      guard seen.insert(comment.id).inserted else { throw CommentsError.unreadable }
      return comment
    }
    self.json = json
  }

  /// A file with no comments yet, for the document named.
  public init(document: CommentDocumentFacts) {
    json = .object([("format", .string(Self.format)), ("version", .number(String(Self.version))), ("about", .string(Self.about)),
                    ("document", .object([])), ("comments", .array([]))])
    comments = []
    update(document: document, lines: [:])
  }

  public func encoded() throws -> Data {
    let data = json.encoded()
    guard data.count <= Self.maximumBytes else { throw CommentsError.limit("A comments file can hold at most 1 MiB.") }
    return data
  }

  /// Applies `change` to `existing` (or a new file for `document`), updates the document facts and lines, and encodes it.
  public static func mutated(from existing: CommentsFile?, applying change: CommentChange,
                             document: CommentDocumentFacts, lines: [String: CommentLineRange]) throws -> (file: CommentsFile, data: Data) {
    var file = existing ?? CommentsFile(document: document)
    try file.apply(change)
    file.update(document: document, lines: lines)
    return (file, try file.encoded())
  }

  /// A concurrent edit gets one fresh read and reapplication. Never repeat an ambiguous write failure.
  public static func saving<Version: Sendable, Result: Sendable>(
    _ change: CommentChange, document: CommentDocumentFacts, lines: [String: CommentLineRange],
    isolation: isolated (any Actor)? = #isolation,
    read: () async throws -> (CommentsFile?, Version),
    write: (Data, Version, CommentsFile) async throws -> Result,
    conflict: (Error) -> Bool
  ) async throws -> Result {
    var retried = false
    while true {
      do {
        try Task.checkCancellation()
        let (prior, version) = try await read()
        let (file, data) = try mutated(from: prior, applying: change, document: document, lines: lines)
        try Task.checkCancellation()
        return try await write(data, version, file)
      } catch where !retried && conflict(error) { retried = true }
    }
  }

  /// Where the comments on `documentPath` (relative to the library, "/"-separated) are kept, relative to the library.
  public static func path(for documentPath: String) -> String {
    let parts = documentPath.pathParts()
    let name = parts.last ?? documentPath
    return (parts.dropLast() + [folder, subfolder, name + ".json"]).joined(separator: "/")
  }

  /// Applies one change to the comments as they are now.
  public mutating func apply(_ change: CommentChange, now: Date = Date()) throws {
    var items = json["comments"]?.array ?? []
    func index(of id: String) throws -> Int {
      guard let index = comments.firstIndex(where: { $0.id == id }) else { throw CommentsError.missingComment }
      return index
    }
    switch change {
    case .add(let comment):
      guard comments.count < Self.maximumComments else {
        throw CommentsError.limit("This document already has \(Self.maximumComments) comments, the most a file can hold.")
      }
      try Self.check(comment)
      guard !comments.contains(where: { $0.id == comment.id }) else { throw CommentsError.limit("A comment with this id exists.") }
      items.append(Self.json(for: comment))
      comments.append(comment)
    case .edit(let id, let body):
      let index = try index(of: id)
      guard body.count <= Self.maximumBody else { throw CommentsError.limit("A comment can be at most 10,000 characters.") }
      var item = items[index]
      item.set("body", .string(body))
      Self.insert(&item, "edited", .string(Self.timestamp(now)), after: "created")
      items[index] = item
      comments[index].body = body; comments[index].edited = Self.date(Self.timestamp(now))
    case .setStatus(let id, let status):
      let index = try index(of: id)
      items[index].set("status", .string(status.rawValue))
      comments[index].status = status
    case .delete(let id):
      let index = try index(of: id)
      items.remove(at: index); comments.remove(at: index)
    }
    json.set("comments", .array(items))
  }

  /// Records the document's name, hash and modified time and the lines where each comment was found. Every save goes
  /// through here, so it also writes the current `format`.
  public mutating func update(document: CommentDocumentFacts, lines: [String: CommentLineRange]) {
    json.set("format", .string(Self.format))
    var record = json["document"] ?? .object([])
    record.set("name", .string(document.name))
    record.set("path", .string("../../" + document.name))
    if let sha256 = document.sha256 { record.set("sha256", .string(sha256)) }
    if let modified = document.modified { record.set("modified", .string(Self.timestamp(modified))) }
    json.set("document", record)
    if json["about"] == nil { json.set("about", .string(Self.about)) }
    guard !lines.isEmpty, var items = json["comments"]?.array else { return }
    for (index, comment) in comments.enumerated() {
      guard let range = lines[comment.id] else { continue }
      Self.insert(&items[index], "lines", .object([("start", .number(String(range.start))), ("end", .number(String(range.end)))]), after: "quote")
      comments[index].lines = range
    }
    json.set("comments", .array(items))
  }

  // MARK: Fields

  public static func timestamp(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle()) }

  public static func date(_ text: String?) -> Date? {
    guard let text else { return nil }
    return (try? Date.ISO8601FormatStyle().parse(text)) ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
  }

  private static func check(_ comment: ReaderComment) throws {
    guard !comment.quote.exact.isEmpty, comment.quote.exact.count <= maximumQuote else {
      throw CommentsError.limit("A passage can be at most 2,000 characters.")
    }
    guard comment.body.count <= maximumBody else { throw CommentsError.limit("A comment can be at most 10,000 characters.") }
    guard comment.quote.prefix.count <= maximumContext, comment.quote.suffix.count <= maximumContext else {
      throw CommentsError.limit("The text around a passage is kept to 64 characters.")
    }
  }

  private static func insert(_ object: inout CommentsJSON, _ key: String, _ value: CommentsJSON, after previous: String) {
    guard object[key] == nil, case .object(var pairs) = object, let index = pairs.firstIndex(where: { $0.key == previous }) else {
      object.set(key, value); return
    }
    pairs.insert((key, value), at: index + 1)
    object = .object(pairs)
  }

  private static func json(for comment: ReaderComment) -> CommentsJSON {
    var pairs: [(key: String, value: CommentsJSON)] = [("id", .string(comment.id))]
    if let created = comment.created { pairs.append(("created", .string(timestamp(created)))) }
    if let edited = comment.edited { pairs.append(("edited", .string(timestamp(edited)))) }
    pairs += [("status", .string(comment.status.rawValue)), ("body", .string(comment.body)),
              ("quote", .object([("exact", .string(comment.quote.exact)), ("prefix", .string(comment.quote.prefix)),
                                 ("suffix", .string(comment.quote.suffix))]))]
    if let lines = comment.lines {
      pairs.append(("lines", .object([("start", .number(String(lines.start))), ("end", .number(String(lines.end)))])))
    }
    pairs.append(("view", .string(comment.view.rawValue)))
    // A field earlier builds do not know: they read the comment without it and keep it when they write the file.
    if let position = comment.position {
      pairs.append(("position", .object([("start", .number(String(position.start))), ("end", .number(String(position.end))),
                                        ("matches", .number(String(position.matches))), ("match", .number(String(position.match)))])))
    }
    return .object(pairs)
  }

  private static func comment(_ item: CommentsJSON) throws -> ReaderComment {
    guard item.isObject, let id = item["id"]?.string, !id.isEmpty, id.count <= 200,
          let body = item["body"]?.string, body.count <= maximumBody,
          let status = item["status"]?.string.flatMap(CommentStatus.init(rawValue:)),
          let quote = item["quote"], quote.isObject, let exact = quote["exact"]?.string, !exact.isEmpty, exact.count <= maximumQuote
    else { throw CommentsError.unreadable }
    func optionalString(_ value: CommentsJSON?) throws -> String? {
      guard let value else { return nil }
      if case .null = value { return nil }
      guard let text = value.string else { throw CommentsError.unreadable }
      return text
    }
    let prefix = try optionalString(quote["prefix"]) ?? "", suffix = try optionalString(quote["suffix"]) ?? ""
    guard prefix.count <= maximumContext, suffix.count <= maximumContext else { throw CommentsError.unreadable }
    let created = try optionalString(item["created"]), edited = try optionalString(item["edited"])
    var lines: CommentLineRange?
    if let value = item["lines"], value != .null {
      guard let start = value["start"]?.integer, let end = value["end"]?.integer, start >= 1, end >= start else { throw CommentsError.unreadable }
      lines = CommentLineRange(start: start, end: end)
    }
    let view = try optionalString(item["view"]).map { text -> CommentView in
      guard let view = CommentView(rawValue: text) else { throw CommentsError.unreadable }
      return view
    } ?? .rendered
    var replies: [CommentReply] = []
    if let value = item["replies"], value != .null {
      guard let list = value.array else { throw CommentsError.unreadable }
      replies = try list.map { reply in
        guard reply.isObject, let body = reply["body"]?.string else { throw CommentsError.unreadable }
        return CommentReply(author: try optionalString(reply["author"]), created: date(try optionalString(reply["created"])),
                            body: body)
      }
    }
    // Only a help in finding the passage: a position another program spoiled is left out, not refused.
    let position = item["position"].flatMap { value -> CommentPosition? in
      let numbers = ["start", "end", "matches", "match"].compactMap { value[$0]?.integer }
      return numbers.count == 4 ? CommentPosition(numbers) : nil
    }
    return ReaderComment(id: id, created: date(created), edited: date(edited), status: status, body: body,
                        quote: CommentQuote(exact: exact, prefix: prefix, suffix: suffix), lines: lines, view: view,
                        position: position, replies: replies)
  }
}
