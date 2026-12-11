import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
    /// Notebook Preview on this Mac: the shared definition, rendering each extension it declares while its
    /// `preview.notebook` node runs. The file keeps the kind it had before Task 116, another file, and is read with
    /// that kind's limit; it renders only if its bytes are within `StructuredPreview.limit` and the page accepts them,
    /// else it reads as text, as it does while the node is down. With that kind off in Settings it has no preview.
    public static let notebookPreview = SharedPlugins.notebookPreview.adding(
        declares: PreviewFileTypes.notebook.sorted().map {
            .declare(ReaderDeclarations.Rendered.self, $0, needs: "preview.notebook").worded(PreviewPlugins.notebookEffect)
        },
        nodes: [
            .at(MacReaderSites.Formats.self) { _ in
                FeatureNode("preview.notebook") { StructuredPreviewPlugin(id: PreviewPlugins.notebook.id, extensions: PreviewFileTypes.notebook) }
            }
        ])
}
