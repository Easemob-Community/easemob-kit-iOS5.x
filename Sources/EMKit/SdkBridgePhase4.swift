import Foundation
import HyphenateChat

// MARK: - SdkBridge 四期扩展（群 @ 提及状态、群已读回执、按需在线状态 Presence）

extension SdkBridge {

    // MARK: - 会话 `@我` 状态维护

    /// 设置指定会话的 `hasMentionMe` 状态，并同步通知会话列表监听者刷新 UI
    public func setConversationHasMentionMe(_ conversationId: String, hasMentionMe: Bool) {
        // 维护独立的提醒集合，确保重新拉取 SDK 会话列表时也能保留内存提醒态
        if hasMentionMe {
            mentionMeConversationIds.insert(conversationId)
        } else {
            mentionMeConversationIds.remove(conversationId)
        }
        // 同步更新当前内存会话列表中的对应条目
        if let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) {
            if conversations[idx].hasMentionMe != hasMentionMe {
                conversations[idx].hasMentionMe = hasMentionMe
                notifyConversationListeners()
            }
        } else if hasMentionMe {
            // 离线或尚未拉取会话列表时自动补建占位会话，便于实时展示 `[有人@我]`
            let cachedGroup = groups.first(where: { $0.groupId == conversationId })
            conversations.append(Conversation(
                conversationId: conversationId,
                type: .group,
                unreadCount: 1,
                lastMessage: messageWindows[conversationId]?.last,
                lastMessageAt: Int(Date().timeIntervalSince1970 * 1000),
                isPinned: false,
                isMuted: false,
                name: cachedGroup?.name,
                avatarUrl: nil,
                hasMentionMe: true
            ))
            notifyConversationListeners()
        }
    }

    // MARK: - 群消息已读回执与单聊已读状态更新

    /// 发送群消息已读回执（SDK 已登录时调用 `sendMessageReadReceipts`，同时维护本地回执缓存）
    public func sendGroupReadAck(conversationId: String, messageId: String, content: String? = nil) async throws {
        // 若环信 SDK 已登录且本地存在对应消息，通过 HyphenateChat 5.2.0 统一接口发送已读回执
        if EMClient.shared().isLoggedIn,
           let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) {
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

        // 记录本地已读回执条目（幂等按 from 去重），便于离线测试与即时 UI 刷新
        let sender = currentUserId ?? "self"
        var list = groupReadAcksCache[messageId] ?? []
        if !list.contains(where: { $0.from == sender }) {
            let item = GroupReadAckItem(
                ackId: "ack_\(UUID().uuidString)",
                messageId: messageId,
                from: sender,
                content: content,
                count: list.count + 1,
                timestamp: Int(Date().timeIntervalSince1970 * 1000)
            )
            list.insert(item, at: 0)
            groupReadAcksCache[messageId] = list
        }

        // 同步更新消息窗口中的群已读人数
        applyMessageReadReceipt(
            conversationId: conversationId,
            messageId: messageId,
            isPeerRead: false,
            groupAckCount: list.count
        )
    }

    /// 分页拉取群消息已读回执成员列表（优先走 SDK 服务端分页接口，未登录时回退内存缓存分页）
    public func fetchGroupReadAcks(
        groupId: String,
        messageId: String,
        cursor: String? = nil,
        limit: Int? = nil
    ) async throws -> MessageFetchGroupReadAcksOutput {
        // 规范化分页大小（默认 20，最大 100）
        let pageSize = max(1, min(100, limit ?? 20))

        // 1. SDK 已登录时调用 HyphenateChat 5.2.0 `asyncFetchGroupMessageReadUsersFromServer`
        if EMClient.shared().isLoggedIn {
            let (items, nextCursor, totalCount) = try await withCheckedThrowingContinuation {
                (cont: CheckedContinuation<([GroupReadAckItem], String?, Int), Error>) in
                EMClient.shared().chatManager?.asyncFetchGroupMessageReadUsers(
                    fromServer: messageId,
                    groupId: groupId,
                    readReceiptId: cursor ?? "",
                    pageSize: Int32(pageSize)
                ) { result, error, total in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                        return
                    }
                    let mapped: [GroupReadAckItem] = (result?.list ?? []).map { receipt in
                        let uid = receipt.from.userId
                        return GroupReadAckItem(
                            ackId: receipt.readReceiptId,
                            messageId: receipt.messageId,
                            from: uid,
                            content: nil,
                            count: Int(receipt.readCount),
                            timestamp: Int(receipt.timestamp)
                        )
                    }
                    let next = (result?.cursor?.isEmpty == false) ? result?.cursor : nil
                    cont.resume(returning: (mapped, next, Int(total)))
                }
            }
            // 将拉取结果合并回缓存，便于离线查阅与用户资料补齐
            if cursor == nil || cursor?.isEmpty == true {
                groupReadAcksCache[messageId] = items
            } else {
                var existing = groupReadAcksCache[messageId] ?? []
                let existingIds = Set(existing.map(\.ackId))
                existing.append(contentsOf: items.filter { !existingIds.contains($0.ackId) })
                groupReadAcksCache[messageId] = existing
            }
            ensureUserProfiles(for: items.map(\.from))
            return MessageFetchGroupReadAcksOutput(
                items: items,
                cursor: nextCursor,
                hasMore: nextCursor != nil
            )
        }

        // 2. 离线或单元测试模式：按 cursor 在内存缓存 `groupReadAcksCache` 中分页切片
        let all = groupReadAcksCache[messageId] ?? []
        let startIndex: Int
        if let cursor, !cursor.isEmpty, let idx = all.firstIndex(where: { $0.ackId == cursor }) {
            startIndex = idx + 1
        } else {
            startIndex = 0
        }
        guard startIndex < all.count else {
            return MessageFetchGroupReadAcksOutput(items: [], cursor: nil, hasMore: false)
        }
        let endIndex = min(startIndex + pageSize, all.count)
        let slice = Array(all[startIndex..<endIndex])
        let nextCursor = endIndex < all.count ? slice.last?.ackId : nil
        return MessageFetchGroupReadAcksOutput(items: slice, cursor: nextCursor, hasMore: nextCursor != nil)
    }

    /// 供插件或单元测试主动写入群消息已读回执列表缓存，并同步刷新对应消息的 `groupAckCount`
    public func upsertGroupReadAcks(conversationId: String, messageId: String, items: [GroupReadAckItem]) {
        groupReadAcksCache[messageId] = items
        applyMessageReadReceipt(
            conversationId: conversationId,
            messageId: messageId,
            isPeerRead: false,
            groupAckCount: items.count
        )
    }

    /// 将单聊/群聊已读回执写回内存消息窗口并通知监听者实时刷新气泡左侧状态
    public func applyMessageReadReceipt(
        conversationId: String,
        messageId: String,
        isPeerRead: Bool,
        groupAckCount: Int?
    ) {
        // 优先在指定会话窗口中查找；未命中时遍历所有打开的窗口兜底
        let targetConvIds: [String] = messageWindows[conversationId] != nil
            ? [conversationId]
            : Array(messageWindows.keys)

        for convId in targetConvIds {
            guard var window = messageWindows[convId],
                  let idx = window.firstIndex(where: { $0.messageId == messageId || $0.localId == messageId }) else {
                continue
            }
            var changed = false
            if isPeerRead && window[idx].isReadAcked != true {
                window[idx].isReadAcked = true
                changed = true
            }
            if let count = groupAckCount, window[idx].groupAckCount != count {
                window[idx].groupAckCount = count
                changed = true
            }
            if changed {
                messageWindows[convId] = window
                notifyMessageListeners(conversationId: convId)
            }
            break
        }
    }

    // MARK: - 在线状态 Presence（按需零侵入：仅安装 EMKitPresence 或主动调用 Op 时才触发）

    /// 按需注册 `EMPresenceManagerDelegate`（仅由 `EMKitPresencePlugin` 或显式 Presence Op 调用）
    public func ensurePresenceDelegateRegistered() {
        guard !presenceDelegateRegistered else { return }
        presenceDelegateRegistered = true
        let presenceDel: EMPresenceManagerDelegate = self
        EMClient.shared().presenceManager?.add(presenceDel, delegateQueue: nil)
    }

    /// 按 userId 读取当前内存缓存中的在线状态
    public func presenceStatus(for userId: String) -> PresenceStatus? {
        presenceCache[userId]
    }

    /// 订阅内存在线状态缓存变更，返回订阅令牌用于页面销毁时主动退订
    @discardableResult
    public func subscribePresenceUpdates(_ listener: @escaping ([String: PresenceStatus]) -> Void) -> UUID {
        let token = UUID()
        presenceListeners[token] = listener
        listener(presenceCache)
        return token
    }

    /// 取消在线状态缓存监听
    public func removePresenceListener(_ token: UUID) {
        presenceListeners.removeValue(forKey: token)
    }

    /// 通知所有在线状态订阅者刷新头像圆点与状态副标题
    func notifyPresenceListeners() {
        let snapshot = presenceCache
        for listener in presenceListeners.values {
            listener(snapshot)
        }
    }

    /// 批量写入在线状态缓存并通知订阅者（供 SDK 回调与单元测试调用）
    public func applyPresenceStatuses(_ statuses: [PresenceStatus]) {
        guard !statuses.isEmpty else { return }
        for status in statuses where !status.userId.isEmpty {
            presenceCache[status.userId] = status
        }
        notifyPresenceListeners()
    }

    /// 订阅指定用户列表的在线状态（默认有效期 7 天）
    public func subscribePresence(userIds: [String], expirySeconds: Int? = nil) async throws -> [PresenceStatus] {
        // 过滤空 ID 并去重
        let targets = Array(Set(userIds.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !targets.isEmpty else { return [] }

        // 按需注册代理并累加请求计数
        ensurePresenceDelegateRegistered()
        presenceRequestCount += 1
        presenceSubscribedIds.formUnion(targets)

        let expiry = max(60, min(30 * 24 * 3600, expirySeconds ?? 7 * 24 * 3600))

        // SDK 已登录时真实调用环信 Presence 订阅接口
        if EMClient.shared().isLoggedIn {
            let sdkPresences: [EMPresence] = try await withCheckedThrowingContinuation { cont in
                EMClient.shared().presenceManager?.subscribe(targets, expiry: expiry) { presences, error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume(returning: presences ?? [])
                    }
                } ?? cont.resume(returning: [])
            }
            let mapped = sdkPresences.map { presenceFromSdk($0) }
            applyPresenceStatuses(mapped)
            return mapped
        }

        // 离线/单测模式：返回缓存状态或默认离线占位
        let results: [PresenceStatus] = targets.map { uid in
            presenceCache[uid] ?? PresenceStatus(
                userId: uid,
                isOnline: false,
                statusDescription: nil,
                lastTime: Int(Date().timeIntervalSince1970),
                expiryTime: Int(Date().timeIntervalSince1970) + expiry,
                devices: []
            )
        }
        applyPresenceStatuses(results)
        return results
    }

    /// 取消订阅指定用户列表的在线状态
    public func unsubscribePresence(userIds: [String]) async throws {
        let targets = Array(Set(userIds.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !targets.isEmpty else { return }

        presenceRequestCount += 1
        presenceSubscribedIds.subtract(targets)

        if EMClient.shared().isLoggedIn {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                EMClient.shared().presenceManager?.unsubscribe(targets) { error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume()
                    }
                } ?? cont.resume()
            }
        }
    }

    /// 批量查询指定用户的当前在线状态
    public func fetchPresenceStatus(userIds: [String]) async throws -> [PresenceStatus] {
        let targets = Array(Set(userIds.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !targets.isEmpty else { return [] }

        ensurePresenceDelegateRegistered()
        presenceRequestCount += 1

        if EMClient.shared().isLoggedIn {
            let sdkPresences: [EMPresence] = try await withCheckedThrowingContinuation { cont in
                EMClient.shared().presenceManager?.fetchPresenceStatus(targets) { presences, error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume(returning: presences ?? [])
                    }
                } ?? cont.resume(returning: [])
            }
            let mapped = sdkPresences.map { presenceFromSdk($0) }
            applyPresenceStatuses(mapped)
            return mapped
        }

        // 离线/单测模式：按当前缓存返回
        return targets.compactMap { presenceCache[$0] }
    }

    /// 发布当前登录用户的自定义在线状态描述（如「在线」「忙碌」「请勿打扰」）
    public func publishPresence(statusDescription: String) async throws {
        ensurePresenceDelegateRegistered()
        presenceRequestCount += 1

        if EMClient.shared().isLoggedIn {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                EMClient.shared().presenceManager?.publishPresence(withDescription: statusDescription) { error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume()
                    }
                } ?? cont.resume()
            }
        }

        // 同步更新当前登录用户的本地在线状态缓存
        if let me = currentUserId, !me.isEmpty {
            let status = PresenceStatus(
                userId: me,
                isOnline: true,
                statusDescription: statusDescription,
                lastTime: Int(Date().timeIntervalSince1970),
                expiryTime: nil,
                devices: ["ios"]
            )
            applyPresenceStatuses([status])
        }
    }

    /// 将环信 SDK 的 `EMPresence` 转换为强类型 `PresenceStatus`
    public func presenceFromSdk(_ sdkPresence: EMPresence) -> PresenceStatus {
        let details = sdkPresence.statusDetails ?? []
        let onlineDevices = details.filter { $0.status == 1 }.map(\.device)
        let isOnline = !onlineDevices.isEmpty
        return PresenceStatus(
            userId: sdkPresence.publisher,
            isOnline: isOnline,
            statusDescription: sdkPresence.statusDescription,
            lastTime: sdkPresence.lastTime > 0 ? sdkPresence.lastTime : nil,
            expiryTime: sdkPresence.expirytime > 0 ? sdkPresence.expirytime : nil,
            devices: onlineDevices
        )
    }
}

// MARK: - EMPresenceManagerDelegate

extension SdkBridge: EMPresenceManagerDelegate {
    nonisolated public func presenceStatusDidChanged(_ presences: [EMPresence]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let mapped = presences.map { self.presenceFromSdk($0) }
            self.applyPresenceStatuses(mapped)
        }
    }
}
