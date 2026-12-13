import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The artwork is a mask. Its ink follows the host's palette, including changes while a row is visible.
public struct LibraryIcon: View {
    private let symbol: String
    private let size: CGFloat
    private let tint: Color?

    public init(_ symbol: String, size: CGFloat = 18, selected: Bool = false, tint: Color? = nil) {
        self.symbol = symbol
        self.size = size
        self.tint = selected ? .white : tint
    }

    public var body: some View {
        Group {
            if let mark = Mark(symbol), let mask = Artwork(mark, size).mask {
                Image(decorative: mask, scale: 3).renderingMode(.template)
                    .resizable().interpolation(.high)
                    .foregroundStyle(tint ?? mark.ink.color)
            } else {
                Image(systemName: symbol).symbolRenderingMode(.hierarchical)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    #if os(macOS)
    private static var originals: [Artwork: NSImage] = [:]
    private static var selections: [Artwork: NSImage] = [:]

    public static func image(_ symbol: String, size: CGFloat = 18, selected: Bool = false) -> NSImage? {
        guard let mark = Mark(symbol) else {
            return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        let artwork = Artwork(mark, size)
        if let picture = selected ? selections[artwork] : originals[artwork] { return picture }
        guard let mask = artwork.mask else { return nil }
        let picture = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.interpolationQuality = .high
            context.clip(to: bounds, mask: mask)
            let ink = selected ? NSColor.white : mark.ink.nsColor(in: HousePalette.form)
            context.setFillColor(ink.cgColor)
            context.fill(bounds)
            return true
        }
        // Cache the geometry, never the colour of the window that first drew it.
        picture.cacheMode = .never
        if selected { selections[artwork] = picture } else { originals[artwork] = picture }
        return picture
    }
    #endif
}

private enum Mark: Sendable {
    case folder, paper, text, richText, code, image, video, server, website, desktop, home, compass

    init?(_ symbol: String) {
        switch symbol {
        case "folder": self = .folder
        case "doc": self = .paper
        case "doc.text": self = .text
        case "doc.richtext": self = .richText
        case "chevron.left.forwardslash.chevron.right": self = .code
        case "photo": self = .image
        case "film", "play.rectangle": self = .video
        case "server.rack", "desktopcomputer": self = .server
        case "network", "globe": self = .website
        case "display": self = .desktop
        case "house": self = .home
        case "safari": self = .compass
        default: return nil
        }
    }

    var ink: HouseToken {
        switch self {
        case .folder, .home: LibraryInk.slate
        case .website, .desktop, .server, .compass: LibraryInk.pine
        case .image, .video: LibraryInk.clay
        case .paper, .text, .richText, .code: HousePalette.muted
        }
    }
}

/// Small navigation marks need heavier, simpler outlines. Only larger previews carry a wash.
private struct Artwork: Hashable, Sendable {
    let mark: Mark
    let compact: Bool

    init(_ mark: Mark, _ size: CGFloat) {
        self.mark = mark
        compact = size < 28
    }

    @MainActor private static var masks: [Artwork: CGImage] = [:]

    @MainActor var mask: CGImage? {
        if let mask = Self.masks[self] { return mask }
        // The Mac contact sheet also uses this folder at its largest zoom level.
        let scale = compact ? 4 : (mark == .folder ? 12 : 5)
        let side = 24 * scale
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(side))
        c.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        draw(in: c)
        let image = c.makeImage()
        Self.masks[self] = image
        return image
    }

    private func draw(in c: CGContext) {
        c.setLineWidth(compact ? 1.7 : 1.4)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        c.setStrokeColor(gray: 0, alpha: 1)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
        }
        func line(_ points: (CGFloat, CGFloat)...) -> CGMutablePath {
            let path = CGMutablePath()
            path.addLines(between: points.map(point))
            return path
        }
        func fill(_ path: CGPath, _ opacity: CGFloat) {
            c.setFillColor(gray: 0, alpha: opacity)
            c.addPath(path)
            c.fillPath()
        }
        func stroke(_ path: CGPath, wash: Bool = false) {
            if wash && !compact { fill(path, 0.12) }
            c.addPath(path)
            c.strokePath()
        }
        switch mark {
        case .folder:
            let tab = line((2, 10), (2, 7))
            tab.addCurve(to: point(5, 4), control1: point(2, 5), control2: point(3.02, 4))
            tab.addLine(to: point(8, 4))
            tab.addCurve(to: point(12.5, 6.5), control1: point(10, 4), control2: point(10.5, 6.5))
            tab.addLine(to: point(19, 6.5))
            tab.addCurve(to: point(22, 9.5), control1: point(21, 6.5), control2: point(22, 7.52))
            tab.addLine(to: point(22, 10))
            stroke(tab)
            let flap = line((2, 10), (22, 10), (22, 16.5))
            flap.addCurve(to: point(18.5, 20), control1: point(22, 18.8), control2: point(20.81, 20))
            flap.addLine(to: point(5.5, 20))
            flap.addCurve(to: point(2, 16.5), control1: point(3.2, 20), control2: point(2, 18.81))
            flap.closeSubpath()
            stroke(flap, wash: true)
        case .paper, .text, .richText, .code:
            let page = line((13, 2), (7.5, 2))
            page.addCurve(to: point(4, 5.5), control1: point(5.2, 2), control2: point(4, 3.19))
            page.addLine(to: point(4, 18.5))
            page.addCurve(to: point(7.5, 22), control1: point(4, 20.8), control2: point(5.19, 22))
            page.addLine(to: point(16.5, 22))
            page.addCurve(to: point(20, 18.5), control1: point(18.8, 22), control2: point(20, 20.81))
            page.addLine(to: point(20, 9))
            page.addQuadCurve(to: point(19, 7), control: point(20, 8))
            page.addLine(to: point(15, 3))
            page.addQuadCurve(to: point(13, 2), control: point(14, 2))
            stroke(page, wash: true)
            let fold = line((14, 2.5), (14, 6))
            fold.addCurve(to: point(16.5, 8.5), control1: point(14, 7.7), control2: point(14.85, 8.5))
            fold.addLine(to: point(19.5, 8.5))
            stroke(fold)
            if mark == .text {
                stroke(line((8, 12), (16, 12)))
                if !compact { stroke(line((8, 16.5), (13, 16.5))) }
            } else if mark == .richText {
                stroke(line((7.5, 2.5), (7.5, 11), (9.5, 9.5), (11.5, 11), (11.5, 2.5)))
                stroke(line((8, 16), (16, 16)))
            } else if mark == .code {
                stroke(line((10, 12), (7.5, 14.5), (10, 17)))
                stroke(line((14, 12), (16.5, 14.5), (14, 17)))
            }
        case .image:
            let frame = box(2, 3.5, 20, 17, 3.5)
            c.saveGState()
            c.addPath(frame)
            c.clip()
            let landscape = line((1, 18), (7.5, 11.5))
            landscape.addCurve(to: point(10.5, 11.5), control1: point(8.6, 10.4), control2: point(9.4, 10.4))
            landscape.addLine(to: point(20, 21))
            landscape.addLine(to: point(1, 21))
            stroke(landscape, wash: true)
            c.restoreGState()
            stroke(frame)
            fill(box(14, 7, 3.2, 3.2, 1.6), 1)
        case .video:
            stroke(box(2, 3.5, 20, 17, 3.5), wash: true)
            let play = line((10, 9), (15, 12), (10, 15))
            play.closeSubpath()
            fill(play, 1)
            stroke(play)
        case .server:
            for y: CGFloat in [3.5, 13.5] {
                stroke(box(2, y, 20, 7, 3.5), wash: true)
                fill(box(5.5, y + 2.3, 2.4, 2.4, 1.2), 1)
                if !compact { stroke(line((14, y + 3.5), (18, y + 3.5))) }
            }
        case .website, .compass:
            stroke(box(2.5, 2.5, 19, 19, 9.5), wash: true)
            if mark == .website {
                stroke(CGPath(ellipseIn: CGRect(x: 8, y: 2.5, width: 8, height: 19), transform: nil))
                stroke(line((2.5, 12), (21.5, 12)))
            } else {
                let needle = line((7.5, 16.5), (10, 10), (16.5, 7.5), (14, 14))
                needle.closeSubpath()
                stroke(needle)
                fill(line((10, 10), (16.5, 7.5), (14, 14)), 1)
            }
        case .desktop:
            stroke(box(2, 3.5, 20, 14, 3.5), wash: true)
            stroke(line((12, 17.5), (12, 21)))
            stroke(line((8, 21), (16, 21)))
            let cursor = line((9.25, 7.75), (15.25, 10), (12.5, 11), (11.5, 13.75))
            cursor.closeSubpath()
            c.setLineWidth(1.1)
            fill(cursor, 1)
            stroke(cursor)
        case .home:
            let house = line((3.5, 10))
            house.addQuadCurve(to: point(5, 7.5), control: point(3.5, 8.5))
            house.addLine(to: point(10, 3.5))
            house.addQuadCurve(to: point(14, 3.5), control: point(12, 2))
            house.addLine(to: point(19, 7.5))
            house.addQuadCurve(to: point(20.5, 10), control: point(20.5, 8.5))
            house.addLine(to: point(20.5, 17.5))
            house.addCurve(to: point(17, 21), control1: point(20.5, 19.8), control2: point(19.31, 21))
            house.addLine(to: point(7, 21))
            house.addCurve(to: point(3.5, 17.5), control1: point(4.7, 21), control2: point(3.5, 19.81))
            house.closeSubpath()
            stroke(house, wash: true)
            let door = line((9.5, 21), (9.5, 15))
            door.addCurve(to: point(14.5, 15), control1: point(9.5, 11.7), control2: point(14.5, 11.7))
            door.addLine(to: point(14.5, 21))
            stroke(door)
        }
    }
}

/// Paper uses softened pigments. Standard brings the same hues closer to the system label.
private enum LibraryInk {
    static let slate = pigment("slate", light: 0x4A6986, dark: 0xA2BBD2)
    static let pine = pigment("pine", light: 0x416F64, dark: 0x99C3B5)
    static let clay = pigment("clay", light: 0x905E50, dark: 0xD9AC9D)

    static func pigment(_ name: String, light: UInt32, dark: UInt32) -> HouseToken {
        HouseToken(name, light: light, dark: dark) { appearance in
            let value = HouseToken.isDark(appearance) ? dark : light
            let ink = HousePalette.ink.resolved(in: .standard, appearance: appearance)
            let color = HouseToken.srgb(value, alpha: 1)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { 0.7 * a + 0.3 * b }
            return PaletteColor(srgbRed: mix(color.redComponent, ink.redComponent),
                                green: mix(color.greenComponent, ink.greenComponent),
                                blue: mix(color.blueComponent, ink.blueComponent), alpha: 1)
        }
    }
}
