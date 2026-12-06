import Foundation

/// A JSON value that keeps what the reader does not interpret exactly as it was read: the order of an object's keys and
/// the spelling of each number. A comments file another program edited is written back with its own fields intact.
public indirect enum CommentsJSON: Equatable, Sendable {
  case object([(key: String, value: CommentsJSON)])
  case array([CommentsJSON])
  case string(String)
  /// The number as written in the file.
  case number(String)
  case bool(Bool)
  case null

  public static func == (a: CommentsJSON, b: CommentsJSON) -> Bool {
    switch (a, b) {
    case (.object(let x), .object(let y)): return x.count == y.count && zip(x, y).allSatisfy { $0.key == $1.key && $0.value == $1.value }
    case (.array(let x), .array(let y)): return x == y
    case (.string(let x), .string(let y)): return x == y
    case (.number(let x), .number(let y)): return x == y
    case (.bool(let x), .bool(let y)): return x == y
    case (.null, .null): return true
    default: return false
    }
  }

  public var string: String? { if case .string(let value) = self { return value }; return nil }
  public var array: [CommentsJSON]? { if case .array(let value) = self { return value }; return nil }
  public var isObject: Bool { if case .object = self { return true }; return false }
  /// A whole number written without a fraction or exponent.
  public var integer: Int? {
    guard case .number(let text) = self, !text.contains(where: { ".eE".contains($0) }) else { return nil }
    return Int(text)
  }

  public subscript(key: String) -> CommentsJSON? {
    guard case .object(let pairs) = self else { return nil }
    return pairs.first { $0.key == key }?.value
  }

  /// Sets a field, keeping its place when it exists and adding it at the end otherwise. Nil removes it.
  public mutating func set(_ key: String, _ value: CommentsJSON?) {
    guard case .object(var pairs) = self else { return }
    if let index = pairs.firstIndex(where: { $0.key == key }) {
      if let value { pairs[index].value = value } else { pairs.remove(at: index) }
    } else if let value { pairs.append((key, value)) }
    self = .object(pairs)
  }

  // MARK: Reading

  public struct SyntaxError: Error, Equatable {}

  /// Parses one JSON text. Duplicate keys, nesting deeper than 64 levels and anything after the value are refused.
  public static func parse(_ data: Data) throws -> CommentsJSON {
    var reader = Reader(bytes: Array(data))
    if reader.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { reader.index = 3 }
    let value = try reader.value(depth: 0)
    reader.skipSpace()
    guard reader.index == reader.bytes.count else { throw SyntaxError() }
    return value
  }

  private struct Reader {
    let bytes: [UInt8]
    var index = 0

    mutating func skipSpace() {
      while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
    }

    mutating func value(depth: Int) throws -> CommentsJSON {
      guard depth < 64 else { throw SyntaxError() }
      skipSpace()
      guard index < bytes.count else { throw SyntaxError() }
      switch bytes[index] {
      case UInt8(ascii: "{"):
        index += 1
        var pairs: [(key: String, value: CommentsJSON)] = []
        var keys = Set<String>()
        skipSpace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") { index += 1; return .object(pairs) }
        while true {
          skipSpace()
          guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw SyntaxError() }
          let key = try string()
          guard keys.insert(key).inserted else { throw SyntaxError() }
          skipSpace()
          guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { throw SyntaxError() }
          index += 1
          pairs.append((key, try value(depth: depth + 1)))
          skipSpace()
          guard index < bytes.count else { throw SyntaxError() }
          if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
          if bytes[index] == UInt8(ascii: "}") { index += 1; return .object(pairs) }
          throw SyntaxError()
        }
      case UInt8(ascii: "["):
        index += 1
        var items: [CommentsJSON] = []
        skipSpace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "]") { index += 1; return .array(items) }
        while true {
          items.append(try value(depth: depth + 1))
          skipSpace()
          guard index < bytes.count else { throw SyntaxError() }
          if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
          if bytes[index] == UInt8(ascii: "]") { index += 1; return .array(items) }
          throw SyntaxError()
        }
      case UInt8(ascii: "\""): return .string(try string())
      case UInt8(ascii: "t"): try literal("true"); return .bool(true)
      case UInt8(ascii: "f"): try literal("false"); return .bool(false)
      case UInt8(ascii: "n"): try literal("null"); return .null
      default: return .number(try number())
      }
    }

    mutating func literal(_ word: String) throws {
      let expected = Array(word.utf8)
      guard bytes.count - index >= expected.count, Array(bytes[index..<index + expected.count]) == expected else { throw SyntaxError() }
      index += expected.count
    }

    mutating func number() throws -> String {
      let start = index
      func digits() -> Int {
        let from = index
        while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
        return index - from
      }
      if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
      guard index < bytes.count else { throw SyntaxError() }
      if bytes[index] == UInt8(ascii: "0") { index += 1 } else if digits() == 0 { throw SyntaxError() }
      if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
        index += 1
        guard digits() > 0 else { throw SyntaxError() }
      }
      if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
        index += 1
        if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") { index += 1 }
        guard digits() > 0 else { throw SyntaxError() }
      }
      return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    mutating func hex4() throws -> UInt32 {
      guard bytes.count - index >= 4 else { throw SyntaxError() }
      var value: UInt32 = 0
      for _ in 0..<4 {
        let byte = bytes[index]; index += 1
        let digit: UInt8
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = byte - UInt8(ascii: "A") + 10
        default: throw SyntaxError()
        }
        value = value << 4 | UInt32(digit)
      }
      return value
    }

    mutating func string() throws -> String {
      index += 1
      var scalars = String.UnicodeScalarView()
      var run: [UInt8] = []
      func flush() throws {
        guard !run.isEmpty else { return }
        guard let text = String(bytes: run, encoding: .utf8) else { throw SyntaxError() }
        scalars.append(contentsOf: text.unicodeScalars); run.removeAll(keepingCapacity: true)
      }
      while true {
        guard index < bytes.count else { throw SyntaxError() }
        let byte = bytes[index]; index += 1
        switch byte {
        case UInt8(ascii: "\""):
          try flush()
          return String(scalars)
        case UInt8(ascii: "\\"):
          try flush()
          guard index < bytes.count else { throw SyntaxError() }
          let escape = bytes[index]; index += 1
          switch escape {
          case UInt8(ascii: "\""): scalars.append("\"")
          case UInt8(ascii: "\\"): scalars.append("\\")
          case UInt8(ascii: "/"): scalars.append("/")
          case UInt8(ascii: "b"): scalars.append("\u{08}")
          case UInt8(ascii: "f"): scalars.append("\u{0C}")
          case UInt8(ascii: "n"): scalars.append("\n")
          case UInt8(ascii: "r"): scalars.append("\r")
          case UInt8(ascii: "t"): scalars.append("\t")
          case UInt8(ascii: "u"):
            var code = try hex4()
            if (0xD800...0xDBFF).contains(code) {
              guard bytes.count - index >= 6, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u") else { throw SyntaxError() }
              index += 2
              let low = try hex4()
              guard (0xDC00...0xDFFF).contains(low) else { throw SyntaxError() }
              code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(code) else { throw SyntaxError() }
            scalars.append(scalar)
          default: throw SyntaxError()
          }
        default:
          guard byte >= 0x20 else { throw SyntaxError() }
          run.append(byte)
        }
      }
    }
  }

  // MARK: Writing

  /// Indented with two spaces, one field per line, ending with a newline.
  public func encoded() -> Data {
    var output = ""
    write(into: &output, indent: "")
    output += "\n"
    return Data(output.utf8)
  }

  private func write(into output: inout String, indent: String) {
    switch self {
    case .object(let pairs):
      guard !pairs.isEmpty else { output += "{}"; return }
      let inner = indent + "  "
      output += "{\n"
      for (offset, pair) in pairs.enumerated() {
        output += inner; Self.quote(pair.key, into: &output); output += ": "
        pair.value.write(into: &output, indent: inner)
        output += offset == pairs.count - 1 ? "\n" : ",\n"
      }
      output += indent + "}"
    case .array(let items):
      guard !items.isEmpty else { output += "[]"; return }
      let inner = indent + "  "
      output += "[\n"
      for (offset, item) in items.enumerated() {
        output += inner
        item.write(into: &output, indent: inner)
        output += offset == items.count - 1 ? "\n" : ",\n"
      }
      output += indent + "]"
    case .string(let value): Self.quote(value, into: &output)
    case .number(let text): output += text
    case .bool(let value): output += value ? "true" : "false"
    case .null: output += "null"
    }
  }

  private static func quote(_ value: String, into output: inout String) {
    output += "\""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\"": output += "\\\""
      case "\\": output += "\\\\"
      case "\n": output += "\\n"
      case "\r": output += "\\r"
      case "\t": output += "\\t"
      case "\u{08}": output += "\\b"
      case "\u{0C}": output += "\\f"
      // Line and paragraph separators end a line in some readers; escaped, the file stays one value per line.
      case "\u{2028}", "\u{2029}": output += String(format: "\\u%04x", scalar.value)
      default:
        if scalar.value < 0x20 { output += String(format: "\\u%04x", scalar.value) } else { output.unicodeScalars.append(scalar) }
      }
    }
    output += "\""
  }
}
