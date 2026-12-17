import ImageIO
import SwiftUI

/// The same Route drawing as the app icon, without its Home Screen background.
struct RelayMark: View {
  let size: CGFloat
  @Environment(\.colorScheme) private var scheme
  private static let light = artwork("RelayMark")
  private static let dark = artwork("RelayMarkDark")

  // SwiftPM packages these as individual PNGs in both the mobile app and the gallery.
  private static func artwork(_ name: String) -> CGImage? {
    guard let url = Bundle.module.url(forResource: name, withExtension: "png"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  var body: some View {
    if let mark = scheme == .dark ? Self.dark : Self.light {
      Image(decorative: mark, scale: 3)
        .renderingMode(.original).resizable().interpolation(.high)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
  }
}

/// One landscape on both devices. The phone crops a different part of the
/// same vector artwork. All drawing stays inside a 320 × 196 point artboard.
struct ConnectionArt: View {
  @Environment(\.colorScheme) private var scheme
  private var dark: Bool { scheme == .dark }

  var body: some View {
    Canvas { context, size in
      context.scaleBy(x: size.width / 320, y: size.height / 196)
      func gradient(_ colors: [Color], _ y: CGFloat, _ end: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: y),
                        endPoint: CGPoint(x: 0, y: end))
      }
      func plate(_ rect: CGRect, _ radius: CGFloat) -> Path {
        Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
      }
      func sky(_ frame: Path, origin: CGPoint) {
        var paint = context
        paint.clip(to: frame)
        paint.translateBy(x: origin.x, y: origin.y)
        let backdrop = Path(CGRect(x: 0, y: 0, width: 240, height: 145))
        paint.fill(backdrop, with: gradient([Color(red: 0.84, green: 0.62, blue: 0.52),
          Color(red: 1, green: 0.82, blue: 0.65), Color(red: 1, green: 0.94, blue: 0.81)], 0, 78))
        let sun = CGPoint(x: 149, y: 49)
        paint.fill(backdrop, with: .radialGradient(Gradient(colors: [.white.opacity(0.58), .clear]),
                                                    center: sun, startRadius: 2, endRadius: 64))
        paint.fill(Path(ellipseIn: CGRect(x: 133, y: 33, width: 32, height: 32)), with: .color(.white))
        for (index, colors) in [
          [Color(red: 0.58, green: 0.68, blue: 0.64), Color(red: 0.91, green: 0.88, blue: 0.74)],
          [Color(red: 0.23, green: 0.42, blue: 0.40), Color(red: 0.63, green: 0.78, blue: 0.69)],
          [Color(red: 0.09, green: 0.22, blue: 0.23), Color(red: 0.23, green: 0.47, blue: 0.43)]
        ].enumerated() {
          var hill = Path()
          hill.move(to: CGPoint(x: 0, y: 145))
          hill.addLine(to: CGPoint(x: 0, y: [70, 38, 104][index]))
          hill.addCurve(to: CGPoint(x: 110, y: [61, 80, 93][index]),
                        control1: CGPoint(x: 48, y: [82, 43, 107][index]),
                        control2: CGPoint(x: 70, y: [46, 75, 101][index]))
          hill.addCurve(to: CGPoint(x: 240, y: [47, 100, 49][index]),
                        control1: CGPoint(x: 165, y: [83, 86, 82][index]),
                        control2: CGPoint(x: 182, y: [44, 86, 52][index]))
          hill.addLine(to: CGPoint(x: 240, y: 145))
          hill.closeSubpath()
          paint.fill(hill, with: gradient(colors, [46, 45, 71][index], 134))
          paint.stroke(hill, with: .color(.white.opacity(0.26)), lineWidth: 0.65)
        }
      }

      let silver = gradient([.white, Color(white: 0.66), Color(white: 0.87)], 130, 176)
      let shade = gradient([Color(white: 0.33), Color(white: 0.83), Color(white: 0.62)], 132, 172)
      var base = context
      base.addFilter(.blur(radius: 5))
      base.fill(Path(ellipseIn: CGRect(x: 32, y: 170, width: 256, height: 14)),
                with: .color(.black.opacity(dark ? 0.32 : 0.11)))
      context.fill(plate(CGRect(x: 130, y: 125, width: 40, height: 52), 3), with: shade)
      context.fill(plate(CGRect(x: 105, y: 172, width: 90, height: 6), 3), with: silver)
      let display = plate(CGRect(x: 38, y: 14, width: 224, height: 139), 16)
      context.fill(display, with: .color(Color(white: 0.10)))
      context.stroke(display, with: gradient([Color(white: 0.82), Color(white: 0.49)], 14, 153), lineWidth: 1.6)
      sky(plate(CGRect(x: 44, y: 20, width: 212, height: 127), 10), origin: CGPoint(x: 44, y: 20))

      let phone = plate(CGRect(x: 230, y: 67, width: 64, height: 117), 15)
      var shadow = context
      shadow.addFilter(.shadow(color: .black.opacity(0.3), radius: 5, x: -3, y: 4))
      shadow.fill(phone, with: .color(Color(white: 0.09)))
      context.stroke(phone, with: gradient([.white, .gray, .white.opacity(0.72)], 67, 184), lineWidth: 2)
      sky(plate(CGRect(x: 234, y: 71, width: 56, height: 109), 11), origin: CGPoint(x: 191, y: 58))
      context.fill(plate(CGRect(x: 252, y: 74, width: 20, height: 5), 2.5), with: .color(.black))

      var folder = context
      folder.translateBy(x: 14, y: 116)
      folder.rotate(by: .degrees(-7))
      var tab = Path(roundedRect: CGRect(x: 0, y: 9, width: 85, height: 57), cornerRadius: 9)
      tab.addRoundedRect(in: CGRect(x: 0, y: 0, width: 38, height: 26), cornerSize: CGSize(width: 8, height: 8))
      folder.fill(tab, with: gradient([Color(red: 0.91, green: 0.76, blue: 0.54), Color(red: 0.68, green: 0.47, blue: 0.25)], 3, 60))
      folder.fill(plate(CGRect(x: 6, y: 13, width: 73, height: 46), 6), with: .color(.white))
      let front = plate(CGRect(x: -1, y: 19, width: 87, height: 48), 9)
      folder.fill(front, with: gradient([Color(red: 1, green: 0.91, blue: 0.73),
                                        Color(red: 0.86, green: 0.66, blue: 0.42)], 19, 66))
      folder.stroke(front, with: .color(.white.opacity(0.55)), lineWidth: 1)
    }
    .aspectRatio(320.0 / 196, contentMode: .fit)
    .background {
      EllipticalGradient(colors: [Color(red: 0.91, green: 0.70, blue: 0.48).opacity(dark ? 0.16 : 0.18), .clear],
                         center: .center, startRadiusFraction: 0.16, endRadiusFraction: 0.5)
        .scaleEffect(1.38)
    }
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}
