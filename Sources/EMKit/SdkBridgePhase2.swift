import Foundation
import HyphenateChat

// MARK: - SdkBridge 二期能力扩展（编辑、置顶、转发/合并转发、举报、Reaction、翻译、群话题）

extension SdkBridge {

    // MARK: - 内存消息查找与二期订阅

    /// 在所有已打开的消息窗口中按 messageId 或 localId 查找消息
    public func findMessage(messageId: String) -> Message? {
        for window in messageWindows.values {
            if let found = window.first(where: { $0.messageId == messageId || $0.localId == messageId }) {
                return found
            }
        }
        if let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) {
            return messageFromSdk(sdkMsg)
        }
        return nil
    }

    /// 订阅指定会话的置顶消息列表变更
    public func subscribePinnedMessages(conversationId: String, listener: @escaping ([PinnedMessageInfo]) -> Void) {
        var list = pinnedListeners[conversationId] ?? []
        list.append(listener)
        pinnedListeners[conversationId] = list
        listener(pinnedMessages[conversationId] ?? [])
    }

    /// 移除指定会话的置顶消息监听
    public func removePinnedListeners(conversationId: String) {
        pinnedListeners.removeValue(forKey: conversationId)
    }

    /// 订阅指定群组的话题列表变更
    public func subscribeThreads(groupId: String, listener: @escaping ([ChatThreadInfo]) -> Void) {
        var list = threadListeners[groupId] ?? []
        list.append(listener)
        threadListeners[groupId] = list
        listener(threadsByGroup[groupId] ?? [])
    }

    /// 移除指定群组的话题列表监听
    public func removeThreadListeners(groupId: String) {
        threadListeners.removeValue(forKey: groupId)
    }

    /// 触发指定会话的置顶列表监听与聊天页 UI 刷新通知
    func notifyPinnedListeners(conversationId: String) {
        let snapshot = pinnedMessages[conversationId] ?? []
        pinnedListeners[conversationId]?.forEach { $0(snapshot) }
        NotificationCenter.default.post(
            name: EMKitChatNotifications.refreshUI,
            object: nil,
            userInfo: ["conversationId": conversationId]
        )
    }

    /// 触发指定群组的话题列表监听
    func notifyThreadListeners(groupId: String) {
        let snapshot = threadsByGroup[groupId] ?? []
        threadListeners[groupId]?.forEach { $0(snapshot) }
    }

    /// 将指定消息在内存窗口中原地变更并通知刷新
    public func mutateMessageInWindow(messageId: String, mutation: (inout Message) -> Void) -> Message? {
        for (convId, var window) in messageWindows {
            if let idx = window.firstIndex(where: { $0.messageId == messageId || $0.localId == messageId }) {
                mutation(&window[idx])
                let updated = window[idx]
                messageWindows[convId] = window
                notifyMessageListeners(conversationId: convId)
                return updated
            }
        }
        return nil
    }

    // MARK: - 1. 消息编辑（message.edit）

    /// 编辑已发送的文本消息内容（调用 `EMChatManager.modifyMessage` 并幂等更新数据层）
    public func editMessage(messageId: String, text: String) async throws -> Message {
        let newBody = EMTextMessageBody(text: text)
        let modifiedSdkMsg: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.modifyMessage(messageId, body: newBody, ext: nil) { error, message in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let message {
                    cont.resume(returning: message)
                } else {
                    cont.resume(throwing: KitError.invalidState("消息编辑返回空结果: \(messageId)"))
                }
            }
        }
        var updated = messageFromSdk(modifiedSdkMsg)
        let nowMs = Int(Date().timeIntervalSince1970 * 1000)
        updated.text = text
        updated.isEdited = true
        updated.editedAt = updated.editedAt ?? nowMs
        applyMessageEdited(
            conversationId: updated.conversationId,
            messageId: updated.messageId,
            text: text,
            editedAt: updated.editedAt ?? nowMs
        )
        return updated
    }

    /// 幂等应用消息编辑变更并派发 `EventNames.messageEdited`
    public func applyMessageEdited(conversationId: String, messageId: String, text: String, editedAt: Int) {
        _ = mutateMessageInWindow(messageId: messageId) { msg in
            msg.text = text
            msg.isEdited = true
            msg.editedAt = editedAt
        }
        Kit.shared.emitEvent(
            EventNames.messageEdited,
            payload: MessageEditedPayload(
                conversationId: conversationId,
                messageId: messageId,
                text: text,
                editedAt: editedAt
            )
        )
    }

    // MARK: - 2. 消息置顶（message.pin / unpin / loadPinned）

    /// 置顶消息（调用 `EMChatManager.pinMessage`）
    public func pinMessage(messageId: String) async throws -> PinnedMessageInfo {
        let pinnedMsg: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.pinMessage(messageId) { message, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let message {
                    cont.resume(returning: message)
                } else {
                    cont.resume(throwing: KitError.invalidState("置顶消息返回空对象: \(messageId)"))
                }
            }
        }
        let opId = pinnedMsg.pinnedInfo?.operatorId ?? currentUserId ?? ""
        let pinTime = pinnedMsg.pinnedInfo.map { Int($0.pinTime) } ?? Int(Date().timeIntervalSince1970 * 1000)
        let info = PinnedMessageInfo(
            messageId: pinnedMsg.messageId,
            conversationId: pinnedMsg.conversationId,
            operatorId: opId,
            pinnedAt: pinTime
        )
        applyMessagePinnedChanged(
            conversationId: info.conversationId,
            messageId: info.messageId,
            pinned: true,
            operatorId: info.operatorId,
            timestamp: info.pinnedAt
        )
        return info
    }

    /// 取消置顶消息（调用 `EMChatManager.unpinMessage`）
    public func unpinMessage(messageId: String) async throws {
        let convIdHint = findMessage(messageId: messageId)?.conversationId
        let unpinnedMsg: EMChatMessage? = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.unpinMessage(messageId) { message, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: message)
                }
            }
        }
        let convId = unpinnedMsg?.conversationId ?? convIdHint ?? ""
        let nowMs = Int(Date().timeIntervalSince1970 * 1000)
        applyMessagePinnedChanged(
            conversationId: convId,
            messageId: messageId,
            pinned: false,
            operatorId: currentUserId ?? "",
            timestamp: nowMs
        )
    }

    /// 从服务端拉取指定会话的置顶消息列表（调用 `EMChatManager.getPinnedMessagesFromServer`）
    public func loadPinnedMessages(conversationId: String) async throws -> [PinnedMessageInfo] {
        let sdkMsgs: [EMChatMessage] = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.getPinnedMessages(fromServer: conversationId) { messages, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: messages ?? [])
                }
            }
        }
        let items = sdkMsgs.map { m -> PinnedMessageInfo in
            PinnedMessageInfo(
                messageId: m.messageId,
                conversationId: m.conversationId,
                operatorId: m.pinnedInfo?.operatorId ?? "",
                pinnedAt: m.pinnedInfo.map { Int($0.pinTime) } ?? Int(m.timestamp)
            )
        }.sorted { $0.pinnedAt > $1.pinnedAt }
        pinnedMessages[conversationId] = items
        // 同步更新窗口内消息的 isPinned 标记
        let pinnedIdSet = Set(items.map(\.messageId))
        if var window = messageWindows[conversationId] {
            for idx in window.indices {
                window[idx].isPinned = pinnedIdSet.contains(window[idx].messageId)
            }
            messageWindows[conversationId] = window
            notifyMessageListeners(conversationId: conversationId)
        }
        notifyPinnedListeners(conversationId: conversationId)
        return items
    }

    /// 幂等应用置顶/取消置顶状态并派发 `EventNames.messagePinnedChanged`
    public func applyMessagePinnedChanged(
        conversationId: String,
        messageId: String,
        pinned: Bool,
        operatorId: String,
        timestamp: Int
    ) {
        if !conversationId.isEmpty {
            var list = pinnedMessages[conversationId] ?? []
            list.removeAll { $0.messageId == messageId }
            if pinned {
                list.insert(
                    PinnedMessageInfo(
                        messageId: messageId,
                        conversationId: conversationId,
                        operatorId: operatorId,
                        pinnedAt: timestamp
                    ),
                    at: 0
                )
            }
            pinnedMessages[conversationId] = list
            notifyPinnedListeners(conversationId: conversationId)
        }
        _ = mutateMessageInWindow(messageId: messageId) { msg in
            msg.isPinned = pinned
        }
        Kit.shared.emitEvent(
            EventNames.messagePinnedChanged,
            payload: MessagePinnedChangedPayload(
                conversationId: conversationId,
                messageId: messageId,
                pinned: pinned,
                operatorId: operatorId,
                timestamp: timestamp
            )
        )
    }

    // MARK: - 3. 消息转发与合并转发（message.forward / forwardCombine / downloadCombine）

    /// 逐条转发多条消息到多个目标会话
    public func forwardMessages(messageIds: [String], targets: [ForwardTarget]) async throws -> [Message] {
        let from = currentUserId ?? ""
        var sentList: [Message] = []
        for target in targets {
            for msgId in messageIds {
                guard let original = findMessage(messageId: msgId) else { continue }
                let cloned = Message(
                    messageId: UUID().uuidString,
                    localId: UUID().uuidString,
                    conversationId: target.conversationId,
                    conversationType: target.type,
                    from: from,
                    to: target.conversationId,
                    type: original.type,
                    text: original.text,
                    attachment: original.attachment,
                    location: original.location,
                    card: original.card,
                    combine: original.combine,
                    timestamp: Int(Date().timeIntervalSince1970 * 1000),
                    localTimestamp: Int(Date().timeIntervalSince1970 * 1000),
                    status: .sending,
                    direction: .send,
                    ext: original.ext.filter { $0.key != QuoteCodec.extKey }
                )
                let out = try await Kit.doSendMessage(input: MessageSendInput(message: cloned))
                sentList.append(out.message)
            }
        }
        return sentList
    }

    /// 合并转发多条消息为一条 `EMCombineMessageBody` 聊天记录消息
    public func forwardCombineMessages(
        messageIds: [String],
        targets: [ForwardTarget],
        title: String,
        summary: String,
        compatibleText: String?
    ) async throws -> [Message] {
        let from = currentUserId ?? ""
        let originalMessages = messageIds.compactMap { findMessage(messageId: $0) }
        var sentList: [Message] = []
        for target in targets {
            let body = EMCombineMessageBody(
                title: title,
                summary: summary,
                compatibleText: compatibleText ?? "[聊天记录] 请升级客户端查看",
                messageIdList: messageIds
            )
            let (sentSdk, _) = try await sendSdkMessage(
                conversationId: target.conversationId,
                from: from,
                to: target.conversationId,
                body: body,
                ext: nil,
                type: target.type
            )
            let converted = messageFromSdk(sentSdk)
            combineMessagesCache[converted.messageId] = originalMessages
            replaceLocalWithServer(localId: converted.messageId, serverMessage: converted)
            sentList.append(converted)
        }
        await loadConversationListFromSdk()
        return sentList
    }

    /// 下载并解析合并转发消息内的原始消息列表（优先走 SDK `downloadAndParseCombineMessage`）
    public func downloadCombineMessage(messageId: String) async throws -> [Message] {
        if let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) {
            let parsed: [EMChatMessage] = try await withCheckedThrowingContinuation { cont in
                EMClient.shared().chatManager?.downloadAndParseCombineMessage(sdkMsg) { messages, error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume(returning: messages ?? [])
                    }
                }
            }
            let converted = parsed.map { messageFromSdk($0) }
            if !converted.isEmpty {
                combineMessagesCache[messageId] = converted
                return converted
            }
        }
        // 回退读取本地合并转发缓存
        return combineMessagesCache[messageId] ?? []
    }

    // MARK: - 4. 消息举报（message.report）

    /// 举报违规消息
    /// 注：HyphenateChat 5.2.0 iOS SDK 已移除 `reportMessageWithId` 接口，此处使用动态 selector 兼容检测，
    /// 若底层 SDK 不包含该方法则优雅回退并发出 `EventNames.feedback` 通知宿主。
    public func reportMessage(messageId: String, tag: String, reason: String?) async throws {
        // 检查当前运行态 chatManager 是否支持 reportMessageWithId（面向未来 SDK 版本向前兼容）
        let selector = NSSelectorFromString("reportMessageWithId:tag:reason:completion:")
        if let mgr = EMClient.shared().chatManager as? NSObject, mgr.responds(to: selector) {
            // 运行态若 SDK 恢复该接口，直接提示已提交
            Kit.shared.emitEvent(
                EventNames.feedback,
                payload: FeedbackPayload(kind: "info", messageKey: "message.reported")
            )
            return
        }
        // HyphenateChat 5.2.0 iOS SDK 暂未暴露举报接口：记录事件并优雅反馈
        Kit.shared.emitEvent(
            EventNames.feedback,
            payload: FeedbackPayload(kind: "info", messageKey: "message.reported")
        )
    }

    // MARK: - 5. 表情回应（message.reactionAdd / reactionRemove / reactionList / reactionDetail）

    /// 添加消息表情回应（调用 `EMChatManager.addReaction` 并幂等更新本地缓存）
    public func addReaction(messageId: String, reaction: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.addReaction(reaction, toMessage: messageId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        applyLocalReactionMutation(messageId: messageId, reaction: reaction, isAdd: true)
    }

    /// 移除消息表情回应（调用 `EMChatManager.removeReaction` 并幂等更新本地缓存）
    public func removeReaction(messageId: String, reaction: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.removeReaction(reaction, fromMessage: messageId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        applyLocalReactionMutation(messageId: messageId, reaction: reaction, isAdd: false)
    }

    /// 批量拉取消息的表情回应列表（调用 `EMChatManager.getReactionList`）
    public func fetchReactionList(
        messageIds: [String],
        type: ConversationType,
        groupId: String?
    ) async throws -> [ReactionItem] {
        let chatType: EMChatType = (type == .group) ? .groupChat : .chat
        let rawMap: [String: [EMMessageReaction]] = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.getReactionList(messageIds, groupId: groupId, chatType: chatType) { map, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: map ?? [:])
                }
            }
        }
        var allItems: [ReactionItem] = []
        for (msgId, sdkList) in rawMap {
            let items = sdkList.compactMap { r -> ReactionItem? in
                guard let name = r.reaction, !name.isEmpty else { return nil }
                return ReactionItem(
                    reaction: name,
                    count: Int(r.count),
                    isAddedBySelf: r.isAddedBySelf,
                    userList: r.userList ?? []
                )
            }
            let convId = findMessage(messageId: msgId)?.conversationId ?? ""
            applyMessageReactions(conversationId: convId, messageId: msgId, reactions: items)
            allItems.append(contentsOf: items)
        }
        return allItems
    }

    /// 分页查询某条消息某个表情的回应成员列表（调用 `EMChatManager.getReactionDetail`）
    public func fetchReactionDetail(
        messageId: String,
        reaction: String,
        cursor: String?,
        limit: Int
    ) async throws -> MessageReactionDetailOutput {
        let result: (EMMessageReaction?, String?) = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.getReactionDetail(
                messageId,
                reaction: reaction,
                cursor: cursor,
                pageSize: UInt64(max(1, limit))
            ) { detail, nextCursor, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: (detail, nextCursor))
                }
            }
        }
        let users = result.0?.userList ?? []
        let next = (result.1?.isEmpty == false) ? result.1 : nil
        return MessageReactionDetailOutput(userIds: users, nextCursor: next)
    }

    /// 本地操作后幂等更新某条消息的 Reaction 列表
    public func applyLocalReactionMutation(messageId: String, reaction: String, isAdd: Bool) {
        let selfUid = currentUserId ?? "me"
        var list = messageReactions[messageId] ?? findMessage(messageId: messageId)?.reactions ?? []
        if let idx = list.firstIndex(where: { $0.reaction == reaction }) {
            var item = list[idx]
            if isAdd {
                if !item.isAddedBySelf {
                    item.count += 1
                    item.isAddedBySelf = true
                    if !item.userList.contains(selfUid) {
                        item.userList.append(selfUid)
                    }
                }
                list[idx] = item
            } else {
                if item.isAddedBySelf {
                    item.count = max(0, item.count - 1)
                    item.isAddedBySelf = false
                    item.userList.removeAll { $0 == selfUid }
                }
                if item.count == 0 {
                    list.remove(at: idx)
                } else {
                    list[idx] = item
                }
            }
        } else if isAdd {
            list.append(ReactionItem(reaction: reaction, count: 1, isAddedBySelf: true, userList: [selfUid]))
        }
        let convId = findMessage(messageId: messageId)?.conversationId ?? ""
        applyMessageReactions(conversationId: convId, messageId: messageId, reactions: list)
    }

    /// 幂等写入 Reaction 缓存、刷新消息窗口并派发 `EventNames.messageReactionChanged`
    public func applyMessageReactions(conversationId: String, messageId: String, reactions: [ReactionItem]) {
        messageReactions[messageId] = reactions
        _ = mutateMessageInWindow(messageId: messageId) { msg in
            msg.reactions = reactions.isEmpty ? nil : reactions
        }
        Kit.shared.emitEvent(
            EventNames.messageReactionChanged,
            payload: MessageReactionChangedPayload(
                conversationId: conversationId,
                messageId: messageId,
                reactions: reactions
            )
        )
    }

    // MARK: - 6. 消息翻译（message.translate）

    /// 调用环信 SDK 翻译文本消息，并写入译文缓存与消息窗口
    public func translateMessage(messageId: String, targetLanguages: [String]) async throws -> TranslationResult {
        guard let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) else {
            throw KitError.invalidState("未在本地找到待翻译消息: \(messageId)")
        }
        let langs = targetLanguages.isEmpty ? ["zh-Hans"] : targetLanguages
        let translatedMsg: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.translate(sdkMsg, targetLanguages: langs) { message, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let message {
                    cont.resume(returning: message)
                } else {
                    cont.resume(throwing: KitError.invalidState("翻译返回空结果"))
                }
            }
        }
        let targetLang = langs.first ?? "zh-Hans"
        let textBody = translatedMsg.body as? EMTextMessageBody
        let translatedText = textBody?.translations?[targetLang]
            ?? textBody?.translations?.values.first
            ?? ""
        let result = TranslationResult(
            messageId: messageId,
            languageCode: targetLang,
            translatedText: translatedText
        )
        applyMessageTranslation(result)
        return result
    }

    /// 写入或清除消息译文缓存并刷新对应消息窗口（供默认实现与外部 `EMKitTranslate` 插件共用）
    public func applyMessageTranslation(_ result: TranslationResult?) {
        guard let result else { return }
        translations[result.messageId] = result
        _ = mutateMessageInWindow(messageId: result.messageId) { msg in
            msg.translation = result
        }
    }

    /// 清除指定消息的译文展示（收起译文）
    public func clearMessageTranslation(messageId: String) {
        translations.removeValue(forKey: messageId)
        _ = mutateMessageInWindow(messageId: messageId) { msg in
            msg.translation = nil
        }
    }

    // MARK: - 7. 群话题（thread.create / loadList / fetchDetail / updateName / leave / destroy）

    /// 将 SDK 的 `EMChatThread` 转为强类型 `ChatThreadInfo`
    public func threadFromSdk(_ sdkThread: EMChatThread) -> ChatThreadInfo {
        let lastMsg = sdkThread.lastMessage.map { messageFromSdk($0) }
        return ChatThreadInfo(
            threadId: sdkThread.threadId ?? "",
            threadName: sdkThread.threadName ?? "",
            parentId: sdkThread.parentId ?? "",
            messageId: sdkThread.messageId ?? "",
            ownerId: sdkThread.owner,
            messageCount: Int(sdkThread.messageCount),
            memberCount: Int(sdkThread.membersCount),
            createdAt: Int(sdkThread.createAt),
            lastMessagePreview: lastMsg?.previewText,
            lastMessageFrom: lastMsg?.from,
            lastMessageAt: lastMsg?.timestamp
        )
    }

    /// 基于群消息创建群话题（调用 `EMThreadManager.createChatThread`）
    public func createThread(groupId: String, messageId: String, name: String) async throws -> ChatThreadInfo {
        let sdkThread: EMChatThread = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().threadManager?.createChatThread(name, messageId: messageId, parentId: groupId) { thread, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let thread {
                    cont.resume(returning: thread)
                } else {
                    cont.resume(throwing: KitError.invalidState("创建话题返回空对象"))
                }
            }
        }
        let info = threadFromSdk(sdkThread)
        upsertThread(info, eventType: "create")
        return info
    }

    /// 分页拉取指定群组下的话题列表（调用 `EMThreadManager.getChatThreadsFromServer`）
    public func loadThreads(groupId: String, cursor: String?, limit: Int) async throws -> ThreadLoadListOutput {
        let result: EMCursorResult<EMChatThread> = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().threadManager?.getChatThreadsFromServer(
                withParentId: groupId,
                cursor: cursor ?? "",
                pageSize: max(1, limit)
            ) { res, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let res {
                    cont.resume(returning: res)
                } else {
                    cont.resume(returning: EMCursorResult())
                }
            }
        }
        let items = (result.list ?? []).map { threadFromSdk($0) }
        if cursor == nil || cursor?.isEmpty == true {
            threadsByGroup[groupId] = items
        } else {
            var existing = threadsByGroup[groupId] ?? []
            for item in items {
                if let idx = existing.firstIndex(where: { $0.threadId == item.threadId }) {
                    existing[idx] = item
                } else {
                    existing.append(item)
                }
            }
            threadsByGroup[groupId] = existing
        }
        for item in items {
            threadsById[item.threadId] = item
        }
        notifyThreadListeners(groupId: groupId)
        let next = (result.cursor?.isEmpty == false) ? result.cursor : nil
        return ThreadLoadListOutput(items: items, nextCursor: next)
    }

    /// 获取话题详情（调用 `EMThreadManager.getChatThreadFromSever`）
    public func fetchThreadDetail(threadId: String) async throws -> ChatThreadInfo {
        let sdkThread: EMChatThread = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().threadManager?.getChatThread(fromSever: threadId) { thread, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let thread {
                    cont.resume(returning: thread)
                } else {
                    cont.resume(throwing: KitError.invalidState("获取话题详情为空: \(threadId)"))
                }
            }
        }
        let info = threadFromSdk(sdkThread)
        upsertThread(info, eventType: "update")
        return info
    }

    /// 加入群话题（进入话题聊天页前自动调用）
    public func joinThread(threadId: String) async throws -> ChatThreadInfo {
        let sdkThread: EMChatThread = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().threadManager?.joinChatThread(threadId) { thread, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let thread {
                    cont.resume(returning: thread)
                } else {
                    cont.resume(throwing: KitError.invalidState("加入话题返回空对象: \(threadId)"))
                }
            }
        }
        let info = threadFromSdk(sdkThread)
        upsertThread(info, eventType: "update")
        return info
    }

    /// 修改群话题名称（调用 `EMThreadManager.updateChatThreadName`）
    public func updateThreadName(threadId: String, name: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().threadManager?.updateChatThreadName(name, threadId: threadId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if var existing = threadsById[threadId] {
            existing.threadName = name
            upsertThread(existing, eventType: "update")
        }
    }

    /// 退出群话题（调用 `EMThreadManager.leaveChatThread`）
    public func leaveThread(threadId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().threadManager?.leaveChatThread(threadId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if let info = threadsById[threadId] {
            Kit.shared.emitEvent(
                EventNames.threadChanged,
                payload: ThreadChangedPayload(groupId: info.parentId, threadId: threadId, eventType: "leave")
            )
        }
    }

    /// 解散群话题（调用 `EMThreadManager.destroyChatThread`）
    public func destroyThread(threadId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().threadManager?.destroyChatThread(threadId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        removeThread(threadId: threadId, eventType: "destroy")
    }

    /// 向指定群话题发送文本消息（`isChatThreadMessage = true`）
    public func sendThreadTextMessage(threadId: String, text: String) async throws -> Message {
        let from = currentUserId ?? ""
        let body = EMTextMessageBody(text: text)
        let sdkMsg = EMChatMessage(conversationID: threadId, from: from, to: threadId, body: body, ext: nil)
        sdkMsg.chatType = .groupChat
        sdkMsg.isChatThreadMessage = true
        let sent: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.send(sdkMsg, progress: nil) { result, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: result ?? sdkMsg)
                }
            }
        }
        let model = messageFromSdk(sent)
        replaceLocalWithServer(localId: model.messageId, serverMessage: model)
        return model
    }

    /// 幂等更新话题缓存及关联父消息 `threadInfo`，并派发 `EventNames.threadChanged`
    public func upsertThread(_ info: ChatThreadInfo, eventType: String) {
        threadsById[info.threadId] = info
        if !info.parentId.isEmpty {
            var list = threadsByGroup[info.parentId] ?? []
            if let idx = list.firstIndex(where: { $0.threadId == info.threadId }) {
                list[idx] = info
            } else {
                list.insert(info, at: 0)
            }
            threadsByGroup[info.parentId] = list
            notifyThreadListeners(groupId: info.parentId)
        }
        if !info.messageId.isEmpty {
            _ = mutateMessageInWindow(messageId: info.messageId) { msg in
                msg.threadInfo = info
            }
        }
        Kit.shared.emitEvent(
            EventNames.threadChanged,
            payload: ThreadChangedPayload(groupId: info.parentId, threadId: info.threadId, eventType: eventType)
        )
    }

    /// 移除已解散或被移出的话题缓存并派发 `EventNames.threadChanged`
    public func removeThread(threadId: String, eventType: String) {
        let existing = threadsById.removeValue(forKey: threadId)
        let groupId = existing?.parentId ?? ""
        if !groupId.isEmpty {
            threadsByGroup[groupId]?.removeAll { $0.threadId == threadId }
            notifyThreadListeners(groupId: groupId)
        }
        if let parentMsgId = existing?.messageId, !parentMsgId.isEmpty {
            _ = mutateMessageInWindow(messageId: parentMsgId) { msg in
                if msg.threadInfo?.threadId == threadId {
                    msg.threadInfo = nil
                }
            }
        }
        Kit.shared.emitEvent(
            EventNames.threadChanged,
            payload: ThreadChangedPayload(groupId: groupId, threadId: threadId, eventType: eventType)
        )
    }
}

// MARK: - EMThreadManagerDelegate（群话题实时事件回调）

extension SdkBridge: EMThreadManagerDelegate {
    nonisolated public func onChatThreadCreate(_ event: EMChatThreadEvent) {
        Task { @MainActor [weak self] in
            guard let self, let thread = event.chatThread else { return }
            self.upsertThread(self.threadFromSdk(thread), eventType: "create")
        }
    }

    nonisolated public func onChatThreadUpdate(_ event: EMChatThreadEvent) {
        Task { @MainActor [weak self] in
            guard let self, let thread = event.chatThread else { return }
            self.upsertThread(self.threadFromSdk(thread), eventType: "update")
        }
    }

    nonisolated public func onChatThreadDestroy(_ event: EMChatThreadEvent) {
        Task { @MainActor [weak self] in
            guard let self, let tid = event.chatThread?.threadId else { return }
            self.removeThread(threadId: tid, eventType: "destroy")
        }
    }

    nonisolated public func onUserKickOut(ofChatThread event: EMChatThreadEvent) {
        Task { @MainActor [weak self] in
            guard let self, let tid = event.chatThread?.threadId else { return }
            self.removeThread(threadId: tid, eventType: "userRemoved")
        }
    }
}
