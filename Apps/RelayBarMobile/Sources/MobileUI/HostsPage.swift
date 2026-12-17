import HouseStyle
import MobileCore
import ServerViewers
import SwiftUI

/// Keep a single instance of the form as the window, keyboard and fold change.
/// The division already includes the system's margins on both sides.
struct ConnectionLayout {
  let art: CGRect?
  let form: CGRect

  /// In a two-column welcome, typing can move the keyboard's suggestion bar.
  /// Anchor both columns by width so that this does not move Continue.
  var columnInset: CGFloat? {
    guard let art, art.maxY > form.minY, form.maxY > art.minY else { return nil }
    return form.height < 490 ? 16 : min(184, form.width * 0.34)
  }

  init(size: CGSize, division: CGRect?, first: Bool, accessible: Bool, preferLeft: Bool = false) {
    let panes = MobilePanes(size: size, division: division, preferLeft: preferLeft)
    if first && panes.controls.size == size && size.width >= (accessible ? 920 : 720) && size.height >= 320 {
      let split = panes.controls.divided(atDistance: size.width / 2, from: .minXEdge)
      art = split.slice
      form = split.remainder
    } else {
      art = first ? panes.opposite : nil
      form = panes.controls
    }
  }
}

extension EnvironmentValues {
  @Entry var sampleWorkspace = false
}

#if os(iOS)
/// Sample files have their own temporary preferences, keys and in-process file service.
private struct SampleWorkspace: View {
  @StateObject private var application = MobileApplication(sampleFiles: true)
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        IconButton(label: "Close sample workspace", symbol: "xmark") { dismiss() }
          .keyboardShortcut(.cancelAction)
        Text("Sample workspace").font(.headline).multilineTextAlignment(.center)
          .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
        Color.clear.frame(width: MobileMetrics.target, height: 1)
      }.padding(.horizontal, MobileMetrics.inset).padding(.vertical, 6)
      MobileScreen(application: application).environment(\.sampleWorkspace, true)
    }.background(HouseColor.paper)
  }
}
#endif

struct HostsPage: View {
  @Environment(\.sampleWorkspace) private var sampleWorkspace
  @State private var samples = false
  @Environment(\.renderingGallery) private var snapshot
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.mobileRailOnLeft) private var railOnLeft
  @Environment(\.prefersSideToolbar) private var side
  let hosts: [Profile]
  let history: [Visit]
  let states: [UUID: HostState]
  @Binding var query: String
  var error = ""
  let connect: () -> Void
  let settings: () -> Void
  let choose: (Profile) -> Void
  var openScreen: (() -> Void)?
  var focusRequest: UUID?
  var edit: ((Profile) -> Void)?
  var remove: ((Profile) -> Void)?
  @State private var removal: Profile?
  @State private var help = false
  @FocusState private var focus: Bool
  private var first: Bool { hosts.isEmpty }
  private var empty: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    #if os(iOS)
    if snapshot {
      page
    } else {
      NavigationStack {
        page
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            if !side {
              ToolbarItem(placement: .principal) { identity }
            }
            if #available(iOS 27.1, *) {
              hostTools.axisBehavior(.verticalPreferred)
            } else {
              hostTools
            }
          }
      }
    }
    #else
    page
    #endif
  }

  #if os(iOS)
  private var hostTools: some ToolbarContent {
    ToolbarItemGroup(placement: .topBarTrailing) {
      if let openScreen, !sampleWorkspace {
        Button {
          focus = false
          openScreen()
        } label: {
          Image(systemName: "display").mobileControlTarget()
        }.accessibilityLabel("Open Screen")
      }
      Button {
        focus = false
        settings()
      } label: {
        Image(systemName: "gearshape").mobileControlTarget()
      }.accessibilityLabel("Settings")
    }
  }
  #endif

  private var page: some View {
    GeometryReader { geometry in
      let layout = ConnectionLayout(size: geometry.size, division: geometry.activeDivision,
                                    first: first, accessible: type.isAccessibilitySize, preferLeft: railOnLeft)
      let form = layout.form
      // A hardware keyboard can hide and restore the software keyboard mid-edit.
      // Keep Continue anchored below the field for the duration of focus.
      let editing = focus && first && layout.art == nil
      let inset = type.isAccessibilitySize ? 16 : layout.columnInset ?? 16
      if let art = layout.art {
        ConnectionArt()
          .frame(width: min(420, art.width * 0.88, art.height * 1.48))
          .position(x: art.midX, y: layout.columnInset == nil ? art.midY : min(art.midY, inset + 186))
      }
      PageScroll {
        VStack(spacing: 0) {
          if snapshot {
            header
          } else if side {
            identity.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
          }
          if first {
            Spacer(minLength: 12)
            let compact = editing || form.height < 490 || type.isAccessibilitySize
            if layout.art == nil && !compact {
              ConnectionArt()
                .frame(width: min(320, form.width * 0.78, form.height * 0.43))
                .padding(.bottom, 20)
                .transition(Motion.appearing)
            }
            VStack(spacing: 9) {
              Text("Connect to a computer").font(.title.bold())
                .accessibilityAddTraits(.isHeader)
              if !compact {
                Text("Open files, websites and remote desktops over SSH.")
                  .mobileFont(16).foregroundStyle(HouseColor.muted)
                  .frame(maxWidth: 318)
              }
            }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
          }
          address.padding(.top, first ? 24 : 16)
          if !error.isEmpty {
            Text(error).mobileFont(14).foregroundStyle(HouseColor.failure)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
          }
          if first {
            MobilePrimaryButton(title: "Continue", action: submit).padding(.top, 12)
            guidance.padding(.top, 22)
            #if os(iOS)
            if !editing && !sampleWorkspace {
              Button {
                focus = false
                samples = true
              } label: {
                Label("Explore sample files", systemImage: "folder")
                  .mobileFont(16, .medium).foregroundStyle(MobileAccent.link).mobileControlTarget()
              }.accessibilityHint("Open the bundled workspace without a server or password.")
            }
            #endif
            Spacer(minLength: 16)
          } else {
            savedHosts.padding(.horizontal, MobileMetrics.inset).mobileCard().padding(.top, 14)
          }
        }
        .frame(maxWidth: first ? 410 : 660)
        .padding(.horizontal, min(28, form.width * 0.06))
        .padding(.top, inset).padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: editing || layout.columnInset != nil ? 0 : form.height,
               alignment: .top)
        .animation(Motion.movement(), value: editing)
      }
      .scrollDismissesKeyboard(.interactively)
      .frame(width: form.width, height: form.height)
      .clipped()
      .position(x: form.midX, y: form.midY)
    }
    .background(HouseColor.paper)
    .onChange(of: focusRequest) { if first { focus = true } }
    #if os(iOS)
    .fullScreenCover(isPresented: $samples) { SampleWorkspace() }
    #endif
    .sheet(isPresented: $help) { ConnectionHelp() }
    .sheet(item: $removal) { profile in
      RemoveHostConfirmation(profile: profile, cancel: { removal = nil }) {
        removal = nil
        remove?(profile)
      }.presentationDetents([.medium, .large])
    }
  }

  private var identity: some View {
    HStack(spacing: 8) {
      RelayMark(size: 24)
      Text(first ? "RelayBar" : "Hosts").font(.headline).accessibilityAddTraits(.isHeader)
    }
  }

  private var header: some View {
    HStack(spacing: 10) {
      identity
      Spacer(minLength: 0)
      if let openScreen, !sampleWorkspace {
        IconButton(label: "Open Screen", symbol: "display") {
          focus = false
          openScreen()
        }
      }
      IconButton(label: "Settings", symbol: "gearshape") {
        focus = false
        settings()
      }
    }
  }

  private var address: some View {
    HStack(spacing: 10) {
      if !type.isAccessibilitySize {
        Glyph("terminal").font(.body.weight(.medium)).foregroundStyle(HouseColor.muted)
      }
      let placeholder = type.isAccessibilitySize ? "Host" : "Hostname or IP address"
      if snapshot {
        Text(placeholder).foregroundStyle(HouseColor.muted)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        TextField(placeholder, text: $query,
                  prompt: Text(placeholder).foregroundStyle(HouseColor.muted))
          .focused($focus).mobileField().onSubmit(submit)
          .frame(minHeight: 48).contentShape(Rectangle()).onTapGesture { focus = true }
          .accessibilityLabel("SSH host")
          .accessibilityHint("Enter a hostname, user@host, host:/folder or an SSH command.")
      }
      if !first {
        IconButton(label: "Add host", symbol: "arrow.right.circle.fill", circle: false, action: submit)
          .font(.title2).foregroundStyle(MobileAccent.link)
      } else if !empty {
        IconButton(label: "Clear address", symbol: "xmark.circle.fill", circle: false) {
          query = ""
          focus = true
        }.foregroundStyle(HouseColor.muted)
      }
    }
    .mobileFont(17).padding(.leading, 16).padding(.trailing, first && empty ? 16 : 4)
    .mobileInputCard(focused: focus)
  }

  private func submit() {
    guard !empty else { focus = true; return }
    focus = false
    connect()
  }

  private var guidance: some View {
    VStack(spacing: 3) {
      Text("Enter a Tailscale name or local address, or paste an SSH command.")
        .mobileFont(14).foregroundStyle(HouseColor.muted)
        .multilineTextAlignment(.center).frame(maxWidth: 300)
      Button {
        focus = false
        help = true
      } label: {
        HStack(spacing: 5) {
          Text("Connection examples").mobileFont(15, .medium)
          Glyph("chevron.forward").font(.caption2.weight(.semibold))
        }.frame(minHeight: 44).contentShape(Rectangle())
      }.foregroundStyle(MobileAccent.link)
    }.fixedSize(horizontal: false, vertical: true)
  }

  private var savedHosts: some View {
    VStack(spacing: 0) {
      ForEach(hosts) { profile in
        if profile.id != hosts.first?.id { Hairline().padding(.leading, 26) }
        HostRow(
          profile: profile, state: states[profile.id] ?? .idle,
          lastVisit: history.first { $0.profile == profile.id }, edit: edit.map { action in
            { focus = false; action(profile) }
          }
        ) { choose(profile) }
        .contextMenu {
          if remove != nil {
            Button("Remove Saved Host…", systemImage: "trash", role: .destructive) { removal = profile }
          }
        }
        .accessibilityAction(named: "Remove Saved Host…") { if remove != nil { removal = profile } }
      }
    }
  }
}

private struct ConnectionHelp: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          #if os(iOS)
          MobileMacSetupLink()
          #endif
          example("Tailscale", "studio", "Connect both devices to Tailscale. With MagicDNS on, use the computer’s device name. You can also use its Tailscale IP address.")
          example("Local network", "alex@192.168.1.20",
                  "Use the computer’s local address on the same network. Replace alex with your username or leave it out to enter it next.",
                  spoken: "alex at one nine two dot one six eight dot one dot two zero")
          example("Open a folder", "alex@studio:/var/log", "Go straight to a folder after signing in. The host’s home folder stays the same.")
          example("SSH command", "ssh -p 2222 alex@studio", "Paste an SSH command with an optional port. RelayBar reads the address without running the command.")
        }.frame(maxWidth: 520, alignment: .leading).padding(24)
      }
      .background(HouseColor.paper)
      .navigationTitle("Connection examples")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .modifier(MobileClose(label: "Close examples", action: { dismiss() }))
    }
  }

  private func example(_ title: String, _ sample: String, _ detail: String, spoken: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.headline)
      Text(sample).font(.body.monospaced()).foregroundStyle(HouseColor.ink)
        .accessibilityLabel(Text(verbatim: spoken ?? sample))
      Text(detail).font(.subheadline).foregroundStyle(HouseColor.muted)
    }
  }
}
