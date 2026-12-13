import HouseStyle
import MobileCore
import SwiftUI

/// Keep a single instance of the form as the window, keyboard and fold change.
/// The division already includes the system's margins on both sides.
struct ConnectionLayout {
  let art: CGRect?
  let form: CGRect

  init(size: CGSize, division: CGRect?, first: Bool, accessible: Bool) {
    let bounds = CGRect(origin: .zero, size: size)
    var leading = CGRect.zero
    var trailing = bounds
    if let fold = division?.intersection(bounds), !fold.isNull {
      let edge: CGRectEdge = fold.width > fold.height ? .minYEdge : .minXEdge
      let vertical = edge == .minYEdge
      leading = bounds.divided(atDistance: vertical ? fold.minY : fold.minX, from: edge).slice
      trailing = bounds.divided(atDistance: vertical ? fold.maxY : fold.maxX, from: edge).remainder
      if trailing.width < 280 || trailing.height < 190 {
        trailing = leading
        leading = .zero
      }
    } else if first && size.width >= (accessible ? 920 : 720) && size.height >= 320 {
      (leading, trailing) = bounds.divided(atDistance: size.width / 2, from: .minXEdge)
    }
    art = first && leading.width >= 240 && leading.height >= 155 ? leading : nil
    form = trailing
  }
}

struct HostsPage: View {
  @Environment(\.renderingGallery) private var snapshot
  @Environment(\.dynamicTypeSize) private var type
  let hosts: [Profile]
  let history: [Visit]
  let states: [UUID: HostState]
  @Binding var query: String
  var error = ""
  let connect: () -> Void
  let settings: () -> Void
  let choose: (Profile) -> Void
  var edit: ((Profile) -> Void)?
  var remove: ((Profile) -> Void)?
  @State private var removal: Profile?
  @State private var help = false
  @FocusState private var focus: Bool
  private var first: Bool { hosts.isEmpty }
  private var empty: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    GeometryReader { geometry in
      let layout = ConnectionLayout(size: geometry.size, division: geometry.activeDivision,
                                    first: first, accessible: type.isAccessibilitySize)
      let form = layout.form
      // A hardware keyboard can hide and restore the software keyboard mid-edit.
      // Keep Continue anchored below the field for the duration of focus.
      let editing = focus && first && layout.art == nil
      if let art = layout.art {
        ConnectionArt()
          .frame(width: min(420, art.width * 0.88, art.height * 1.48))
          .position(x: art.midX, y: art.midY)
      }
      PageScroll {
        VStack(spacing: 0) {
          header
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
              Text("Connect to a computer").mobileFont(27, .bold)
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
            MainButton(title: "Continue", action: submit).padding(.top, 12)
            guidance.padding(.top, 22)
            Spacer(minLength: 16)
          } else {
            savedHosts.padding(.top, 14)
          }
        }
        .frame(maxWidth: first ? 410 : 660)
        .padding(.horizontal, min(28, form.width * 0.06))
        .padding(.top, 16).padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: editing ? 0 : form.height, alignment: .top)
        .animation(Motion.movement(), value: editing)
      }
      .scrollDismissesKeyboard(.interactively)
      .frame(width: form.width, height: form.height)
      .clipped()
      .position(x: form.midX, y: form.midY)
    }
    .background(HouseColor.paper)
    .sheet(isPresented: $help) { ConnectionHelp() }
    .sheet(item: $removal) { profile in
      RemoveHostConfirmation(profile: profile, cancel: { removal = nil }) {
        removal = nil
        remove?(profile)
      }.presentationDetents([.medium])
    }
  }

  private var header: some View {
    HStack(spacing: 10) {
      if first {
        RelayMark().frame(width: 25, height: 25).foregroundStyle(MobileAccent.link)
        Text("RelayBar").font(.headline)
      } else {
        Text("Hosts").mobileFont(32, .bold).accessibilityAddTraits(.isHeader)
      }
      Spacer(minLength: 0)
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
          .accessibilityHint("Enter a hostname, user@host or an SSH command.")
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
    .frame(minHeight: 56).card(18)
    .overlay {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .strokeBorder(MobileAccent.link.opacity(focus ? 0.85 : 0), lineWidth: 1.5)
        .allowsHitTesting(false).animation(Motion.fade(), value: focus)
    }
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
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  private var savedHosts: some View {
    VStack(spacing: 0) {
      ForEach(hosts) { profile in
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
          example("Tailscale", "studio", "Connect both devices to Tailscale. With MagicDNS on, use the computer’s device name. You can also use its Tailscale IP address.")
          example("Local network", "alex@192.168.1.20", "Use the computer’s local address on the same network. Replace alex with your username or leave it out to enter it next.")
          example("SSH command", "ssh -p 2222 alex@studio", "Paste an SSH command with an optional port. RelayBar reads the address without running the command.")
        }.frame(maxWidth: 520, alignment: .leading).padding(24)
      }
      .background(HouseColor.paper)
      .navigationTitle("Connection examples")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar { Button("Done") { dismiss() } }
    }
  }

  private func example(_ title: String, _ sample: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.headline)
      Text(sample).font(.body.monospaced()).foregroundStyle(HouseColor.ink)
      Text(detail).font(.subheadline).foregroundStyle(HouseColor.muted)
    }
  }
}
