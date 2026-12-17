import Composition
import Foundation
import Network

extension Plugin {
  static let mobileDCV = Plugin(builtIn: "dcv", parts: [DCVClient()])
}

extension MobileComposition {
  package var dcvClient: DCVClient? {
    mountedPlugins.lazy.compactMap { $0.parts(DCVClient.self).first }.first
  }
}

/// A desktop address is not an SSH profile. Only a validated, reusable HTTPS URL may be kept.
package struct DCVClient: PluginPart {
  package func address(_ text: String) -> URL? {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty, input.utf8.count <= 512,
      input.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
      !input.contains("%"), !input.contains("\\") else { return nil }
    let raw = input.contains("://") ? input : "dcv://" + input
    guard var parts = URLComponents(string: raw, encodingInvalidCharacters: false),
      let scheme = parts.scheme?.lowercased(), scheme == "dcv" || scheme == "https",
      parts.user == nil, parts.password == nil, parts.query == nil,
      let host = parts.host?.lowercased(), validHost(host),
      !parts.path.contains("//"), !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
      validSession(parts.fragment ?? "") else { return nil }
    let authority = raw.dropFirst(scheme.count + 3).prefix { $0 != "/" && $0 != "#" }
    let suffix = authority.dropFirst(host.utf8.count)
    if suffix.isEmpty {
      if scheme == "dcv" { parts.port = 8443 }
    } else {
      guard suffix.first == ":", suffix.dropFirst().allSatisfy(\.isNumber),
        let port = UInt16(suffix.dropFirst()), port > 0 else { return nil }
      parts.port = Int(port)
    }
    parts.scheme = "https"
    parts.host = host
    if parts.path.isEmpty { parts.path = "/" }
    if parts.fragment == "" { parts.fragment = nil }
    return parts.url
  }

  /// Via SSH can reach only the selected host. Never fall back to a direct connection.
  package func onHost(port: String, session: String) -> ServiceAddress? {
    guard port.allSatisfy(\.isNumber), let number = UInt16(port), number > 0, validSession(session)
    else { return nil }
    return ServiceAddress(port: number, path: session.isEmpty ? "/" : "/#" + session, scheme: "https")
  }

  private func validSession(_ id: String) -> Bool {
    id.utf8.count <= 128 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._~".contains($0)) }
  }

  private func validHost(_ host: String) -> Bool {
    if host.hasPrefix("["), host.hasSuffix("]") { return IPv6Address(String(host.dropFirst().dropLast())) != nil }
    guard !host.isEmpty, host.utf8.count <= 253 else { return false }
    if host.allSatisfy({ $0.isNumber || $0 == "." }) { return IPv4Address(host) != nil }
    return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
      (1...63).contains(label.count) && label.first != "-" && label.last != "-"
        && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
  }
}

package struct DCVBookmark: Codable, Equatable, Identifiable {
  package let address: String
  package let name: String
  package var id: String { address }
  package init?(client: DCVClient, address: String, name: String) {
    guard let url = client.address(address) else { return nil }
    self.address = url.absoluteString
    self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
  }
}

extension Preferences {
  package mutating func saveDesktop(_ desktop: DCVBookmark, replacing old: String?) {
    var entries = dcvDesktops ?? []
    entries.removeAll { $0.id == old || $0.id == desktop.id }
    entries.insert(desktop, at: 0)
    dcvDesktops = entries
  }
}
