import UIKit

// MARK: - 插件协议与公开扩展点封装

/// EMKit 插件协议：封装一组公开扩展点注册，不直接修改 kit 内部页面实现
@MainActor
public protocol EmPlugin: AnyObject {
    /// 插件唯一标识（内置插件见 `BuiltinPluginIds`）
    var id: String { get }
    /// 插件版本号
    var version: String { get }
    /// 依赖的其他插件 id 列表
    var requires: [String] { get }
    /// 显式声明替换的冲突插件 id 列表
    var replaces: [String] { get }

    /// 在 `setup` 阶段调用，通过公开 `api` 注册操作、消息渲染器或动作扩展
    func install(api: EmPluginAPI) throws

    /// 登录成功回调（可选）
    func onLogin(userId: String)

    /// 登出回调（可选，可用于清理缓存）
    func onLogout()
}

public extension EmPlugin {
    var requires: [String] { [] }
    var replaces: [String] { [] }
    func onLogin(userId: String) {}
    func onLogout() {}
}

/// 传给插件 `install(api:)` 的公开扩展点封装，内部自动记录注册归属用于冲突检测
@MainActor
public final class EmPluginAPI {
    private let kit: Kit
    private let pluginId: String
    private let replaces: Set<String>

    init(kit: Kit, pluginId: String, replaces: Set<String>) {
        self.kit = kit
        self.pluginId = pluginId
        self.replaces = replaces
    }

    /// 注册操作实现（带冲突检测）
    public func register<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) throws {
        try kit.registerFromPlugin(op, pluginId: pluginId, replaces: replaces, impl: impl)
    }

    /// 拦截操作
    public func intercept<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        fn: @escaping @Sendable (I, (I) async throws -> O) async throws -> O
    ) {
        kit.intercept(op, fn: fn)
    }

    /// 覆盖操作实现（带插件归属与冲突检测，等价于 registerFromPlugin）
    public func override<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) throws {
        try kit.registerFromPlugin(op, pluginId: pluginId, replaces: replaces, impl: impl)
    }

    /// 注册消息渲染器（带冲突检测）
    public func registerMessageRenderer(for key: String, renderer: @escaping MessageBubbleRenderer) throws {
        try kit.registerMessageRenderer(for: key, ownerId: pluginId, replaces: replaces, renderer: renderer)
    }

    /// 注册上下文感知消息渲染器（带冲突检测，支持访问 `EMMessageRenderContext` 与 `defaultView`）
    public func registerMessageRendererWithContext(for key: String, renderer: @escaping ContextMessageBubbleRenderer) throws {
        try kit.registerMessageRendererWithContext(for: key, ownerId: pluginId, replaces: replaces, renderer: renderer)
    }

    /// 注册多渲染器插槽（同一 `slotId` 多个插件可有序叠加，互不覆盖）
    public func registerSlotRenderer(
        for slotId: String,
        priority: Int = 100,
        renderer: @escaping SlotRenderer
    ) {
        kit.registerSlotRenderer(for: slotId, ownerId: pluginId, priority: priority, renderer: renderer)
    }

    /// 定制菜单/动作列表
    public func customizeActions(for listId: String, customizer: @escaping ActionListCustomizer) {
        kit.customizeActions(for: listId, customizer: customizer)
    }

    /// 注册上下文感知的消息长按菜单定制器
    public func customizeMessageActions(_ customizer: @escaping MessageActionCustomizer) {
        kit.customizeMessageActions(ownerId: pluginId, customizer: customizer)
    }

    /// 绑定命名意图处理器
    public func bindIntent<P: Sendable>(_ intent: Intent<P>, _ handler: @escaping @Sendable (P) async -> Void) {
        kit.intents.bind(intent, handler)
    }

    /// 监听命名事件
    public func onEvent<P>(_ eventName: String, listener: @escaping (P) -> Void) {
        kit.onEvent(eventName, listener: listener)
    }

    /// 添加发消息前中间件
    public func addBeforeSendMiddleware(_ middleware: @escaping BeforeSendMiddleware) {
        kit.addBeforeSendMiddleware(ownerId: pluginId, middleware)
    }

    /// 添加收消息后中间件
    public func addAfterReceiveMiddleware(_ middleware: @escaping AfterReceiveMiddleware) {
        kit.addAfterReceiveMiddleware(ownerId: pluginId, middleware)
    }

    /// 发出事件
    public func emitEvent<P>(_ eventName: String, payload: P) {
        kit.emitEvent(eventName, payload: payload)
    }
}

// MARK: - 一期内置插件集合

/// 内置确认框与选择器插件（注册 dialog.confirm / members.select / contact.pick 默认实现）
public final class BuiltinCoreUIPlugin: EmPlugin {
    public let id = "builtin.coreUI"
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 默认确认框：若处于无 UI 测试环境直接返回 confirmed = true，宿主可 override 为自定义弹窗
        try api.register(Ops.dialogConfirm) { input, _ in
            return DialogConfirmOutput(confirmed: true)
        }

        // 默认选人操作：返回候选列表中的可选成员（测试/占位），宿主或 UI 流程可 override
        try api.register(Ops.membersSelect) { input, _ in
            let excluded = Set(input.excluded)
            let candidates: [String]
            switch input.source {
            case .contacts:
                candidates = await MainActor.run {
                    SdkBridge.shared.contacts.map(\.userId).filter { !excluded.contains($0) }
                }
            case .groupMembers:
                let gid = input.groupId ?? ""
                candidates = await MainActor.run {
                    (SdkBridge.shared.groupMembers[gid] ?? []).map(\.userId).filter { !excluded.contains($0) }
                }
            }
            let maxCount = input.max > 0 ? input.max : candidates.count
            return MembersSelectOutput(userIds: Array(candidates.prefix(maxCount)))
        }

        // 默认单选联系人操作
        try api.register(Ops.contactPick) { input, _ in
            let firstUser: User?
            switch input.source {
            case .contacts:
                firstUser = await MainActor.run { SdkBridge.shared.contacts.first }
            case .groupMembers:
                let gid = input.groupId ?? ""
                firstUser = await MainActor.run {
                    (SdkBridge.shared.groupMembers[gid]?.first).map { User(userId: $0.userId) }
                }
            }
            guard let user = firstUser else {
                throw KitError.cancelled
            }
            return ContactPickOutput(userId: user.userId)
        }
    }
}

/// 内置位置插件（`builtin.location`）：示例位置选择与查看占位，可被第三方地图插件 replaces 替换
public final class BuiltinLocationPlugin: EmPlugin {
    public let id = BuiltinPluginIds.location
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 示例位置选择：返回默认 GCJ-02 示例坐标（北京天安门）
        try api.register(Ops.locationPick) { _, _ in
            let sample = Location(
                latitude: 39.908722,
                longitude: 116.397499,
                name: "示例位置",
                address: "北京市东城区东长安街"
            )
            return LocationPickOutput(location: sample)
        }

        // 查看位置：发出 feature.custom 通知宿主自行接入地图页
        try api.register(Ops.locationView) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "location.view"))
            }
        }
    }
}

/// 内置名片插件（`builtin.card`）：名片消息默认气泡渲染与扩展点
public final class BuiltinCardPlugin: EmPlugin {
    public let id = BuiltinPluginIds.card
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        try api.registerMessageRenderer(for: MessageTypeIds.userCard) { message in
            guard let card = message.card else { return nil }
            // 名片卡片强制固定宽度 232pt、固定高度 68pt，昵称与副标题均单行尾部省略防撑爆
            let container = UIView()
            container.backgroundColor = Kit.shared.theme.surfaceColor
            container.layer.cornerRadius = 12
            container.layer.borderWidth = 0.8
            container.layer.borderColor = Kit.shared.theme.lineColor.cgColor
            container.clipsToBounds = true
            container.accessibilityIdentifier = "emkit_user_card_bubble"

            let avatar = EMAvatarView()
            let displayName = (card.nickname?.isEmpty == false) ? card.nickname! : card.userId
            avatar.configure(
                name: displayName,
                seed: card.userId,
                avatarUrl: card.avatarUrl,
                cornerRadius: Kit.shared.theme.avatarCornerRadius,
                fontSize: 15
            )
            avatar.translatesAutoresizingMaskIntoConstraints = false

            let titleLabel = UILabel()
            titleLabel.text = displayName
            titleLabel.font = .systemFont(ofSize: 14.5, weight: .semibold)
            titleLabel.textColor = Kit.shared.theme.incomingTextColor
            titleLabel.numberOfLines = 1
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.translatesAutoresizingMaskIntoConstraints = false

            let subLabel = UILabel()
            subLabel.text = "个人名片 · \(card.userId)"
            subLabel.font = .systemFont(ofSize: 11.5)
            subLabel.textColor = Kit.shared.theme.mutedColor
            subLabel.numberOfLines = 1
            subLabel.lineBreakMode = .byTruncatingTail
            subLabel.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(avatar)
            container.addSubview(titleLabel)
            container.addSubview(subLabel)

            NSLayoutConstraint.activate([
                container.widthAnchor.constraint(equalToConstant: 232),
                container.heightAnchor.constraint(equalToConstant: 68),

                avatar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                avatar.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                avatar.widthAnchor.constraint(equalToConstant: 42),
                avatar.heightAnchor.constraint(equalToConstant: 42),

                titleLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
                titleLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
                titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),

                subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
                subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
                subLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            ])
            return container
        }
    }
}

/// 内置文件插件（`builtin.file`）：文件选择占位，宿主可 override 或 replaces
public final class BuiltinFilePlugin: EmPlugin {
    public let id = BuiltinPluginIds.file
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        try api.register(Ops.filePick) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "file.pick"))
            }
            throw KitError.cancelled
        }
    }
}

/// 内置媒体插件（`builtin.media`）：图片、视频、拍摄默认占位，宿主可 override 或 replaces
public final class BuiltinMediaPlugin: EmPlugin {
    public let id = BuiltinPluginIds.media
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        try api.register(Ops.mediaPickImage) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "media.pickImage"))
            }
            throw KitError.cancelled
        }
        try api.register(Ops.mediaPickVideo) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "media.pickVideo"))
            }
            throw KitError.cancelled
        }
        try api.register(Ops.mediaCapture) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "media.capture"))
            }
            throw KitError.cancelled
        }
    }
}

/// 内置语音插件（`builtin.voice`）：按住说话录音占位，宿主可 override 或 replaces
public final class BuiltinVoicePlugin: EmPlugin {
    public let id = BuiltinPluginIds.voice
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        try api.register(Ops.voiceRecord) { _, _ in
            await MainActor.run {
                Kit.shared.emitEvent(EventNames.featureCustom, payload: FeatureCustomPayload(actionId: "voice.record"))
            }
            throw KitError.cancelled
        }
    }
}
