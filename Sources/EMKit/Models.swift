import UIKit

// MARK: - 版本信息

/// EMKit 版本号常量
public enum EMKitVersion {
    /// 当前语义化版本（0.2.4：通讯录中文拼音 A–Z/# 分组与右侧索引条、群详情页对齐 Flutter 三段卡片）
    public static let current = "0.2.4"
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

/// 主题视觉令牌配置，支持宿主在 setup 时注入（默认对齐设计稿翡翠绿 + 浅灰白画板）
public struct EMKitTheme: @unchecked Sendable {
    /// 品牌主色（设计稿 --s-brand: #0E8A78）
    public var primaryColor: UIColor
    /// 发送方气泡背景色（默认翡翠绿）
    public var outgoingBubbleColor: UIColor
    /// 接收方气泡背景色（默认纯白）
    public var incomingBubbleColor: UIColor
    /// 发送方文字颜色
    public var outgoingTextColor: UIColor
    /// 接收方文字颜色（设计稿 --s-ink: #16201E）
    public var incomingTextColor: UIColor
    /// 页面背景色（设计稿 --s-bg: #F2F5F4）
    public var backgroundColor: UIColor
    /// 卡片与列表行表面色（设计稿 --s-surface: #FFFFFF）
    public var surfaceColor: UIColor
    /// 辅助文字色（设计稿 --s-muted: #7E8C88）
    public var mutedColor: UIColor
    /// 分割线与描边色（设计稿 --s-line: #E4E9E7）
    public var lineColor: UIColor
    /// 柔底强调色（设计稿 --s-soft: #EDF3F1）
    public var softColor: UIColor
    /// 未读角标/危险色（设计稿 --s-badge: #E5484D）
    public var badgeColor: UIColor
    /// 气泡圆角
    public var bubbleCornerRadius: CGFloat

    public init(
        primaryColor: UIColor = UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1),
        outgoingBubbleColor: UIColor = UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1),
        incomingBubbleColor: UIColor = .white,
        outgoingTextColor: UIColor = .white,
        incomingTextColor: UIColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 1),
        backgroundColor: UIColor = UIColor(red: 242 / 255.0, green: 245 / 255.0, blue: 244 / 255.0, alpha: 1),
        surfaceColor: UIColor = .white,
        mutedColor: UIColor = UIColor(red: 126 / 255.0, green: 140 / 255.0, blue: 136 / 255.0, alpha: 1),
        lineColor: UIColor = UIColor(red: 228 / 255.0, green: 233 / 255.0, blue: 231 / 255.0, alpha: 1),
        softColor: UIColor = UIColor(red: 237 / 255.0, green: 243 / 255.0, blue: 241 / 255.0, alpha: 1),
        badgeColor: UIColor = UIColor(red: 229 / 255.0, green: 72 / 255.0, blue: 77 / 255.0, alpha: 1),
        bubbleCornerRadius: CGFloat = 16
    ) {
        self.primaryColor = primaryColor
        self.outgoingBubbleColor = outgoingBubbleColor
        self.incomingBubbleColor = incomingBubbleColor
        self.outgoingTextColor = outgoingTextColor
        self.incomingTextColor = incomingTextColor
        self.backgroundColor = backgroundColor
        self.surfaceColor = surfaceColor
        self.mutedColor = mutedColor
        self.lineColor = lineColor
        self.softColor = softColor
        self.badgeColor = badgeColor
        self.bubbleCornerRadius = bubbleCornerRadius
    }

    /// 默认翡翠绿设计稿主题
    public static let `default` = EMKitTheme()
}
