import Foundation
import HyphenateChat

// MARK: - Kit extension for data-layer ops

extension Kit {

    /// Setup: attach SdkBridge config. Call after SDK init, before login.
    public func setup(config: KitConfig) {
        SdkBridge.shared.setup(config: config)
        registerDataLayerOps()
    }

    /// Login via tokenProvider
    public func login(userId: String) async throws {
        let ctx = FlowContext(session: EmFlowSession(sessionId: UUID().uuidString, flowName: "auth.login", data: ContactAddData(groupId: "", userId: userId)))
        try await run(Ops.authLogin, AuthLoginInput(userId: userId), ctx: ctx)
    }

    /// Logout via SDK
    public func logout() async throws {
        let ctx = FlowContext(session: EmFlowSession(sessionId: UUID().uuidString, flowName: "auth.logout", data: ContactAddData(groupId: "", userId: "")))
        try await run(Ops.authLogout, (), ctx: ctx)
    }

    // MARK: - Register data-layer ops

    private func registerDataLayerOps() {

        // auth.login
        register(Ops.authLogin) { input, _ in
            try await SdkBridge.shared.login(userId: input.userId)
        }

        // auth.logout
        register(Ops.authLogout) { _, _ in
            try await SdkBridge.shared.logout()
        }

        // conversation.loadList
        register(Ops.conversationLoadList) { _, _ in
            await SdkBridge.shared.loadConversationListFromSdk()
            let items = await MainActor.run { SdkBridge.shared.conversations }
            return ConversationLoadListOutput(items: items, nextCursor: nil)
        }

        // conversation.markRead
        register(Ops.conversationMarkRead) { input, _ in
            try await SdkBridge.shared.markConversationRead(conversationId: input.conversationId)
        }

        // message.send
        register(Ops.messageSend) { input, _ in
            try await Self.doSendMessage(input: input)
        }

        // message.loadHistory
        register(Ops.messageLoadHistory) { input, _ in
            if let beforeId = input.beforeMessageId {
                let messages = try await SdkBridge.shared.loadMoreHistory(
                    conversationId: input.conversationId,
                    type: input.type,
                    beforeMessageId: beforeId,
                    limit: input.limit
                )
                return MessageLoadHistoryOutput(items: messages)
            } else {
                let messages = try await SdkBridge.shared.openMessageWindow(
                    conversationId: input.conversationId,
                    type: input.type
                )
                return MessageLoadHistoryOutput(items: messages)
            }
        }

        // message.sendReadAck
        register(Ops.messageSendReadAck) { input, _ in
            try await SdkBridge.shared.sendReadAck(conversationId: input.conversationId, messageId: input.messageId)
        }
    }

    /// Static helper for message send
    static func doSendMessage(input: MessageSendInput) async throws -> MessageSendOutput {
        let msg = input.message
        let conversationId = msg.conversationId
        let localId = msg.messageId
        let type = msg.conversationType
        let from = await MainActor.run { SdkBridge.shared.currentUserId ?? msg.from }
        let to = msg.to
        let ext = msg.ext

        // 1. Insert sending local message
        await MainActor.run {
            var sendingMsg = msg
            sendingMsg.status = .sending
            SdkBridge.shared.insertSendingMessage(sendingMsg)
        }

        // 2. Send via SDK
        let body = EMTextMessageBody(text: msg.text ?? "")
        do {
            let (sent, _) = try await SdkBridge.shared.sendSdkMessage(
                conversationId: conversationId,
                from: from,
                to: to,
                body: body,
                ext: ext,
                type: type
            )

            // 3. Build confirmed message, keeping ext from input (interceptor may have modified it)
            var confirmedWithAlias = await MainActor.run { SdkBridge.shared.messageFromSdk(sent) }
            confirmedWithAlias.localId = localId
            confirmedWithAlias.ext = ext  // preserve ext set by interceptor

            // 4. Replace local id with server id in window
            await MainActor.run {
                SdkBridge.shared.replaceLocalWithServer(localId: localId, serverMessage: confirmedWithAlias)
            }

            // 5. Refresh conversation list (fire-and-forget is fine here)
            Task { @MainActor in
                await SdkBridge.shared.loadConversationListFromSdk()
            }

            return MessageSendOutput(message: confirmedWithAlias)
        } catch {
            await MainActor.run {
                SdkBridge.shared.updateMessageStatus(messageId: localId, conversationId: conversationId, newStatus: .failed)
            }
            throw error
        }
    }
}
