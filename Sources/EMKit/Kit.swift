import UIKit

// MARK: - 类型擦除 Op 存储

private protocol AnyOpEntry: AnyObject {
    var ownerId: String { get set }
}

private final class OpEntry<I: Sendable, O: Sendable>: AnyOpEntry {
    /// 注册所有者（内置为 "builtin.*" 或 "kit"，插件为 plugin.id，宿主为 "host"）
    var ownerId: String
    /// 操作核心实现
    var impl: (I, FlowContext) async throws -> O
    /// 洋葱式拦截器链
    var interceptors: [(I, (I) async throws -> O) async throws -> O] = []
    /// 结果观察者
    var listeners: [(I, O) -> Void] = []

    init(ownerId: String, impl: @escaping (I, FlowContext) async throws -> O) {
        self.ownerId = ownerId
        self.impl = impl
    }
}

// MARK: - 消息渲染器类型

/// 全局消息气泡渲染闭包：返回 nil 表示回退到 kit 默认气泡渲染
public typealias MessageBubbleRenderer = @MainActor (Message) -> UIView?

/// 上下文感知的全局消息气泡渲染闭包：可访问收发方向、上传下载进度、语音播放状态与默认视图；返回 nil 表示回退到 kit 默认气泡渲染
public typealias ContextMessageBubbleRenderer = @MainActor (EMMessageRenderContext) -> UIView?

/// 插槽渲染闭包：返回 nil 表示该渲染器在当前上下文不输出视图
public typealias SlotRenderer = @MainActor (SlotRenderContext) -> UIView?

/// 菜单/动作列表自定义扩展闭包
public typealias ActionListCustomizer = @MainActor ([KitAction]) -> [KitAction]

/// 上下文感知的消息长按菜单定制闭包（支持根据消息类型、方向、状态动态增删动作）
public typealias MessageActionCustomizer = @MainActor (MessageActionContext, [KitAction]) -> [KitAction]

/// 发消息前中间件：返回修改后的消息，返回 nil 表示取消发送
public typealias BeforeSendMiddleware = @Sendable (Message) async throws -> Message?

/// 收消息后中间件：返回修改后的消息，返回 nil 表示过滤该消息
public typealias AfterReceiveMiddleware = @Sendable (Message) async throws -> Message?

/// 宿主资料异步提供器：批量按 userIds 返回用户资料
public typealias UserInfoProvider = @Sendable ([String]) async -> [User]

/// 单个插槽渲染器条目（记录所有者与排序权重，支持同一插槽多个渲染器有序叠加）
private struct SlotRendererEntry {
    /// 注册所有者标识（内置插件 / 外部插件 / host）
    let ownerId: String
    /// 渲染优先级（数值越小越靠前）
    let priority: Int
    /// 自增注册序号（同优先级按注册顺序稳定排序）
    let order: Int
    /// 实际渲染闭包
    let renderer: SlotRenderer
}

/// 消息长按菜单定制器条目
private struct MessageActionCustomizerEntry {
    /// 注册所有者标识
    let ownerId: String
    /// 定制闭包
    let customizer: MessageActionCustomizer
}

/// 带所有者信息的消息中间件条目
private struct BeforeSendMiddlewareEntry {
    let ownerId: String
    let middleware: BeforeSendMiddleware
}

/// 带所有者信息的收消息中间件条目
private struct AfterReceiveMiddlewareEntry {
    let ownerId: String
    let middleware: AfterReceiveMiddleware
}

// MARK: - Kit 全局单例

/// EMKit 主入口与运行时容器：持有操作注册表、拦截器、意图绑定、流程定义、插件表与事件总线
@MainActor
public final class Kit {

    /// 全局唯一单例；测试中通过 `Kit.shared.reset()` 清空状态
    public static let shared = Kit()

    /// 当前主题配置
    public var theme: EMKitTheme = .default

    /// 资料提供器（由宿主可选注入）
    public var userInfoProvider: UserInfoProvider?

    /// 消息长按菜单内置呈现风格（默认 .actionSheet，支持切换为 .popover 5 列网格气泡浮层）
    public var messageMenuStyle: EMMessageMenuStyle = .actionSheet

    /// 可选自定义第 4 档消息长按菜单呈现器（非空时优先接管菜单弹出）
    public var messageMenuPresenter: EMMessageMenuPresenter?

    // 操作注册表
    private var entries: [String: AnyOpEntry] = [:]

    // 流程注册表
    public private(set) var flows: FlowRegistry

    // 意图注册表
    public private(set) var intents: IntentRegistry

    // 流程会话表：sessionId → EmFlowSession
    private var sessions: [String: EmFlowSession] = [:]

    // 流程生命周期监听（兼容既有 API）
    private var flowEventListeners: [(FlowEvent) -> Void] = []

    // 通用事件总线：eventName → 监听列表
    private var eventListeners: [String: [(Any) -> Void]] = [:]

    // 全局消息渲染器：messageType / customEvent → (ownerId, renderer)
    private var messageRenderers: [String: (ownerId: String, renderer: MessageBubbleRenderer)] = [:]

    // 上下文感知全局消息渲染器：messageType / customEvent → (ownerId, renderer)
    private var contextMessageRenderers: [String: (ownerId: String, renderer: ContextMessageBubbleRenderer)] = [:]

    // 多渲染器插槽表：slotId → 有序渲染器条目列表（同一插槽多个渲染器有序叠加，不互相覆盖）
    private var slotRenderers: [String: [SlotRendererEntry]] = [:]

    // 插槽注册自增序号（用于同 priority 下的稳定排序）
    private var slotOrderCounter: Int = 0

    // 动作列表自定义扩展：actionListId → 定制器列表
    private var actionCustomizers: [String: [ActionListCustomizer]] = [:]

    // 上下文感知的消息长按菜单定制器列表
    private var messageActionCustomizers: [MessageActionCustomizerEntry] = []

    // 消息中间件管道
    private var beforeSendMiddlewares: [BeforeSendMiddlewareEntry] = []
    private var afterReceiveMiddlewares: [AfterReceiveMiddlewareEntry] = []

    // 已安装插件列表
    private(set) public var installedPlugins: [any EmPlugin] = []

    public init() {
        flows = FlowRegistry()
        intents = IntentRegistry()
    }

    /// 清空全部注册表、插件、会话与监听（供单元测试 setUp 使用）
    public func reset() {
        entries = [:]
        flows = FlowRegistry()
        intents = IntentRegistry()
        sessions = [:]
        flowEventListeners = []
        eventListeners = [:]
        messageRenderers = [:]
        contextMessageRenderers = [:]
        slotRenderers = [:]
        slotOrderCounter = 0
        actionCustomizers = [:]
        messageActionCustomizers = []
        beforeSendMiddlewares = []
        afterReceiveMiddlewares = []
        installedPlugins = []
        userInfoProvider = nil
        messageMenuStyle = .actionSheet
        messageMenuPresenter = nil
        theme = .default
    }

    // MARK: - 会话表

    @discardableResult
    public func createSession(flowName: String, data: ContactAddData) -> EmFlowSession {
        let session = EmFlowSession(sessionId: UUID().uuidString, flowName: flowName, data: data)
        sessions[session.sessionId] = session
        return session
    }

    public func removeSession(_ sessionId: String) {
        sessions.removeValue(forKey: sessionId)
    }

    /// 当前所有活跃流程会话
    public var activeSessions: [String: EmFlowSession] { sessions }

    // MARK: - 流程事件与通用事件总线

    /// 监听流程生命周期事件（completed / cancelled / failed）
    public func onFlowEvent(_ listener: @escaping (FlowEvent) -> Void) {
        flowEventListeners.append(listener)
    }

    func emitFlowEvent(_ event: FlowEvent) {
        for l in flowEventListeners { l(event) }
        switch event {
        case .completed(let flowName, let sessionId):
            emitEvent(EventNames.flowCompleted, payload: FlowCompletedPayload(flow: flowName, sessionId: sessionId))
        case .cancelled(let flowName, let sessionId):
            emitEvent(EventNames.flowCancelled, payload: FlowCancelledPayload(flow: flowName, sessionId: sessionId))
        case .failed(let flowName, let sessionId, let error):
            emitEvent(
                EventNames.flowFailed,
                payload: FlowFailedPayload(
                    flow: flowName,
                    sessionId: sessionId,
                    errorCode: "\(type(of: error))",
                    errorMessage: error.localizedDescription
                )
            )
        }
    }

    /// 监听任意命名事件（事件名见 `EventNames`）
    public func onEvent<P>(_ eventName: String, listener: @escaping (P) -> Void) {
        var list = eventListeners[eventName] ?? []
        list.append { raw in
            if let typed = raw as? P {
                listener(typed)
            }
        }
        eventListeners[eventName] = list
    }

    /// 发出命名事件（例如 `EventNames.featureUnavailable`、`EventNames.feedback` 等）
    public func emitEvent<P>(_ eventName: String, payload: P) {
        guard let listeners = eventListeners[eventName] else { return }
        for listener in listeners {
            listener(payload)
        }
    }

    /// 发出“后续期功能暂未开放”事件
    public func emitFeatureUnavailable(_ featureId: String) {
        emitEvent(EventNames.featureUnavailable, payload: FeatureUnavailablePayload(feature: featureId))
    }

    // MARK: - 操作注册、覆盖、拦截与执行

    /// 注册操作实现（宿主或内部直接调用）
    public func register<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        ownerId: String = "host",
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) {
        entries[op.name] = OpEntry(ownerId: ownerId, impl: impl)
    }

    /// 插件注册操作（带所有权冲突检测）
    func registerFromPlugin<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        pluginId: String,
        replaces: Set<String>,
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) throws {
        if let existing = entries[op.name] {
            let canReplace = existing.ownerId.hasPrefix("builtin.")
                || existing.ownerId == "kit"
                || replaces.contains(existing.ownerId)
            if !canReplace && existing.ownerId != pluginId {
                throw KitError.pluginConflict(resource: "op:\(op.name)", existingOwner: existing.ownerId, newOwner: pluginId)
            }
        }
        entries[op.name] = OpEntry(ownerId: pluginId, impl: impl)
    }

    /// 覆盖操作实现（语义等同于不调用 next 的 intercept）
    public func override<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        ownerId: String = "host",
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) {
        if let entry = entries[op.name] as? OpEntry<I, O> {
            entry.impl = impl
            entry.ownerId = ownerId
        } else {
            entries[op.name] = OpEntry(ownerId: ownerId, impl: impl)
        }
    }

    /// 洋葱式拦截操作
    public func intercept<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        fn: @escaping @Sendable (I, (I) async throws -> O) async throws -> O
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.interceptors.append(fn)
    }

    /// 观察操作输出
    public func on<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        listener: @escaping @Sendable (I, O) -> Void
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.listeners.append(listener)
    }

    /// 判断操作是否已注册
    public func hasRegisteredOp(_ name: String) -> Bool {
        entries[name] != nil
    }

    /// 执行命名操作，依次经过拦截器链并派发 op.started / op.finished 事件
    public func run<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        _ input: I,
        ctx: FlowContext
    ) async throws -> O {
        guard let entry = entries[op.name] as? OpEntry<I, O> else {
            throw KitError.notRegistered(op.name)
        }

        emitEvent(EventNames.opStarted, payload: OpStartedPayload(op: op.name))

        let core: (I) async throws -> O = { [weak entry] i in
            guard let entry else { throw KitError.notRegistered(op.name) }
            return try await entry.impl(i, ctx)
        }

        let chain = entry.interceptors.reversed().reduce(core) { next, interceptor in
            { input in try await interceptor(input, next) }
        }

        do {
            let output = try await chain(input)
            for listener in entry.listeners {
                listener(input, output)
            }
            emitEvent(EventNames.opFinished, payload: OpFinishedPayload(op: op.name, errorCode: nil))
            return output
        } catch {
            emitEvent(EventNames.opFinished, payload: OpFinishedPayload(op: op.name, errorCode: "\(error)"))
            throw error
        }
    }

    // MARK: - 消息渲染器与动作列表扩展点

    /// 全局注册消息渲染器（按 MessageTypeIds 或自定义事件名）
    public func registerMessageRenderer(
        for key: String,
        ownerId: String = "host",
        replaces: Set<String> = [],
        renderer: @escaping MessageBubbleRenderer
    ) throws {
        if let existing = messageRenderers[key] {
            let canReplace = ownerId == "host"
                || existing.ownerId.hasPrefix("builtin.")
                || existing.ownerId == "kit"
                || replaces.contains(existing.ownerId)
            if !canReplace && existing.ownerId != ownerId {
                throw KitError.pluginConflict(resource: "messageRenderer:\(key)", existingOwner: existing.ownerId, newOwner: ownerId)
            }
        }
        messageRenderers[key] = (ownerId, renderer)
    }

    /// 全局注册上下文感知消息渲染器（支持访问 `EMMessageRenderContext` 与 `defaultView`）
    public func registerMessageRendererWithContext(
        for key: String,
        ownerId: String = "host",
        replaces: Set<String> = [],
        renderer: @escaping ContextMessageBubbleRenderer
    ) throws {
        if let existing = contextMessageRenderers[key] {
            let canReplace = ownerId == "host"
                || existing.ownerId.hasPrefix("builtin.")
                || existing.ownerId == "kit"
                || replaces.contains(existing.ownerId)
            if !canReplace && existing.ownerId != ownerId {
                throw KitError.pluginConflict(resource: "contextMessageRenderer:\(key)", existingOwner: existing.ownerId, newOwner: ownerId)
            }
        }
        contextMessageRenderers[key] = (ownerId, renderer)
    }

    /// 查询指定消息是否存在上下文感知渲染器（用于决定是否需要预先构造 defaultView）
    public func hasContextMessageRenderer(for message: Message) -> Bool {
        if let customEvent = message.ext["__customEvent"], !customEvent.isEmpty,
           contextMessageRenderers[customEvent] != nil {
            return true
        }
        return contextMessageRenderers[message.type.rawValue] != nil
    }

    /// 渲染消息气泡；优先按自定义事件名（`ext["__customEvent"]`）查找，再按 `message.type` 查找；未命中返回 nil
    public func renderCustomMessageBubble(_ message: Message) -> UIView? {
        if let customEvent = message.ext["__customEvent"], !customEvent.isEmpty,
           let entry = messageRenderers[customEvent],
           let view = entry.renderer(message) {
            return view
        }
        if let entry = messageRenderers[message.type.rawValue] {
            return entry.renderer(message)
        }
        return nil
    }

    /// 渲染上下文感知消息气泡：优先查找 `contextMessageRenderers`，若未命中或返回 nil 则回退兼容旧版 `renderCustomMessageBubble(_:)`
    public func renderCustomMessageBubble(with context: EMMessageRenderContext) -> UIView? {
        let message = context.message
        if let customEvent = message.ext["__customEvent"], !customEvent.isEmpty,
           let entry = contextMessageRenderers[customEvent],
           let view = entry.renderer(context) {
            return view
        }
        if let entry = contextMessageRenderers[message.type.rawValue],
           let view = entry.renderer(context) {
            return view
        }
        return renderCustomMessageBubble(message)
    }

    // MARK: - 多渲染器有序叠加插槽系统（SlotIds）

    /// 注册插槽渲染器（同一 `slotId` 支持多个渲染器按 `priority` 升序、注册顺序依次叠加，不会互相覆盖）
    public func registerSlotRenderer(
        for slotId: String,
        ownerId: String = "host",
        priority: Int = 100,
        renderer: @escaping SlotRenderer
    ) {
        slotOrderCounter += 1
        let entry = SlotRendererEntry(
            ownerId: ownerId,
            priority: priority,
            order: slotOrderCounter,
            renderer: renderer
        )
        var list = slotRenderers[slotId] ?? []
        list.append(entry)
        // 按 priority 升序，同 priority 保持先注册先渲染
        list.sort { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.order < b.order
        }
        slotRenderers[slotId] = list
    }

    /// 依次执行指定插槽的全部渲染器，返回所有非空视图数组（按顺序叠加展示）
    public func renderSlotViews(for slotId: String, context: SlotRenderContext) -> [UIView] {
        guard let entries = slotRenderers[slotId], !entries.isEmpty else { return [] }
        return entries.compactMap { $0.renderer(context) }
    }

    /// 查询指定插槽当前注册的渲染器数量（便于调试与单元测试校验）
    public func slotRendererCount(for slotId: String) -> Int {
        slotRenderers[slotId]?.count ?? 0
    }

    /// 注册菜单/动作列表自定义扩展点（传入默认项，返回最终列表）
    public func customizeActions(for listId: String, customizer: @escaping ActionListCustomizer) {
        var list = actionCustomizers[listId] ?? []
        list.append(customizer)
        actionCustomizers[listId] = list
    }

    /// 注册上下文感知的消息长按菜单定制器（可访问当前消息与视图控制器）
    public func customizeMessageActions(
        ownerId: String = "host",
        customizer: @escaping MessageActionCustomizer
    ) {
        messageActionCustomizers.append(MessageActionCustomizerEntry(ownerId: ownerId, customizer: customizer))
    }

    /// 依次应用所有定制器生成最终可见动作列表
    public func resolveActions(for listId: String, defaults: [KitAction]) -> [KitAction] {
        let customizers = actionCustomizers[listId] ?? []
        let resolved = customizers.reduce(defaults) { current, fn in fn(current) }
        return resolved.filter { $0.visible }
    }

    /// 依次应用所有消息长按菜单定制器（先上下文定制器，再通用定制器）生成最终可见动作列表
    public func resolveMessageActions(context: MessageActionContext, defaults: [KitAction]) -> [KitAction] {
        let step1 = messageActionCustomizers.reduce(defaults) { current, entry in
            entry.customizer(context, current)
        }
        return resolveActions(for: ActionListIds.messageLongPress, defaults: step1)
    }

    // MARK: - 消息中间件管道

    /// 添加发送前中间件
    public func addBeforeSendMiddleware(ownerId: String = "host", _ middleware: @escaping BeforeSendMiddleware) {
        beforeSendMiddlewares.append(BeforeSendMiddlewareEntry(ownerId: ownerId, middleware: middleware))
    }

    /// 添加接收后中间件
    public func addAfterReceiveMiddleware(ownerId: String = "host", _ middleware: @escaping AfterReceiveMiddleware) {
        afterReceiveMiddlewares.append(AfterReceiveMiddlewareEntry(ownerId: ownerId, middleware: middleware))
    }

    /// 运行发送前中间件链；返回 nil 表示取消发送
    func applyBeforeSendMiddlewares(_ message: Message) async throws -> Message? {
        var current = message
        for entry in beforeSendMiddlewares {
            guard let next = try await entry.middleware(current) else { return nil }
            current = next
        }
        return current
    }

    /// 运行接收后中间件链；返回 nil 表示丢弃该消息
    func applyAfterReceiveMiddlewares(_ message: Message) async throws -> Message? {
        var current = message
        for entry in afterReceiveMiddlewares {
            guard let next = try await entry.middleware(current) else { return nil }
            current = next
        }
        return current
    }

    /// 清理指定插件注册的插槽、消息动作与中间件（用于 `replaces` 替换旧插件时避免 UI 残留）
    func purgeRegistrations(ownedBy ownerId: String) {
        for (slotId, list) in slotRenderers {
            let filtered = list.filter { $0.ownerId != ownerId }
            if filtered.isEmpty {
                slotRenderers.removeValue(forKey: slotId)
            } else {
                slotRenderers[slotId] = filtered
            }
        }
        messageActionCustomizers.removeAll { $0.ownerId == ownerId }
        beforeSendMiddlewares.removeAll { $0.ownerId == ownerId }
        afterReceiveMiddlewares.removeAll { $0.ownerId == ownerId }
        for (key, entry) in messageRenderers where entry.ownerId == ownerId {
            messageRenderers.removeValue(forKey: key)
        }
        for (key, entry) in contextMessageRenderers where entry.ownerId == ownerId {
            contextMessageRenderers.removeValue(forKey: key)
        }
    }

    /// 查找当前应用顶层可见的 UIViewController（用于 Intent 处理器弹出或推入页面）
    public func topViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var vc = keyWindow?.rootViewController
        while let presented = vc?.presentedViewController {
            vc = presented
        }
        if let tab = vc as? UITabBarController {
            vc = tab.selectedViewController
        }
        if let nav = vc as? UINavigationController {
            return nav.visibleViewController ?? nav
        }
        return vc
    }

    // MARK: - 插件安装与生命周期

    /// 按顺序安装插件列表，并在 setup 阶段做依赖和冲突校验
    public func installPlugins(_ plugins: [any EmPlugin]) throws {
        var installedIds = Set(installedPlugins.map { $0.id })
        for plugin in plugins {
            // 校验前置依赖插件
            for dep in plugin.requires {
                if !installedIds.contains(dep) {
                    throw KitError.pluginDependencyMissing(pluginId: plugin.id, required: dep)
                }
            }
            // 若显式声明了 replaces，先清理被替换插件的插槽、动作与中间件
            for replacedId in plugin.replaces {
                purgeRegistrations(ownedBy: replacedId)
                installedPlugins.removeAll { $0.id == replacedId }
            }
            let api = EmPluginAPI(kit: self, pluginId: plugin.id, replaces: Set(plugin.replaces))
            try plugin.install(api: api)
            installedPlugins.append(plugin)
            installedIds.insert(plugin.id)
        }
    }

    /// 通知所有插件登录完成
    func notifyPluginsLogin(userId: String) {
        for plugin in installedPlugins {
            plugin.onLogin(userId: userId)
        }
    }

    /// 通知所有插件登出完成
    func notifyPluginsLogout() {
        for plugin in installedPlugins {
            plugin.onLogout()
        }
    }
}
