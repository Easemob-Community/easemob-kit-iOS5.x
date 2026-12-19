import XCTest
import HyphenateChat
@testable import EMKit

// 注意：测试应用开启了文本内容审核，消息正文仅使用纯英文字母与空格，
// 每次运行的唯一标记放在消息 ext 的 runTag 字段中。

private func runTagExt(_ tag: String, part: String) -> [String: String] {
    ["runTag": tag, "part": part]
}

// MARK: - E1: 登录

@MainActor
final class E1LoginTests: E2ETestCase {

    func testE1_loginReceivesConnected() async throws {
        try await kit.login(userId: deviceUser)

        await e2eWait { !self.connectionStates.isEmpty && self.connectionStates.last == .connected }
        XCTAssertTrue(connectionStates.contains(.connected), "期望收到 .connected 状态，实际: \(connectionStates)")
        XCTAssertEqual(SdkBridge.shared.currentUserId, deviceUser)
    }
}

// MARK: - E2: 离线消息与会话列表

@MainActor
final class E2OfflineMessagesTests: E2ETestCase {

    func testE2_offlineMessages_appearInConversationList() async throws {
        let tag = UUID().uuidString
        let ctx = makeCtx()

        try await loginAndWaitConnected()
        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )
        await e2eWait(timeout: 10) {
            guard let c = SdkBridge.shared.conversations.first(where: { $0.conversationId == peerBotUser }) else {
                return true
            }
            return c.unreadCount == 0
        }
        try await kit.logout()
        try? await Task.sleep(nanoseconds: 300_000_000)

        let texts = ["offline message alpha", "offline message beta", "offline message gamma"]
        _ = try await botSend(text: texts[0], ext: runTagExt(tag, part: "alpha"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[1], ext: runTagExt(tag, part: "beta"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[2], ext: runTagExt(tag, part: "gamma"))

        connectionStates = []
        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        await e2eWait(timeout: 20) {
            guard let c = SdkBridge.shared.conversations.first(where: { $0.conversationId == peerBotUser }) else {
                return false
            }
            return c.unreadCount == 3 && c.lastMessage?.ext["runTag"] == tag
        }

        let conv = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }
        XCTAssertNotNil(conv, "期望存在与 \(peerBotUser) 的会话")
        XCTAssertEqual(conv?.unreadCount, 3, "期望未读数为 3")
        XCTAssertEqual(conv?.lastMessage?.text, texts[2])
        XCTAssertEqual(conv?.lastMessage?.ext["runTag"], tag)
        XCTAssertEqual(conv?.lastMessage?.ext["part"], "gamma")
    }
}

// MARK: - E3: 打开会话

@MainActor
final class E3OpenConversationTests: E2ETestCase {

    func testE3_openConversation_loadMessages_markRead() async throws {
        let tag = UUID().uuidString
        let ctx = makeCtx()

        try await loginAndWaitConnected()
        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )
        await e2eWait(timeout: 10) {
            guard let c = SdkBridge.shared.conversations.first(where: { $0.conversationId == peerBotUser }) else {
                return true
            }
            return c.unreadCount == 0
        }
        try await kit.logout()
        try? await Task.sleep(nanoseconds: 300_000_000)

        let texts = ["open message alpha", "open message beta", "open message gamma"]
        _ = try await botSend(text: texts[0], ext: runTagExt(tag, part: "alpha"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[1], ext: runTagExt(tag, part: "beta"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[2], ext: runTagExt(tag, part: "gamma"))

        connectionStates = []
        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        await e2eWait(timeout: 20) {
            SdkBridge.shared.conversations
                .first { $0.conversationId == peerBotUser }?
                .lastMessage?.ext["runTag"] == tag
        }

        let result = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        XCTAssertGreaterThanOrEqual(result.items.count, 3)

        let times = result.items.map { $0.timestamp }
        XCTAssertEqual(times, times.sorted(), "消息应按时间戳升序排列")

        let recent = Array(result.items.suffix(3))
        XCTAssertEqual(recent.compactMap { $0.text }, texts)
        XCTAssertEqual(recent.map { $0.ext["runTag"] }, [tag, tag, tag])
        XCTAssertEqual(recent.map { $0.ext["part"] }, ["alpha", "beta", "gamma"])

        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )

        await e2eWait(timeout: 10) {
            SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount == 0
        }
        let unread = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount ?? -1
        XCTAssertEqual(unread, 0)
    }
}

// MARK: - E4: 发送文本消息

private final class FlagBox {
    var value = false
}

@MainActor
final class E4SendTests: E2ETestCase {

    func testE4_sendMessage_onlyOneInWindow_botReceives() async throws {
        let tag = UUID().uuidString
        let msgText = "send hello message"
        let sinceMs = Int64(Date().timeIntervalSince1970 * 1000)
        let ctx = makeCtx()

        try await loginAndWaitConnected()

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        let sawSending = FlagBox()
        SdkBridge.shared.subscribeMessages(conversationId: peerBotUser) { snapshot in
            if snapshot.contains(where: { $0.ext["runTag"] == tag && $0.status == .sending }) {
                sawSending.value = true
            }
        }

        let localId = UUID().uuidString
        let localMsg = Message.makeText(
            messageId: localId,
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            text: msgText,
            ext: ["runTag": tag]
        )

        let output = try await kit.run(
            Ops.messageSend,
            MessageSendInput(message: localMsg),
            ctx: ctx
        )

        await e2eWait(timeout: 15) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.messageId == output.message.messageId && $0.status == .sent }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        XCTAssertTrue(sawSending.value, "发送成功前窗口应先出现 sending 状态")

        let matchingMessages = window.filter { $0.ext["runTag"] == tag }
        XCTAssertEqual(matchingMessages.count, 1)
        XCTAssertEqual(matchingMessages.first?.text, msgText)
        XCTAssertEqual(matchingMessages.first?.status, .sent)
        XCTAssertEqual(matchingMessages.first?.messageId, output.message.messageId)
        XCTAssertEqual(window.filter { $0.messageId == localId }.count, 0)

        _ = try await pollBotInbox(since: sinceMs, timeout: 15) { msgs in
            msgs.contains { $0.ext?["runTag"] == tag && $0.text == msgText }
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        let settledInbox = try await botInbox(since: sinceMs)
        let received = settledInbox.filter { $0.ext?["runTag"] == tag }
        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(received.first?.text, msgText)
    }
}

// MARK: - E5: 在线接收

@MainActor
final class E5OnlineReceiveTests: E2ETestCase {

    func testE5_onlineReceive_appearsOnceUnreadStaysZero() async throws {
        let tag = UUID().uuidString
        let incomingText = "online incoming message"
        let ctx = makeCtx()

        try await loginAndWaitConnected()

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )
        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )
        await e2eWait(timeout: 10) {
            guard let c = SdkBridge.shared.conversations.first(where: { $0.conversationId == peerBotUser }) else {
                return true
            }
            return c.unreadCount == 0
        }

        _ = try await botSend(text: incomingText, ext: ["runTag": tag])

        await e2eWait(timeout: 20) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.ext["runTag"] == tag }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        let matches = window.filter { $0.ext["runTag"] == tag }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.text, incomingText)
        XCTAssertEqual(matches.first?.status, .received)

        await e2eWait(timeout: 10) {
            let c = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }
            return c != nil && c?.unreadCount == 0
        }
        let unread = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount
        XCTAssertEqual(unread, 0)
    }
}

// MARK: - E6: 拦截写回

@MainActor
final class E6InterceptTests: E2ETestCase {

    func testE6_interceptAddsExtBotReceivesAndDataLayerHasExt() async throws {
        let tag = UUID().uuidString
        let msgText = "intercept message"
        let traceValue = UUID().uuidString
        let sinceMs = Int64(Date().timeIntervalSince1970 * 1000)
        let ctx = makeCtx()

        try await loginAndWaitConnected()

        kit.intercept(Ops.messageSend) { input, next in
            var modified = input
            modified.message.ext["emkitTrace"] = traceValue
            return try await next(modified)
        }

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        let localMsg = Message.makeText(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            text: msgText,
            ext: ["runTag": tag]
        )

        let output = try await kit.run(
            Ops.messageSend,
            MessageSendInput(message: localMsg),
            ctx: ctx
        )

        await e2eWait(timeout: 15) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.messageId == output.message.messageId && $0.status == .sent }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        let sentMsg = window.first { $0.ext["runTag"] == tag }
        XCTAssertNotNil(sentMsg)
        XCTAssertEqual(sentMsg?.text, msgText)
        XCTAssertEqual(sentMsg?.ext["emkitTrace"], traceValue)

        _ = try await pollBotInbox(since: sinceMs, timeout: 15) { msgs in
            msgs.contains { $0.ext?["runTag"] == tag }
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        let inbox = try await botInbox(since: sinceMs)
        let received = inbox.filter { $0.ext?["runTag"] == tag }
        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(received.first?.text, msgText)
        XCTAssertEqual(received.first?.ext?["emkitTrace"], traceValue)
    }
}

// MARK: - E7: 重连对账

@MainActor
final class E7ReconnectTests: E2ETestCase {

    func testE7_reconnect_receivesOfflineMessagesOnce() async throws {
        let tag = UUID().uuidString
        let msg1Text = "reconnect message one"
        let msg2Text = "reconnect message two"

        try await loginAndWaitConnected()
        let ctx = makeCtx()
        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        try await kit.logout()
        try? await Task.sleep(nanoseconds: 300_000_000)

        _ = try await botSend(text: msg1Text, ext: runTagExt(tag, part: "one"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: msg2Text, ext: runTagExt(tag, part: "two"))
        try? await Task.sleep(nanoseconds: 300_000_000)

        kit.reset()
        kit.setup(config: makeKitConfig())
        connectionStates = []

        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        await SdkBridge.shared.reconcileAfterReconnect(openConversationId: peerBotUser, openType: .single)

        await e2eWait(timeout: 20) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.ext["runTag"] == tag && $0.ext["part"] == "one" }
                && window.contains { $0.ext["runTag"] == tag && $0.ext["part"] == "two" }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        let msg1Entries = window.filter { $0.ext["runTag"] == tag && $0.ext["part"] == "one" }
        let msg2Entries = window.filter { $0.ext["runTag"] == tag && $0.ext["part"] == "two" }

        XCTAssertEqual(msg1Entries.count, 1)
        XCTAssertEqual(msg2Entries.count, 1)
        XCTAssertEqual(msg1Entries.first?.text, msg1Text)
        XCTAssertEqual(msg2Entries.first?.text, msg2Text)
    }
}

// MARK: - E8: 真实发送图片(image.jpg)、位置、名片消息

@MainActor
final class E8RichMediaMessagesTests: E2ETestCase {

    func testE8_sendImageLocationAndUserCardMessages() async throws {
        let tag = UUID().uuidString
        let ctx = makeCtx()
        try await loginAndWaitConnected()

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        // 1. 图片消息：优先使用桌面测试资源 ~/Desktop/assets/image.jpg（若沙箱不可直接读则兜底生成临时 JPEG）
        let desktopImgPath = "/Users/dujiepeng/Desktop/assets/image.jpg"
        let tempImgPath = NSTemporaryDirectory() + "emkit_e2e_\(tag).jpg"
        if FileManager.default.fileExists(atPath: desktopImgPath) {
            try? FileManager.default.copyItem(atPath: desktopImgPath, toPath: tempImgPath)
        }
        if !FileManager.default.fileExists(atPath: tempImgPath) {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
            let img = renderer.image { ctx in
                UIColor.systemBlue.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            }
            if let data = img.jpegData(compressionQuality: 0.8) {
                try data.write(to: URL(fileURLWithPath: tempImgPath))
            }
        }
        let imgMsg = Message.makeAttachment(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            type: .image,
            attachment: Attachment(localPath: tempImgPath, fileName: "image.jpg", width: 64, height: 64),
            ext: ["runTag": tag, "kind": "image"]
        )
        let imgOut = try await kit.run(Ops.messageSend, MessageSendInput(message: imgMsg), ctx: ctx)
        XCTAssertEqual(imgOut.message.type, .image)
        XCTAssertEqual(imgOut.message.status, .sent)

        // 2. 位置消息（经 builtin.location 插件选点 + 发送）
        let pickedLoc = try await kit.run(Ops.locationPick, (), ctx: ctx)
        let locMsg = Message.makeLocation(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            location: pickedLoc.location,
            ext: ["runTag": tag, "kind": "location"]
        )
        let locOut = try await kit.run(Ops.messageSend, MessageSendInput(message: locMsg), ctx: ctx)
        XCTAssertEqual(locOut.message.type, .location)
        XCTAssertEqual(locOut.message.status, .sent)
        XCTAssertEqual(locOut.message.ext["coordType"], "gcj02")

        // 3. 名片消息
        let cardMsg = Message.makeUserCard(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            card: UserCard(userId: deviceUser, nickname: "iOS User"),
            ext: ["runTag": tag, "kind": "card"]
        )
        let cardOut = try await kit.run(Ops.messageSend, MessageSendInput(message: cardMsg), ctx: ctx)
        XCTAssertEqual(cardOut.message.type, .userCard)
        XCTAssertEqual(cardOut.message.status, .sent)
        XCTAssertEqual(cardOut.message.card?.userId, deviceUser)

        // 验证三类消息均进入本地消息窗口
        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        XCTAssertTrue(window.contains { $0.messageId == imgOut.message.messageId })
        XCTAssertTrue(window.contains { $0.messageId == locOut.message.messageId })
        XCTAssertTrue(window.contains { $0.messageId == cardOut.message.messageId })
    }
}

// MARK: - E9: 消息撤回与删除

@MainActor
final class E9RecallAndDeleteTests: E2ETestCase {

    func testE9_recallAndDeleteMessage() async throws {
        let ctx = makeCtx()
        try await loginAndWaitConnected()

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        // 1. 发送一条消息后撤回
        let recallMsg = Message.makeText(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            text: "message to recall"
        )
        let recallOut = try await kit.run(Ops.messageSend, MessageSendInput(message: recallMsg), ctx: ctx)
        XCTAssertEqual(recallOut.message.status, .sent)

        try await kit.run(
            Ops.messageRecall,
            MessageRecallInput(messageId: recallOut.message.messageId),
            ctx: ctx
        )
        let afterRecall = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        XCTAssertFalse(afterRecall.contains { $0.messageId == recallOut.message.messageId }, "撤回后消息应从窗口移除")

        // 2. 发送一条消息后本地删除
        let deleteMsg = Message.makeText(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            text: "message to delete"
        )
        let deleteOut = try await kit.run(Ops.messageSend, MessageSendInput(message: deleteMsg), ctx: ctx)
        XCTAssertEqual(deleteOut.message.status, .sent)

        try await kit.run(
            Ops.messageDelete,
            MessageDeleteInput(messageId: deleteOut.message.messageId),
            ctx: ctx
        )
        let afterDelete = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        XCTAssertFalse(afterDelete.contains { $0.messageId == deleteOut.message.messageId }, "删除后消息应从窗口移除")
    }
}

// MARK: - E10: 会话置顶与标已读

@MainActor
final class E10ConversationPinAndReadTests: E2ETestCase {

    func testE10_pinUnpinAndMarkRead() async throws {
        let ctx = makeCtx()
        try await loginAndWaitConnected()

        // 确保与 peerBotUser 的会话存在
        let msg = Message.makeText(
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            text: "pin conversation test"
        )
        _ = try await kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
        _ = try await kit.run(Ops.conversationLoadList, ConversationLoadListInput(), ctx: ctx)

        // 置顶
        try await kit.run(
            Ops.conversationSetPinned,
            ConversationSetPinnedInput(conversationId: peerBotUser, type: .single, pinned: true),
            ctx: ctx
        )
        XCTAssertEqual(SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.isPinned, true)

        // 取消置顶
        try await kit.run(
            Ops.conversationSetPinned,
            ConversationSetPinnedInput(conversationId: peerBotUser, type: .single, pinned: false),
            ctx: ctx
        )
        XCTAssertEqual(SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.isPinned, false)

        // 标已读
        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )
        XCTAssertEqual(SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount, 0)
    }
}

// MARK: - E11: 好友申请

@MainActor
final class E11ContactRequestTests: E2ETestCase {

    func testE11_sendContactRequestAndLoadList() async throws {
        let ctx = makeCtx()
        try await loginAndWaitConnected()

        // 向 peerBotUser 发起好友申请（若已是好友或重复申请，SDK 也应正常返回成功）
        try await kit.run(
            Ops.contactSendRequest,
            ContactSendRequestInput(userId: peerBotUser, reason: "hello from ios test"),
            ctx: ctx
        )

        // 查询联系人列表与申请列表不报错
        _ = try await kit.run(Ops.contactLoadList, (), ctx: ctx)
        _ = try await kit.run(Ops.contactLoadRequests, (), ctx: ctx)
    }
}

// MARK: - E12: 建群与群消息收发

@MainActor
final class E12GroupCreateAndMessageTests: E2ETestCase {

    func testE12_createGroupSendGroupMessageAndDestroy() async throws {
        let ctx = makeCtx()
        try await loginAndWaitConnected()

        // 1. 建群（成员包含 peerBotUser）
        let createOut = try await kit.run(
            Ops.groupCreate,
            GroupCreateInput(name: "emkit ios group", description: "phase one test", memberIds: [peerBotUser], allowMemberInvite: true),
            ctx: ctx
        )
        let groupId = createOut.groupId
        XCTAssertFalse(groupId.isEmpty, "建群应返回非空 groupId")

        defer {
            // 测试结束后尽力解散测试群，避免残留
            Task { @MainActor in
                try? await Kit.shared.run(Ops.groupDestroy, GroupDestroyInput(groupId: groupId), ctx: ctx)
            }
        }

        // 2. 拉取群详情与群成员
        let infoOut = try await kit.run(Ops.groupFetchInfo, GroupFetchInfoInput(groupId: groupId), ctx: ctx)
        XCTAssertEqual(infoOut.group.groupId, groupId)

        let membersOut = try await kit.run(Ops.groupLoadMembers, GroupLoadMembersInput(groupId: groupId), ctx: ctx)
        XCTAssertTrue(membersOut.items.contains { $0.userId == deviceUser }, "群成员应包含群主")

        // 3. 发送群消息
        let groupMsg = Message.makeText(
            conversationId: groupId,
            conversationType: .group,
            from: deviceUser,
            to: groupId,
            text: "hello group message"
        )
        let sendOut = try await kit.run(Ops.messageSend, MessageSendInput(message: groupMsg), ctx: ctx)
        XCTAssertEqual(sendOut.message.conversationType, .group)
        XCTAssertEqual(sendOut.message.status, .sent)
        XCTAssertEqual(sendOut.message.text, "hello group message")

        // 4. 加载群消息历史验证写入成功
        let historyOut = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: groupId, type: .group, limit: 10),
            ctx: ctx
        )
        XCTAssertTrue(historyOut.items.contains { $0.messageId == sendOut.message.messageId })

        // 5. 解散群组
        try await kit.run(Ops.groupDestroy, GroupDestroyInput(groupId: groupId), ctx: ctx)
        XCTAssertFalse(SdkBridge.shared.groups.contains { $0.groupId == groupId })
    }
}
