import XCTest
import UIKit
import SwiftUI
@testable import EMKit

// MARK: - 一期插件、中间件、数据层与 UI 单元测试

@MainActor
final class Phase1PluginAndUITests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
    }

    /// 验证内置插件自动加载且覆盖全部一期核心 Op
    func testBuiltinPluginsAndOpsRegisteredOnSetup() async throws {
        let config = KitConfig { _ in ("token", "appkey") }
        try Kit.shared.setupStrict(config: config)

        // 核心数据层 Op
        let requiredOps = [
            Ops.authLogin.name,
            Ops.authLogout.name,
            Ops.conversationLoadList.name,
            Ops.conversationDelete.name,
            Ops.conversationClearMessages.name,
            Ops.conversationMarkRead.name,
            Ops.conversationSetPinned.name,
            Ops.conversationSetMuted.name,
            Ops.messageSend.name,
            Ops.messageResend.name,
            Ops.messageLoadHistory.name,
            Ops.messageRecall.name,
            Ops.messageDelete.name,
            Ops.messageSendReadAck.name,
            Ops.messageDownloadAttachment.name,
            Ops.contactLoadList.name,
            Ops.contactSearchUser.name,
            Ops.contactSendRequest.name,
            Ops.contactLoadRequests.name,
            Ops.contactAcceptRequest.name,
            Ops.contactDeclineRequest.name,
            Ops.contactRemove.name,
            Ops.groupLoadJoined.name,
            Ops.groupFetchInfo.name,
            Ops.groupCreate.name,
            Ops.groupUpdateInfo.name,
            Ops.groupLoadMembers.name,
            Ops.groupAddMembers.name,
            Ops.groupRemoveMembers.name,
            Ops.groupSetAdmin.name,
            Ops.groupLeave.name,
            Ops.groupDestroy.name,
            Ops.groupTransferOwner.name,
            // 内置插件 Op
            Ops.locationPick.name,
            Ops.locationView.name,
            Ops.dialogConfirm.name,
            Ops.membersSelect.name,
            Ops.contactPick.name,
            Ops.filePick.name,
            Ops.mediaPickImage.name,
            Ops.mediaPickVideo.name,
            Ops.mediaCapture.name,
            Ops.voiceRecord.name,
        ]
        for opName in requiredOps {
            XCTAssertTrue(Kit.shared.hasRegisteredOp(opName), "缺少一期必填 Op: \(opName)")
        }

        // 内置位置插件可返回示例坐标
        let ctx = Kit.shared.makeInternalCtx()
        let picked = try await Kit.shared.run(Ops.locationPick, (), ctx: ctx)
        XCTAssertEqual(picked.location.name, "示例位置")

        // 默认确认框返回 confirmed = true
        let confirmed = try await Kit.shared.run(Ops.dialogConfirm, DialogConfirmInput(title: "确认删除", destructive: true), ctx: ctx)
        XCTAssertTrue(confirmed.confirmed)
    }

    /// 验证两个第三方插件冲突时报错，且通过 replaces 可合法替换
    func testPluginConflictAndReplacesResolution() throws {
        final class PluginA: EmPlugin {
            let id = "third.mapA"
            let version = "1.0.0"
            func install(api: EmPluginAPI) throws {
                try api.register(Ops.locationPick) { _, _ in
                    LocationPickOutput(location: Location(latitude: 1, longitude: 1, name: "A"))
                }
            }
        }
        final class PluginBConflict: EmPlugin {
            let id = "third.mapB"
            let version = "1.0.0"
            func install(api: EmPluginAPI) throws {
                try api.register(Ops.locationPick) { _, _ in
                    LocationPickOutput(location: Location(latitude: 2, longitude: 2, name: "B"))
                }
            }
        }
        final class PluginBReplace: EmPlugin {
            let id = "third.mapB"
            let version = "1.0.0"
            let replaces = ["third.mapA"]
            func install(api: EmPluginAPI) throws {
                try api.register(Ops.locationPick) { _, _ in
                    LocationPickOutput(location: Location(latitude: 2, longitude: 2, name: "B"))
                }
            }
        }

        let badConfig = KitConfig(tokenProvider: { _ in ("", "") }, plugins: [PluginA(), PluginBConflict()])
        XCTAssertThrowsError(try Kit.shared.setupStrict(config: badConfig))

        Kit.shared.reset()
        let okConfig = KitConfig(tokenProvider: { _ in ("", "") }, plugins: [PluginA(), PluginBReplace()])
        XCTAssertNoThrow(try Kit.shared.setupStrict(config: okConfig))
    }

    /// 验证插件依赖缺失校验
    func testPluginMissingDependencyThrows() {
        final class DependentPlugin: EmPlugin {
            let id = "third.needsBase"
            let version = "1.0.0"
            let requires = ["third.base"]
            func install(api: EmPluginAPI) throws {}
        }
        let cfg = KitConfig(tokenProvider: { _ in ("", "") }, plugins: [DependentPlugin()])
        XCTAssertThrowsError(try Kit.shared.setupStrict(config: cfg))
    }

    /// 验证核心 UIKit 页面与 SwiftUI 封装可正确装载，且后续期功能入口发出 feature.unavailable 事件
    func testCoreUIViewControllersAndSwiftUIHost() {
        let cfg = KitConfig { _ in ("", "") }
        Kit.shared.setup(config: cfg)

        // 1. 主 Tab 容器
        let tab = EMKitTabBarController(kit: .shared)
        tab.loadViewIfNeeded()
        XCTAssertEqual(tab.viewControllers?.count, 2)

        // 2. 聊天页（UICollectionView）与加号分页网格
        let chatVC = ChatViewController(conversationId: "u1", conversationType: .single, kit: .shared)
        chatVC.loadViewIfNeeded()
        let hasCollectionView = chatVC.view.subviews.contains { $0 is UICollectionView }
        XCTAssertTrue(hasCollectionView, "ChatViewController 必须基于 UICollectionView")

        // 3. 通讯录 / 好友申请 / 用户资料 / 群列表 / 群详情 / 群成员
        ContactListViewController(kit: .shared).loadViewIfNeeded()
        ContactRequestListViewController(kit: .shared).loadViewIfNeeded()
        UserProfilePageViewController(user: User(userId: "u1"), kit: .shared).loadViewIfNeeded()
        GroupListViewController(kit: .shared).loadViewIfNeeded()
        GroupInfoDetailViewController(groupId: "g1", kit: .shared).loadViewIfNeeded()
        GroupMemberListViewController(groupId: "g1", kit: .shared).loadViewIfNeeded()

        // 4. SwiftUI 封装与插槽桥接
        _ = EMKitHostView(kit: .shared)
        let slotView = makeSlotView(Text("SwiftUI Slot"))
        XCTAssertNotNil(slotView)

        // 5. 后续期事件验证
        var unavailableFeature: String?
        Kit.shared.onEvent(EventNames.featureUnavailable) { (payload: FeatureUnavailablePayload) in
            unavailableFeature = payload.feature
        }
        Kit.shared.emitFeatureUnavailable(FeatureIds.callAudio)
        XCTAssertEqual(unavailableFeature, FeatureIds.callAudio)

        // 6. 内置名片气泡渲染器验证
        let cardMsg = Message.makeUserCard(
            conversationId: "u1",
            conversationType: .single,
            from: "me",
            to: "u1",
            card: UserCard(userId: "u2", nickname: "Alice")
        )
        XCTAssertNotNil(Kit.shared.renderCustomMessageBubble(cardMsg))
    }

    /// 验证 Catalog 定稿常量完整性
    func testCatalogConstantsAligned() {
        XCTAssertEqual(FlowNames.contactAddFlow, "contact.addFlow")
        XCTAssertEqual(FlowNames.groupCreateFlow, "group.createFlow")
        XCTAssertEqual(FlowStepSpecs.groupCreateFlow.map(\.id), ["selectMembers", "fillInfo", "create", "openChat"])
        XCTAssertEqual(PageIds.conversationList, "conversationList")
        XCTAssertEqual(EventNames.featureUnavailable, "feature.unavailable")
        XCTAssertEqual(EMKitVersion.current, "0.3.3")
    }

    /// 验证用户资料缓存订阅、幂等合并写入与批量缺失资料回填（含聊天页/会话/通讯录联动）
    func testUserProfileUpsertSubscriptionAndBatchFetch() async throws {
        var providerRequested: [[String]] = []
        let config = KitConfig(
            tokenProvider: { _ in ("token", "appkey") },
            userInfoProvider: { userIds in
                providerRequested.append(userIds)
                return userIds.map { uid in
                    User(
                        userId: uid,
                        nickname: uid == "u_alice" ? "林知夏" : "陈小明",
                        avatarUrl: "https://example.com/\(uid).png"
                    )
                }
            }
        )
        try Kit.shared.setupStrict(config: config)

        // 1. 订阅用户资料缓存变更
        var latestUsers: [String: User] = [:]
        let token = SdkBridge.shared.subscribeUsers { map in
            latestUsers = map
        }
        defer { SdkBridge.shared.removeUserListener(token) }

        // 2. 批量拉取缺失资料并等待异步回填
        SdkBridge.shared.ensureUserProfiles(for: ["u_alice", "u_bob"])
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(providerRequested.count, 1)
        XCTAssertEqual(SdkBridge.shared.displayName(for: "u_alice"), "林知夏")
        XCTAssertEqual(latestUsers["u_alice"]?.avatarUrl, "https://example.com/u_alice.png")
        XCTAssertEqual(SdkBridge.shared.displayName(for: "u_unknown"), "u_unknown")

        // 3. 局部字段更新幂等合并：仅更新昵称时保留已有头像 URL
        SdkBridge.shared.upsertUsers([User(userId: "u_alice", nickname: "林知夏·产品", avatarUrl: nil)])
        XCTAssertEqual(SdkBridge.shared.displayName(for: "u_alice"), "林知夏·产品")
        XCTAssertEqual(SdkBridge.shared.user(for: "u_alice")?.avatarUrl, "https://example.com/u_alice.png")
    }
}
