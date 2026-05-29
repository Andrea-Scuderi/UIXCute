// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "UIXCute",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "UIXCute", targets: ["UIXCute"]),
    ],
    dependencies: [
        .package(url: "https://github.com/soto-project/soto", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "UIXCute",
            dependencies: [
                .product(name: "SotoBedrockRuntime", package: "soto"),
            ]
        ),
        .testTarget(
            name: "UIXCuteTests",
            dependencies: ["UIXCute"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
