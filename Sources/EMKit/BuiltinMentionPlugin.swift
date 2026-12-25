import UIKit

// MARK: - 群 @ 提及目标与配置

/// 单个群 `@` 提及目标模型（支持具体群成员或 `@所有人`）
public struct EMMentionTarget: Sendable, Equatable {
    /// 被提及的用户 ID（`@所有人` 时为 `"ALL"`）
    public let userId: String
    /// 展示昵称（`@所有人` 时为 `"所有人"`）
    public let displayName: String
    /// 是否为 `@所有人`
    public let isAll: Bool

    public init(userId: String, displayName: String, isAll: Bool = false) {
        self.userId = userId
        self.displayName = displayName
        self.isAll = isAll
    }

    /// 便捷构造 `@所有人` 目标
    public static let all = EMMentionTarget(userId: "ALL", displayName: "所有人", isAll: true)
}

/// `EMKitMentionPlugin` 配置项
public struct EMKitMentionConfig: Sendable, Equatable {
    /// 是否启用群 `@` 提及能力（默认开启）
    public var enabled: Bool
    /// 群成员选择浮层最大高度上限（遵循 UI 规范，默认 240pt）
    public var maxPickerHeight: CGFloat
    /// 是否允许群主/管理员或可选配置展示 `@所有人` 项（默认开启）
    public var allowMentionAll: Bool

    public init(
        enabled: Bool = true,
        maxPickerHeight: CGFloat = 240,
        allowMentionAll: Bool = true
    ) {
        self.enabled = enabled
        self.maxPickerHeight = max(120, maxPickerHeight)
        self.allowMentionAll = allowMentionAll
    }

    /// 默认配置
    public static let `default` = EMKitMentionConfig()
}

// MARK: - 群成员 @ 提及选择浮层视图

/// 群聊输入 `@` 时弹出的成员选择浮层：
/// - 支持顶部关键词实时过滤与置顶 `@所有人` 项；
/// - 严格遵循最大高度上限（默认 240pt）与长昵称单行尾部省略，不撑爆父容器。
@MainActor
public final class EMMentionPickerView: UIView, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {

    /// 允许的最大高度上限（默认 240pt）
    public let maxHeight: CGFloat
    /// 主题配置
    private let theme: EMKitTheme
    /// 全部候选列表（含可选 `@所有人` 项）
    private var allTargets: [EMMentionTarget] = []
    /// 过滤后的当前展示列表（供 UI 展示与单元测试断言）
    public private(set) var filteredTargets: [EMMentionTarget] = []
    /// 选中某项后的回调
    public var onSelect: ((EMMentionTarget) -> Void)?
    /// 请求关闭浮层的回调
    public var onDismiss: (() -> Void)?

    /// 顶部搜索栏
    public let searchBar = UISearchBar()
    /// 候选成员列表
    public let tableView = UITableView(frame: .zero, style: .plain)
    /// 动态高度约束（受 maxHeight 钳制）
    private var heightConstraint: NSLayoutConstraint?

    /// 单行行高常量
    private let rowHeight: CGFloat = 44
    /// 搜索栏高度常量
    private let searchBarHeight: CGFloat = 44

    public init(maxHeight: CGFloat = 240, theme: EMKitTheme = .default) {
        self.maxHeight = max(120, maxHeight)
        self.theme = theme
        super.init(frame: .zero)
        accessibilityIdentifier = "emkit_mention_picker"
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupViews() {
        backgroundColor = theme.surfaceColor
        layer.cornerRadius = 12
        layer.borderWidth = 0.8
        layer.borderColor = theme.lineColor.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowOffset = CGSize(width: 0, height: -2)
        layer.shadowRadius = 8
        clipsToBounds = false

        let container = UIView()
        container.backgroundColor = theme.surfaceColor
        container.layer.cornerRadius = 12
        container.clipsToBounds = true
        container.translatesAutoresizingMaskIntoConstraints = false
        addSubview(container)

        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "搜索群成员"
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.accessibilityIdentifier = "emkit_mention_search_bar"

        tableView.backgroundColor = theme.surfaceColor
        tableView.separatorColor = theme.lineColor
        tableView.rowHeight = rowHeight
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.accessibilityIdentifier = "emkit_mention_table"

        container.addSubview(searchBar)
        container.addSubview(tableView)

        let hConstraint = heightAnchor.constraint(equalToConstant: min(maxHeight, searchBarHeight + rowHeight))
        self.heightConstraint = hConstraint

        NSLayoutConstraint.activate([
            hConstraint,
            container.topAnchor.constraint(equalTo: topAnchor),
            container.bottomAnchor.constraint(equalTo: bottomAnchor),
            container.leadingAnchor.constraint(equalTo: leadingAnchor),
            container.trailingAnchor.constraint(equalTo: trailingAnchor),

            searchBar.topAnchor.constraint(equalTo: container.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            searchBar.heightAnchor.constraint(equalToConstant: searchBarHeight),

            tableView.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    /// 刷新候选成员列表并应用初始过滤词
    public func configure(targets: [EMMentionTarget], keyword: String = "") {
        self.allTargets = targets
        if searchBar.text != keyword {
            searchBar.text = keyword
        }
        applyFilter(keyword: keyword)
    }

    /// 按关键词实时过滤候选成员，并根据结果行数动态钳制浮层高度
    public func applyFilter(keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            filteredTargets = allTargets
        } else {
            filteredTargets = allTargets.filter { target in
                target.displayName.lowercased().contains(trimmed)
                    || target.userId.lowercased().contains(trimmed)
            }
        }
        let rows = max(1, filteredTargets.count)
        let desiredHeight = searchBarHeight + CGFloat(rows) * rowHeight
        heightConstraint?.constant = min(maxHeight, desiredHeight)
        tableView.reloadData()
    }

    /// 当前计算后的浮层目标高度（便于单测校验最大高度约束）
    public var currentTargetHeight: CGFloat {
        heightConstraint?.constant ?? 0
    }

    // MARK: - UISearchBarDelegate

    public func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        applyFilter(keyword: searchText)
    }

    // MARK: - UITableViewDataSource & UITableViewDelegate

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredTargets.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let target = filteredTargets[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = theme.surfaceColor
        cell.selectionStyle = .default

        // 左侧头像或 `@` 标记圆形徽章
        let avatar = EMAvatarView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        if target.isAll {
            avatar.configure(
                name: "@",
                seed: "ALL",
                avatarUrl: nil,
                cornerRadius: theme.avatarCornerRadius,
                fontSize: 15
            )
        } else {
            let cached = SdkBridge.shared.user(for: target.userId)
            avatar.configure(
                name: target.displayName,
                seed: target.userId,
                avatarUrl: cached?.avatarUrl,
                cornerRadius: theme.avatarCornerRadius,
                fontSize: 13
            )
        }

        // 昵称标签严格单行尾部省略，防止超长昵称撑爆浮层
        let nameLabel = UILabel()
        nameLabel.text = target.isAll ? "@所有人" : target.displayName
        nameLabel.font = .systemFont(ofSize: 14.5, weight: target.isAll ? .semibold : .regular)
        nameLabel.textColor = target.isAll ? theme.primaryColor : theme.incomingTextColor
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.contentView.addSubview(avatar)
        cell.contentView.addSubview(nameLabel)

        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 12),
            avatar.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 28),
            avatar.heightAnchor.constraint(equalToConstant: 28),

            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -12),
            nameLabel.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
        ])
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row >= 0, indexPath.row < filteredTargets.count else { return }
        onSelect?(filteredTargets[indexPath.row])
    }
}

// MARK: - 内置群 @ 提及插件（builtin.mention）

/// 内置群 `@` 提及插件（`builtin.mention`），在 `Kit.setup` 中默认加载：
/// - 监听 `Intents.messageAvatarLongPress`：群聊长按成员头像在输入框插入 `@昵称 ` 并记录目标 `userId`；
/// - 监听群聊输入 `@` 弹出 `EMMentionPickerView`（支持关键词搜索、`@所有人`、最大高度与长昵称单行省略）；
/// - `beforeSend` 自动写入环信标准扩展字段 `ext["em_at_list"]`（`"ALL"` 或 JSON 数组 `["u1","u2"]`）；
/// - `afterReceive` 识别针对当前用户的 `@我` / `@所有人` 并将 `conversation.hasMentionMe` 置 `true`。
@MainActor
public final class EMKitMentionPlugin: EmPlugin {
    /// 内置插件固定标识
    public static let pluginId = "builtin.mention"
    /// 环信标准 `@` 提及扩展字段键名
    public static let atListExtKey = "em_at_list"

    public let id = EMKitMentionPlugin.pluginId
    public let version = EMKitVersion.current

    /// 插件配置
    public var config: EMKitMentionConfig

    /// 各群会话待发送的提及目标列表：conversationId → [EMMentionTarget]
    private var pendingMentionsByConv: [String: [EMMentionTarget]] = [:]

    /// 当前正在展示的群成员选择浮层（弱引用持有）
    public private(set) weak var activePickerView: EMMentionPickerView?

    /// 通知观察者令牌列表
    private var notificationObservers: [NSObjectProtocol] = []

    public init(config: EMKitMentionConfig = .default) {
        self.config = config
    }

    deinit {
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func onLogout() {
        pendingMentionsByConv.removeAll()
        dismissActivePicker()
    }

    public func install(api: EmPluginAPI) throws {
        // 清理旧观察者防止重复绑定
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        notificationObservers.removeAll()

        // 1. 绑定长按头像意图：群聊长按其他成员头像时在输入框插入 `@昵称 ` 并记录目标
        api.bindIntent(Intents.messageAvatarLongPress) { [weak self] payload in
            await MainActor.run {
                guard let self, self.config.enabled else { return }
                guard payload.conversationType == .group else { return }
                // 忽略长按自己头像
                if let me = SdkBridge.shared.currentUserId, !me.isEmpty, payload.userId == me {
                    return
                }
                let displayName = SdkBridge.shared.displayName(for: payload.userId)
                let target = EMMentionTarget(userId: payload.userId, displayName: displayName, isAll: false)
                self.addPendingMention(target, conversationId: payload.conversationId)
                // 通知聊天页在输入框光标处插入 `@昵称 `
                NotificationCenter.default.post(
                    name: EMKitChatNotifications.mentionInsertText,
                    object: nil,
                    userInfo: [
                        "conversationId": payload.conversationId,
                        "text": "@\(displayName) ",
                        "replaceAtKeyword": false,
                    ]
                )
            }
        }

        // 2. 监听群聊输入栏键入 `@` 通知，弹出或过滤群成员选择浮层
        let inputObs = NotificationCenter.default.addObserver(
            forName: EMKitChatNotifications.mentionInputChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let userInfo = note.userInfo,
                  let convId = userInfo["conversationId"] as? String else { return }
            let keyword = userInfo["keyword"] as? String
            let hostVC = note.object as? ChatViewController
            Task { @MainActor [weak self] in
                guard let self, self.config.enabled else { return }
                if let keyword, let hostVC {
                    self.presentOrUpdatePicker(in: hostVC, conversationId: convId, keyword: keyword)
                } else {
                    self.dismissActivePicker()
                }
            }
        }
        notificationObservers.append(inputObs)

        // 3. 监听关闭浮层通知（列表滚动 / 键盘收起等）
        let dismissObs = NotificationCenter.default.addObserver(
            forName: EMKitChatNotifications.mentionDismissPicker,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismissActivePicker()
            }
        }
        notificationObservers.append(dismissObs)

        // 4. 注册 beforeSend 中间件：自动写入环信标准扩展字段 `ext["em_at_list"]`
        api.addBeforeSendMiddleware { [weak self] message in
            guard let self else { return message }
            return await MainActor.run {
                guard self.config.enabled,
                      message.conversationType == .group,
                      message.type == .text else {
                    return message
                }
                return self.enrichOutgoingMessageWithMentions(message)
            }
        }

        // 5. 注册 afterReceive 中间件：检测 `@我` 或 `@所有人`，置 `conversation.hasMentionMe = true`
        api.addAfterReceiveMiddleware { [weak self] message in
            guard let self else { return message }
            await MainActor.run {
                guard self.config.enabled,
                      message.conversationType == .group,
                      message.direction == .receive else { return }
                let me = SdkBridge.shared.currentUserId
                if Self.shouldMentionUser(in: message, userId: me) {
                    SdkBridge.shared.setConversationHasMentionMe(message.conversationId, hasMentionMe: true)
                }
            }
            return message
        }
    }

    // MARK: - 公开辅助方法（支持插件扩展与单元测试直接验证）

    /// 记录指定群会话的待发送提及目标（按 userId 去重）
    public func addPendingMention(_ target: EMMentionTarget, conversationId: String) {
        var list = pendingMentionsByConv[conversationId] ?? []
        if !list.contains(where: { $0.userId == target.userId && $0.isAll == target.isAll }) {
            list.append(target)
            pendingMentionsByConv[conversationId] = list
        }
    }

    /// 读取指定群会话当前的待发送提及目标列表
    public func pendingMentions(for conversationId: String) -> [EMMentionTarget] {
        pendingMentionsByConv[conversationId] ?? []
    }

    /// 清空指定群会话的待发送提及目标
    public func clearPendingMentions(for conversationId: String) {
        pendingMentionsByConv.removeValue(forKey: conversationId)
    }

    /// 构造指定群会话的候选提及目标列表（含群主/管理员可选 `@所有人` 项，自动排除当前用户）
    public func buildCandidateTargets(for groupId: String) -> [EMMentionTarget] {
        let me = SdkBridge.shared.currentUserId
        let members = SdkBridge.shared.groupMembers[groupId] ?? []
        let group = SdkBridge.shared.groups.first(where: { $0.groupId == groupId })

        var targets: [EMMentionTarget] = []
        // 判断当前用户是否具备 `@所有人` 权限（群主 / 管理员，或群角色未知且开启 allowMentionAll）
        let myRole = members.first(where: { $0.userId == me })?.role
        let isOwnerOrAdmin = (myRole == .owner || myRole == .admin)
            || (me != nil && group?.ownerId == me)
            || (myRole == nil)
        if config.allowMentionAll && isOwnerOrAdmin {
            targets.append(.all)
        }

        // 添加除自己以外的全部群成员
        var seen: Set<String> = []
        for member in members {
            if let me, !me.isEmpty, member.userId == me { continue }
            guard seen.insert(member.userId).inserted else { continue }
            let name = SdkBridge.shared.displayName(for: member.userId)
            targets.append(EMMentionTarget(userId: member.userId, displayName: name, isAll: false))
        }
        return targets
    }

    /// 为待发送群文本消息自动补充 `ext["em_at_list"]` 并清空已消费的待发送记录
    public func enrichOutgoingMessageWithMentions(_ message: Message) -> Message {
        let convId = message.conversationId
        defer { pendingMentionsByConv.removeValue(forKey: convId) }

        // 若宿主已显式写入 `em_at_list` 则保留不覆盖
        if let existing = message.ext[Self.atListExtKey], !existing.isEmpty {
            return message
        }

        let text = message.text ?? ""
        let pending = pendingMentionsByConv[convId] ?? []
        guard !pending.isEmpty else { return message }

        var updated = message
        // 若文本包含 `@所有人` 且待发送列表中存在 `@所有人`，按环信协议写 `"ALL"`
        if pending.contains(where: { $0.isAll }) && text.contains("@所有人") {
            updated.ext[Self.atListExtKey] = "ALL"
            return updated
        }

        // 仅保留文本中实际仍包含 `@昵称` 的成员 userId（支持用户发送前删除某个 `@昵称`）
        var matchedUserIds: [String] = []
        for target in pending where !target.isAll {
            if text.contains("@\(target.displayName)") || text.contains("@\(target.userId)") {
                if !matchedUserIds.contains(target.userId) {
                    matchedUserIds.append(target.userId)
                }
            }
        }
        if !matchedUserIds.isEmpty,
           let data = try? JSONSerialization.data(withJSONObject: matchedUserIds, options: []),
           let json = String(data: data, encoding: .utf8) {
            updated.ext[Self.atListExtKey] = json
        }
        return updated
    }

    /// 从输入框末尾提取处于活跃态的 `@关键词`（例如 `"hello @张"` -> `"张"`，`"hello @"` -> `""`，无活跃 `@` 返回 `nil`）
    public static func extractActiveAtKeyword(from text: String) -> String? {
        guard let atIndex = text.lastIndex(of: "@") else { return nil }
        let afterAt = text[text.index(after: atIndex)...]
        // 若 `@` 之后已经出现空格或换行，说明该次 `@` 提及已结束
        if afterAt.contains(" ") || afterAt.contains("\n") {
            return nil
        }
        return String(afterAt)
    }

    /// 解析消息扩展字段 `ext["em_at_list"]`，返回是否为 `@所有人` 及被提及用户 ID 列表
    public static func parseAtList(from ext: [String: String]) -> (isAll: Bool, userIds: [String]) {
        guard let raw = ext[atListExtKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return (false, [])
        }
        // 兼容 `"ALL"` / `"all"`
        if raw.uppercased() == "ALL" {
            return (true, [])
        }
        // 优先解析 JSON 数组字符串，例如 `["u1","u2"]`
        if raw.hasPrefix("["),
           let data = raw.data(using: .utf8),
           let array = try? JSONSerialization.jsonObject(with: data) as? [String] {
            let cleaned = array.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if cleaned.contains(where: { $0.uppercased() == "ALL" }) {
                return (true, [])
            }
            return (false, cleaned)
        }
        // 兜底兼容逗号分隔格式
        let parts = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if parts.contains(where: { $0.uppercased() == "ALL" }) {
            return (true, [])
        }
        return (false, parts)
    }

    /// 判断收到的群聊消息是否 `@` 了指定用户或 `@所有人`
    public static func shouldMentionUser(in message: Message, userId: String?) -> Bool {
        let parsed = parseAtList(from: message.ext)
        if parsed.isAll { return true }
        guard let uid = userId, !uid.isEmpty else { return false }
        return parsed.userIds.contains(uid)
    }

    // MARK: - 浮层弹出与关闭

    /// 在聊天页输入栏正上方弹出或更新群成员选择浮层
    private func presentOrUpdatePicker(in chatVC: ChatViewController, conversationId: String, keyword: String) {
        let targets = buildCandidateTargets(for: conversationId)
        guard !targets.isEmpty else {
            dismissActivePicker()
            return
        }

        if let existing = activePickerView, existing.superview != nil {
            existing.configure(targets: targets, keyword: keyword)
            return
        }

        let picker = EMMentionPickerView(maxHeight: config.maxPickerHeight, theme: Kit.shared.theme)
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.configure(targets: targets, keyword: keyword)
        picker.onSelect = { [weak self] target in
            guard let self else { return }
            self.addPendingMention(target, conversationId: conversationId)
            self.dismissActivePicker()
            NotificationCenter.default.post(
                name: EMKitChatNotifications.mentionInsertText,
                object: nil,
                userInfo: [
                    "conversationId": conversationId,
                    "text": "@\(target.displayName) ",
                    "replaceAtKeyword": true,
                ]
            )
        }
        picker.onDismiss = { [weak self] in
            self?.dismissActivePicker()
        }

        chatVC.view.addSubview(picker)
        NSLayoutConstraint.activate([
            picker.leadingAnchor.constraint(equalTo: chatVC.view.leadingAnchor, constant: 12),
            picker.trailingAnchor.constraint(equalTo: chatVC.view.trailingAnchor, constant: -12),
            picker.bottomAnchor.constraint(equalTo: chatVC.composerAnchorTop, constant: -6),
        ])
        activePickerView = picker
    }

    /// 关闭当前展示的 `@` 提及成员选择浮层
    public func dismissActivePicker() {
        activePickerView?.removeFromSuperview()
        activePickerView = nil
    }
}
