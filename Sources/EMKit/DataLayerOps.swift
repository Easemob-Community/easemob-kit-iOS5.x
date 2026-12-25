import Foundation
import HyphenateChat

// MARK: - Kit 一期数据层操作与插件装配

extension Kit {

    /// 初始化 Kit：注入配置、注册全量一期数据层操作、安装内置插件及宿主插件
    public func setup(config: KitConfig) {
        self.theme = config.theme
        self.userInfoProvider = config.userInfoProvider
        self.messageMenuStyle = config.messageMenuStyle
        self.messageMenuPresenter = config.messageMenuPresenter
        SdkBridge.shared.setup(config: config)
        registerDataLayerOps()

        // 按规范顺序加载：一期内置插件 + 二期内置插件 → 宿主插件
        let builtins: [any EmPlugin] = [
            BuiltinCoreUIPlugin(),
            BuiltinLocationPlugin(),
            BuiltinCardPlugin(),
            BuiltinFilePlugin(),
            BuiltinMediaPlugin(),
            BuiltinVoicePlugin(),
            BuiltinQuotePlugin(),
            BuiltinEditPlugin(),
            BuiltinPinPlugin(),
            BuiltinForwardPlugin(),
            BuiltinReportPlugin(),
            EMKitNoticePlugin(),
            EMKitMentionPlugin(),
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
        self.messageMenuStyle = config.messageMenuStyle
        self.messageMenuPresenter = config.messageMenuPresenter
        SdkBridge.shared.setup(config: config)
        registerDataLayerOps()

        let builtins: [any EmPlugin] = [
            BuiltinCoreUIPlugin(),
            BuiltinLocationPlugin(),
            BuiltinCardPlugin(),
            BuiltinFilePlugin(),
            BuiltinMediaPlugin(),
            BuiltinVoicePlugin(),
            BuiltinQuotePlugin(),
            BuiltinEditPlugin(),
            BuiltinPinPlugin(),
            BuiltinForwardPlugin(),
            BuiltinReportPlugin(),
            EMKitNoticePlugin(),
            EMKitMentionPlugin(),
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

        // MARK: Phase 4 群消息已读回执 Ops

        register(Ops.messageSendGroupReadAck, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.sendGroupReadAck(
                conversationId: input.groupId,
                messageId: input.messageId,
                content: input.content
            )
        }

        register(Ops.messageFetchGroupReadAcks, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.fetchGroupReadAcks(
                groupId: input.groupId,
                messageId: input.messageId,
                cursor: input.cursor,
                limit: input.pageSize
            )
        }

        // MARK: Phase 4 在线状态 Presence Ops（按需调用，不安装插件时零触发）

        register(Ops.presenceSubscribe, ownerId: "kit") { input, _ in
            let statuses = try await SdkBridge.shared.subscribePresence(
                userIds: input.userIds,
                expirySeconds: input.expirySeconds
            )
            return PresenceSubscribeOutput(statuses: statuses)
        }

        register(Ops.presenceUnsubscribe, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.unsubscribePresence(userIds: input.userIds)
        }

        register(Ops.presenceFetchStatus, ownerId: "kit") { input, _ in
            let statuses = try await SdkBridge.shared.fetchPresenceStatus(userIds: input.userIds)
            return PresenceFetchStatusOutput(statuses: statuses)
        }

        register(Ops.presencePublish, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.publishPresence(statusDescription: input.description)
        }

        register(Ops.messageDownloadAttachment, ownerId: "kit") { input, _ in
            let localPath = try await SdkBridge.shared.downloadAttachment(messageId: input.messageId)
            return MessageDownloadAttachmentOutput(localPath: localPath)
        }

        register(Ops.messageInsertNotice, ownerId: "kit") { input, _ in
            // 写入系统灰条消息到内存数据层，并在 SDK 已登录时尝试本地落库
            let msg = await MainActor.run {
                SdkBridge.shared.insertNoticeMessage(
                    conversationId: input.conversationId,
                    conversationType: input.conversationType,
                    notice: input.notice,
                    timestamp: input.timestamp
                )
            }
            return MessageInsertNoticeOutput(message: msg)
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

        // MARK: Phase 2 Message Ops（编辑、置顶、转发/合并转发、举报、表情回应、翻译）

        register(Ops.messageEdit, ownerId: "kit") { input, _ in
            let msg = try await SdkBridge.shared.editMessage(messageId: input.messageId, text: input.text)
            return MessageEditOutput(message: msg)
        }

        register(Ops.messagePin, ownerId: "kit") { input, _ in
            let info = try await SdkBridge.shared.pinMessage(messageId: input.messageId)
            return MessagePinOutput(info: info)
        }

        register(Ops.messageUnpin, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.unpinMessage(messageId: input.messageId)
        }

        register(Ops.messageLoadPinned, ownerId: "kit") { input, _ in
            let items = try await SdkBridge.shared.loadPinnedMessages(conversationId: input.conversationId)
            return MessageLoadPinnedOutput(items: items)
        }

        register(Ops.messageForward, ownerId: "kit") { input, _ in
            let msgs = try await SdkBridge.shared.forwardMessages(
                messageIds: input.messageIds,
                targets: input.targets
            )
            return MessageForwardOutput(messages: msgs)
        }

        register(Ops.messageForwardCombine, ownerId: "kit") { input, _ in
            let msgs = try await SdkBridge.shared.forwardCombineMessages(
                messageIds: input.messageIds,
                targets: input.targets,
                title: input.title,
                summary: input.summary,
                compatibleText: input.compatibleText
            )
            return MessageForwardCombineOutput(messages: msgs)
        }

        register(Ops.messageDownloadCombine, ownerId: "kit") { input, _ in
            let msgs = try await SdkBridge.shared.downloadCombineMessage(messageId: input.messageId)
            return MessageDownloadCombineOutput(messages: msgs)
        }

        // 环信 5.x 客户端 SDK 已明确不再支持消息举报：默认实现仅派发 feedback 提示宿主使用 override(Ops.messageReport) 对接业务 AppServer
        register(Ops.messageReport, ownerId: "kit") { _, _ in
            // 在主线程派发 feedback 事件，引导宿主通过 override(Ops.messageReport) 接入自有 AppServer 举报接口
            await MainActor.run {
                Kit.shared.emitEvent(
                    EventNames.feedback,
                    payload: FeedbackPayload(
                        kind: "info",
                        messageKey: "message.report.requiresAppServerOverride"
                    )
                )
            }
        }

        register(Ops.messageReactionAdd, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.addReaction(messageId: input.messageId, reaction: input.reaction)
        }

        register(Ops.messageReactionRemove, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.removeReaction(messageId: input.messageId, reaction: input.reaction)
        }

        register(Ops.messageReactionList, ownerId: "kit") { input, _ in
            let items = try await SdkBridge.shared.fetchReactionList(
                messageIds: input.messageIds,
                type: input.type,
                groupId: input.groupId
            )
            return MessageReactionListOutput(items: items)
        }

        register(Ops.messageReactionDetail, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.fetchReactionDetail(
                messageId: input.messageId,
                reaction: input.reaction,
                cursor: input.cursor,
                limit: input.limit
            )
        }

        register(Ops.messageTranslate, ownerId: "kit") { input, _ in
            let result = try await SdkBridge.shared.translateMessage(
                messageId: input.messageId,
                targetLanguages: input.targetLanguages
            )
            return MessageTranslateOutput(result: result)
        }

        // MARK: Phase 2 Thread Ops（群话题）

        register(Ops.threadCreate, ownerId: "kit") { input, _ in
            let info = try await SdkBridge.shared.createThread(
                groupId: input.groupId,
                messageId: input.messageId,
                name: input.name
            )
            return ThreadCreateOutput(thread: info)
        }

        register(Ops.threadLoadList, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.loadThreads(
                groupId: input.groupId,
                cursor: input.cursor,
                limit: input.limit
            )
        }

        register(Ops.threadFetchDetail, ownerId: "kit") { input, _ in
            let info = try await SdkBridge.shared.fetchThreadDetail(threadId: input.threadId)
            return ThreadFetchDetailOutput(thread: info)
        }

        register(Ops.threadUpdateName, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.updateThreadName(threadId: input.threadId, name: input.name)
        }

        register(Ops.threadLeave, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.leaveThread(threadId: input.threadId)
        }

        register(Ops.threadDestroy, ownerId: "kit") { input, _ in
            try await SdkBridge.shared.destroyThread(threadId: input.threadId)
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
                trackingId: msg.localId,
                isNeedReadReceipt: msg.isNeedGroupAck == true
            )

            // 4. 构造服务端确认消息并保留拦截器修改后的 ext 与群已读标记
            var confirmed = await MainActor.run { SdkBridge.shared.messageFromSdk(sent) }
            confirmed.localId = localId
            confirmed.ext = ext
            if msg.isNeedGroupAck == true {
                confirmed.isNeedGroupAck = true
            }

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
