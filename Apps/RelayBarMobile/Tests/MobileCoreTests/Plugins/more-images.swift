import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

// More Image Formats's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func moreImageFormatsStillAddsItsTypesWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(PreviewPlugins.moreImages, node: "preview.more-images")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.moreImages, node: "preview.more-images", profile: profile,
    still: "Still in effect: Adds file types .bmp, .gif, .heic, .heif, .tif, .tiff, .webp", notWorking: nil)
  #expect(core.placeKinds(for: profile).facts(forName: "photo.webp").id == "image")
  let formats = try #require(core.runtime.service(Formats.self, realm: profile.realm))
  #expect(formats.descriptor(for: "photo.webp")?.id == "image", "a WebP file opens as an image")
  await core.runtime.shutdown()
}
