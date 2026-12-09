import Composition

// ReaderCore's extension points are the kernel's contribution keys (`ReaderKeys`): a feature gives an entry with
// `@Contribute`, another collects with `@Collect` or the shell reads `FeatureRuntime.contributions`, and each entry
// lives as long as the feature that gave it, shown as an edge on the Feature Map. A second entry with an id already
// given in the same place fails the second feature, with the reason on the map.

public extension Contributor where Entry: Identifiable, Entry.ID: RawRepresentable, Entry.ID.RawValue == String {
    /// Gives an entry under its own id, for entries named by an open identifier such as `ViewerID`.
    @MainActor func add(_ value: Entry, order: Int = 0) throws { try add(value, id: value.id.rawValue, order: order) }
}
