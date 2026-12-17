#if os(iOS)
import HouseStyle
import SwiftUI

/// One form stays mounted when a fold moves or the software keyboard changes the usable area.
struct MobileScreenSignIn: View {
    let connection: ServerConnection
    @ObservedObject var monitor: VNCMonitor
    @Binding var form: VNCLoginForm
    let connect: () -> Void
    @Environment(\.vncLoginStore) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Field?
    @State private var portSelection: TextSelection?
    @State private var confirmingForget = false
    private enum Field { case port, username, password }
    private var suggestion: String { connection.suggestedUsername ?? "" }
    private var sample: Bool { connection.isSampleDesktop }
    private var validPort: Bool { form.portText.allSatisfy(\.isNumber) && (UInt16(form.portText) ?? 0) > 0 }
    private var usable: Bool { sample || (validPort && form.valid) }

    var body: some View {
        MobileFormPage(editing: focus != nil) { compact in
            MobileFormHeading(symbol: "display", title: connection.host,
                              subtitle: sample ? "Try the controls without a connection." : "Connected over SSH",
                              compact: compact)
            if !sample {
                VStack(spacing: 14) {
                    method
                    credentials
                }
                if !form.remember && form.savedAccount != nil && !form.useSaved {
                    Text("Use once. Your saved login won’t change.")
                        .font(.footnote).foregroundStyle(HouseColor.muted)
                }
            }
            if let message {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(HouseColor.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 10) {
                MobilePrimaryButton(title: monitor.issue == nil ? "Connect" : "Try again", action: submit)
                    .disabled(!usable)
                viewOnly.frame(maxWidth: .infinity)
                if form.macUser && monitor.issue != nil && !sample { MobileMacSetupLink() }
            }
        } aside: {
            VStack(alignment: .leading, spacing: 12) {
                if form.macUser && !sample {
                    Text("On the other Mac").font(.headline)
                    Text("Open System Settings → General → Sharing.")
                    Label("Remote Login", systemImage: "terminal")
                    Label("Screen Sharing", systemImage: "display")
                    Text("Turn both on and allow your account in each. Enter the password you use to log in to that Mac.")
                } else {
                    Text("Using the desktop").font(.headline)
                    Text("Pinch to zoom. Turn on Control to click and type with the keyboard and trackpad.")
                }
            }.foregroundStyle(HouseColor.muted)
        }
    }

    private var viewOnly: some View {
        Label("Starts in view-only mode", systemImage: "eye")
            .font(.footnote).foregroundStyle(HouseColor.muted)
            .accessibilityHint("Turn on Control to send input.")
    }

    private var method: some View {
        let picker = Picker("Sign in with", selection: Binding(
            get: { form.macUser },
            set: { enabled in
                focus = nil
                monitor.clearIssue()
                form.chooseMethod(enabled, suggestedUser: suggestion)
            }
        )) {
            Text("Mac User").tag(true)
            Text("VNC Password").tag(false)
        }
        return Group {
            if typeSize >= .xxLarge { picker.pickerStyle(.menu).buttonStyle(.glass) }
            else { picker.pickerStyle(.segmented).labelsHidden() }
        }
    }

    private var passwordHint: LocalizedStringKey {
        if form.useSaved { return typeSize.isAccessibilitySize ? "Replace" : "Tap to replace" }
        if !form.macUser { return "Optional" }
        return typeSize.isAccessibilitySize ? "Required" : "Mac password"
    }

    private var credentials: some View {
        VStack(alignment: .leading, spacing: 0) {
            MobileFieldRow("Port") {
                TextField("VNC port", text: Binding(get: { form.portText }, set: { changePort($0) }),
                          selection: $portSelection, prompt: Text("e.g. 5900").foregroundStyle(HouseColor.muted))
                    .mobilePortField(.next)
                    .onSubmit { if validPort { focus = form.macUser ? .username : .password } }
                    .accessibilityLabel("VNC port").mobileFieldTarget($focus, equals: .port)
                    .onChange(of: focus) { _, field in
                        let value = form.portText
                        portSelection = field == .port ? TextSelection(range: value.startIndex..<value.endIndex) : nil
                    }
                if !form.logins.isEmpty { savedPorts }
            }
            Divider()
            if form.macUser {
                MobileFieldRow("Username") {
                    TextField(mobile: "Mac username", text: $form.username, hint: "Short name")
                        .accessibilityLabel("Mac username").textContentType(.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next).mobileFieldTarget($focus, equals: .username)
                        .onSubmit { focus = .password }
                    if focus == .username && !form.username.isEmpty {
                        Button { form.username = "" } label: {
                            Image(systemName: "xmark.circle.fill").mobileControlTarget()
                        }.accessibilityLabel("Clear username").foregroundStyle(HouseColor.muted)
                    }
                }
                Divider()
            }
            MobileFieldRow("Password") {
                SecureField(mobile: form.macUser ? "Mac password" : "VNC password",
                            text: $form.password, hint: passwordHint)
                    .accessibilityLabel(form.macUser ? "Mac password" : "VNC password")
                    .textContentType(.password).submitLabel(.go)
                    .mobileFieldTarget($focus, equals: .password).onSubmit(submit)
            }
            if let store {
                Divider()
                keychain(store)
            }
        }
        .textFieldStyle(.plain)
        .padding(.horizontal, MobileMetrics.inset)
        .mobileCard()
    }

    private func keychain(_ store: any VNCLoginStore) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                 : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if form.useSaved || form.selectedLogin?.hasPassword == false && form.password.isEmpty {
                Label(form.useSaved ? "Using saved password" : "Port saved", systemImage: "key.fill")
                    .foregroundStyle(HouseColor.muted).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Toggle(form.savedAccount == nil ? "Save in Keychain" : "Update in Keychain", isOn: $form.remember)
                    .tint(MobileAccent.link)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if form.selectedLogin != nil {
                Button(role: .destructive) { confirmingForget = true } label: {
                    Text("Forget").mobileControlTarget()
                }
                .foregroundStyle(HouseColor.failure)
                .accessibilityLabel("Forget saved login")
                .confirmationDialog("Forget this login on port \(form.portText)?", isPresented: $confirmingForget,
                                    titleVisibility: .visible) {
                    Button("Forget Login", role: .destructive) {
                        form.forgetMobile(store)
                        if form.notice == nil { focus = .password }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes only the selected login from this device.")
                }
            }
        }
        .font(.subheadline).frame(minHeight: MobileMetrics.row).padding(.vertical, typeSize.isAccessibilitySize ? 10 : 0)
    }

    private var savedPorts: some View {
        Menu {
            ForEach(form.logins) { item in
                Button(String(item.port) + " · " + (item.account.macUser ? "Mac User" : "VNC Password")) {
                    focus = nil
                    changePort(String(item.port), method: item.account.macUser)
                }
            }
        } label: {
            Image(systemName: "chevron.up.chevron.down").mobileControlTarget()
        }.accessibilityLabel("Saved ports")
    }

    private func changePort(_ text: String, method: Bool? = nil) {
        if portSelection != nil { portSelection = nil }
        monitor.clearIssue()
        form.selectPort(text, suggestedUser: suggestion, method: method)
    }

    private var message: String? {
        if !sample && !form.portText.isEmpty && !validPort { return "Enter a port from 1 to 65535." }
        if form.macUser && !form.valid && !form.username.isEmpty && !form.password.isEmpty {
            return VNCError.macCredentials.localizedDescription
        }
        return form.notice ?? monitor.issue
    }

    private func submit() {
        guard usable else { return }
        focus = nil
        connect()
    }
}
#endif
