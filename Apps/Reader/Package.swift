// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Reader",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        // The reader: its features and stores, and the views and commands RelayBar hosts in its own process.
        .library(name: "ReaderKit", targets: ["ReaderKit"]),
        .library(name: "ReaderViews", targets: ["ReaderViews"])
    ],
    dependencies: [.package(path: "../../Packages/AppComposition")],
    targets: [
        .target(name: "ReaderKit", dependencies: [
            .product(name: "Composition", package: "AppComposition"), .product(name: "DocumentReview", package: "AppComposition"), .product(name: "PreviewSupport", package: "AppComposition"), .product(name: "RemoteFileProtocol", package: "AppComposition"),
            .product(name: "AssetGrouping", package: "AppComposition"), .product(name: "MarkdownRendering", package: "AppComposition"),
            .product(name: "HouseStyle", package: "AppComposition")
        ]),
        .target(
            name: "ReaderViews",
            dependencies: ["ReaderKit", .product(name: "Composition", package: "AppComposition"), .product(name: "DocumentReview", package: "AppComposition"), .product(name: "PreviewSupport", package: "AppComposition"), .product(name: "RemoteFileProtocol", package: "AppComposition"), .product(name: "AssetGrouping", package: "AppComposition"), .product(name: "HouseStyle", package: "AppComposition")]
        ),
        .testTarget(
            name: "ReaderKitTests",
            dependencies: ["ReaderViews", "ReaderKit", .product(name: "CompositionFixtures", package: "AppComposition"), .product(name: "Composition", package: "AppComposition"), .product(name: "DocumentReview", package: "AppComposition"), .product(name: "PreviewSupport", package: "AppComposition"), .product(name: "RemoteFileProtocol", package: "AppComposition"), .product(name: "AssetGrouping", package: "AppComposition"), .product(name: "MarkdownRendering", package: "AppComposition"), .product(name: "HouseStyle", package: "AppComposition")],
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v5]
)
