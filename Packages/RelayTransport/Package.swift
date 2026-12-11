// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "RelayTransport",
    platforms: [.macOS(.v14), .iOS("27.0")],
    products: [.library(name: "RelayTransport", targets: ["RelayTransport"]),
               .library(name: "RelayWebRoutes", targets: ["RelayWebRoutes"]),
               // Test support: the loopback OpenSSH server the transport and mobile tests start.
               .library(name: "OpenSSHTestServer", targets: ["OpenSSHTestServer"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.105.0"),
        .package(url: "https://github.com/apple/swift-nio-ssh.git", exact: "0.15.1"),
        .package(url: "https://github.com/apple/swift-nio-transport-services.git", exact: "1.28.0"),
    ],
    targets: [
        .target(name: "RelayTransport", dependencies: [
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
        ]),
        .target(name: "RelayWebRoutes", dependencies: [
            "RelayTransport",
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "NIOEmbedded", package: "swift-nio"),
            .product(name: "NIOHTTP1", package: "swift-nio"),
        ]),
        .target(name: "OpenSSHTestServer", dependencies: [
            "RelayTransport",
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
        ], path: "TestSupport/OpenSSHTestServer"),
        .testTarget(name: "RelayTransportTests", dependencies: [
            "OpenSSHTestServer",
            "RelayWebRoutes",
            .product(name: "NIOPosix", package: "swift-nio"),
            "RelayTransport",
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
        ]),
    ]
)
