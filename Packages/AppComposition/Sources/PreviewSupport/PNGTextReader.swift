import CZlib
import Foundation

public enum PNGTextReader {
  private static let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])

  public static func read(from url: URL) throws -> [String: String] {
    read(data: try Data(contentsOf: url, options: [.mappedIfSafe]))
  }

  public static func read(data: Data) -> [String: String] {
    guard data.count >= signature.count, data.prefix(signature.count) == signature else {
      return [:]
    }
    return data.withUnsafeBytes { buffer in
      var offset = signature.count
      var values: [String: String] = [:]
      var remaining = PreviewLimits.pngText
      while remaining > 0, offset + 12 <= buffer.count {
        let length = Int(UInt32(bigEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        let tag = UInt32(bigEndian: buffer.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
        let end = offset + 12 + length
        guard end <= buffer.count else { break }
        defer { offset = end }
        // Read the payload only for text. Image chunks can number in the thousands.
        let payload = (data.startIndex + offset + 8)..<(data.startIndex + end - 4)
        let entry: (key: String, value: String, bytes: Int)?
        switch tag {
        case 0x74455874: entry = parseText(data[payload])              // tEXt
        case 0x7A545874: entry = parseCompressedText(data[payload])    // zTXt
        case 0x69545874: entry = parseInternationalText(data[payload]) // iTXt
        case 0x49454E44: return values                                 // IEND
        default: continue
        }
        if let entry, entry.bytes <= min(PreviewLimits.pngChunk, remaining) {
          values[entry.key] = entry.value
          remaining -= entry.bytes
        }
      }
      return values
    }
  }

  private static func parseText(_ payload: Data) -> (key: String, value: String, bytes: Int)? {
    guard let separator = payload.firstIndex(of: 0) else { return nil }
    guard (1...79).contains(separator - payload.startIndex) else { return nil }
    let key = decodeLatin1(payload[..<separator])
    let bytes = payload[payload.index(after: separator)...]
    guard bytes.count <= PreviewLimits.pngChunk else { return nil }
    let value = decodeLatin1(bytes)
    guard !key.isEmpty else { return nil }
    return (key, value, bytes.count)
  }

  private static func parseCompressedText(_ payload: Data) -> (key: String, value: String, bytes: Int)? {
    guard let separator = payload.firstIndex(of: 0) else { return nil }
    let methodIndex = payload.index(after: separator)
    guard methodIndex < payload.endIndex, payload[methodIndex] == 0 else { return nil }
    let compressedStart = payload.index(after: methodIndex)
    let compressed = payload[compressedStart...]
    guard let decompressed = decompressZlib(compressed) else { return nil }
    guard (1...79).contains(separator - payload.startIndex) else { return nil }
    let key = decodeLatin1(payload[..<separator])
    let value = decodeLatin1(decompressed[...])
    guard !key.isEmpty else { return nil }
    return (key, value, decompressed.count)
  }

  private static func parseInternationalText(_ payload: Data) -> (key: String, value: String, bytes: Int)? {
    guard let keywordEnd = payload.firstIndex(of: 0) else { return nil }
    guard (1...79).contains(keywordEnd - payload.startIndex) else { return nil }
    let flagIndex = payload.index(after: keywordEnd)
    let methodIndex = payload.index(after: flagIndex)
    guard methodIndex < payload.endIndex, payload[methodIndex] == 0 else { return nil }

    var cursor = payload.index(after: methodIndex)
    guard let languageEnd = payload[cursor...].firstIndex(of: 0) else { return nil }
    cursor = payload.index(after: languageEnd)
    guard let translatedEnd = payload[cursor...].firstIndex(of: 0) else { return nil }
    cursor = payload.index(after: translatedEnd)

    let textData = payload[cursor...]
    let decoded: Data
    if payload[flagIndex] == 1 {
      guard let decompressed = decompressZlib(textData) else {
        return nil
      }
      decoded = decompressed
    } else {
      guard payload[flagIndex] == 0, textData.count <= PreviewLimits.pngChunk else { return nil }
      decoded = textData
    }

    let key = decodeLatin1(payload[..<keywordEnd])
    guard let value = String(data: decoded, encoding: .utf8), !key.isEmpty else { return nil }
    return (key, value, decoded.count)
  }

  private static func decompressZlib(_ compressed: Data) -> Data? {
    guard !compressed.isEmpty else { return nil }
    var length = uLongf(PreviewLimits.pngChunk)
    var output = Data(count: Int(length))
    let status = output.withUnsafeMutableBytes { destination in
      compressed.withUnsafeBytes { source in
        uncompress(
          destination.bindMemory(to: UInt8.self).baseAddress, &length,
          source.bindMemory(to: UInt8.self).baseAddress, UInt(compressed.count))
      }
    }
    guard status == Z_OK else { return nil }
    output.count = Int(length)
    return output
  }

  private static func decodeLatin1(_ data: Data.SubSequence) -> String {
    String(data: Data(data), encoding: .isoLatin1) ?? ""
  }
}
