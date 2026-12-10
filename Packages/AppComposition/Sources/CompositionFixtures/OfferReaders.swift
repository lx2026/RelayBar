import Composition
import CompositionUI
import Foundation

/// Checks that each thing a Plugins screen lists a plugin as offering has a reader: a feature of the live tree that
/// needs or collects it (the screen's own count), or code outside the features that resolved that very offer through
/// the runtime (`FeatureRuntime.outsideReads`), asked where it can be seen. An offer nothing reads would show a plugin
/// doing something it does not do. Both apps run it on their real tree, open what a person opens and ask for what is
/// unread. Only the modules the app ships count, which each app names: a read made from a test, its fixtures and
/// helpers, or a gallery or preview target, none of which the app ships, is not a reader. The app's reads are kept
/// whenever they were made, so a port the app resolves once at launch, as RelayBar does for Website Labels' board,
/// counts.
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

    /// The offers no feature reads and no code outside the features in one of `appModules`, the modules the app
    /// ships, resolved from their provider.
    @MainActor public static func unread(_ offers: [Offer], runtime: FeatureRuntime, appModules: Set<String>) -> [Offer] {
        let read = runtime.outsideReads(byModules: appModules)
        return offers.filter { offer in
            offer.readers == 0 && !read.contains(.init(provider: offer.provider, service: offer.service))
        }
    }
}
