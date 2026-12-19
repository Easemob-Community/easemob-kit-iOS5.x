import UIKit

// MARK: - 版本信息

/// EMKit 版本号常量
public enum EMKitVersion {
    /// 当前语义化版本（一期正式版 0.1.0）
    public static let current = "0.1.0"
}

// MARK: - Catalog 模型便利扩展

public extension Conversation {
    /// 兼容旧代码的别名：指向 `lastMessage`
    var latestMessage: Message? {
        get { lastMessage }
        set { lastMessage = newValue }
    }
}

public extension Message {
    /// 便捷构造文本消息，自动补全 localId、type、localTimestamp 与 direction
    static func makeText(
        messageId: String = UUID().uuidString,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        text: String,
        timestamp: Int = Int(Date().timeIntervalSince1970 * 1000),
        status: MessageStatus = .sending,
        direction: MessageDirection = .send,
        ext: [String: String] = [:]
    ) -> Message {
        Message(
            messageId: messageId,
            localId: messageId,
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: to,
            type: .text,
            text: text,
            attachment: nil,
            location: nil,
            card: nil,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: status,
            direction: direction,
            ext: ext
        )
    }

    /// 便捷构造附件类消息（图片、语音、视频、文件）
    static func makeAttachment(
        messageId: String = UUID().uuidString,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        type: MessageType,
        attachment: Attachment,
        timestamp: Int = Int(Date().timeIntervalSince1970 * 1000),
        status: MessageStatus = .sending,
        direction: MessageDirection = .send,
        ext: [String: String] = [:]
    ) -> Message {
        Message(
            messageId: messageId,
            localId: messageId,
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: to,
            type: type,
            text: nil,
            attachment: attachment,
            location: nil,
            card: nil,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: status,
            direction: direction,
            ext: ext
        )
    }

    /// 便捷构造位置消息（默认补齐 coordType = gcj02）
    static func makeLocation(
        messageId: String = UUID().uuidString,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        location: Location,
        timestamp: Int = Int(Date().timeIntervalSince1970 * 1000),
        status: MessageStatus = .sending,
        direction: MessageDirection = .send,
        ext: [String: String] = [:]
    ) -> Message {
        var mergedExt = ext
        if mergedExt["coordType"] == nil {
            mergedExt["coordType"] = "gcj02"
        }
        return Message(
            messageId: messageId,
            localId: messageId,
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: to,
            type: .location,
            text: nil,
            attachment: nil,
            location: location,
            card: nil,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: status,
            direction: direction,
            ext: mergedExt
        )
    }

    /// 便捷构造名片消息（自定义消息 event = userCard）
    static func makeUserCard(
        messageId: String = UUID().uuidString,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        card: UserCard,
        timestamp: Int = Int(Date().timeIntervalSince1970 * 1000),
        status: MessageStatus = .sending,
        direction: MessageDirection = .send,
        ext: [String: String] = [:]
    ) -> Message {
        Message(
            messageId: messageId,
            localId: messageId,
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: to,
            type: .userCard,
            text: nil,
            attachment: nil,
            location: nil,
            card: card,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: status,
            direction: direction,
            ext: ext
        )
    }

    /// 生成会话列表预览文案
    var previewText: String {
        switch type {
        case .text:
            return text ?? ""
        case .image:
            return "[图片]"
        case .voice:
            let sec = (attachment?.durationMs ?? 0) / 1000
            return sec > 0 ? "[语音 \(sec)″]" : "[语音]"
        case .video:
            return "[视频]"
        case .file:
            return "[文件] \(attachment?.fileName ?? "")"
        case .location:
            return "[位置] \(location?.name ?? location?.address ?? "")"
        case .userCard:
            return "[名片] \(card?.nickname ?? card?.userId ?? "")"
        }
    }
}

// MARK: - 统一动作模型（六端一致）

/// 动作视觉样式
public enum KitActionStyle: String, Sendable, Equatable {
    case `default`
    case destructive
    case primary
    case disabled
}

/// 动作放置位置
public enum KitActionPlacement: String, Sendable, Equatable {
    case menu
    case leadingSwipe
    case trailingSwipe
    case plusGrid
    case header
}

/// 六端统一的交互动作定义
public struct KitAction: @unchecked Sendable {
    /// 动作唯一标识（对应 Catalog 中的 Action 常量）
    public let id: String
    /// 展示文案
    public var label: String
    /// SF Symbols 图标名
    public var icon: String?
    /// 视觉样式
    public var style: KitActionStyle
    /// 副标题
    public var subtitle: String?
    /// 角标文字
    public var badge: String?
    /// 放置位置
    public var placement: KitActionPlacement
    /// 是否可见
    public var visible: Bool
    /// 点击执行闭包
    public var perform: @MainActor () -> Void

    public init(
        id: String,
        label: String,
        icon: String? = nil,
        style: KitActionStyle = .default,
        subtitle: String? = nil,
        badge: String? = nil,
        placement: KitActionPlacement = .menu,
        visible: Bool = true,
        perform: @escaping @MainActor () -> Void = {}
    ) {
        self.id = id
        self.label = label
        self.icon = icon
        self.style = style
        self.subtitle = subtitle
        self.badge = badge
        self.placement = placement
        self.visible = visible
        self.perform = perform
    }
}

// MARK: - 主题 Token

/// 主题视觉令牌配置，支持宿主在 setup 时注入
public struct EMKitTheme: @unchecked Sendable {
    /// 品牌主色
    public var primaryColor: UIColor
    /// 发送方气泡背景色
    public var outgoingBubbleColor: UIColor
    /// 接收方气泡背景色
    public var incomingBubbleColor: UIColor
    /// 发送方文字颜色
    public var outgoingTextColor: UIColor
    /// 接收方文字颜色
    public var incomingTextColor: UIColor
    /// 页面背景色
    public var backgroundColor: UIColor
    /// 气泡圆角
    public var bubbleCornerRadius: CGFloat

    public init(
        primaryColor: UIColor = .systemBlue,
        outgoingBubbleColor: UIColor = .systemBlue,
        incomingBubbleColor: UIColor = .secondarySystemBackground,
        outgoingTextColor: UIColor = .white,
        incomingTextColor: UIColor = .label,
        backgroundColor: UIColor = .systemBackground,
        bubbleCornerRadius: CGFloat = 14
    ) {
        self.primaryColor = primaryColor
        self.outgoingBubbleColor = outgoingBubbleColor
        self.incomingBubbleColor = incomingBubbleColor
        self.outgoingTextColor = outgoingTextColor
        self.incomingTextColor = incomingTextColor
        self.backgroundColor = backgroundColor
        self.bubbleCornerRadius = bubbleCornerRadius
    }

    /// 默认浅色/深色自适应主题
    public static let `default` = EMKitTheme()
}
