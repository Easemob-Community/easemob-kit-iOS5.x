import Foundation
import HyphenateChat

// MARK: - Kit config

/// 配置，由 demo/测试代码在 setup 时注入
public struct KitConfig: Sendable {
    /// 给定 userId，调用 server-demo 返回 token 和 appKey
    public var tokenProvider: @Sendable (String) async throws -> (token: String, appKey: String)

    public init(tokenProvider: @escaping @Sendable (String) async throws -> (token: String, appKey: String)) {
        self.tokenProvider = tokenProvider
    }
}

// MARK: - SdkError

struct SdkError: LocalizedError {
    let code: Int
    let errorDescription: String?

    init(_ e: EMError) {
        code = e.code.rawValue
        errorDescription = e.errorDescription
    }
}

// MARK: - SdkBridge (SDK 桥接 + 数据层)

/// 把 HyphenateChat SDK 的回调桥接到 Kit 数据层（@MainActor 单线程写入）
@MainActor
public final class SdkBridge: NSObject {

    // MARK: - Singleton

    public static let shared = SdkBridge()

    // MARK: - Config & state

    private var config: KitConfig?
    private(set) public var currentUserId: String?

    // MARK: - Data stores (内存视图)

    /// 会话列表（按置顶+最后消息时间排序）
    private(set) public var conversations: [Conversation] = []

    /// 消息窗口：conversationId → 消息数组（按 timestamp/messageId 升序）
    private(set) public var messageWindows: [String: [Message]] = [:]

    // MARK: - Subscriptions

    private var conversationListeners: [([Conversation]) -> Void] = []
    private var messageWindowListeners: [String: [([Message]) -> Void]] = [:]

    // MARK: - Connection events

    var connectionChangedListeners: [(ConnectionState) -> Void] = []

    // MARK: - Delegate registration flag

    private var delegatesRegistered = false

    // MARK: - Setup

    public func setup(config: KitConfig) {
        self.config = config
    }

    // MARK: - Login

    public func login(userId: String) async throws {
        guard let config else { throw KitError.notRegistered("KitConfig not set — call setup first") }

        let (token, appKey) = try await config.tokenProvider(userId)

        // If SDK not yet initialized with this appKey, init it
        let options = EMOptions(appkey: appKey)
        options.enableConsoleLog = true
        options.autoLoadConversations = true
        // includeSendMessageInMessageListener defaults to NO — own sent messages won't trigger messagesDidReceive
        // This is exactly what we want to avoid duplicates.
        EMClient.shared().initializeSDK(with: options)

        // Register delegates BEFORE login so connection-state callbacks are not missed.
        // The SDK fires connectionStateDidChange(.connected) during the login sequence;
        // if we register AFTER the continuation we lose that notification.
        registerDelegatesIfNeeded()

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().login(withUsername: userId, token: token) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }

        // Back on @MainActor after the continuation — safe to mutate isolated state
        currentUserId = userId

        // Initial load
        await loadConversationListFromSdk()
    }

    // MARK: - Logout

    public func logout() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().logout(false) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        currentUserId = nil
        clearMemory()
    }

    // MARK: - Delegate registration

    private func registerDelegatesIfNeeded() {
        guard !delegatesRegistered else { return }
        delegatesRegistered = true
        // nil queue = main thread for all callbacks
        // EMClient.addDelegate:delegateQueue: is renamed to add(_:delegateQueue:) in Swift.
        // Use explicit type annotation to pick the EMClientDelegate overload.
        let clientDel: EMClientDelegate = self
        EMClient.shared().add(clientDel, delegateQueue: nil)
        let chatDel: EMChatManagerDelegate = self
        EMClient.shared().chatManager?.add(chatDel, delegateQueue: nil)
        EMClient.shared().chatManager?.addConversation(delegate: self, queue: nil)
    }

    public func unregisterDelegates() {
        // EMClient.removeDelegate: takes untyped `id`, NOT renamed in Swift.
        // Using removeDelegate(self) avoids matching the EMMultiDevicesDelegate overload of remove(_:).
        EMClient.shared().removeDelegate(self)
        EMClient.shared().chatManager?.remove(self)
        delegatesRegistered = false
    }

    // MARK: - Memory management

    public func clearMemory() {
        conversations = []
        messageWindows = [:]
        notifyConversationListeners()
    }

    // MARK: - Conversation operations

    public func loadConversationListFromSdk() async {
        // getAllConversations(isSort:) returns local DB conversations
        let sdkConvs = EMClient.shared().chatManager?.getAllConversations(true) ?? []
        let models = sdkConvs.compactMap { sdkConv -> Conversation? in
            guard sdkConv.type == .chat || sdkConv.type == .groupChat else { return nil }
            let type: ConversationType = sdkConv.type == .groupChat ? .group : .single
            let latest = sdkConv.latestMessage.map { messageFromSdk($0) }
            return Conversation(
                conversationId: sdkConv.conversationId,
                type: type,
                unreadCount: Int(sdkConv.unreadMessagesCount),
                latestMessage: latest,
                isPinned: sdkConv.isPinned
            )
        }
        // Sort: pinned first, then by latestMessage timestamp desc
        conversations = models.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            let ta = a.latestMessage?.timestamp ?? 0
            let tb = b.latestMessage?.timestamp ?? 0
            return ta > tb
        }
        notifyConversationListeners()
    }

    public func markConversationRead(conversationId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.clearConversationUnreadMessageCount(conversationId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        // Update in-memory unread count
        if let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) {
            conversations[idx].unreadCount = 0
            notifyConversationListeners()
        }
    }

    // MARK: - Message window operations

    public func openMessageWindow(conversationId: String, type: ConversationType) async throws -> [Message] {
        // Load last 20 messages from local DB
        let sdkConv = EMClient.shared().chatManager?.getConversation(
            conversationId,
            type: type == .group ? .groupChat : .chat,
            createIfNotExist: false
        )
        let sdkMessages = sdkConv?.loadMessagesStart(fromId: nil, count: 20, searchDirection: .up) ?? []
        let messages = sdkMessages.map { messageFromSdk($0) }
        // Sort ascending by timestamp
        let sorted = messages.sorted { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        messageWindows[conversationId] = sorted
        notifyMessageListeners(conversationId: conversationId)
        return sorted
    }

    public func loadMoreHistory(conversationId: String, type: ConversationType, beforeMessageId: String, limit: Int) async throws -> [Message] {
        let sdkConv = EMClient.shared().chatManager?.getConversation(
            conversationId,
            type: type == .group ? .groupChat : .chat,
            createIfNotExist: false
        )
        let sdkMessages = sdkConv?.loadMessagesStart(fromId: beforeMessageId, count: Int32(limit), searchDirection: .up) ?? []
        let messages = sdkMessages.map { messageFromSdk($0) }
        let sorted = messages.sorted { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        // Prepend to window
        var window = messageWindows[conversationId] ?? []
        // Upsert by messageId
        for msg in sorted {
            upsertMessage(&window, message: msg)
        }
        window.sort { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
        return sorted
    }

    // MARK: - Message send

    /// Insert a local "sending" message into the window (before SDK confirms)
    public func insertSendingMessage(_ message: Message) {
        let conversationId = message.conversationId
        var window = messageWindows[conversationId] ?? []
        upsertMessage(&window, message: message)
        // Sending messages sort after confirmed ones — treat as max timestamp
        window.sort { a, b in
            if a.status == .sending && b.status != .sending { return false }
            if a.status != .sending && b.status == .sending { return true }
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

    /// Replace a local message (by localId) with the confirmed server message
    public func replaceLocalWithServer(localId: String, serverMessage: Message) {
        let conversationId = serverMessage.conversationId
        var window = messageWindows[conversationId] ?? []
        // Remove the local placeholder (match by messageId == localId)
        window.removeAll { $0.messageId == localId }
        upsertMessage(&window, message: serverMessage)
        window.sort { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

    /// Update the status of a message in the window
    public func updateMessageStatus(messageId: String, conversationId: String, newStatus: MessageStatus, ext: [String: String]? = nil) {
        guard var window = messageWindows[conversationId],
              let idx = window.firstIndex(where: { $0.messageId == messageId }) else { return }
        window[idx].status = newStatus
        if let ext { window[idx].ext = ext }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

    // MARK: - Send message via SDK

    public func sendSdkMessage(
        conversationId: String,
        from: String,
        to: String,
        body: EMMessageBody,
        ext: [String: String]?,
        type: ConversationType
    ) async throws -> (sent: EMChatMessage, localId: String) {
        let sdkExt = ext.map { dict -> [String: Any] in
            var d: [String: Any] = [:]
            for (k, v) in dict { d[k] = v }
            return d
        }
        let msg = EMChatMessage(conversationID: conversationId, from: from, to: to, body: body, ext: sdkExt)
        msg.chatType = type == .group ? .groupChat : .chat
        let localId = msg.messageId

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(EMChatMessage, String), Error>) in
            EMClient.shared().chatManager?.send(msg, progress: nil) { sent, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: (sent ?? msg, localId))
                }
            }
        }
    }

    // MARK: - Read ack

    public func sendReadAck(conversationId: String, messageId: String) async throws {
        guard let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.sendMessageReadReceipts([sdkMsg]) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
    }

    // MARK: - Reconnect reconciliation

    public func reconcileAfterReconnect(openConversationId: String?, openType: ConversationType?) async {
        // Reload conversation list
        await loadConversationListFromSdk()
        // If a chat window is open, fetch latest page from server and merge
        guard let convId = openConversationId, let type = openType else { return }
        // Pull latest 20 from server
        let option = EMFetchServerMessagesOption()
        option.direction = .up
        option.isSave = true
        try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.fetchMessagesFromServer(
                by: convId,
                conversationType: type == .group ? .groupChat : .chat,
                cursor: nil,
                pageSize: 20,
                option: option
            ) { result, error in
                // Capture the message list on the callback's thread (may be background).
                // Dispatch ALL @MainActor-isolated mutations to the main actor.
                let msgList = result?.list
                Task { @MainActor [weak self] in
                    if let msgs = msgList, let self {
                        let models = msgs.map { self.messageFromSdk($0) }
                        var window = self.messageWindows[convId] ?? []
                        for msg in models { self.upsertMessage(&window, message: msg) }
                        window.sort { a, b in
                            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
                            return a.messageId < b.messageId
                        }
                        self.messageWindows[convId] = window
                        self.notifyMessageListeners(conversationId: convId)
                    }
                    cont.resume()
                }
            }
        }
    }

    // MARK: - Subscription

    public func subscribeConversations(_ listener: @escaping ([Conversation]) -> Void) {
        conversationListeners.append(listener)
        // Immediately fire with current snapshot
        listener(conversations)
    }

    public func subscribeMessages(conversationId: String, listener: @escaping ([Message]) -> Void) {
        if messageWindowListeners[conversationId] == nil {
            messageWindowListeners[conversationId] = []
        }
        messageWindowListeners[conversationId]!.append(listener)
        listener(messageWindows[conversationId] ?? [])
    }

    public func removeMessageWindowListeners(conversationId: String) {
        messageWindowListeners.removeValue(forKey: conversationId)
    }

    // MARK: - Helpers

    private func notifyConversationListeners() {
        let snapshot = conversations
        for l in conversationListeners { l(snapshot) }
    }

    private func notifyMessageListeners(conversationId: String) {
        guard let listeners = messageWindowListeners[conversationId] else { return }
        let snapshot = messageWindows[conversationId] ?? []
        for l in listeners { l(snapshot) }
    }

    private func upsertMessage(_ window: inout [Message], message: Message) {
        // If the same serverId already exists, update it
        if let idx = window.firstIndex(where: { $0.messageId == message.messageId }) {
            window[idx] = message
            return
        }
        // If this server message was a localId message we tracked
        if let localId = message.localId,
           let idx = window.firstIndex(where: { $0.messageId == localId }) {
            window[idx] = message
            return
        }
        window.append(message)
    }

    // MARK: - SDK Model conversion

    public func messageFromSdk(_ sdkMsg: EMChatMessage) -> Message {
        let type: ConversationType = sdkMsg.chatType == .groupChat ? .group : .single
        let text: String? = (sdkMsg.body as? EMTextMessageBody)?.text
        let sdkStatus = sdkMsg.status
        let status: MessageStatus
        switch sdkStatus {
        case .pending, .delivering:
            status = .sending
        case .succeed:
            status = .sent
        case .failed:
            status = .failed
        @unknown default:
            status = .received
        }
        // Convert ext NSDictionary to [String: String]
        var extMap: [String: String]? = nil
        if let ext = sdkMsg.ext as? [String: Any], !ext.isEmpty {
            var m: [String: String] = [:]
            for (k, v) in ext { m[k] = "\(v)" }
            extMap = m
        }
        // Direction: received messages show as .received status even if status=succeed
        let finalStatus: MessageStatus
        if sdkMsg.direction == .receive {
            finalStatus = .received
        } else {
            finalStatus = status
        }
        return Message(
            messageId: sdkMsg.messageId,
            conversationId: sdkMsg.conversationId,
            conversationType: type,
            from: sdkMsg.from,
            to: sdkMsg.to,
            timestamp: sdkMsg.timestamp,
            text: text,
            status: finalStatus,
            ext: extMap
        )
    }
}

// MARK: - EMClientDelegate

extension SdkBridge: EMClientDelegate {
    nonisolated public func connectionStateDidChange(_ aConnectionState: EMConnectionState) {
        let state: ConnectionState
        switch aConnectionState {
        case .connected: state = .connected
        case .disconnected: state = .disconnected
        default: state = .connecting
        }
        // Task { @MainActor } marshals to the main actor from any thread,
        // regardless of whether the SDK called us on main or a background thread.
        Task { @MainActor [weak self] in
            self?.connectionChangedListeners.forEach { $0(state) }
        }
    }

    nonisolated public func tokenWillExpire(_ aErrorCode: EMErrorCode) {
        // kit emits authTokenWillExpire event (not wired in this spike)
    }

    nonisolated public func tokenDidExpire(_ aErrorCode: EMErrorCode) {
        // kit emits authTokenExpired event (not wired in this spike)
    }

    nonisolated public func onOfflineMessageSyncStart() { }

    nonisolated public func onOfflineMessageSyncFinish() {
        // After offline messages are delivered, reload conversation list
        Task { @MainActor [weak self] in
            await self?.loadConversationListFromSdk()
        }
    }

    nonisolated public func syncDataFinished(_ error: EMError?, type: EMDataSyncType) {
        if error == nil {
            Task { @MainActor [weak self] in
                await self?.loadConversationListFromSdk()
            }
        }
    }
}

// MARK: - EMChatManagerDelegate

extension SdkBridge: EMChatManagerDelegate {
    nonisolated public func messagesDidReceive(_ aMessages: [EMChatMessage]) {
        // Q2 answer: This fires ONLY for incoming messages (includeSendMessageInMessageListener defaults NO)
        // So own sent messages do NOT trigger this — no duplicates.
        Task { @MainActor [weak self] in
            guard let self else { return }
            for sdkMsg in aMessages {
                let msg = self.messageFromSdk(sdkMsg)
                let convId = msg.conversationId
                var windowWasOpen = false
                if var window = self.messageWindows[convId] {
                    windowWasOpen = true
                    self.upsertMessage(&window, message: msg)
                    window.sort { a, b in
                        if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
                        return a.messageId < b.messageId
                    }
                    self.messageWindows[convId] = window
                    self.notifyMessageListeners(conversationId: convId)
                }
                // Update conversation list
                await self.loadConversationListFromSdk()
                if windowWasOpen {
                    // Chat window is open in foreground: incoming messages count as read
                    // (docs/data-layer.md §5 — unread stays 0). Called AFTER the list reload
                    // so the in-memory unread count isn't overwritten back to non-zero.
                    try? await self.markConversationRead(conversationId: convId)
                }
            }
        }
    }

    nonisolated public func messageStatusDidChange(_ aMessage: EMChatMessage, error aError: EMError?) {
        // Q1 answer: messageId does NOT change — it stays the same local id.
        // The send completion callback returns the updated message with server-side id populated.
        // This delegate fires when sendMessage completion is nil, NOT used in our spike.
    }
}

// MARK: - EMConversationDelegate

extension SdkBridge: EMConversationDelegate {
    nonisolated public func conversationListDidUpdate(_ aConversationList: [EMConversation]) {
        Task { @MainActor [weak self] in
            await self?.loadConversationListFromSdk()
        }
    }
}
