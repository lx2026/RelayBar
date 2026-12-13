import HouseStyle
import MobileCore
import SwiftUI

/// One sheet stays mounted from account entry through host verification and authentication.
struct ConnectionSheet: View {
  let host: String
  let account: String
  let prompt: SignIn.Prompt?
  let status: String
  var error = ""
  var suggestedName = ""
  var state = HostState.connecting
  var offline: (() -> Void)?
  var edit: () -> Void = {}
  var retry: () -> Void = {}
  let submitAccount: (String) -> Void
  let trust: (LoginMethod) -> Void
  let submitPassword: (String, Bool) -> Void
  let copyKey: () -> Void
  let cancel: () -> Void
  @State private var username = ""
  @FocusState private var enteringName: Bool
  @State private var password = ""
  @State private var remember = false
  @State private var method = "Tailscale SSH"

  private var deviceKey: String {
    #if os(iOS)
      UIDevice.current.userInterfaceIdiom == .pad ? "This iPad’s key" : "This iPhone’s key"
    #else
      "This iPhone’s key"
    #endif
  }

  var body: some View {
    VStack(spacing: 0) {
      PageScroll {
        VStack(alignment: .leading, spacing: 8) {
          Text(title).mobileFont(25, .bold)
          Text(host).mobileFont(16, .medium).foregroundStyle(HouseColor.muted)
            .fixedSize(horizontal: false, vertical: true)
          if !error.isEmpty { Text(error).mobileFont(14).foregroundStyle(HouseColor.failure) }
          if account.isEmpty {
            Text("Username").secondaryText().padding(.top, 12)
            HStack(spacing: 4) {
              TextField("Username", text: $username).mobileField().focused($enteringName)
                .onAppear {
                  username = suggestedName
                  enteringName = true
                }.onSubmit(submitUsername)
                .frame(minHeight: 48)
              IconButton(label: "Clear username", symbol: "xmark.circle.fill", circle: false) {
                username = ""
                enteringName = true
              }.foregroundStyle(HouseColor.muted).opacity(username.isEmpty ? 0 : 1)
                .disabled(username.isEmpty).accessibilityHidden(username.isEmpty)
            }.padding(.leading, 14).padding(.trailing, 4).card()
            if !trimmedName.isEmpty && !validName {
              Text("Enter just the username, without spaces or the host address.")
                .mobileFont(14).foregroundStyle(HouseColor.failure)
            } else if !suggestedName.isEmpty {
              Text("Signing in as another user keeps saved accounts separate.").secondaryText()
            } else {
              Text("Use the name you sign in with on this computer.").secondaryText()
            }
          } else {
            Button(action: edit) {
              HStack {
                Glyph("person").foregroundStyle(HouseColor.muted)
                Text(account).mobileFont(17, .medium)
                Spacer()
                Text("Edit").mobileFont(15, .medium).foregroundStyle(MobileAccent.link)
              }.padding(.horizontal, 14).frame(minHeight: 50).card().contentShape(Rectangle())
            }.accessibilityLabel("Edit username").accessibilityValue(account).padding(.vertical, 6)
          }
          if case .failed(let reason) = state {
            Text(reason).mobileFont(16).fixedSize(horizontal: false, vertical: true)
            if let offline {
              Button("View saved files", action: offline).frame(minHeight: 44).foregroundStyle(MobileAccent.link)
            }
          } else if case .trust(let key) = prompt {
            Text("Check the host key").secondaryText().padding(.top, 16)
            VStack(alignment: .leading, spacing: 6) {
              Text(key.algorithm.replacingOccurrences(of: "ssh-", with: "").uppercased()).font(
                .caption.weight(.semibold)
              ).foregroundStyle(HouseColor.muted)
              Text(key.fingerprint).font(.footnote.monospaced()).textSelection(.enabled)
              Hairline().padding(.vertical, 6)
              Text("Compare it with the host’s own answer to").secondaryText()
              Text(
                "ssh-keygen -lf /etc/ssh/ssh_host_\(key.algorithm.contains("ed25519") ? "ed25519" : "ecdsa")_key.pub"
              )
              .font(.footnote.monospaced()).foregroundStyle(HouseColor.muted)
            }.padding(16).card()
            Text("Sign in").secondaryText().padding(.top, 16)
            VStack(spacing: 0) {
              row("Tailscale SSH", "Signs you in by your tailnet identity. No key or password.")
              Hairline().padding(.leading, 50)
              row("Password", "For an ordinary SSH server.")
              Hairline().padding(.leading, 50)
              HStack {
                row(deviceKey, "Made when a host asks for one.")
                Button("Copy key", action: copyKey).foregroundStyle(MobileAccent.link).padding(
                  .trailing, 12)
              }
            }.card()
            Text(
              "RelayBar tries Tailscale SSH first and only asks when the host wants something else."
            ).secondaryText()
          } else if prompt == .password {
            SecureField("Password", text: $password).padding(14).card()
            Button {
              remember.toggle()
            } label: {
              Label(
                "Keep on this device", systemImage: remember ? "checkmark.square.fill" : "square"
              ).frame(minHeight: 44)
            }
          } else if !account.isEmpty {
            HStack(spacing: 10) {
              ProgressView().controlSize(.small)
              Text(status).secondaryText()
            }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
      }
      VStack(spacing: 4) {
        if account.isEmpty {
          MainButton(title: "Check host key", action: submitUsername)
            .disabled(!validName).opacity(validName ? 1 : 0.48)
        } else if case .failed = state {
          MainButton(title: "Try again", action: retry)
        }
        if case .trust = prompt {
          MainButton(
            title: "Trust and connect",
            action: {
              trust(
                method == "Password" ? .password : method == deviceKey ? .key : .automatic
              )
            })
        }
        if prompt == .password {
          MainButton(title: "Sign in") {
            submitPassword(password, remember)
            password = ""
          }
        }
        Button("Cancel", action: cancel).frame(minHeight: 44).foregroundStyle(MobileAccent.link)
      }.padding(.horizontal, 20).padding(.bottom, 8)
    }.frame(maxWidth: 560).buttonStyle(.plain).frame(maxWidth: .infinity, maxHeight: .infinity).background(
      HouseColor.panel
    ).interactiveDismissDisabled()
  }
  private var title: String {
    if account.isEmpty { return suggestedName.isEmpty ? "Sign in" : "Edit username" }
    if case .failed = state { return "Couldn’t connect" }
    return "Sign in"
  }
  private var validName: Bool { HostEndpoint.validUsername(trimmedName) }
  private var trimmedName: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
  private func submitUsername() {
    guard validName else { return }
    submitAccount(trimmedName)
  }

  private func row(_ name: String, _ detail: String) -> some View {
    Button {
      method = name
    } label: {
      HStack(spacing: 12) {
        Glyph(method == name ? "checkmark.circle.fill" : "circle").font(.title2)
          .foregroundStyle(method == name ? MobileAccent.link : HouseColor.faint)
        VStack(alignment: .leading, spacing: 2) {
          Text(name).mobileFont(16, .semibold)
          Text(detail).secondaryText()
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56)
    }.accessibilityAddTraits(method == name ? .isSelected : [])
  }
}
