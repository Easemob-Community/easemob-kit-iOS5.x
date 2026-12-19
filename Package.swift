// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EMKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "EMKit", targets: ["EMKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/easemob/HyphenateChat_iOS", exact: "5.2.0"),
    ],
    targets: [
        .target(
            name: "EMKit",
            dependencies: [
                .product(name: "HyphenateChat", package: "HyphenateChat_iOS"),
            ],
            path: "Sources/EMKit"
        ),
        .testTarget(
            name: "EMKitTests",
            dependencies: ["EMKit"],
            path: "Tests/EMKitTests",
            resources: [.process("TestHost-Info.plist")]
        ),
    ]
)
