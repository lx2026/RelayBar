import Composition
import HouseStyle
import MobileCore
import SwiftUI

struct DCVForm {
  var viaSSH = false
  var address = ""
  var name = ""
  var editing: String?
  var port = "8443"
  var session = ""
}

struct DCVPage: View {
  let client: DCVClient
  @ObservedObject var prefs: PreferenceStore<Preferences>
  @Binding var form: DCVForm
  let sshHost: String?
  let openPrivate: (ServiceAddress) -> Void
  @Environment(\.openURL) private var openURL
  @Environment(\.dynamicTypeSize) private var type
  @State private var error: String?
  @FocusState private var focus: Field?
  private enum Field { case address, name, port, session }
  private var direct: URL? { client.address(form.address) }
  private var service: ServiceAddress? { client.onHost(port: form.port, session: form.session) }
  private var validPort: Bool { client.onHost(port: form.port, session: "") != nil }
  private var valid: Bool { form.viaSSH ? sshHost != nil && service != nil : direct != nil }
  private var desktops: [DCVBookmark] { prefs.value.dcvDesktops ?? [] }

  var body: some View {
    MobileFormPage(editing: focus != nil) { compact in
      MobileFormHeading(symbol: "cloud", title: form.viaSSH ? sshHost ?? "SSH host" : "Open a desktop",
                        subtitle: form.viaSSH ? "Connected over SSH" : "Use an EC2 host or a web client URL",
                        compact: compact)
      VStack(spacing: 14) {
        if sshHost != nil {
          let routes = Picker("Route", selection: $form.viaSSH) {
            Text("Direct").tag(false)
            Text("Via SSH").tag(true)
          }
          if type >= .xxLarge {
            routes.pickerStyle(.menu)
              #if os(iOS)
              .buttonStyle(.glass)
              #endif
          } else {
            routes.pickerStyle(.segmented).labelsHidden()
          }
        }
        fields
      }
      if let error {
        Text(error).font(.callout).foregroundStyle(HouseColor.failure)
      } else {
        Text(hint).font(.footnote).foregroundStyle(HouseColor.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 10) {
        MobilePrimaryButton(title: form.viaSSH ? "Open over SSH" : "Open in Browser",
                            systemImage: form.viaSSH ? "lock" : "arrow.up.forward.square", action: open)
          .disabled(!valid)
        if !form.viaSSH && (direct != nil || form.editing != nil) {
          let buttons = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
          buttons {
            if form.editing != nil {
              Button("Cancel Edit") { form = DCVForm() }
            }
            Button(form.editing == nil ? "Save Desktop" : "Save Changes", action: save)
              .disabled(direct == nil)
          }
          #if os(iOS)
          .buttonStyle(.glass)
          #else
          .buttonStyle(.bordered)
          #endif
          .controlSize(.large).foregroundStyle(HouseColor.ink)
        }
      }
      if !form.viaSSH && !desktops.isEmpty { saved }
    } aside: {
      VStack(alignment: .leading, spacing: 12) {
        Text("Amazon DCV").font(.headline)
        Text(form.viaSSH
          ? "The desktop opens here over your SSH connection. Verify the certificate before signing in."
          : "The desktop opens in your browser. Sign in there and return here to open another desktop.")
      }.foregroundStyle(HouseColor.muted)
    }
    .onChange(of: form.viaSSH) { focus = nil; error = nil }
    .onChange(of: form.address) { error = nil }
  }

  private var hint: String {
    if form.viaSSH {
      if !form.port.isEmpty && !validPort {
        return "Enter a port from 1 to 65535."
      }
      return "Opens the DCV web client on this SSH host. Check its certificate before signing in."
    }
    if !form.address.isEmpty && direct == nil {
      return "Use a host or HTTPS address without a username, password or query."
    }
    return "A host name uses port 8443. You can also paste a web client URL with a session ID, like studio:8443#work."
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 0) {
      if form.viaSSH {
        MobileFieldRow("Port") {
          TextField(mobile: "DCV port", text: $form.port, hint: "e.g. 8443")
            .mobileFieldTarget($focus, equals: .port)
            .accessibilityLabel("DCV port").mobilePortField(.next)
            .onSubmit { if validPort { focus = .session } }
        }
        Divider()
        MobileFieldRow("Session") {
          TextField(mobile: "Session ID", text: $form.session, hint: "Optional")
            .mobileFieldTarget($focus, equals: .session)
            .accessibilityLabel("Session ID").mobileField().onSubmit(open)
        }
      } else {
        MobileFieldRow("Address") {
          TextField(mobile: "DCV address", text: $form.address, hint: type.isAccessibilitySize ? "Host or URL" : "Host or HTTPS URL")
            .mobileField()
            .mobileFieldTarget($focus, equals: .address).accessibilityLabel("DCV address")
            .submitLabel(.go).onSubmit(open)
        }
        Divider()
        MobileFieldRow("Name") {
          TextField(mobile: "Desktop name", text: $form.name, hint: "Optional")
            .mobileFieldTarget($focus, equals: .name)
            .accessibilityLabel("Desktop name").submitLabel(.done).onSubmit { focus = nil }
        }
      }
    }.textFieldStyle(.plain).padding(.horizontal, MobileMetrics.inset).mobileCard()
  }

  private var saved: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Saved Desktops").font(.headline).accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(desktops) { entry in
          if entry.id != desktops.first?.id { Divider() }
          desktopRow(entry)
        }
      }.padding(.horizontal, MobileMetrics.inset).mobileCard()
    }
  }

  private func desktopRow(_ entry: DCVBookmark) -> some View {
    HStack {
      Button {
        if let url = client.address(entry.address) { launch(url) }
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "arrow.up.forward").font(.caption).foregroundStyle(HouseColor.muted)
          VStack(alignment: .leading, spacing: 3) {
            Text(entry.name.isEmpty ? entry.address : entry.name)
              .lineLimit(type.isAccessibilitySize ? nil : 1).truncationMode(.middle)
            if !entry.name.isEmpty {
              Text(verbatim: entry.address).font(.caption)
                .lineLimit(type.isAccessibilitySize ? nil : 1).truncationMode(.middle)
                .foregroundStyle(HouseColor.muted)
            }
          }
        }.multilineTextAlignment(.leading).padding(.vertical, type.isAccessibilitySize ? 8 : 0)
          .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain)
      Menu {
        Button("Edit", systemImage: "pencil") {
          form.editing = entry.id
          form.address = entry.address
          form.name = entry.name
          focus = .address
        }
        Button("Remove", systemImage: "trash", role: .destructive) {
          do {
            try prefs.update { $0.dcvDesktops?.removeAll { $0.id == entry.id } }
            if form.editing == entry.id { form = DCVForm() }
          } catch { self.error = error.localizedDescription }
        }
      } label: {
        Image(systemName: "ellipsis.circle").mobileControlTarget()
      }.accessibilityLabel("Desktop options")
    }
  }

  private func save() {
    guard let entry = DCVBookmark(client: client, address: form.address, name: form.name) else { return }
    do {
      try prefs.update { $0.saveDesktop(entry, replacing: form.editing) }
      focus = nil
      form = DCVForm()
    } catch { self.error = error.localizedDescription }
  }

  private func open() {
    guard valid else { return }
    focus = nil
    if form.viaSSH {
      if let service { openPrivate(service) }
    } else if let direct { launch(direct) }
  }

  private func launch(_ url: URL) {
    openURL(url) { opened in
      if !opened { error = "Couldn’t open this desktop in your browser." }
    }
  }
}
