#if os(macOS)
import SwiftUI

/// The Mac window owns navigation. This form owns the fields for the selected desktop.
struct ScreenSignIn: View {
    let screen: ScreenLogin
    let connection: ServerConnection
    @ObservedObject var monitor: VNCMonitor
    @Binding var form: VNCLoginForm
    let connect: () -> Void

    @Environment(\.screenLoginStore) private var store
    @FocusState private var focus: Field?
    @State private var hoveringForget = false
    private enum Field { case username, password }

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 16) {
                    identity.frame(maxWidth: 380)
                    VStack(spacing: 16) {
                        credentials
                        if let issue {
                            Label(issue, systemImage: "exclamationmark.circle")
                                .font(.callout).foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        actions
                    }
                    .frame(maxWidth: 344)
                }
                .padding(.horizontal, 22).padding(.top, 39).padding(.bottom, 24)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button("Edit", systemImage: "square.and.pencil", action: screen.edit)
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .padding(.top, 14).padding(.trailing, 18)
        }
        .task {
            if !form.useSaved { focus = form.macUser && form.username.isEmpty ? .username : .password }
        }
    }

    private var identity: some View {
        VStack(spacing: 5) {
            DesktopIllustration(tint: form.macUser ? .blue : .purple)
                .scaleEffect(0.62).frame(width: 92, height: 63).padding(.bottom, 5)
            Text(screen.name).font(.system(size: 19, weight: .semibold))
                .lineLimit(2).multilineTextAlignment(.center)
            Text(endpoint)
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var endpoint: String {
        guard let port = connection.fixedPort, let target = connection.forwardedTo else { return connection.host }
        return "\(connection.host)  ·  \(port) → \(target)"
    }

    private var credentials: some View {
        GroupBox {
            VStack(spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text("Login").frame(minWidth: 74, alignment: .leading)
                        Picker("Login", selection: Binding(get: { form.macUser }, set: { chooseLogin($0) })) {
                            Text("Mac User").tag(true)
                            Text("VNC Password").tag(false)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if form.macUser {
                        GridRow {
                            Text("Username")
                            TextField("Mac username", text: $form.username)
                                .accessibilityLabel("Mac username")
                                .focused($focus, equals: .username)
                                .onSubmit { focus = .password }
                        }
                    }
                    GridRow {
                        Text("Password")
                        SecureField(passwordPrompt, text: Binding(get: { form.password }, set: { text in
                            // AppKit also writes back the empty value during focus and layout changes.
                            if text != form.password { form.password = text }
                        }))
                            .accessibilityLabel(form.macUser ? "Mac password" : "VNC password")
                            .focused($focus, equals: .password)
                            .onSubmit(connect)
                    }
                }
                .textFieldStyle(.roundedBorder)
                if let store {
                    Divider()
                    keychain(store)
                }
            }.padding(10)
        }
    }

    private func chooseLogin(_ macUser: Bool) {
        form.selectMacUser(macUser, suggestedUser: connection.suggestedUsername ?? "")
        form.remember = true
        if let store { form.openScreen(store) }
        screen.chooseLogin(macUser)
        monitor.stop()
        focus = form.useSaved ? nil : (macUser && form.username.isEmpty ? .username : .password)
    }

    private var passwordPrompt: String {
        if form.useSaved { return "••••••••" }
        return form.macUser ? "Mac password" : "Optional"
    }

    private func keychain(_ store: any ScreenLoginStore) -> some View {
        HStack(spacing: 8) {
            if form.useSaved {
                Label("Saved in Keychain", systemImage: "key.fill").foregroundStyle(.secondary)
            } else {
                Toggle(form.savedAccount == nil ? "Save in Keychain" : "Update in Keychain", isOn: $form.remember)
                    .toggleStyle(.checkbox)
                    .accessibilityLabel(form.savedAccount == nil ? "Save in Keychain" : "Update in Keychain")
            }
            Spacer()
            if form.savedAccount != nil {
                Button("Forget", role: .destructive) {
                    form.forgetScreen(store)
                    if form.savedAccount == nil { focus = .password }
                }
                .buttonStyle(.plain)
                .foregroundStyle(hoveringForget ? Color.red : Color.secondary)
                .onHover { hoveringForget = $0 }
                .help("Remove this saved login from Keychain")
                .accessibilityLabel("Forget saved login")
            }
        }.font(.callout).frame(minHeight: 20)
    }

    private var actions: some View {
        HStack {
            Label(connection.startsTunnelOnConnect ? "SSH starts on Connect · View only" : "SSH connected · View only",
                  systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
                .help("The desktop opens in view-only mode. Turn on Control to send input.")
            Spacer()
            Button(action: connect) {
                Text(monitor.issue == nil ? "Connect" : "Try Again").frame(minWidth: 78)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!form.valid || (connection.fixedPort ?? 0) == 0)
        }
    }

    private var issue: String? {
        if form.macUser && !form.valid && !form.username.isEmpty && !form.password.isEmpty {
            return VNCError.macCredentials.localizedDescription
        }
        return form.notice ?? monitor.issue
    }
}
#endif
