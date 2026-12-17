import Composition
import HouseStyle
import MobileCore
import SwiftUI

struct ServiceBar<Actions: View>: View {
  let host: String
  let port: UInt16
  let count: Int
  let state: HostState
  @Environment(\.prefersSideToolbar) private var sideToolbar
  let back: () -> Void
  let go: () -> Void
  let reload: () -> Void
  let tabs: () -> Void
  @ViewBuilder let actions: () -> Actions
  var body: some View {
    MobileGlassGroup {
      HStack(spacing: 8) {
        if !sideToolbar { IconButton(label: "Back", symbol: "chevron.left", action: back) }
        HStack(spacing: 0) {
          Button(action: go) {
            HStack(spacing: 8) {
              StatusMark(state: state)
              let address = Text(host).mobileFont(15, .semibold).truncationMode(.middle)
              let number = Text(verbatim: ":\(port)").font(.footnote.monospaced())
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                  address
                  number
                }.fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                  address
                  number
                }.padding(.vertical, 5)
              }
            }
            .lineLimit(1).padding(.leading, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
          }.accessibilityLabel("Open location, \(host), port \(port), \(state.label)")
          IconButton(label: "Reload", symbol: "arrow.clockwise", circle: false, action: reload)
        }.mobileGlassSurface(in: Capsule())
        HStack(spacing: 0) {
          Menu(content: actions) { Glyph("ellipsis").mobileControlTarget() }
            .menuIndicator(.hidden).accessibilityLabel("Page menu")
          Button(action: tabs) {
            Text(String(count)).font(.caption.bold()).padding(4)
              .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder() }
              .mobileControlTarget()
          }.accessibilityLabel("Open websites")
        }.mobileGlassSurface(in: Capsule())
      }.buttonStyle(.plain)
    }.padding(.horizontal, 12).padding(.vertical, 5).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }
}

struct LocalhostOffer: View {
  let host: String
  let title: String
  let accept: () -> Void
  let decline: () -> Void
  var body: some View {
    PageScroll {
      VStack(alignment: .leading, spacing: 16) {
        Text("This server answers only to localhost").mobileFont(24, .bold)
        Text(
          "\(title) on \(host) can open as localhost through a listener on this device that checks every request."
        ).mobileFont(16)
        Label(
          "Pages on this website can read a session token. Choose this for websites you trust.",
          systemImage: "lock"
        ).mobileFont(15).padding().card()
        MobilePrimaryButton(title: "Open as Localhost", action: accept)
        MobileSecondaryButton("Not now", role: .cancel, action: decline)
        Text("Remembered for \(title) on \(host)").secondaryText()
      }.padding(20)
    }.background(HouseColor.panel)
  }
}

struct ServicePreview {
  let image: CGImage?
  let route: String
}

struct OpenServices: View {
  @Environment(\.prefersSideToolbar) private var sideToolbar
  @Environment(\.dynamicTypeSize) private var typeSize
  let hosts: [Profile]
  let data: Preferences
  let states: [UUID: HostState]
  let current: UUID
  let disconnect: () -> Void
  var showHosts: (() -> Void)? = nil
  var preview: (Profile, ServiceAddress) -> ServicePreview? = { _, _ in nil }
  /// The plugin a website needs on its host while that plugin's node is not mounted there.
  var missing: (Profile, ServiceAddress) -> PluginDescriptor? = { _, _ in nil }
  let done: () -> Void
  let new: () -> Void
  let open: (Profile, ServiceAddress) -> Void
  let close: (Profile, ServiceAddress) -> Void
  var body: some View {
    VStack {
      HStack(spacing: 12) {
        if !sideToolbar {
          IconButton(label: "Back", symbol: "chevron.backward", action: done)
        }
        Text("Open websites").mobileFont(24, .bold).accessibilityAddTraits(.isHeader)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, MobileMetrics.inset)
      PageScroll {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(hosts) { host in
            if let tabs = data.serviceTabs?[host.id], !tabs.isEmpty {
              let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
              layout {
                HStack {
                  StatusMark(state: states[host.id] ?? .idle)
                  Text(host.host).mobileFont(17, .semibold).truncationMode(.middle)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if host.id == current, states[host.id] == .connected {
                  Button(action: disconnect) {
                    Text("Disconnect").mobileControlTarget()
                  }.foregroundStyle(MobileAccent.link)
                } else {
                  Text(states[host.id]?.label ?? "Not connected").secondaryText()
                }
              }
              LazyVGrid(
                columns: [.init(.adaptive(minimum: typeSize.isAccessibilitySize ? 290 : 147))],
                alignment: .leading
              ) {
                ForEach(tabs, id: \.self) { address in
                  VStack(alignment: .leading, spacing: 0) {
                    let page = preview(host, address)
                    ZStack(alignment: .topTrailing) {
                      Button {
                        open(host, address)
                      } label: {
                        ZStack {
                          HouseColor.fill
                          if let image = page?.image {
                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                              .frame(maxWidth: .infinity, maxHeight: 90, alignment: .top).clipped()
                          } else {
                            LibraryIcon("network", size: 30)
                          }
                        }
                      }

                    }.frame(height: 90).clipped()
                    HStack(spacing: 0) {
                      Button {
                        open(host, address)
                      } label: {
                        VStack(alignment: .leading, spacing: 4) {
                          Text(
                            address.destination ?? data.serviceTitles?[host.id]?[address.port]
                              ?? "Website"
                          )
                          .mobileFont(16, .semibold)
                          if let plugin = missing(host, address) {
                            Text("Turn on " + plugin.title).secondaryText()
                          }
                          Text(
                            ":\(address.port)" + (address.path == "/" ? "" : address.path)
                              + (page.map { " · " + $0.route } ?? "")
                          ).secondaryText()
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                      }
                      Button {
                        close(host, address)
                      } label: {
                        Glyph("xmark").font(.body.weight(.medium)).mobileControlTarget()
                      }.accessibilityLabel("Close website")
                    }
                  }.mobileCard().clipShape(RoundedRectangle(cornerRadius: MobileMetrics.card, style: .continuous))
                }
              }
            }
          }
          if data.serviceTabs?.values.allSatisfy(\.isEmpty) != false {
            Text("No open websites").secondaryText().padding(.vertical)
          }
        }.padding(20)
      }
      MobileGlassGroup {
        HStack(spacing: 8) {
          Button(action: new) {
            Label("Open a website", systemImage: "plus").frame(maxWidth: .infinity, minHeight: MobileMetrics.target)
              .contentShape(Capsule())
          }.buttonStyle(.plain).mobileGlassSurface(in: Capsule(), interactive: true)
          IconButton(label: "Hosts", symbol: "server.rack", action: showHosts ?? disconnect)
        }
      }.padding(.horizontal, 16).padding(.bottom, 5)
    }.mobileWorkPane().background(HouseColor.paper)
  }
}

#if os(macOS)
// The gallery draws an offscreen bar without iOS scroll-edge effects.
extension View {
  func serviceFade() -> some View {
    background(alignment: .bottom) {
      LinearGradient(
        colors: [HouseColor.paper.opacity(0), HouseColor.paper], startPoint: .top, endPoint: .bottom
      )
      .frame(height: 88).allowsHitTesting(false).ignoresSafeArea(edges: .bottom)
    }
  }
}

#endif

struct PadServiceHeader: View {
  let title: String
  let host: String
  let port: UInt16
  @Environment(\.prefersSideToolbar) private var sideToolbar
  let back, forward, reload, close: () -> Void
  var route: String? = nil
  @Environment(\.readerControls) private var controls
  @Environment(\.pageWidth) private var width
  @Environment(\.dynamicTypeSize) private var typeSize

  private var compact: Bool { width < 500 || typeSize.isAccessibilitySize }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      MobileGlassGroup {
        HStack(spacing: 8) {
          if let inset = controls?.leadingInset, inset > 0 {
            Color.clear.frame(width: inset, height: 1)
          }
          HStack(spacing: 0) {
            if !sideToolbar {
              IconButton(label: "Back", symbol: "chevron.left", circle: false, action: back)
            }
            IconButton(label: "Forward", symbol: "chevron.right", circle: false, action: forward)
            IconButton(label: "Reload", symbol: "arrow.clockwise", circle: false, action: reload)
          }.mobileGlassSurface(in: Capsule())
          if !compact { caption }
          Spacer(minLength: 0)
          if let route, !compact { Text(route).secondaryText().lineLimit(1) }
          IconButton(label: "Close this page", symbol: "xmark", action: close)
        }
      }
      if compact { caption }
    }.padding(.horizontal, 12).padding(.bottom, 5)
  }

  private var caption: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(title).mobileFont(16, .semibold).truncationMode(.middle)
      HStack(spacing: 6) {
        Text(verbatim: "\(host) · :\(port)").truncationMode(.middle)
        if let route, compact {
          Text(route).layoutPriority(1)
        }
      }.secondaryText()
    }.lineLimit(1)
  }
}
