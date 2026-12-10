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

/// The names of the plugins both apps share. Each is declared in its plugin's own file (`ReaderCore/Plugins`).
public enum PreviewPlugins {}
