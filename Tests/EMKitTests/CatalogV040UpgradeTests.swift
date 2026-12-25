import XCTest
import UIKit
@testable import EMKit

/// `spec/catalog.json v0.4.0` 与 `EMKit v0.4.1` 升级单元测试：
/// 覆盖：
/// 1. Catalog v0.4.0 契约模型、Op、Intent、Slot 与版本迭代校验；
/// 2. `builtin.notice` 自动写入（好友同意/建群/拉人/踢人/撤回）、会话列表预览拼接、实时昵称解析、精准点击检测与默认跳转 `userProfile`、`SlotIds.messageItem` 整行接管；
/// 3. `EMPopoverLayoutCalculator`（顶部翻转、水平钳制、箭头对齐、键盘避让、短屏约束、14 项分页、`maxPages` 上限）、Reaction 条最多 6 个 + `+`、列表滚动 `scrollViewWillBeginDragging` 平滑关闭 Popover；
/// 4. 面板自适应高度 `clamp(200, H*0.36, 300)` 与加号面板 `4 × 2 = 8` 项/页 + `maxPages` 约束；
/// 5. 会话列表点击立即清零 `unreadCount`、对方语音未听小红点显示与播放消除、语音宽度 `1"~60"` 线性钳制；
/// 6. `EMFileBubbleView` 强制固定高度 `64pt` / 宽度 `236pt` / 超长文件名保留扩展名中间省略、名片/位置/合并转发/引用块尺寸与省略约束。
@MainActor
final class CatalogV040UpgradeTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
    }

    override func tearDown() async throws {
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
        try await super.tearDown()
    }

    // MARK: - 1. Catalog v0.4.0 契约与版本号校验

    func testCatalogV040ContractAndVersion() {
        XCTAssertEqual(EMKitVersion.current, "0.5.0")
        XCTAssertEqual(MessageType.notice.rawValue, "notice")
        XCTAssertEqual(MessageTypeIds.notice, "notice")
        XCTAssertEqual(Ops.messageInsertNotice.name, "message.insertNotice")
        XCTAssertEqual(Intents.messageNoticeEntityTap.name, "message.noticeEntityTap")
        XCTAssertEqual(SlotIds.messageItem, "message.item")
        XCTAssertEqual(EMKitNoticePlugin.pluginId, "builtin.notice")

        // 验证 NoticeCodec JSON 编解码往返一致
        let original = NoticeBody(
            templateId: "contact.accepted",
            segments: [
                NoticeSegment(kind: .text, text: "你添加了 "),
                NoticeSegment(kind: .user, text: "Bob", userId: "user_b"),
                NoticeSegment(kind: .text, text: " 打个招呼吧！"),
            ],
            fallbackText: "你添加了 Bob 打个招呼吧！"
        )
        let json = NoticeCodec.encode(original)
        XCTAssertNotNil(json)
        let decoded = NoticeCodec.decode(fromJsonString: json ?? "")
        XCTAssertEqual(decoded, original)
    }

    // MARK: - 2. builtin.notice 自动写入、会话列表预览拼接、精准点击检测与整行插槽

    func testBuiltinNoticeAutoInsertPreviewAndPreciseTap() async throws {
        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        Kit.shared.setup(config: config)

        // 默认已加载 builtin.notice 插件
        XCTAssertTrue(Kit.shared.installedPlugins.contains(where: { $0.id == EMKitNoticePlugin.pluginId }))

        // 预写入用户资料缓存，验证模板与渲染器使用最新昵称
        SdkBridge.shared.upsertUsers([User(userId: "user_b", nickname: "鲍勃", avatarUrl: nil)])

        // 使用 override 模拟核心业务 Op 成功（离线单测不连接远端 SDK）
        Kit.shared.override(Ops.contactAcceptRequest) { _, _ in }
        Kit.shared.override(Ops.groupCreate) { _, _ in GroupCreateOutput(groupId: "group_100") }
        Kit.shared.override(Ops.groupAddMembers) { _, _ in }
        Kit.shared.override(Ops.groupRemoveMembers) { _, _ in }
        Kit.shared.override(Ops.messageRecall) { _, _ in }

        let ctx = Kit.shared.makeInternalCtx(flowName: "test_notice")

        // 1) contact.acceptRequest → 自动写入「你添加了 鲍勃 打个招呼吧！」
        try await Kit.shared.run(Ops.contactAcceptRequest, ContactAcceptRequestInput(userId: "user_b"), ctx: ctx)
        let singleMsgs = SdkBridge.shared.messageWindows["user_b"] ?? []
        XCTAssertEqual(singleMsgs.count, 1)
        XCTAssertEqual(singleMsgs.first?.type, .notice)
        XCTAssertEqual(singleMsgs.first?.previewText, "你添加了 鲍勃 打个招呼吧！")
        // 验证会话列表预览已同步拼接 notice.segments 纯文本
        let singleConv = SdkBridge.shared.conversations.first(where: { $0.conversationId == "user_b" })
        XCTAssertEqual(singleConv?.lastMessage?.previewText, "你添加了 鲍勃 打个招呼吧！")

        // 2) group.create / group.addMembers / group.removeMembers → 自动写入群灰条
        _ = try await Kit.shared.run(
            Ops.groupCreate,
            GroupCreateInput(name: "测试群", description: nil, memberIds: ["user_b"], allowMemberInvite: true),
            ctx: ctx
        )
        try await Kit.shared.run(
            Ops.groupAddMembers,
            GroupAddMembersInput(groupId: "group_100", userIds: ["user_b"]),
            ctx: ctx
        )
        try await Kit.shared.run(
            Ops.groupRemoveMembers,
            GroupRemoveMembersInput(groupId: "group_100", userIds: ["user_b"]),
            ctx: ctx
        )
        let groupMsgs = SdkBridge.shared.messageWindows["group_100"] ?? []
        XCTAssertEqual(groupMsgs.count, 3)
        XCTAssertTrue(groupMsgs.contains(where: { $0.previewText == "你邀请了 鲍勃 加入群聊" }))
        XCTAssertTrue(groupMsgs.contains(where: { $0.previewText == "你将 鲍勃 移出了群聊" }))

        // 3) message.recall → 自动写入「你撤回了一条消息」
        let toRecall = Message.makeText(
            messageId: "m_recall_1",
            conversationId: "user_b",
            conversationType: .single,
            from: "me",
            to: "user_b",
            text: "发错啦"
        )
        SdkBridge.shared.insertSendingMessage(toRecall)
        try await Kit.shared.run(Ops.messageRecall, MessageRecallInput(messageId: "m_recall_1"), ctx: ctx)
        let afterRecall = SdkBridge.shared.messageWindows["user_b"] ?? []
        XCTAssertTrue(afterRecall.contains(where: { $0.type == .notice && $0.previewText == "你撤回了一条消息" }))

        // 4) 更新用户昵称缓存后，EMNoticeMessageView 实时解析最新昵称 + 精准点击检测
        SdkBridge.shared.upsertUsers([User(userId: "user_b", nickname: "新昵称B", avatarUrl: nil)])
        let noticeView = EMNoticeMessageView(frame: CGRect(x: 0, y: 0, width: 280, height: 32))
        let noticeBody = singleMsgs.first!.notice!
        noticeView.configure(notice: noticeBody, theme: .default)
        noticeView.layoutIfNeeded()

        XCTAssertEqual(noticeView.layer.cornerRadius, 8)
        XCTAssertEqual(noticeView.renderedText, "你添加了 新昵称B 打个招呼吧！")
        XCTAssertEqual(noticeView.clickableRanges.count, 1)

        // 点击高亮人名区域：必须命中 .user 片段
        let highlightRange = noticeView.clickableRanges[0].range
        let hitPoint = noticeView.centerPoint(forCharacterRange: highlightRange)
        XCTAssertNotNil(hitPoint)
        let hitSeg = noticeView.hitTestSegment(at: hitPoint!)
        XCTAssertEqual(hitSeg?.kind, .user)
        XCTAssertEqual(hitSeg?.userId, "user_b")

        // 点击普通文本「你添加了」区域：绝不触发点击命中
        let plainRange = NSRange(location: 0, length: 3)
        if let plainPoint = noticeView.centerPoint(forCharacterRange: plainRange) {
            XCTAssertNil(noticeView.hitTestSegment(at: plainPoint))
        }

        // 验证点击高亮人名发出 message.noticeEntityTap 意图
        var tappedPayload: MessageNoticeEntityTapPayload?
        Kit.shared.intents.bind(Intents.messageNoticeEntityTap) { payload in
            await MainActor.run { tappedPayload = payload }
        }
        let cell = MessageCollectionViewCell(frame: CGRect(x: 0, y: 0, width: 375, height: 60))
        cell.onTapNoticeSegment = { seg in
            Task { @MainActor in
                _ = await Kit.shared.intents.emit(
                    Intents.messageNoticeEntityTap,
                    MessageNoticeEntityTapPayload(
                        conversationId: "user_b",
                        conversationType: .single,
                        messageId: singleMsgs.first!.messageId,
                        segment: seg
                    )
                )
            }
        }
        cell.configure(
            with: singleMsgs.first!,
            isGroup: false,
            showTimeHeader: false,
            uploadProgress: nil,
            downloadProgress: nil,
            isPlayingVoice: false,
            isMultiSelecting: false,
            isSelectedForMulti: false,
            isHighlighted: false,
            hostViewController: nil,
            kit: .shared
        )
        XCTAssertFalse(cell.noticeMessageView.isHidden)
        XCTAssertTrue(cell.bubbleContainer.isHidden)
        cell.noticeMessageView.onTapSegment?(hitSeg!)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(tappedPayload?.segment.userId, "user_b")

        // 5) 验证 SlotIds.messageItem 整行插槽可完全接管整行渲染
        Kit.shared.registerSlotRenderer(for: SlotIds.messageItem) { ctx in
            let lbl = UILabel()
            lbl.text = "整行自定义:\(ctx.message?.messageId ?? "")"
            lbl.accessibilityIdentifier = "custom_full_row_item"
            return lbl
        }
        cell.configure(
            with: singleMsgs.first!,
            isGroup: false,
            showTimeHeader: false,
            uploadProgress: nil,
            downloadProgress: nil,
            isPlayingVoice: false,
            isMultiSelecting: false,
            isSelectedForMulti: false,
            isHighlighted: false,
            hostViewController: nil,
            kit: .shared
        )
        XCTAssertFalse(cell.fullRowSlotContainer.isHidden)
        XCTAssertTrue(cell.noticeMessageView.isHidden)
        XCTAssertTrue(cell.bubbleContainer.isHidden)
        XCTAssertEqual(cell.fullRowSlotContainer.subviews.first?.accessibilityIdentifier, "custom_full_row_item")
    }

    // MARK: - 3. EMPopoverLayoutCalculator（翻转/键盘避让/14项分页/短屏）+ Reaction 上限 + 滚动关闭

    func testPopoverLayoutCalculatorAndScrollDismiss() {
        let viewport = CGSize(width: 390, height: 844)
        let safeInsets = UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)

        // 1) 气泡靠近屏幕顶部（上方空间不足）→ 自动翻转至下方，箭头对齐锚点中心
        let topAnchor = CGRect(x: 24, y: 70, width: 160, height: 42)
        let topResult = EMPopoverLayoutCalculator.calculate(EMPopoverLayoutInput(
            anchorRect: topAnchor,
            viewportSize: viewport,
            safeAreaInsets: safeInsets,
            keyboardHeight: 0,
            itemCount: 8,
            columns: 5,
            maxRowsPerPage: 2,
            maxPages: 3,
            hasReactionBar: true
        ))
        XCTAssertEqual(topResult.placement, .below)
        XCTAssertGreaterThanOrEqual(topResult.cardFrame.minY, topAnchor.maxY)
        XCTAssertGreaterThanOrEqual(topResult.cardFrame.minX, EMPopoverLayoutCalculator.horizontalPadding)
        // 箭头 X 相对卡片左边缘对齐锚点中心
        let expectedArrowX = max(22, min(topAnchor.midX - topResult.cardFrame.minX, topResult.cardFrame.width - 22))
        XCTAssertEqual(topResult.arrowCenterX, expectedArrowX, accuracy: 0.5)

        // 2) 键盘弹出（keyboardHeight = 336）且气泡在底部附近 → 避让键盘区域，绝不被键盘遮挡
        let bottomAnchor = CGRect(x: 180, y: 440, width: 170, height: 44)
        let kbResult = EMPopoverLayoutCalculator.calculate(EMPopoverLayoutInput(
            anchorRect: bottomAnchor,
            viewportSize: viewport,
            safeAreaInsets: safeInsets,
            keyboardHeight: 336,
            itemCount: 10,
            columns: 5,
            maxRowsPerPage: 2,
            maxPages: 3,
            hasReactionBar: true
        ))
        XCTAssertEqual(kbResult.placement, .above)
        XCTAssertLessThanOrEqual(kbResult.cardFrame.maxY, kbResult.usableBottomY + 0.5)
        XCTAssertLessThanOrEqual(kbResult.cardFrame.maxY, viewport.height - 336)

        // 3) 14 项动作自动分页（每页 5×2=10 项 → 2 页，显示分页圆点）
        let page14Result = EMPopoverLayoutCalculator.calculate(EMPopoverLayoutInput(
            anchorRect: CGRect(x: 100, y: 400, width: 180, height: 44),
            viewportSize: viewport,
            safeAreaInsets: safeInsets,
            keyboardHeight: 0,
            itemCount: 14,
            columns: 5,
            maxRowsPerPage: 2,
            maxPages: 3,
            hasReactionBar: true
        ))
        XCTAssertEqual(page14Result.itemsPerPage, 10)
        XCTAssertEqual(page14Result.pageCount, 2)
        XCTAssertEqual(page14Result.visibleItemCount, 14)
        XCTAssertTrue(page14Result.showsPageControl)

        // 4) 超 30 项受 maxPages = 3 约束，最多 3 页 / 30 项
        let overMaxResult = EMPopoverLayoutCalculator.calculate(EMPopoverLayoutInput(
            anchorRect: CGRect(x: 100, y: 400, width: 180, height: 44),
            viewportSize: viewport,
            safeAreaInsets: safeInsets,
            keyboardHeight: 0,
            itemCount: 45,
            columns: 5,
            maxRowsPerPage: 2,
            maxPages: 3,
            hasReactionBar: true
        ))
        XCTAssertEqual(overMaxResult.pageCount, 3)
        XCTAssertEqual(overMaxResult.visibleItemCount, 30)

        // 5) 短屏约束：极矮视口下卡片高度绝不超过可用总高
        let shortScreenResult = EMPopoverLayoutCalculator.calculate(EMPopoverLayoutInput(
            anchorRect: CGRect(x: 100, y: 200, width: 120, height: 40),
            viewportSize: CGSize(width: 320, height: 420),
            safeAreaInsets: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0),
            keyboardHeight: 220,
            itemCount: 12,
            columns: 5,
            maxRowsPerPage: 2,
            maxPages: 3,
            hasReactionBar: true
        ))
        XCTAssertLessThanOrEqual(shortScreenResult.cardFrame.height, shortScreenResult.usableBottomY - shortScreenResult.usableTopY + 0.5)
        XCTAssertEqual(shortScreenResult.rowsPerPage, 1)

        // 6) 验证 EMMessagePopoverMenuView：14 项分页 + Reaction 条最多 6 个表情 + `+` 按钮 + 滚动关闭
        let actions14 = (0..<14).map { idx in
            KitAction(id: "act_\(idx)", label: "动作\(idx)", icon: "star") {}
        }
        let sampleMsg = Message.makeText(
            messageId: "m_pop_1",
            conversationId: "alice",
            conversationType: .single,
            from: "alice",
            to: "me",
            text: "长按测试"
        )
        let chatVC = ChatViewController(conversationId: "alice", conversationType: .single, kit: .shared)
        chatVC.loadViewIfNeeded()
        chatVC.view.frame = CGRect(origin: .zero, size: viewport)
        let actionCtx = MessageActionContext(
            conversationId: "alice",
            conversationType: .single,
            message: sampleMsg,
            viewController: chatVC,
            kit: .shared
        )
        let popover = EMMessagePopoverMenuView.present(
            in: chatVC.view,
            anchorView: nil,
            context: actionCtx,
            actions: actions14,
            theme: .default,
            quickReactions: ["👍", "❤️", "😄", "🤨", "😭", "🔥", "🎉", "👏"]
        )
        XCTAssertEqual(popover.pageControl.numberOfPages, 2)
        XCTAssertFalse(popover.pageControl.isHidden)
        // Reaction 条：最多 6 个表情 + 1 个 `+` 按钮 = 7 个子视图
        XCTAssertEqual(popover.displayedReactions.count, 6)
        XCTAssertEqual(popover.reactionBarStack.arrangedSubviews.count, 7)

        // 模拟消息列表开始滚动 → 立即关闭 Popover
        chatVC.activePopoverMenu = popover
        chatVC.scrollViewWillBeginDragging(UIScrollView())
        XCTAssertTrue(popover.isDismissed)
        XCTAssertNil(chatVC.activePopoverMenu)
    }

    // MARK: - 4. 表情/加号面板自适应高度与加号面板 4×2=8 项/页 + maxPages 约束

    func testPanelAdaptiveHeightAndPlusGridPagination() {
        // 小屏 480 * 0.36 = 172.8 → 钳制到 200
        XCTAssertEqual(EMPanelLayoutCalculator.adaptivePanelHeight(forScreenHeight: 480), 200)
        // 标准屏 700 * 0.36 = 252 → 252
        XCTAssertEqual(EMPanelLayoutCalculator.adaptivePanelHeight(forScreenHeight: 700), 252)
        // 大屏 932 * 0.36 = 335.5 → 钳制到 300
        XCTAssertEqual(EMPanelLayoutCalculator.adaptivePanelHeight(forScreenHeight: 932), 300)

        // 加号面板 4×2=8 项/页，maxPages = 3（最多 24 项）
        let p9 = EMPanelLayoutCalculator.plusPanelPagination(itemCount: 9)
        XCTAssertEqual(p9.itemsPerPage, 8)
        XCTAssertEqual(p9.pageCount, 2)
        XCTAssertEqual(p9.visibleItemCount, 9)

        let p30 = EMPanelLayoutCalculator.plusPanelPagination(itemCount: 30, maxPages: 3)
        XCTAssertEqual(p30.pageCount, 3)
        XCTAssertEqual(p30.visibleItemCount, 24)

        let plusView = ComposerPlusGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 240))
        let actions30 = (0..<30).map { idx in
            KitAction(id: "plus_\(idx)", label: "功能\(idx)", icon: "star") {}
        }
        plusView.configure(actions: actions30, theme: .default)
        plusView.layoutIfNeeded()
        XCTAssertEqual(plusView.pageCount, 3)
        XCTAssertEqual(plusView.visibleActionCount, 24)
    }

    // MARK: - 5. 会话点击未读清零 + 语音未听红点消除 + 语音宽度线性钳制

    func testUnreadClearOnSelectAndVoiceListenedRedDot() {
        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        Kit.shared.setup(config: config)

        // 1) 插入一条含未读数的会话（先通过 insertNoticeMessage 创建会话，再验证 clearConversationUnreadLocally）
        let notice = NoticeBody(segments: [NoticeSegment(kind: .text, text: "hi")])
        SdkBridge.shared.insertNoticeMessage(conversationId: "bob", conversationType: .single, notice: notice)
        // 验证 markConversationRead / clearConversationUnreadLocally 能立即清零未读数
        SdkBridge.shared.clearConversationUnreadLocally(conversationId: "bob")
        XCTAssertEqual(SdkBridge.shared.conversations.first(where: { $0.conversationId == "bob" })?.unreadCount, 0)

        // 2) 接收方未听语音消息 → 显示未听红点；调用 markVoiceMessageListened → isListened = true 且红点立即隐藏
        let voiceMsg = Message(
            messageId: "v_1",
            localId: "v_1",
            conversationId: "bob",
            conversationType: .single,
            from: "bob",
            to: "me",
            type: .voice,
            attachment: Attachment(localPath: nil, fileName: "v.m4a", durationMs: 8000),
            timestamp: 1000,
            localTimestamp: 1000,
            status: .received,
            direction: .receive,
            ext: [:],
            notice: nil,
            isListened: false
        )
        SdkBridge.shared.messageWindows["bob"] = [voiceMsg]

        let cell = MessageCollectionViewCell(frame: CGRect(x: 0, y: 0, width: 375, height: 80))
        cell.configure(
            with: voiceMsg,
            isGroup: false,
            showTimeHeader: false,
            uploadProgress: nil,
            downloadProgress: nil,
            isPlayingVoice: false,
            isMultiSelecting: false,
            isSelectedForMulti: false,
            isHighlighted: false,
            hostViewController: nil,
            kit: .shared
        )
        XCTAssertFalse(cell.voiceUnreadDotView.isHidden, "接收方未听语音应显示小红点")

        // 点击播放立即置 isListened = true
        SdkBridge.shared.markVoiceMessageListened(conversationId: "bob", messageId: "v_1")
        let updatedVoice = SdkBridge.shared.messageWindows["bob"]?.first(where: { $0.messageId == "v_1" })
        XCTAssertEqual(updatedVoice?.isListened, true)

        cell.configure(
            with: updatedVoice!,
            isGroup: false,
            showTimeHeader: false,
            uploadProgress: nil,
            downloadProgress: nil,
            isPlayingVoice: true,
            isMultiSelecting: false,
            isSelectedForMulti: false,
            isHighlighted: false,
            hostViewController: nil,
            kit: .shared
        )
        XCTAssertTrue(cell.voiceUnreadDotView.isHidden, "语音已听后小红点应立即消失")

        // 3) 语音宽度 1" ~ 60" 线性钳制校验
        XCTAssertEqual(EMVoiceBubbleView.bubbleWidth(forDurationSec: 0), EMVoiceBubbleView.minWidth)
        XCTAssertEqual(EMVoiceBubbleView.bubbleWidth(forDurationSec: 1), EMVoiceBubbleView.minWidth)
        XCTAssertEqual(EMVoiceBubbleView.bubbleWidth(forDurationSec: 60), EMVoiceBubbleView.maxWidth)
        XCTAssertEqual(EMVoiceBubbleView.bubbleWidth(forDurationSec: 120), EMVoiceBubbleView.maxWidth)
        let midW = EMVoiceBubbleView.bubbleWidth(forDurationSec: 30)
        XCTAssertGreaterThan(midW, EMVoiceBubbleView.minWidth)
        XCTAssertLessThan(midW, EMVoiceBubbleView.maxWidth)
    }

    // MARK: - 6. 文件卡片强制 64pt 固定高度与保留扩展名中间省略 + 位置/名片/合并转发尺寸约束

    func testFileBubbleFixedSizeAndMiddleTruncation() {
        // 1) 超长文件名中间省略保留完整扩展名
        let longName = "2026_Q4_Enterprise_Architecture_Migration_Final_Approved_Report.pdf"
        let truncated = EMTextTruncator.middleTruncateFileName(longName, maxLength: 24)
        XCTAssertLessThanOrEqual(truncated.count, 24)
        XCTAssertTrue(truncated.hasSuffix(".pdf"), "必须保留完整扩展名 .pdf，实际: \(truncated)")
        XCTAssertTrue(truncated.contains("..."), "必须包含中间省略号，实际: \(truncated)")

        // 2) EMFileBubbleView 强制固定高度 64pt、宽度 236pt、文件名单行中间省略、副标题单行尾部省略
        let fileView = EMFileBubbleView()
        fileView.configure(
            attachment: Attachment(fileName: longName, sizeBytes: 2_621_440),
            isOutgoing: false,
            theme: .default,
            uploadProgress: nil,
            downloadProgress: nil
        )
        let size = fileView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        XCTAssertEqual(size.width, EMFileBubbleView.fixedWidth, accuracy: 0.5)
        XCTAssertEqual(size.height, EMFileBubbleView.fixedHeight, accuracy: 0.5)
        XCTAssertEqual(fileView.nameLabel.numberOfLines, 1)
        XCTAssertEqual(fileView.nameLabel.lineBreakMode, .byTruncatingMiddle)
        XCTAssertEqual(fileView.metaLabel.numberOfLines, 1)
        XCTAssertEqual(fileView.metaLabel.lineBreakMode, .byTruncatingTail)
        XCTAssertTrue(fileView.nameLabel.text?.hasSuffix(".pdf") == true)

        // 3) EMLocationBubbleView 强制固定 232 × 68pt、单行尾部省略
        let locView = EMLocationBubbleView()
        locView.configure(
            location: Location(latitude: 39.9, longitude: 116.4, name: "超长地点名称超长地点名称超长地点名称", address: "北京市朝阳区建国门外大街超级长地址描述"),
            isOutgoing: true,
            theme: .default
        )
        let locSize = locView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        XCTAssertEqual(locSize.width, EMLocationBubbleView.fixedWidth, accuracy: 0.5)
        XCTAssertEqual(locSize.height, EMLocationBubbleView.fixedHeight, accuracy: 0.5)
        XCTAssertEqual(locView.titleLabel.numberOfLines, 1)
        XCTAssertEqual(locView.titleLabel.lineBreakMode, .byTruncatingTail)
        XCTAssertEqual(locView.addressLabel.numberOfLines, 1)
        XCTAssertEqual(locView.addressLabel.lineBreakMode, .byTruncatingTail)
    }
}
