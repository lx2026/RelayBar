import HouseStyle
import MobileCore
import SwiftUI

extension EnvironmentValues {
  @Entry var homeColumns = false
  @Entry var workspaceSidebarVisible = false
}

/// The inset and the inner curve together describe the outer curve.
enum HomeEdges {
  static let inset: CGFloat = 12
  static let icon: CGFloat = 12
  static let group = icon + inset
  static let cover: CGFloat = 16
  static let reading = cover + inset
  static let sidebar: CGFloat = 32
}

struct HomeGroup<Rows: View>: View {
  enum Section {
    case places(hasPins: Bool)
    case recent(showAll: Binding<Bool>?)
    case websites

    var title: LocalizedStringKey {
      switch self {
      case .places: "Places"
      case .recent: "Recent"
      case .websites: "Websites"
      }
    }
  }

  private let section: Section
  private let rows: Rows
  @Environment(\.prefersSideToolbar) private var side
  @Environment(\.homeColumns) private var columns

  init(_ section: Section, @ViewBuilder rows: () -> Rows) {
    self.section = section
    self.rows = rows()
  }

  private var showsTitle: Bool {
    if case .places(false) = section { return columns }
    return true
  }

  private var spacing: CGFloat {
    if side { return 4 }
    if case .places = section { return 6 }
    return 0
  }

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      if showsTitle {
        HStack {
          Text(section.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
          Spacer(minLength: 0)
          if case .recent(let showAll?) = section {
            Button { showAll.wrappedValue.toggle() } label: {
              Text(showAll.wrappedValue ? "Show Less" : "Show All")
                .font(.subheadline.weight(.medium)).foregroundStyle(MobileAccent.link).mobileControlTarget()
            }
          }
        }
        .frame(minHeight: columns ? 44 : side ? 32 : nil)
        .padding(.horizontal, side ? 4 : 0)
      }
      if side {
        VStack(alignment: .leading, spacing: 0) { rows }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, HomeEdges.inset)
          .background(HouseColor.card, in: RoundedRectangle(cornerRadius: HomeEdges.group, style: .continuous))
      } else if case .places = section {
        rows.padding(.horizontal, 14).card(16)
      } else {
        rows
      }
    }
  }
}

extension HostWorkspace {
  // Keep the tailnet suffix when the short name is ambiguous.
  var homeHost: String {
    let parts = profile.host.split(separator: ".")
    guard parts.count == 4, profile.host.hasSuffix(".ts.net"), let name = parts.first,
      !profiles.value.hosts.contains(where: {
        $0.id != profile.id && $0.host.split(separator: ".").first == name
      })
    else { return profile.host }
    return String(name)
  }
}

struct HostStatusLine: View {
  let workspace: HostWorkspace
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let mark = StatusMark(state: workspace.state).scaleEffect(0.75).frame(width: 9)
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 2) {
        Text(workspace.profile.account).secondaryText()
        HStack(spacing: 5) {
          mark
          Text(workspace.state.label).secondaryText()
        }
      }.fixedSize(horizontal: false, vertical: true)
    } else {
      HStack(spacing: 5) {
        mark
        Text(workspace.profile.account + " · " + workspace.state.label).secondaryText().lineLimit(2)
      }
    }
  }
}

/// Keep the full width for the account and connection state when the host wraps.
struct StackedHostLabel: View {
  let workspace: HostWorkspace

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        RelayMark(size: 26)
        Text(verbatim: workspace.homeHost.replacingOccurrences(of: ".", with: ".\u{200B}"))
          .lineLimit(2).truncationMode(.middle)
          .frame(maxWidth: .infinity, alignment: .leading)
        Glyph("chevron.down").font(.system(size: MobileMetrics.symbol, weight: .medium))
          .foregroundStyle(HouseColor.muted)
      }
      HostStatusLine(workspace: workspace)
    }.multilineTextAlignment(.leading)
  }
}

struct HomeHeader: View {
  let workspace: HostWorkspace
  let short: Bool
  @Environment(\.workspaceSidebarVisible) private var sidebarVisible
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      let layout = typeSize >= .xxLarge
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        : AnyLayout(HStackLayout(spacing: 10))
      layout {
        if workspace.sideToolbar {
          Text("Home").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
          if typeSize < .xxLarge { Spacer(minLength: 0) }
        }
        if !sidebarVisible {
          Button(action: workspace.hosts) {
            hostLabel.frame(maxWidth: workspace.sideToolbar ? nil : .infinity, minHeight: MobileMetrics.target, alignment: .leading)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel("Switch host")
            .accessibilityValue([workspace.profile.host, workspace.profile.account, workspace.state.label]
              .joined(separator: ", "))
        }
        if !workspace.sideToolbar {
          HStack(spacing: 3) {
            if short { location }
            workspace.serverViewers(placement: .header)
            IconButton(label: "Settings", symbol: "gearshape", circle: false, action: workspace.settings)
          }.padding(.horizontal, 4).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .mobileGlassSurface(in: Capsule()).fixedSize()
        }
      }
      if !short && !workspace.sideToolbar { location }
    }
  }

  @ViewBuilder private var hostLabel: some View {
    let font = workspace.sideToolbar ? Font.callout.bold() : .title2.bold()
    if typeSize.isAccessibilitySize {
      StackedHostLabel(workspace: workspace).font(font)
    } else {
      HStack(spacing: 10) {
        RelayMark(size: workspace.sideToolbar ? 26 : (short ? 27 : 33))
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Text(verbatim: workspace.homeHost).font(font)
              .lineLimit(1).minimumScaleFactor(0.83).truncationMode(.middle)
            Glyph("chevron.down").font(.caption.weight(.bold)).foregroundStyle(HouseColor.muted)
          }
          HostStatusLine(workspace: workspace)
        }
      }.multilineTextAlignment(.leading)
    }
  }

  private var location: some View {
    let prompt = "Open a path, port or host"
    return Button(action: workspace.openLocationFromBar) {
      if short {
        Glyph("magnifyingglass").font(.body.weight(.medium)).mobileControlTarget()
      } else {
        HStack(spacing: 10) {
          Glyph("magnifyingglass").font(.body.weight(.medium))
          Text(typeSize.isAccessibilitySize ? "Search or open" : prompt).font(.callout)
        }.foregroundStyle(HouseColor.muted).multilineTextAlignment(.leading)
          .padding(.horizontal, 14).padding(.vertical, 9)
          .frame(maxWidth: .infinity, minHeight: MobileMetrics.row, alignment: .leading)
          .mobileCard()
          .contentShape(Rectangle())
      }
    }.buttonStyle(.plain)
      .accessibilityLabel("Search, \(workspace.profile.host), \(prompt), \(workspace.state.label)")
  }
}

/// Show the filename when the title is a document heading. VoiceOver gets the full location.
struct FileLocation: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let full: String
  init(_ visit: Visit, home: String?) {
    let path = visit.path as NSString
    let repeatsTitle = path.lastPathComponent == visit.title
    full = displayPath(repeatsTitle ? path.deletingLastPathComponent : visit.path, home: home)
  }
  var body: some View {
    let parts = full.split(separator: "/").suffix(2)
    let label = parts.map { $0 == "~" ? "Home" : String($0) }.joined(separator: "  ›  ")
    Text(verbatim: label.isEmpty ? full : label)
      .lineLimit(typeSize.isAccessibilitySize ? nil : 1).truncationMode(.head)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(Text(verbatim: full))
  }
}

/// Compact Home and expanded Start share the last file and its reading context.
struct ReadingCard: View {
  let visit: Visit
  let home: String?
  let kind: FileKind
  var host: String?
  var plugin: String?
  let action: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  private var label: String {
    switch kind {
    case .video: "Play video"
    case .image: "View image"
    default: "Continue reading"
    }
  }

  private var fileSymbol: String {
    switch kind {
    case .video: "play.fill"
    case .image: "photo"
    case .html: "chevron.left.forwardslash.chevron.right"
    case .data: "curlybraces"
    default: "doc.text"
    }
  }

  var body: some View {
    let shell = RoundedRectangle(cornerRadius: HomeEdges.reading, style: .continuous)
    Button(action: action) {
      HStack(spacing: 12) {
        if !typeSize.isAccessibilitySize {
          Glyph(fileSymbol).font(.title2.weight(.medium)).foregroundStyle(HouseColor.buttonText)
            .frame(width: 52, height: 66)
            .background(MobileAccent.link.gradient,
                        in: RoundedRectangle(cornerRadius: HomeEdges.cover, style: .continuous))
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 4) {
          let verb = Text(label).font(.footnote.weight(.semibold)).foregroundStyle(MobileAccent.link)
          let time = Text(visit.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
            .secondaryText()
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { verb; time }.fixedSize()
            VStack(alignment: .leading, spacing: 2) { verb; time }
          }
          Text(verbatim: visit.title).font(.headline)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2).truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
          if let host {
            Text(verbatim: host).secondaryText().lineLimit(typeSize.isAccessibilitySize ? nil : 1)
              .truncationMode(.middle)
          }
          FileLocation(visit, home: home).secondaryText()
          if let plugin {
            Text("Turn on " + plugin).secondaryText()
          } else if let heading = visit.position.heading, !heading.isEmpty {
            Text("At " + heading).secondaryText().lineLimit(typeSize.isAccessibilitySize ? nil : 1)
          } else if kind == .document && !visit.excerpt.isEmpty {
            Text(visit.excerpt).secondaryText().lineLimit(2)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if !typeSize.isAccessibilitySize {
          Glyph("arrow.forward").font(.body.weight(.semibold)).foregroundStyle(MobileAccent.link)
            .frame(width: 32, height: 32).background(MobileAccent.link.opacity(0.10), in: Circle())
            .accessibilityHidden(true)
        }
      }
      .multilineTextAlignment(.leading)
      .padding(HomeEdges.inset)
      .background(LinearGradient(colors: [MobileAccent.link.opacity(0.08), .clear],
                                 startPoint: .leading, endPoint: .trailing), in: shell)
      .background(HouseColor.card, in: shell)
      .overlay { shell.strokeBorder(HouseColor.line, lineWidth: 0.5).allowsHitTesting(false) }
      .contentShape(shell)
    }.buttonStyle(.plain)
  }
}
