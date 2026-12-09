import Foundation

/// Checks that each thing a Plugins screen lists a plugin as offering has a reader in production: a feature of the
/// live tree that needs or collects it (the screen's own count), or production code outside the features that reads it
/// through the runtime (`port`, `service`, `contributions`). An offer nothing reads would show a plugin doing something
/// it does not do.
public enum OfferReaders {
    /// One offer as the screen lists it: the plugin, the service or contribution key's name, and the screen's count of
    /// features that read it.
    public struct Offer: Hashable, Sendable, CustomStringConvertible {
        public let plugin: String
        public let service: String
        public let readers: Int
        public init(plugin: String, service: String, readers: Int) {
            self.plugin = plugin; self.service = service; self.readers = readers
        }
        public var description: String { "\(plugin) offers \(service)" }
    }

    /// The offers no feature reads and no production code in `roots` reads through the runtime.
    public static func unread(_ offers: [Offer], sources roots: [URL]) throws -> [Offer] {
        let texts = try roots.flatMap(PluginNameScan.swiftFiles(in:)).map { try String(contentsOf: $0, encoding: .utf8) }
        return try offers.filter { offer in
            guard offer.readers == 0 else { return false }
            let name = NSRegularExpression.escapedPattern(for: offer.service)
            let read = try NSRegularExpression(pattern: #"\b(?:port|service|contributions)\(\s*(?:\w+\.)*"# + name + #"\.self"#)
            return !texts.contains { text in
                read.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            }
        }
    }
}
