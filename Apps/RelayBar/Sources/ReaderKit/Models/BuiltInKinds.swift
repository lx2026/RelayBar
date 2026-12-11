import Foundation
import PreviewSupport
import ReaderCore

/// The kinds and viewers RelayBar's reader has built in, declared as an extension would declare them. Every answer
/// about a file's kind (its viewer, symbol, words, chip, filter group, whether a scan finds it) is read from the
/// catalog of the plugins the reader mounts (`ReaderComposition.kinds`), which these extensions are among; no
/// production code reads a catalog of these alone.
public enum BuiltInKinds {
    // Each built-in kind, its viewer and its reader part are written in its plugin's own file, as an extension of
    // this type: `Plugins/ImagesPlugin.swift`, `VideoPlugin.swift` and `PagesPlugin.swift`.

    // MARK: Extensions and the catalog

    /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on.
    public static let moreImages = KindAddition.moreImages

    static func setting(_ id: String, _ title: String, _ bytes: Int64, _ order: Int) -> PreviewSetting {
        PreviewSetting(id: id, title: title, maximumBytes: bytes, order: order)
    }
}

/// The names of the reader's own plugins on this Mac. Each is declared in its plugin's own file (`ReaderKit/Plugins`,
/// or `ReaderViews/Plugins` for a plugin that brings its own viewer's view); the one list of them is in ReaderViews.
public enum ReaderPlugins {}
