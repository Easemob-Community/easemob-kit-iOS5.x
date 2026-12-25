import EMKit
import UIKit

// MARK: - 在线状态视觉语义（绿 / 橙 / 黄 / 灰）

/// 在线状态视觉枚举：统一映射为「在线绿 / 忙碌橙 / 离开黄 / 离线灰」
public enum EMPresenceVisualState: String, Sendable, Equatable {
    /// 在线（绿）
    case online
    /// 忙碌 / 请勿打扰（橙）
    case busy
    /// 离开（黄）
    case away
    /// 离线（灰）
    case offline

    /// 对应语义圆点颜色
    public var dotColor: UIColor {
        switch self {
        case .online:
            return UIColor(red: 34 / 255.0, green: 197 / 255.0, blue: 94 / 255.0, alpha: 1)
        case .busy:
            return UIColor(red: 249 / 255.0, green: 115 / 255.0, blue: 22 / 255.0, alpha: 1)
        case .away:
            return UIColor(red: 234 / 255.0, green: 179 / 255.0, blue: 8 / 255.0, alpha: 1)
        case .offline:
            return UIColor(red: 156 / 255.0, green: 163 / 255.0, blue: 175 / 255.0, alpha: 1)
        }
    }

    /// 默认中文状态副标题文案
    public var defaultLabel: String {
        switch self {
        case .online: return "在线"
        case .busy: return "忙碌"
        case .away: return "离开"
        case .offline: return "离线"
        }
    }

    /// 根据 `PresenceStatus` 解析视觉状态与最终副标题文案
    public static func resolve(from status: PresenceStatus?) -> (state: EMPresenceVisualState, subtitle: String) {
        guard let status, status.isOnline else {
            return (.offline, EMPresenceVisualState.offline.defaultLabel)
        }
        let desc = status.statusDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lower = desc.lowercased()
        let state: EMPresenceVisualState
        if lower.contains("busy") || lower.contains("dnd") || desc.contains("忙碌") || desc.contains("勿扰") || desc.contains("打扰") {
            state = .busy
        } else if lower.contains("away") || desc.contains("离开") {
            state = .away
        } else {
            state = .online
        }
        let subtitle = desc.isEmpty ? state.defaultLabel : desc
        return (state, subtitle)
    }
}

// MARK: - 在线状态插件配置（EMKitPresence）

/// `EMKitPresencePlugin` 配置项
public struct EMKitPresenceConfig: Sendable, Equatable {
    /// 默认订阅有效期（秒，默认 7 天）
    public var defaultExpirySeconds: Int
    /// 登录成功后是否自动发布当前用户在线状态（默认开启）
    public var autoPublishOnLogin: Bool
    /// 登录成功后自动发布的默认状态描述文案
    public var initialStatusDescription: String

    public init(
        defaultExpirySeconds: Int = 7 * 24 * 3600,
        autoPublishOnLogin: Bool = true,
        initialStatusDescription: String = "在线"
    ) {
        self.defaultExpirySeconds = max(60, defaultExpirySeconds)
        self.autoPublishOnLogin = autoPublishOnLogin
        self.initialStatusDescription = initialStatusDescription
    }

    /// 默认配置
    public static let `default` = EMKitPresenceConfig()
}

// MARK: - 独立 SPM 外部插件：EMKitPresence（id: "plugin.presence"）

/// 用户在线状态插件（独立 SPM Product：`EMKitPresence`）：
/// - 未安装该插件时核心 Kit 零 Presence 请求、零代理注册；
/// - 安装后按需注册 `EMPresenceManagerDelegate`，登录自动发布在线状态；
/// - 挂载 `SlotIds.chatHeaderTitle`（单聊）展示「头像 + 在线圆点（绿/橙/黄/灰）+ 昵称与状态副标题」，并自动订阅对端在线状态实时刷新。
@MainActor
public final class EMKitPresencePlugin: EmPlugin {
    /// 插件唯一标识
    public static let pluginId = "plugin.presence"

    public let id = EMKitPresencePlugin.pluginId
    public let version = EMKitVersion.current

    /// 插件配置
    public var config: EMKitPresenceConfig

    /// 已自动订阅过的对端 userId 集合（避免重复订阅）
    private var autoSubscribedUserIds: Set<String> = []

    public init(config: EMKitPresenceConfig = .default) {
        self.config = config
    }

    public func install(api: EmPluginAPI) throws {
        // 仅在安装本插件时按需挂载 Presence 代理，确保未安装时核心 Kit 零 Presence 侵入
        SdkBridge.shared.ensurePresenceDelegateRegistered()

        // 挂载聊天页顶部标题区插槽 `SlotIds.chatHeaderTitle`（单聊展示头像 + 在线圆点 + 状态副标题）
        api.registerSlotRenderer(for: SlotIds.chatHeaderTitle, priority: 10) { [weak self] ctx in
            guard let self, ctx.conversationType == .single else { return nil }
            let peerId = ctx.conversationId
            // 若尚未订阅该对端用户，按需自动发起一次订阅
            if !self.autoSubscribedUserIds.contains(peerId) {
                self.autoSubscribedUserIds.insert(peerId)
                let expiry = self.config.defaultExpirySeconds
                Task { @MainActor in
                    let opCtx = ctx.kit.makeInternalCtx(flowName: EMKitPresencePlugin.pluginId, userId: peerId)
                    _ = try? await ctx.kit.run(
                        Ops.presenceSubscribe,
                        PresenceSubscribeInput(userIds: [peerId], expirySeconds: expiry),
                        ctx: opCtx
                    )
                }
            }
            return EMPresenceChatHeaderTitleView(userId: peerId, theme: ctx.kit.theme)
        }
    }

    public func onLogin(userId: String) {
        guard config.autoPublishOnLogin else { return }
        let desc = config.initialStatusDescription
        Task { @MainActor in
            let opCtx = Kit.shared.makeInternalCtx(flowName: EMKitPresencePlugin.pluginId, userId: userId)
            try? await Kit.shared.run(
                Ops.presencePublish,
                PresencePublishInput(description: desc),
                ctx: opCtx
            )
        }
    }

    public func onLogout() {
        autoSubscribedUserIds.removeAll()
    }

    /// 便捷方法：发布当前用户自定义在线状态（如「在线」「忙碌」「离开」「请勿打扰」）
    public func publishStatus(_ description: String, kit: Kit = .shared) async throws {
        let ctx = kit.makeInternalCtx(flowName: EMKitPresencePlugin.pluginId)
        try await kit.run(
            Ops.presencePublish,
            PresencePublishInput(description: description),
            ctx: ctx
        )
    }

    /// 便捷方法：主动订阅一批用户的在线状态
    @discardableResult
    public func subscribe(userIds: [String], expirySeconds: Int? = nil, kit: Kit = .shared) async throws -> [PresenceStatus] {
        let ctx = kit.makeInternalCtx(flowName: EMKitPresencePlugin.pluginId)
        let out = try await kit.run(
            Ops.presenceSubscribe,
            PresenceSubscribeInput(userIds: userIds, expirySeconds: expirySeconds ?? config.defaultExpirySeconds),
            ctx: ctx
        )
        autoSubscribedUserIds.formUnion(userIds)
        return out.statuses
    }

    /// 便捷方法：取消订阅一批用户的在线状态
    public func unsubscribe(userIds: [String], kit: Kit = .shared) async throws {
        let ctx = kit.makeInternalCtx(flowName: EMKitPresencePlugin.pluginId)
        try await kit.run(
            Ops.presenceUnsubscribe,
            PresenceUnsubscribeInput(userIds: userIds),
            ctx: ctx
        )
        autoSubscribedUserIds.subtract(userIds)
    }
}

// MARK: - 聊天页顶部标题区在线状态视图（SlotIds.chatHeaderTitle）

/// 单聊导航栏标题视图：展示对端头像 + 右下角在线状态圆点（绿/橙/黄/灰）+ 昵称与状态副标题
@MainActor
public final class EMPresenceChatHeaderTitleView: UIView {

    /// 对端用户 ID
    public let userId: String
    /// 主题配置
    private let theme: EMKitTheme

    /// 头像视图
    public let avatarView = EMAvatarView()
    /// 在线状态圆点视图（绿/橙/黄/灰）
    public let statusDotView = UIView()
    /// 顶部昵称标签（单行省略）
    public let titleLabel = UILabel()
    /// 底部在线状态副标题标签（单行省略）
    public let subtitleLabel = UILabel()

    /// 当前解析后的视觉状态（便于单测断言）
    public private(set) var currentVisualState: EMPresenceVisualState = .offline

    private var presenceListenerToken: UUID?
    private var userListenerToken: UUID?

    public init(userId: String, theme: EMKitTheme = .default) {
        self.userId = userId
        self.theme = theme
        super.init(frame: CGRect(x: 0, y: 0, width: 200, height: 40))
        accessibilityIdentifier = "emkit_presence_header_title"
        setupViews()
        bindSubscriptions()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    deinit {
        if let pToken = presenceListenerToken {
            Task { @MainActor in
                SdkBridge.shared.removePresenceListener(pToken)
            }
        }
        if let uToken = userListenerToken {
            Task { @MainActor in
                SdkBridge.shared.removeUserListener(uToken)
            }
        }
    }

    private func setupViews() {
        avatarView.translatesAutoresizingMaskIntoConstraints = false

        // 右下角在线状态圆点（带白色描边清晰区隔头像边缘）
        statusDotView.layer.cornerRadius = 5
        statusDotView.layer.borderWidth = 1.5
        statusDotView.layer.borderColor = theme.surfaceColor.cgColor
        statusDotView.translatesAutoresizingMaskIntoConstraints = false
        statusDotView.accessibilityIdentifier = "emkit_presence_status_dot"

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = theme.incomingTextColor
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.textColor = theme.mutedColor
        subtitleLabel.numberOfLines = 1
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.accessibilityIdentifier = "emkit_presence_status_subtitle"

        addSubview(avatarView)
        addSubview(statusDotView)
        addSubview(titleLabel)
        addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: leadingAnchor),
            avatarView.centerYAnchor.constraint(equalTo: centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 32),
            avatarView.heightAnchor.constraint(equalToConstant: 32),

            statusDotView.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 1),
            statusDotView.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor, constant: 1),
            statusDotView.widthAnchor.constraint(equalToConstant: 10),
            statusDotView.heightAnchor.constraint(equalToConstant: 10),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            titleLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            subtitleLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -2),
        ])
    }

    private func bindSubscriptions() {
        presenceListenerToken = SdkBridge.shared.subscribePresenceUpdates { [weak self] _ in
            self?.refresh()
        }
        userListenerToken = SdkBridge.shared.subscribeUsers { [weak self] _ in
            self?.refresh()
        }
    }

    /// 读取最新用户资料与在线状态缓存并刷新头像、圆点颜色与副标题文案
    public func refresh() {
        let displayName = SdkBridge.shared.displayName(for: userId)
        let cachedUser = SdkBridge.shared.user(for: userId)
        avatarView.configure(
            name: displayName,
            seed: userId,
            avatarUrl: cachedUser?.avatarUrl,
            cornerRadius: theme.avatarCornerRadius,
            fontSize: 13
        )
        titleLabel.text = displayName

        let status = SdkBridge.shared.presenceStatus(for: userId)
        let resolved = EMPresenceVisualState.resolve(from: status)
        currentVisualState = resolved.state
        statusDotView.backgroundColor = resolved.state.dotColor
        subtitleLabel.text = resolved.subtitle
    }
}
