import SwiftUI

/// The host app supplies storage only for a verified destination. A viewer never
/// receives the SSH credentials or a way to read another host's records.
@MainActor
public protocol VNCLoginStore: Sendable {
    func ports() throws -> [UInt16]
    func password(for port: UInt16) throws -> String?
    func remember(port: UInt16, password: String?) throws
    func forget(port: UInt16) throws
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

    var password = "" { didSet { filledFromKeychain = false; useSaved = false } }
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
    private(set) var filledFromKeychain = false
    var remember = true
    private(set) var ports: [UInt16] = []
    private(set) var notice: String?
    private var opened = false

    mutating func open(_ store: any VNCLoginStore, retrying: Bool) {
        password = ""
        do {
            ports = try store.ports()
            if !opened, let last = ports.first { portText = String(last) }
            opened = true
            if !retrying { select(portText, store: store) }
        } catch {
            ports = []
            notice = "Couldn’t load saved desktops. Unlock the device and try again."
        }
    }

    mutating func select(_ text: String, store: (any VNCLoginStore)?) {
        portText = text
        password = ""
        notice = nil
        guard let store, let port = UInt16(text), ports.contains(port) else { return }
        do {
            password = try store.password(for: port) ?? ""
            filledFromKeychain = !password.isEmpty
            remember = true
        } catch { notice = "Couldn’t load this password from Keychain." }
    }

    mutating func forget(_ port: UInt16, store: any VNCLoginStore) {
        do {
            try store.forget(port: port)
            ports.removeAll { $0 == port }
            password = ""
            remember = false
            notice = nil
        } catch {
            notice = "Couldn’t remove this login from Keychain. Try again."
        }
    }
}
