import CryptoKit
import Foundation
import Security
import ServerViewers

/// One local Keychain item per forward and login method. Only the username is
/// needed to draw the form. The password and SSH fingerprint stay in the value.
@MainActor
struct ScreenLogins: ScreenLoginStore {
    private struct Scope: Encodable {
        let profile: UUID
        let host: String
        let arguments: [String]
        let rule: ForwardingRule
    }

    private struct Login: Codable {
        let account: ScreenAccount
        let hostKey: String
        let password: String
    }

    let route: ScreenRoute
    let hostKey: @MainActor () -> String?

    private func query(macUser: Bool) throws -> [CFString: Any] {
        let tunnel = route.tunnel
        let scope = Scope(profile: tunnel.id, host: tunnel.sshHost, arguments: tunnel.additionalArguments, rule: route.rule)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let key = SHA256.hash(data: try encoder.encode(scope))
        return [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: macUser ? "com.lx2026.RelayBar.Screen.MacUser.v1" : "com.lx2026.RelayBar.Screen.VNC.v1",
            kSecAttrAccount: Data(key).base64EncodedString()
        ]
    }

    func savedAccount(macUser: Bool) throws -> ScreenAccount? {
        var request = try query(macUser: macUser)
        request[kSecReturnAttributes] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let attributes = result as? [CFString: Any], let data = attributes[kSecAttrGeneric] as? Data
        else { throw CocoaError(.fileReadCorruptFile) }
        let account = try JSONDecoder().decode(ScreenAccount.self, from: data)
        guard account.macUser == macUser else { throw CocoaError(.fileReadCorruptFile) }
        return account
    }

    func password(for account: ScreenAccount) throws -> String {
        guard let key = hostKey() else { throw CancellationError() }
        var request = try query(macUser: account.macUser)
        request[kSecReturnData] = true
        var result: CFTypeRef?
        try check(SecItemCopyMatching(request as CFDictionary, &result))
        guard let data = result as? Data else { throw CocoaError(.fileReadCorruptFile) }
        let login = try JSONDecoder().decode(Login.self, from: data)
        guard login.account == account, login.hostKey == key, hostKey() == key else { throw CancellationError() }
        return login.password
    }

    func save(_ password: String, for account: ScreenAccount) throws {
        guard let key = hostKey(), !password.isEmpty else { throw CancellationError() }
        let request = try query(macUser: account.macUser)
        let login = Login(account: account, hostKey: key, password: password)
        let values: [CFString: Any] = [
            kSecAttrLabel: account.macUser ? "RelayBar Screen — Mac User" : "RelayBar Screen — VNC Password",
            kSecAttrGeneric: try JSONEncoder().encode(account),
            kSecValueData: try JSONEncoder().encode(login)
        ]
        let status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(request.merging(values) { _, new in new } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    func forget(macUser: Bool) throws {
        let status = SecItemDelete(try query(macUser: macUser) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func remove(for route: ScreenRoute) {
        let logins = ScreenLogins(route: route, hostKey: { nil })
        for macUser in [true, false] {
            do { try logins.forget(macUser: macUser) }
            catch { NSLog("RelayBar could not remove an obsolete Screen login from Keychain.") }
        }
    }

    static func removeObsolete(from old: Tunnel, keeping new: Tunnel?) {
        let sameHost = new?.sshHost == old.sshHost && new?.additionalArguments == old.additionalArguments
        for rule in old.rules where rule.viewerEndpoint != nil {
            if sameHost, new?.rules.contains(rule) == true { continue }
            remove(for: ScreenRoute(tunnel: old, rule: rule))
        }
    }
}
