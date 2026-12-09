import PreviewSupport
import Composition
import Foundation
import Network

package struct ServiceLabeller: Identifiable {
  package let id: String
  package let read: @Sendable (URL, [ProxyConfiguration], String?) async -> String?
}
package enum ServiceLabellers: ServiceKey { package typealias Value = Registry<ServiceLabeller> }
struct TitleFeature: Feature {
  @Need(ServiceLabellers.self) var registry
  func run(_ context: FeatureContext) async throws {
    try registry.register(.init(id: "title", read: fetchTitle), in: context)
  }
}
/// A website's title through its host's proxies: the shared probe with the website policy, which follows no redirect.
/// Only a whole 2xx answer names the page.
private func fetchTitle(_ url: URL, _ proxies: [ProxyConfiguration], _ userAgent: String?) async
  -> String?
{
  guard let fetched = await HTTPServiceProbe(policy: .website(userAgent: userAgent, proxies: proxies)).fetch(url),
    (200..<300).contains(fetched.response.statusCode), !fetched.interrupted
  else { return nil }
  let token = userAgent?.components(separatedBy: "RelayBar/").last
  return WebsiteName.recognizing(
    status: fetched.response.statusCode, contentType: fetched.response.mimeType, body: fetched.body, excluding: token)
}
