import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
    /// The reader's built-in images kinds, with their Settings > Previews rows, and the image preview format in each
    /// place while the Images row is on. The format adds the extensions each kind addition declared on in that place
    /// adds.
    public static let images = Plugin(builtIn: "image", parts: [BuiltInKinds.imagesExtension], nodes: [
        .at(MacReaderSites.Formats.self) { site in
            if let format = site.format("image") {
                FeatureNode("preview.image") { ImagePreviewFormat(descriptor: format, kinds: site.kinds) }
            }
        }
    ])
}

extension BuiltInKinds {
    // The images kind, its viewer and its reader part with its Settings > Previews row.
    public static let image = FileKindDefinition(
        id: "image", extensions: PreviewFileTypes.coreImages, viewer: .image, title: "Images",
        typeName: { ext in ext == "png" ? "PNG" : PreviewFileTypes.coreImages.contains(ext) ? "JPEG" : "Image" },
        words: { "\($0) image" }, symbol: "photo", listGlyph: "photo", group: .images, pairing: .media, scanned: true,
        ownsCaptureDetails: "Capture", archivedWithCompanions: true, assetNoun: AssetNoun("image", "images"))
    public static let imageViewer = FileViewerDefinition(
        id: .image, kinds: ["image"], capabilities: { _ in [.thumbnails, .originals] }, presentation: .stage, rail: .media,
        limits: ViewerLimits(maximumBytes: ["image": Int64(PreviewLimits.original)], remoteViewing: .none),
        remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .listing),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail) },
        makeSession: { _ in throw ReaderCoreError("The image viewer is not on the stage yet.") })
    public static let imagesExtension = ReaderExtension(
        id: "image", settings: [setting("image", "Images", Int64(PreviewLimits.original), 0)], kinds: [image])
}

/// Image previews: the kind's formats and the extensions each kind addition declared on in this place adds, read from
/// the catalog when the tree is planned, so switching an addition reloads this format alone and a plugin's node
/// loading late reloads nothing.
struct ImagePreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    /// The catalog of the reader's plugins.
    @Constant var kinds: KindCatalog
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.Thumbnails.self) var thumbnails
    @Need(ReaderServices.MediaSource.self) var source
    @Declared(ReaderDeclarations.KindAdditions.self) var additions

    func run(_ context: FeatureContext) async throws {
        let on = Set(additions), kinds = kinds
        let added = kinds.extensions(of: "image", additionIsOn: { !kinds.switchableAdditions.contains($0) || on.contains($0) })
        let current = PreviewDescriptor(id: descriptor.id, title: descriptor.title,
                                        extensions: added, maximumBytes: descriptor.maximumBytes)
        try MediaPreviewFormat.register(current, previews: previews, thumbnails: thumbnails, remote: source.isRemote, in: context)
    }
}
