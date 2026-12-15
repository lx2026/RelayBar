// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppComposition",
    platforms: [.macOS(.v14), .iOS("27.0")],
    products: [
        .library(name: "ServerViewers", targets: ["ServerViewers"]),
        .library(name: "DocumentReview", targets: ["DocumentReview"]),
        .library(name: "Composition", targets: ["Composition", "CompositionUI"]),
        .library(name: "PreviewSupport", targets: ["PreviewSupport"]),
        .library(name: "CompositionFixtures", targets: ["CompositionFixtures"]),
        // Linked only by test targets: fails the running test when it reaches a live screen effect.
        .library(name: "AssetGrouping", targets: ["AssetGrouping"]),
        .library(name: "MarkdownRendering", targets: ["MarkdownRendering"]),
        .library(name: "HouseStyle", targets: ["HouseStyle"]),
        .library(name: "ReaderCore", targets: ["ReaderCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.7.0"),
        .package(url: "https://github.com/swiftlang/swift-cmark", exact: "0.8.0"),
        .package(url: "https://github.com/smittytone/HighlighterSwift.git", exact: "3.1.0"),
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.7.3")
    ],
    targets: [
        .target(name: "DocumentReview", dependencies: ["MarkdownRendering", "Composition", "PreviewSupport", "HouseStyle"]),
        .testTarget(name: "DocumentReviewTests", dependencies: ["DocumentReview", "MarkdownRendering", "CompositionFixtures", "ReaderCore"]),
        .target(name: "Composition"),
        .target(name: "ServerViewers", dependencies: [
                    "Composition", "HouseStyle", "CZlib",
                    .product(name: "BigInt", package: "BigInt", condition: .when(platforms: [.macOS]))
                ],
                resources: [.copy("BigInt-LICENSE.txt")],
                swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]),
        .testTarget(name: "ServerViewersTests", dependencies: ["ServerViewers", "Composition"]),
        .target(name: "CompositionUI", dependencies: ["Composition", "HouseStyle"]),
        .target(name: "HouseStyle", dependencies: ["Composition"]),
        .systemLibrary(name: "CZlib"),
        .target(name: "PreviewSupport", dependencies: ["Composition", "CZlib"]),
        .target(name: "CompositionFixtures", dependencies: ["Composition", "CompositionUI", "PreviewSupport", "HouseStyle", "ReaderCore"], path: "TestSupport/CompositionFixtures", resources: [.copy("PNG")]),
        .target(name: "AssetGrouping", dependencies: ["PreviewSupport", "ReaderCore"]),
        .target(name: "MarkdownRendering", dependencies: [
            .product(name: "cmark-gfm", package: "swift-cmark"),
            .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            .product(name: "Highlighter", package: "HighlighterSwift"),
            .product(name: "SwiftMath", package: "SwiftMath")
        ]),
        .testTarget(name: "CompositionTests", dependencies: ["Composition", "CompositionUI", "CompositionFixtures", "PreviewSupport", "AssetGrouping", "HouseStyle", "ReaderCore"]),
        // The reader's extension points, shared by both apps. Checked strictly for concurrency, as the mobile app is.
        .target(name: "ReaderCore", dependencies: ["Composition", "PreviewSupport", "DocumentReview", "HouseStyle", "MarkdownRendering"],
                swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]),
        .testTarget(name: "ReaderCoreTests", dependencies: ["ReaderCore", "Composition", "PreviewSupport", "CompositionFixtures"],
                    swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]),
        .testTarget(name: "MarkdownRenderingTests", dependencies: ["MarkdownRendering", "CompositionFixtures"],
                    resources: [.copy("ReferencePages")])
    ]
)
