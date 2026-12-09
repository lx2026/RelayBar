// swift-tools-version: 5.9

import PackageDescription

/// The products every target below uses from the shared package.
let shared: [Target.Dependency] = [
    .product(name: "Composition", package: "AppComposition"), .product(name: "DocumentReview", package: "AppComposition"),
    .product(name: "PreviewSupport", package: "AppComposition"), "RemoteHostContracts",
    .product(name: "AssetGrouping", package: "AppComposition"), .product(name: "HouseStyle", package: "AppComposition"),
    .product(name: "ReaderCore", package: "AppComposition")
]

let package = Package(
    name: "RelayBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "RelayBar", targets: ["RelayBar"]),
        // The reader: its features and stores, and the views and commands RelayBar hosts in its own process. The Xcode
        // project links these two from this package.
        .library(name: "ReaderKit", targets: ["ReaderKit"]),
        .library(name: "ReaderViews", targets: ["ReaderViews"]),
        // What the reader asks of RelayBar's remote files: the contracts RelayBar implements and the values they carry.
        .library(name: "RemoteHostContracts", targets: ["RemoteHostContracts"])
    ],
    dependencies: [
        .package(path: "../../Packages/AppComposition")
    ],
    targets: [
        .executableTarget(
            name: "RelayBar",
            dependencies: ["ReaderKit", "ReaderViews"] + shared,
            path: "Sources/RelayBar",
            resources: [
                .copy("Resources/THIRD_PARTY_NOTICES.txt")
            ],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "RelayBarTests",
            dependencies: ["RelayBar", "ReaderKit", "ReaderViews", .product(name: "CompositionFixtures", package: "AppComposition"),
                           .product(name: "ScreenEffectReports", package: "AppComposition"),
                           .product(name: "Composition", package: "AppComposition"), .product(name: "PreviewSupport", package: "AppComposition"),
                           "RemoteHostContracts", .product(name: "AssetGrouping", package: "AppComposition"),
                           .product(name: "MarkdownRendering", package: "AppComposition"), .product(name: "HouseStyle", package: "AppComposition")],
            path: "Tests/RelayBarTests",
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        // The seam between the reader and RelayBar. It knows neither side.
        .target(
            name: "RemoteHostContracts",
            dependencies: [.product(name: "Composition", package: "AppComposition"), .product(name: "DocumentReview", package: "AppComposition")]
        ),
        // The reader's targets keep their own settings: the Swift 5 language mode, without strict concurrency.
        .target(
            name: "ReaderKit",
            dependencies: [.product(name: "MarkdownRendering", package: "AppComposition")] + shared
        ),
        .target(
            name: "ReaderViews",
            dependencies: ["ReaderKit"] + shared
        ),
        .testTarget(
            name: "ReaderKitTests",
            dependencies: ["ReaderViews", "ReaderKit", .product(name: "CompositionFixtures", package: "AppComposition"),
                           .product(name: "ScreenEffectReports", package: "AppComposition"),
                           .product(name: "MarkdownRendering", package: "AppComposition")] + shared,
            resources: [.copy("Fixtures")]
        )
    ]
)
