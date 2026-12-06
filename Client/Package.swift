// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SwirlClient",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SwirlKit", targets: ["SwirlKit"]),
        .executable(name: "Swirl", targets: ["Swirl"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.65.0"),
        .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.27.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0"),
    ],
    targets: [
        // The protocol engine: connection, session state and transfers. No UI.
        .target(
            name: "SwirlKit",
            dependencies: [
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        // The SwiftUI Mac app.
        .executableTarget(
            name: "Swirl",
            dependencies: ["SwirlKit"]
        ),
        .testTarget(
            name: "SwirlKitTests",
            dependencies: ["SwirlKit"]
        ),
    ]
)
