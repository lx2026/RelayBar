import Composition
import CompositionUI
import Foundation

/// Checks that each thing a Plugins screen lists a plugin as offering has a reader: a feature of the live tree that
/// needs or collects it (the screen's own count), or code outside the features that resolved that very offer through
/// the runtime (`FeatureRuntime.outsideReads`), asked where it can be seen. An offer nothing reads would show a plugin
/// doing something it does not do. Both apps run it on their real tree, after loading it and drawing the screens that
/// read the runtime.
public enum OfferReaders {
    /// One offer as the screen lists it: the plugin, the node that gives it, the service or contribution key's name,
    /// and the screen's count of features that read it.
    public struct Offer: Hashable, Sendable, CustomStringConvertible {
        public let plugin: String
        public let provider: String
        public let service: String
        public let readers: Int
        public init(plugin: String, provider: String, service: String, readers: Int) {
            self.plugin = plugin; self.provider = provider; self.service = service; self.readers = readers
        }
        public var description: String { "\(plugin) offers \(service) from \(provider)" }
    }

    /// Every offer the composer's screens list, for every plugin they list.
    @MainActor public static func offers(_ composer: PluginComposer) -> [Offer] {
        composer.plugins.flatMap { plugin in
            composer.report(of: plugin).offers.map {
                Offer(plugin: plugin.title, provider: $0.provider, service: $0.service, readers: $0.readers)
            }
        }
    }

    /// The offers no feature reads and no code outside the features resolved from their provider.
    @MainActor public static func unread(_ offers: [Offer], runtime: FeatureRuntime) -> [Offer] {
        let read = runtime.outsideReads
        return offers.filter { offer in
            offer.readers == 0 && !read.contains(.init(provider: offer.provider, service: offer.service))
        }
    }

    /// The offers the composer's screens list that nothing reads.
    @MainActor public static func unread(in composer: PluginComposer, runtime: FeatureRuntime) -> [Offer] {
        unread(offers(composer), runtime: runtime)
    }
}
