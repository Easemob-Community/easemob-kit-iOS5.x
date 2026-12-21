import XCTest
import UIKit
@testable import EMKit
import EMKitReaction
import EMKitThread
import EMKitTranslate

/// 二期核心层、5 个内置插件与 3 个独立 SPM 外部插件单元测试
@MainActor
final class Phase2Tests: XCTestCase {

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

    // MARK: - 1. 模型、版本号与 QuoteCodec 编解码

    func testVersionAndCombinePreviewAndQuoteCodec() {
        XCTAssertEqual(EMKitVersion.current, "0.3.2")

        // 合并转发消息构造与摘要
        let combine = CombineBody(
            title: "项目讨论记录",
            summary: "Alice: 你好\nBob: 收到",
            compatibleText: "[聊天记录]"
        )
        let combineMsg = Message.makeCombine(
            messageId: "m_combine_1",
            conversationId: "conv_1",
            conversationType: .single,
            from: "alice",
            to: "bob",
            combine: combine
        )
        XCTAssertEqual(combineMsg.type, .combine)
        XCTAssertEqual(combineMsg.previewText, "[聊天记录]")

        // QuoteRef JSON 双向编解码
        let quote = QuoteRef(msgId: "m_100", msgSender: "alice", msgType: .text, msgPreview: "明天 10 点开会")
        let encoded = QuoteCodec.encode(quote)
        XCTAssertNotNil(encoded)
        let decoded = QuoteCodec.decode(fromJsonString: encoded ?? "")
        XCTAssertEqual(decoded, quote)

        // 兼容仅包含 msgID（大写 ID）的跨端 JSON
        let legacyJson = #"{"msgID":"m_legacy","msgSender":"bob","msgType":"image","msgPreview":"[图片]"}"#
        let legacyDecoded = QuoteCodec.decode(fromJsonString: legacyJson)
        XCTAssertEqual(legacyDecoded?.msgId, "m_legacy")
        XCTAssertEqual(legacyDecoded?.msgType, .image)
    }

    // MARK: - 2. 多渲染器插槽有序叠加与 replaces 清理

    func testSlotMultipleRenderersOrderedAndReplacesCleanup() throws {
        // 同一插槽注册 3 个不同优先级的渲染器，验证按 priority 升序叠加且互不覆盖
        Kit.shared.registerSlotRenderer(for: SlotIds.messageBubbleBottom, ownerId: "p3", priority: 30) { _ in
            let v = UILabel(); v.text = "third"; return v
        }
        Kit.shared.registerSlotRenderer(for: SlotIds.messageBubbleBottom, ownerId: "p1", priority: 10) { _ in
            let v = UILabel(); v.text = "first"; return v
        }
        Kit.shared.registerSlotRenderer(for: SlotIds.messageBubbleBottom, ownerId: "p2", priority: 20) { _ in
            let v = UILabel(); v.text = "second"; return v
        }

        let ctx = SlotRenderContext(conversationId: "c1", conversationType: .single, kit: .shared)
        let views = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: ctx)
        XCTAssertEqual(views.count, 3)
        XCTAssertEqual((views[0] as? UILabel)?.text, "first")
        XCTAssertEqual((views[1] as? UILabel)?.text, "second")
        XCTAssertEqual((views[2] as? UILabel)?.text, "third")

        // 使用 replaces 替换内置插件 builtin.quote 后，旧插槽应被清理
        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        Kit.shared.reset()
        Kit.shared.setup(config: config)
        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.composerTop), 1)

        final class CustomQuotePlugin: EmPlugin {
            let id = "custom.quote"
            let version = "1.0.0"
            let replaces = [BuiltinPluginIds.quote]
            func install(api: EmPluginAPI) throws {
                api.registerSlotRenderer(for: SlotIds.composerTop, priority: 5) { _ in
                    let lbl = UILabel(); lbl.text = "custom_quote_bar"; return lbl
                }
            }
        }

        try Kit.shared.installPlugins([CustomQuotePlugin()])
        XCTAssertEqual(Kit.shared.slotRendererCount(for: SlotIds.composerTop), 1)
        let replacedViews = Kit.shared.renderSlotViews(for: SlotIds.composerTop, context: ctx)
        XCTAssertEqual((replacedViews.first as? UILabel)?.text, "custom_quote_bar")
    }

    // MARK: - 3. 二期全部 19 个 Op 与 5 个内置插件注册检查

    func testAllPhase2OpsAndBuiltinPluginsRegistered() throws {
        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        try Kit.shared.setupStrict(config: config)

        let phase2Ops = [
            Ops.messageEdit.name,
            Ops.messagePin.name,
            Ops.messageUnpin.name,
            Ops.messageLoadPinned.name,
            Ops.messageForward.name,
            Ops.messageForwardCombine.name,
            Ops.messageDownloadCombine.name,
            Ops.messageReport.name,
            Ops.messageReactionAdd.name,
            Ops.messageReactionRemove.name,
            Ops.messageReactionList.name,
            Ops.messageReactionDetail.name,
            Ops.messageTranslate.name,
            Ops.threadCreate.name,
            Ops.threadLoadList.name,
            Ops.threadFetchDetail.name,
            Ops.threadUpdateName.name,
            Ops.threadLeave.name,
            Ops.threadDestroy.name,
        ]
        for name in phase2Ops {
            XCTAssertTrue(Kit.shared.hasRegisteredOp(name), "缺少二期 Op 注册: \(name)")
        }

        let installedIds = Set(Kit.shared.installedPlugins.map(\.id))
        XCTAssertTrue(installedIds.contains(BuiltinPluginIds.quote))
        XCTAssertTrue(installedIds.contains(BuiltinPluginIds.edit))
        XCTAssertTrue(installedIds.contains(BuiltinPluginIds.pin))
        XCTAssertTrue(installedIds.contains(BuiltinPluginIds.forward))
        XCTAssertTrue(installedIds.contains(BuiltinPluginIds.report))
    }

    // MARK: - 4. 数据层幂等状态变更与二期事件总线派发

    func testDataLayerPhase2StateMutationsAndEvents() {
        let convId = "group_100"
        let msg = Message.makeText(
            messageId: "m_1",
            conversationId: convId,
            conversationType: .group,
            from: "alice",
            to: convId,
            text: "原始消息",
            status: .sent,
            direction: .send
        )
        SdkBridge.shared.insertSendingMessage(msg)

        // 4.1 编辑消息
        var editedPayload: MessageEditedPayload?
        Kit.shared.onEvent(EventNames.messageEdited) { (p: MessageEditedPayload) in
            editedPayload = p
        }
        SdkBridge.shared.applyMessageEdited(conversationId: convId, messageId: "m_1", text: "已修改文案", editedAt: 1700000001)
        XCTAssertEqual(editedPayload?.text, "已修改文案")
        XCTAssertEqual(SdkBridge.shared.findMessage(messageId: "m_1")?.isEdited, true)
        XCTAssertEqual(SdkBridge.shared.findMessage(messageId: "m_1")?.text, "已修改文案")

        // 4.2 置顶与取消置顶
        var pinnedEvents: [MessagePinnedChangedPayload] = []
        Kit.shared.onEvent(EventNames.messagePinnedChanged) { (p: MessagePinnedChangedPayload) in
            pinnedEvents.append(p)
        }
        SdkBridge.shared.applyMessagePinnedChanged(conversationId: convId, messageId: "m_1", pinned: true, operatorId: "alice", timestamp: 1700000002)
        XCTAssertEqual(SdkBridge.shared.pinnedMessages[convId]?.count, 1)
        XCTAssertEqual(SdkBridge.shared.findMessage(messageId: "m_1")?.isPinned, true)
        SdkBridge.shared.applyMessagePinnedChanged(conversationId: convId, messageId: "m_1", pinned: false, operatorId: "alice", timestamp: 1700000003)
        XCTAssertEqual(SdkBridge.shared.pinnedMessages[convId]?.count, 0)
        XCTAssertEqual(pinnedEvents.count, 2)

        // 4.3 Reaction 添加与取消
        var reactionEvents: [MessageReactionChangedPayload] = []
        Kit.shared.onEvent(EventNames.messageReactionChanged) { (p: MessageReactionChangedPayload) in
            reactionEvents.append(p)
        }
        SdkBridge.shared.applyLocalReactionMutation(messageId: "m_1", reaction: "👍", isAdd: true)
        XCTAssertEqual(SdkBridge.shared.messageReactions["m_1"]?.first?.count, 1)
        XCTAssertEqual(SdkBridge.shared.messageReactions["m_1"]?.first?.isAddedBySelf, true)
        SdkBridge.shared.applyLocalReactionMutation(messageId: "m_1", reaction: "👍", isAdd: false)
        XCTAssertEqual(SdkBridge.shared.messageReactions["m_1"]?.isEmpty, true)
        XCTAssertEqual(reactionEvents.count, 2)

        // 4.4 群话题创建与解散
        var threadEvents: [ThreadChangedPayload] = []
        Kit.shared.onEvent(EventNames.threadChanged) { (p: ThreadChangedPayload) in
            threadEvents.append(p)
        }
        let thread = ChatThreadInfo(
            threadId: "t_1",
            threadName: "发布讨论",
            parentId: convId,
            messageId: "m_1",
            messageCount: 3,
            memberCount: 2,
            createdAt: 1700000004
        )
        SdkBridge.shared.upsertThread(thread, eventType: "create")
        XCTAssertEqual(SdkBridge.shared.threadsByGroup[convId]?.count, 1)
        XCTAssertEqual(SdkBridge.shared.findMessage(messageId: "m_1")?.threadInfo?.threadName, "发布讨论")
        SdkBridge.shared.removeThread(threadId: "t_1", eventType: "destroy")
        XCTAssertEqual(SdkBridge.shared.threadsByGroup[convId]?.isEmpty, true)
        XCTAssertEqual(threadEvents.map(\.eventType), ["create", "destroy"])

        // 4.5 译文缓存写入与收起
        let trans = TranslationResult(messageId: "m_1", languageCode: "en", translatedText: "Edited text")
        SdkBridge.shared.applyMessageTranslation(trans)
        XCTAssertEqual(SdkBridge.shared.findMessage(messageId: "m_1")?.translation?.translatedText, "Edited text")
        SdkBridge.shared.clearMessageTranslation(messageId: "m_1")
        XCTAssertNil(SdkBridge.shared.findMessage(messageId: "m_1")?.translation)
    }

    // MARK: - 5. 内置插件（引用、合并转发、置顶、编辑、举报）与 3 个独立外部插件联合验证

    func testBuiltinAndExternalPluginsSlotCompositionAndActions() async throws {
        let reactionPlugin = EMKitReactionPlugin()
        let threadPlugin = EMKitThreadPlugin()
        let translatePlugin = EMKitTranslatePlugin(targetLanguage: "zh-Hans") { msg, lang in
            return "[Mock-\(lang)] \(msg.text ?? "")"
        }

        let config = KitConfig(
            tokenProvider: { _ in ("t", "k") },
            plugins: [reactionPlugin, threadPlugin, translatePlugin]
        )
        try Kit.shared.setupStrict(config: config)

        let convId = "group_200"
        let msg = Message.makeText(
            messageId: "m_200",
            conversationId: convId,
            conversationType: .group,
            from: "alice",
            to: convId,
            text: "Hello Phase 2",
            status: .sent,
            direction: .send
        )
        SdkBridge.shared.insertSendingMessage(msg)

        // 1. 验证消息长按菜单包含全部内置 + 外部插件注入动作
        let actionCtx = MessageActionContext(
            conversationId: convId,
            conversationType: .group,
            message: msg,
            kit: .shared
        )
        let resolved = Kit.shared.resolveMessageActions(context: actionCtx, defaults: [])
        let actionIds = Set(resolved.map(\.id))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.reply))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.edit))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.pin))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.forward))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.multiSelect))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.report))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.reaction))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.thread))
        XCTAssertTrue(actionIds.contains(MessageLongPressActions.translate))

        // 2. 验证 BuiltinQuotePlugin beforeSend 自动写入 ext["msgQuote"]
        if let quotePlugin = Kit.shared.installedPlugins.first(where: { $0.id == BuiltinPluginIds.quote }) as? BuiltinQuotePlugin {
            quotePlugin.setPendingQuote(
                QuoteRef(msgId: "m_origin", msgSender: "bob", msgType: .text, msgPreview: "原消息"),
                for: convId
            )
            let processed = try await Kit.shared.applyBeforeSendMiddlewares(msg)
            XCTAssertEqual(processed?.quote?.msgId, "m_origin")
            XCTAssertNotNil(processed?.ext[QuoteCodec.extKey])
            XCTAssertNil(quotePlugin.pendingQuotes[convId])
        } else {
            XCTFail("未安装 BuiltinQuotePlugin")
        }

        // 3. 验证 3 个独立外部插件在 SlotIds.messageBubbleBottom 有序叠加（互不覆盖）
        SdkBridge.shared.applyLocalReactionMutation(messageId: "m_200", reaction: "❤️", isAdd: true)
        SdkBridge.shared.upsertThread(
            ChatThreadInfo(
                threadId: "t_200",
                threadName: "二期联调",
                parentId: convId,
                messageId: "m_200",
                messageCount: 1,
                memberCount: 2,
                createdAt: 1700000010
            ),
            eventType: "create"
        )
        SdkBridge.shared.applyMessageTranslation(
            TranslationResult(messageId: "m_200", languageCode: "zh-Hans", translatedText: "[Mock-zh-Hans] Hello Phase 2")
        )

        let updatedMsg = SdkBridge.shared.findMessage(messageId: "m_200")!
        let slotCtx = SlotRenderContext(
            conversationId: convId,
            conversationType: .group,
            message: updatedMsg,
            kit: .shared
        )
        let bottomViews = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: slotCtx)
        // Reaction 胶囊 (priority 20) + Thread 入口条 (priority 30) + Translate 译文卡片 (priority 40)
        XCTAssertEqual(bottomViews.count, 3)

        // 4. 验证合并转发消息卡片渲染器生效
        let combineMsg = Message.makeCombine(
            messageId: "m_c200",
            conversationId: convId,
            conversationType: .group,
            from: "alice",
            to: convId,
            combine: CombineBody(title: "群聊记录", summary: "alice: hi")
        )
        let bubble = Kit.shared.renderCustomMessageBubble(combineMsg)
        XCTAssertTrue(bubble is CombineCardBubbleView)

        // 5. 验证 EMKitThreadPlugin 已绑定 groupDetail.threadsTap 意图
        XCTAssertTrue(Kit.shared.intents.isBound(Intents.groupDetailThreadsTap))
    }

    // MARK: - 6. 消息举报默认提示与宿主 override 接管验证

    func testMessageReportDefaultFeedbackAndHostOverride() async throws {
        // 初始化 Kit 默认配置（包含默认 Ops.messageReport 注册）
        let config = KitConfig(tokenProvider: { _ in ("t", "k") })
        try Kit.shared.setupStrict(config: config)

        // 1) 未覆盖时，调用 Ops.messageReport 应派发提示宿主对接业务 AppServer 的 feedback 事件
        var feedbackList: [FeedbackPayload] = []
        Kit.shared.onEvent(EventNames.feedback) { (payload: FeedbackPayload) in
            feedbackList.append(payload)
        }
        let ctx = Kit.shared.makeInternalCtx(flowName: FlowNames.messageReportFlow)
        try await Kit.shared.run(
            Ops.messageReport,
            MessageReportInput(messageId: "m_report_1", tag: "垃圾广告", reason: "测试默认提示"),
            ctx: ctx
        )
        XCTAssertEqual(feedbackList.count, 1)
        XCTAssertEqual(feedbackList.first?.kind, "info")
        XCTAssertEqual(feedbackList.first?.messageKey, "message.report.requiresAppServerOverride")

        // 2) 宿主使用 override(Ops.messageReport) 接管后，不再触发默认提示而是走宿主业务实现
        var capturedInput: MessageReportInput?
        Kit.shared.override(Ops.messageReport) { input, _ in
            capturedInput = input
        }
        let reportInput = MessageReportInput(messageId: "m_report_2", tag: "欺诈诈骗", reason: "宿主接管上报")
        try await Kit.shared.run(Ops.messageReport, reportInput, ctx: ctx)
        XCTAssertEqual(capturedInput, reportInput)
        XCTAssertEqual(feedbackList.count, 1)
    }
}
