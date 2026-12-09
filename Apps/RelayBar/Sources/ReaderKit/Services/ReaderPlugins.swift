import PreviewSupport
import Composition
import HouseStyle

/// The reader's optional features. The app lists them in its one catalog and keeps the choices; each plugin's nodes in
/// the reader's tree are declared with it (`FeatureNode.plugin`), on this Mac and in the remote realm.
public enum ReaderPlugins {
    /// Notebook Preview, Table Preview and More Image Formats, as the mobile app offers them (`PreviewPlugins`).
    public static let notebook = PreviewPlugins.notebook
    public static let table = PreviewPlugins.table
    public static let moreImages = PreviewPlugins.moreImages

    /// Lets library search find images and videos by the words in their companions and a PNG's text, as the mobile
    /// app's Prompt Search does (`PreviewPlugins`).
    public static let promptSearch = PreviewPlugins.promptSearch

    /// Comments attached to passages of documents, kept beside each document.
    public static let comments = PluginDescriptor(
        id: "comments",
        title: "Comments",
        summary: "Attach comments to passages of a document. They are saved beside it, for a coding agent or a person with a terminal to read.",
        symbol: "text.bubble",
        isOnByDefault: true,
        group: "Pages"
    )

    /// Every plugin with nodes in the reader's tree, as RelayBar's catalog lists them; the palette's form is also the
    /// reader's (`PaperAppearance.plugin`).
    public static let all = [PaperAppearance.plugin, moreImages, notebook, table, promptSearch, comments]
}
