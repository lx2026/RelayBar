import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
    /// Table Preview on this Mac: the shared definition, rendering each extension it declares while its
    /// `preview.table` node runs. The file keeps the kind it had before Task 116, text, and is read with
    /// that kind's limit; it renders only if its bytes are within `StructuredPreview.limit` and the page accepts them,
    /// else it reads as text, as it does while the node is down. With that kind off in Settings it has no preview.
    public static let tablePreview = SharedPlugins.tablePreview.adding(
        declares: PreviewFileTypes.table.sorted().map {
            .declare(ReaderDeclarations.Rendered.self, $0, needs: "preview.table").worded(PreviewPlugins.tableEffect)
        },
        nodes: [
            .at(MacReaderSites.Formats.self) { _ in
                FeatureNode("preview.table") { StructuredPreviewPlugin(id: PreviewPlugins.table.id, extensions: PreviewFileTypes.table) }
            }
        ])
}
