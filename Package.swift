// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EMKit",
    platforms: [.iOS(.v15)],
    products: [
        // 核心 UIKit（含一期 + 二期核心数据层与 11 个内置插件）
        .library(name: "EMKit", targets: ["EMKit"]),
        // 独立外部插件产品：消息表情回应
        .library(name: "EMKitReaction", targets: ["EMKitReaction"]),
        // 独立外部插件产品：群话题（子区）
        .library(name: "EMKitThread", targets: ["EMKitThread"]),
        // 独立外部插件产品：消息翻译
        .library(name: "EMKitTranslate", targets: ["EMKitTranslate"]),
        // 独立外部插件产品：单聊/群聊消息已读回执统计与已读详情页
        .library(name: "EMKitReadReceipt", targets: ["EMKitReadReceipt"]),
        // 独立外部插件产品：用户在线状态（Presence，按需零侵入）
        .library(name: "EMKitPresence", targets: ["EMKitPresence"]),
        // 独立音视频通话套件（三期）：与 EMKit 完全平级，零 EMKit 依赖
        .library(name: "EMCallKit", targets: ["EMCallKit"]),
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
        .target(
            name: "EMKitReaction",
            dependencies: ["EMKit"],
            path: "Sources/EMKitReaction"
        ),
        .target(
            name: "EMKitThread",
            dependencies: ["EMKit"],
            path: "Sources/EMKitThread"
        ),
        .target(
            name: "EMKitTranslate",
            dependencies: ["EMKit"],
            path: "Sources/EMKitTranslate"
        ),
        .target(
            name: "EMKitReadReceipt",
            dependencies: ["EMKit"],
            path: "Sources/EMKitReadReceipt"
        ),
        .target(
            name: "EMKitPresence",
            dependencies: ["EMKit"],
            path: "Sources/EMKitPresence"
        ),
        .target(
            name: "EMCallKit",
            dependencies: [],
            path: "Sources/EMCallKit"
        ),
        .testTarget(
            name: "EMKitTests",
            dependencies: [
                "EMKit",
                "EMKitReaction",
                "EMKitThread",
                "EMKitTranslate",
                "EMKitReadReceipt",
                "EMKitPresence",
            ],
            path: "Tests/EMKitTests",
            resources: [.process("TestHost-Info.plist")]
        ),
        .testTarget(
            name: "EMCallKitTests",
            dependencies: ["EMCallKit"],
            path: "Tests/EMCallKitTests"
        ),
    ]
)
