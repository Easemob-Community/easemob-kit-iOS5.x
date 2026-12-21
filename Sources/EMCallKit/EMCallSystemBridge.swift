import Foundation
import CallKit
import PushKit
import AVFoundation

// MARK: - 系统来电与 PushKit 桥接代理协议

/// 系统 CallKit 交互回调协议（用户通过原生来电卡片接听/挂断/静音时转发给 EMCallManager）
@MainActor
public protocol EMCallSystemBridgeDelegate: AnyObject {
    /// 收到 VoIP Push 后同步并发反查 AppServer 权威状态（防幽灵来电），返回 true 表示来电仍有效
    func systemBridge(_ bridge: EMCallSystemBridge, verifyIncomingCall callId: String) async -> Bool
    /// 收到 APNs VoIP Token 更新，需上报给 AppServer
    func systemBridge(_ bridge: EMCallSystemBridge, didUpdateVoipToken tokenHex: String)
    /// 用户在系统 CallKit 界面点击「接听」
    func systemBridge(_ bridge: EMCallSystemBridge, didAnswerCall callId: String) async throws
    /// 用户在系统 CallKit 界面点击「拒绝/挂断」
    func systemBridge(_ bridge: EMCallSystemBridge, didEndCall callId: String) async throws
    /// 用户在系统 CallKit 界面切换静音状态
    func systemBridge(_ bridge: EMCallSystemBridge, didSetMuted muted: Bool, callId: String)
}

// MARK: - iOS 原生 CallKit + PushKit 标准桥接器

/// 封装 iOS 原生 CallKit（`CXProvider` / `CXCallController`）与 `PushKit`（`PKPushRegistry`）：
/// - 严格遵循 iOS 13+ VoIP Push 红线：收到推送回调时**同步**调用 `provider.reportNewIncomingCall`，
///   同时并发调 `GET /api/calls/{callId}` 校验权威状态，若主叫已取消/已超时立刻调用
///   `provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)` 毫秒级关闭；
/// - 自动将 `apnsVoipToken` 上报给 AppServer。
public final class EMCallSystemBridge: NSObject, @unchecked Sendable {
    public weak var delegate: EMCallSystemBridgeDelegate?

    private let provider: CXProvider
    private let callController = CXCallController()
    private var pushRegistry: PKPushRegistry?

    /// 线程安全的 callId <-> UUID 映射表
    private let lock = NSLock()
    private var callIdToUUID: [String: UUID] = [:]
    private var uuidToCallId: [UUID: String] = [:]

    /// 最近一次收到的 APNs VoIP Token（十六进制字符串）
    public private(set) var latestVoipToken: String?

    /// 记录被防幽灵来电逻辑毫秒级关闭的 callId（便于单测断言）
    public private(set) var ghostClosedCallIds: [String] = []

    /// 初始化系统来电桥接器
    /// - Parameter localizedName: 系统来电页面显示的应用名称
    public init(localizedName: String = "环信通话") {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallsPerCallGroup = 1
        config.maximumCallGroups = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = true
        self.provider = CXProvider(configuration: config)
        super.init()
        self.provider.setDelegate(self, queue: nil)
    }

    /// 启动 PushKit VoIP 推送监听（应在 App 启动或登录后调用）
    public func registerVoIPPush() {
        let registry = PKPushRegistry(queue: DispatchQueue.main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        self.pushRegistry = registry
    }

    /// 主动上报呼出通话至系统 CallKit（用于呼出态同步系统音频会话）
    public func reportOutgoingCall(callId: String, handleName: String, hasVideo: Bool) {
        let uuid = ensureUUID(for: callId)
        let handle = CXHandle(type: .generic, value: handleName)
        let startAction = CXStartCallAction(call: uuid, handle: handle)
        startAction.isVideo = hasVideo
        let tx = CXTransaction(action: startAction)
        callController.request(tx) { error in
            if let error {
                print("[EMCallKit][SystemBridge] 上报呼出通话失败：\(error.localizedDescription)")
            }
        }
    }

    /// 通知系统 CallKit 呼出通话已接通
    public func reportOutgoingCallConnected(callId: String) {
        guard let uuid = uuid(for: callId) else { return }
        provider.reportOutgoingCall(with: uuid, connectedAt: Date())
    }

    /// 通知系统 CallKit 结束指定通话（如对端挂断、他端已接听、主叫取消、超时）
    public func reportCallEnded(callId: String, reason: CXCallEndedReason = .remoteEnded) {
        guard let uuid = removeMapping(for: callId) else { return }
        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
    }

    /// 收到 VoIP Push 载荷的统一处理入口（遵循 iOS 13+ 红线，并暴露给单测可验证防幽灵来电逻辑）
    public func handleVoIPPushPayload(
        callId: String,
        callerId: String,
        callerName: String,
        mediaType: EMCallMediaType,
        completion: @escaping () -> Void
    ) {
        let uuid = ensureUUID(for: callId)
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: callerId)
        update.localizedCallerName = callerName.isEmpty ? callerId : callerName
        update.hasVideo = (mediaType == .video)
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false

        // 【iOS 13+ 红线】必须在 pushRegistry 回调中同步调用 reportNewIncomingCall，不可等待网络请求！
        provider.reportNewIncomingCall(with: uuid, update: update) { error in
            if let error {
                print("[EMCallKit][SystemBridge] reportNewIncomingCall 失败：\(error.localizedDescription)")
            }
            completion()
        }

        // 并发向 AppServer 反查权威状态（GET /api/calls/{callId}），若已取消/已超时毫秒级关闭防幽灵来电
        Task { [weak self] in
            guard let self else { return }
            let isStillValid = await MainActor.run { self.delegate } != nil
                ? await self.verifyViaDelegate(callId: callId)
                : true
            if !isStillValid {
                self.lock.withLock {
                    self.ghostClosedCallIds.append(callId)
                }
                self.reportCallEnded(callId: callId, reason: .remoteEnded)
            }
        }
    }

    // MARK: - 内部辅助

    private func verifyViaDelegate(callId: String) async -> Bool {
        guard let delegate = await MainActor.run(body: { self.delegate }) else {
            return true
        }
        return await delegate.systemBridge(self, verifyIncomingCall: callId)
    }

    private func ensureUUID(for callId: String) -> UUID {
        lock.withLock {
            if let existing = callIdToUUID[callId] {
                return existing
            }
            let fresh = UUID()
            callIdToUUID[callId] = fresh
            uuidToCallId[fresh] = callId
            return fresh
        }
    }

    private func uuid(for callId: String) -> UUID? {
        lock.withLock { callIdToUUID[callId] }
    }

    private func callId(for uuid: UUID) -> String? {
        lock.withLock { uuidToCallId[uuid] }
    }

    private func removeMapping(for callId: String) -> UUID? {
        lock.withLock {
            guard let u = callIdToUUID.removeValue(forKey: callId) else { return nil }
            uuidToCallId.removeValue(forKey: u)
            return u
        }
    }

    private func removeMapping(for uuid: UUID) -> String? {
        lock.withLock {
            guard let id = uuidToCallId.removeValue(forKey: uuid) else { return nil }
            callIdToUUID.removeValue(forKey: id)
            return id
        }
    }
}

// MARK: - PKPushRegistryDelegate

extension EMCallSystemBridge: PKPushRegistryDelegate {
    public func pushRegistry(
        _ registry: PKPushRegistry,
        didUpdate pushCredentials: PKPushCredentials,
        for type: PKPushType
    ) {
        guard type == .voIP else { return }
        let tokenHex = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        lock.withLock { latestVoipToken = tokenHex }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.delegate?.systemBridge(self, didUpdateVoipToken: tokenHex)
        }
    }

    public func pushRegistry(
        _ registry: PKPushRegistry,
        didInvalidatePushTokenFor type: PKPushType
    ) {
        guard type == .voIP else { return }
        lock.withLock { latestVoipToken = nil }
    }

    public func pushRegistry(
        _ registry: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void
    ) {
        guard type == .voIP else {
            completion()
            return
        }
        let dict = payload.dictionaryPayload
        let callId = (dict["callId"] as? String) ?? UUID().uuidString
        let callerId = (dict["callerId"] as? String) ?? (dict["initiatorId"] as? String) ?? "unknown"
        let callerName = (dict["callerName"] as? String) ?? callerId
        let rawMedia = (dict["mediaType"] as? String) ?? "audio"
        let mediaType = EMCallMediaType(rawValue: rawMedia) ?? .audio

        handleVoIPPushPayload(
            callId: callId,
            callerId: callerId,
            callerName: callerName,
            mediaType: mediaType,
            completion: completion
        )
    }
}

// MARK: - CXProviderDelegate

extension EMCallSystemBridge: CXProviderDelegate {
    public func providerDidReset(_ provider: CXProvider) {
        lock.withLock {
            callIdToUUID.removeAll()
            uuidToCallId.removeAll()
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        guard let callId = callId(for: action.callUUID) else {
            action.fail()
            return
        }
        Task { @MainActor [weak self] in
            guard let self, let delegate = self.delegate else {
                action.fulfill()
                return
            }
            do {
                try await delegate.systemBridge(self, didAnswerCall: callId)
                action.fulfill()
            } catch {
                action.fail()
            }
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard let callId = removeMapping(for: action.callUUID) else {
            action.fulfill()
            return
        }
        Task { @MainActor [weak self] in
            guard let self, let delegate = self.delegate else {
                action.fulfill()
                return
            }
            try? await delegate.systemBridge(self, didEndCall: callId)
            action.fulfill()
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        if let callId = callId(for: action.callUUID) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.delegate?.systemBridge(self, didSetMuted: action.isMuted, callId: callId)
            }
        }
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        // 系统音频会话已激活，由声网 RTC 接管音频采集与播放
    }
}
