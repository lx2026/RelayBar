import Composition
import Foundation
import ReaderKit
import OSLog
import PreviewSupport

/// Copies, once, what a person had in the reader when it was a separate, sandboxed app into RelayBar's own stores,
/// before the reader's settings or catalog are first read. The earlier app's files are only ever read.
///
/// Each part is done once: a part that succeeded, or found nothing to copy, is recorded and not run again; a part that
/// failed is tried again at the next launch. A destination that already exists is never replaced. The log says, for
/// each part, where it looked and how many records it carried, in fixed words and numbers only. No folder the person
/// chose is looked at here: the catalog's bookmarks are copied as they are, and each folder is found again the first
/// time it is used (`ReaderCatalogStore.resolve`).
@MainActor
struct ReaderCarryOver {
    enum Part: String, CaseIterable {
        /// The reader's preference document.
        case preferences
        /// The reader's plugin choices, kept in RelayBar's preferences; RelayBar's own choices win.
        case plugins
        /// The keys the reader reads from `UserDefaults`.
        case defaults
        /// Library roots, favourites, opened files and folder baselines.
        case catalog
    }

    enum Source: String {
        case groupContainer = "group-container"
        case appContainer = "app-container"
        case none
    }

    /// Where the earlier app kept its data.
    struct Locations {
        /// The earlier app's sandbox data folder.
        var appData: URL?
        /// Its app group's container, looked up only when the catalog is copied.
        var groupContainer: () -> URL?

        static let bundleIdentifier = "com.lx2026.Frame"
        static let appGroup = "39HYFR5Z65.FrameRelay"

        static var live: Locations {
            Locations(appData: FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Containers/\(bundleIdentifier)/Data", isDirectory: true),
                      groupContainer: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) })
        }

        var preferences: URL? { appData?.appendingPathComponent("Library/Application Support/\(Self.bundleIdentifier)/preferences.json") }
        var defaults: URL? { appData?.appendingPathComponent("Library/Preferences/\(Self.bundleIdentifier).plist") }
        /// SwiftData's default store: in the app group's container when the app has one, else in the app's own.
        var catalogs: [(Source, URL?)] {
            [(.groupContainer, groupContainer()?.appendingPathComponent("Library/Application Support/default.store")),
             (.appContainer, appData?.appendingPathComponent("Library/Application Support/default.store"))]
        }
    }

    /// The parts done, by name, in RelayBar's defaults.
    static let doneKey = "readerCarryOver.v1"
    /// Set once the person has been told that a part failed.
    static let reportedKey = "readerCarryOver.reported.v1"
    /// RelayBar's grant for the separate app, which has gone.
    static let retiredAccessKey = "frameViewer.readAccess.v1"
    /// The plugin that opened the separate app, which has gone.
    static let retiredPlugin = "frame"
    /// The reader's plugins whose earlier choices fill the gaps in RelayBar's.
    static let carriedPlugins = [RelayPlugins.promptSearch, RelayPlugins.comments, RelayPlugins.paperAppearance, PreviewPlugins.moreImages]
    static let failureMessage = "Some of the viewer's folders and settings could not be copied. RelayBar will try again the next time it opens."

    var locations: Locations
    /// Where the reader keeps its document, catalog and defaults.
    var storage: ReaderStorage
    /// RelayBar's own preference document, which holds the plugin choices.
    var preferencesURL: URL?
    /// RelayBar's own defaults: the parts done and the retired grant.
    var defaults: UserDefaults
    var log: (String) -> Void

    /// The carry-over's lines in the system log, under RelayBar's bundle identifier.
    static var systemLog: (String) -> Void {
        let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", category: "carry-over")
        return { line in logger.notice("\(line, privacy: .public)") }
    }

    /// Runs every part not yet done, in order. Returns the message for the person the first time a part fails.
    @discardableResult
    func run() -> String? {
        var done = Set(defaults.stringArray(forKey: Self.doneKey) ?? [])
        var failed = false
        for part in Part.allCases where !done.contains(part.rawValue) {
            var kind = Source.none
            do {
                let source = try source(for: part, kind: &kind)
                let carried = try perform(part, from: source)
                log(([part.rawValue, "source=\(kind.rawValue)"] + carried).joined(separator: " "))
                done.insert(part.rawValue)
                defaults.set(done.sorted(), forKey: Self.doneKey)
            } catch {
                failed = true
                let error = error as NSError
                log("\(part.rawValue) source=\(kind.rawValue) result=failed domain=\(error.domain) code=\(error.code)")
            }
        }
        guard failed, !defaults.bool(forKey: Self.reportedKey) else { return nil }
        defaults.set(true, forKey: Self.reportedKey)
        return Self.failureMessage
    }

    /// Where a part reads from, with `kind` set to the place found, or to the place that could not be looked at when
    /// this throws. Only "no such file" means there is nothing to copy; a place that cannot be read fails the part, so
    /// it is tried again and the person is told. The catalog's places are looked up only while it has somewhere to
    /// go, so the app group's container is not asked for once the catalog exists.
    private func source(for part: Part, kind: inout Source) throws -> URL? {
        let candidates: [(Source, URL?)]
        switch part {
        case .preferences, .plugins: candidates = [(.appContainer, locations.preferences)]
        case .defaults: candidates = [(.appContainer, locations.defaults)]
        case .catalog:
            guard let destination = storage.catalogURL, !FileManager.default.fileExists(atPath: destination.path) else { return nil }
            candidates = locations.catalogs
        }
        for case let (place, url?) in candidates {
            kind = place
            if try Self.exists(url) { return url }
        }
        kind = .none
        return nil
    }

    /// Whether anything is at `url`. Unlike `FileManager.fileExists`, which answers no to anything it cannot look
    /// at, only "no such file" is taken for absence; any other failure is thrown.
    static func exists(_ url: URL) throws -> Bool {
        var status = stat()
        guard lstat(url.path, &status) != 0 else { return true }
        let code = errno
        guard code != ENOENT else { return false }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    /// Carries one part over and returns what it carried, as `name=number` words ending with the result.
    private func perform(_ part: Part, from source: URL?) throws -> [String] {
        switch part {
        case .preferences:
            guard let destination = storage.preferencesURL else { return ["result=none"] }
            guard !FileManager.default.fileExists(atPath: destination.path) else { return ["result=exists"] }
            guard let source else { return ["result=none"] }
            try ReaderSettings.writeDocument(Data(contentsOf: source), to: destination)
            return ["result=copied"]
        case .plugins:
            let earlier = try source.map { try ReaderSettings.pluginChoices(in: Data(contentsOf: $0)) } ?? [:]
            let preferences = PreferenceStore(url: preferencesURL, initial: RelayBarPreferences()) { try $0.validate() }
            try preferences.load(importing: { [defaults] in RelayBarPreferences.legacy(defaults) })
            var filled = 0
            try preferences.update { value in
                for plugin in Self.carriedPlugins where value.plugins.overrides[plugin.id] == nil {
                    guard let enabled = earlier[plugin.id] else { continue }
                    value.plugins.set(plugin, enabled: enabled)
                    if value.plugins.overrides[plugin.id] != nil { filled += 1 }
                }
                value.plugins.remove(Self.retiredPlugin)
            }
            return ["filled=\(filled)", "result=done"]
        case .defaults:
            var copied = 0
            if let source {
                let saved = try PropertyListSerialization.propertyList(from: Data(contentsOf: source), format: nil)
                guard let values = saved as? [String: Any] else { throw CocoaError(.propertyListReadCorrupt) }
                for (key, value) in values.sorted(by: { $0.key < $1.key })
                where ReaderSettings.readsDefaultsKey(key) && storage.defaults.object(forKey: key) == nil {
                    storage.defaults.set(value, forKey: key)
                    copied += 1
                }
            }
            defaults.removeObject(forKey: Self.retiredAccessKey)
            return ["keys=\(copied)", "result=done"]
        case .catalog:
            guard let destination = storage.catalogURL else { return ["result=none"] }
            guard !FileManager.default.fileExists(atPath: destination.path) else { return ["result=exists"] }
            guard let source else { return ["result=none"] }
            let carried = try ReaderCatalogStore.carryOver(from: source, to: destination)
            return ["roots=\(carried.roots)", "favourites=\(carried.favorites)", "opened=\(carried.openedFiles)",
                    "baselines=\(carried.baselines)", "result=copied"]
        }
    }
}
