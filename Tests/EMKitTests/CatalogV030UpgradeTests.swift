import XCTest
import UIKit
@testable import EMKit
import EMKitTranslate

/// `spec/catalog.json v0.3.0` 架构扩展点全面升级单元测试：
/// 覆盖 5 个新插槽、`messageAvatarLongPress` 意图、Theme Token（正圆头像/去硬编码）、
/// `messageMenuStyle = .popover` 与第 4 档 `messageMenuPresenter`、
/// `EMMessageRenderContext`、`BuiltinQuotePlugin(.bottom)` 与 `EMKitTranslatePlugin(.insideBubble)`。
@MainActor
final class CatalogV030UpgradeTests: XCTestCase {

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

    // MARK: - 1. 5 个新插槽注册与页面实际挂载 + messageAvatarLongPress 意图

    func testFiveNewSlotsAndAvatarLongPressIntent() async {
        XCTAssertEqual(SlotIds.chatBackground, "chat.background")
        XCTAssertEqual(SlotIds.chatHeaderTitle, "chat.headerTitle")
        XCTAssertEqual(SlotIds.messageBubbleLeadingStatus, "message.bubbleLeadingStatus")
        XCTAssertEqual(SlotIds.groupDetailSections, "group.detailSections")
        XCTAssertEqual(SlotIds.listEmptyState, "list.emptyState")
        XCTAssertEqual(Intents.messageAvatarLongPress.name, "messageAvatar.longPress")

        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        Kit.shared.setup(config: config)

        // 1) 注册 chatBackground 与 chatHeaderTitle，并验证 ChatViewController 正确挂载
        Kit.shared.registerSlotRenderer(for: SlotIds.chatBackground) { _ in
            let v = UIView()
            v.accessibilityIdentifier = "test_watermark_bg"
            return v
        }
        Kit.shared.registerSlotRenderer(for: SlotIds.chatHeaderTitle) { ctx in
            let lbl = UILabel()
            lbl.text = "在线 · \(ctx.conversationId)"
            lbl.accessibilityIdentifier = "test_header_title"
            return lbl
        }
        Kit.shared.registerSlotRenderer(for: SlotIds.messageBubbleLeadingStatus) { ctx in
            let badge = UILabel()
            badge.text = ctx.message?.status == .sent ? "✓✓" : "✓"
            badge.accessibilityIdentifier = "test_leading_status"
            return badge
        }

        let chatVC = ChatViewController(conversationId: "alice", conversationType: .single, kit: .shared)
        chatVC.loadViewIfNeeded()

        XCTAssertEqual(chatVC.navigationItem.titleView?.accessibilityIdentifier, "test_header_title")
        let bgContainer = chatVC.view.subviews.first { $0.accessibilityIdentifier == "chat_background_slot" }
        XCTAssertNotNil(bgContainer)
        XCTAssertEqual(bgContainer?.isUserInteractionEnabled, false)
        XCTAssertEqual(bgContainer?.subviews.first?.accessibilityIdentifier, "test_watermark_bg")
        XCTAssertEqual(bgContainer?.subviews.first?.isUserInteractionEnabled, false)

        // 验证 MessageCollectionViewCell 挂载 messageBubbleLeadingStatus
        let cell = MessageCollectionViewCell(frame: CGRect(x: 0, y: 0, width: 375, height: 80))
        let msg = Message.makeText(
            messageId: "m_slot_1",
            conversationId: "alice",
            conversationType: .single,
            from: "me",
            to: "alice",
            text: "hello",
            status: .sent,
            direction: .send
        )
        cell.configure(
            with: msg,
            isGroup: false,
            showTimeHeader: false,
            uploadProgress: nil,
            downloadProgress: nil,
            isPlayingVoice: false,
            isMultiSelecting: false,
            isSelectedForMulti: false,
            isHighlighted: false,
            hostViewController: chatVC,
            kit: .shared
        )
        XCTAssertFalse(cell.leadingStatusStack.isHidden)
        XCTAssertEqual((cell.leadingStatusStack.arrangedSubviews.first as? UILabel)?.text, "✓✓")

        // 2) 注册 listEmptyState 并验证 ConversationListViewController 空态挂载
        Kit.shared.registerSlotRenderer(for: SlotIds.listEmptyState) { _ in
            let lbl = UILabel()
            lbl.text = "自定义空态视图"
            lbl.accessibilityIdentifier = "test_empty_state"
            return lbl
        }
        let convVC = ConversationListViewController(kit: .shared)
        convVC.loadViewIfNeeded()
        let foundEmpty = findSubview(in: convVC.view, identifier: "test_empty_state")
        XCTAssertNotNil(foundEmpty)

        // 3) 注册 groupDetailSections 并验证 GroupInfoDetailViewController 挂载
        Kit.shared.registerSlotRenderer(for: SlotIds.groupDetailSections) { ctx in
            let card = UILabel()
            card.text = "扩展分区:\(ctx.conversationId)"
            card.accessibilityIdentifier = "test_group_section"
            return card
        }
        let groupVC = GroupInfoDetailViewController(groupId: "g_100", kit: .shared)
        groupVC.loadViewIfNeeded()
        let foundSection = findSubview(in: groupVC.view, identifier: "test_group_section") as? UILabel
        XCTAssertEqual(foundSection?.text, "扩展分区:g_100")

        // 4) 验证 messageAvatarLongPress 意图绑定与派发
        var capturedPayload: MessageAvatarLongPressPayload?
        Kit.shared.intents.bind(Intents.messageAvatarLongPress) { payload in
            await MainActor.run {
                capturedPayload = payload
            }
        }
        let emitted = await Kit.shared.intents.emit(
            Intents.messageAvatarLongPress,
            MessageAvatarLongPressPayload(conversationId: "g_100", conversationType: .group, userId: "bob")
        )
        XCTAssertTrue(emitted)
        XCTAssertEqual(capturedPayload?.userId, "bob")
        XCTAssertEqual(capturedPayload?.conversationId, "g_100")
        XCTAssertEqual(capturedPayload?.conversationType, .group)
    }

    // MARK: - 2. Theme Token 新增字段、正圆头像裁剪与去硬编码

    func testThemeTokensAndAvatarCornerRadiusCircleClipping() {
        // 默认主题保持一期视觉不变
        let defaultTheme = EMKitTheme.default
        XCTAssertEqual(defaultTheme.avatarCornerRadius, 10)
        XCTAssertEqual(defaultTheme.composerCornerRadius, 18)
        XCTAssertFalse(defaultTheme.showSingleChatSenderName)
        XCTAssertFalse(defaultTheme.showOutgoingSenderName)
        XCTAssertFalse(defaultTheme.bubbleUniformCorners)
        XCTAssertFalse(defaultTheme.unreadBadgeOnAvatar)

        // 小圆角直接生效
        let avatar = EMAvatarView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        avatar.configure(name: "Alice", cornerRadius: 10)
        XCTAssertEqual(avatar.layer.cornerRadius, 10, accuracy: 0.01)

        // 传入 >= 18 或 999 自动按 min(w, h) / 2 裁成正圆
        avatar.configure(name: "Alice", cornerRadius: 999)
        XCTAssertEqual(avatar.layer.cornerRadius, 22, accuracy: 0.01)

        avatar.configure(name: "Bob", cornerRadius: 18)
        XCTAssertEqual(avatar.layer.cornerRadius, 22, accuracy: 0.01)

        // 文件气泡按收发方向读取主题配色而非硬编码白底
        let customTheme = EMKitTheme(
            outgoingBubbleColor: .systemBlue,
            incomingBubbleColor: .systemGray6,
            outgoingTextColor: .white,
            incomingTextColor: .black
        )
        let fileBubble = EMFileBubbleView(frame: .zero)
        let att = Attachment(fileName: "spec.md", sizeBytes: 2048)
        fileBubble.configure(attachment: att, isOutgoing: true, theme: customTheme, uploadProgress: nil, downloadProgress: nil)
        XCTAssertEqual(fileBubble.backgroundColor, .systemBlue)

        fileBubble.configure(attachment: att, isOutgoing: false, theme: customTheme, uploadProgress: nil, downloadProgress: nil)
        XCTAssertEqual(fileBubble.backgroundColor, .systemGray6)
    }

    // MARK: - 3. messageMenuStyle = .popover、EMMessagePopoverMenuView 与第 4 档 messageMenuPresenter

    func testMessageMenuPopoverStyleAndCustomPresenter() {
        var customPresented = false
        let config = KitConfig(
            tokenProvider: { _ in ("t", "k") },
            messageMenuStyle: .popover,
            messageMenuPresenter: { _, actions, _ in
                customPresented = !actions.isEmpty
            }
        )
        Kit.shared.setup(config: config)
        XCTAssertEqual(Kit.shared.messageMenuStyle, .popover)
        XCTAssertNotNil(Kit.shared.messageMenuPresenter)

        let msg = Message.makeText(
            messageId: "m_pop_1",
            conversationId: "alice",
            conversationType: .single,
            from: "me",
            to: "alice",
            text: "测试 Popover"
        )
        let ctx = MessageActionContext(conversationId: "alice", conversationType: .single, message: msg, kit: .shared)
        let actions: [KitAction] = [
            KitAction(id: "a1", label: "复制", icon: "doc.on.doc"),
            KitAction(id: "a2", label: "引用", icon: "arrowshape.turn.up.left"),
            KitAction(id: "a3", label: "禁用项", icon: "nosign", style: .disabled),
            KitAction(id: "a4", label: "隐藏项", icon: "eye.slash", visible: false),
            KitAction(id: "a5", label: "删除", icon: "trash", style: .destructive),
        ]

        // 验证自定义 presenter 可被直接调用
        Kit.shared.messageMenuPresenter?(ctx, actions, nil)
        XCTAssertTrue(customPresented)

        // 验证内置 EMMessagePopoverMenuView 自动过滤 disabled 与 hidden 项并渲染快捷 Reaction 条
        let hostContainer = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let anchor = UIView(frame: CGRect(x: 180, y: 400, width: 160, height: 44))
        hostContainer.addSubview(anchor)

        let popover = EMMessagePopoverMenuView.present(
            in: hostContainer,
            anchorView: anchor,
            context: ctx,
            actions: actions,
            theme: Kit.shared.theme
        )
        XCTAssertEqual(popover.visibleActions.map(\.id), ["a1", "a2", "a5"])
        XCTAssertEqual(popover.quickReactions, ["👍", "❤️", "😄", "🤨", "😭"])
        XCTAssertNotNil(findSubview(in: popover, identifier: "emkit_popover_actions_grid"))
        XCTAssertNotNil(findSubview(in: popover, identifier: "emkit_popover_reaction_bar"))
        popover.dismiss(animated: false)
    }

    // MARK: - 4. EMMessageRenderContext 与 registerMessageRendererWithContext

    func testMessageRenderContextAndBackwardCompatibility() throws {
        let msg = Message.makeText(
            messageId: "m_ctx_1",
            conversationId: "alice",
            conversationType: .single,
            from: "me",
            to: "alice",
            text: "原文内容",
            direction: .send
        )

        // 1) 原有 registerMessageRenderer 保持 100% 兼容
        try Kit.shared.registerMessageRenderer(for: MessageTypeIds.text) { m in
            let lbl = UILabel()
            lbl.text = "legacy:\(m.text ?? "")"
            return lbl
        }
        let legacyCtx = EMMessageRenderContext(message: msg, isOutgoing: true, kit: .shared)
        let legacyView = Kit.shared.renderCustomMessageBubble(with: legacyCtx) as? UILabel
        XCTAssertEqual(legacyView?.text, "legacy:原文内容")

        // 2) 注册 registerMessageRendererWithContext 后优先执行并接收全部上下文字段
        try Kit.shared.registerMessageRendererWithContext(for: MessageTypeIds.text) { ctx in
            let lbl = UILabel()
            lbl.text = "ctx:\(ctx.isOutgoing):up=\(ctx.uploadProgress ?? -1):ack=\(ctx.readAckCount):hasDef=\(ctx.defaultView != nil)"
            return lbl
        }
        let defView = UILabel()
        let fullCtx = EMMessageRenderContext(
            message: msg,
            isOutgoing: true,
            uploadProgress: 68,
            downloadProgress: nil,
            isPlayingVoice: false,
            readAckCount: 5,
            defaultView: defView,
            kit: .shared
        )
        let ctxView = Kit.shared.renderCustomMessageBubble(with: fullCtx) as? UILabel
        XCTAssertEqual(ctxView?.text, "ctx:true:up=68:ack=5:hasDef=true")
    }

    // MARK: - 5. BuiltinQuotePlugin(.bottom) 布局配置

    func testQuotePluginBottomPlacement() throws {
        let quotePlugin = BuiltinQuotePlugin(placement: .bottom)
        try Kit.shared.installPlugins([quotePlugin])

        var msg = Message.makeText(
            messageId: "m_q_1",
            conversationId: "c1",
            conversationType: .single,
            from: "alice",
            to: "bob",
            text: "同意"
        )
        msg.quote = QuoteRef(msgId: "m_0", msgSender: "bob", msgType: .text, msgPreview: "周三发版")

        let ctx = SlotRenderContext(conversationId: "c1", conversationType: .single, message: msg, kit: .shared)
        XCTAssertTrue(Kit.shared.renderSlotViews(for: SlotIds.messageBubbleTop, context: ctx).isEmpty)
        XCTAssertEqual(Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: ctx).count, 1)
    }

    // MARK: - 6. EMKitTranslatePlugin(.insideBubble) 气泡内包装译文与分割线

    func testTranslatePluginInsideBubbleStyle() throws {
        let translatePlugin = EMKitTranslatePlugin(
            targetLanguage: "en",
            style: .insideBubble,
            translateProvider: { _, _ in "Hello World" }
        )
        try Kit.shared.installPlugins([translatePlugin])

        let msg = Message.makeText(
            messageId: "m_tr_inside_1",
            conversationId: "c1",
            conversationType: .single,
            from: "me",
            to: "alice",
            text: "你好世界",
            direction: .send
        )

        // 尚未翻译时返回 nil，回退默认文本气泡
        let ctxBefore = EMMessageRenderContext(message: msg, isOutgoing: true, defaultView: UILabel(), kit: .shared)
        XCTAssertNil(Kit.shared.renderCustomMessageBubble(with: ctxBefore))

        // 写入译文后返回同一气泡内包装视图，包含原文、分割线、译文与 Translated 标注
        SdkBridge.shared.applyMessageTranslation(
            TranslationResult(messageId: msg.messageId, languageCode: "en", translatedText: "Hello World")
        )
        let defaultLbl = UILabel()
        defaultLbl.text = "你好世界"
        let ctxAfter = EMMessageRenderContext(message: msg, isOutgoing: true, defaultView: defaultLbl, kit: .shared)
        let wrapped = Kit.shared.renderCustomMessageBubble(with: ctxAfter)
        XCTAssertNotNil(wrapped)
        XCTAssertEqual(wrapped?.accessibilityIdentifier, "emkit_translate_inside_bubble")
        XCTAssertNotNil(findSubview(in: wrapped!, identifier: "emkit_translate_inside_divider"))

        let translatedLbl = findSubview(in: wrapped!, identifier: "emkit_translate_inside_text") as? UILabel
        XCTAssertEqual(translatedLbl?.text, "Hello World")

        let tagLbl = findSubview(in: wrapped!, identifier: "emkit_translate_inside_tag") as? UILabel
        XCTAssertTrue(tagLbl?.text?.contains("Translated") == true)

        // insideBubble 模式下不再重复挂载 messageBubbleBottom
        let slotCtx = SlotRenderContext(conversationId: "c1", conversationType: .single, message: msg, kit: .shared)
        XCTAssertTrue(Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: slotCtx).isEmpty)
    }

    // MARK: - 辅助方法

    private func findSubview(in root: UIView, identifier: String) -> UIView? {
        if root.accessibilityIdentifier == identifier { return root }
        for sub in root.subviews {
            if let found = findSubview(in: sub, identifier: identifier) {
                return found
            }
        }
        return nil
    }
}
