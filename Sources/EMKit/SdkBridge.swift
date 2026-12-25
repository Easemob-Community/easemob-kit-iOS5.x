import AVFoundation
import Foundation
import HyphenateChat
import UIKit

// MARK: - KitConfig 配置

/// EMKit 初始化配置，由宿主在 `setup` 时一次性注入
public struct KitConfig: @unchecked Sendable {
    /// 给定 userId，由宿主（如请求 AppServer）返回 token 和 appKey
    public var tokenProvider: @Sendable (String) async throws -> (token: String, appKey: String)
    /// 宿主显式注入的插件列表（在内置插件之后按序加载）
    public var plugins: [any EmPlugin]
    /// 主题配置
    public var theme: EMKitTheme
    /// 宿主资料异步提供器（可选）
    public var userInfoProvider: UserInfoProvider?
    /// 消息长按菜单内置呈现风格（默认 .actionSheet，支持切换 .popover）
    public var messageMenuStyle: EMMessageMenuStyle
    /// 可选自定义消息菜单呈现器（非空时优先接管长按菜单呈现）
    public var messageMenuPresenter: EMMessageMenuPresenter?

    public init(
        tokenProvider: @escaping @Sendable (String) async throws -> (token: String, appKey: String),
        plugins: [any EmPlugin] = [],
        theme: EMKitTheme = .default,
        userInfoProvider: UserInfoProvider? = nil,
        messageMenuStyle: EMMessageMenuStyle = .actionSheet,
        messageMenuPresenter: EMMessageMenuPresenter? = nil
    ) {
        self.tokenProvider = tokenProvider
        self.plugins = plugins
        self.theme = theme
        self.userInfoProvider = userInfoProvider
        self.messageMenuStyle = messageMenuStyle
        self.messageMenuPresenter = messageMenuPresenter
    }
}

// MARK: - SdkError

/// 封装环信 SDK 返回的 EMError
public struct SdkError: LocalizedError, Sendable {
    public let code: Int
    public let errorDescription: String?

    public init(_ e: EMError) {
        code = e.code.rawValue
        errorDescription = e.errorDescription
    }
}

// MARK: - SdkBridge（SDK 桥接与统一内存数据层）

/// 将 HyphenateChat 5.2.0 回调与操作桥接到 Kit 内存数据层（@MainActor 单线程幂等写入）
@MainActor
public final class SdkBridge: NSObject {

    // MARK: - 单例

    public static let shared = SdkBridge()

    // MARK: - 配置与登录状态

    private var config: KitConfig?
    private(set) public var currentUserId: String?

    // MARK: - 内存数据视图（按主键幂等维护）

    /// 会话列表（置顶优先，其次按 lastMessageAt 降序）
    public internal(set) var conversations: [Conversation] = []

    /// 消息窗口：conversationId → 消息列表（按 timestamp/messageId 升序）
    public internal(set) var messageWindows: [String: [Message]] = [:]

    /// 联系人列表
    private(set) public var contacts: [User] = []

    /// 好友申请列表（按 userId 去重，保留最新一条）
    private(set) public var contactRequests: [ContactRequest] = []

    /// 已加入的群组列表
    private(set) public var groups: [Group] = []

    /// 群成员表：groupId → 群成员列表
    private(set) public var groupMembers: [String: [GroupMember]] = [:]

    /// 会话免打扰状态缓存：conversationId → isMuted
    private var mutedConversationIds: Set<String> = []

    /// 用户资料缓存：userId → User
    private(set) public var userCache: [String: User] = [:]

    /// 正在批量拉取用户资料中的 userId 集合（防止重复并发请求）
    private var inFlightProfileUserIds: Set<String> = []

    /// 已完成一次远端资料拉取尝试的 userId 集合（登出/切号清空，避免无资料用户反复轮询）
    private var attemptedProfileUserIds: Set<String> = []

    // MARK: - 二期内存数据视图（置顶、Reaction、群话题、译文缓存）

    /// 会话置顶消息表：conversationId → 置顶信息列表（按 pinnedAt 降序）
    public internal(set) var pinnedMessages: [String: [PinnedMessageInfo]] = [:]

    /// 消息表情回应缓存：messageId → ReactionItem 列表
    public internal(set) var messageReactions: [String: [ReactionItem]] = [:]

    /// 群话题列表缓存：groupId → ChatThreadInfo 列表
    public internal(set) var threadsByGroup: [String: [ChatThreadInfo]] = [:]

    /// 群话题索引：threadId → ChatThreadInfo
    public internal(set) var threadsById: [String: ChatThreadInfo] = [:]

    /// 消息译文缓存：messageId → TranslationResult
    public internal(set) var translations: [String: TranslationResult] = [:]

    /// 合并转发消息本地缓存（便于发送方或离线测试回放）：messageId → 子消息列表
    public internal(set) var combineMessagesCache: [String: [Message]] = [:]

    // MARK: - 四期内存数据视图（群 @ 提及标记、群已读回执缓存、在线状态 Presence 缓存）

    /// 存在未读 `@我` 或 `@所有人` 提醒的会话 ID 集合
    public internal(set) var mentionMeConversationIds: Set<String> = []

    /// 群消息已读回执成员本地缓存：messageId → GroupReadAckItem 列表
    public internal(set) var groupReadAcksCache: [String: [GroupReadAckItem]] = [:]

    /// 用户在线状态缓存：userId → PresenceStatus（仅安装 EMKitPresence 或主动调用 Presence Op 时写入）
    public internal(set) var presenceCache: [String: PresenceStatus] = [:]

    /// 当前已订阅在线状态的 userId 集合
    public internal(set) var presenceSubscribedIds: Set<String> = []

    /// Presence 代理是否已按需注册（未安装 EMKitPresence 插件时恒为 false，确保零 Presence 请求）
    public internal(set) var presenceDelegateRegistered: Bool = false

    /// 累计发起的 Presence 请求次数（供单元测试校验未安装插件时核心 Kit 零 Presence 请求）
    public internal(set) var presenceRequestCount: Int = 0

    /// 在线状态变更监听表（按 UUID 标识，支持视图销毁时退订）
    var presenceListeners: [UUID: ([String: PresenceStatus]) -> Void] = [:]

    // MARK: - 订阅列表

    private var conversationListeners: [([Conversation]) -> Void] = []
    private var messageWindowListeners: [String: [([Message]) -> Void]] = [:]
    private var contactListeners: [([User]) -> Void] = []
    private var contactRequestListeners: [([ContactRequest]) -> Void] = []
    private var groupListeners: [([Group]) -> Void] = []
    /// 用户资料缓存变更监听表（按 UUID 标识，支持页面销毁时主动退订）
    private var userListeners: [UUID: ([String: User]) -> Void] = [:]
    var pinnedListeners: [String: [([PinnedMessageInfo]) -> Void]] = [:]
    var threadListeners: [String: [([ChatThreadInfo]) -> Void]] = [:]

    /// 连接状态监听（兼容 E2E 测试及外部监听）
    public var connectionChangedListeners: [(ConnectionState) -> Void] = []

    // MARK: - Delegate 注册标记

    private var delegatesRegistered = false

    // MARK: - 初始化配置

    public func setup(config: KitConfig) {
        self.config = config
    }

    // MARK: - 登录与登出

    public func login(userId: String) async throws {
        guard let config else {
            throw KitError.notRegistered("KitConfig 未配置，请先调用 Kit.shared.setup(config:)")
        }

        // 切换用户时先清空上一个用户的数据层
        if let prev = currentUserId, prev != userId {
            clearMemory()
        }

        let (token, appKey) = try await config.tokenProvider(userId)

        let options = EMOptions(appkey: appKey)
        options.enableConsoleLog = true
        options.autoLoadConversations = true
        // 环信 5.2.0 默认仅同步会话，显式开启联系人与已加入群组自动同步
        options.dataSyncType = [.conversations, .contacts, .joinedGroups]
        EMClient.shared().initializeSDK(with: options)

        // 登录前注册代理，避免遗漏连接状态与离线同步回调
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

        currentUserId = userId
        Kit.shared.notifyPluginsLogin(userId: userId)

        // 登录后刷新本地初始视图
        await loadConversationListFromSdk()
        loadContactsFromLocal()
        loadJoinedGroupsFromLocal()
    }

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
        Kit.shared.notifyPluginsLogout()
    }

    // MARK: - 代理注册管理

    private func registerDelegatesIfNeeded() {
        guard !delegatesRegistered else { return }
        delegatesRegistered = true
        let clientDel: EMClientDelegate = self
        EMClient.shared().add(clientDel, delegateQueue: nil)
        let chatDel: EMChatManagerDelegate = self
        EMClient.shared().chatManager?.add(chatDel, delegateQueue: nil)
        EMClient.shared().chatManager?.addConversation(delegate: self, queue: nil)
        let contactDel: EMContactManagerDelegate = self
        EMClient.shared().contactManager?.add(contactDel, delegateQueue: nil)
        let groupDel: EMGroupManagerDelegate = self
        EMClient.shared().groupManager?.add(groupDel, delegateQueue: nil)
        let threadDel: EMThreadManagerDelegate = self
        EMClient.shared().threadManager?.add(threadDel, delegateQueue: nil)
    }

    public func unregisterDelegates() {
        EMClient.shared().removeDelegate(self)
        EMClient.shared().chatManager?.remove(self)
        EMClient.shared().contactManager?.removeDelegate(self)
        EMClient.shared().groupManager?.removeDelegate(self)
        EMClient.shared().threadManager?.remove(self)
        if presenceDelegateRegistered {
            EMClient.shared().presenceManager?.remove(self)
            presenceDelegateRegistered = false
        }
        delegatesRegistered = false
    }

    // MARK: - 数据层清理与外部写入

    public func clearMemory() {
        conversations = []
        messageWindows = [:]
        contacts = []
        contactRequests = []
        groups = []
        groupMembers = [:]
        mutedConversationIds = []
        userCache = [:]
        inFlightProfileUserIds = []
        attemptedProfileUserIds = []
        pinnedMessages = [:]
        messageReactions = [:]
        threadsByGroup = [:]
        threadsById = [:]
        translations = [:]
        combineMessagesCache = [:]
        mentionMeConversationIds = []
        groupReadAcksCache = [:]
        presenceCache = [:]
        presenceSubscribedIds = []
        presenceRequestCount = 0
        if presenceDelegateRegistered {
            EMClient.shared().presenceManager?.remove(self)
            presenceDelegateRegistered = false
        }
        notifyConversationListeners()
        notifyContactListeners()
        notifyContactRequestListeners()
        notifyGroupListeners()
        notifyUserListeners()
        notifyPresenceListeners()
    }

    /// 按 userId 查询内存缓存中的用户资料
    public func user(for userId: String) -> User? {
        userCache[userId]
    }

    /// 获取用户展示名称：优先取非空 nickname，回退 userId
    public func displayName(for userId: String) -> String {
        if let nick = userCache[userId]?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nick.isEmpty {
            return nick
        }
        return userId
    }

    /// 允许宿主主动向数据层补充用户资料（按 userId 幂等合并写入，并联动刷新会话/联系人/好友申请/聊天页）
    public func upsertUsers(_ users: [User]) {
        guard !users.isEmpty else { return }
        // 1. 按 userId 幂等合并写入 userCache（新字段非空时覆盖，为 nil 时保留旧缓存）
        for user in users where !user.userId.isEmpty {
            let existing = userCache[user.userId]
            let mergedNickname: String?
            if let newNick = user.nickname {
                let trimmed = newNick.trimmingCharacters(in: .whitespacesAndNewlines)
                mergedNickname = trimmed.isEmpty ? existing?.nickname : trimmed
            } else {
                mergedNickname = existing?.nickname
            }
            let mergedAvatar: String?
            if let newAvatar = user.avatarUrl {
                let trimmed = newAvatar.trimmingCharacters(in: .whitespacesAndNewlines)
                mergedAvatar = trimmed.isEmpty ? existing?.avatarUrl : trimmed
            } else {
                mergedAvatar = existing?.avatarUrl
            }
            userCache[user.userId] = User(
                userId: user.userId,
                nickname: mergedNickname,
                avatarUrl: mergedAvatar
            )
        }

        // 2. 同步刷新联系人昵称与头像
        if !contacts.isEmpty {
            contacts = contacts.map { existing in
                userCache[existing.userId] ?? existing
            }
            notifyContactListeners()
        }

        // 3. 同步刷新单聊会话名称与头像
        var conversationsChanged = false
        for idx in conversations.indices where conversations[idx].type == .single {
            let uid = conversations[idx].conversationId
            guard let cached = userCache[uid] else { continue }
            let nextName = (cached.nickname?.isEmpty == false) ? cached.nickname : conversations[idx].name
            let nextAvatar = (cached.avatarUrl?.isEmpty == false) ? cached.avatarUrl : conversations[idx].avatarUrl
            if conversations[idx].name != nextName || conversations[idx].avatarUrl != nextAvatar {
                conversations[idx].name = nextName
                conversations[idx].avatarUrl = nextAvatar
                conversationsChanged = true
            }
        }
        if conversationsChanged {
            notifyConversationListeners()
        }

        // 4. 同步刷新好友申请列表中的昵称与头像
        var requestsChanged = false
        for idx in contactRequests.indices {
            let uid = contactRequests[idx].userId
            guard let cached = userCache[uid] else { continue }
            let nextName = (cached.nickname?.isEmpty == false) ? cached.nickname : contactRequests[idx].nickname
            let nextAvatar = (cached.avatarUrl?.isEmpty == false) ? cached.avatarUrl : contactRequests[idx].avatarUrl
            if contactRequests[idx].nickname != nextName || contactRequests[idx].avatarUrl != nextAvatar {
                contactRequests[idx].nickname = nextName
                contactRequests[idx].avatarUrl = nextAvatar
                requestsChanged = true
            }
        }
        if requestsChanged {
            notifyContactRequestListeners()
        }

        // 5. 通知所有用户资料订阅者（聊天页气泡、标题栏、资料页等立即刷新）
        notifyUserListeners()
    }

    /// 批量补齐缺失资料的 userId：优先调用宿主 `userInfoProvider`，未命中部分再走环信 SDK `fetchUserInfo(byId:)` 并写回数据层
    public func ensureUserProfiles(for userIds: [String], force: Bool = false) {
        // 去重并过滤空 ID
        var uniqueIds: [String] = []
        var seen: Set<String> = []
        for raw in userIds {
            let uid = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !uid.isEmpty, seen.insert(uid).inserted else { continue }
            if !force {
                // 正在拉取中或已尝试过则跳过
                if inFlightProfileUserIds.contains(uid) || attemptedProfileUserIds.contains(uid) {
                    continue
                }
                // 缓存中已同时具备非空昵称与头像则无需再拉
                if let cached = userCache[uid],
                   let nick = cached.nickname, !nick.isEmpty,
                   let avatar = cached.avatarUrl, !avatar.isEmpty {
                    continue
                }
            }
            uniqueIds.append(uid)
        }
        guard !uniqueIds.isEmpty else { return }

        inFlightProfileUserIds.formUnion(uniqueIds)

        // 先尝试同步读取 SDK 本地内存缓存，减少 UI 等待闪烁
        if EMClient.shared().isLoggedIn,
           let localMap = EMClient.shared().userInfoManager?.getUserInfo(byIds: uniqueIds),
           !localMap.isEmpty {
            let localUsers = localMap.map { (uid, info) in
                User(userId: uid, nickname: info.nickname, avatarUrl: info.avatarUrl)
            }
            upsertUsers(localUsers)
        }

        let provider = Kit.shared.userInfoProvider
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.inFlightProfileUserIds.subtract(uniqueIds)
                self.attemptedProfileUserIds.formUnion(uniqueIds)
            }

            // 1. 优先调用宿主注入的 userInfoProvider 批量拉取
            var resolvedByProvider: Set<String> = []
            if let provider {
                let fetched = await provider(uniqueIds)
                if !fetched.isEmpty {
                    self.upsertUsers(fetched)
                    for u in fetched {
                        let hasNick = !(u.nickname?.isEmpty ?? true)
                        let hasAvatar = !(u.avatarUrl?.isEmpty ?? true)
                        if hasNick && hasAvatar {
                            resolvedByProvider.insert(u.userId)
                        }
                    }
                }
            }

            // 2. 仍缺失资料的 userId，若 SDK 已登录则调用环信 userInfoManager.fetchUserInfo(byId:) 兜底
            let remaining = uniqueIds.filter { !resolvedByProvider.contains($0) }
            guard !remaining.isEmpty, EMClient.shared().isLoggedIn else { return }

            // 环信接口单次最多支持 100 个 userId，按批次切分请求
            let batchSize = 100
            var offset = 0
            while offset < remaining.count {
                let end = min(offset + batchSize, remaining.count)
                let batch = Array(remaining[offset..<end])
                offset = end
                let fetchedMap: [String: EMUserInfo]? = await withCheckedContinuation { cont in
                    EMClient.shared().userInfoManager?.fetchUserInfo(byId: batch) { map, _ in
                        cont.resume(returning: map)
                    } ?? cont.resume(returning: nil)
                }
                if let fetchedMap, !fetchedMap.isEmpty {
                    let users = fetchedMap.map { (uid, info) in
                        User(userId: uid, nickname: info.nickname, avatarUrl: info.avatarUrl)
                    }
                    self.upsertUsers(users)
                }
            }
        }
    }

    // MARK: - 会话操作

    public func loadConversationListFromSdk() async {
        let sdkConvs = EMClient.shared().chatManager?.getAllConversations(true) ?? []
        let models = sdkConvs.compactMap { sdkConv -> Conversation? in
            guard sdkConv.type == .chat || sdkConv.type == .groupChat else { return nil }
            let type: ConversationType = sdkConv.type == .groupChat ? .group : .single
            let latest = sdkConv.latestMessage.map { messageFromSdk($0) }
            let lastTime = latest?.timestamp ?? 0
            let cachedUser = type == .single ? userCache[sdkConv.conversationId] : nil
            let cachedGroup = type == .group ? groups.first(where: { $0.groupId == sdkConv.conversationId }) : nil
            let resolvedNick = (cachedUser?.nickname?.isEmpty == false) ? cachedUser?.nickname : nil
            let resolvedAvatar = (cachedUser?.avatarUrl?.isEmpty == false) ? cachedUser?.avatarUrl : nil
            return Conversation(
                conversationId: sdkConv.conversationId,
                type: type,
                unreadCount: Int(sdkConv.unreadMessagesCount),
                lastMessage: latest,
                lastMessageAt: lastTime,
                isPinned: sdkConv.isPinned,
                isMuted: mutedConversationIds.contains(sdkConv.conversationId),
                name: cachedGroup?.name ?? resolvedNick,
                avatarUrl: resolvedAvatar,
                hasMentionMe: mentionMeConversationIds.contains(sdkConv.conversationId)
            )
        }
        conversations = models.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.lastMessageAt > b.lastMessageAt
        }
        notifyConversationListeners()

        // 自动批量补齐单聊对端与当前用户的头像和昵称
        var missingIds = conversations.filter { $0.type == .single }.map(\.conversationId)
        if let me = currentUserId, !me.isEmpty {
            missingIds.append(me)
        }
        ensureUserProfiles(for: missingIds)
    }

    public func deleteConversation(conversationId: String, deleteMessages: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.deleteConversation(conversationId, isDeleteMessages: deleteMessages) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        conversations.removeAll { $0.conversationId == conversationId }
        if deleteMessages {
            messageWindows.removeValue(forKey: conversationId)
            notifyMessageListeners(conversationId: conversationId)
        }
        notifyConversationListeners()
    }

    public func clearConversationMessages(conversationId: String, type: ConversationType) async throws {
        let sdkConv = EMClient.shared().chatManager?.getConversation(
            conversationId,
            type: type == .group ? .groupChat : .chat,
            createIfNotExist: false
        )
        var err: EMError?
        sdkConv?.deleteAllMessages(&err)
        if let err {
            throw SdkError(err)
        }
        messageWindows[conversationId] = []
        notifyMessageListeners(conversationId: conversationId)
        await loadConversationListFromSdk()
    }

    /// 立即在内存数据层清零指定会话的未读数与 `@我` 标记并刷新会话列表监听者（点击进入会话时零延迟消除红点与提醒）
    public func clearConversationUnreadLocally(conversationId: String) {
        // 同步清除该会话的 `@我` 未读提醒标记
        let removedMention = mentionMeConversationIds.remove(conversationId) != nil
        guard let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) else {
            return
        }
        var changed = false
        if conversations[idx].unreadCount != 0 {
            conversations[idx].unreadCount = 0
            changed = true
        }
        if conversations[idx].hasMentionMe == true || removedMention {
            conversations[idx].hasMentionMe = false
            changed = true
        }
        if changed {
            notifyConversationListeners()
        }
    }

    public func markConversationRead(conversationId: String) async throws {
        // 先立即清零内存未读数，确保点击进入会话时未读角标瞬间消失
        clearConversationUnreadLocally(conversationId: conversationId)
        guard EMClient.shared().isLoggedIn else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.clearConversationUnreadMessageCount(conversationId) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// 标记指定语音消息为已听（置 `isListened = true` 立即消除未听小红点，并同步更新 SDK 本地消息状态）
    public func markVoiceMessageListened(conversationId: String, messageId: String) {
        if var window = messageWindows[conversationId],
           let idx = window.firstIndex(where: { $0.messageId == messageId || $0.localId == messageId }) {
            if window[idx].isListened != true {
                window[idx].isListened = true
                messageWindows[conversationId] = window
                notifyMessageListeners(conversationId: conversationId)
            }
        }
        // 若 SDK 本地存在对应消息，同步更新其 isListened 持久化标记
        if EMClient.shared().isLoggedIn,
           let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) {
            sdkMsg.isListened = true
        }
    }

    /// 写入一条本地系统灰条消息到内存数据层，并在 SDK 已登录时尝试插入本地会话数据库
    @discardableResult
    public func insertNoticeMessage(
        conversationId: String,
        conversationType: ConversationType,
        notice: NoticeBody,
        timestamp: Int? = nil
    ) -> Message {
        let ts = timestamp ?? Int(Date().timeIntervalSince1970 * 1000)
        var msg = Message.makeNotice(
            conversationId: conversationId,
            conversationType: conversationType,
            from: "system",
            to: conversationId,
            notice: notice,
            timestamp: ts
        )

        // 若环信 SDK 已登录，尝试将自定义 notice 消息本地落库
        if EMClient.shared().isLoggedIn,
           let sdkConv = EMClient.shared().chatManager?.getConversation(
               conversationId,
               type: conversationType == .group ? .groupChat : .chat,
               createIfNotExist: true
           ) {
            var customExt: [String: String] = [
                NoticeCodec.fallbackKey: notice.plainText,
            ]
            if let encoded = NoticeCodec.encode(notice) {
                customExt[NoticeCodec.bodyKey] = encoded
            }
            let body = EMCustomMessageBody(event: MessageTypeIds.notice, customExt: customExt)
            let sdkMsg = EMChatMessage(
                conversationID: conversationId,
                from: "system",
                to: conversationId,
                body: body,
                ext: nil
            )
            sdkMsg.chatType = conversationType == .group ? .groupChat : .chat
            sdkMsg.direction = .receive
            sdkMsg.status = .succeed
            sdkMsg.timestamp = Int64(ts)
            sdkMsg.localTime = Int64(ts)
            var err: EMError?
            sdkConv.insert(sdkMsg, error: &err)
            if err == nil {
                msg.messageId = sdkMsg.messageId
                msg.localId = sdkMsg.messageId
            }
        }

        // 幂等写入内存消息窗口
        var window = messageWindows[conversationId] ?? []
        upsertMessage(&window, message: msg)
        messageWindows[conversationId] = sortMessages(window)
        notifyMessageListeners(conversationId: conversationId)

        // 同步更新会话列表的最后一条消息预览（不增加未读数）
        if let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) {
            conversations[idx].lastMessage = msg
            if ts >= conversations[idx].lastMessageAt {
                conversations[idx].lastMessageAt = ts
            }
        } else {
            let cachedUser = conversationType == .single ? userCache[conversationId] : nil
            let cachedGroup = conversationType == .group ? groups.first(where: { $0.groupId == conversationId }) : nil
            conversations.append(Conversation(
                conversationId: conversationId,
                type: conversationType,
                unreadCount: 0,
                lastMessage: msg,
                lastMessageAt: ts,
                isPinned: false,
                isMuted: mutedConversationIds.contains(conversationId),
                name: cachedGroup?.name ?? cachedUser?.nickname,
                avatarUrl: cachedUser?.avatarUrl
            ))
        }
        conversations.sort { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.lastMessageAt > b.lastMessageAt
        }
        notifyConversationListeners()
        return msg
    }

    public func setConversationPinned(conversationId: String, isPinned: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.pinConversation(conversationId, isPinned: isPinned) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) {
            conversations[idx].isPinned = isPinned
            conversations.sort { a, b in
                if a.isPinned != b.isPinned { return a.isPinned }
                return a.lastMessageAt > b.lastMessageAt
            }
            notifyConversationListeners()
        }
    }

    public func setConversationMuted(conversationId: String, type: ConversationType, isMuted: Bool) async throws {
        let param = EMSilentModeParam(paramType: .remindType)
        param.remindType = isMuted ? .none : .all
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().pushManager?.setSilentModeForConversation(
                conversationId,
                conversationType: type == .group ? .groupChat : .chat,
                params: param
            ) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if isMuted {
            mutedConversationIds.insert(conversationId)
        } else {
            mutedConversationIds.remove(conversationId)
        }
        if let idx = conversations.firstIndex(where: { $0.conversationId == conversationId }) {
            conversations[idx].isMuted = isMuted
            notifyConversationListeners()
        }
    }

    // MARK: - 消息窗口与收发操作

    public func openMessageWindow(conversationId: String, type: ConversationType, limit: Int = 20) async throws -> [Message] {
        // 进入会话窗口时自动清除未读数与 `@我` 提醒标记
        clearConversationUnreadLocally(conversationId: conversationId)
        let sdkConv = EMClient.shared().chatManager?.getConversation(
            conversationId,
            type: type == .group ? .groupChat : .chat,
            createIfNotExist: false
        )
        let sdkMessages = sdkConv?.loadMessagesStart(fromId: nil, count: Int32(limit), searchDirection: .up) ?? []
        let messages = sdkMessages.map { messageFromSdk($0) }
        let sorted = sortMessages(messages)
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
        let sorted = sortMessages(messages)
        var window = messageWindows[conversationId] ?? []
        for msg in sorted {
            upsertMessage(&window, message: msg)
        }
        messageWindows[conversationId] = sortMessages(window)
        notifyMessageListeners(conversationId: conversationId)
        return sorted
    }

    /// 在窗口中插入发送中的本地消息占位
    public func insertSendingMessage(_ message: Message) {
        let conversationId = message.conversationId
        var window = messageWindows[conversationId] ?? []
        upsertMessage(&window, message: message)
        window.sort { a, b in
            if a.status == .sending && b.status != .sending { return false }
            if a.status != .sending && b.status == .sending { return true }
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

    /// 用服务端确认消息替换本地占位消息
    public func replaceLocalWithServer(localId: String, serverMessage: Message) {
        let conversationId = serverMessage.conversationId
        var window = messageWindows[conversationId] ?? []
        window.removeAll { $0.messageId == localId || $0.localId == localId }
        upsertMessage(&window, message: serverMessage)
        messageWindows[conversationId] = sortMessages(window)
        notifyMessageListeners(conversationId: conversationId)
    }

    /// 更新窗口内指定消息的状态
    public func updateMessageStatus(messageId: String, conversationId: String, newStatus: MessageStatus, ext: [String: String]? = nil) {
        guard var window = messageWindows[conversationId],
              let idx = window.firstIndex(where: { $0.messageId == messageId || $0.localId == messageId }) else { return }
        window[idx].status = newStatus
        if let ext { window[idx].ext = ext }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

    /// 根据 EMKit 的 Message 构建对应 HyphenateChat 消息体（支持一期全部 7 种类型）
    public func buildSdkMessageBody(from msg: Message) throws -> EMMessageBody {
        switch msg.type {
        case .text:
            return EMTextMessageBody(text: msg.text ?? "")
        case .image:
            guard let path = msg.attachment?.localPath, !path.isEmpty else {
                throw KitError.invalidState("图片消息缺少本地路径 attachment.localPath")
            }
            let displayName = msg.attachment?.fileName ?? (path as NSString).lastPathComponent
            let body = EMImageMessageBody(localPath: path, displayName: displayName)
            if let w = msg.attachment?.width, let h = msg.attachment?.height, w > 0, h > 0 {
                body.size = CGSize(width: w, height: h)
            }
            return body
        case .voice:
            guard let path = msg.attachment?.localPath, !path.isEmpty else {
                throw KitError.invalidState("语音消息缺少本地路径 attachment.localPath")
            }
            let displayName = msg.attachment?.fileName ?? (path as NSString).lastPathComponent
            let body = EMVoiceMessageBody(localPath: path, displayName: displayName)
            body.duration = Int32(max(1, (msg.attachment?.durationMs ?? 1000) / 1000))
            return body
        case .video:
            guard let path = msg.attachment?.localPath, !path.isEmpty else {
                throw KitError.invalidState("视频消息缺少本地路径 attachment.localPath")
            }
            let displayName = msg.attachment?.fileName ?? (path as NSString).lastPathComponent
            let body = EMVideoMessageBody(localPath: path, displayName: displayName)
            // 自动读取视频真实时长并抽取首帧作为封面缩略图，确保接收端收到 thumbnailRemotePath
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            let realSec = Int(CMTimeGetSeconds(asset.duration).rounded())
            let fallbackSec = max(1, (msg.attachment?.durationMs ?? 1000) / 1000)
            body.duration = Int32(realSec > 0 ? realSec : fallbackSec)

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                let thumbImg = UIImage(cgImage: cgImage)
                if let jpegData = thumbImg.jpegData(compressionQuality: 0.78) {
                    let thumbPath = FileManager.default.temporaryDirectory
                        .appendingPathComponent("emkit_vthumb_\(UUID().uuidString).jpg").path
                    try? jpegData.write(to: URL(fileURLWithPath: thumbPath))
                    body.thumbnailLocalPath = thumbPath
                    body.thumbnailSize = thumbImg.size
                }
            }
            return body
        case .file:
            guard let path = msg.attachment?.localPath, !path.isEmpty else {
                throw KitError.invalidState("文件消息缺少本地路径 attachment.localPath")
            }
            let displayName = msg.attachment?.fileName ?? (path as NSString).lastPathComponent
            return EMFileMessageBody(localPath: path, displayName: displayName)
        case .location:
            guard let loc = msg.location else {
                throw KitError.invalidState("位置消息缺少 location 字段")
            }
            return EMLocationMessageBody(
                latitude: loc.latitude,
                longitude: loc.longitude,
                address: loc.address ?? "",
                buildingName: loc.name ?? ""
            )
        case .userCard:
            guard let card = msg.card else {
                throw KitError.invalidState("名片消息缺少 card 字段")
            }
            var customExt: [String: String] = ["uid": card.userId]
            if let nick = card.nickname { customExt["nickname"] = nick }
            if let avatar = card.avatarUrl { customExt["avatar"] = avatar }
            return EMCustomMessageBody(event: MessageTypeIds.userCard, customExt: customExt)
        case .combine:
            guard let combine = msg.combine else {
                throw KitError.invalidState("合并转发消息缺少 combine 字段")
            }
            // 从 ext["combineMessageIds"] 读取原消息 ID 列表（以逗号分隔）
            let rawIds = msg.ext["combineMessageIds"] ?? ""
            let idList = rawIds.split(separator: ",").map(String.init).filter { !$0.isEmpty }
            return EMCombineMessageBody(
                title: combine.title,
                summary: combine.summary,
                compatibleText: combine.compatibleText ?? "[聊天记录] 请升级客户端查看",
                messageIdList: idList
            )
        case .notice:
            // 系统灰条消息编码为自定义 notice 消息体
            let notice = msg.notice ?? NoticeBody(
                segments: [NoticeSegment(kind: .text, text: msg.text ?? "")],
                fallbackText: msg.text
            )
            var customExt: [String: String] = [
                NoticeCodec.fallbackKey: notice.plainText,
            ]
            if let encoded = NoticeCodec.encode(notice) {
                customExt[NoticeCodec.bodyKey] = encoded
            }
            return EMCustomMessageBody(event: MessageTypeIds.notice, customExt: customExt)
        }
    }

    /// 正在上传中的附件进度（trackingId/localId -> 0...100）
    public private(set) var uploadProgress: [String: Int] = [:]
    private var uploadProgressListeners: [([String: Int]) -> Void] = []

    /// 订阅全附件发送上传进度变更
    public func subscribeUploadProgress(_ listener: @escaping ([String: Int]) -> Void) {
        uploadProgressListeners.append(listener)
        listener(uploadProgress)
    }

    private func updateUploadProgress(id: String, percent: Int?) {
        if let percent {
            uploadProgress[id] = max(0, min(100, percent))
        } else {
            uploadProgress.removeValue(forKey: id)
        }
        let snapshot = uploadProgress
        uploadProgressListeners.forEach { $0(snapshot) }
    }

    public func sendSdkMessage(
        conversationId: String,
        from: String,
        to: String,
        body: EMMessageBody,
        ext: [String: String]?,
        type: ConversationType,
        trackingId: String? = nil,
        isNeedReadReceipt: Bool = false
    ) async throws -> (sent: EMChatMessage, localId: String) {
        var sdkExt: [String: Any]? = nil
        if let ext, !ext.isEmpty {
            var d: [String: Any] = [:]
            for (k, v) in ext { d[k] = v }
            sdkExt = d
        }
        let msg = EMChatMessage(conversationID: conversationId, from: from, to: to, body: body, ext: sdkExt)
        msg.chatType = type == .group ? .groupChat : .chat
        // 若发送前要求已读回执（单聊或群聊），同步设置到 HyphenateChat 5.2.0 消息属性
        msg.isNeedReadReceipt = isNeedReadReceipt
        let localId = msg.messageId
        let progressKey = trackingId ?? localId
        let hasAttachment = body is EMFileMessageBody
        if hasAttachment {
            updateUploadProgress(id: progressKey, percent: 0)
        }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(EMChatMessage, String), Error>) in
            EMClient.shared().chatManager?.send(
                msg,
                progress: { progress in
                    guard hasAttachment else { return }
                    let pct = Int(progress)
                    Task { @MainActor in
                        self.updateUploadProgress(id: progressKey, percent: pct)
                    }
                },
                completion: { sent, error in
                    Task { @MainActor in
                        if hasAttachment {
                            self.updateUploadProgress(id: progressKey, percent: nil)
                        }
                    }
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume(returning: (sent ?? msg, localId))
                    }
                }
            )
        }
    }

    /// 重发失败消息（5.2.0 通过再次调用 chatManager.send 实现）
    public func resendSdkMessage(messageId: String) async throws -> Message {
        guard let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) else {
            throw KitError.invalidState("未在本地找到待重发消息: \(messageId)")
        }
        let sent: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.send(sdkMsg, progress: nil) { result, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume(returning: result ?? sdkMsg)
                }
            }
        }
        let confirmed = messageFromSdk(sent)
        replaceLocalWithServer(localId: messageId, serverMessage: confirmed)
        await loadConversationListFromSdk()
        return confirmed
    }

    /// 撤回消息并从本地窗口移除
    public func recallMessage(messageId: String) async throws {
        let convId = EMClient.shared().chatManager?.getMessageWithMessageId(messageId)?.conversationId
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().chatManager?.recallMessage(withMessageId: messageId, ext: nil) { error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if let convId {
            removeMessageFromWindow(conversationId: convId, messageId: messageId)
        } else {
            for key in messageWindows.keys {
                removeMessageFromWindow(conversationId: key, messageId: messageId)
            }
        }
        await loadConversationListFromSdk()
    }

    /// 删除单条本地消息
    public func deleteMessage(messageId: String) async throws {
        guard let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) else {
            for key in messageWindows.keys {
                removeMessageFromWindow(conversationId: key, messageId: messageId)
            }
            return
        }
        let convId = sdkMsg.conversationId
        let sdkConv = EMClient.shared().chatManager?.getConversation(
            convId,
            type: sdkMsg.chatType == .groupChat ? .groupChat : .chat,
            createIfNotExist: false
        )
        var err: EMError?
        sdkConv?.deleteMessage(withId: messageId, error: &err)
        if let err {
            throw SdkError(err)
        }
        removeMessageFromWindow(conversationId: convId, messageId: messageId)
        await loadConversationListFromSdk()
    }

    private func removeMessageFromWindow(conversationId: String, messageId: String) {
        guard var window = messageWindows[conversationId] else { return }
        window.removeAll { $0.messageId == messageId || $0.localId == messageId }
        messageWindows[conversationId] = window
        notifyMessageListeners(conversationId: conversationId)
    }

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

    /// 下载消息附件并返回本地文件路径（支持实时回调 0...100 进度，下载完成后自动刷新内存消息窗口）
    public func downloadAttachment(
        messageId: String,
        onProgress: (@MainActor @Sendable (Int) -> Void)? = nil
    ) async throws -> String {
        guard let sdkMsg = EMClient.shared().chatManager?.getMessageWithMessageId(messageId) else {
            throw KitError.invalidState("未找到消息: \(messageId)")
        }
        let downloaded: EMChatMessage = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().chatManager?.downloadMessageAttachment(
                sdkMsg,
                progress: { progress in
                    let pct = Int(progress)
                    Task { @MainActor in
                        onProgress?(pct)
                    }
                },
                completion: { msg, error in
                    if let error {
                        cont.resume(throwing: SdkError(error))
                    } else {
                        cont.resume(returning: msg ?? sdkMsg)
                    }
                }
            )
        }
        // 下载完成后同步更新数据层缓存与窗口，驱动气泡自动切换为已下载播放态
        let converted = messageFromSdk(downloaded)
        replaceLocalWithServer(localId: converted.messageId, serverMessage: converted)
        if let fileBody = downloaded.body as? EMFileMessageBody, let localPath = fileBody.localPath {
            return localPath
        }
        return ""
    }

    // MARK: - 联系人与好友申请操作

    @discardableResult
    public func loadContactsFromLocal() -> [User] {
        let ids = EMClient.shared().contactManager?.getContacts() ?? []
        let list = ids.map { uid -> User in
            userCache[uid] ?? User(userId: uid)
        }
        contacts = list
        notifyContactListeners()
        // 自动批量补齐通讯录好友的头像与昵称
        ensureUserProfiles(for: ids)
        return list
    }

    public func sendContactRequest(userId: String, reason: String?) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().contactManager?.addContact(userId, message: reason) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
    }

    public func acceptContactRequest(userId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().contactManager?.approveFriendRequest(fromUser: userId) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if let idx = contactRequests.firstIndex(where: { $0.userId == userId }) {
            contactRequests[idx].status = .accepted
            notifyContactRequestListeners()
        }
        loadContactsFromLocal()
    }

    public func declineContactRequest(userId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().contactManager?.declineFriendRequest(fromUser: userId) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        if let idx = contactRequests.firstIndex(where: { $0.userId == userId }) {
            contactRequests[idx].status = .declined
            notifyContactRequestListeners()
        }
    }

    public func removeContact(userId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().contactManager?.deleteContact(userId, isDeleteConversation: false) { _, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else {
                    cont.resume()
                }
            }
        }
        contacts.removeAll { $0.userId == userId }
        notifyContactListeners()
    }

    // MARK: - 群组操作

    @discardableResult
    public func loadJoinedGroupsFromLocal() -> [Group] {
        let sdkGroups = EMClient.shared().groupManager?.getJoinedGroups() ?? []
        let models = sdkGroups.map { groupFromSdk($0) }
        groups = models
        notifyGroupListeners()
        return models
    }

    public func fetchGroupInfo(groupId: String) async throws -> Group {
        let sdkGroup: EMGroup = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().groupManager?.getGroupSpecificationFromServer(withId: groupId, fetchMembers: true) { group, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let group {
                    cont.resume(returning: group)
                } else {
                    cont.resume(throwing: KitError.invalidState("获取群信息为空: \(groupId)"))
                }
            }
        }
        let model = groupFromSdk(sdkGroup)
        upsertGroup(model)
        syncMembersFromSdkGroup(sdkGroup)
        return model
    }

    public func createGroup(name: String, description: String?, memberIds: [String], allowMemberInvite: Bool = true) async throws -> Group {
        let configs = EMGroupConfigs()
        configs.maxUsers = 200
        configs.isPublic = false
        configs.allowInvites = allowMemberInvite
        configs.isInviteNeedConfirm = false
        let sdkGroup: EMGroup = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().groupManager?.createGroup(
                withSubject: name,
                avatar: nil,
                description: description ?? "",
                invitees: memberIds,
                message: nil,
                setting: configs
            ) { group, error in
                if let error {
                    cont.resume(throwing: SdkError(error))
                } else if let group {
                    cont.resume(returning: group)
                } else {
                    cont.resume(throwing: KitError.invalidState("建群返回空对象"))
                }
            }
        }
        let model = groupFromSdk(sdkGroup)
        upsertGroup(model)
        syncMembersFromSdkGroup(sdkGroup)
        return model
    }

    public func updateGroupInfo(groupId: String, name: String?, description: String?, announcement: String?) async throws {
        if let name {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                EMClient.shared().groupManager?.updateGroupSubject(name, forGroup: groupId) { _, error in
                    if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
                }
            }
        }
        if let description {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                EMClient.shared().groupManager?.updateDescription(description, forGroup: groupId) { _, error in
                    if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
                }
            }
        }
        if let announcement {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                EMClient.shared().groupManager?.updateGroupAnnouncement(withId: groupId, announcement: announcement) { _, error in
                    if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
                }
            }
        }
        _ = try? await fetchGroupInfo(groupId: groupId)
    }

    public func loadGroupMembers(groupId: String, cursor: String?, limit: Int) async throws -> (items: [GroupMember], nextCursor: String?) {
        let result: EMCursorResult<NSString> = try await withCheckedThrowingContinuation { cont in
            EMClient.shared().groupManager?.getGroupMemberListFromServer(
                withId: groupId,
                cursor: cursor ?? "",
                pageSize: limit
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
        let group = try? await fetchGroupInfo(groupId: groupId)
        let ownerId = group?.ownerId
        let memberIds = (result.list ?? []).map { $0 as String }
        var members = memberIds.map { uid -> GroupMember in
            GroupMember(groupId: groupId, userId: uid, role: uid == ownerId ? .owner : .member)
        }
        if let ownerId, !members.contains(where: { $0.userId == ownerId }) {
            members.insert(GroupMember(groupId: groupId, userId: ownerId, role: .owner), at: 0)
        }
        groupMembers[groupId] = members
        let next = (result.cursor?.isEmpty == false) ? result.cursor : nil
        return (members, next)
    }

    public func addGroupMembers(groupId: String, userIds: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().groupManager?.addMembers(userIds, toGroup: groupId, message: nil) { _, error in
                if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
            }
        }
        _ = try? await fetchGroupInfo(groupId: groupId)
    }

    public func removeGroupMembers(groupId: String, userIds: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().groupManager?.removeMembers(userIds, fromGroup: groupId) { _, error in
                if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
            }
        }
        groupMembers[groupId]?.removeAll { userIds.contains($0.userId) }
        _ = try? await fetchGroupInfo(groupId: groupId)
    }

    public func setGroupAdmin(groupId: String, userId: String, isAdmin: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            if isAdmin {
                EMClient.shared().groupManager?.addAdmin(userId, toGroup: groupId) { _, error in
                    if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
                }
            } else {
                EMClient.shared().groupManager?.removeAdmin(userId, fromGroup: groupId) { _, error in
                    if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
                }
            }
        }
        _ = try? await fetchGroupInfo(groupId: groupId)
    }

    public func leaveGroup(groupId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().groupManager?.leaveGroup(groupId) { error in
                if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
            }
        }
        groups.removeAll { $0.groupId == groupId }
        groupMembers.removeValue(forKey: groupId)
        notifyGroupListeners()
    }

    public func destroyGroup(groupId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().groupManager?.destroyGroup(groupId) { error in
                if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
            }
        }
        groups.removeAll { $0.groupId == groupId }
        groupMembers.removeValue(forKey: groupId)
        notifyGroupListeners()
    }

    public func transferGroupOwner(groupId: String, newOwnerId: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            EMClient.shared().groupManager?.updateGroupOwner(groupId, newOwner: newOwnerId) { _, error in
                if let error { cont.resume(throwing: SdkError(error)) } else { cont.resume() }
            }
        }
        _ = try? await fetchGroupInfo(groupId: groupId)
    }

    // MARK: - 断线重连对账

    public func reconcileAfterReconnect(openConversationId: String?, openType: ConversationType?) async {
        await loadConversationListFromSdk()
        guard let convId = openConversationId, let type = openType else { return }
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
            ) { result, _ in
                let msgList = result?.list
                Task { @MainActor [weak self] in
                    if let msgs = msgList, let self {
                        let models = msgs.map { self.messageFromSdk($0) }
                        var window = self.messageWindows[convId] ?? []
                        for msg in models { self.upsertMessage(&window, message: msg) }
                        self.messageWindows[convId] = self.sortMessages(window)
                        self.notifyMessageListeners(conversationId: convId)
                    }
                    cont.resume()
                }
            }
        }
    }

    // MARK: - 数据订阅

    public func subscribeConversations(_ listener: @escaping ([Conversation]) -> Void) {
        conversationListeners.append(listener)
        listener(conversations)
    }

    public func subscribeMessages(conversationId: String, listener: @escaping ([Message]) -> Void) {
        var list = messageWindowListeners[conversationId] ?? []
        list.append(listener)
        messageWindowListeners[conversationId] = list
        listener(messageWindows[conversationId] ?? [])
    }

    public func removeMessageWindowListeners(conversationId: String) {
        messageWindowListeners.removeValue(forKey: conversationId)
    }

    public func subscribeContacts(_ listener: @escaping ([User]) -> Void) {
        contactListeners.append(listener)
        listener(contacts)
    }

    public func subscribeContactRequests(_ listener: @escaping ([ContactRequest]) -> Void) {
        contactRequestListeners.append(listener)
        listener(contactRequests)
    }

    public func subscribeGroups(_ listener: @escaping ([Group]) -> Void) {
        groupListeners.append(listener)
        listener(groups)
    }

    /// 订阅用户资料缓存（`userCache`）变更，返回订阅令牌用于页面销毁时退订
    @discardableResult
    public func subscribeUsers(_ listener: @escaping ([String: User]) -> Void) -> UUID {
        let token = UUID()
        userListeners[token] = listener
        listener(userCache)
        return token
    }

    /// 取消用户资料缓存订阅
    public func removeUserListener(_ token: UUID) {
        userListeners.removeValue(forKey: token)
    }

    // MARK: - 内部通知与幂等工具

    func notifyConversationListeners() {
        let snapshot = conversations
        for l in conversationListeners { l(snapshot) }
    }

    /// 通知订阅指定会话消息窗口的监听者（供二期扩展文件复用）
    func notifyMessageListeners(conversationId: String) {
        guard let listeners = messageWindowListeners[conversationId] else { return }
        let snapshot = messageWindows[conversationId] ?? []
        for l in listeners { l(snapshot) }
    }

    private func notifyContactListeners() {
        let snapshot = contacts
        for l in contactListeners { l(snapshot) }
    }

    private func notifyContactRequestListeners() {
        let snapshot = contactRequests
        for l in contactRequestListeners { l(snapshot) }
    }

    private func notifyGroupListeners() {
        let snapshot = groups
        for l in groupListeners { l(snapshot) }
    }

    /// 通知所有订阅用户资料缓存的页面实时刷新头像与昵称
    private func notifyUserListeners() {
        let snapshot = userCache
        for l in userListeners.values { l(snapshot) }
    }

    private func sortMessages(_ messages: [Message]) -> [Message] {
        messages.sorted { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.messageId < b.messageId
        }
    }

    private func upsertMessage(_ window: inout [Message], message: Message) {
        if let idx = window.firstIndex(where: { $0.messageId == message.messageId }) {
            window[idx] = message
            return
        }
        if let idx = window.firstIndex(where: { $0.messageId == message.localId || $0.localId == message.localId }) {
            window[idx] = message
            return
        }
        window.append(message)
    }

    private func upsertGroup(_ group: Group) {
        if let idx = groups.firstIndex(where: { $0.groupId == group.groupId }) {
            groups[idx] = group
        } else {
            groups.append(group)
        }
        notifyGroupListeners()
    }

    private func syncMembersFromSdkGroup(_ sdkGroup: EMGroup) {
        let gid = sdkGroup.groupId ?? ""
        let ownerId = sdkGroup.owner
        let adminSet = Set(sdkGroup.adminList ?? [])
        var result: [GroupMember] = []
        if let ownerId, !ownerId.isEmpty {
            result.append(GroupMember(groupId: gid, userId: ownerId, role: .owner))
        }
        for admin in sdkGroup.adminList ?? [] where admin != ownerId {
            result.append(GroupMember(groupId: gid, userId: admin, role: .admin))
        }
        for member in sdkGroup.memberList ?? [] where member != ownerId && !adminSet.contains(member) {
            result.append(GroupMember(groupId: gid, userId: member, role: .member))
        }
        groupMembers[gid] = result
    }

    // MARK: - SDK 模型转换

    public func groupFromSdk(_ sdkGroup: EMGroup) -> Group {
        Group(
            groupId: sdkGroup.groupId ?? "",
            name: sdkGroup.groupName,
            description: sdkGroup.description,
            announcement: sdkGroup.announcement,
            ownerId: sdkGroup.owner,
            memberCount: Int(sdkGroup.occupantsCount)
        )
    }

    public func messageFromSdk(_ sdkMsg: EMChatMessage) -> Message {
        let convType: ConversationType = sdkMsg.chatType == .groupChat ? .group : .single
        let direction: MessageDirection = sdkMsg.direction == .receive ? .receive : .send
        let status: MessageStatus
        if direction == .receive {
            status = .received
        } else {
            switch sdkMsg.status {
            case .pending, .delivering: status = .sending
            case .succeed: status = .sent
            case .failed: status = .failed
            @unknown default: status = .sent
            }
        }

        var extMap: [String: String] = [:]
        if let ext = sdkMsg.ext as? [String: Any] {
            for (k, v) in ext {
                if let str = v as? String {
                    extMap[k] = str
                } else if JSONSerialization.isValidJSONObject(v),
                          let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
                          let jsonStr = String(data: data, encoding: .utf8) {
                    extMap[k] = jsonStr
                } else {
                    extMap[k] = "\(v)"
                }
            }
        }

        var msgType: MessageType = .text
        var text: String? = nil
        var attachment: Attachment? = nil
        var location: Location? = nil
        var card: UserCard? = nil
        var combine: CombineBody? = nil
        var notice: NoticeBody? = nil
        var translation: TranslationResult? = translations[sdkMsg.messageId]

        switch sdkMsg.body {
        case let b as EMTextMessageBody:
            msgType = .text
            text = b.text
            if translation == nil, let transDict = b.translations, let first = transDict.first {
                translation = TranslationResult(
                    messageId: sdkMsg.messageId,
                    languageCode: first.key,
                    translatedText: first.value
                )
            }
        case let b as EMCombineMessageBody:
            msgType = .combine
            combine = CombineBody(
                title: b.title ?? "聊天记录",
                summary: b.summary ?? "",
                compatibleText: b.compatibleText,
                remoteUrl: b.remotePath,
                secret: b.secretKey,
                localPath: b.localPath
            )
        case let b as EMImageMessageBody:
            msgType = .image
            attachment = Attachment(
                remoteUrl: b.remotePath,
                localPath: b.localPath,
                thumbnailUrl: b.thumbnailRemotePath,
                fileName: b.displayName,
                mimeType: "image/jpeg",
                sizeBytes: Int(b.fileLength),
                width: Int(b.size.width),
                height: Int(b.size.height),
                durationMs: nil
            )
        case let b as EMVoiceMessageBody:
            msgType = .voice
            attachment = Attachment(
                remoteUrl: b.remotePath,
                localPath: b.localPath,
                fileName: b.displayName,
                mimeType: "audio/mpeg",
                sizeBytes: Int(b.fileLength),
                durationMs: Int(b.duration) * 1000
            )
        case let b as EMVideoMessageBody:
            msgType = .video
            let thumbSource = (b.thumbnailRemotePath?.isEmpty == false)
                ? b.thumbnailRemotePath
                : b.thumbnailLocalPath
            attachment = Attachment(
                remoteUrl: b.remotePath,
                localPath: b.localPath,
                thumbnailUrl: thumbSource,
                fileName: b.displayName,
                mimeType: "video/mp4",
                sizeBytes: Int(b.fileLength),
                width: Int(b.thumbnailSize.width),
                height: Int(b.thumbnailSize.height),
                durationMs: Int(b.duration) * 1000
            )
        case let b as EMFileMessageBody:
            msgType = .file
            attachment = Attachment(
                remoteUrl: b.remotePath,
                localPath: b.localPath,
                fileName: b.displayName,
                sizeBytes: Int(b.fileLength)
            )
        case let b as EMLocationMessageBody:
            msgType = .location
            location = Location(
                latitude: b.latitude,
                longitude: b.longitude,
                name: b.buildingName,
                address: b.address
            )
        case let b as EMCustomMessageBody:
            if b.event == MessageTypeIds.userCard {
                msgType = .userCard
                let uid = b.customExt["uid"] ?? ""
                card = UserCard(
                    userId: uid,
                    nickname: b.customExt["nickname"],
                    avatarUrl: b.customExt["avatar"]
                )
            } else if b.event == MessageTypeIds.notice {
                // 解析本地/远端系统灰条自定义消息
                msgType = .notice
                notice = NoticeCodec.decode(from: b.customExt)
                text = notice?.plainText
            } else {
                msgType = .text
                // 保留自定义事件名与 customExt 字段，供宿主按 customEvent 注册全局消息气泡渲染器
                if let event = b.event, !event.isEmpty {
                    extMap["__customEvent"] = event
                }
                if let customExt = b.customExt {
                    for (ck, cv) in customExt {
                        extMap[ck] = cv
                    }
                }
                if let summary = b.customExt?["summaryText"], !summary.isEmpty {
                    text = summary
                } else {
                    text = "[\(b.event ?? "自定义消息")]"
                }
            }
        default:
            msgType = .text
            text = ""
        }

        // 解析引用扩展字段 ext["msgQuote"]
        let quote = QuoteCodec.decode(from: sdkMsg.ext as? [String: Any])
            ?? QuoteCodec.decode(fromStringExt: extMap)

        // 解析编辑状态（SDK 5.2.0 在 body.operatorCount / operationTime 中维护）
        let opCount = sdkMsg.body.operatorCount
        let opTime = Int(sdkMsg.body.operationTime)
        let isEdited: Bool? = (opCount > 0 || opTime > 0) ? true : nil
        let editedAt: Int? = opTime > 0 ? opTime : nil

        // 解析置顶状态
        let isPinned: Bool? = (sdkMsg.pinnedInfo != nil) ? true : nil

        // 解析 Reaction 列表（优先合并内存缓存）
        let sdkReactions: [ReactionItem]? = sdkMsg.reactionList?.compactMap { r in
            guard let name = r.reaction, !name.isEmpty else { return nil }
            return ReactionItem(
                reaction: name,
                count: Int(r.count),
                isAddedBySelf: r.isAddedBySelf,
                userList: r.userList ?? []
            )
        }
        let reactions = messageReactions[sdkMsg.messageId] ?? (sdkReactions?.isEmpty == false ? sdkReactions : nil)

        // 解析群话题概览
        let threadInfo: ChatThreadInfo? = sdkMsg.chatThread.map { threadFromSdk($0) }
            ?? threadsById.values.first(where: { $0.messageId == sdkMsg.messageId })

        let ts = Int(sdkMsg.timestamp)
        let localTs = Int(sdkMsg.localTime)
        return Message(
            messageId: sdkMsg.messageId,
            localId: sdkMsg.messageId,
            conversationId: sdkMsg.conversationId,
            conversationType: convType,
            from: sdkMsg.from,
            to: sdkMsg.to,
            type: msgType,
            text: text,
            attachment: attachment,
            location: location,
            card: card,
            combine: combine,
            quote: quote,
            isEdited: isEdited,
            editedAt: editedAt,
            isPinned: isPinned,
            reactions: reactions,
            threadInfo: threadInfo,
            translation: translation,
            timestamp: ts,
            localTimestamp: localTs > 0 ? localTs : ts,
            status: status,
            direction: direction,
            ext: extMap,
            notice: notice,
            isListened: msgType == .voice ? sdkMsg.isListened : nil,
            isNeedGroupAck: sdkMsg.isNeedReadReceipt ? true : nil,
            groupAckCount: sdkMsg.groupReadReceiptCount > 0 ? Int(sdkMsg.groupReadReceiptCount) : nil,
            isReadAcked: sdkMsg.isPeerRead ? true : nil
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
        Task { @MainActor [weak self] in
            self?.connectionChangedListeners.forEach { $0(state) }
            Kit.shared.emitEvent(EventNames.connectionChanged, payload: ConnectionChangedPayload(state: state))
        }
    }

    nonisolated public func tokenWillExpire(_ aErrorCode: EMErrorCode) {
        Task { @MainActor [weak self] in
            Kit.shared.emitEvent(EventNames.authTokenWillExpire, payload: ())
            guard let self, let uid = self.currentUserId, let provider = self.config?.tokenProvider else { return }
            if let (newToken, _) = try? await provider(uid) {
                try? await EMClient.shared().renewToken(newToken)
            }
        }
    }

    nonisolated public func tokenDidExpire(_ aErrorCode: EMErrorCode) {
        Task { @MainActor in
            Kit.shared.emitEvent(EventNames.authTokenExpired, payload: ())
        }
    }

    nonisolated public func onOfflineMessageSyncStart() {}

    nonisolated public func onOfflineMessageSyncFinish() {
        Task { @MainActor [weak self] in
            await self?.loadConversationListFromSdk()
        }
    }

    nonisolated public func syncDataFinished(_ error: EMError?, type: EMDataSyncType) {
        if error == nil {
            Task { @MainActor [weak self] in
                await self?.loadConversationListFromSdk()
                self?.loadContactsFromLocal()
                self?.loadJoinedGroupsFromLocal()
            }
        }
    }
}

// MARK: - EMChatManagerDelegate

extension SdkBridge: EMChatManagerDelegate {
    nonisolated public func messagesDidReceive(_ aMessages: [EMChatMessage]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for sdkMsg in aMessages {
                let rawMsg = self.messageFromSdk(sdkMsg)
                // 经过收消息后中间件管道
                guard let msg = try? await Kit.shared.applyAfterReceiveMiddlewares(rawMsg) else { continue }
                let convId = msg.conversationId
                var windowWasOpen = false
                if var window = self.messageWindows[convId] {
                    windowWasOpen = true
                    self.upsertMessage(&window, message: msg)
                    self.messageWindows[convId] = self.sortMessages(window)
                    self.notifyMessageListeners(conversationId: convId)
                }
                await self.loadConversationListFromSdk()
                if windowWasOpen {
                    try? await self.markConversationRead(conversationId: convId)
                }
            }
        }
    }

    nonisolated public func messagesInfoDidRecall(_ aRecallMessagesInfo: [EMRecallMessageInfo]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for info in aRecallMessagesInfo {
                let msgId = info.recallMessageId
                let recallBy = info.recallBy
                // 先记录所属会话信息，便于撤回后派发系统灰条事件
                var targetConvId: String? = info.recallMessage?.conversationId
                var targetConvType: ConversationType = (info.recallMessage?.chatType == .groupChat) ? .group : .single
                if targetConvId == nil, let found = self.findMessage(messageId: msgId) {
                    targetConvId = found.conversationId
                    targetConvType = found.conversationType
                }
                for (convId, _) in self.messageWindows {
                    self.removeMessageFromWindow(conversationId: convId, messageId: msgId)
                }
                if let convId = targetConvId, !convId.isEmpty {
                    NotificationCenter.default.post(
                        name: EMKitChatNotifications.sdkNoticeEvent,
                        object: nil,
                        userInfo: [
                            "kind": "recall",
                            "conversationId": convId,
                            "conversationType": targetConvType.rawValue,
                            "userId": recallBy,
                            "messageId": msgId,
                        ]
                    )
                }
            }
            await self.loadConversationListFromSdk()
        }
    }

    nonisolated public func messageStatusDidChange(_ aMessage: EMChatMessage, error aError: EMError?) {}

    nonisolated public func onMessageContentChanged(_ message: EMChatMessage, operatorId: String, operationTime: UInt) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let newText = (message.body as? EMTextMessageBody)?.text ?? ""
            self.applyMessageEdited(
                conversationId: message.conversationId,
                messageId: message.messageId,
                text: newText,
                editedAt: Int(operationTime)
            )
        }
    }

    nonisolated public func onMessagePinChanged(_ messageId: String, conversationId: String, operation pinOperation: EMMessagePinOperation, pinInfo: EMMessagePinInfo) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.applyMessagePinnedChanged(
                conversationId: conversationId,
                messageId: messageId,
                pinned: pinOperation == .pin,
                operatorId: pinInfo.operatorId,
                timestamp: Int(pinInfo.pinTime)
            )
        }
    }

    nonisolated public func messageReactionDidChange(_ changes: [EMMessageReactionChange]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for change in changes {
                guard let msgId = change.messageId, !msgId.isEmpty else { continue }
                let convId = change.conversationId ?? ""
                let items = (change.reactions ?? []).compactMap { r -> ReactionItem? in
                    guard let name = r.reaction, !name.isEmpty else { return nil }
                    return ReactionItem(
                        reaction: name,
                        count: Int(r.count),
                        isAddedBySelf: r.isAddedBySelf,
                        userList: r.userList ?? []
                    )
                }
                self.applyMessageReactions(conversationId: convId, messageId: msgId, reactions: items)
            }
        }
    }

    nonisolated public func onMessageReadReceipts(_ aReceipts: [EMMessageReadReceipt]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for receipt in aReceipts {
                self.applyMessageReadReceipt(
                    conversationId: receipt.conversationId,
                    messageId: receipt.messageId,
                    isPeerRead: receipt.isPeerReceipt,
                    groupAckCount: receipt.readCount > 0 ? receipt.readCount : nil
                )
            }
        }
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

// MARK: - EMContactManagerDelegate

extension SdkBridge: EMContactManagerDelegate {
    nonisolated public func friendRequestDidReceive(fromUser aUsername: String, message aMessage: String?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let req = ContactRequest(
                userId: aUsername,
                nickname: self.userCache[aUsername]?.nickname,
                avatarUrl: self.userCache[aUsername]?.avatarUrl,
                reason: aMessage,
                timestamp: Int(Date().timeIntervalSince1970 * 1000),
                status: .pending
            )
            // 同一人多次申请只保留最新一条
            self.contactRequests.removeAll { $0.userId == aUsername }
            self.contactRequests.insert(req, at: 0)
            self.notifyContactRequestListeners()
        }
    }

    nonisolated public func friendshipDidAdd(byUser aUsername: String) {
        Task { @MainActor [weak self] in
            self?.loadContactsFromLocal()
            // 通知 builtin.notice 插件自动写入添加好友提示灰条（内置防本端双写去重）
            NotificationCenter.default.post(
                name: EMKitChatNotifications.sdkNoticeEvent,
                object: nil,
                userInfo: [
                    "kind": "friendAdded",
                    "conversationId": aUsername,
                    "conversationType": ConversationType.single.rawValue,
                    "userId": aUsername,
                ]
            )
        }
    }

    nonisolated public func friendshipDidRemove(byUser aUsername: String) {
        Task { @MainActor [weak self] in
            self?.contacts.removeAll { $0.userId == aUsername }
            self?.notifyContactListeners()
        }
    }
}

// MARK: - EMGroupManagerDelegate

extension SdkBridge: EMGroupManagerDelegate {
    nonisolated public func groupListDidUpdate(_ aGroupList: [EMGroup]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.groups = aGroupList.map { self.groupFromSdk($0) }
            self.notifyGroupListeners()
        }
    }

    nonisolated public func groupSpecificationDidUpdate(_ aGroup: EMGroup) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.upsertGroup(self.groupFromSdk(aGroup))
            self.syncMembersFromSdkGroup(aGroup)
        }
    }
}
