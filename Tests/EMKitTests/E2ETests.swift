import XCTest
import HyphenateChat
@testable import EMKit

// NOTE: The test app enforces server-side content moderation on text: digits and
// hyphens are rejected (HTTP 422 from /send). All message texts below use plain
// letters and spaces only. Unique per-run markers live in the message `ext`.

private func runTagExt(_ tag: String, part: String) -> [String: String] {
    ["runTag": tag, "part": part]
}

// MARK: - E1: 登录

@MainActor
final class E1LoginTests: E2ETestCase {

    func testE1_loginReceivesConnected() async throws {
        // Act: login via kit
        try await kit.login(userId: deviceUser)

        // Assert: connection.changed received "connected"
        await e2eWait { !self.connectionStates.isEmpty && self.connectionStates.last == .connected }
        XCTAssertTrue(connectionStates.contains(.connected), "Expected .connected state, got: \(connectionStates)")
        XCTAssertEqual(SdkBridge.shared.currentUserId, deviceUser)
    }
}

// MARK: - E2: 离线消息与会话列表

@MainActor
final class E2OfflineMessagesTests: E2ETestCase {

    func testE2_offlineMessages_appearInConversationList() async throws {
        let tag = UUID().uuidString
        let ctx = makeCtx()

        // Pre-clear unread so the "unread == 3" assertion is deterministic across runs.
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

        // Bot sends 3 messages BEFORE device user logs in (letters + spaces only).
        let texts = ["offline message alpha", "offline message beta", "offline message gamma"]
        _ = try await botSend(text: texts[0], ext: runTagExt(tag, part: "alpha"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[1], ext: runTagExt(tag, part: "beta"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[2], ext: runTagExt(tag, part: "gamma"))

        // Now login
        connectionStates = []
        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        // Wait for conversation list to reflect all 3 unread messages
        await e2eWait(timeout: 20) {
            guard let c = SdkBridge.shared.conversations.first(where: { $0.conversationId == peerBotUser }) else {
                return false
            }
            return c.unreadCount == 3 && c.latestMessage?.ext?["runTag"] == tag
        }

        let conv = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }
        XCTAssertNotNil(conv, "Expected conversation with \(peerBotUser)")
        XCTAssertEqual(conv?.unreadCount, 3, "Expected exactly 3 unread messages")
        XCTAssertEqual(conv?.latestMessage?.text, texts[2], "Expected last message text to match")
        XCTAssertEqual(conv?.latestMessage?.ext?["runTag"], tag, "Expected last message from current run")
        XCTAssertEqual(conv?.latestMessage?.ext?["part"], "gamma")
    }
}

// MARK: - E3: 打开会话

@MainActor
final class E3OpenConversationTests: E2ETestCase {

    func testE3_openConversation_loadMessages_markRead() async throws {
        let tag = UUID().uuidString
        let ctx = makeCtx()

        // Pre-clear unread so markRead is verified against fresh messages.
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

        // Bot sends 3 messages before login (letters + spaces only).
        let texts = ["open message alpha", "open message beta", "open message gamma"]
        _ = try await botSend(text: texts[0], ext: runTagExt(tag, part: "alpha"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[1], ext: runTagExt(tag, part: "beta"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: texts[2], ext: runTagExt(tag, part: "gamma"))

        connectionStates = []
        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        // Wait until the offline sync has delivered the last message
        await e2eWait(timeout: 20) {
            SdkBridge.shared.conversations
                .first { $0.conversationId == peerBotUser }?
                .latestMessage?.ext?["runTag"] == tag
        }

        // Open message window
        let result = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        // Should have at least 3 messages (may have more from prior runs)
        XCTAssertGreaterThanOrEqual(result.items.count, 3, "Expected at least 3 messages")

        // Verify ascending timestamp order
        let times = result.items.map { $0.timestamp }
        XCTAssertEqual(times, times.sorted(), "Messages should be in ascending timestamp order")

        // Verify the last 3 messages are this run's three, in order
        let recent = Array(result.items.suffix(3))
        XCTAssertEqual(recent.compactMap { $0.text }, texts, "Expected last three texts in order")
        XCTAssertEqual(recent.map { $0.ext?["runTag"] }, [tag, tag, tag], "Expected last three messages from current run")
        XCTAssertEqual(recent.map { $0.ext?["part"] }, ["alpha", "beta", "gamma"])

        // markRead
        try await kit.run(
            Ops.conversationMarkRead,
            ConversationMarkReadInput(conversationId: peerBotUser, type: .single),
            ctx: ctx
        )

        // Wait for unread count to become 0
        await e2eWait(timeout: 10) {
            SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount == 0
        }
        let unread = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount ?? -1
        XCTAssertEqual(unread, 0, "Expected unread count to be 0 after markRead")
    }
}

// MARK: - E4: 发送消息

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

        // Open message window
        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        // Observe window transitions to confirm "sending" appears before "sent"
        let sawSending = FlagBox()
        SdkBridge.shared.subscribeMessages(conversationId: peerBotUser) { snapshot in
            if snapshot.contains(where: {
                $0.ext?["runTag"] == tag && $0.status == .sending
            }) {
                sawSending.value = true
            }
        }

        // Build local message with a local id
        let localId = UUID().uuidString
        let localMsg = Message(
            messageId: localId,
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            timestamp: Int64(Date().timeIntervalSince1970 * 1000),
            text: msgText,
            status: .sending,
            ext: ["runTag": tag]
        )

        // Send
        let output = try await kit.run(
            Ops.messageSend,
            MessageSendInput(message: localMsg),
            ctx: ctx
        )

        // Wait for status to become "sent"
        await e2eWait(timeout: 15) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.messageId == output.message.messageId && $0.status == .sent }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []

        // 1. "sending" state was observed in the window before confirmation
        XCTAssertTrue(sawSending.value, "Window should show the message as sending before it becomes sent")

        // 2. Window has exactly one message for this run
        let matchingMessages = window.filter { $0.ext?["runTag"] == tag }
        XCTAssertEqual(matchingMessages.count, 1, "Expected exactly 1 message with runTag, got \(matchingMessages.count). Window count: \(window.count)")
        XCTAssertEqual(matchingMessages.first?.text, msgText)
        XCTAssertEqual(matchingMessages.first?.status, .sent)
        XCTAssertEqual(matchingMessages.first?.messageId, output.message.messageId)

        // 3. The old localId should NOT exist as a separate entry
        let localIdEntries = window.filter { $0.messageId == localId }
        XCTAssertEqual(localIdEntries.count, 0, "Local id should have been replaced by server id")

        // 4. Bot received the message exactly once (poll instead of fixed sleep)
        let inbox = try await pollBotInbox(since: sinceMs, timeout: 15) { msgs in
            msgs.contains { $0.ext?["runTag"] == tag && $0.text == msgText }
        }
        // Settle briefly and re-read to catch any duplicate delivery
        try? await Task.sleep(nanoseconds: 500_000_000)
        let settledInbox = try await botInbox(since: sinceMs)
        _ = inbox
        let received = settledInbox.filter { $0.ext?["runTag"] == tag }
        XCTAssertEqual(received.count, 1, "Bot should have received the message exactly once, got \(received.count)")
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

        // Open message window (chat is "open" — incoming messages are treated as read)
        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )
        // Mark read baseline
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

        // Bot sends 1 message while window is open
        _ = try await botSend(text: incomingText, ext: ["runTag": tag])

        // Wait for it to appear in window
        await e2eWait(timeout: 20) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.ext?["runTag"] == tag }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        let matches = window.filter { $0.ext?["runTag"] == tag }

        // 1. Appears exactly once
        XCTAssertEqual(matches.count, 1, "Message should appear exactly once, got \(matches.count)")
        XCTAssertEqual(matches.first?.text, incomingText)
        XCTAssertEqual(matches.first?.status, .received)

        // 2. Unread stays 0 (chat is open in foreground — data layer marks incoming read)
        await e2eWait(timeout: 10) {
            let c = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }
            return c != nil && c?.unreadCount == 0
        }
        let unread = SdkBridge.shared.conversations.first { $0.conversationId == peerBotUser }?.unreadCount
        XCTAssertEqual(unread, 0, "Expected unread to stay 0 while chat window is open")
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

        // Register interceptor that adds emkitTrace to ext
        kit.intercept(Ops.messageSend) { input, next in
            var modified = input
            var ext = modified.message.ext ?? [:]
            ext["emkitTrace"] = traceValue
            modified.message.ext = ext
            return try await next(modified)
        }

        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        let localId = UUID().uuidString
        let localMsg = Message(
            messageId: localId,
            conversationId: peerBotUser,
            conversationType: .single,
            from: deviceUser,
            to: peerBotUser,
            timestamp: Int64(Date().timeIntervalSince1970 * 1000),
            text: msgText,
            status: .sending,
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

        // 1. Data layer message has ext.emkitTrace (and runTag)
        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
        let sentMsg = window.first { $0.ext?["runTag"] == tag }
        XCTAssertNotNil(sentMsg, "Should find sent message in window")
        XCTAssertEqual(sentMsg?.text, msgText)
        XCTAssertEqual(sentMsg?.ext?["emkitTrace"], traceValue, "Data layer message should have emkitTrace ext")

        // 2. Bot received the message with ext (poll until present)
        _ = try await pollBotInbox(since: sinceMs, timeout: 15) { msgs in
            msgs.contains { $0.ext?["runTag"] == tag }
        }
        // Settle briefly and re-read to catch any duplicate delivery
        try? await Task.sleep(nanoseconds: 500_000_000)
        let inbox = try await botInbox(since: sinceMs)
        let received = inbox.filter { $0.ext?["runTag"] == tag }
        XCTAssertEqual(received.count, 1, "Bot should have received the message exactly once")
        XCTAssertEqual(received.first?.text, msgText)
        XCTAssertEqual(received.first?.ext?["emkitTrace"], traceValue, "Bot received message should have emkitTrace ext")
    }
}

// MARK: - E7: 重连对账

@MainActor
final class E7ReconnectTests: E2ETestCase {

    func testE7_reconnect_receivesOfflineMessagesOnce() async throws {
        let tag = UUID().uuidString
        let msg1Text = "reconnect message one"
        let msg2Text = "reconnect message two"

        // Login and open the chat window
        try await loginAndWaitConnected()
        let ctx = makeCtx()
        _ = try await kit.run(
            Ops.messageLoadHistory,
            MessageLoadHistoryInput(conversationId: peerBotUser, type: .single, limit: 20),
            ctx: ctx
        )

        // Disconnect (logout) — SDK has no standalone disconnect API
        try await kit.logout()
        try? await Task.sleep(nanoseconds: 300_000_000)

        // Bot sends 2 messages while device is offline
        _ = try await botSend(text: msg1Text, ext: runTagExt(tag, part: "one"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = try await botSend(text: msg2Text, ext: runTagExt(tag, part: "two"))
        try? await Task.sleep(nanoseconds: 300_000_000)

        // Reconnect (login again)
        kit.reset()
        kit.setup(config: makeKitConfig())
        connectionStates = []

        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }

        // Reload window after reconnect with reconciliation
        await SdkBridge.shared.reconcileAfterReconnect(openConversationId: peerBotUser, openType: .single)

        await e2eWait(timeout: 20) {
            let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []
            return window.contains { $0.ext?["runTag"] == tag && $0.ext?["part"] == "one" }
                && window.contains { $0.ext?["runTag"] == tag && $0.ext?["part"] == "two" }
        }

        let window = SdkBridge.shared.messageWindows[peerBotUser] ?? []

        // E7 assertions: each appears exactly once, no duplicates, none lost
        let msg1Entries = window.filter { $0.ext?["runTag"] == tag && $0.ext?["part"] == "one" }
        let msg2Entries = window.filter { $0.ext?["runTag"] == tag && $0.ext?["part"] == "two" }

        XCTAssertEqual(msg1Entries.count, 1, "msg1 should appear exactly once, got \(msg1Entries.count)")
        XCTAssertEqual(msg2Entries.count, 1, "msg2 should appear exactly once, got \(msg2Entries.count)")
        XCTAssertEqual(msg1Entries.first?.text, msg1Text)
        XCTAssertEqual(msg2Entries.first?.text, msg2Text)
    }
}
