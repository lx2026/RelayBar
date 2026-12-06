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

    // A realistic file just under the limit renders, colour and all, in reasonable time.
    var rows: [String] = []
    var size = 2
    while size < MarkdownRenderer.jsonByteLimit - 200 {
      let row = #"{"id":\#(rows.count),"name":"item \#(rows.count)","tags":["a","b"],"ok":true}"#
      size += row.utf8.count + 1
      rows.append(row)
    }
    let large = Data(("[" + rows.dropLast().joined(separator: ",") + "]").utf8)
    XCTAssertLessThanOrEqual(large.count, MarkdownRenderer.jsonByteLimit)
    let started = ContinuousClock.now
    let page = try DocumentHTML.page(large, extension: "json", referenceToken: "t")
    let elapsed = started.duration(to: .now)
    XCTAssertTrue(page.contains(#"<pre class="dark">"#))
    XCTAssertLessThan(elapsed, .seconds(10), "2 MiB of JSON took \(elapsed)")
    print("JSON at \(large.count) bytes rendered in \(elapsed)")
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
      for _ in 0..<400 {
        let ready = try? await renderer.webView.evaluateJavaScript(
          "document.readyState === 'complete' && document.querySelector('figure.code') !== null") as? Bool
        if ready == true { break }
        try await Task.sleep(for: .milliseconds(25))
      }
      try await Task.sleep(for: .milliseconds(400))
      let image = try await renderer.webView.takeSnapshot(configuration: nil)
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
