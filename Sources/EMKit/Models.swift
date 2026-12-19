import Foundation

// MARK: - Kit entity models (由 kit 数据层定义，catalog 中引用)

/// 消息发送状态
public enum MessageStatus: String, Sendable, Equatable {
    case sending
    case sent
    case failed
    case received
}

/// 消息实体（kit 数据层定义）
public struct Message: Sendable, Equatable {
    /// 主键：服务端 id（发送中时为本地 id，确认后替换）
    public var messageId: String
    /// 发送中消息的本地 id 别名（发送成功后保留，用于去重）
    public var localId: String?
    public var conversationId: String
    public var conversationType: ConversationType
    public var from: String
    public var to: String
    /// 服务端时间戳（毫秒）
    public var timestamp: Int64
    public var text: String?
    public var status: MessageStatus
    /// 消息扩展字段
    public var ext: [String: String]?

    public init(
        messageId: String,
        localId: String? = nil,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        timestamp: Int64,
        text: String? = nil,
        status: MessageStatus,
        ext: [String: String]? = nil
    ) {
        self.messageId = messageId
        self.localId = localId
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.from = from
        self.to = to
        self.timestamp = timestamp
        self.text = text
        self.status = status
        self.ext = ext
    }
}

/// 会话实体（kit 数据层定义）
public struct Conversation: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var unreadCount: Int
    public var latestMessage: Message?
    public var isPinned: Bool

    public init(
        conversationId: String,
        type: ConversationType,
        unreadCount: Int,
        latestMessage: Message? = nil,
        isPinned: Bool = false
    ) {
        self.conversationId = conversationId
        self.type = type
        self.unreadCount = unreadCount
        self.latestMessage = latestMessage
        self.isPinned = isPinned
    }
}

/// 用户资料实体（kit 数据层定义）
public struct User: Sendable, Equatable {
    public var userId: String
    public var nickname: String?
    public var avatarUrl: String?

    public init(userId: String, nickname: String? = nil, avatarUrl: String? = nil) {
        self.userId = userId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
    }
}

/// 好友申请实体（kit 数据层定义）
public struct ContactRequest: Sendable, Equatable {
    public var userId: String
    public var reason: String?
    public var timestamp: Int64

    public init(userId: String, reason: String? = nil, timestamp: Int64 = 0) {
        self.userId = userId
        self.reason = reason
        self.timestamp = timestamp
    }
}

/// 群组实体（kit 数据层定义）
public struct Group: Sendable, Equatable {
    public var groupId: String
    public var name: String?

    public init(groupId: String, name: String? = nil) {
        self.groupId = groupId
        self.name = name
    }
}

/// 群成员实体（kit 数据层定义）
public struct GroupMember: Sendable, Equatable {
    public var groupId: String
    public var userId: String

    public init(groupId: String, userId: String) {
        self.groupId = groupId
        self.userId = userId
    }
}
