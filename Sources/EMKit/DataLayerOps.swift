import Foundation
import HyphenateChat

// MARK: - Kit 一期数据层操作与插件装配

extension Kit {

    /// 初始化 Kit：注入配置、注册全量一期数据层操作、安装内置插件及宿主插件
    public func setup(config: KitConfig) {
        self.theme = config.theme
        self.userInfoProvider = config.userInfoProvider
        SdkBridge.shared.setup(config: config)
        registerDataLayerOps()

        // 按规范顺序加载：内置插件 → 宿主插件
        let builtins: [any EmPlugin] = [
            BuiltinCoreUIPlugin(),
            BuiltinLocationPlugin(),
            BuiltinCardPlugin(),
            BuiltinFilePlugin(),
            BuiltinMediaPlugin(),
            BuiltinVoicePlugin(),
        ]
        try? installPlugins(builtins)
        if !config.plugins.isEmpty {
            try? installPlugins(config.plugins)
        }
    }

    /// 严格版本 setup（若宿主插件冲突或缺少依赖直接抛出 `KitError`）
    public func setupStrict(config: KitConfig) throws {
        self.theme = config.theme
        self.userInfoProvider = config.userInfoProvider
        SdkBridge.shared.setup(config: config)
        registerDataLayerOps()

        let builtins: [any EmPlugin] = [
            BuiltinCoreUIPlugin(),
            BuiltinLocationPlugin(),
            BuiltinCardPlugin(),
            BuiltinFilePlugin(),
            BuiltinMediaPlugin(),
            BuiltinVoicePlugin(),
        ]
        try installPlugins(builtins)
        if !config.plugins.isEmpty {
            try installPlugins(config.plugins)
        }
    }

    /// 通过 `auth.login` 操作登录（支持被宿主拦截）
    public func login(userId: String) async throws {
        let ctx = makeInternalCtx(flowName: "auth.login", userId: userId)
        try await run(Ops.authLogin, AuthLoginInput(userId: userId), ctx: ctx)
    }

    /// 通过 `auth.logout` 操作登出
    public func logout() async throws {
        let ctx = makeInternalCtx(flowName: "auth.logout")
        try await run(Ops.authLogout, (), ctx: ctx)
    }

    /// 构造默认内部上下文
    public func makeInternalCtx(flowName: String = "op", groupId: String = "", userId: String = "") -> FlowContext {
        FlowContext(session: EmFlowSession(
            sessionId: UUID().uuidString,
            flowName: flowName,
            data: ContactAddData(groupId: groupId, userId: userId)
        ))
    }

    // MARK: - 注册全量一期数据层 Op

    private func registerDataLayerOps() {

        // MARK: Auth

        register(Ops.authLogin, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.login(userId: input.userId)
        }

        register(Ops.authLogout, ownerId: "kit") { _, _ in
            try await SdkBridge.shared.logout()
        }

        // MARK: Conversation

        register(Ops.conversationLoadList, ownerId: "kit") { _, _ in
            await SdkBridge.shared.loadConversationListFromSdk()
            let items = await MainActor.run { SdkBridge.shared.conversations }
            return ConversationLoadListOutput(items: items, nextCursor: nil)
        }

        register(Ops.conversationDelete, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.deleteConversation(
                conversationId: input.conversationId,
                deleteMessages: input.deleteMessages
            )
        }

        register(Ops.conversationClearMessages, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.clearConversationMessages(
                conversationId: input.conversationId,
                type: input.type
            )
        }

        register(Ops.conversationMarkRead, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.markConversationRead(conversationId: input.conversationId)
        }

        register(Ops.conversationSetPinned, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.setConversationPinned(
                conversationId: input.conversationId,
                isPinned: input.pinned
            )
        }

        register(Ops.conversationSetMuted, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.setConversationMuted(
                conversationId: input.conversationId,
                type: input.type,
                isMuted: input.muted
            )
        }

        // MARK: Message

        register(Ops.messageSend, ownerId: "kit") { input, _ in
            try await Self.doSendMessage(input: input)
        }

        register(Ops.messageResend, ownerId: "kit") { input, _ in
            let msg = try await SdkBridge.shared.resendSdkMessage(messageId: input.messageId)
            return MessageResendOutput(message: msg)
        }

        register(Ops.messageLoadHistory, ownerId: "kit") { input, _ in
            let limit = input.limit ?? 20
            if let beforeId = input.beforeMessageId {
                let messages = try await SdkBridge.shared.loadMoreHistory(
                    conversationId: input.conversationId,
                    type: input.type,
                    beforeMessageId: beforeId,
                    limit: limit
                )
                return MessageLoadHistoryOutput(items: messages)
            } else {
                let messages = try await SdkBridge.shared.openMessageWindow(
                    conversationId: input.conversationId,
                    type: input.type,
                    limit: limit
                )
                return MessageLoadHistoryOutput(items: messages)
            }
        }

        register(Ops.messageRecall, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.recallMessage(messageId: input.messageId)
        }

        register(Ops.messageDelete, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.deleteMessage(messageId: input.messageId)
        }

        register(Ops.messageSendReadAck, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.sendReadAck(
                conversationId: input.conversationId,
                messageId: input.messageId
            )
        }

        register(Ops.messageDownloadAttachment, ownerId: "kit") { input, _ in
            let localPath = try await SdkBridge.shared.downloadAttachment(messageId: input.messageId)
            return MessageDownloadAttachmentOutput(localPath: localPath)
        }

        // MARK: Contact

        register(Ops.contactLoadList, ownerId: "kit") { _, _ in
            let users = await MainActor.run { SdkBridge.shared.loadContactsFromLocal() }
            return ContactLoadListOutput(items: users)
        }

        register(Ops.contactSearchUser, ownerId: "kit") { input, _ in
            let keyword = input.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty else {
                return ContactSearchUserOutput(items: [])
            }
            if let provider = await MainActor.run(body: { Kit.shared.userInfoProvider }) {
                let fetched = await provider([keyword])
                if !fetched.isEmpty {
                    await MainActor.run { SdkBridge.shared.upsertUsers(fetched) }
                    return ContactSearchUserOutput(items: fetched)
                }
            }
            return ContactSearchUserOutput(items: [User(userId: keyword)])
        }

        register(Ops.contactSendRequest, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.sendContactRequest(userId: input.userId, reason: input.reason)
        }

        register(Ops.contactLoadRequests, ownerId: "kit") { _, _ in
            let items = await MainActor.run { SdkBridge.shared.contactRequests }
            return ContactLoadRequestsOutput(items: items)
        }

        register(Ops.contactAcceptRequest, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.acceptContactRequest(userId: input.userId)
        }

        register(Ops.contactDeclineRequest, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.declineContactRequest(userId: input.userId)
        }

        register(Ops.contactRemove, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.removeContact(userId: input.userId)
        }

        // MARK: Group

        register(Ops.groupLoadJoined, ownerId: "kit") { _, _ in
            let groups = await MainActor.run { SdkBridge.shared.loadJoinedGroupsFromLocal() }
            return GroupLoadJoinedOutput(items: groups, nextCursor: nil)
        }

        register(Ops.groupFetchInfo, ownerId: "kit") { input, _ in
            let group = try await SdkBridge.shared.fetchGroupInfo(groupId: input.groupId)
            return GroupFetchInfoOutput(group: group)
        }

        register(Ops.groupCreate, ownerId: "kit") { input, _ in
            let group = try await SdkBridge.shared.createGroup(
                name: input.name,
                description: input.description,
                memberIds: input.memberIds,
                allowMemberInvite: input.allowMemberInvite
            )
            return GroupCreateOutput(groupId: group.groupId)
        }

        register(Ops.groupUpdateInfo, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.updateGroupInfo(
                groupId: input.groupId,
                name: input.name,
                description: input.description,
                announcement: input.announcement
            )
        }

        register(Ops.groupLoadMembers, ownerId: "kit") { input, _ in
            let res = try await SdkBridge.shared.loadGroupMembers(
                groupId: input.groupId,
                cursor: input.cursor,
                limit: 50
            )
            return GroupLoadMembersOutput(items: res.items, nextCursor: res.nextCursor)
        }

        register(Ops.groupAddMembers, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.addGroupMembers(groupId: input.groupId, userIds: input.userIds)
        }

        register(Ops.groupRemoveMembers, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.removeGroupMembers(groupId: input.groupId, userIds: input.userIds)
        }

        register(Ops.groupSetAdmin, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.setGroupAdmin(
                groupId: input.groupId,
                userId: input.userId,
                isAdmin: input.admin
            )
        }

        register(Ops.groupLeave, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.leaveGroup(groupId: input.groupId)
        }

        register(Ops.groupDestroy, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.destroyGroup(groupId: input.groupId)
        }

        register(Ops.groupTransferOwner, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.transferGroupOwner(
                groupId: input.groupId,
                newOwnerId: input.newOwnerId
            )
        }
    }

    // MARK: - 统一消息发送执行器

    /// 发送全类型消息（自动经过 beforeSend 中间件、写入发送中占位、调用 SDK 并幂等替换）
    static func doSendMessage(input: MessageSendInput) async throws -> MessageSendOutput {
        // 1. 运行发送前中间件管道
        guard let msg = try await Kit.shared.applyBeforeSendMiddlewares(input.message) else {
            throw KitError.cancelled
        }

        let conversationId = msg.conversationId
        let localId = msg.localId.isEmpty ? msg.messageId : msg.localId
        let type = msg.conversationType
        let from = await MainActor.run { SdkBridge.shared.currentUserId ?? msg.from }
        let to = msg.to
        let ext = msg.ext

        // 2. 插入发送中本地占位消息
        await MainActor.run {
            var sendingMsg = msg
            sendingMsg.status = .sending
            sendingMsg.direction = .send
            SdkBridge.shared.insertSendingMessage(sendingMsg)
        }

        // 3. 构建 SDK 消息体并发送
        do {
            let body = try await MainActor.run { try SdkBridge.shared.buildSdkMessageBody(from: msg) }
            let (sent, _) = try await SdkBridge.shared.sendSdkMessage(
                conversationId: conversationId,
                from: from,
                to: to,
                body: body,
                ext: ext,
                type: type,
                trackingId: msg.localId
            )

            // 4. 构造服务端确认消息并保留拦截器修改后的 ext
            var confirmed = await MainActor.run { SdkBridge.shared.messageFromSdk(sent) }
            confirmed.localId = localId
            confirmed.ext = ext

            // 5. 替换本地占位消息
            await MainActor.run {
                SdkBridge.shared.replaceLocalWithServer(localId: localId, serverMessage: confirmed)
            }

            // 6. 异步刷新会话列表
            Task { @MainActor in
                await SdkBridge.shared.loadConversationListFromSdk()
            }

            return MessageSendOutput(message: confirmed)
        } catch {
            await MainActor.run {
                SdkBridge.shared.updateMessageStatus(
                    messageId: localId,
                    conversationId: conversationId,
                    newStatus: .failed
                )
            }
            throw error
        }
    }
}
