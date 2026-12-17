// swift-tools-version: 6.2
import Foundation
import PackageDescription

let checkPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
  "App/Info.plist"
).path

let checks: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let webKitPlist: [LinkerSetting] = [
  .unsafeFlags(
    [
      "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
      "-Xlinker", checkPlist,
    ], .when(platforms: [.macOS]))
]

let package = Package(
  name: "RelayBarMobile",
  platforms: [.macOS(.v14), .iOS("27.0")],
  products: [.library(name: "MobileUI", targets: ["MobileUI"])],
  dependencies: [
    .package(path: "../../Packages/AppComposition"),
    .package(path: "../../Packages/RelayTransport"),
  ],
  targets: [
    .target(
      name: "MobileCore",
      dependencies: [
        .product(name: "ServerViewers", package: "AppComposition"),
        .product(name: "RelayWebRoutes", package: "RelayTransport"),
        .product(name: "Composition", package: "AppComposition"),
        .product(name: "DocumentReview", package: "AppComposition"), .product(name: "PreviewSupport", package: "AppComposition"),
        .product(name: "AssetGrouping", package: "AppComposition"),
        .product(name: "HouseStyle", package: "AppComposition"),
        .product(name: "MarkdownRendering", package: "AppComposition"),
        .product(name: "ReaderCore", package: "AppComposition"),
        .product(name: "RelayTransport", package: "RelayTransport"),
      ], resources: [.copy("Workspace")], swiftSettings: checks),
    .target(
      name: "MobileUI", dependencies: ["MobileCore", .product(name: "ServerViewers", package: "AppComposition")],
      resources: [.process("Artwork")], swiftSettings: checks),
    // The screen gallery draws the app's screens from test fixtures; it is not what the app ships, and only the
    // gallery and the tests link it, so no read it makes counts as the app's.
    .target(
      name: "MobileGallery",
      dependencies: [
        "MobileUI", "MobileCore",
        .product(name: "CompositionFixtures", package: "AppComposition"),
      ], path: "Tools/MobileGallery", swiftSettings: checks),
    .executableTarget(
      name: "ScreenGallery", dependencies: ["MobileGallery"], path: "Tools/ScreenGallery", swiftSettings: checks,
      linkerSettings: webKitPlist),
    .executableTarget(
      name: "WebViewCheck",
      dependencies: [
        "MobileCore", .product(name: "CompositionFixtures", package: "AppComposition"),
      ], path: "Tools/WebViewCheck", swiftSettings: checks, linkerSettings: webKitPlist),
    .testTarget(
      name: "MobileCoreTests", dependencies: [
        "MobileCore", "MobileUI", "MobileGallery", .product(name: "CompositionFixtures", package: "AppComposition"),
        .product(name: "HouseStyle", package: "AppComposition"),
        .product(name: "ServerViewers", package: "AppComposition"),
        .product(name: "OpenSSHTestServer", package: "RelayTransport"),
      ], swiftSettings: checks),
  ])
