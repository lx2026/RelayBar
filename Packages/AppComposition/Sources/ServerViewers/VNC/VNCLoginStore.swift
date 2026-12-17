import SwiftUI

/// A mobile SSH profile can have both methods on a single port. No secret belongs in the picker.
public struct SavedScreenLogin: Equatable, Sendable, Identifiable {
    public let port: UInt16
    public let account: ScreenAccount
    public let hasPassword: Bool
    public var id: String { String(port) + (account.macUser ? ".mac" : ".vnc") }

    public init(port: UInt16, account: ScreenAccount, hasPassword: Bool) {
        self.port = port
        self.account = account
        self.hasPassword = hasPassword
    }
}

/// The app supplies storage only for a verified SSH profile. The viewer binds the
/// port for each attempt before resolving the account inside the open stream.
@MainActor
public protocol VNCLoginStore: Sendable {
    func savedLogins() throws -> [SavedScreenLogin]
    func login(at port: UInt16) -> any ScreenLoginStore
    func rememberPort(_ port: UInt16) throws
}

public struct ScreenDraft: Equatable, Sendable {
    let port: String
    let macUser: Bool
    let username: String
    let remember: Bool
}

/// A fixed SSH forward has two separate login methods. A nil username means classic VNC.
public struct ScreenAccount: Codable, Equatable, Sendable {
    public let username: String?
    public init(username: String?) { self.username = username }
    public var macUser: Bool { username != nil }
}

/// Only the account is offered while SSH is stopped. Resolve its password inside
/// the open connection so the host app can check the live SSH host key.
@MainActor
public protocol ScreenLoginStore: Sendable {
    func savedAccount(macUser: Bool) throws -> ScreenAccount?
    func password(for account: ScreenAccount) throws -> String
    func save(_ password: String, for account: ScreenAccount) throws
    func forget(macUser: Bool) throws
}

public extension EnvironmentValues {
    @Entry var screenDraft: Binding<ScreenDraft?>?
    @Entry var vncLoginStore: (any VNCLoginStore)?
    @Entry var screenLoginStore: (any ScreenLoginStore)?
}

@MainActor
struct VNCLoginForm {
    var portText = "5900"
    private(set) var macUser = false
    var username = "" {
        didSet { if username != oldValue { password = "" } }
    }
    var account: String? { macUser ? username.trimmingCharacters(in: .whitespacesAndNewlines) : nil }
    var valid: Bool {
        if useSaved { return true }
        guard let account else { return true }
        return (try? MacScreenSharing.validate(username: account, password: password)) != nil
    }

    mutating func selectMacUser(_ enabled: Bool, suggestedUser: String = "") {
        guard enabled != macUser else { return }
        password = ""
        macUser = enabled
        remember = !enabled
        username = enabled ? suggestedUser : ""
        notice = nil
    }

    var password = "" { didSet { useSaved = false } }
    private(set) var savedAccount: ScreenAccount?
    private(set) var useSaved = false

    mutating func openScreen(_ store: any ScreenLoginStore, retrying: Bool = false) {
        password = ""
        savedAccount = nil
        notice = nil
        do {
            savedAccount = try store.savedAccount(macUser: macUser)
            guard !retrying, let savedAccount, savedAccount.macUser == macUser else { return }
            username = savedAccount.username ?? ""
            useSaved = true
        } catch {
            notice = "Couldn’t load the saved login from Keychain."
        }
    }

    mutating func forgetScreen(_ store: any ScreenLoginStore) {
        do {
            try store.forget(macUser: macUser)
            savedAccount = nil
            password = ""
            remember = false
            notice = nil
        } catch {
            notice = "Couldn’t remove this login from Keychain. Try again."
        }
    }
    var remember = true
    private(set) var notice: String?
    private(set) var logins: [SavedScreenLogin] = []
    private var opened = false

    var draft: ScreenDraft {
        ScreenDraft(port: portText, macUser: macUser, username: username, remember: remember)
    }

    var selectedLogin: SavedScreenLogin? {
        logins.first { $0.port == UInt16(portText) && $0.account.macUser == macUser }
    }

    private mutating func reload(_ store: (any VNCLoginStore)?) {
        notice = nil
        do { logins = try store?.savedLogins() ?? [] }
        catch {
            logins = []
            notice = "Couldn’t load saved logins. Unlock the device and try again."
        }
    }

    /// Keep only nonsecret fields across a trip to Files. Never retry a rejected credential automatically.
    mutating func openMobile(_ store: (any VNCLoginStore)?, suggestedUser: String,
                             restoring: ScreenDraft?, retrying: Bool, requiresMacUser: Bool) {
        let previous = opened ? draft : restoring
        opened = true
        reload(store)
        portText = previous?.port ?? logins.first.map { String($0.port) } ?? "5900"
        let method = requiresMacUser || (previous?.macUser ?? logins.first?.account.macUser ?? true)
        let name = previous?.macUser == true ? previous?.username : nil
        chooseMethod(method, suggestedUser: suggestedUser, username: name, retrying: retrying)
        if !requiresMacUser, let previous { remember = previous.remember }
    }

    mutating func selectPort(_ text: String, suggestedUser: String, method: Bool? = nil) {
        portText = text
        let matching = logins.first { $0.port == UInt16(text) }
        chooseMethod(method ?? matching?.account.macUser ?? macUser, suggestedUser: suggestedUser)
    }

    mutating func chooseMethod(_ enabled: Bool, suggestedUser: String, username previous: String? = nil,
                               retrying: Bool = false) {
        password = ""
        selectMacUser(enabled, suggestedUser: suggestedUser)
        remember = true
        let login = selectedLogin
        savedAccount = login?.hasPassword == true ? login?.account : nil
        username = enabled ? previous ?? savedAccount?.username ?? suggestedUser : ""
        useSaved = !retrying && savedAccount == ScreenAccount(username: account)
    }

    mutating func forgetMobile(_ store: any VNCLoginStore) {
        guard let port = UInt16(portText), selectedLogin != nil else { return }
        forgetScreen(store.login(at: port))
        if notice == nil { reload(store) }
    }
}
