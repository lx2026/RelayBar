import Foundation
import ImageIO

/// What a picture's own bytes tell its details: its pixel size, and its camera and format fields without the PNG text
/// chunks, which `PNGTextReader` reads.
public struct ImageFileFacts: Sendable {
  /// "1024 × 768", or nil when the file does not say.
  public var dimensions: String?
  /// The properties flattened into labelled values, as `ImageDetails.flatten` gives them.
  public var cameraFields: [(String, String)]
  public init(dimensions: String? = nil, cameraFields: [(String, String)] = []) {
    self.dimensions = dimensions; self.cameraFields = cameraFields
  }
}

/// Reads a picture's details from its first image in both apps: RelayBar from a file on this Mac, the mobile app from
/// the bytes it fetched.
public enum ImageFileDetails {
  /// The facts of the source's first image, or nil when it has none ImageIO can read.
  public static func read(_ source: CGImageSource, options: CFDictionary? = nil) -> ImageFileFacts? {
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [String: Any] else { return nil }
    return facts(properties)
  }

  /// A file on this Mac, read without keeping its decoded image. A file ImageIO cannot read has no facts.
  public static func read(url: URL) -> ImageFileFacts {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return ImageFileFacts() }
    return read(source, options: options) ?? ImageFileFacts()
  }

  /// Bytes already fetched; nil when they are not a picture ImageIO can read.
  public static func read(data: Data) -> ImageFileFacts? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return read(source)
  }

  static func facts(_ properties: [String: Any]) -> ImageFileFacts {
    var dimensions: String?
    if let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
       let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber {
      dimensions = "\(width) × \(height)"
    }
    return ImageFileFacts(dimensions: dimensions,
                          cameraFields: ImageDetails.flatten(properties.filter { $0.key != kCGImagePropertyPNGDictionary as String }))
  }
}

/// The text of an image's companion files, read in order within `PreviewLimits`: at most `companions` files and
/// `companionCharacters` characters in all, each text clipped to what remains. RelayBar's details rail, its prompt
/// search and its host client, and the mobile reader each read companions through it.
public enum CompanionText {
  public struct Read<Name> {
    public init(name: Name, text: String, whole: Bool) { self.name = name; self.text = text; self.whole = whole }
    public let name: Name
    /// The text, clipped to the characters that remained.
    public let text: String
    /// Whether the text was kept whole.
    public let whole: Bool
  }

  /// `read` gives one companion's text, or nil to pass over it without spending the budget. Reading stops once the
  /// characters in `remaining` run out; what is left stays in it for text read after the companions.
  public static func read<Name>(_ names: some Sequence<Name>, remaining: inout Int,
                                read: (Name) throws -> String?) rethrows -> [Read<Name>] {
    var result: [Read<Name>] = []
    for name in names.prefix(PreviewLimits.companions) {
      guard remaining > 0 else { break }
      guard let text = try read(name) else { continue }
      let clipped = PreviewLimits.companionText(text, remaining: &remaining)
      result.append(Read(name: name, text: clipped, whole: clipped == text))
    }
    return result
  }

  /// The same, for companions read from a host, on the caller's actor.
  public static func read<Name>(_ names: some Sequence<Name>, remaining: inout Int,
                                isolation: isolated (any Actor)? = #isolation,
                                read: (Name) async throws -> String?) async rethrows -> [Read<Name>] {
    var result: [Read<Name>] = []
    for name in names.prefix(PreviewLimits.companions) {
      guard remaining > 0 else { break }
      guard let text = try await read(name) else { continue }
      let clipped = PreviewLimits.companionText(text, remaining: &remaining)
      result.append(Read(name: name, text: clipped, whole: clipped == text))
    }
    return result
  }
}
