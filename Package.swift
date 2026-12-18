// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EMKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "EMKit", targets: ["EMKit"]),
    ],
    targets: [
        .target(
            name: "EMKit",
            path: "Sources/EMKit"
        ),
        .testTarget(
            name: "EMKitTests",
            dependencies: ["EMKit"],
            path: "Tests/EMKitTests"
        ),
    ]
)
