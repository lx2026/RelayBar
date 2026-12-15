import Composition
import ReaderCore
import ReaderKit

extension ReaderPlugins {
    /// The reader's plugins, in the order an app mounts them: the one list of them. RelayBar's list mounts it whole,
    /// with RelayBar's own plugins around it (`RelayBarComposition.plugins`), and the reader's tests mount it as it is.
    /// A new reader plugin is one line here.
    public static let mounted: [Plugin] = [
        .images,
        .video,
        .pages,
        .pdf,
        .moreImageFormats,
        .notebookPreview,
        .tablePreview,
        .promptSearch,
        .comments,
        SharedPlugins.open,
        SharedPlugins.delete,
        SharedPlugins.export,
        SharedPlugins.find,
        SharedPlugins.fileSteps,
        SharedPlugins.comment,
        .archive,
        .pinAndNext,
        .pinFolder,
        .upload,
        .downloadFolder,
        .original,
        .openInDefaultApp,
        .revealInFinder,
        .playOriginal,
        .windowCommands,
    ]
}
