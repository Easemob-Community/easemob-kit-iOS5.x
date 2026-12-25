import UIKit

// MARK: - 版本信息

/// EMKit 版本号常量
public enum EMKitVersion {
    /// 当前语义化版本（0.5.0：同步 catalog v0.5.0，新增内置群 @ 提及插件 EMKitMentionPlugin 与独立产品 EMKitReadReceipt、EMKitPresence）
    public static let current = "0.5.0"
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

    /// 便捷构造合并转发消息（type = combine）
    static func makeCombine(
        messageId: String = UUID().uuidString,
        conversationId: String,
        conversationType: ConversationType,
        from: String,
        to: String,
        combine: CombineBody,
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
            type: .combine,
            text: nil,
            attachment: nil,
            location: nil,
            card: nil,
            combine: combine,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: status,
            direction: direction,
            ext: ext
        )
    }

    /// 便捷构造系统灰条提示消息（type = notice，居中无头像灰底胶囊）
    static func makeNotice(
        messageId: String = "notice_\(UUID().uuidString)",
        conversationId: String,
        conversationType: ConversationType,
        from: String = "system",
        to: String = "",
        notice: NoticeBody,
        timestamp: Int = Int(Date().timeIntervalSince1970 * 1000),
        ext: [String: String] = [:]
    ) -> Message {
        // 拼接全部片段纯文本作为兜底文本与搜索文本
        let plainText = notice.plainText
        return Message(
            messageId: messageId,
            localId: messageId,
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: to.isEmpty ? conversationId : to,
            type: .notice,
            text: plainText,
            attachment: nil,
            location: nil,
            card: nil,
            combine: nil,
            timestamp: timestamp,
            localTimestamp: timestamp,
            status: .received,
            direction: .receive,
            ext: ext,
            notice: notice,
            isListened: nil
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
        case .combine:
            return "[聊天记录]"
        case .notice:
            // 系统灰条预览直接拼接 segments 纯文本，为空时回退 fallbackText 或 text
            if let notice {
                let joined = notice.plainText
                if !joined.isEmpty { return joined }
            }
            return text ?? "[系统提示]"
        }
    }
}

// MARK: - NoticeBody 便利扩展与编解码器

public extension NoticeBody {
    /// 将 `segments` 按顺序拼接为纯文本；若片段为空则回退 `fallbackText`
    var plainText: String {
        let joined = segments.map(\.text).joined()
        if !joined.isEmpty { return joined }
        return fallbackText ?? ""
    }
}

/// 负责 `NoticeBody` 与自定义消息 `customExt` 之间的 JSON 双向编解码
public enum NoticeCodec {
    /// 存入自定义消息 `customExt` 的 JSON 字段键名
    public static let bodyKey = "noticeBody"
    /// 存入自定义消息 `customExt` 的兜底纯文本键名
    public static let fallbackKey = "fallbackText"

    /// 将 `NoticeBody` 编码为 JSON 字符串
    public static func encode(_ notice: NoticeBody) -> String? {
        // 逐个转换片段为字典结构
        let segDicts: [[String: Any]] = notice.segments.map { seg in
            var dict: [String: Any] = [
                "kind": seg.kind.rawValue,
                "text": seg.text,
            ]
            if let userId = seg.userId { dict["userId"] = userId }
            if let actionId = seg.actionId { dict["actionId"] = actionId }
            if let payload = seg.payload, !payload.isEmpty { dict["payload"] = payload }
            return dict
        }
        var root: [String: Any] = ["segments": segDicts]
        if let templateId = notice.templateId { root["templateId"] = templateId }
        if let fallbackText = notice.fallbackText { root["fallbackText"] = fallbackText }
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// 从自定义消息 `customExt` 字典解码 `NoticeBody`
    public static func decode(from customExt: [String: String]?) -> NoticeBody? {
        guard let customExt else { return nil }
        if let jsonStr = customExt[bodyKey], let body = decode(fromJsonString: jsonStr) {
            return body
        }
        if let fallback = customExt[fallbackKey], !fallback.isEmpty {
            return NoticeBody(
                templateId: nil,
                segments: [NoticeSegment(kind: .text, text: fallback)],
                fallbackText: fallback
            )
        }
        return nil
    }

    /// 从 JSON 字符串解码 `NoticeBody`
    public static func decode(fromJsonString jsonStr: String) -> NoticeBody? {
        guard let data = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let templateId = root["templateId"] as? String
        let fallbackText = root["fallbackText"] as? String
        let rawSegments = root["segments"] as? [[String: Any]] ?? []
        let segments: [NoticeSegment] = rawSegments.compactMap { item in
            let text = (item["text"] as? String) ?? ""
            let rawKind = (item["kind"] as? String) ?? NoticeSegmentKind.text.rawValue
            let kind = NoticeSegmentKind(rawValue: rawKind) ?? .text
            let userId = item["userId"] as? String
            let actionId = item["actionId"] as? String
            let payload = item["payload"] as? [String: String]
            return NoticeSegment(kind: kind, text: text, userId: userId, actionId: actionId, payload: payload)
        }
        if segments.isEmpty, let fallbackText, !fallbackText.isEmpty {
            return NoticeBody(
                templateId: templateId,
                segments: [NoticeSegment(kind: .text, text: fallbackText)],
                fallbackText: fallbackText
            )
        }
        return NoticeBody(templateId: templateId, segments: segments, fallbackText: fallbackText)
    }
}

// MARK: - 文件名保留扩展名中间省略工具

/// 文本截断与省略工具集（用于文件气泡等单行防撑爆场景）
public enum EMTextTruncator {
    /// 对超长文件名做保留扩展名的中间省略（例如 `2026_Q4_fin...report.pdf`）
    /// - Parameters:
    ///   - fileName: 原始文件名
    ///   - maxLength: 允许保留的最大字符数（默认 24，低于 8 自动钳制为 8）
    /// - Returns: 省略后的单行安全文件名，始终保留完整扩展名（若存在）
    public static func middleTruncateFileName(_ fileName: String, maxLength: Int = 24) -> String {
        // 清理换行符确保单行展示
        let singleLine = fileName
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = max(8, maxLength)
        guard singleLine.count > limit else { return singleLine }

        let ns = singleLine as NSString
        let ext = ns.pathExtension
        let hasValidExt = !ext.isEmpty && ext.count <= 10 && singleLine.count > ext.count + 2
        let ellipsis = "..."

        if hasValidExt {
            // 保留「.扩展名」与扩展名前少量尾部字符，前半段取剩余长度
            let extSuffix = ".\(ext)"
            let stem = ns.deletingPathExtension
            let availableForStem = limit - extSuffix.count - ellipsis.count
            if availableForStem >= 4 {
                let tailKeep = min(4, max(2, availableForStem / 3))
                let headKeep = max(2, availableForStem - tailKeep)
                let head = String(stem.prefix(headKeep))
                let tail = String(stem.suffix(tailKeep))
                return "\(head)\(ellipsis)\(tail)\(extSuffix)"
            } else {
                // 极端短上限：至少保留 2 个前缀字符 + 省略号 + 扩展名
                let head = String(stem.prefix(max(1, limit - extSuffix.count - ellipsis.count)))
                return "\(head)\(ellipsis)\(extSuffix)"
            }
        } else {
            // 无扩展名时对称中间省略
            let available = max(2, limit - ellipsis.count)
            let headKeep = (available + 1) / 2
            let tailKeep = available - headKeep
            return "\(String(singleLine.prefix(headKeep)))\(ellipsis)\(String(singleLine.suffix(tailKeep)))"
        }
    }
}

// MARK: - 引用元数据编解码器（对齐六端 ext["msgQuote"] 契约）

/// 负责 `QuoteRef` 与消息扩展字段 `ext["msgQuote"]` JSON 字符串之间的双向转换
public enum QuoteCodec {
    /// 扩展字段键名
    public static let extKey = "msgQuote"

    /// 将 `QuoteRef` 编码为 JSON 字符串（写入 `ext["msgQuote"]`）
    public static func encode(_ quote: QuoteRef) -> String? {
        // 同时写入 msgID 与 msgId 字段以兼容跨端旧/新约定
        let dict: [String: Any] = [
            "msgID": quote.msgId,
            "msgId": quote.msgId,
            "msgSender": quote.msgSender,
            "msgType": quote.msgType.rawValue,
            "msgPreview": quote.msgPreview,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// 从消息扩展字段字典中解析 `QuoteRef`（兼容 JSON 字符串与字典对象）
    public static func decode(from ext: [String: Any]?) -> QuoteRef? {
        guard let raw = ext?[extKey] else { return nil }
        if let dict = raw as? [String: Any] {
            return parseDict(dict)
        }
        if let jsonStr = raw as? String {
            return decode(fromJsonString: jsonStr)
        }
        return nil
    }

    /// 从字符串映射的 `ext` 中解析 `QuoteRef`
    public static func decode(fromStringExt ext: [String: String]) -> QuoteRef? {
        guard let jsonStr = ext[extKey], !jsonStr.isEmpty else { return nil }
        return decode(fromJsonString: jsonStr)
    }

    /// 从 JSON 字符串解析 `QuoteRef`
    public static func decode(fromJsonString jsonStr: String) -> QuoteRef? {
        guard let data = jsonStr.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return parseDict(dict)
    }

    /// 解析字典为强类型 `QuoteRef`
    private static func parseDict(_ dict: [String: Any]) -> QuoteRef? {
        // 兼容 msgId 与 msgID 两种大小写键名
        let msgId = (dict["msgId"] as? String) ?? (dict["msgID"] as? String) ?? ""
        guard !msgId.isEmpty else { return nil }
        let sender = (dict["msgSender"] as? String) ?? ""
        let rawType = (dict["msgType"] as? String) ?? MessageType.text.rawValue
        let msgType = MessageType(rawValue: rawType) ?? .text
        let preview = (dict["msgPreview"] as? String) ?? ""
        return QuoteRef(msgId: msgId, msgSender: sender, msgType: msgType, msgPreview: preview)
    }
}

// MARK: - 插槽与消息动作上下文

/// 传给所有 `SlotIds.*` 渲染器的上下文对象
@MainActor
public struct SlotRenderContext {
    /// 当前会话 ID（可选）
    public let conversationId: String
    /// 当前会话类型
    public let conversationType: ConversationType
    /// 当前关联的消息（消息级插槽非空，聊天页级插槽如 chat.banner / composer.top 为 nil）
    public let message: Message?
    /// 当前承载页面的 UIViewController（可用于弹出子页面或弹窗）
    public weak var viewController: UIViewController?
    /// 当前 Kit 实例
    public let kit: Kit

    public init(
        conversationId: String,
        conversationType: ConversationType,
        message: Message? = nil,
        viewController: UIViewController? = nil,
        kit: Kit = .shared
    ) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.message = message
        self.viewController = viewController
        self.kit = kit
    }
}

/// 传给消息长按菜单定制器的上下文对象
@MainActor
public struct MessageActionContext {
    /// 当前会话 ID
    public let conversationId: String
    /// 当前会话类型
    public let conversationType: ConversationType
    /// 被长按的目标消息
    public let message: Message
    /// 当前聊天页控制器
    public weak var viewController: UIViewController?
    /// 当前 Kit 实例
    public let kit: Kit

    public init(
        conversationId: String,
        conversationType: ConversationType,
        message: Message,
        viewController: UIViewController? = nil,
        kit: Kit = .shared
    ) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.message = message
        self.viewController = viewController
        self.kit = kit
    }
}

/// 消息长按菜单内置呈现风格
public enum EMMessageMenuStyle: String, Sendable, Equatable {
    /// 系统底部 ActionSheet（默认，与一期保持一致）
    case actionSheet
    /// 5 列网格 Popover 浮层气泡菜单（含三角箭头与底部快捷 Reaction 表情条）
    case popover
}

/// 第 4 档自定义消息菜单呈现器闭包（传入上下文、已解析动作列表与锚点视图）
public typealias EMMessageMenuPresenter = @MainActor (MessageActionContext, [KitAction], UIView?) -> Void

/// 传给上下文感知消息气泡渲染器的完整上下文对象
@MainActor
public struct EMMessageRenderContext {
    /// 当前消息实体
    public let message: Message
    /// 是否为己方发送的消息
    public let isOutgoing: Bool
    /// 附件上传进度（0...100，非上传中为 nil）
    public let uploadProgress: Int?
    /// 附件下载进度（0...100，非下载中为 nil）
    public let downloadProgress: Int?
    /// 当前是否正在播放该条语音消息
    public let isPlayingVoice: Bool
    /// 群已读回执人数（单聊或未知时为 0）
    public let readAckCount: Int
    /// Kit 默认构造的内部视图（可用于二次包装，例如译文内置气泡）
    public let defaultView: UIView?
    /// 当前 Kit 实例
    public let kit: Kit

    public init(
        message: Message,
        isOutgoing: Bool,
        uploadProgress: Int? = nil,
        downloadProgress: Int? = nil,
        isPlayingVoice: Bool = false,
        readAckCount: Int = 0,
        defaultView: UIView? = nil,
        kit: Kit = .shared
    ) {
        self.message = message
        self.isOutgoing = isOutgoing
        self.uploadProgress = uploadProgress
        self.downloadProgress = downloadProgress
        self.isPlayingVoice = isPlayingVoice
        self.readAckCount = readAckCount
        self.defaultView = defaultView
        self.kit = kit
    }
}

/// 聊天页与插件间的轻量 UI 协调通知名称（避免插件直接强引用聊天页私有方法）
public enum EMKitChatNotifications {
    /// 请求聊天页刷新顶部横幅、输入栏插槽与消息列表（userInfo: ["conversationId": String]）
    public static let refreshUI = Notification.Name("EMKit.Chat.RefreshUI")
    /// 请求聊天页滚动并高亮指定消息（userInfo: ["conversationId": String, "messageId": String]）
    public static let scrollToMessage = Notification.Name("EMKit.Chat.ScrollToMessage")
    /// 请求聊天页进入多选模式并预选某条消息（userInfo: ["conversationId": String, "messageId": String]）
    public static let enterMultiSelect = Notification.Name("EMKit.Chat.EnterMultiSelect")
    /// SDK 远端系统事件通知（供 `builtin.notice` 自动插入灰条，userInfo 含 kind / conversationId / conversationType / userId 等）
    public static let sdkNoticeEvent = Notification.Name("EMKit.Sdk.NoticeEvent")
    /// 请求聊天页输入框插入 `@昵称 ` 文本（userInfo: ["conversationId": String, "text": String, "replaceAtKeyword": Bool]）
    public static let mentionInsertText = Notification.Name("EMKit.Mention.InsertText")
    /// 聊天页群聊输入栏文本变化且处于 `@` 触发态时发出（object: ChatViewController, userInfo 含 conversationId / keyword / text）
    public static let mentionInputChanged = Notification.Name("EMKit.Mention.InputChanged")
    /// 请求关闭当前打开的群 `@` 提及成员选择浮层（userInfo: ["conversationId": String]）
    public static let mentionDismissPicker = Notification.Name("EMKit.Mention.DismissPicker")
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
    /// SF Symbols 图标名（向后兼容；优先级低于 iconViewBuilder 与 iconImage）
    public var icon: String?
    /// 真实图标图片（支持宿主传入本地或网络解码后的 UIImage；优先级高于 icon，低于 iconViewBuilder）
    public var iconImage: UIImage?
    /// 自定义图标视图构造器（支持宿主传入任意自定义 UIView，如带角标视图或 SwiftUI UIHostingController 视图；最高优先级）
    public var iconViewBuilder: (@MainActor () -> UIView)?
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

    /// 标准构造器（支持 SF Symbol 与真实 UIImage，保留单尾随闭包零警告兼容性）
    public init(
        id: String,
        label: String,
        icon: String? = nil,
        iconImage: UIImage? = nil,
        style: KitActionStyle = .default,
        subtitle: String? = nil,
        badge: String? = nil,
        placement: KitActionPlacement = .menu,
        visible: Bool = true,
        perform: @escaping @MainActor () -> Void = {}
    ) {
        // 赋值动作唯一标识与展示文案
        self.id = id
        self.label = label
        // 赋值图标源（SF Symbol 名称与真实 UIImage）
        self.icon = icon
        self.iconImage = iconImage
        self.iconViewBuilder = nil
        // 赋值样式、角标、位置、可见性与执行回调
        self.style = style
        self.subtitle = subtitle
        self.badge = badge
        self.placement = placement
        self.visible = visible
        self.perform = perform
    }

    /// 自定义图标视图构造器（显式传入 iconViewBuilder，用于角标视图或 SwiftUI UIHostingController 等场景）
    public init(
        id: String,
        label: String,
        icon: String? = nil,
        iconImage: UIImage? = nil,
        iconViewBuilder: @escaping @MainActor () -> UIView,
        style: KitActionStyle = .default,
        subtitle: String? = nil,
        badge: String? = nil,
        placement: KitActionPlacement = .menu,
        visible: Bool = true,
        perform: @escaping @MainActor () -> Void = {}
    ) {
        // 赋值动作唯一标识与展示文案
        self.id = id
        self.label = label
        // 赋值三档图标源：SF Symbol 名称、真实 UIImage 与自定义 UIView 构造器
        self.icon = icon
        self.iconImage = iconImage
        self.iconViewBuilder = iconViewBuilder
        // 赋值样式、角标、位置、可见性与执行回调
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
    /// 头像圆角（默认 10；传入 >= 18 或 999 时自动按 min(w, h) / 2 裁成正圆）
    public var avatarCornerRadius: CGFloat
    /// 底部输入框圆角（默认 18）
    public var composerCornerRadius: CGFloat
    /// 单聊中是否展示对方发送者昵称（默认 false）
    public var showSingleChatSenderName: Bool
    /// 是否展示己方发送者昵称（默认 false）
    public var showOutgoingSenderName: Bool
    /// 气泡是否四角均匀圆角（true 为四角等圆角，false 保持收发方向微直角）
    public var bubbleUniformCorners: Bool
    /// 会话列表未读角标是否叠加在头像右上角（默认 false，显示在行尾）
    public var unreadBadgeOnAvatar: Bool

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
        bubbleCornerRadius: CGFloat = 16,
        avatarCornerRadius: CGFloat = 10,
        composerCornerRadius: CGFloat = 18,
        showSingleChatSenderName: Bool = false,
        showOutgoingSenderName: Bool = false,
        bubbleUniformCorners: Bool = false,
        unreadBadgeOnAvatar: Bool = false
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
        self.avatarCornerRadius = avatarCornerRadius
        self.composerCornerRadius = composerCornerRadius
        self.showSingleChatSenderName = showSingleChatSenderName
        self.showOutgoingSenderName = showOutgoingSenderName
        self.bubbleUniformCorners = bubbleUniformCorners
        self.unreadBadgeOnAvatar = unreadBadgeOnAvatar
    }

    /// 默认翡翠绿设计稿主题
    public static let `default` = EMKitTheme()
}
