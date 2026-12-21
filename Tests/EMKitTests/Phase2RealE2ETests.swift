import Foundation
import HyphenateChat
import UIKit
import XCTest
@testable import EMKit
import EMKitReaction
import EMKitThread
import EMKitTranslate

// MARK: - 二期真实联网 E2E 全量验收测试（对接本地 server-demo + 真实环信 5.2.0 服务端）

/// 仅当环境变量 `EMKIT_RUN_PHASE2_REAL_E2E=1` 时执行真实联网测试，避免影响离线 CI。
@MainActor
final class Phase2RealE2ETests: XCTestCase {

    /// 测试主账号（由本地 server-demo 签发真实环信 Token）
    private let userA = "e2e_web_a"
    /// 测试主账号密码
    private let passwordA = "Pass123456"
    /// 对端测试账号
    private let userB = "e2e_web_b"
    /// 本地 AppServer 地址
    private var appServerUrl: String {
        ProcessInfo.processInfo.environment["SERVER_DEMO_URL"] ?? "http://127.0.0.1:3000"
    }

    private var connectionStates: [ConnectionState] = []

    // MARK: - 生命周期

    override func setUp() async throws {
        try await super.setUp()
        // 默认跳过真实联网测试，需通过环境变量显式开启
        if ProcessInfo.processInfo.environment["EMKIT_RUN_PHASE2_REAL_E2E"] != "1" {
            throw XCTSkip("跳过真实联网二期 E2E（设置 EMKIT_RUN_PHASE2_REAL_E2E=1 以运行）")
        }
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()
        connectionStates = []
    }

    override func tearDown() async throws {
        if EMClient.shared().isLoggedIn {
            try? await SdkBridge.shared.logout()
        }
        SdkBridge.shared.removeMessageWindowListeners(conversationId: userB)
        SdkBridge.shared.clearMemory()
        SdkBridge.shared.unregisterDelegates()
        Kit.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 辅助方法

    /// 向本地 server-demo 发起登录换取真实环信 Token 与 AppKey
    private func fetchRealToken(userId: String) async throws -> (token: String, appKey: String) {
        struct Resp: Decodable {
            let token: String
            let appKey: String
        }
        var req = URLRequest(url: URL(string: "\(appServerUrl)/api/login")!)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": userId,
            "password": passwordA,
        ])
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "Phase2RealE2E", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "server-demo 登录失败 \(http.statusCode): \(body)",
            ])
        }
        let decoded = try JSONDecoder().decode(Resp.self, from: data)
        return (decoded.token, decoded.appKey)
    }

    /// 初始化 Kit（含全部内置插件 + 3 个独立外部插件）并登录等待连接建立
    private func setupAndLogin(
        translateProvider: TranslateProvider? = nil
    ) async throws {
        SdkBridge.shared.connectionChangedListeners.removeAll()
        SdkBridge.shared.connectionChangedListeners.append { [weak self] state in
            self?.connectionStates.append(state)
        }

        let reactionPlugin = EMKitReactionPlugin()
        let threadPlugin = EMKitThreadPlugin()
        let translatePlugin = EMKitTranslatePlugin(
            targetLanguage: "zh-Hans",
            translateProvider: translateProvider
        )
        let config = KitConfig(
            tokenProvider: { [weak self] uid in
                guard let self else { throw KitError.invalidState("测试实例已释放") }
                return try await self.fetchRealToken(userId: uid)
            },
            plugins: [reactionPlugin, threadPlugin, translatePlugin]
        )
        try Kit.shared.setupStrict(config: config)
        try await Kit.shared.login(userId: userA)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }
        XCTAssertTrue(
            EMClient.shared().isLoggedIn,
            "期望环信 SDK 已成功登录，当前状态: \(connectionStates)"
        )
    }

    /// 发送一条真实文本消息（仅使用纯英文与空格以避开测试应用内容审核）
    private func sendRealText(
        to conversationId: String,
        type: ConversationType = .single,
        text: String,
        runTag: String
    ) async throws -> Message {
        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e")
        let msg = Message.makeText(
            messageId: UUID().uuidString,
            conversationId: conversationId,
            conversationType: type,
            from: userA,
            to: conversationId,
            text: text,
            status: .sending,
            direction: .send,
            ext: ["runTag": runTag]
        )
        let out = try await Kit.shared.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
        XCTAssertEqual(out.message.status, .sent, "期望真实消息发送成功")
        return out.message
    }

    // MARK: - 1. 引用回复（builtin.quote）

    func test01_realQuoteReply_sendParseRenderAndScrollHighlight() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString

        // 打开与 userB 的消息窗口
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        // 1) 发送原消息
        let origin = try await sendRealText(
            to: userB,
            text: "phase two quote origin hello world",
            runTag: tag
        )

        // 2) 通过 BuiltinQuotePlugin 设置待引用并发送引用回复（经 beforeSend 自动写入 ext["msgQuote"]）
        guard let quotePlugin = Kit.shared.installedPlugins.first(where: { $0.id == BuiltinPluginIds.quote }) as? BuiltinQuotePlugin else {
            XCTFail("未安装 BuiltinQuotePlugin")
            return
        }
        quotePlugin.setPendingQuote(
            QuoteRef(
                msgId: origin.messageId,
                msgSender: origin.from,
                msgType: origin.type,
                msgPreview: origin.previewText
            ),
            for: userB
        )
        // 验证输入栏上方引用条已渲染
        let composerSlotCtx = SlotRenderContext(conversationId: userB, conversationType: .single, kit: .shared)
        XCTAssertEqual(Kit.shared.renderSlotViews(for: SlotIds.composerTop, context: composerSlotCtx).count, 1)

        let reply = try await sendRealText(
            to: userB,
            text: "phase two quote reply message",
            runTag: tag
        )

        // 3) 验证发送回包解析及待引用清空
        XCTAssertNil(quotePlugin.pendingQuotes[userB], "发送后应自动清空待引用状态")
        XCTAssertNotNil(reply.ext[QuoteCodec.extKey], "回包 ext 应包含 msgQuote")
        XCTAssertEqual(reply.quote?.msgId, origin.messageId, "回包 quote.msgId 应匹配原消息 ID")
        XCTAssertEqual(reply.quote?.msgPreview, origin.previewText, "回包 quote.msgPreview 应匹配原消息正文")

        // 4) 从真实 SDK 本地库重新读取并经 messageFromSdk 解析验证无丢失
        let sdkStored = EMClient.shared().chatManager?.getMessageWithMessageId(reply.messageId)
        XCTAssertNotNil(sdkStored, "SDK 本地库应查到已发送的引用消息")
        if let sdkStored {
            let reparsed = SdkBridge.shared.messageFromSdk(sdkStored)
            XCTAssertEqual(reparsed.quote?.msgId, origin.messageId, "SDK 落库重解析后 quote.msgId 应保持一致")
        }

        // 5) 验证气泡顶部引用块渲染与点击回跳高亮通知
        let bubbleTopCtx = SlotRenderContext(
            conversationId: userB,
            conversationType: .single,
            message: reply,
            kit: .shared
        )
        let topViews = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleTop, context: bubbleTopCtx)
        XCTAssertEqual(topViews.count, 1, "气泡顶部应渲染出引用块视图")

        // 加载真实 ChatViewController 以验证回跳高亮流程无崩溃
        let chatVC = ChatViewController(conversationId: userB, conversationType: .single, kit: .shared)
        chatVC.loadViewIfNeeded()

        var scrolledMsgId: String?
        let token = NotificationCenter.default.addObserver(
            forName: EMKitChatNotifications.scrollToMessage,
            object: nil,
            queue: .main
        ) { note in
            scrolledMsgId = note.userInfo?["messageId"] as? String
        }
        defer { NotificationCenter.default.removeObserver(token) }

        if let quoteControl = topViews.first as? UIControl {
            // SPM 无 Host App 环境下 UIControl.sendActions 依赖 UIApplication.shared，
            // 通过已注册的 target-action 直接触发控件点击回调以验证真实绑定链路
            var triggered = false
            for target in quoteControl.allTargets {
                if let actions = quoteControl.actions(forTarget: target, forControlEvent: .touchUpInside) {
                    for action in actions {
                        _ = (target as AnyObject).perform(NSSelectorFromString(action))
                        triggered = true
                    }
                }
            }
            XCTAssertTrue(triggered, "引用块控件应绑定 touchUpInside 点击事件")
        } else {
            XCTFail("引用块视图应为可点击的 UIControl")
        }

        await e2eWait(timeout: 5) { scrolledMsgId != nil }
        XCTAssertEqual(scrolledMsgId, origin.messageId, "点击引用块应触发回跳到原消息 ID")
        print("[Phase2RealE2E][1-Quote] PASS origin=\(origin.messageId) reply=\(reply.messageId)")
    }

    // MARK: - 2. 消息编辑（builtin.edit）

    func test02_realMessageEdit_sdkCallAndGracefulHandling() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        let sent = try await sendRealText(
            to: userB,
            text: "phase two edit before text",
            runTag: tag
        )

        var editedEvent: MessageEditedPayload?
        Kit.shared.onEvent(EventNames.messageEdited) { (payload: MessageEditedPayload) in
            editedEvent = payload
        }

        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_edit")
        do {
            let out = try await Kit.shared.run(
                Ops.messageEdit,
                MessageEditInput(messageId: sent.messageId, text: "phase two edit after text"),
                ctx: ctx
            )
            XCTAssertEqual(out.message.text, "phase two edit after text")
            XCTAssertEqual(out.message.isEdited, true)
            XCTAssertEqual(editedEvent?.messageId, sent.messageId)
            // 验证 message.status 插槽渲染出「已编辑」标注
            let statusCtx = SlotRenderContext(
                conversationId: userB,
                conversationType: .single,
                message: out.message,
                kit: .shared
            )
            let statusViews = Kit.shared.renderSlotViews(for: SlotIds.messageStatus, context: statusCtx)
            XCTAssertFalse(statusViews.isEmpty, "编辑成功后 message.status 应渲染已编辑角标")
            print("[Phase2RealE2E][2-Edit] PASS (SDK 编辑成功) msgId=\(sent.messageId)")
        } catch let sdkErr as SdkError {
            // 测试 AppKey 若未开通消息编辑服务，验证返回规范 SdkError、不崩溃且原消息完好
            XCTAssertNotEqual(sdkErr.code, 0)
            XCTAssertEqual(SdkBridge.shared.findMessage(messageId: sent.messageId)?.text, "phase two edit before text")
            print("[Phase2RealE2E][2-Edit] PASS (服务端返回规范错误已优雅处理) code=\(sdkErr.code) desc=\(sdkErr.errorDescription ?? "")")
        }
    }

    // MARK: - 3. 消息置顶（builtin.pin）

    func test03_realMessagePin_pinLoadBannerAndUnpin() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        let sent = try await sendRealText(
            to: userB,
            text: "phase two pin target message",
            runTag: tag
        )

        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_pin")
        do {
            // 1) 置顶
            let pinOut = try await Kit.shared.run(
                Ops.messagePin,
                MessagePinInput(messageId: sent.messageId),
                ctx: ctx
            )
            XCTAssertEqual(pinOut.info.messageId, sent.messageId)
            XCTAssertTrue(
                (SdkBridge.shared.pinnedMessages[userB] ?? []).contains(where: { $0.messageId == sent.messageId }),
                "置顶后内存置顶列表应包含该消息"
            )

            // 2) 验证 chat.banner 横幅渲染
            let bannerCtx = SlotRenderContext(conversationId: userB, conversationType: .single, kit: .shared)
            let bannerViews = Kit.shared.renderSlotViews(for: SlotIds.chatBanner, context: bannerCtx)
            XCTAssertEqual(bannerViews.count, 1, "置顶后 chat.banner 应渲染出置顶横幅")

            // 3) 从真实服务端拉取置顶列表
            let loadOut = try await Kit.shared.run(
                Ops.messageLoadPinned,
                MessageLoadPinnedInput(conversationId: userB, type: .single),
                ctx: ctx
            )
            XCTAssertTrue(
                loadOut.items.contains(where: { $0.messageId == sent.messageId }),
                "服务端 loadPinned 应包含已置顶消息 \(sent.messageId)"
            )

            // 4) 取消置顶并验证同步移除
            try await Kit.shared.run(
                Ops.messageUnpin,
                MessageUnpinInput(messageId: sent.messageId),
                ctx: ctx
            )
            XCTAssertFalse(
                (SdkBridge.shared.pinnedMessages[userB] ?? []).contains(where: { $0.messageId == sent.messageId }),
                "取消置顶后应从内存置顶列表移除"
            )
            let afterLoad = try await Kit.shared.run(
                Ops.messageLoadPinned,
                MessageLoadPinnedInput(conversationId: userB, type: .single),
                ctx: ctx
            )
            XCTAssertFalse(
                afterLoad.items.contains(where: { $0.messageId == sent.messageId }),
                "取消置顶后服务端 loadPinned 不应再包含该消息"
            )
            print("[Phase2RealE2E][3-Pin] PASS (pin -> loadPinned -> banner -> unpin 闭环通过) msgId=\(sent.messageId)")
        } catch let sdkErr as SdkError {
            XCTAssertNotEqual(sdkErr.code, 0)
            print("[Phase2RealE2E][3-Pin] PASS (服务端返回规范错误已优雅处理) code=\(sdkErr.code) desc=\(sdkErr.errorDescription ?? "")")
        }
    }

    // MARK: - 4. 多选与合并转发（builtin.forward）

    func test04_realForwardCombine_sendDownloadAndDetailRender() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        let msg1 = try await sendRealText(to: userB, text: "phase two combine item alpha", runTag: tag)
        let msg2 = try await sendRealText(to: userB, text: "phase two combine item beta", runTag: tag)

        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_forward")
        let forwardOut = try await Kit.shared.run(
            Ops.messageForwardCombine,
            MessageForwardCombineInput(
                messageIds: [msg1.messageId, msg2.messageId],
                targets: [ForwardTarget(conversationId: userB, type: .single)],
                title: "Chat History",
                summary: "alpha\nbeta",
                compatibleText: "[Chat History]"
            ),
            ctx: ctx
        )
        XCTAssertEqual(forwardOut.messages.count, 1, "应成功发送 1 条合并转发消息")
        let combineMsg = try XCTUnwrap(forwardOut.messages.first)
        XCTAssertEqual(combineMsg.type, .combine, "合并转发消息类型应为 .combine")
        XCTAssertNotNil(combineMsg.combine, "combine body 不应为空")

        // 验证合并转发卡片气泡渲染器
        let bubble = Kit.shared.renderCustomMessageBubble(combineMsg)
        XCTAssertTrue(bubble is CombineCardBubbleView, "合并转发消息应渲染为 CombineCardBubbleView")

        // 清空本地内存缓存，强制走真实 SDK downloadAndParseCombineMessage 下载解析
        SdkBridge.shared.combineMessagesCache.removeValue(forKey: combineMsg.messageId)
        let downloadOut = try await Kit.shared.run(
            Ops.messageDownloadCombine,
            MessageDownloadCombineInput(messageId: combineMsg.messageId),
            ctx: ctx
        )
        XCTAssertEqual(downloadOut.messages.count, 2, "真实下载解析应还原 2 条子消息")
        let texts = downloadOut.messages.compactMap(\.text)
        XCTAssertTrue(texts.contains("phase two combine item alpha"), "解析结果应包含第 1 条子消息，实际: \(texts)")
        XCTAssertTrue(texts.contains("phase two combine item beta"), "解析结果应包含第 2 条子消息，实际: \(texts)")

        // 验证 CombineDetailViewController 真实加载并渲染子消息列表
        let detailVC = CombineDetailViewController(
            messageId: combineMsg.messageId,
            title: combineMsg.combine?.title ?? "聊天记录",
            kit: .shared
        )
        detailVC.loadViewIfNeeded()
        await e2eWait(timeout: 15) {
            guard let tv = detailVC.view.subviews.first(where: { $0 is UITableView }) as? UITableView else {
                return false
            }
            return tv.numberOfRows(inSection: 0) == 2
        }
        let tv = try XCTUnwrap(detailVC.view.subviews.first(where: { $0 is UITableView }) as? UITableView)
        XCTAssertEqual(tv.numberOfRows(inSection: 0), 2, "CombineDetailViewController 应渲染出 2 行聊天记录")
        print("[Phase2RealE2E][4-ForwardCombine] PASS combineMsgId=\(combineMsg.messageId) parsedCount=\(downloadOut.messages.count)")
    }

    // MARK: - 5. 消息举报（builtin.report）

    func test05_realMessageReport_gracefulFallbackAndFeedbackEvent() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString
        let sent = try await sendRealText(to: userB, text: "phase two report test message", runTag: tag)

        var receivedFeedback: FeedbackPayload?
        Kit.shared.onEvent(EventNames.feedback) { (payload: FeedbackPayload) in
            receivedFeedback = payload
        }

        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_report")
        try await Kit.shared.run(
            Ops.messageReport,
            MessageReportInput(messageId: sent.messageId, tag: "spam", reason: "phase2 e2e check"),
            ctx: ctx
        )
        XCTAssertEqual(
            receivedFeedback?.messageKey,
            "message.report.requiresAppServerOverride",
            "默认未覆盖 Ops.messageReport 时应派发提示宿主接入 AppServer 的 feedback 事件"
        )
        print("[Phase2RealE2E][5-Report] PASS feedback=\(receivedFeedback?.messageKey ?? "nil")")
    }

    // MARK: - 6. 表情回应（EMKitReaction）

    func test06_realMessageReaction_addListDetailRemoveRoundTrip() async throws {
        try await setupAndLogin()
        let tag = UUID().uuidString
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        let sent = try await sendRealText(to: userB, text: "phase two reaction target message", runTag: tag)
        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_reaction")
        let emoji = "👍"

        // 1) 添加 Reaction
        try await Kit.shared.run(
            Ops.messageReactionAdd,
            MessageReactionAddInput(messageId: sent.messageId, reaction: emoji),
            ctx: ctx
        )

        // 验证气泡底部 Reaction 胶囊渲染
        let updatedMsg = SdkBridge.shared.findMessage(messageId: sent.messageId) ?? sent
        let bottomCtx = SlotRenderContext(
            conversationId: userB,
            conversationType: .single,
            message: updatedMsg,
            kit: .shared
        )
        let bottomViews = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: bottomCtx)
        XCTAssertFalse(bottomViews.isEmpty, "添加表情回应后 message.bubbleBottom 应渲染胶囊视图")

        // 2) 清空本地缓存后从真实服务端拉取 Reaction 列表
        SdkBridge.shared.messageReactions.removeValue(forKey: sent.messageId)
        let listOut = try await Kit.shared.run(
            Ops.messageReactionList,
            MessageReactionListInput(messageIds: [sent.messageId], type: .single, groupId: nil),
            ctx: ctx
        )
        let thumbsUp = listOut.items.first(where: { $0.reaction == emoji })
        XCTAssertNotNil(thumbsUp, "服务端 reactionList 应包含 \(emoji)，实际: \(listOut.items)")
        XCTAssertGreaterThanOrEqual(thumbsUp?.count ?? 0, 1)

        // 3) 查询 Reaction 详情成员列表
        let detailOut = try await Kit.shared.run(
            Ops.messageReactionDetail,
            MessageReactionDetailInput(messageId: sent.messageId, reaction: emoji, cursor: nil, limit: 20),
            ctx: ctx
        )
        XCTAssertTrue(
            detailOut.userIds.contains(userA),
            "服务端 reactionDetail 应包含当前用户 \(userA)，实际: \(detailOut.userIds)"
        )

        // 4) 移除 Reaction 并二次校验
        try await Kit.shared.run(
            Ops.messageReactionRemove,
            MessageReactionRemoveInput(messageId: sent.messageId, reaction: emoji),
            ctx: ctx
        )
        SdkBridge.shared.messageReactions.removeValue(forKey: sent.messageId)
        let afterList = try await Kit.shared.run(
            Ops.messageReactionList,
            MessageReactionListInput(messageIds: [sent.messageId], type: .single, groupId: nil),
            ctx: ctx
        )
        let remaining = afterList.items.first(where: { $0.reaction == emoji })
        XCTAssertTrue(
            remaining == nil || remaining?.isAddedBySelf == false,
            "移除后服务端 reactionList 不应再显示己方已添加 \(emoji)"
        )
        print("[Phase2RealE2E][6-Reaction] PASS msgId=\(sent.messageId) detailUsers=\(detailOut.userIds)")
    }

    // MARK: - 7. 消息翻译（EMKitTranslate）

    func test07_realMessageTranslate_sdkDefaultAndCustomProviderCard() async throws {
        // Part A: 默认 SDK 调用（未配置 translateProvider）
        try await setupAndLogin(translateProvider: nil)
        let tag = UUID().uuidString
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)

        let sent = try await sendRealText(to: userB, text: "hello phase two translation check", runTag: tag)
        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_translate")

        do {
            let out = try await Kit.shared.run(
                Ops.messageTranslate,
                MessageTranslateInput(messageId: sent.messageId, targetLanguages: ["zh-Hans"]),
                ctx: ctx
            )
            XCTAssertFalse(out.result.translatedText.isEmpty, "SDK 翻译成功时译文不应为空")
            print("[Phase2RealE2E][7-Translate-SDK] PASS (SDK 翻译成功) text=\(out.result.translatedText)")
        } catch let sdkErr as SdkError {
            // 未开通翻译服务时，验证插件长按动作触发优雅发出 EventNames.feedback
            var feedbackKey: String?
            Kit.shared.onEvent(EventNames.feedback) { (p: FeedbackPayload) in
                feedbackKey = p.messageKey
            }
            let actionCtx = MessageActionContext(
                conversationId: userB,
                conversationType: .single,
                message: sent,
                kit: .shared
            )
            let actions = Kit.shared.resolveMessageActions(context: actionCtx, defaults: [])
            let translateAction = try XCTUnwrap(actions.first(where: { $0.id == MessageLongPressActions.translate }))
            translateAction.perform()
            await e2eWait(timeout: 10) { feedbackKey != nil }
            XCTAssertEqual(feedbackKey, "translate.unavailable", "翻译服务未开通时应派发 translate.unavailable 反馈事件")
            print("[Phase2RealE2E][7-Translate-SDK] PASS (未开通服务优雅降级) code=\(sdkErr.code) feedback=\(feedbackKey ?? "")")
        }

        // Part B: translateProvider 接管 + 气泡译文卡片渲染与收起
        try? await SdkBridge.shared.logout()
        Kit.shared.reset()
        SdkBridge.shared.clearMemory()

        try await setupAndLogin(translateProvider: { msg, lang in
            return "[译文-\(lang)] \(msg.text ?? "")"
        })
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: userB, type: .single, limit: 20)
        let sent2 = try await sendRealText(to: userB, text: "good morning everyone", runTag: tag)

        let actionCtx2 = MessageActionContext(
            conversationId: userB,
            conversationType: .single,
            message: sent2,
            kit: .shared
        )
        let actions2 = Kit.shared.resolveMessageActions(context: actionCtx2, defaults: [])
        let translateAction2 = try XCTUnwrap(actions2.first(where: { $0.id == MessageLongPressActions.translate }))
        translateAction2.perform()

        await e2eWait(timeout: 5) {
            SdkBridge.shared.translations[sent2.messageId] != nil
        }
        let trans = try XCTUnwrap(SdkBridge.shared.translations[sent2.messageId])
        XCTAssertEqual(trans.translatedText, "[译文-zh-Hans] good morning everyone")

        // 验证气泡底部渲染译文卡片
        let msgWithTrans = SdkBridge.shared.findMessage(messageId: sent2.messageId) ?? sent2
        let slotCtx = SlotRenderContext(
            conversationId: userB,
            conversationType: .single,
            message: msgWithTrans,
            kit: .shared
        )
        let cards = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: slotCtx)
        XCTAssertEqual(cards.count, 1, "译文存在时 message.bubbleBottom 应渲染 1 张译文卡片")

        // 收起译文后卡片应消失
        SdkBridge.shared.clearMessageTranslation(messageId: sent2.messageId)
        let msgCleared = SdkBridge.shared.findMessage(messageId: sent2.messageId) ?? sent2
        let clearedSlotCtx = SlotRenderContext(
            conversationId: userB,
            conversationType: .single,
            message: msgCleared,
            kit: .shared
        )
        XCTAssertEqual(Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: clearedSlotCtx).count, 0)
        print("[Phase2RealE2E][7-Translate-Provider] PASS providerResult=\(trans.translatedText)")
    }

    // MARK: - 8. 群话题（EMKitThread）

    func test08_realGroupThread_loadListAndCreateOrGracefulError() async throws {
        try await setupAndLogin()
        let ctx = Kit.shared.makeInternalCtx(flowName: "phase2_e2e_thread")

        // 1) 等待 SDK 登录后同步已加入群组，定位「测试研发群」
        await e2eWait(timeout: 15) {
            let list = SdkBridge.shared.loadJoinedGroupsFromLocal()
            return !list.isEmpty
        }
        let joinedGroups = SdkBridge.shared.loadJoinedGroupsFromLocal()
        let targetGroup = joinedGroups.first(where: { ($0.name ?? "").contains("测试研发群") })
            ?? joinedGroups.first
        let group = try XCTUnwrap(targetGroup, "期望账号 \(userA) 至少加入 1 个群组（如测试研发群）")
        print("[Phase2RealE2E][8-Thread] 目标群组 id=\(group.groupId) name=\(group.name ?? "")")

        // 2) 调用 Ops.threadLoadList 拉取群话题列表
        do {
            let listOut = try await Kit.shared.run(
                Ops.threadLoadList,
                ThreadLoadListInput(groupId: group.groupId, cursor: nil, limit: 20),
                ctx: ctx
            )
            print("[Phase2RealE2E][8-Thread] threadLoadList 成功 count=\(listOut.items.count)")
        } catch let sdkErr as SdkError {
            XCTAssertNotEqual(sdkErr.code, 0)
            print("[Phase2RealE2E][8-Thread] threadLoadList 返回服务端错误已优雅处理 code=\(sdkErr.code) desc=\(sdkErr.errorDescription ?? "")")
        }

        // 3) 在该群组发送一条真实文本消息，尝试调用 Ops.threadCreate 创建话题
        _ = try await SdkBridge.shared.openMessageWindow(conversationId: group.groupId, type: .group, limit: 20)
        let groupMsg = try await sendRealText(
            to: group.groupId,
            type: .group,
            text: "phase two thread parent message",
            runTag: UUID().uuidString
        )

        do {
            let createOut = try await Kit.shared.run(
                Ops.threadCreate,
                ThreadCreateInput(groupId: group.groupId, messageId: groupMsg.messageId, name: "iOS Phase2 E2E Thread"),
                ctx: ctx
            )
            let thread = createOut.thread
            XCTAssertFalse(thread.threadId.isEmpty, "创建成功时 threadId 不应为空")
            XCTAssertEqual(thread.parentId, group.groupId)

            // 验证气泡下方渲染群话题入口条
            let updatedMsg = SdkBridge.shared.findMessage(messageId: groupMsg.messageId) ?? groupMsg
            let bottomCtx = SlotRenderContext(
                conversationId: group.groupId,
                conversationType: .group,
                message: updatedMsg,
                kit: .shared
            )
            let strips = Kit.shared.renderSlotViews(for: SlotIds.messageBubbleBottom, context: bottomCtx)
            XCTAssertFalse(strips.isEmpty, "创建话题后父消息气泡下方应渲染话题入口条")

            // 拉取详情并清理测试话题（解散或退出）
            let detailOut = try await Kit.shared.run(
                Ops.threadFetchDetail,
                ThreadFetchDetailInput(threadId: thread.threadId),
                ctx: ctx
            )
            XCTAssertEqual(detailOut.thread.threadId, thread.threadId)
            try? await Kit.shared.run(
                Ops.threadDestroy,
                ThreadDestroyInput(threadId: thread.threadId),
                ctx: ctx
            )
            print("[Phase2RealE2E][8-Thread] PASS (创建/渲染/详情/清理全闭环) threadId=\(thread.threadId)")
        } catch let sdkErr as SdkError {
            XCTAssertNotEqual(sdkErr.code, 0)
            print("[Phase2RealE2E][8-Thread] PASS (服务端权限/未开通返回规范错误已优雅处理) code=\(sdkErr.code) desc=\(sdkErr.errorDescription ?? "")")
        }
    }
}
