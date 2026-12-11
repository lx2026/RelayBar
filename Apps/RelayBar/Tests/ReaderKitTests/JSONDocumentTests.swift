import AppKit
import WebKit
import MarkdownRendering
import XCTest
@testable import ReaderKit

/// A `.json` file up to 2 MiB shows pretty-printed, keys sorted, coloured by the highlighter Markdown's code blocks
/// use; a larger file, or one that does not parse, shows as its own text.
@MainActor
final class JSONDocumentTests: XCTestCase {
  func testPrettyPrintsWithSortedKeysAndColour() throws {
    let data = Data(#"{"zeta":[1,2],"alpha":{"path":"a/b","on":true},"mid":null}"#.utf8)
    XCTAssertEqual(DocumentHTML.prettyJSON(data), """
      {
        "alpha" : {
          "on" : true,
          "path" : "a/b"
        },
        "mid" : null,
        "zeta" : [
          1,
          2
        ]
      }
      """)
    let page = try DocumentHTML.page(data, extension: "json", referenceToken: "t")
    XCTAssertTrue(page.contains(#"<figure class="code">"#))
    XCTAssertTrue(page.contains(#"<pre class="light">"#) && page.contains(#"<pre class="dark">"#), "coloured for both appearances")
    XCTAssertTrue(page.contains("<span"), "keys and values are coloured")
    XCTAssertFalse(page.contains("Copy"), "a whole file has no code-block bar")
    let shown = DisplayedDocument(location: .local(URL(fileURLWithPath: "/")), path: "a.json", data: data, showsSource: false,
                                  positioned: nil, formattedJSON: true)
    XCTAssertEqual(shown.kind, .html, "a comment finds its passage by its words, as on a rendered page")
  }

  func testTheTwoMiBEdge() throws {
    func string(bytes: Int) -> Data { Data(("\"" + String(repeating: "a", count: bytes - 2) + "\"").utf8) }
    let atLimit = string(bytes: MarkdownRenderer.jsonByteLimit), overLimit = string(bytes: MarkdownRenderer.jsonByteLimit + 1)
    XCTAssertEqual(atLimit.count, 2 * 1_024 * 1_024)
    XCTAssertNotNil(DocumentHTML.prettyJSON(atLimit))
    XCTAssertNil(DocumentHTML.prettyJSON(overLimit))
    XCTAssertTrue(try DocumentHTML.page(overLimit, extension: "json", referenceToken: "t").contains("<article><pre>"))

    // A realistic file just under the limit renders, colour and all, in one pass: four times the text takes about four
    // times as long on whatever machine runs this, where a pass per row would take sixteen times as long.
    func json(under limit: Int) -> Data {
      var rows: [String] = []
      var size = 2
      while size < limit - 200 {
        let row = #"{"id":\#(rows.count),"name":"item \#(rows.count)","tags":["a","b"],"ok":true}"#
        size += row.utf8.count + 1
        rows.append(row)
      }
      return Data(("[" + rows.dropLast().joined(separator: ",") + "]").utf8)
    }
    let large = json(under: MarkdownRenderer.jsonByteLimit)
    XCTAssertLessThanOrEqual(large.count, MarkdownRenderer.jsonByteLimit)
    if ProcessInfo.processInfo.environment["RELAYBAR_BENCH"] != nil {
      let quarter = json(under: MarkdownRenderer.jsonByteLimit / 4)
      var page = ""
      let small = KindFactsBenchmarkTests.seconds { _ = try? DocumentHTML.page(quarter, extension: "json", referenceToken: "t") }
      let full = KindFactsBenchmarkTests.seconds { page = (try? DocumentHTML.page(large, extension: "json", referenceToken: "t")) ?? "" }
      XCTAssertTrue(page.contains(#"<pre class="dark">"#))
      XCTAssertLessThan(full, 10 * small, "\(large.count) bytes of JSON took \(full) s and a quarter of them \(small) s")
      print("JSON at \(large.count) bytes rendered in \(full) s")
    } else {
      let page = try DocumentHTML.page(large, extension: "json", referenceToken: "t")
      XCTAssertTrue(page.contains(#"<pre class="dark">"#))
    }
  }

  func testInvalidJSONShowsAsItsOwnText() throws {
    let data = Data(#"{"open": [1, 2"#.utf8)
    XCTAssertNil(DocumentHTML.prettyJSON(data))
    let page = try DocumentHTML.page(data, extension: "json", referenceToken: "t")
    XCTAssertTrue(page.contains(#"<article><pre>{&quot;open&quot;: [1, 2</pre></article>"#) || page.contains("<article><pre>{"))
    XCTAssertFalse(page.contains(#"<figure class="code">"#))
    XCTAssertTrue(try DocumentHTML.page(Data(#"{"a":1}"#.utf8), extension: "json", referenceToken: "t", source: true)
      .contains("<article><pre>"), "Source shows the file's own text")
  }

  func testFindCountsMatchesInPrettyJSONOnce() async throws {
    let root = try makeSearchLibrary(self, ["data.json": #"{"b":"needle","a":["needle", {"c": "Needle"}]}"#])
    let renderer = DocumentRenderer()
    let window = QuietWindow(size: NSSize(width: 600, height: 400), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { renderer.stop(); window.contentView = nil }
    renderer.find.open()
    renderer.find.setQuery("needle")
    renderer.show(path: "data.json", location: .local(root))
    try await waitUntil { renderer.find.count == 3 }
    XCTAssertEqual(renderer.displayedDocument?.kind, .html)
    XCTAssertFalse(window.isKeyWindow)
  }

  /// Whether a picture holds more than one colour: something drawn on the background.
  static func hasInk(_ bitmap: NSBitmapImageRep) -> Bool {
    let first = bitmap.colorAt(x: 0, y: 0)
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 7) {
      for x in stride(from: 0, to: bitmap.pixelsWide, by: 7) where bitmap.colorAt(x: x, y: y) != first { return true }
    }
    return false
  }

  /// The JSON view, light and dark, when `READER_SNAPSHOT_DIR` is set.
  func testSnapshot() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to write the JSON snapshot.")
    }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let json = #"{"name":"Harbor","version":2,"remote":true,"paths":["/srv/photos","/srv/docs"],"limits":{"json":2097152,"viewer":104857600},"owner":null}"#
    let root = try makeSearchLibrary(self, ["settings.json": json])
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let renderer = DocumentRenderer()
      let window = QuietWindow(size: NSSize(width: 640, height: 420), styleMask: [.titled])
      window.appearance = NSAppearance(named: appearance)
      window.contentView = renderer.webView
      window.orderInOffscreen()
      renderer.show(path: "settings.json", location: .local(root))
      // The page says it is shown, then the picture is taken once the page as WebKit paints it has settled: two
      // pictures in a row the same, and more than the background in them. WebKit holds animation frames back for a
      // window that is not on screen, so the paint itself is the signal. Each wait fails the test when its guard runs out.
      try await waitUntil(seconds: 10, failing: "the JSON page is shown") {
        renderer.isShowing(path: "settings.json", location: .local(root))
      }
      let hasCode = try await renderer.webView.evaluateJavaScript("document.querySelector('figure.code') !== null") as? Bool
      XCTAssertEqual(hasCode, true, "the JSON is drawn as code")
      var previous: Data?
      var image = NSImage()
      try await waitUntil(seconds: 10, every: .milliseconds(20), failing: "the JSON page is painted") {
        image = try await renderer.webView.takeSnapshot(configuration: nil)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), Self.hasInk(bitmap) else {
          return false
        }
        defer { previous = tiff }
        return previous == tiff
      }
      let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("reader-100-json-\(label).png"))
      XCTAssertFalse(window.isKeyWindow)
      renderer.stop()
      await renderer.finishStopping()
      window.orderOut(nil)
      window.contentView = nil
    }
  }
}
