@testable import EMKit
import EMKitPresence
import EMKitReadReceipt
import UIKit
import XCTest

/// `EMKit v0.5.0`（catalog v0.5.0）三大 P0 插件全套离线单元测试：
/// 1. 契约与版本号（`EMKitVersion.current == "0.5.0"`、6 个新 Op、`PageIds.messageReadAckDetail`、`Intents.messageReadAckDetailTap`）
/// 2. 内置群 `@` 提及插件 `EMKitMentionPlugin`（`@` 浮层过滤与最大高度、长按头像插入、`beforeSend` 写入 `ext["em_at_list"]`、`afterReceive` 置 `hasMentionMe = true`、会话红字 `[有人@我]`、进入会话自动清零）
/// 3. 独立产品 `EMKitReadReceipt`（单聊单勾/双勾、群聊已读人数圆圈 `12` / 未读圆环、点击触发 `Intents.messageReadAckDetailTap`、`EMMessageReadAckDetailViewController` 分页加载）
/// 4. 独立产品 `EMKitPresence`（未安装时零 Presence 请求、安装后 `subscribe/publish/fetchStatus/unsubscribe`、`SlotIds.chatHeaderTitle` 头像 + 4 种状态圆点颜色 + 副标题实时刷新）
@MainActor
final class Phase4P0PluginsTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // 每个用例前重置 Kit 与 SdkBridge 内存数据层
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
    }

    override func tearDown() {
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
        super.tearDown()
    }

    private func makeBaseConfig(plugins: [any EmPlugin] = []) -> KitConfig {
        KitConfig(
            tokenProvider: { _ in ("mock_token", "easemob-demo#support-ngi") },
            plugins: plugins
        )
    }

    // MARK: - 1. Catalog v0.5.0 契约、版本号与默认零 Presence 请求

    func testCatalogV050VersionOpsAndZeroPresenceWhenNotInstalled() throws {
        // 1. 验证版本号已升级至 0.5.0
        XCTAssertEqual(EMKitVersion.current, "0.5.0")
        XCTAssertEqual(PageIds.messageReadAckDetail, "messageReadAckDetail")
        XCTAssertEqual(Intents.messageReadAckDetailTap.name, "message.readAckDetailTap")

        // 2. 默认安装核心 Kit（不传 EMKitPresence / EMKitReadReceipt）
        try Kit.shared.setupStrict(config: makeBaseConfig())

        // 3. 验证 6 个新 Op 均已注册
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.messageSendGroupReadAck.name))
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.messageFetchGroupReadAcks.name))
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.presenceSubscribe.name))
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.presenceUnsubscribe.name))
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.presenceFetchStatus.name))
        XCTAssertTrue(Kit.shared.hasRegisteredOp(Ops.presencePublish.name))

        // 4. 验证 builtin.mention 已作为内置默认插件安装
        XCTAssertTrue(Kit.shared.installedPlugins.contains(where: { $0.id == EMKitMentionPlugin.pluginId }))

        // 5. 核心要求：未安装 EMKitPresence 时零 Presence 请求且未注册 Presence 代理
        XCTAssertFalse(SdkBridge.shared.presenceDelegateRegistered)
        XCTAssertEqual(SdkBridge.shared.presenceRequestCount, 0)
        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.chatHeaderTitle), 0)
        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.messageBubbleLeadingStatus), 0)
    }

    // MARK: - 2. 内置群 @ 提及插件（EMKitMentionPlugin）

    func testMentionPluginPickerLongPressBeforeSendAfterReceiveAndClearOnEnter() async throws {
        try Kit.shared.setupStrict(config: makeBaseConfig())
        guard let mentionPlugin = Kit.shared.installedPlugins.first(where: { $0.id == EMKitMentionPlugin.pluginId }) as? EMKitMentionPlugin else {
            XCTFail("未找到内置插件 builtin.mention")
            return
        }

        // 准备群成员与昵称缓存
        let groupId = "group_p4_001"
        SdkBridge.shared.upsertUsers([
            User(userId: "u_alice", nickname: "林知夏"),
            User(userId: "u_bob", nickname: "陈小明超级无敌长昵称用于测试单行省略不撑爆浮层"),
        ])

        // 1. 验证提取活跃 `@关键词` 工具
        XCTAssertEqual(EMKitMentionPlugin.extractActiveAtKeyword(from: "你好 @"), "")
        XCTAssertEqual(EMKitMentionPlugin.extractActiveAtKeyword(from: "你好 @林"), "林")
        XCTAssertNil(EMKitMentionPlugin.extractActiveAtKeyword(from: "你好 @林知夏 下午好"))

        // 2. 验证 EMMentionPickerView 关键词过滤、@所有人 项与最大高度上限（240pt）
        var manyTargets: [EMMentionTarget] = [.all]
        for i in 1...15 {
            manyTargets.append(EMMentionTarget(userId: "u_\(i)", displayName: "成员\(i)"))
        }
        manyTargets.append(EMMentionTarget(userId: "u_alice", displayName: "林知夏"))
        let picker = EMMentionPickerView(maxHeight: 240, theme: .default)
        picker.configure(targets: manyTargets, keyword: "")
        XCTAssertLessThanOrEqual(picker.currentTargetHeight, 240)
        XCTAssertEqual(picker.filteredTargets.first?.isAll, true)

        picker.applyFilter(keyword: "林")
        XCTAssertEqual(picker.filteredTargets.count, 1)
        XCTAssertEqual(picker.filteredTargets.first?.userId, "u_alice")

        // 3. 验证长按群成员头像（Intents.messageAvatarLongPress）发出插入 `@昵称 ` 通知并记录待发送目标
        var receivedInsertText: String?
        let token = NotificationCenter.default.addObserver(
            forName: EMKitChatNotifications.mentionInsertText,
            object: nil,
            queue: .main
        ) { note in
            receivedInsertText = note.userInfo?["text"] as? String
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let longPressPayload = MessageAvatarLongPressPayload(
            conversationId: groupId,
            conversationType: .group,
            userId: "u_alice"
        )
        _ = await Kit.shared.intents.emit(Intents.messageAvatarLongPress, longPressPayload)
        XCTAssertEqual(receivedInsertText, "@林知夏 ")
        XCTAssertEqual(mentionPlugin.pendingMentions(for: groupId).map(\.userId), ["u_alice"])

        // 4. 验证 beforeSend 中间件自动写入 ext["em_at_list"] = ["u_alice"]
        let draftMsg = Message.makeText(
            messageId: "m_at_1",
            conversationId: groupId,
            conversationType: .group,
            from: "me",
            to: groupId,
            text: "@林知夏 请确认方案"
        )
        let processed = try await Kit.shared.applyBeforeSendMiddlewares(draftMsg)
        XCTAssertNotNil(processed)
        let parsed = EMKitMentionPlugin.parseAtList(from: processed?.ext ?? [:])
        XCTAssertFalse(parsed.isAll)
        XCTAssertEqual(parsed.userIds, ["u_alice"])

        // 5. 验证 `@所有人` 写入 ext["em_at_list"] = "ALL"
        mentionPlugin.addPendingMention(.all, conversationId: groupId)
        let allMsg = Message.makeText(
            messageId: "m_at_all",
            conversationId: groupId,
            conversationType: .group,
            from: "me",
            to: groupId,
            text: "@所有人 明天 10 点开会"
        )
        let processedAll = try await Kit.shared.applyBeforeSendMiddlewares(allMsg)
        XCTAssertEqual(processedAll?.ext[EMKitMentionPlugin.atListExtKey], "ALL")

        // 6. 验证 afterReceive 识别 `@所有人` 并将 conversation.hasMentionMe 置为 true
        let incomingAll = Message.makeText(
            messageId: "m_recv_all",
            conversationId: groupId,
            conversationType: .group,
            from: "u_alice",
            to: groupId,
            text: "@所有人 紧急通知",
            status: .received,
            direction: .receive,
            ext: [EMKitMentionPlugin.atListExtKey: "ALL"]
        )
        _ = try await Kit.shared.applyAfterReceiveMiddlewares(incomingAll)
        XCTAssertTrue(SdkBridge.shared.mentionMeConversationIds.contains(groupId))
        XCTAssertEqual(
            SdkBridge.shared.conversations.first(where: { $0.conversationId == groupId })?.hasMentionMe,
            true
        )

        // 7. 验证进入会话（clearConversationUnreadLocally / openMessageWindow）后自动清除 hasMentionMe = false
        SdkBridge.shared.clearConversationUnreadLocally(conversationId: groupId)
        XCTAssertFalse(SdkBridge.shared.mentionMeConversationIds.contains(groupId))
        XCTAssertEqual(
            SdkBridge.shared.conversations.first(where: { $0.conversationId == groupId })?.hasMentionMe,
            false
        )
    }

    // MARK: - 3. 独立插件 EMKitReadReceipt（单聊双勾 + 群聊已读人数圆圈 + 已读详情页分页）

    func testReadReceiptPluginSingleDoubleCheckGroupCountAndDetailPagination() async throws {
        let readReceiptPlugin = EMKitReadReceiptPlugin()
        try Kit.shared.setupStrict(config: makeBaseConfig(plugins: [readReceiptPlugin]))

        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.messageBubbleLeadingStatus), 1)

        // 1. 单聊：已送达（单勾 ✓）与对方已读（主题色双勾 ✓✓）
        let singleSent = Message.makeText(
            messageId: "m_single_1",
            conversationId: "u_peer",
            conversationType: .single,
            from: "me",
            to: "u_peer",
            text: "你好",
            status: .sent,
            direction: .send
        )
        let singleCtx1 = SlotRenderContext(conversationId: "u_peer", conversationType: .single, message: singleSent, kit: .shared)
        let singleIndicator1 = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleLeadingStatus, context: singleCtx1).first as? EMReadReceiptIndicatorView
        XCTAssertEqual(singleIndicator1?.mode, .single(isRead: false))
        XCTAssertEqual(singleIndicator1?.displayText, "✓")
        XCTAssertEqual(singleIndicator1?.accessibilityIdentifier, "emkit_read_receipt_single_check")

        var singleRead = singleSent
        singleRead.isReadAcked = true
        let singleCtx2 = SlotRenderContext(conversationId: "u_peer", conversationType: .single, message: singleRead, kit: .shared)
        let singleIndicator2 = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleLeadingStatus, context: singleCtx2).first as? EMReadReceiptIndicatorView
        XCTAssertEqual(singleIndicator2?.mode, .single(isRead: true))
        XCTAssertEqual(singleIndicator2?.displayText, "✓✓")
        XCTAssertEqual(singleIndicator2?.accessibilityIdentifier, "emkit_read_receipt_double_check")

        // 2. 群聊发送前中间件自动标记 isNeedGroupAck = true
        let groupDraft = Message.makeText(
            messageId: "m_grp_1",
            conversationId: "g_100",
            conversationType: .group,
            from: "me",
            to: "g_100",
            text: "收到请回复",
            status: .sent,
            direction: .send
        )
        let enrichedGroup = try await Kit.shared.applyBeforeSendMiddlewares(groupDraft)
        XCTAssertEqual(enrichedGroup?.isNeedGroupAck, true)

        // 3. 群聊 0 人已读展示未读空心圆环；12 人已读展示蓝色数字圆圈 `12`
        let groupCtx0 = SlotRenderContext(conversationId: "g_100", conversationType: .group, message: enrichedGroup, kit: .shared)
        let ringIndicator = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleLeadingStatus, context: groupCtx0).first as? EMReadReceiptIndicatorView
        XCTAssertEqual(ringIndicator?.mode, .group(readCount: 0))
        XCTAssertEqual(ringIndicator?.accessibilityIdentifier, "emkit_read_receipt_group_ring")

        var groupRead12 = enrichedGroup!
        groupRead12.groupAckCount = 12
        let groupCtx12 = SlotRenderContext(conversationId: "g_100", conversationType: .group, message: groupRead12, kit: .shared)
        let countIndicator = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleLeadingStatus, context: groupCtx12).first as? EMReadReceiptIndicatorView
        XCTAssertEqual(countIndicator?.mode, .group(readCount: 12))
        XCTAssertEqual(countIndicator?.displayText, "12")
        XCTAssertEqual(countIndicator?.accessibilityIdentifier, "emkit_read_receipt_group_count")

        // 4. 点击已读圆圈触发 Intents.messageReadAckDetailTap
        var tappedPayload: MessageReadAckDetailTapPayload?
        Kit.shared.intents.bind(Intents.messageReadAckDetailTap) { payload in
            await MainActor.run {
                tappedPayload = payload
            }
        }
        countIndicator?.onTap?()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(tappedPayload?.groupId, "g_100")
        XCTAssertEqual(tappedPayload?.messageId, "m_grp_1")

        // 5. 验证 EMMessageReadAckDetailViewController 分页拉取 5 条记录（pageSize = 2）
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let ackItems = (1...5).map { idx in
            GroupReadAckItem(
                ackId: "ack_\(idx)",
                messageId: "m_grp_1",
                from: "member_\(idx)",
                content: nil,
                count: 5,
                timestamp: now - idx * 1000
            )
        }
        SdkBridge.shared.upsertGroupReadAcks(conversationId: "g_100", messageId: "m_grp_1", items: ackItems)

        let detailVC = EMMessageReadAckDetailViewController(groupId: "g_100", messageId: "m_grp_1", pageSize: 2, kit: .shared)
        await detailVC.loadPage(reset: true)
        XCTAssertEqual(detailVC.items.count, 2)
        XCTAssertEqual(detailVC.nextCursor, "ack_2")

        await detailVC.loadPage(reset: false)
        XCTAssertEqual(detailVC.items.count, 4)
        XCTAssertEqual(detailVC.nextCursor, "ack_4")

        await detailVC.loadPage(reset: false)
        XCTAssertEqual(detailVC.items.count, 5)
        XCTAssertEqual(detailVC.totalCount, 5)
        XCTAssertNil(detailVC.nextCursor)
    }

    // MARK: - 4. 独立插件 EMKitPresence（按需注册、订阅/发布/取消订阅、chatHeaderTitle 4 态圆点）

    func testPresencePluginOpsAndChatHeaderTitleFourStates() async throws {
        let presencePlugin = EMKitPresencePlugin()
        try Kit.shared.setupStrict(config: makeBaseConfig(plugins: [presencePlugin]))

        // 1. 安装后自动按需注册代理并挂载 SlotIds.chatHeaderTitle
        XCTAssertTrue(SdkBridge.shared.presenceDelegateRegistered)
        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.chatHeaderTitle), 1)

        // 2. 验证 4 种在线状态解析（在线绿 / 忙碌橙 / 离开黄 / 离线灰）
        XCTAssertEqual(EMPresenceVisualState.resolve(from: PresenceStatus(userId: "u1", isOnline: true, statusDescription: "在线")).state, .online)
        XCTAssertEqual(EMPresenceVisualState.resolve(from: PresenceStatus(userId: "u1", isOnline: true, statusDescription: "忙碌中")).state, .busy)
        XCTAssertEqual(EMPresenceVisualState.resolve(from: PresenceStatus(userId: "u1", isOnline: true, statusDescription: "暂时离开")).state, .away)
        XCTAssertEqual(EMPresenceVisualState.resolve(from: PresenceStatus(userId: "u1", isOnline: false, statusDescription: "在线")).state, .offline)

        // 3. 验证单聊渲染 EMPresenceChatHeaderTitleView（群聊返回 nil 不覆盖）
        SdkBridge.shared.upsertUsers([User(userId: "u_peer", nickname: "陆明远")])
        let groupCtx = SlotRenderContext(conversationId: "g_1", conversationType: .group, kit: .shared)
        XCTAssertTrue(Kit.shared.renderSlotViews(for: SlotIds.chatHeaderTitle, context: groupCtx).isEmpty)

        let singleCtx = SlotRenderContext(conversationId: "u_peer", conversationType: .single, kit: .shared)
        let titleView = Kit.shared.renderSlotViews(for: SlotIds.chatHeaderTitle, context: singleCtx).first as? EMPresenceChatHeaderTitleView
        XCTAssertNotNil(titleView)
        XCTAssertEqual(titleView?.titleLabel.text, "陆明远")
        XCTAssertEqual(titleView?.currentVisualState, .offline)
        XCTAssertEqual(titleView?.subtitleLabel.text, "离线")

        // 4. 推送对端在线与忙碌状态，验证标题视图自动实时刷新圆点颜色与状态副标题
        SdkBridge.shared.applyPresenceStatuses([
            PresenceStatus(userId: "u_peer", isOnline: true, statusDescription: "在线")
        ])
        XCTAssertEqual(titleView?.currentVisualState, .online)
        XCTAssertEqual(titleView?.subtitleLabel.text, "在线")
        XCTAssertEqual(titleView?.statusDotView.backgroundColor, EMPresenceVisualState.online.dotColor)

        SdkBridge.shared.applyPresenceStatuses([
            PresenceStatus(userId: "u_peer", isOnline: true, statusDescription: "请勿打扰")
        ])
        XCTAssertEqual(titleView?.currentVisualState, .busy)
        XCTAssertEqual(titleView?.subtitleLabel.text, "请勿打扰")
        XCTAssertEqual(titleView?.statusDotView.backgroundColor, EMPresenceVisualState.busy.dotColor)

        // 5. 验证 subscribe / fetchStatus / publish / unsubscribe 4 个 Presence Op
        let subResult = try await presencePlugin.subscribe(userIds: ["u_peer", "u_other"])
        XCTAssertEqual(subResult.count, 2)
        XCTAssertTrue(SdkBridge.shared.presenceSubscribedIds.contains("u_other"))

        let fetchOut = try await Kit.shared.run(
            Ops.presenceFetchStatus,
            PresenceFetchStatusInput(userIds: ["u_peer"]),
            ctx: Kit.shared.makeInternalCtx()
        )
        XCTAssertEqual(fetchOut.statuses.first?.userId, "u_peer")
        XCTAssertEqual(fetchOut.statuses.first?.statusDescription, "请勿打扰")

        try await presencePlugin.publishStatus("忙碌")
        try await presencePlugin.unsubscribe(userIds: ["u_other"])
        XCTAssertFalse(SdkBridge.shared.presenceSubscribedIds.contains("u_other"))
        XCTAssertGreaterThanOrEqual(SdkBridge.shared.presenceRequestCount, 4)
    }
}
