import Composition

public enum PreviewFileTypes {
  public static var commentDocuments: Set<String> { markdown.union(html).union(text).union(json).union(table) }
    public static let markdown: Set<String> = ["md", "markdown", "mdown", "mkd"]
    public static let html: Set<String> = ["html", "htm"]
    public static let json: Set<String> = ["json"]
    public static let notebook: Set<String> = ["ipynb"]
    public static let table: Set<String> = ["csv", "tsv"]
    public static let text: Set<String> = [
        "c", "conf", "cpp", "css", "go", "h", "hpp", "ini", "java", "js", "jsonl", "jsx", "log", "py",
        "rb", "rs", "sh", "sql", "swift", "text", "toml", "ts", "tsx", "txt", "xml", "yaml", "yml"
    ]
    public static let video: Set<String> = ["mp4", "mov", "m4v"]
    public static let pdf: Set<String> = ["pdf"]
    public static let coreImages: Set<String> = ["jpg", "jpeg", "png"]
    public static let additionalImages: Set<String> = ["bmp", "gif", "heic", "heif", "tif", "tiff", "webp"]
    private static let allImages = coreImages.union(additionalImages)
    public static func images(extended: Bool) -> Set<String> {
        extended ? allImages : coreImages
    }
}

public enum PreviewLimits {
  public static let pngChunk = 1 << 20
  public static let pngText = 2 << 20
    public static let document = 10 << 20
    public static let asset = 32 << 20
    public static let page = 64 << 20
    public static let requests = 128
    public static let original = 100 << 20
    /// The largest PDF either reader shows, from this Mac or from a host: it is read whole, as an original is.
    public static let pdf = 100 << 20
    /// The largest video played from a host: it is fetched whole for the player.
    public static let video = 512 << 20
    /// The largest original of `name` the viewer fetches from a host: a video's limit or the one for originals.
    public static func original(named name: String) -> Int {
        let dot = name.lastIndex(of: ".").map { name[name.index(after: $0)...].lowercased() } ?? ""
        return PreviewFileTypes.video.contains(dot) ? video : original
    }
    public static let entries = 10_000
    public static let companions = 32
    public static let companionBytes = 2 << 20
    public static let companionCharacters = 256_000

    public static func companionText(_ text: String, remaining: inout Int) -> String {
        let prefix = text.unicodeScalars.prefix(remaining)
        remaining -= prefix.count
        return String(prefix)
    }
}

public enum PreviewPlugins {
    public static let moreImages = PluginDescriptor(
        id: "more-images", title: "More Image Formats",
        summary: "Preview BMP, GIF, HEIC, HEIF, TIFF and WebP images.",
        symbol: "photo.stack", isOnByDefault: true)
    /// A notebook's cells and saved output, rendered; off, the file reads as text on the Mac. The feature ids are the
    /// mobile app's, at its root and in each host's realm; RelayBar names its own where the reader is mounted.
    public static let notebook = PluginDescriptor(
        id: "notebook-preview", title: "Notebook Preview",
        summary: "Read notebook cells and saved output.", symbol: "book", isOnByDefault: true,
        features: ["preview.notebook"], realmRelativeFeatures: ["preview.notebook"])
    /// A CSV or TSV file as a table; off, it reads as text.
    public static let table = PluginDescriptor(
        id: "table-preview", title: "Table Preview", summary: "Read delimited files as tables.",
        symbol: "tablecells", isOnByDefault: true, features: ["preview.table"],
        realmRelativeFeatures: ["preview.table"])
    public static let websiteTitle = "Website Labels"
    public static let websiteSummary = "Show the product name or page title of a website."
    /// Image text for search, in both apps; each mounts its own features for it.
    public static let promptSearch = PluginDescriptor(
        id: "prompt-search", title: "Prompt Search",
        summary: "Lets search find images by the words in their prompts and notes.",
        symbol: "text.magnifyingglass", isOnByDefault: true)
}
