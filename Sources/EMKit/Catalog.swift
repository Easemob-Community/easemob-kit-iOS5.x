// 由 tools/catalog/gen.mjs 根据 spec/catalog.json 生成，请勿手工修改。
// catalog version 0.5.0

import Foundation

/// 会话类型（一期不含聊天室）
public enum ConversationType: String, CaseIterable, Sendable {
    case single = "single"
    case group = "group"
}

/// 选择成员时的候选来源
public enum CandidateSource: String, CaseIterable, Sendable {
    case contacts = "contacts"
    case groupMembers = "groupMembers"
}

/// 拍摄模式
public enum CaptureMode: String, CaseIterable, Sendable {
    case photo = "photo"
    case video = "video"
}

/// 系统权限
public enum PermissionKind: String, CaseIterable, Sendable {
    case camera = "camera"
    case photoLibrary = "photoLibrary"
    case microphone = "microphone"
    case location = "location"
}

/// 连接状态
public enum ConnectionState: String, CaseIterable, Sendable {
    case connecting = "connecting"
    case connected = "connected"
    case disconnected = "disconnected"
}

/// 消息类型，取值与 messageTypes 一致
public enum MessageType: String, CaseIterable, Sendable {
    case text = "text"
    case image = "image"
    case voice = "voice"
    case video = "video"
    case file = "file"
    case location = "location"
    case userCard = "userCard"
    case combine = "combine"
    case notice = "notice"
}

/// 消息状态
public enum MessageStatus: String, CaseIterable, Sendable {
    case sending = "sending"
    case sent = "sent"
    case failed = "failed"
    case received = "received"
}

/// 消息方向
public enum MessageDirection: String, CaseIterable, Sendable {
    case send = "send"
    case receive = "receive"
}

/// 群成员角色
public enum GroupMemberRole: String, CaseIterable, Sendable {
    case owner = "owner"
    case admin = "admin"
    case member = "member"
}

/// 好友申请状态
public enum ContactRequestStatus: String, CaseIterable, Sendable {
    case pending = "pending"
    case accepted = "accepted"
    case declined = "declined"
}

/// 系统灰条提示消息中的富文本片段类型
public enum NoticeSegmentKind: String, CaseIterable, Sendable {
    case text = "text"
    case user = "user"
    case action = "action"
}

/// 会话
public struct Conversation: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var unreadCount: Int
    public var lastMessage: Message?
    public var lastMessageAt: Int
    public var isPinned: Bool
    public var isMuted: Bool
    public var name: String?
    public var avatarUrl: String?
    public var hasMentionMe: Bool?

    public init(conversationId: String, type: ConversationType, unreadCount: Int, lastMessage: Message? = nil, lastMessageAt: Int, isPinned: Bool, isMuted: Bool, name: String? = nil, avatarUrl: String? = nil, hasMentionMe: Bool? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.unreadCount = unreadCount
        self.lastMessage = lastMessage
        self.lastMessageAt = lastMessageAt
        self.isPinned = isPinned
        self.isMuted = isMuted
        self.name = name
        self.avatarUrl = avatarUrl
        self.hasMentionMe = hasMentionMe
    }
}

/// 消息（主键 messageId；发送中为本地 id，确认后换成服务端 id，localId 保留为别名）
public struct Message: Sendable, Equatable {
    public var messageId: String
    public var localId: String
    public var conversationId: String
    public var conversationType: ConversationType
    public var from: String
    public var to: String
    public var type: MessageType
    public var text: String?
    public var attachment: Attachment?
    public var location: Location?
    public var card: UserCard?
    public var combine: CombineBody?
    public var quote: QuoteRef?
    public var isEdited: Bool?
    public var editedAt: Int?
    public var isPinned: Bool?
    public var reactions: [ReactionItem]?
    public var threadInfo: ChatThreadInfo?
    public var translation: TranslationResult?
    public var timestamp: Int
    public var localTimestamp: Int
    public var status: MessageStatus
    public var direction: MessageDirection
    public var ext: [String: String]
    public var notice: NoticeBody?
    public var isListened: Bool?
    public var isNeedGroupAck: Bool?
    public var groupAckCount: Int?
    public var isReadAcked: Bool?

    public init(messageId: String, localId: String, conversationId: String, conversationType: ConversationType, from: String, to: String, type: MessageType, text: String? = nil, attachment: Attachment? = nil, location: Location? = nil, card: UserCard? = nil, combine: CombineBody? = nil, quote: QuoteRef? = nil, isEdited: Bool? = nil, editedAt: Int? = nil, isPinned: Bool? = nil, reactions: [ReactionItem]? = nil, threadInfo: ChatThreadInfo? = nil, translation: TranslationResult? = nil, timestamp: Int, localTimestamp: Int, status: MessageStatus, direction: MessageDirection, ext: [String: String], notice: NoticeBody? = nil, isListened: Bool? = nil, isNeedGroupAck: Bool? = nil, groupAckCount: Int? = nil, isReadAcked: Bool? = nil) {
        self.messageId = messageId
        self.localId = localId
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.from = from
        self.to = to
        self.type = type
        self.text = text
        self.attachment = attachment
        self.location = location
        self.card = card
        self.combine = combine
        self.quote = quote
        self.isEdited = isEdited
        self.editedAt = editedAt
        self.isPinned = isPinned
        self.reactions = reactions
        self.threadInfo = threadInfo
        self.translation = translation
        self.timestamp = timestamp
        self.localTimestamp = localTimestamp
        self.status = status
        self.direction = direction
        self.ext = ext
        self.notice = notice
        self.isListened = isListened
        self.isNeedGroupAck = isNeedGroupAck
        self.groupAckCount = groupAckCount
        self.isReadAcked = isReadAcked
    }
}

/// 用户资料（主键 userId）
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

/// 好友申请（主键 userId，同一人多次申请只保留最新一条）
public struct ContactRequest: Sendable, Equatable {
    public var userId: String
    public var nickname: String?
    public var avatarUrl: String?
    public var reason: String?
    public var timestamp: Int
    public var status: ContactRequestStatus

    public init(userId: String, nickname: String? = nil, avatarUrl: String? = nil, reason: String? = nil, timestamp: Int, status: ContactRequestStatus) {
        self.userId = userId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.reason = reason
        self.timestamp = timestamp
        self.status = status
    }
}

/// 群组（主键 groupId）
public struct Group: Sendable, Equatable {
    public var groupId: String
    public var name: String?
    public var description: String?
    public var announcement: String?
    public var ownerId: String?
    public var memberCount: Int

    public init(groupId: String, name: String? = nil, description: String? = nil, announcement: String? = nil, ownerId: String? = nil, memberCount: Int) {
        self.groupId = groupId
        self.name = name
        self.description = description
        self.announcement = announcement
        self.ownerId = ownerId
        self.memberCount = memberCount
    }
}

/// 群成员（主键 groupId + userId）
public struct GroupMember: Sendable, Equatable {
    public var groupId: String
    public var userId: String
    public var role: GroupMemberRole

    public init(groupId: String, userId: String, role: GroupMemberRole) {
        self.groupId = groupId
        self.userId = userId
        self.role = role
    }
}

/// 位置，坐标使用 GCJ-02
public struct Location: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var name: String?
    public var address: String?

    public init(latitude: Double, longitude: Double, name: String? = nil, address: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
        self.address = address
    }
}

/// 消息附件（图片、语音、视频、文件），按消息类型填写需要的字段
public struct Attachment: Sendable, Equatable {
    public var remoteUrl: String?
    public var localPath: String?
    public var thumbnailUrl: String?
    public var fileName: String?
    public var mimeType: String?
    public var sizeBytes: Int?
    public var width: Int?
    public var height: Int?
    public var durationMs: Int?

    public init(remoteUrl: String? = nil, localPath: String? = nil, thumbnailUrl: String? = nil, fileName: String? = nil, mimeType: String? = nil, sizeBytes: Int? = nil, width: Int? = nil, height: Int? = nil, durationMs: Int? = nil) {
        self.remoteUrl = remoteUrl
        self.localPath = localPath
        self.thumbnailUrl = thumbnailUrl
        self.fileName = fileName
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.width = width
        self.height = height
        self.durationMs = durationMs
    }
}

/// 选择或录制得到的本地文件
public struct MediaFile: Sendable, Equatable {
    public var localPath: String
    public var mimeType: String?
    public var fileName: String?
    public var sizeBytes: Int?
    public var width: Int?
    public var height: Int?
    public var durationMs: Int?

    public init(localPath: String, mimeType: String? = nil, fileName: String? = nil, sizeBytes: Int? = nil, width: Int? = nil, height: Int? = nil, durationMs: Int? = nil) {
        self.localPath = localPath
        self.mimeType = mimeType
        self.fileName = fileName
        self.sizeBytes = sizeBytes
        self.width = width
        self.height = height
        self.durationMs = durationMs
    }
}

/// 名片消息内容（自定义消息 userCard）
public struct UserCard: Sendable, Equatable {
    public var userId: String
    public var nickname: String?
    public var avatarUrl: String?

    public init(userId: String, nickname: String? = nil, avatarUrl: String? = nil) {
        self.userId = userId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
    }
}

/// 合并转发消息体（COMBINE）
public struct CombineBody: Sendable, Equatable {
    public var title: String
    public var summary: String
    public var compatibleText: String?
    public var remoteUrl: String?
    public var secret: String?
    public var localPath: String?

    public init(title: String, summary: String, compatibleText: String? = nil, remoteUrl: String? = nil, secret: String? = nil, localPath: String? = nil) {
        self.title = title
        self.summary = summary
        self.compatibleText = compatibleText
        self.remoteUrl = remoteUrl
        self.secret = secret
        self.localPath = localPath
    }
}

/// 引用回复元数据（存入消息扩展字段 msgQuote）
public struct QuoteRef: Sendable, Equatable {
    public var msgId: String
    public var msgSender: String
    public var msgType: MessageType
    public var msgPreview: String

    public init(msgId: String, msgSender: String, msgType: MessageType, msgPreview: String) {
        self.msgId = msgId
        self.msgSender = msgSender
        self.msgType = msgType
        self.msgPreview = msgPreview
    }
}

/// 单条消息的表情回应汇总
public struct ReactionItem: Sendable, Equatable {
    public var reaction: String
    public var count: Int
    public var isAddedBySelf: Bool
    public var userList: [String]

    public init(reaction: String, count: Int, isAddedBySelf: Bool, userList: [String]) {
        self.reaction = reaction
        self.count = count
        self.isAddedBySelf = isAddedBySelf
        self.userList = userList
    }
}

/// 会话置顶消息信息
public struct PinnedMessageInfo: Sendable, Equatable {
    public var messageId: String
    public var conversationId: String
    public var operatorId: String
    public var pinnedAt: Int

    public init(messageId: String, conversationId: String, operatorId: String, pinnedAt: Int) {
        self.messageId = messageId
        self.conversationId = conversationId
        self.operatorId = operatorId
        self.pinnedAt = pinnedAt
    }
}

/// 群话题信息
public struct ChatThreadInfo: Sendable, Equatable {
    public var threadId: String
    public var threadName: String
    public var parentId: String
    public var messageId: String
    public var ownerId: String?
    public var messageCount: Int
    public var memberCount: Int
    public var createdAt: Int
    public var lastMessagePreview: String?
    public var lastMessageFrom: String?
    public var lastMessageAt: Int?

    public init(threadId: String, threadName: String, parentId: String, messageId: String, ownerId: String? = nil, messageCount: Int, memberCount: Int, createdAt: Int, lastMessagePreview: String? = nil, lastMessageFrom: String? = nil, lastMessageAt: Int? = nil) {
        self.threadId = threadId
        self.threadName = threadName
        self.parentId = parentId
        self.messageId = messageId
        self.ownerId = ownerId
        self.messageCount = messageCount
        self.memberCount = memberCount
        self.createdAt = createdAt
        self.lastMessagePreview = lastMessagePreview
        self.lastMessageFrom = lastMessageFrom
        self.lastMessageAt = lastMessageAt
    }
}

/// 消息翻译结果
public struct TranslationResult: Sendable, Equatable {
    public var messageId: String
    public var languageCode: String
    public var translatedText: String

    public init(messageId: String, languageCode: String, translatedText: String) {
        self.messageId = messageId
        self.languageCode = languageCode
        self.translatedText = translatedText
    }
}

/// 消息转发目标会话
public struct ForwardTarget: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// 系统灰条提示消息中的单个片段（普通文本 / 可点击高亮用户 / 可点击高亮动作）
public struct NoticeSegment: Sendable, Equatable {
    public var kind: NoticeSegmentKind
    public var text: String
    public var userId: String?
    public var actionId: String?
    public var payload: [String: String]?

    public init(kind: NoticeSegmentKind, text: String, userId: String? = nil, actionId: String? = nil, payload: [String: String]? = nil) {
        self.kind = kind
        self.text = text
        self.userId = userId
        self.actionId = actionId
        self.payload = payload
    }
}

/// 系统灰条提示消息体（自定义消息 notice，居中无头像灰底胶囊）
public struct NoticeBody: Sendable, Equatable {
    public var templateId: String?
    public var segments: [NoticeSegment]
    public var fallbackText: String?

    public init(templateId: String? = nil, segments: [NoticeSegment], fallbackText: String? = nil) {
        self.templateId = templateId
        self.segments = segments
        self.fallbackText = fallbackText
    }
}

/// 群消息单条已读回执记录
public struct GroupReadAckItem: Sendable, Equatable {
    public var ackId: String
    public var messageId: String
    public var from: String
    public var content: String?
    public var count: Int
    public var timestamp: Int

    public init(ackId: String, messageId: String, from: String, content: String? = nil, count: Int, timestamp: Int) {
        self.ackId = ackId
        self.messageId = messageId
        self.from = from
        self.content = content
        self.count = count
        self.timestamp = timestamp
    }
}

/// 用户在线状态（环信 Presence 增值服务）
public struct PresenceStatus: Sendable, Equatable {
    public var userId: String
    public var isOnline: Bool
    public var statusDescription: String?
    public var lastTime: Int?
    public var expiryTime: Int?
    public var devices: [String]?

    public init(userId: String, isOnline: Bool, statusDescription: String? = nil, lastTime: Int? = nil, expiryTime: Int? = nil, devices: [String]? = nil) {
        self.userId = userId
        self.isOnline = isOnline
        self.statusDescription = statusDescription
        self.lastTime = lastTime
        self.expiryTime = expiryTime
        self.devices = devices
    }
}

/// auth.login 的输入
public struct AuthLoginInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// conversation.loadList 的输入
public struct ConversationLoadListInput: Sendable, Equatable {
    public var cursor: String?

    public init(cursor: String? = nil) {
        self.cursor = cursor
    }
}

/// conversation.loadList 的输出
public struct ConversationLoadListOutput: Sendable, Equatable {
    public var items: [Conversation]
    public var nextCursor: String?

    public init(items: [Conversation], nextCursor: String? = nil) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

/// conversation.delete 的输入
public struct ConversationDeleteInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var deleteMessages: Bool

    public init(conversationId: String, type: ConversationType, deleteMessages: Bool) {
        self.conversationId = conversationId
        self.type = type
        self.deleteMessages = deleteMessages
    }
}

/// conversation.clearMessages 的输入
public struct ConversationClearMessagesInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// conversation.markRead 的输入
public struct ConversationMarkReadInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// conversation.setPinned 的输入
public struct ConversationSetPinnedInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var pinned: Bool

    public init(conversationId: String, type: ConversationType, pinned: Bool) {
        self.conversationId = conversationId
        self.type = type
        self.pinned = pinned
    }
}

/// conversation.setMuted 的输入
public struct ConversationSetMutedInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var muted: Bool

    public init(conversationId: String, type: ConversationType, muted: Bool) {
        self.conversationId = conversationId
        self.type = type
        self.muted = muted
    }
}

/// message.send 的输入
public struct MessageSendInput: Sendable, Equatable {
    public var message: Message

    public init(message: Message) {
        self.message = message
    }
}

/// message.send 的输出
public struct MessageSendOutput: Sendable, Equatable {
    public var message: Message

    public init(message: Message) {
        self.message = message
    }
}

/// message.resend 的输入
public struct MessageResendInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.resend 的输出
public struct MessageResendOutput: Sendable, Equatable {
    public var message: Message

    public init(message: Message) {
        self.message = message
    }
}

/// message.loadHistory 的输入
public struct MessageLoadHistoryInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var beforeMessageId: String?
    public var limit: Int

    public init(conversationId: String, type: ConversationType, beforeMessageId: String? = nil, limit: Int) {
        self.conversationId = conversationId
        self.type = type
        self.beforeMessageId = beforeMessageId
        self.limit = limit
    }
}

/// message.loadHistory 的输出
public struct MessageLoadHistoryOutput: Sendable, Equatable {
    public var items: [Message]

    public init(items: [Message]) {
        self.items = items
    }
}

/// message.recall 的输入
public struct MessageRecallInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.delete 的输入
public struct MessageDeleteInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.sendReadAck 的输入
public struct MessageSendReadAckInput: Sendable, Equatable {
    public var conversationId: String
    public var messageId: String

    public init(conversationId: String, messageId: String) {
        self.conversationId = conversationId
        self.messageId = messageId
    }
}

/// message.downloadAttachment 的输入
public struct MessageDownloadAttachmentInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.downloadAttachment 的输出
public struct MessageDownloadAttachmentOutput: Sendable, Equatable {
    public var localPath: String

    public init(localPath: String) {
        self.localPath = localPath
    }
}

/// message.edit 的输入
public struct MessageEditInput: Sendable, Equatable {
    public var messageId: String
    public var text: String

    public init(messageId: String, text: String) {
        self.messageId = messageId
        self.text = text
    }
}

/// message.edit 的输出
public struct MessageEditOutput: Sendable, Equatable {
    public var message: Message

    public init(message: Message) {
        self.message = message
    }
}

/// message.pin 的输入
public struct MessagePinInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.pin 的输出
public struct MessagePinOutput: Sendable, Equatable {
    public var info: PinnedMessageInfo

    public init(info: PinnedMessageInfo) {
        self.info = info
    }
}

/// message.unpin 的输入
public struct MessageUnpinInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.loadPinned 的输入
public struct MessageLoadPinnedInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.loadPinned 的输出
public struct MessageLoadPinnedOutput: Sendable, Equatable {
    public var items: [PinnedMessageInfo]

    public init(items: [PinnedMessageInfo]) {
        self.items = items
    }
}

/// message.forward 的输入
public struct MessageForwardInput: Sendable, Equatable {
    public var messageIds: [String]
    public var targets: [ForwardTarget]

    public init(messageIds: [String], targets: [ForwardTarget]) {
        self.messageIds = messageIds
        self.targets = targets
    }
}

/// message.forward 的输出
public struct MessageForwardOutput: Sendable, Equatable {
    public var messages: [Message]

    public init(messages: [Message]) {
        self.messages = messages
    }
}

/// message.forwardCombine 的输入
public struct MessageForwardCombineInput: Sendable, Equatable {
    public var messageIds: [String]
    public var targets: [ForwardTarget]
    public var title: String
    public var summary: String
    public var compatibleText: String?

    public init(messageIds: [String], targets: [ForwardTarget], title: String, summary: String, compatibleText: String? = nil) {
        self.messageIds = messageIds
        self.targets = targets
        self.title = title
        self.summary = summary
        self.compatibleText = compatibleText
    }
}

/// message.forwardCombine 的输出
public struct MessageForwardCombineOutput: Sendable, Equatable {
    public var messages: [Message]

    public init(messages: [Message]) {
        self.messages = messages
    }
}

/// message.downloadCombine 的输入
public struct MessageDownloadCombineInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.downloadCombine 的输出
public struct MessageDownloadCombineOutput: Sendable, Equatable {
    public var messages: [Message]

    public init(messages: [Message]) {
        self.messages = messages
    }
}

/// message.report 的输入
public struct MessageReportInput: Sendable, Equatable {
    public var messageId: String
    public var tag: String
    public var reason: String?

    public init(messageId: String, tag: String, reason: String? = nil) {
        self.messageId = messageId
        self.tag = tag
        self.reason = reason
    }
}

/// message.reactionAdd 的输入
public struct MessageReactionAddInput: Sendable, Equatable {
    public var messageId: String
    public var reaction: String

    public init(messageId: String, reaction: String) {
        self.messageId = messageId
        self.reaction = reaction
    }
}

/// message.reactionRemove 的输入
public struct MessageReactionRemoveInput: Sendable, Equatable {
    public var messageId: String
    public var reaction: String

    public init(messageId: String, reaction: String) {
        self.messageId = messageId
        self.reaction = reaction
    }
}

/// message.reactionList 的输入
public struct MessageReactionListInput: Sendable, Equatable {
    public var messageIds: [String]
    public var type: ConversationType
    public var groupId: String?

    public init(messageIds: [String], type: ConversationType, groupId: String? = nil) {
        self.messageIds = messageIds
        self.type = type
        self.groupId = groupId
    }
}

/// message.reactionList 的输出
public struct MessageReactionListOutput: Sendable, Equatable {
    public var items: [ReactionItem]

    public init(items: [ReactionItem]) {
        self.items = items
    }
}

/// message.reactionDetail 的输入
public struct MessageReactionDetailInput: Sendable, Equatable {
    public var messageId: String
    public var reaction: String
    public var cursor: String?
    public var limit: Int

    public init(messageId: String, reaction: String, cursor: String? = nil, limit: Int) {
        self.messageId = messageId
        self.reaction = reaction
        self.cursor = cursor
        self.limit = limit
    }
}

/// message.reactionDetail 的输出
public struct MessageReactionDetailOutput: Sendable, Equatable {
    public var userIds: [String]
    public var nextCursor: String?

    public init(userIds: [String], nextCursor: String? = nil) {
        self.userIds = userIds
        self.nextCursor = nextCursor
    }
}

/// message.translate 的输入
public struct MessageTranslateInput: Sendable, Equatable {
    public var messageId: String
    public var targetLanguages: [String]

    public init(messageId: String, targetLanguages: [String]) {
        self.messageId = messageId
        self.targetLanguages = targetLanguages
    }
}

/// message.translate 的输出
public struct MessageTranslateOutput: Sendable, Equatable {
    public var result: TranslationResult

    public init(result: TranslationResult) {
        self.result = result
    }
}

/// contact.loadList 的输出
public struct ContactLoadListOutput: Sendable, Equatable {
    public var items: [User]

    public init(items: [User]) {
        self.items = items
    }
}

/// contact.searchUser 的输入
public struct ContactSearchUserInput: Sendable, Equatable {
    public var keyword: String

    public init(keyword: String) {
        self.keyword = keyword
    }
}

/// contact.searchUser 的输出
public struct ContactSearchUserOutput: Sendable, Equatable {
    public var items: [User]

    public init(items: [User]) {
        self.items = items
    }
}

/// contact.sendRequest 的输入
public struct ContactSendRequestInput: Sendable, Equatable {
    public var userId: String
    public var reason: String?

    public init(userId: String, reason: String? = nil) {
        self.userId = userId
        self.reason = reason
    }
}

/// contact.loadRequests 的输出
public struct ContactLoadRequestsOutput: Sendable, Equatable {
    public var items: [ContactRequest]

    public init(items: [ContactRequest]) {
        self.items = items
    }
}

/// contact.acceptRequest 的输入
public struct ContactAcceptRequestInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// contact.declineRequest 的输入
public struct ContactDeclineRequestInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// contact.remove 的输入
public struct ContactRemoveInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// group.loadJoined 的输入
public struct GroupLoadJoinedInput: Sendable, Equatable {
    public var cursor: String?

    public init(cursor: String? = nil) {
        self.cursor = cursor
    }
}

/// group.loadJoined 的输出
public struct GroupLoadJoinedOutput: Sendable, Equatable {
    public var items: [Group]
    public var nextCursor: String?

    public init(items: [Group], nextCursor: String? = nil) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

/// group.fetchInfo 的输入
public struct GroupFetchInfoInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.fetchInfo 的输出
public struct GroupFetchInfoOutput: Sendable, Equatable {
    public var group: Group

    public init(group: Group) {
        self.group = group
    }
}

/// group.create 的输入
public struct GroupCreateInput: Sendable, Equatable {
    public var name: String
    public var description: String?
    public var memberIds: [String]
    public var allowMemberInvite: Bool

    public init(name: String, description: String? = nil, memberIds: [String], allowMemberInvite: Bool) {
        self.name = name
        self.description = description
        self.memberIds = memberIds
        self.allowMemberInvite = allowMemberInvite
    }
}

/// group.create 的输出
public struct GroupCreateOutput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.updateInfo 的输入
public struct GroupUpdateInfoInput: Sendable, Equatable {
    public var groupId: String
    public var name: String?
    public var description: String?
    public var announcement: String?

    public init(groupId: String, name: String? = nil, description: String? = nil, announcement: String? = nil) {
        self.groupId = groupId
        self.name = name
        self.description = description
        self.announcement = announcement
    }
}

/// group.loadMembers 的输入
public struct GroupLoadMembersInput: Sendable, Equatable {
    public var groupId: String
    public var cursor: String?

    public init(groupId: String, cursor: String? = nil) {
        self.groupId = groupId
        self.cursor = cursor
    }
}

/// group.loadMembers 的输出
public struct GroupLoadMembersOutput: Sendable, Equatable {
    public var items: [GroupMember]
    public var nextCursor: String?

    public init(items: [GroupMember], nextCursor: String? = nil) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

/// group.addMembers 的输入
public struct GroupAddMembersInput: Sendable, Equatable {
    public var groupId: String
    public var userIds: [String]

    public init(groupId: String, userIds: [String]) {
        self.groupId = groupId
        self.userIds = userIds
    }
}

/// group.removeMembers 的输入
public struct GroupRemoveMembersInput: Sendable, Equatable {
    public var groupId: String
    public var userIds: [String]

    public init(groupId: String, userIds: [String]) {
        self.groupId = groupId
        self.userIds = userIds
    }
}

/// group.setAdmin 的输入
public struct GroupSetAdminInput: Sendable, Equatable {
    public var groupId: String
    public var userId: String
    public var admin: Bool

    public init(groupId: String, userId: String, admin: Bool) {
        self.groupId = groupId
        self.userId = userId
        self.admin = admin
    }
}

/// group.leave 的输入
public struct GroupLeaveInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.destroy 的输入
public struct GroupDestroyInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.transferOwner 的输入
public struct GroupTransferOwnerInput: Sendable, Equatable {
    public var groupId: String
    public var newOwnerId: String

    public init(groupId: String, newOwnerId: String) {
        self.groupId = groupId
        self.newOwnerId = newOwnerId
    }
}

/// thread.create 的输入
public struct ThreadCreateInput: Sendable, Equatable {
    public var groupId: String
    public var messageId: String
    public var name: String

    public init(groupId: String, messageId: String, name: String) {
        self.groupId = groupId
        self.messageId = messageId
        self.name = name
    }
}

/// thread.create 的输出
public struct ThreadCreateOutput: Sendable, Equatable {
    public var thread: ChatThreadInfo

    public init(thread: ChatThreadInfo) {
        self.thread = thread
    }
}

/// thread.loadList 的输入
public struct ThreadLoadListInput: Sendable, Equatable {
    public var groupId: String
    public var cursor: String?
    public var limit: Int

    public init(groupId: String, cursor: String? = nil, limit: Int) {
        self.groupId = groupId
        self.cursor = cursor
        self.limit = limit
    }
}

/// thread.loadList 的输出
public struct ThreadLoadListOutput: Sendable, Equatable {
    public var items: [ChatThreadInfo]
    public var nextCursor: String?

    public init(items: [ChatThreadInfo], nextCursor: String? = nil) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

/// thread.fetchDetail 的输入
public struct ThreadFetchDetailInput: Sendable, Equatable {
    public var threadId: String

    public init(threadId: String) {
        self.threadId = threadId
    }
}

/// thread.fetchDetail 的输出
public struct ThreadFetchDetailOutput: Sendable, Equatable {
    public var thread: ChatThreadInfo

    public init(thread: ChatThreadInfo) {
        self.thread = thread
    }
}

/// thread.updateName 的输入
public struct ThreadUpdateNameInput: Sendable, Equatable {
    public var threadId: String
    public var name: String

    public init(threadId: String, name: String) {
        self.threadId = threadId
        self.name = name
    }
}

/// thread.leave 的输入
public struct ThreadLeaveInput: Sendable, Equatable {
    public var threadId: String

    public init(threadId: String) {
        self.threadId = threadId
    }
}

/// thread.destroy 的输入
public struct ThreadDestroyInput: Sendable, Equatable {
    public var threadId: String

    public init(threadId: String) {
        self.threadId = threadId
    }
}

/// members.select 的输入
public struct MembersSelectInput: Sendable, Equatable {
    public var source: CandidateSource
    public var groupId: String?
    public var preselected: [String]
    public var excluded: [String]
    public var min: Int
    public var max: Int

    public init(source: CandidateSource, groupId: String? = nil, preselected: [String], excluded: [String], min: Int, max: Int) {
        self.source = source
        self.groupId = groupId
        self.preselected = preselected
        self.excluded = excluded
        self.min = min
        self.max = max
    }
}

/// members.select 的输出
public struct MembersSelectOutput: Sendable, Equatable {
    public var userIds: [String]

    public init(userIds: [String]) {
        self.userIds = userIds
    }
}

/// contact.pick 的输入
public struct ContactPickInput: Sendable, Equatable {
    public var source: CandidateSource
    public var groupId: String?

    public init(source: CandidateSource, groupId: String? = nil) {
        self.source = source
        self.groupId = groupId
    }
}

/// contact.pick 的输出
public struct ContactPickOutput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// media.pickImage 的输入
public struct MediaPickImageInput: Sendable, Equatable {
    public var maxCount: Int

    public init(maxCount: Int) {
        self.maxCount = maxCount
    }
}

/// media.pickImage 的输出
public struct MediaPickImageOutput: Sendable, Equatable {
    public var files: [MediaFile]

    public init(files: [MediaFile]) {
        self.files = files
    }
}

/// media.pickVideo 的输出
public struct MediaPickVideoOutput: Sendable, Equatable {
    public var file: MediaFile

    public init(file: MediaFile) {
        self.file = file
    }
}

/// media.capture 的输入
public struct MediaCaptureInput: Sendable, Equatable {
    public var mode: CaptureMode

    public init(mode: CaptureMode) {
        self.mode = mode
    }
}

/// media.capture 的输出
public struct MediaCaptureOutput: Sendable, Equatable {
    public var file: MediaFile

    public init(file: MediaFile) {
        self.file = file
    }
}

/// file.pick 的输出
public struct FilePickOutput: Sendable, Equatable {
    public var file: MediaFile

    public init(file: MediaFile) {
        self.file = file
    }
}

/// location.pick 的输出
public struct LocationPickOutput: Sendable, Equatable {
    public var location: Location

    public init(location: Location) {
        self.location = location
    }
}

/// location.view 的输入
public struct LocationViewInput: Sendable, Equatable {
    public var location: Location
    public var messageId: String

    public init(location: Location, messageId: String) {
        self.location = location
        self.messageId = messageId
    }
}

/// voice.record 的输入
public struct VoiceRecordInput: Sendable, Equatable {
    public var maxDurationMs: Int

    public init(maxDurationMs: Int) {
        self.maxDurationMs = maxDurationMs
    }
}

/// voice.record 的输出
public struct VoiceRecordOutput: Sendable, Equatable {
    public var file: MediaFile

    public init(file: MediaFile) {
        self.file = file
    }
}

/// dialog.confirm 的输入
public struct DialogConfirmInput: Sendable, Equatable {
    public var title: String
    public var message: String?
    public var confirmText: String?
    public var destructive: Bool

    public init(title: String, message: String? = nil, confirmText: String? = nil, destructive: Bool) {
        self.title = title
        self.message = message
        self.confirmText = confirmText
        self.destructive = destructive
    }
}

/// dialog.confirm 的输出
public struct DialogConfirmOutput: Sendable, Equatable {
    public var confirmed: Bool

    public init(confirmed: Bool) {
        self.confirmed = confirmed
    }
}

/// message.insertNotice 的输入
public struct MessageInsertNoticeInput: Sendable, Equatable {
    public var conversationId: String
    public var conversationType: ConversationType
    public var notice: NoticeBody
    public var timestamp: Int?

    public init(conversationId: String, conversationType: ConversationType, notice: NoticeBody, timestamp: Int? = nil) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.notice = notice
        self.timestamp = timestamp
    }
}

/// message.insertNotice 的输出
public struct MessageInsertNoticeOutput: Sendable, Equatable {
    public var message: Message

    public init(message: Message) {
        self.message = message
    }
}

/// message.sendGroupReadAck 的输入
public struct MessageSendGroupReadAckInput: Sendable, Equatable {
    public var groupId: String
    public var messageId: String
    public var content: String?

    public init(groupId: String, messageId: String, content: String? = nil) {
        self.groupId = groupId
        self.messageId = messageId
        self.content = content
    }
}

/// message.fetchGroupReadAcks 的输入
public struct MessageFetchGroupReadAcksInput: Sendable, Equatable {
    public var groupId: String
    public var messageId: String
    public var cursor: String?
    public var pageSize: Int

    public init(groupId: String, messageId: String, cursor: String? = nil, pageSize: Int) {
        self.groupId = groupId
        self.messageId = messageId
        self.cursor = cursor
        self.pageSize = pageSize
    }
}

/// message.fetchGroupReadAcks 的输出
public struct MessageFetchGroupReadAcksOutput: Sendable, Equatable {
    public var items: [GroupReadAckItem]
    public var cursor: String?
    public var hasMore: Bool

    public init(items: [GroupReadAckItem], cursor: String? = nil, hasMore: Bool) {
        self.items = items
        self.cursor = cursor
        self.hasMore = hasMore
    }
}

/// presence.subscribe 的输入
public struct PresenceSubscribeInput: Sendable, Equatable {
    public var userIds: [String]
    public var expirySeconds: Int

    public init(userIds: [String], expirySeconds: Int) {
        self.userIds = userIds
        self.expirySeconds = expirySeconds
    }
}

/// presence.subscribe 的输出
public struct PresenceSubscribeOutput: Sendable, Equatable {
    public var statuses: [PresenceStatus]

    public init(statuses: [PresenceStatus]) {
        self.statuses = statuses
    }
}

/// presence.unsubscribe 的输入
public struct PresenceUnsubscribeInput: Sendable, Equatable {
    public var userIds: [String]

    public init(userIds: [String]) {
        self.userIds = userIds
    }
}

/// presence.fetchStatus 的输入
public struct PresenceFetchStatusInput: Sendable, Equatable {
    public var userIds: [String]

    public init(userIds: [String]) {
        self.userIds = userIds
    }
}

/// presence.fetchStatus 的输出
public struct PresenceFetchStatusOutput: Sendable, Equatable {
    public var statuses: [PresenceStatus]

    public init(statuses: [PresenceStatus]) {
        self.statuses = statuses
    }
}

/// presence.publish 的输入
public struct PresencePublishInput: Sendable, Equatable {
    public var description: String

    public init(description: String) {
        self.description = description
    }
}

/// contact.addFlow 的输入
public struct ContactAddFlowInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// contact.addFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct ContactAddFlowData: Sendable, Equatable {
    public var userId: String
    public var reason: String?
    public var extra: [String: String]?

    public init(userId: String, reason: String? = nil, extra: [String: String]? = nil) {
        self.userId = userId
        self.reason = reason
        self.extra = extra
    }
}

/// contact.removeFlow 的输入
public struct ContactRemoveFlowInput: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// contact.removeFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct ContactRemoveFlowData: Sendable, Equatable {
    public var userId: String
    public var extra: [String: String]?

    public init(userId: String, extra: [String: String]? = nil) {
        self.userId = userId
        self.extra = extra
    }
}

/// conversation.deleteFlow 的输入
public struct ConversationDeleteFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// conversation.deleteFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct ConversationDeleteFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.extra = extra
    }
}

/// group.createFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupCreateFlowData: Sendable, Equatable {
    public var memberIds: [String]
    public var name: String?
    public var description: String?
    public var allowMemberInvite: Bool
    public var groupId: String?
    public var extra: [String: String]?

    public init(memberIds: [String], name: String? = nil, description: String? = nil, allowMemberInvite: Bool, groupId: String? = nil, extra: [String: String]? = nil) {
        self.memberIds = memberIds
        self.name = name
        self.description = description
        self.allowMemberInvite = allowMemberInvite
        self.groupId = groupId
        self.extra = extra
    }
}

/// group.createFlow 的输出
public struct GroupCreateFlowOutput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.inviteFlow 的输入
public struct GroupInviteFlowInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.inviteFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupInviteFlowData: Sendable, Equatable {
    public var groupId: String
    public var userIds: [String]
    public var extra: [String: String]?

    public init(groupId: String, userIds: [String], extra: [String: String]? = nil) {
        self.groupId = groupId
        self.userIds = userIds
        self.extra = extra
    }
}

/// group.kickFlow 的输入
public struct GroupKickFlowInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.kickFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupKickFlowData: Sendable, Equatable {
    public var groupId: String
    public var userIds: [String]
    public var extra: [String: String]?

    public init(groupId: String, userIds: [String], extra: [String: String]? = nil) {
        self.groupId = groupId
        self.userIds = userIds
        self.extra = extra
    }
}

/// group.leaveFlow 的输入
public struct GroupLeaveFlowInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.leaveFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupLeaveFlowData: Sendable, Equatable {
    public var groupId: String
    public var extra: [String: String]?

    public init(groupId: String, extra: [String: String]? = nil) {
        self.groupId = groupId
        self.extra = extra
    }
}

/// group.destroyFlow 的输入
public struct GroupDestroyFlowInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.destroyFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupDestroyFlowData: Sendable, Equatable {
    public var groupId: String
    public var extra: [String: String]?

    public init(groupId: String, extra: [String: String]? = nil) {
        self.groupId = groupId
        self.extra = extra
    }
}

/// group.transferFlow 的输入
public struct GroupTransferFlowInput: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// group.transferFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct GroupTransferFlowData: Sendable, Equatable {
    public var groupId: String
    public var newOwnerId: String?
    public var extra: [String: String]?

    public init(groupId: String, newOwnerId: String? = nil, extra: [String: String]? = nil) {
        self.groupId = groupId
        self.newOwnerId = newOwnerId
        self.extra = extra
    }
}

/// message.sendImageFlow 的输入
public struct MessageSendImageFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendImageFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendImageFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var files: [MediaFile]
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, files: [MediaFile], extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.files = files
        self.extra = extra
    }
}

/// message.sendVideoFlow 的输入
public struct MessageSendVideoFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendVideoFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendVideoFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var file: MediaFile?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, file: MediaFile? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.file = file
        self.extra = extra
    }
}

/// message.sendCaptureFlow 的输入
public struct MessageSendCaptureFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendCaptureFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendCaptureFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var file: MediaFile?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, file: MediaFile? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.file = file
        self.extra = extra
    }
}

/// message.sendFileFlow 的输入
public struct MessageSendFileFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendFileFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendFileFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var file: MediaFile?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, file: MediaFile? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.file = file
        self.extra = extra
    }
}

/// message.sendLocationFlow 的输入
public struct MessageSendLocationFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendLocationFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendLocationFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var location: Location?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, location: Location? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.location = location
        self.extra = extra
    }
}

/// message.sendCardFlow 的输入
public struct MessageSendCardFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendCardFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendCardFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var userId: String?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, userId: String? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.userId = userId
        self.extra = extra
    }
}

/// message.sendVoiceFlow 的输入
public struct MessageSendVoiceFlowInput: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// message.sendVoiceFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageSendVoiceFlowData: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType
    public var file: MediaFile?
    public var extra: [String: String]?

    public init(conversationId: String, type: ConversationType, file: MediaFile? = nil, extra: [String: String]? = nil) {
        self.conversationId = conversationId
        self.type = type
        self.file = file
        self.extra = extra
    }
}

/// message.recallFlow 的输入
public struct MessageRecallFlowInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.recallFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageRecallFlowData: Sendable, Equatable {
    public var messageId: String
    public var extra: [String: String]?

    public init(messageId: String, extra: [String: String]? = nil) {
        self.messageId = messageId
        self.extra = extra
    }
}

/// message.forwardFlow 的输入
public struct MessageForwardFlowInput: Sendable, Equatable {
    public var messageIds: [String]

    public init(messageIds: [String]) {
        self.messageIds = messageIds
    }
}

/// message.forwardFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageForwardFlowData: Sendable, Equatable {
    public var messageIds: [String]
    public var targets: [ForwardTarget]
    public var extra: [String: String]?

    public init(messageIds: [String], targets: [ForwardTarget], extra: [String: String]? = nil) {
        self.messageIds = messageIds
        self.targets = targets
        self.extra = extra
    }
}

/// message.forwardCombineFlow 的输入
public struct MessageForwardCombineFlowInput: Sendable, Equatable {
    public var messageIds: [String]
    public var title: String
    public var summary: String

    public init(messageIds: [String], title: String, summary: String) {
        self.messageIds = messageIds
        self.title = title
        self.summary = summary
    }
}

/// message.forwardCombineFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageForwardCombineFlowData: Sendable, Equatable {
    public var messageIds: [String]
    public var title: String
    public var summary: String
    public var targets: [ForwardTarget]
    public var extra: [String: String]?

    public init(messageIds: [String], title: String, summary: String, targets: [ForwardTarget], extra: [String: String]? = nil) {
        self.messageIds = messageIds
        self.title = title
        self.summary = summary
        self.targets = targets
        self.extra = extra
    }
}

/// message.reportFlow 的输入
public struct MessageReportFlowInput: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.reportFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct MessageReportFlowData: Sendable, Equatable {
    public var messageId: String
    public var tag: String?
    public var reason: String?
    public var extra: [String: String]?

    public init(messageId: String, tag: String? = nil, reason: String? = nil, extra: [String: String]? = nil) {
        self.messageId = messageId
        self.tag = tag
        self.reason = reason
        self.extra = extra
    }
}

/// thread.createFlow 的输入
public struct ThreadCreateFlowInput: Sendable, Equatable {
    public var groupId: String
    public var messageId: String

    public init(groupId: String, messageId: String) {
        self.groupId = groupId
        self.messageId = messageId
    }
}

/// thread.createFlow 的会话数据（ctx.data）；extra 是宿主自定义数据
public struct ThreadCreateFlowData: Sendable, Equatable {
    public var groupId: String
    public var messageId: String
    public var name: String?
    public var threadId: String?
    public var extra: [String: String]?

    public init(groupId: String, messageId: String, name: String? = nil, threadId: String? = nil, extra: [String: String]? = nil) {
        self.groupId = groupId
        self.messageId = messageId
        self.name = name
        self.threadId = threadId
        self.extra = extra
    }
}

/// thread.createFlow 的输出
public struct ThreadCreateFlowOutput: Sendable, Equatable {
    public var threadId: String

    public init(threadId: String) {
        self.threadId = threadId
    }
}

/// conversation.tap 的载荷
public struct ConversationTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// conversation.longPress 的载荷
public struct ConversationLongPressPayload: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// contact.tap 的载荷
public struct ContactTapPayload: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// contactRequest.tap 的载荷
public struct ContactRequestTapPayload: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// groupMember.tap 的载荷
public struct GroupMemberTapPayload: Sendable, Equatable {
    public var groupId: String
    public var userId: String

    public init(groupId: String, userId: String) {
        self.groupId = groupId
        self.userId = userId
    }
}

/// groupMember.longPress 的载荷
public struct GroupMemberLongPressPayload: Sendable, Equatable {
    public var groupId: String
    public var userId: String

    public init(groupId: String, userId: String) {
        self.groupId = groupId
        self.userId = userId
    }
}

/// groupMember.viewProfile 的载荷
public struct GroupMemberViewProfilePayload: Sendable, Equatable {
    public var groupId: String
    public var userId: String

    public init(groupId: String, userId: String) {
        self.groupId = groupId
        self.userId = userId
    }
}

/// message.avatarTap 的载荷
public struct MessageAvatarTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var userId: String

    public init(conversationId: String, userId: String) {
        self.conversationId = conversationId
        self.userId = userId
    }
}

/// message.tap 的载荷
public struct MessageTapPayload: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.longPress 的载荷
public struct MessageLongPressPayload: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// chat.infoTap 的载荷
public struct ChatInfoTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// userProfile.addContact 的载荷
public struct UserProfileAddContactPayload: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// userProfile.sendMessage 的载荷
public struct UserProfileSendMessagePayload: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// groupDetail.membersTap 的载荷
public struct GroupDetailMembersTapPayload: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// composer.plusAction 的载荷
public struct ComposerPlusActionPayload: Sendable, Equatable {
    public var actionId: String
    public var conversationId: String
    public var type: ConversationType

    public init(actionId: String, conversationId: String, type: ConversationType) {
        self.actionId = actionId
        self.conversationId = conversationId
        self.type = type
    }
}

/// newChat.contactTap 的载荷
public struct NewChatContactTapPayload: Sendable, Equatable {
    public var userId: String

    public init(userId: String) {
        self.userId = userId
    }
}

/// message.quoteTap 的载荷
public struct MessageQuoteTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var messageId: String
    public var quotedMessageId: String

    public init(conversationId: String, messageId: String, quotedMessageId: String) {
        self.conversationId = conversationId
        self.messageId = messageId
        self.quotedMessageId = quotedMessageId
    }
}

/// message.combineTap 的载荷
public struct MessageCombineTapPayload: Sendable, Equatable {
    public var messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

/// message.threadTap 的载荷
public struct MessageThreadTapPayload: Sendable, Equatable {
    public var groupId: String
    public var threadId: String
    public var messageId: String

    public init(groupId: String, threadId: String, messageId: String) {
        self.groupId = groupId
        self.threadId = threadId
        self.messageId = messageId
    }
}

/// chat.pinnedBannerTap 的载荷
public struct ChatPinnedBannerTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var type: ConversationType

    public init(conversationId: String, type: ConversationType) {
        self.conversationId = conversationId
        self.type = type
    }
}

/// groupDetail.threadsTap 的载荷
public struct GroupDetailThreadsTapPayload: Sendable, Equatable {
    public var groupId: String

    public init(groupId: String) {
        self.groupId = groupId
    }
}

/// messageAvatar.longPress 的载荷
public struct MessageAvatarLongPressPayload: Sendable, Equatable {
    public var conversationId: String
    public var conversationType: ConversationType
    public var userId: String

    public init(conversationId: String, conversationType: ConversationType, userId: String) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.userId = userId
    }
}

/// message.noticeEntityTap 的载荷
public struct MessageNoticeEntityTapPayload: Sendable, Equatable {
    public var conversationId: String
    public var conversationType: ConversationType
    public var messageId: String
    public var segment: NoticeSegment

    public init(conversationId: String, conversationType: ConversationType, messageId: String, segment: NoticeSegment) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.messageId = messageId
        self.segment = segment
    }
}

/// message.readAckDetailTap 的载荷
public struct MessageReadAckDetailTapPayload: Sendable, Equatable {
    public var groupId: String
    public var messageId: String

    public init(groupId: String, messageId: String) {
        self.groupId = groupId
        self.messageId = messageId
    }
}

/// flow.completed 的载荷
public struct FlowCompletedPayload: Sendable, Equatable {
    public var flow: String
    public var sessionId: String

    public init(flow: String, sessionId: String) {
        self.flow = flow
        self.sessionId = sessionId
    }
}

/// flow.cancelled 的载荷
public struct FlowCancelledPayload: Sendable, Equatable {
    public var flow: String
    public var sessionId: String

    public init(flow: String, sessionId: String) {
        self.flow = flow
        self.sessionId = sessionId
    }
}

/// flow.failed 的载荷
public struct FlowFailedPayload: Sendable, Equatable {
    public var flow: String
    public var sessionId: String
    public var errorCode: String
    public var errorMessage: String?

    public init(flow: String, sessionId: String, errorCode: String, errorMessage: String? = nil) {
        self.flow = flow
        self.sessionId = sessionId
        self.errorCode = errorCode
        self.errorMessage = errorMessage
    }
}

/// op.started 的载荷
public struct OpStartedPayload: Sendable, Equatable {
    public var op: String

    public init(op: String) {
        self.op = op
    }
}

/// op.finished 的载荷
public struct OpFinishedPayload: Sendable, Equatable {
    public var op: String
    public var errorCode: String?

    public init(op: String, errorCode: String? = nil) {
        self.op = op
        self.errorCode = errorCode
    }
}

/// feature.unavailable 的载荷
public struct FeatureUnavailablePayload: Sendable, Equatable {
    public var feature: String

    public init(feature: String) {
        self.feature = feature
    }
}

/// feature.custom 的载荷
public struct FeatureCustomPayload: Sendable, Equatable {
    public var actionId: String

    public init(actionId: String) {
        self.actionId = actionId
    }
}

/// permission.denied 的载荷
public struct PermissionDeniedPayload: Sendable, Equatable {
    public var permission: PermissionKind

    public init(permission: PermissionKind) {
        self.permission = permission
    }
}

/// feedback 的载荷
public struct FeedbackPayload: Sendable, Equatable {
    public var kind: String
    public var messageKey: String

    public init(kind: String, messageKey: String) {
        self.kind = kind
        self.messageKey = messageKey
    }
}

/// connection.changed 的载荷
public struct ConnectionChangedPayload: Sendable, Equatable {
    public var state: ConnectionState

    public init(state: ConnectionState) {
        self.state = state
    }
}

/// message.edited 的载荷
public struct MessageEditedPayload: Sendable, Equatable {
    public var conversationId: String
    public var messageId: String
    public var text: String
    public var editedAt: Int

    public init(conversationId: String, messageId: String, text: String, editedAt: Int) {
        self.conversationId = conversationId
        self.messageId = messageId
        self.text = text
        self.editedAt = editedAt
    }
}

/// message.pinnedChanged 的载荷
public struct MessagePinnedChangedPayload: Sendable, Equatable {
    public var conversationId: String
    public var messageId: String
    public var pinned: Bool
    public var operatorId: String
    public var timestamp: Int

    public init(conversationId: String, messageId: String, pinned: Bool, operatorId: String, timestamp: Int) {
        self.conversationId = conversationId
        self.messageId = messageId
        self.pinned = pinned
        self.operatorId = operatorId
        self.timestamp = timestamp
    }
}

/// message.reactionChanged 的载荷
public struct MessageReactionChangedPayload: Sendable, Equatable {
    public var conversationId: String
    public var messageId: String
    public var reactions: [ReactionItem]

    public init(conversationId: String, messageId: String, reactions: [ReactionItem]) {
        self.conversationId = conversationId
        self.messageId = messageId
        self.reactions = reactions
    }
}

/// thread.changed 的载荷
public struct ThreadChangedPayload: Sendable, Equatable {
    public var groupId: String
    public var threadId: String
    public var eventType: String

    public init(groupId: String, threadId: String, eventType: String) {
        self.groupId = groupId
        self.threadId = threadId
        self.eventType = eventType
    }
}

public enum Ops {
    public static let authLogin = Op<AuthLoginInput, Void>("auth.login")
    public static let authLogout = Op<Void, Void>("auth.logout")
    public static let conversationLoadList = Op<ConversationLoadListInput, ConversationLoadListOutput>("conversation.loadList")
    public static let conversationDelete = Op<ConversationDeleteInput, Void>("conversation.delete")
    public static let conversationClearMessages = Op<ConversationClearMessagesInput, Void>("conversation.clearMessages")
    public static let conversationMarkRead = Op<ConversationMarkReadInput, Void>("conversation.markRead")
    public static let conversationSetPinned = Op<ConversationSetPinnedInput, Void>("conversation.setPinned")
    public static let conversationSetMuted = Op<ConversationSetMutedInput, Void>("conversation.setMuted")
    public static let messageSend = Op<MessageSendInput, MessageSendOutput>("message.send")
    public static let messageResend = Op<MessageResendInput, MessageResendOutput>("message.resend")
    public static let messageLoadHistory = Op<MessageLoadHistoryInput, MessageLoadHistoryOutput>("message.loadHistory")
    public static let messageRecall = Op<MessageRecallInput, Void>("message.recall")
    public static let messageDelete = Op<MessageDeleteInput, Void>("message.delete")
    public static let messageSendReadAck = Op<MessageSendReadAckInput, Void>("message.sendReadAck")
    public static let messageDownloadAttachment = Op<MessageDownloadAttachmentInput, MessageDownloadAttachmentOutput>("message.downloadAttachment")
    public static let messageEdit = Op<MessageEditInput, MessageEditOutput>("message.edit")
    public static let messagePin = Op<MessagePinInput, MessagePinOutput>("message.pin")
    public static let messageUnpin = Op<MessageUnpinInput, Void>("message.unpin")
    public static let messageLoadPinned = Op<MessageLoadPinnedInput, MessageLoadPinnedOutput>("message.loadPinned")
    public static let messageForward = Op<MessageForwardInput, MessageForwardOutput>("message.forward")
    public static let messageForwardCombine = Op<MessageForwardCombineInput, MessageForwardCombineOutput>("message.forwardCombine")
    public static let messageDownloadCombine = Op<MessageDownloadCombineInput, MessageDownloadCombineOutput>("message.downloadCombine")
    public static let messageReport = Op<MessageReportInput, Void>("message.report")
    public static let messageReactionAdd = Op<MessageReactionAddInput, Void>("message.reactionAdd")
    public static let messageReactionRemove = Op<MessageReactionRemoveInput, Void>("message.reactionRemove")
    public static let messageReactionList = Op<MessageReactionListInput, MessageReactionListOutput>("message.reactionList")
    public static let messageReactionDetail = Op<MessageReactionDetailInput, MessageReactionDetailOutput>("message.reactionDetail")
    public static let messageTranslate = Op<MessageTranslateInput, MessageTranslateOutput>("message.translate")
    public static let contactLoadList = Op<Void, ContactLoadListOutput>("contact.loadList")
    public static let contactSearchUser = Op<ContactSearchUserInput, ContactSearchUserOutput>("contact.searchUser")
    public static let contactSendRequest = Op<ContactSendRequestInput, Void>("contact.sendRequest")
    public static let contactLoadRequests = Op<Void, ContactLoadRequestsOutput>("contact.loadRequests")
    public static let contactAcceptRequest = Op<ContactAcceptRequestInput, Void>("contact.acceptRequest")
    public static let contactDeclineRequest = Op<ContactDeclineRequestInput, Void>("contact.declineRequest")
    public static let contactRemove = Op<ContactRemoveInput, Void>("contact.remove")
    public static let groupLoadJoined = Op<GroupLoadJoinedInput, GroupLoadJoinedOutput>("group.loadJoined")
    public static let groupFetchInfo = Op<GroupFetchInfoInput, GroupFetchInfoOutput>("group.fetchInfo")
    public static let groupCreate = Op<GroupCreateInput, GroupCreateOutput>("group.create")
    public static let groupUpdateInfo = Op<GroupUpdateInfoInput, Void>("group.updateInfo")
    public static let groupLoadMembers = Op<GroupLoadMembersInput, GroupLoadMembersOutput>("group.loadMembers")
    public static let groupAddMembers = Op<GroupAddMembersInput, Void>("group.addMembers")
    public static let groupRemoveMembers = Op<GroupRemoveMembersInput, Void>("group.removeMembers")
    public static let groupSetAdmin = Op<GroupSetAdminInput, Void>("group.setAdmin")
    public static let groupLeave = Op<GroupLeaveInput, Void>("group.leave")
    public static let groupDestroy = Op<GroupDestroyInput, Void>("group.destroy")
    public static let groupTransferOwner = Op<GroupTransferOwnerInput, Void>("group.transferOwner")
    public static let threadCreate = Op<ThreadCreateInput, ThreadCreateOutput>("thread.create")
    public static let threadLoadList = Op<ThreadLoadListInput, ThreadLoadListOutput>("thread.loadList")
    public static let threadFetchDetail = Op<ThreadFetchDetailInput, ThreadFetchDetailOutput>("thread.fetchDetail")
    public static let threadUpdateName = Op<ThreadUpdateNameInput, Void>("thread.updateName")
    public static let threadLeave = Op<ThreadLeaveInput, Void>("thread.leave")
    public static let threadDestroy = Op<ThreadDestroyInput, Void>("thread.destroy")
    public static let membersSelect = Op<MembersSelectInput, MembersSelectOutput>("members.select")
    public static let contactPick = Op<ContactPickInput, ContactPickOutput>("contact.pick")
    public static let mediaPickImage = Op<MediaPickImageInput, MediaPickImageOutput>("media.pickImage")
    public static let mediaPickVideo = Op<Void, MediaPickVideoOutput>("media.pickVideo")
    public static let mediaCapture = Op<MediaCaptureInput, MediaCaptureOutput>("media.capture")
    public static let filePick = Op<Void, FilePickOutput>("file.pick")
    public static let locationPick = Op<Void, LocationPickOutput>("location.pick")
    public static let locationView = Op<LocationViewInput, Void>("location.view")
    public static let voiceRecord = Op<VoiceRecordInput, VoiceRecordOutput>("voice.record")
    public static let dialogConfirm = Op<DialogConfirmInput, DialogConfirmOutput>("dialog.confirm")
    public static let messageInsertNotice = Op<MessageInsertNoticeInput, MessageInsertNoticeOutput>("message.insertNotice")
    public static let messageSendGroupReadAck = Op<MessageSendGroupReadAckInput, Void>("message.sendGroupReadAck")
    public static let messageFetchGroupReadAcks = Op<MessageFetchGroupReadAcksInput, MessageFetchGroupReadAcksOutput>("message.fetchGroupReadAcks")
    public static let presenceSubscribe = Op<PresenceSubscribeInput, PresenceSubscribeOutput>("presence.subscribe")
    public static let presenceUnsubscribe = Op<PresenceUnsubscribeInput, Void>("presence.unsubscribe")
    public static let presenceFetchStatus = Op<PresenceFetchStatusInput, PresenceFetchStatusOutput>("presence.fetchStatus")
    public static let presencePublish = Op<PresencePublishInput, Void>("presence.publish")
    public static let contactAddFlow = Op<ContactAddFlowInput, Void>("contact.addFlow")
    public static let contactRemoveFlow = Op<ContactRemoveFlowInput, Void>("contact.removeFlow")
    public static let conversationDeleteFlow = Op<ConversationDeleteFlowInput, Void>("conversation.deleteFlow")
    public static let groupCreateFlow = Op<Void, GroupCreateFlowOutput>("group.createFlow")
    public static let groupInviteFlow = Op<GroupInviteFlowInput, Void>("group.inviteFlow")
    public static let groupKickFlow = Op<GroupKickFlowInput, Void>("group.kickFlow")
    public static let groupLeaveFlow = Op<GroupLeaveFlowInput, Void>("group.leaveFlow")
    public static let groupDestroyFlow = Op<GroupDestroyFlowInput, Void>("group.destroyFlow")
    public static let groupTransferFlow = Op<GroupTransferFlowInput, Void>("group.transferFlow")
    public static let messageSendImageFlow = Op<MessageSendImageFlowInput, Void>("message.sendImageFlow")
    public static let messageSendVideoFlow = Op<MessageSendVideoFlowInput, Void>("message.sendVideoFlow")
    public static let messageSendCaptureFlow = Op<MessageSendCaptureFlowInput, Void>("message.sendCaptureFlow")
    public static let messageSendFileFlow = Op<MessageSendFileFlowInput, Void>("message.sendFileFlow")
    public static let messageSendLocationFlow = Op<MessageSendLocationFlowInput, Void>("message.sendLocationFlow")
    public static let messageSendCardFlow = Op<MessageSendCardFlowInput, Void>("message.sendCardFlow")
    public static let messageSendVoiceFlow = Op<MessageSendVoiceFlowInput, Void>("message.sendVoiceFlow")
    public static let messageRecallFlow = Op<MessageRecallFlowInput, Void>("message.recallFlow")
    public static let messageForwardFlow = Op<MessageForwardFlowInput, Void>("message.forwardFlow")
    public static let messageForwardCombineFlow = Op<MessageForwardCombineFlowInput, Void>("message.forwardCombineFlow")
    public static let messageReportFlow = Op<MessageReportFlowInput, Void>("message.reportFlow")
    public static let threadCreateFlow = Op<ThreadCreateFlowInput, ThreadCreateFlowOutput>("thread.createFlow")
}

public enum Intents {
    public static let conversationTap = Intent<ConversationTapPayload>("conversation.tap")
    public static let conversationLongPress = Intent<ConversationLongPressPayload>("conversation.longPress")
    public static let contactTap = Intent<ContactTapPayload>("contact.tap")
    public static let contactRequestTap = Intent<ContactRequestTapPayload>("contactRequest.tap")
    public static let groupMemberTap = Intent<GroupMemberTapPayload>("groupMember.tap")
    public static let groupMemberLongPress = Intent<GroupMemberLongPressPayload>("groupMember.longPress")
    public static let groupMemberViewProfile = Intent<GroupMemberViewProfilePayload>("groupMember.viewProfile")
    public static let messageAvatarTap = Intent<MessageAvatarTapPayload>("message.avatarTap")
    public static let messageTap = Intent<MessageTapPayload>("message.tap")
    public static let messageLongPress = Intent<MessageLongPressPayload>("message.longPress")
    public static let chatInfoTap = Intent<ChatInfoTapPayload>("chat.infoTap")
    public static let userProfileAddContact = Intent<UserProfileAddContactPayload>("userProfile.addContact")
    public static let userProfileSendMessage = Intent<UserProfileSendMessagePayload>("userProfile.sendMessage")
    public static let groupDetailMembersTap = Intent<GroupDetailMembersTapPayload>("groupDetail.membersTap")
    public static let composerPlusAction = Intent<ComposerPlusActionPayload>("composer.plusAction")
    public static let contactsAddTap = Intent<Void>("contacts.addTap")
    public static let contactListRequestsTap = Intent<Void>("contactList.requestsTap")
    public static let contactListGroupsTap = Intent<Void>("contactList.groupsTap")
    public static let conversationsCreateGroupTap = Intent<Void>("conversations.createGroupTap")
    public static let conversationsNewChatTap = Intent<Void>("conversations.newChatTap")
    public static let newChatContactTap = Intent<NewChatContactTapPayload>("newChat.contactTap")
    public static let newChatCreateGroupTap = Intent<Void>("newChat.createGroupTap")
    public static let messageQuoteTap = Intent<MessageQuoteTapPayload>("message.quoteTap")
    public static let messageCombineTap = Intent<MessageCombineTapPayload>("message.combineTap")
    public static let messageThreadTap = Intent<MessageThreadTapPayload>("message.threadTap")
    public static let chatPinnedBannerTap = Intent<ChatPinnedBannerTapPayload>("chat.pinnedBannerTap")
    public static let groupDetailThreadsTap = Intent<GroupDetailThreadsTapPayload>("groupDetail.threadsTap")
    public static let messageAvatarLongPress = Intent<MessageAvatarLongPressPayload>("messageAvatar.longPress")
    public static let messageNoticeEntityTap = Intent<MessageNoticeEntityTapPayload>("message.noticeEntityTap")
    public static let messageReadAckDetailTap = Intent<MessageReadAckDetailTapPayload>("message.readAckDetailTap")
}

public enum PageIds {
    /// 会话列表
    public static let conversationList = "conversationList"
    /// 聊天页（单聊、群聊）
    public static let chat = "chat"
    /// 发起聊天：选择联系人或搜索用户 ID，可新建群聊
    public static let newChat = "newChat"
    /// 通讯录
    public static let contactList = "contactList"
    /// 好友申请列表
    public static let contactRequestList = "contactRequestList"
    /// 用户资料
    public static let userProfile = "userProfile"
    /// 群详情
    public static let groupDetail = "groupDetail"
    /// 群成员列表
    public static let groupMemberList = "groupMemberList"
    /// 群列表
    public static let groupList = "groupList"
    /// 选择成员
    public static let memberSelect = "memberSelect"
    /// 选择联系人（单选）
    public static let contactPick = "contactPick"
    /// 填写好友申请附言
    public static let requestCompose = "requestCompose"
    /// 填写群名称和简介
    public static let groupInfoForm = "groupInfoForm"
    /// 示例位置页
    public static let locationExample = "locationExample"
    /// 按住说话浮层
    public static let voiceRecorder = "voiceRecorder"
    /// 确认框
    public static let confirmDialog = "confirmDialog"
    /// 合并转发聊天记录详情
    public static let combineDetail = "combineDetail"
    /// 会话置顶消息列表
    public static let pinnedMessages = "pinnedMessages"
    /// 选择举报原因并填写说明
    public static let reportMessage = "reportMessage"
    /// 群话题列表
    public static let threadList = "threadList"
    /// 群话题聊天页
    public static let threadChat = "threadChat"
    /// 选择转发目标会话（联系人或群组）
    public static let forwardTarget = "forwardTarget"
    /// 群消息已读回执成员详情页
    public static let messageReadAckDetail = "messageReadAckDetail"
}

public enum EventNames {
    /// 另带流程输出
    public static let flowCompleted = "flow.completed"
    public static let flowCancelled = "flow.cancelled"
    public static let flowFailed = "flow.failed"
    /// 另带输入
    public static let opStarted = "op.started"
    /// 另带输出
    public static let opFinished = "op.finished"
    /// 后续期入口被点击
    public static let featureUnavailable = "feature.unavailable"
    /// kit 内置占位行为被触发，另带当前页面上下文
    public static let featureCustom = "feature.custom"
    public static let permissionDenied = "permission.denied"
    /// kit 不直接弹 toast，由宿主处理
    public static let feedback = "feedback"
    public static let connectionChanged = "connection.changed"
    /// kit 会先尝试通过 tokenProvider 续期
    public static let authTokenWillExpire = "auth.tokenWillExpire"
    public static let authTokenExpired = "auth.tokenExpired"
    /// 消息内容被编辑
    public static let messageEdited = "message.edited"
    /// 消息置顶状态变更
    public static let messagePinnedChanged = "message.pinnedChanged"
    /// 消息表情回应变更
    public static let messageReactionChanged = "message.reactionChanged"
    /// 群话题创建、更新、解散或成员变更
    public static let threadChanged = "thread.changed"
}

public enum FeatureIds {
    /// 转发
    public static let messageForward = "message.forward"
    /// 多选
    public static let messageMultiSelect = "message.multiSelect"
    /// 表情回应
    public static let messageReaction = "message.reaction"
    /// 翻译
    public static let messageTranslate = "message.translate"
    /// 消息置顶
    public static let messagePin = "message.pin"
    /// 编辑
    public static let messageEdit = "message.edit"
    /// 举报
    public static let messageReport = "message.report"
    /// 话题
    public static let messageThread = "message.thread"
    /// 快捷回复
    public static let quickReply = "quickReply"
    /// 语音通话
    public static let callAudio = "call.audio"
    /// 视频通话
    public static let callVideo = "call.video"
    /// 语音转文字
    public static let messageVoiceToText = "message.voiceToText"
}

public enum SlotIds {
    /// 气泡上方
    public static let messageBubbleTop = "message.bubbleTop"
    /// 气泡下方（如表情回应）
    public static let messageBubbleBottom = "message.bubbleBottom"
    /// 消息状态区域
    public static let messageStatus = "message.status"
    /// 输入框上方（如引用预览）
    public static let composerTop = "composer.top"
    /// 输入框下方
    public static let composerBottom = "composer.bottom"
    /// 会话列表项右侧
    public static let conversationItemTrailing = "conversation.itemTrailing"
    /// 聊天页顶部横幅
    public static let chatBanner = "chat.banner"
    /// 聊天页底层背景（如斜向防伪水印、自定义聊天壁纸）
    public static let chatBackground = "chat.background"
    /// 聊天页导航栏标题区（如圆形头像、在线状态绿点与副标题）
    public static let chatHeaderTitle = "chat.headerTitle"
    /// 消息气泡外侧/左侧状态位（如已读单双勾、群已读人数圆圈）
    public static let messageBubbleLeadingStatus = "message.bubbleLeadingStatus"
    /// 群详情/会话详情页可扩展自定义分区
    public static let groupDetailSections = "group.detailSections"
    /// 会话列表、聊天区未选态或搜索无结果的统一空态插槽
    public static let listEmptyState = "list.emptyState"
    /// 消息列表整行渲染插槽（无头像与气泡壳，可用于接管系统灰条或自定义全宽卡片）
    public static let messageItem = "message.item"
}

public enum ActionListIds {
    /// 加号面板，网格分页，默认每行 4 个、每页 2 行
    public static let composerPlus = "composer.plus"
    /// 消息长按菜单
    public static let messageLongPress = "message.longPress"
    /// 会话长按菜单
    public static let conversationLongPress = "conversation.longPress"
    /// 会话侧滑（移动端）
    public static let conversationSwipe = "conversation.swipe"
    /// 聊天页标题栏
    public static let chatHeaderActions = "chat.headerActions"
    /// 用户资料页操作
    public static let userProfileActions = "userProfile.actions"
    /// 群详情页操作
    public static let groupDetailActions = "groupDetail.actions"
    /// 群成员操作面板
    public static let groupMemberActions = "groupMember.actions"
}

public enum MessageTypeIds {
    /// 文字
    public static let text = "text"
    /// 图片
    public static let image = "image"
    /// 语音
    public static let voice = "voice"
    /// 视频
    public static let video = "video"
    /// 文件
    public static let file = "file"
    /// 位置，消息体为 latitude、longitude、address、buildingName，扩展字段 coordType = gcj02，可选 thumbnailUrl
    public static let location = "location"
    /// 名片
    public static let userCard = "userCard"
    /// 合并转发消息，预览为 [聊天记录]
    public static let combine = "combine"
    /// 系统灰条提示消息（居中无头像，支持高亮可点击人名/动作片段）
    public static let notice = "notice"
}

public enum BuiltinPluginIds {
    /// 示例位置页、默认位置气泡、location.view 提示；可被地图插件替换
    public static let location = "builtin.location"
    /// 名片消息的选择、发送和气泡
    public static let card = "builtin.card"
    /// 文件消息的选择、发送、气泡和打开
    public static let file = "builtin.file"
    /// 图片、视频、拍摄的选择、发送和气泡
    public static let media = "builtin.media"
    /// 录音、发送、语音气泡和播放
    public static let voice = "builtin.voice"
    /// 消息引用回复：输入框引用预览条、气泡内引用块、点击回跳原消息
    public static let quote = "builtin.quote"
    /// 消息编辑：已发文本消息编辑与“已编辑”角标展示
    public static let edit = "builtin.edit"
    /// 消息置顶：聊天页顶部置顶横幅、置顶/取消置顶与置顶消息列表
    public static let pin = "builtin.pin"
    /// 消息转发与多选：单条转发、多选工具栏、逐条/合并转发与聊天记录详情页
    public static let forward = "builtin.forward"
    /// 消息举报：举报原因选择弹窗与提交举报
    public static let report = "builtin.report"
}

public enum FlowNames {
    /// 填写申请附言后发送
    public static let contactAddFlow = "contact.addFlow"
    public static let contactRemoveFlow = "contact.removeFlow"
    public static let conversationDeleteFlow = "conversation.deleteFlow"
    /// create 调用 group.create；openChat 打开新群的聊天页
    public static let groupCreateFlow = "group.createFlow"
    /// 候选为联系人，排除已在群内的成员
    public static let groupInviteFlow = "group.inviteFlow"
    /// 候选为群成员
    public static let groupKickFlow = "group.kickFlow"
    public static let groupLeaveFlow = "group.leaveFlow"
    public static let groupDestroyFlow = "group.destroyFlow"
    public static let groupTransferFlow = "group.transferFlow"
    public static let messageSendImageFlow = "message.sendImageFlow"
    public static let messageSendVideoFlow = "message.sendVideoFlow"
    /// 拍照或录像后发送
    public static let messageSendCaptureFlow = "message.sendCaptureFlow"
    public static let messageSendFileFlow = "message.sendFileFlow"
    public static let messageSendLocationFlow = "message.sendLocationFlow"
    public static let messageSendCardFlow = "message.sendCardFlow"
    public static let messageSendVoiceFlow = "message.sendVoiceFlow"
    public static let messageRecallFlow = "message.recallFlow"
    /// 选择转发目标后逐条转发消息
    public static let messageForwardFlow = "message.forwardFlow"
    /// 选择转发目标后合并转发为一条聊天记录消息
    public static let messageForwardCombineFlow = "message.forwardCombineFlow"
    /// 选择举报分类与说明后提交举报
    public static let messageReportFlow = "message.reportFlow"
    /// 基于群消息创建话题并进入话题聊天页
    public static let threadCreateFlow = "thread.createFlow"
}

public enum ContactAddFlowSteps {
    public static let compose = "compose"
    public static let send = "send"
}

public enum ContactRemoveFlowSteps {
    public static let confirm = "confirm"
    public static let remove = "remove"
}

public enum ConversationDeleteFlowSteps {
    public static let confirm = "confirm"
    public static let delete = "delete"
}

public enum GroupCreateFlowSteps {
    public static let selectMembers = "selectMembers"
    public static let fillInfo = "fillInfo"
    public static let create = "create"
    public static let openChat = "openChat"
}

public enum GroupInviteFlowSteps {
    public static let selectMembers = "selectMembers"
    public static let add = "add"
}

public enum GroupKickFlowSteps {
    public static let selectMembers = "selectMembers"
    public static let confirm = "confirm"
    public static let remove = "remove"
}

public enum GroupLeaveFlowSteps {
    public static let confirm = "confirm"
    public static let leave = "leave"
    public static let exitToList = "exitToList"
}

public enum GroupDestroyFlowSteps {
    public static let confirm = "confirm"
    public static let destroy = "destroy"
    public static let exitToList = "exitToList"
}

public enum GroupTransferFlowSteps {
    public static let selectMember = "selectMember"
    public static let confirm = "confirm"
    public static let transfer = "transfer"
}

public enum MessageSendImageFlowSteps {
    public static let pick = "pick"
    public static let send = "send"
}

public enum MessageSendVideoFlowSteps {
    public static let pick = "pick"
    public static let send = "send"
}

public enum MessageSendCaptureFlowSteps {
    public static let capture = "capture"
    public static let send = "send"
}

public enum MessageSendFileFlowSteps {
    public static let pick = "pick"
    public static let send = "send"
}

public enum MessageSendLocationFlowSteps {
    public static let pick = "pick"
    public static let send = "send"
}

public enum MessageSendCardFlowSteps {
    public static let pick = "pick"
    public static let confirm = "confirm"
    public static let send = "send"
}

public enum MessageSendVoiceFlowSteps {
    public static let record = "record"
    public static let send = "send"
}

public enum MessageRecallFlowSteps {
    public static let confirm = "confirm"
    public static let recall = "recall"
}

public enum MessageForwardFlowSteps {
    public static let selectTarget = "selectTarget"
    public static let forward = "forward"
}

public enum MessageForwardCombineFlowSteps {
    public static let selectTarget = "selectTarget"
    public static let forwardCombine = "forwardCombine"
}

public enum MessageReportFlowSteps {
    public static let fillReason = "fillReason"
    public static let report = "report"
}

public enum ThreadCreateFlowSteps {
    public static let create = "create"
    public static let openThread = "openThread"
}

public enum ComposerPlusActions {
    /// 相册
    public static let image = "image"
    /// 拍摄
    public static let camera = "camera"
    /// 视频
    public static let video = "video"
    /// 文件
    public static let file = "file"
    /// 位置
    public static let location = "location"
    /// 名片
    public static let card = "card"
    /// 快捷回复
    public static let quickReply = "quickReply"
    /// 语音通话
    public static let callAudio = "callAudio"
    /// 视频通话
    public static let callVideo = "callVideo"
}

public enum MessageLongPressActions {
    /// 复制
    public static let copy = "copy"
    /// 引用
    public static let reply = "reply"
    /// 撤回
    public static let recall = "recall"
    /// 删除
    public static let delete = "delete"
    /// 转发
    public static let forward = "forward"
    /// 多选
    public static let multiSelect = "multiSelect"
    /// 表情回应
    public static let reaction = "reaction"
    /// 翻译
    public static let translate = "translate"
    /// 转文字
    public static let voiceToText = "voiceToText"
    /// 置顶
    public static let pin = "pin"
    /// 编辑
    public static let edit = "edit"
    /// 举报
    public static let report = "report"
    /// 话题
    public static let thread = "thread"
}

public enum ConversationLongPressActions {
    /// 置顶
    public static let pin = "pin"
    /// 免打扰
    public static let mute = "mute"
    /// 标为已读
    public static let markRead = "markRead"
    /// 清空聊天记录
    public static let clearMessages = "clearMessages"
    /// 删除
    public static let delete = "delete"
}

public enum ConversationSwipeActions {
    /// 置顶
    public static let pin = "pin"
    /// 免打扰
    public static let mute = "mute"
    /// 删除
    public static let delete = "delete"
}

public enum ChatHeaderActionsActions {
    /// 语音通话
    public static let callAudio = "callAudio"
    /// 视频通话
    public static let callVideo = "callVideo"
}

public enum UserProfileActionsActions {
    /// 发消息
    public static let sendMessage = "sendMessage"
    /// 加好友
    public static let addContact = "addContact"
    /// 删除好友
    public static let removeContact = "removeContact"
}

public enum GroupDetailActionsActions {
    /// 邀请成员
    public static let invite = "invite"
    /// 移除成员
    public static let kick = "kick"
    /// 转让群主
    public static let transfer = "transfer"
    /// 话题
    public static let thread = "thread"
    /// 退出群聊
    public static let leave = "leave"
    /// 解散群聊
    public static let destroy = "destroy"
}

public enum GroupMemberActionsActions {
    /// 发消息
    public static let sendMessage = "sendMessage"
    /// 查看资料
    public static let viewProfile = "viewProfile"
    /// 设为管理员
    public static let setAdmin = "setAdmin"
    /// 移出群聊
    public static let remove = "remove"
}

public struct FlowStepSpec: Sendable, Equatable {
    public let id: String
    public let kind: String
    public let target: String

    public init(id: String, kind: String, target: String) {
        self.id = id
        self.kind = kind
        self.target = target
    }
}

public enum FlowStepSpecs {
    public static let contactAddFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "compose", kind: "page", target: "requestCompose"),
        FlowStepSpec(id: "send", kind: "op", target: "contact.sendRequest"),
    ]
    public static let contactRemoveFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "remove", kind: "op", target: "contact.remove"),
    ]
    public static let conversationDeleteFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "delete", kind: "op", target: "conversation.delete"),
    ]
    public static let groupCreateFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectMembers", kind: "op", target: "members.select"),
        FlowStepSpec(id: "fillInfo", kind: "page", target: "groupInfoForm"),
        FlowStepSpec(id: "create", kind: "op", target: "group.create"),
        FlowStepSpec(id: "openChat", kind: "nav", target: "chat"),
    ]
    public static let groupInviteFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectMembers", kind: "op", target: "members.select"),
        FlowStepSpec(id: "add", kind: "op", target: "group.addMembers"),
    ]
    public static let groupKickFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectMembers", kind: "op", target: "members.select"),
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "remove", kind: "op", target: "group.removeMembers"),
    ]
    public static let groupLeaveFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "leave", kind: "op", target: "group.leave"),
        FlowStepSpec(id: "exitToList", kind: "nav", target: "conversationList"),
    ]
    public static let groupDestroyFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "destroy", kind: "op", target: "group.destroy"),
        FlowStepSpec(id: "exitToList", kind: "nav", target: "conversationList"),
    ]
    public static let groupTransferFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectMember", kind: "op", target: "members.select"),
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "transfer", kind: "op", target: "group.transferOwner"),
    ]
    public static let messageSendImageFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "pick", kind: "op", target: "media.pickImage"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendVideoFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "pick", kind: "op", target: "media.pickVideo"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendCaptureFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "capture", kind: "op", target: "media.capture"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendFileFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "pick", kind: "op", target: "file.pick"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendLocationFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "pick", kind: "op", target: "location.pick"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendCardFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "pick", kind: "op", target: "contact.pick"),
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageSendVoiceFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "record", kind: "op", target: "voice.record"),
        FlowStepSpec(id: "send", kind: "op", target: "message.send"),
    ]
    public static let messageRecallFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "confirm", kind: "op", target: "dialog.confirm"),
        FlowStepSpec(id: "recall", kind: "op", target: "message.recall"),
    ]
    public static let messageForwardFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectTarget", kind: "page", target: "forwardTarget"),
        FlowStepSpec(id: "forward", kind: "op", target: "message.forward"),
    ]
    public static let messageForwardCombineFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "selectTarget", kind: "page", target: "forwardTarget"),
        FlowStepSpec(id: "forwardCombine", kind: "op", target: "message.forwardCombine"),
    ]
    public static let messageReportFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "fillReason", kind: "page", target: "reportMessage"),
        FlowStepSpec(id: "report", kind: "op", target: "message.report"),
    ]
    public static let threadCreateFlow: [FlowStepSpec] = [
        FlowStepSpec(id: "create", kind: "op", target: "thread.create"),
        FlowStepSpec(id: "openThread", kind: "nav", target: "threadChat"),
    ]
}
