import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// Small PDFs made in the tests with Core Graphics and PDFKit: pages of text, an outline, a lock, links. Nothing is
/// read from anywhere else.
public enum PDFFixtures {
  /// A page of the fixture: its lines of text from the top.
  public struct Page {
    public let lines: [String]
    public init(_ lines: [String]) { self.lines = lines }
  }

  /// An outline row: its title, the page it goes to (from 0) and its children.
  public struct Heading {
    public let title: String
    public let page: Int
    public let children: [Heading]
    public init(_ title: String, page: Int, children: [Heading] = []) {
      self.title = title; self.page = page; self.children = children
    }
  }

  /// Three pages of a short report, with a two-level outline. "Harbour" occurs five times: three times on the first page,
  /// once on the second and once on the third.
  public static let report: [Page] = [
    Page(["Harbour report", "", "The harbour opened in spring.", "Boats returned to the harbour each evening."]),
    Page(["Tides", "", "Tides at the Harbour rose by a metre.", "Notes on the weather follow."]),
    Page(["Weather", "", "A calm season for the harbour.", "End of report."])
  ]
  public static let reportOutline: [Heading] = [
    Heading("Harbour report", page: 0, children: [Heading("Tides", page: 1)]),
    Heading("Weather", page: 2)
  ]

  /// A PDF of `pages` (US Letter), with `outline` as its outline, a link to `link` on the first page when given, and
  /// locked with `password` when given.
  public static func make(_ pages: [Page] = report, outline: [Heading] = reportOutline, link: URL? = nil,
                          password: String? = nil, dark: Bool = false) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    var info: [CFString: Any] = [kCGPDFContextCreator: "Fixture"]
    if let password { info[kCGPDFContextUserPassword] = password; info[kCGPDFContextOwnerPassword] = password }
    let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)!
    let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
    for (number, page) in pages.enumerated() {
      context.beginPDFPage(nil)
      if dark {
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1))
        context.fill(box)
      }
      for (index, line) in page.lines.enumerated() where !line.isEmpty {
        let attributes = [kCTFontAttributeName: font,
                          kCTForegroundColorAttributeName: dark ? CGColor(gray: 0.9, alpha: 1) : CGColor(gray: 0, alpha: 1)] as CFDictionary
        let text = CFAttributedStringCreate(nil, line as CFString, attributes)!
        context.textPosition = CGPoint(x: 72, y: 720 - CGFloat(index) * 28)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
      }
      if number == 0, let link { context.setURL(link as CFURL, for: CGRect(x: 72, y: 600, width: 200, height: 24)) }
      context.endPDFPage()
    }
    if !outline.isEmpty, #available(macOS 15, iOS 18, *) {
      func nodes(_ headings: [Heading]) -> [[String: Any]] {
        headings.map { heading in
          var node: [String: Any] = [kCGPDFOutlineTitle as String: heading.title,
                                     kCGPDFOutlineDestination as String: heading.page + 1]
          if !heading.children.isEmpty { node[kCGPDFOutlineChildren as String] = nodes(heading.children) }
          return node
        }
      }
      CGPDFContextSetOutline(context, [kCGPDFOutlineChildren as String: nodes(outline)] as CFDictionary)
    }
    context.closePDF()
    return data as Data
  }

  /// A one-page PDF of at least `bytes`: a picture of noise, which does not compress, under a line of text.
  public static func large(_ bytes: Int) -> Data {
    let side = Int((Double(bytes) / 3).squareRoot().rounded(.up)) + 16
    var state: UInt64 = 0x9E37_79B9_7F4A_7C15
    var pixels = [UInt8](repeating: 0, count: side * side * 3)
    for index in pixels.indices {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      pixels[index] = UInt8(truncatingIfNeeded: state >> 33)
    }
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: side * 3,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: 0),
                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.draw(image, in: CGRect(x: 72, y: 72, width: 468, height: 468))
    let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
    let text = CFAttributedStringCreate(nil, "A large harbour chart" as CFString, [kCTFontAttributeName: font] as CFDictionary)!
    context.textPosition = CGPoint(x: 72, y: 720)
    CTLineDraw(CTLineCreateWithAttributedString(text), context)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  /// A PDF of `count` pages, each naming its number, with no outline.
  public static func pages(_ count: Int) -> Data {
    make((1...max(1, count)).map { Page(["Page \($0)", "", "Line on page \($0)."]) }, outline: [])
  }

  /// A long PDF of `count` pages, each full of ordinary words: a one-letter query matches far more than the find's
  /// limit. Made once per call in memory.
  public static func long(_ count: Int, lines: Int = 30) -> Data {
    let line = "The harbour keeps every vessel safe between the tides"
    return make((1...max(1, count)).map { number in Page(["Page \(number)"] + Array(repeating: line, count: lines)) }, outline: [])
  }
}
