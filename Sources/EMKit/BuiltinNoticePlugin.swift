import UIKit

// MARK: - 内置系统灰条提示插件配置（builtin.notice）

/// `EMKitNoticePlugin` 配置：支持整体开关与各场景自定义灰条模板
public struct EMKitNoticeConfig: @unchecked Sendable {
    /// 是否自动写入系统灰条（默认开启；设为 false 时仍保留 `message.insertNotice` 能力但不自动生成）
    public var enabled: Bool
    /// 同意好友申请模板（入参：对方 userId、对方展示名）
    public var contactAcceptedTemplate: @Sendable (String, String) -> NoticeBody
    /// 创建群聊模板（入参：群 ID、初始成员 [(userId, displayName)]）
    public var groupCreatedTemplate: @Sendable (String, [(String, String)]) -> NoticeBody
    /// 邀请群成员模板（入参：群 ID、被邀请成员 [(userId, displayName)]）
    public var groupInvitedTemplate: @Sendable (String, [(String, String)]) -> NoticeBody
    /// 移出群成员模板（入参：群 ID、被移出成员 [(userId, displayName)]）
    public var groupRemovedTemplate: @Sendable (String, [(String, String)]) -> NoticeBody
    /// 撤回消息模板（入参：撤回者 userId、展示名、是否己方撤回）
    public var messageRecalledTemplate: @Sendable (String?, String?, Bool) -> NoticeBody

    public init(
        enabled: Bool = true,
        contactAcceptedTemplate: @escaping @Sendable (String, String) -> NoticeBody = EMKitNoticeConfig.defaultContactAcceptedTemplate,
        groupCreatedTemplate: @escaping @Sendable (String, [(String, String)]) -> NoticeBody = EMKitNoticeConfig.defaultGroupCreatedTemplate,
        groupInvitedTemplate: @escaping @Sendable (String, [(String, String)]) -> NoticeBody = EMKitNoticeConfig.defaultGroupInvitedTemplate,
        groupRemovedTemplate: @escaping @Sendable (String, [(String, String)]) -> NoticeBody = EMKitNoticeConfig.defaultGroupRemovedTemplate,
        messageRecalledTemplate: @escaping @Sendable (String?, String?, Bool) -> NoticeBody = EMKitNoticeConfig.defaultMessageRecalledTemplate
    ) {
        self.enabled = enabled
        self.contactAcceptedTemplate = contactAcceptedTemplate
        self.groupCreatedTemplate = groupCreatedTemplate
        self.groupInvitedTemplate = groupInvitedTemplate
        self.groupRemovedTemplate = groupRemovedTemplate
        self.messageRecalledTemplate = messageRecalledTemplate
    }

    /// 默认配置
    public static let `default` = EMKitNoticeConfig()

    /// 默认「同意好友申请」灰条模板：`你添加了 [User B] 打个招呼吧！`
    public static func defaultContactAcceptedTemplate(userId: String, displayName: String) -> NoticeBody {
        let segments: [NoticeSegment] = [
            NoticeSegment(kind: .text, text: "你添加了 "),
            NoticeSegment(kind: .user, text: displayName, userId: userId),
            NoticeSegment(kind: .text, text: " 打个招呼吧！"),
        ]
        return NoticeBody(
            templateId: "contact.accepted",
            segments: segments,
            fallbackText: "你添加了 \(displayName) 打个招呼吧！"
        )
    }

    /// 默认「创建群聊」灰条模板
    public static func defaultGroupCreatedTemplate(groupId: String, members: [(String, String)]) -> NoticeBody {
        if members.isEmpty {
            return NoticeBody(
                templateId: "group.created",
                segments: [NoticeSegment(kind: .text, text: "你创建了群聊")],
                fallbackText: "你创建了群聊"
            )
        }
        var segments: [NoticeSegment] = [NoticeSegment(kind: .text, text: "你邀请了 ")]
        segments.append(contentsOf: makeUserSegments(members))
        segments.append(NoticeSegment(kind: .text, text: " 加入群聊"))
        return NoticeBody(
            templateId: "group.created",
            segments: segments,
            fallbackText: segments.map(\.text).joined()
        )
    }

    /// 默认「邀请群成员」灰条模板：`你邀请了 [User B] 加入群聊`
    public static func defaultGroupInvitedTemplate(groupId: String, members: [(String, String)]) -> NoticeBody {
        var segments: [NoticeSegment] = [NoticeSegment(kind: .text, text: "你邀请了 ")]
        segments.append(contentsOf: makeUserSegments(members))
        segments.append(NoticeSegment(kind: .text, text: " 加入群聊"))
        return NoticeBody(
            templateId: "group.invited",
            segments: segments,
            fallbackText: segments.map(\.text).joined()
        )
    }

    /// 默认「移出群成员」灰条模板：`你将 [User B] 移出了群聊`
    public static func defaultGroupRemovedTemplate(groupId: String, members: [(String, String)]) -> NoticeBody {
        var segments: [NoticeSegment] = [NoticeSegment(kind: .text, text: "你将 ")]
        segments.append(contentsOf: makeUserSegments(members))
        segments.append(NoticeSegment(kind: .text, text: " 移出了群聊"))
        return NoticeBody(
            templateId: "group.removed",
            segments: segments,
            fallbackText: segments.map(\.text).joined()
        )
    }

    /// 默认「撤回消息」灰条模板：`你撤回了一条消息` 或 `[User B] 撤回了一条消息`
    public static func defaultMessageRecalledTemplate(operatorId: String?, displayName: String?, isSelf: Bool) -> NoticeBody {
        if isSelf {
            return NoticeBody(
                templateId: "message.recalled",
                segments: [NoticeSegment(kind: .text, text: "你撤回了一条消息")],
                fallbackText: "你撤回了一条消息"
            )
        }
        if let uid = operatorId, !uid.isEmpty {
            let name = (displayName?.isEmpty == false) ? displayName! : uid
            let segments: [NoticeSegment] = [
                NoticeSegment(kind: .user, text: name, userId: uid),
                NoticeSegment(kind: .text, text: " 撤回了一条消息"),
            ]
            return NoticeBody(
                templateId: "message.recalled",
                segments: segments,
                fallbackText: "\(name) 撤回了一条消息"
            )
        }
        return NoticeBody(
            templateId: "message.recalled",
            segments: [NoticeSegment(kind: .text, text: "对方撤回了一条消息")],
            fallbackText: "对方撤回了一条消息"
        )
    }

    /// 将多个 `(userId, displayName)` 拼接为带顿号分隔的 `.user` 高亮片段序列
    private static func makeUserSegments(_ members: [(String, String)]) -> [NoticeSegment] {
        var result: [NoticeSegment] = []
        for (idx, item) in members.enumerated() {
            if idx > 0 {
                result.append(NoticeSegment(kind: .text, text: "、"))
            }
            result.append(NoticeSegment(kind: .user, text: item.1, userId: item.0))
        }
        return result
    }
}

// MARK: - 内置系统灰条插件（builtin.notice）

/// 内置系统灰条插件（`builtin.notice`），在 `Kit.setup` 中默认加载，支持宿主通过 `replaces: ["builtin.notice"]` 替换或自定义配置：
/// - 在 `contact.acceptRequest`、`group.create`、`group.addMembers`、`group.removeMembers`、`message.recall` 成功后自动写入灰条；
/// - 监听 SDK 远端撤回/好友通过事件自动写入灰条（并防本端操作双写去重）；
/// - 默认绑定 `Intents.messageNoticeEntityTap`，点击 `kind == .user` 跳转 `userProfile` 页面。
@MainActor
public final class EMKitNoticePlugin: EmPlugin {
    /// 内置插件固定标识
    public static let pluginId = "builtin.notice"

    public let id = EMKitNoticePlugin.pluginId
    public let version = EMKitVersion.current

    /// 插件配置（支持开关与自定义模板）
    public var config: EMKitNoticeConfig

    /// 通知中心观察者令牌
    private var notificationObserver: NSObjectProtocol?

    /// 最近通过本端 Op 写入过撤回灰条的消息 ID（避免 SDK 回调重复写入）
    private var recentlyHandledRecallIds: Set<String> = []

    /// 最近通过本端 Op 写入过好友灰条的 userId（避免 SDK 回调重复写入）
    private var recentlyHandledFriendIds: Set<String> = []

    public init(config: EMKitNoticeConfig = .default) {
        self.config = config
    }

    deinit {
        if let observer = notificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func onLogout() {
        recentlyHandledRecallIds.removeAll()
        recentlyHandledFriendIds.removeAll()
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 拦截 contact.acceptRequest：同意好友申请后写入「你添加了 [User B] 打个招呼吧！」
        api.intercept(Ops.contactAcceptRequest) { [weak self] input, next in
            try await next(input)
            guard let self else { return }
            let enabled = await MainActor.run { self.config.enabled }
            guard enabled else { return }
            let notice = await MainActor.run { () -> NoticeBody in
                self.recentlyHandledFriendIds.insert(input.userId)
                let name = SdkBridge.shared.displayName(for: input.userId)
                return self.config.contactAcceptedTemplate(input.userId, name)
            }
            await Self.insertNoticeSafely(
                conversationId: input.userId,
                conversationType: .single,
                notice: notice
            )
        }

        // 2. 拦截 group.create：建群成功后在群会话写入灰条
        api.intercept(Ops.groupCreate) { [weak self] input, next in
            let output = try await next(input)
            guard let self else { return output }
            let enabled = await MainActor.run { self.config.enabled }
            guard enabled else { return output }
            let notice = await MainActor.run { () -> NoticeBody in
                let pairs = input.memberIds.map { ($0, SdkBridge.shared.displayName(for: $0)) }
                return self.config.groupCreatedTemplate(output.groupId, pairs)
            }
            await Self.insertNoticeSafely(
                conversationId: output.groupId,
                conversationType: .group,
                notice: notice
            )
            return output
        }

        // 3. 拦截 group.addMembers：邀请成员入群成功后写入「你邀请了 [User B] 加入群聊」
        api.intercept(Ops.groupAddMembers) { [weak self] input, next in
            try await next(input)
            guard let self, !input.userIds.isEmpty else { return }
            let enabled = await MainActor.run { self.config.enabled }
            guard enabled else { return }
            let notice = await MainActor.run { () -> NoticeBody in
                let pairs = input.userIds.map { ($0, SdkBridge.shared.displayName(for: $0)) }
                return self.config.groupInvitedTemplate(input.groupId, pairs)
            }
            await Self.insertNoticeSafely(
                conversationId: input.groupId,
                conversationType: .group,
                notice: notice
            )
        }

        // 4. 拦截 group.removeMembers：移出成员成功后写入「你将 [User B] 移出了群聊」
        api.intercept(Ops.groupRemoveMembers) { [weak self] input, next in
            try await next(input)
            guard let self, !input.userIds.isEmpty else { return }
            let enabled = await MainActor.run { self.config.enabled }
            guard enabled else { return }
            let notice = await MainActor.run { () -> NoticeBody in
                let pairs = input.userIds.map { ($0, SdkBridge.shared.displayName(for: $0)) }
                return self.config.groupRemovedTemplate(input.groupId, pairs)
            }
            await Self.insertNoticeSafely(
                conversationId: input.groupId,
                conversationType: .group,
                notice: notice
            )
        }

        // 5. 拦截 message.recall：先记录原消息所属会话，撤回成功后写入「你撤回了一条消息」
        api.intercept(Ops.messageRecall) { [weak self] input, next in
            let targetMeta = await MainActor.run { () -> (String, ConversationType)? in
                guard let msg = SdkBridge.shared.findMessage(messageId: input.messageId) else { return nil }
                return (msg.conversationId, msg.conversationType)
            }
            try await next(input)
            guard let self, let (convId, convType) = targetMeta else { return }
            let enabled = await MainActor.run { self.config.enabled }
            guard enabled else { return }
            let notice = await MainActor.run { () -> NoticeBody in
                self.recentlyHandledRecallIds.insert(input.messageId)
                let me = SdkBridge.shared.currentUserId
                let myName = me.map { SdkBridge.shared.displayName(for: $0) }
                return self.config.messageRecalledTemplate(me, myName, true)
            }
            await Self.insertNoticeSafely(
                conversationId: convId,
                conversationType: convType,
                notice: notice
            )
        }

        // 6. 监听 SDK 远端系统事件（如对端撤回消息、对端同意好友申请）
        if let old = notificationObserver {
            NotificationCenter.default.removeObserver(old)
        }
        notificationObserver = NotificationCenter.default.addObserver(
            forName: EMKitChatNotifications.sdkNoticeEvent,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let userInfo = note.userInfo else { return }
            let kind = userInfo["kind"] as? String ?? ""
            let convId = userInfo["conversationId"] as? String ?? ""
            let rawType = userInfo["conversationType"] as? String ?? ConversationType.single.rawValue
            let convType = ConversationType(rawValue: rawType) ?? .single
            let userId = userInfo["userId"] as? String
            let messageId = userInfo["messageId"] as? String
            Task { @MainActor [weak self] in
                guard let self, self.config.enabled, !convId.isEmpty else { return }
                await self.handleSdkNoticeEvent(
                    kind: kind,
                    conversationId: convId,
                    conversationType: convType,
                    userId: userId,
                    messageId: messageId
                )
            }
        }

        // 7. 默认绑定 message.noticeEntityTap 意图：点击高亮人名（kind == .user）跳转用户资料页
        api.bindIntent(Intents.messageNoticeEntityTap) { payload in
            await MainActor.run {
                guard payload.segment.kind == .user,
                      let uid = payload.segment.userId,
                      !uid.isEmpty else { return }
                let cached = SdkBridge.shared.user(for: uid)
                let user = User(
                    userId: uid,
                    nickname: (cached?.nickname?.isEmpty == false) ? cached?.nickname : payload.segment.text,
                    avatarUrl: cached?.avatarUrl
                )
                let profileVC = UserProfilePageViewController(user: user, kit: .shared)
                guard let topVC = Kit.shared.topViewController() else { return }
                if let nav = topVC.navigationController {
                    nav.pushViewController(profileVC, animated: true)
                } else if let nav = topVC as? UINavigationController {
                    nav.pushViewController(profileVC, animated: true)
                } else {
                    topVC.present(UINavigationController(rootViewController: profileVC), animated: true)
                }
            }
        }
    }

    /// 处理来自 `SdkBridge` 的远端系统事件并写入对应灰条（含去重保护）
    private func handleSdkNoticeEvent(
        kind: String,
        conversationId: String,
        conversationType: ConversationType,
        userId: String?,
        messageId: String?
    ) async {
        switch kind {
        case "recall":
            if let messageId, recentlyHandledRecallIds.remove(messageId) != nil {
                return
            }
            let me = SdkBridge.shared.currentUserId
            let isSelf = (userId != nil && userId == me)
            let name = userId.map { SdkBridge.shared.displayName(for: $0) }
            let notice = config.messageRecalledTemplate(userId, name, isSelf)
            await Self.insertNoticeSafely(
                conversationId: conversationId,
                conversationType: conversationType,
                notice: notice
            )
        case "friendAdded":
            guard let uid = userId, !uid.isEmpty else { return }
            if recentlyHandledFriendIds.remove(uid) != nil {
                return
            }
            let name = SdkBridge.shared.displayName(for: uid)
            let notice = config.contactAcceptedTemplate(uid, name)
            await Self.insertNoticeSafely(
                conversationId: uid,
                conversationType: .single,
                notice: notice
            )
        default:
            break
        }
    }

    /// 通过 `Ops.messageInsertNotice` 统一写入灰条（支持被宿主 intercept / override）
    private static func insertNoticeSafely(
        conversationId: String,
        conversationType: ConversationType,
        notice: NoticeBody
    ) async {
        let kit = await MainActor.run { Kit.shared }
        let ctx = await MainActor.run { kit.makeInternalCtx(flowName: EMKitNoticePlugin.pluginId) }
        _ = try? await kit.run(
            Ops.messageInsertNotice,
            MessageInsertNoticeInput(
                conversationId: conversationId,
                conversationType: conversationType,
                notice: notice,
                timestamp: Int(Date().timeIntervalSince1970 * 1000)
            ),
            ctx: ctx
        )
    }
}

// MARK: - 居中无头像灰条渲染视图（精准富文本点击检测）

/// 居中灰底圆角胶囊系统提示视图：
/// - 圆角 8pt、灰底、12pt 字号、`kind == .user` 实时解析 `userCache` 最新昵称并以主色高亮；
/// - 基于 `NSLayoutManager` 精准字符命中检测，仅当点击位置落在高亮 `.user` / `.action` 片段边界内才触发回调，点击普通文本或空白区域不响应。
@MainActor
public final class EMNoticeMessageView: UIView {

    /// 内部不可编辑富文本视图（用于精确排版与 `layoutManager` 命中计算）
    public let textView = UITextView()

    /// 当前渲染后的完整纯文本（便于单测断言昵称实时解析结果）
    public private(set) var renderedText: String = ""

    /// 当前所有可点击高亮片段的字符范围映射（供点击命中与单测验证）
    public private(set) var clickableRanges: [(range: NSRange, segment: NoticeSegment)] = []

    /// 点击高亮实体（`.user` / `.action`）回调
    public var onTapSegment: ((NoticeSegment) -> Void)?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        // 圆角 8pt 灰底胶囊容器
        layer.cornerRadius = 8
        clipsToBounds = true
        accessibilityIdentifier = "emkit_notice_capsule"

        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.textAlignment = .center
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)

        // 绑定精准点击手势（仅在点击到高亮片段范围时才回调）
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        textView.addGestureRecognizer(tap)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            textView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 配置灰条富文本内容，对 `kind == .user` 实时解析 `SdkBridge.shared.user(for:)` 最新昵称
    public func configure(notice: NoticeBody, theme: EMKitTheme = .default) {
        backgroundColor = theme.softColor

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: theme.mutedColor,
        ]
        let highlightAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: theme.primaryColor,
        ]

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 2

        let attributed = NSMutableAttributedString()
        var ranges: [(range: NSRange, segment: NoticeSegment)] = []

        let segmentsToRender: [NoticeSegment]
        if !notice.segments.isEmpty {
            segmentsToRender = notice.segments
        } else if let fallback = notice.fallbackText, !fallback.isEmpty {
            segmentsToRender = [NoticeSegment(kind: .text, text: fallback)]
        } else {
            segmentsToRender = []
        }

        for seg in segmentsToRender {
            let start = attributed.length
            switch seg.kind {
            case .text:
                attributed.append(NSAttributedString(string: seg.text, attributes: normalAttrs))
            case .user:
                // 实时从用户资料缓存解析最新昵称，无缓存时回退 segment.text 或 userId
                let displayText: String
                if let uid = seg.userId,
                   let cachedNick = SdkBridge.shared.user(for: uid)?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !cachedNick.isEmpty {
                    displayText = cachedNick
                } else if !seg.text.isEmpty {
                    displayText = seg.text
                } else {
                    displayText = seg.userId ?? ""
                }
                attributed.append(NSAttributedString(string: displayText, attributes: highlightAttrs))
                let range = NSRange(location: start, length: (displayText as NSString).length)
                if range.length > 0 {
                    var resolvedSeg = seg
                    resolvedSeg.text = displayText
                    ranges.append((range: range, segment: resolvedSeg))
                }
            case .action:
                attributed.append(NSAttributedString(string: seg.text, attributes: highlightAttrs))
                let range = NSRange(location: start, length: (seg.text as NSString).length)
                if range.length > 0 {
                    ranges.append((range: range, segment: seg))
                }
            }
        }

        if attributed.length > 0 {
            attributed.addAttribute(
                .paragraphStyle,
                value: paragraph,
                range: NSRange(location: 0, length: attributed.length)
            )
        }

        renderedText = attributed.string
        clickableRanges = ranges
        textView.attributedText = attributed
    }

    /// 精准命中检测：根据 `textView` 内部坐标判断点击是否落在某个可点击高亮片段的字形边界内
    public func hitTestSegment(at pointInTextView: CGPoint) -> NoticeSegment? {
        guard !clickableRanges.isEmpty, textView.attributedText.length > 0 else { return nil }
        let layoutManager = textView.layoutManager
        let textContainer = textView.textContainer
        layoutManager.ensureLayout(for: textContainer)

        let containerPoint = CGPoint(
            x: pointInTextView.x - textView.textContainerInset.left,
            y: pointInTextView.y - textView.textContainerInset.top
        )
        let glyphIndex = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }

        // 二次校验点击点确实落在字形外框内，避免点击行尾空白误触发
        let glyphRect = layoutManager.boundingRect(
            forGlyphRange: NSRange(location: glyphIndex, length: 1),
            in: textContainer
        )
        guard glyphRect.insetBy(dx: -2, dy: -2).contains(containerPoint) else { return nil }

        let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        for entry in clickableRanges {
            if NSLocationInRange(charIndex, entry.range) {
                return entry.segment
            }
        }
        return nil
    }

    /// 计算指定字符索引在 `textView` 坐标系下的中心点（便于单元测试精准模拟点击坐标）
    public func centerPoint(forCharacterRange range: NSRange) -> CGPoint? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        let layoutManager = textView.layoutManager
        let textContainer = textView.textContainer
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        guard !rect.isEmpty else { return nil }
        return CGPoint(
            x: rect.midX + textView.textContainerInset.left,
            y: rect.midY + textView.textContainerInset.top
        )
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let loc = gesture.location(in: textView)
        if let hit = hitTestSegment(at: loc) {
            onTapSegment?(hit)
        }
    }
}
