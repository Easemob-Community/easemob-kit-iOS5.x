import UIKit
import CallKit

// MARK: - 配置与状态监听协议

/// EMCallKit 初始化配置（零 EMKit 依赖，由宿主按需注入 AppServer 鉴权与资料提供者）
public struct EMCallConfiguration: Sendable {
    /// AppServer 根地址提供者（如 `http://localhost:3000`）
    public let serverBaseURLProvider: @Sendable () -> String
    /// 当前登录用户的 AppServer Bearer JWT / sessionToken 提供者
    public let authTokenProvider: @Sendable () -> String?
    /// 当前登录用户的环信 userId 提供者
    public let currentUserIdProvider: @Sendable () -> String?
    /// 当前设备唯一标识（用于多端停铃识别与离线推送设备绑定）
    public let deviceId: String
    /// 异步批量解析用户头像与昵称的回调（由宿主桥接自身资料层）
    public let userProfileProvider: (@Sendable ([String]) async -> [EMCallUserProfile])?
    /// 获取当前用户已加入群组 ID 列表的回调（用于切前台/重连时批量拉取群聊进行中通话横幅）
    public let groupIdsProvider: (@Sendable () -> [String])?
    /// 群通话中途点击「拉人」时由宿主弹出选人器并返回新邀请成员 userId 列表的回调
    public let groupMemberPickerProvider: (@MainActor (_ groupId: String, _ existingUserIds: [String], _ from: UIViewController) async -> [String])?
    /// 心跳保活周期（默认 5 秒，与 server-demo 状态机对齐）
    public let heartbeatIntervalSeconds: TimeInterval
    /// 是否在发起/收到通话时自动弹出内置 EMCallViewController
    public let autoPresentUI: Bool

    public init(
        serverBaseURLProvider: @escaping @Sendable () -> String,
        authTokenProvider: @escaping @Sendable () -> String?,
        currentUserIdProvider: @escaping @Sendable () -> String?,
        deviceId: String = EMCallConfiguration.defaultDeviceId(),
        userProfileProvider: (@Sendable ([String]) async -> [EMCallUserProfile])? = nil,
        groupIdsProvider: (@Sendable () -> [String])? = nil,
        groupMemberPickerProvider: (@MainActor (_ groupId: String, _ existingUserIds: [String], _ from: UIViewController) async -> [String])? = nil,
        heartbeatIntervalSeconds: TimeInterval = 5.0,
        autoPresentUI: Bool = true
    ) {
        self.serverBaseURLProvider = serverBaseURLProvider
        self.authTokenProvider = authTokenProvider
        self.currentUserIdProvider = currentUserIdProvider
        self.deviceId = deviceId
        self.userProfileProvider = userProfileProvider
        self.groupIdsProvider = groupIdsProvider
        self.groupMemberPickerProvider = groupMemberPickerProvider
        self.heartbeatIntervalSeconds = heartbeatIntervalSeconds
        self.autoPresentUI = autoPresentUI
    }

    /// 生成并持久化本设备的稳定 deviceId
    public static func defaultDeviceId() -> String {
        let key = "emcallkit.deviceId"
        if let saved = UserDefaults.standard.string(forKey: key), !saved.isEmpty {
            return saved
        }
        let fresh = "ios-\(UUID().uuidString.lowercased())"
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }
}

/// EMCallManager 状态变更监听协议
@MainActor
public protocol EMCallManagerListener: AnyObject {
    /// 当前活跃通话快照更新（nil 表示已结束/无通话）
    func callManager(_ manager: EMCallManager, didUpdateActiveCall call: EMCallSnapshot?)
    /// 群聊进行中通话横幅映射更新
    func callManager(_ manager: EMCallManager, didUpdateGroupActiveCalls calls: [String: EMCallSnapshot])
    /// 媒体控制状态或弱网重连提示变更
    func callManagerDidUpdateMediaState(_ manager: EMCallManager)
}

public extension EMCallManagerListener {
    func callManager(_ manager: EMCallManager, didUpdateActiveCall call: EMCallSnapshot?) {}
    func callManager(_ manager: EMCallManager, didUpdateGroupActiveCalls calls: [String: EMCallSnapshot]) {}
    func callManagerDidUpdateMediaState(_ manager: EMCallManager) {}
}

// MARK: - 独立 CallKit 核心状态机客户端

/// 环信三期独立 CallKit 核心管理器（AppServer 权威状态机投影 + 声网 RTC 调度 + 系统 CallKit 桥接 + 内置 UI 调度）
@MainActor
public final class EMCallManager: NSObject {
    /// 全局共享单例（生产推荐直接使用）
    public static let shared = EMCallManager()

    /// 当前活跃通话权威快照（本地只读投影，严格按 stateVersion 单调递增更新）
    public private(set) var activeCall: EMCallSnapshot?
    /// 当前活跃通话已获取到的声网 RTC 凭证
    public private(set) var activeRtcCredentials: EMCallRtcCredentials?
    /// 各群聊进行中的通话快照（groupId -> EMCallSnapshot，供群聊顶部横幅渲染）
    public private(set) var groupActiveCalls: [String: EMCallSnapshot] = [:]

    /// 本地媒体控制状态
    public private(set) var isAudioMuted: Bool = false
    public private(set) var isVideoEnabled: Bool = false
    public private(set) var isSpeakerphoneEnabled: Bool = false
    /// 是否处于弱网重连状态（用于 UI 展示重连横幅）
    public private(set) var isReconnecting: Bool = false
    /// 通话界面是否已最小化为悬浮小窗
    public private(set) var isMinimized: Bool = false

    /// 已缓存的用户资料（userId -> EMCallUserProfile）
    public private(set) var userProfiles: [String: EMCallUserProfile] = [:]

    /// RTC 媒体引擎（默认 EMAgoraRtcAdapter，测试可注入 EMMockCallRtcEngine）
    public private(set) var rtcEngine: EMCallRtcEngine
    /// 系统 CallKit + PushKit 桥接器
    public let systemBridge: EMCallSystemBridge

    private var configuration: EMCallConfiguration?
    private var serverClient: EMCallServerClientProtocol?
    private var heartbeatTask: Task<Void, Never>?
    private var lastAppliedVersionByCallId: [String: Int] = [:]
    private var hasJoinedRtcCallId: String?

    /// 弱引用监听器包装
    private struct WeakListener {
        weak var value: EMCallManagerListener?
    }
    private var listeners: [WeakListener] = []

    /// 当前展示中的全屏通话控制器与最小化悬浮小窗
    private weak var presentedCallVC: EMCallViewController?
    private var floatingWindow: EMCallFloatingWindow?
    private var foregroundObserver: NSObjectProtocol?

    /// 创建独立实例（生产使用 `.shared`，单元测试可直接构造隔离实例并注入 Mock 客户端与 Mock RTC）
    public init(
        rtcEngine: EMCallRtcEngine? = nil,
        serverClient: EMCallServerClientProtocol? = nil,
        systemBridge: EMCallSystemBridge = EMCallSystemBridge(),
        observeAppLifecycle: Bool = true
    ) {
        self.rtcEngine = rtcEngine ?? EMAgoraRtcAdapter()
        self.serverClient = serverClient
        self.systemBridge = systemBridge
        super.init()

        self.systemBridge.delegate = self
        bindRtcCallbacks()

        if observeAppLifecycle {
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.syncActiveCalls()
                }
            }
        }
    }

    deinit {
        heartbeatTask?.cancel()
        if let obs = foregroundObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - 初始化与监听管理

    /// 配置 EMCallManager（通常在 App 启动或宿主 setup 阶段调用）
    public func configure(
        _ config: EMCallConfiguration,
        rtcEngine: EMCallRtcEngine? = nil,
        serverClient: EMCallServerClientProtocol? = nil
    ) {
        self.configuration = config
        if let rtcEngine {
            self.rtcEngine = rtcEngine
            bindRtcCallbacks()
        }
        if let serverClient {
            self.serverClient = serverClient
        } else {
            self.serverClient = EMCallServerClient(
                baseURLProvider: config.serverBaseURLProvider,
                authTokenProvider: config.authTokenProvider
            )
        }
    }

    /// 注册状态监听器
    public func addListener(_ listener: EMCallManagerListener) {
        listeners.removeAll { $0.value == nil || $0.value === listener }
        listeners.append(WeakListener(value: listener))
    }

    /// 移除状态监听器
    public func removeListener(_ listener: EMCallManagerListener) {
        listeners.removeAll { $0.value == nil || $0.value === listener }
    }

    /// 当前登录用户的环信 userId
    public var currentUserId: String? {
        configuration?.currentUserIdProvider()
    }

    /// 当前设备 deviceId
    public var deviceId: String {
        configuration?.deviceId ?? EMCallConfiguration.defaultDeviceId()
    }

    /// 重置内存状态（登出或单元测试清理时调用）
    public func resetState() {
        stopHeartbeat()
        if hasJoinedRtcCallId != nil {
            rtcEngine.leaveChannel()
            hasJoinedRtcCallId = nil
        }
        if let cid = activeCall?.callId {
            systemBridge.reportCallEnded(callId: cid, reason: .remoteEnded)
        }
        activeCall = nil
        activeRtcCredentials = nil
        groupActiveCalls.removeAll()
        lastAppliedVersionByCallId.removeAll()
        isAudioMuted = false
        isVideoEnabled = false
        isSpeakerphoneEnabled = false
        isReconnecting = false
        isMinimized = false
        dismissCallUI()
        notifyActiveCallChanged()
        notifyGroupBannersChanged(groupId: nil)
    }

    // MARK: - 1. 发起 1v1 / 群组通话

    /// 发起 1v1 单聊语音或视频通话
    @discardableResult
    public func startSingleCall(
        calleeId: String,
        mediaType: EMCallMediaType,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        if let existing = activeCall, existing.status.isActive {
            throw EMCallError.alreadyInCall
        }

        let res = try await client.invite(
            callType: .single,
            mediaType: mediaType,
            calleeId: calleeId,
            groupId: nil,
            invitees: nil,
            deviceId: deviceId,
            requestId: requestId
        )

        if res.busy == true || res.call.status == .busy {
            postToast("对方正在通话中")
            throw EMCallError.peerBusy
        }

        applyAuthoritativeSnapshot(res.call, rtc: res.rtc)
        systemBridge.reportOutgoingCall(
            callId: res.call.callId,
            handleName: displayName(for: calleeId),
            hasVideo: mediaType == .video
        )
        if let rtc = res.rtc {
            joinRtcIfNeeded(call: res.call, rtc: rtc)
        }
        if configuration?.autoPresentUI == true {
            presentCallUI()
        }
        return res.call
    }

    /// 发起群组多人语音或视频通话
    @discardableResult
    public func startGroupCall(
        groupId: String,
        invitees: [String],
        mediaType: EMCallMediaType,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        if let existing = activeCall, existing.status.isActive {
            throw EMCallError.alreadyInCall
        }

        let res = try await client.invite(
            callType: .group,
            mediaType: mediaType,
            calleeId: nil,
            groupId: groupId,
            invitees: invitees,
            deviceId: deviceId,
            requestId: requestId
        )

        applyAuthoritativeSnapshot(res.call, rtc: res.rtc)
        updateGroupBanner(with: res.call)
        if let rtc = res.rtc {
            joinRtcIfNeeded(call: res.call, rtc: rtc)
        }
        startHeartbeatIfNeeded()
        if configuration?.autoPresentUI == true {
            presentCallUI()
        }
        return res.call
    }

    // MARK: - 2. 振铃 / 接听 / 拒绝 / 取消 / 挂断

    /// 被叫收到来电后上报已振铃
    @discardableResult
    public func reportRinging(
        callId: String,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let snap = try await client.ring(callId: callId, deviceId: deviceId, requestId: requestId)
        applyAuthoritativeSnapshot(snap, rtc: nil)
        return snap
    }

    /// 接听来电（单聊或群组）
    @discardableResult
    public func acceptCall(
        callId: String,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let res = try await client.accept(callId: callId, deviceId: deviceId, requestId: requestId)
        applyAuthoritativeSnapshot(res.call, rtc: res.rtc)
        joinRtcIfNeeded(call: res.call, rtc: res.rtc)
        startHeartbeatIfNeeded()
        if res.call.callType == .group {
            updateGroupBanner(with: res.call)
        }
        if configuration?.autoPresentUI == true {
            presentCallUI()
        }
        return res.call
    }

    /// 拒绝来电
    @discardableResult
    public func rejectCall(
        callId: String,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let snap = try await client.reject(callId: callId, deviceId: deviceId, requestId: requestId)
        if snap.callType == .group {
            updateGroupBanner(with: snap)
        }
        clearLocalCall(callId: callId, systemReason: .declinedElsewhere)
        return snap
    }

    /// 主叫取消呼叫（1v1 接通前）
    @discardableResult
    public func cancelCall(
        callId: String,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let snap = try await client.cancel(callId: callId, deviceId: deviceId, requestId: requestId)
        clearLocalCall(callId: callId, systemReason: .remoteEnded)
        return snap
    }

    /// 挂断 1v1 通话或独立离开群组通话
    @discardableResult
    public func hangupCall(
        callId: String,
        reason: String = "normal",
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let snap = try await client.hangup(callId: callId, reason: reason, requestId: requestId)
        if snap.callType == .group {
            updateGroupBanner(with: snap)
        }
        clearLocalCall(callId: callId, systemReason: .remoteEnded)
        return snap
    }

    /// 群成员从群聊横幅主动加入进行中的群通话
    @discardableResult
    public func joinGroupCall(
        callId: String,
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        if let existing = activeCall, existing.status.isActive, existing.callId != callId {
            throw EMCallError.alreadyInCall
        }
        let res = try await client.joinGroupCall(callId: callId, deviceId: deviceId, requestId: requestId)
        applyAuthoritativeSnapshot(res.call, rtc: res.rtc)
        updateGroupBanner(with: res.call)
        joinRtcIfNeeded(call: res.call, rtc: res.rtc)
        startHeartbeatIfNeeded()
        if configuration?.autoPresentUI == true {
            presentCallUI()
        }
        return res.call
    }

    /// 群通话中途继续拉人
    @discardableResult
    public func inviteMore(
        callId: String,
        invitees: [String],
        requestId: String = UUID().uuidString
    ) async throws -> EMCallSnapshot {
        let client = try requireClient()
        let snap = try await client.inviteMore(callId: callId, invitees: invitees, requestId: requestId)
        applyAuthoritativeSnapshot(snap, rtc: nil)
        updateGroupBanner(with: snap)
        return snap
    }

    /// 触发宿主群成员选择器并拉入群通话
    public func requestInviteMore(from presenter: UIViewController) {
        guard let call = activeCall, call.callType == .group else { return }
        guard let picker = configuration?.groupMemberPickerProvider else {
            postToast("请配置群成员选择器以邀请更多成员")
            return
        }
        let existingIds = call.participants.map { $0.userId }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let picked = await picker(call.conversationId, existingIds, presenter)
            guard !picked.isEmpty else { return }
            do {
                _ = try await self.inviteMore(callId: call.callId, invitees: picked)
                self.postToast("已发送通话邀请")
            } catch {
                self.postToast(error.localizedDescription)
            }
        }
    }

    // MARK: - 3. 快照查询、重连对齐与推送设备管理

    /// 查询单通通话权威快照（防幽灵来电校验）
    public func getCallSnapshot(callId: String) async throws -> EMCallSnapshot {
        let client = try requireClient()
        return try await client.getCallSnapshot(callId: callId)
    }

    /// 拉取服务端活跃通话与群聊横幅快照（冷启动 / 切前台 / IM 重连必调）
    @discardableResult
    public func syncActiveCalls(groupIds: [String]? = nil) async -> EMCallActiveCallsResponse? {
        guard let client = serverClient else { return nil }
        guard let token = configuration?.authTokenProvider(), !token.isEmpty else { return nil }

        let targetGroups = groupIds ?? configuration?.groupIdsProvider?() ?? Array(groupActiveCalls.keys)
        do {
            let res = try await client.getActiveCalls(groupIds: targetGroups)

            // 1. 对齐群聊横幅集合
            var nextGroupMap: [String: EMCallSnapshot] = [:]
            for gCall in res.groupActiveCalls where gCall.status.isActive {
                nextGroupMap[gCall.conversationId] = gCall
            }
            groupActiveCalls = nextGroupMap
            notifyGroupBannersChanged(groupId: nil)

            // 2. 对齐当前用户活跃通话
            if let serverCall = res.myActiveCall, serverCall.status.isActive {
                applyAuthoritativeSnapshot(serverCall, rtc: res.myActiveRtc, forceSync: true)
                if let rtc = res.myActiveRtc {
                    // 宽限期内恢复：自动重进声网频道并重启心跳
                    joinRtcIfNeeded(call: serverCall, rtc: rtc, forceRejoin: true)
                    startHeartbeatIfNeeded()
                    // 立即补发一次心跳让服务端把状态从 RECONNECTING 恢复为 CONNECTED/JOINED
                    Task { @MainActor [weak self] in
                        await self?.sendSingleHeartbeat(callId: serverCall.callId)
                    }
                }
                if configuration?.autoPresentUI == true, presentedCallVC == nil, floatingWindow == nil {
                    presentCallUI()
                }
            } else if let local = activeCall {
                // 服务端已无活跃通话，立即清理本地残留/幽灵通话
                clearLocalCall(callId: local.callId, systemReason: .remoteEnded)
            }
            return res
        } catch {
            return nil
        }
    }

    /// 供宿主在环信 IM 重连成功时转发调用
    public func handleIMReconnected() {
        Task { @MainActor [weak self] in
            await self?.syncActiveCalls()
        }
    }

    /// 上报当前设备的 APNs VoIP Token 到 AppServer
    public func registerPushDevice(apnsVoipToken: String) async {
        guard let client = serverClient, !apnsVoipToken.isEmpty else { return }
        _ = try? await client.registerPushDevice(
            deviceId: deviceId,
            platform: "ios",
            apnsVoipToken: apnsVoipToken,
            fcmToken: nil,
            vendorToken: nil,
            vendorChannel: nil
        )
    }

    /// 登出时向 AppServer 解绑当前推送设备
    public func unregisterPushDevice() async {
        guard let client = serverClient else { return }
        _ = try? await client.unregisterPushDevice(deviceId: deviceId)
    }

    // MARK: - 4. 环信 CMD 穿透信令处理（严格 stateVersion 单调递增过滤）

    /// 处理来自环信 IM SDK 的 CMD 穿透消息（由宿主从 `cmdMessagesDidReceive` 转发）
    /// - Returns: 若为 `emkit.call.*` 信令则返回 true（已消费），否则返回 false
    @discardableResult
    public func handleCmdSignal(action: String, ext: [String: Any]) -> Bool {
        guard action.hasPrefix("emkit.call."),
              let signalAction = EMCallSignalAction(rawValue: action) else {
            return false
        }

        let callId = (ext["callId"] as? String) ?? ""
        guard !callId.isEmpty else { return true }
        let incomingVersion = parseInt(ext["stateVersion"]) ?? 0

        // 严格按 stateVersion 单调递增过滤乱序/过期 CMD 包
        if let localVer = lastAppliedVersionByCallId[callId], incomingVersion > 0, incomingVersion <= localVer {
            return true
        }
        if incomingVersion > 0 {
            lastAppliedVersionByCallId[callId] = incomingVersion
        }

        switch signalAction {
        case .invite:
            handleIncomingInviteSignal(callId: callId, version: incomingVersion, ext: ext)

        case .ringing:
            if var call = activeCall, call.callId == callId {
                call = replacingStatus(call, status: .ringing, stateVersion: max(call.stateVersion, incomingVersion))
                activeCall = call
                notifyActiveCallChanged()
            }

        case .accepted:
            handleAcceptedSignal(callId: callId, version: incomingVersion, ext: ext)

        case .handledOnOtherDevice:
            let handledByDeviceId = (ext["handledByDeviceId"] as? String) ?? ""
            // 仅当由其他设备处理时，本机立即停铃并关闭来电页
            if handledByDeviceId != deviceId {
                clearLocalCall(callId: callId, systemReason: .answeredElsewhere)
                postToast("已在其他设备处理该通话")
            }

        case .rejected:
            if activeCall?.callId == callId {
                clearLocalCall(callId: callId, systemReason: .remoteEnded)
                postToast("对方已拒绝")
            }

        case .participantRejected:
            updateParticipantFromSignal(callId: callId, version: incomingVersion, ext: ext, newStatus: .rejected)

        case .cancelled:
            if activeCall?.callId == callId {
                clearLocalCall(callId: callId, systemReason: .remoteEnded)
                postToast("对方已取消通话")
            }

        case .timeout:
            if activeCall?.callId == callId {
                clearLocalCall(callId: callId, systemReason: .unanswered)
                postToast("通话超时未接听")
            }

        case .ended:
            let conversationId = (ext["conversationId"] as? String) ?? activeCall?.conversationId ?? ""
            if !conversationId.isEmpty, groupActiveCalls[conversationId]?.callId == callId {
                groupActiveCalls.removeValue(forKey: conversationId)
                notifyGroupBannersChanged(groupId: conversationId)
            }
            if activeCall?.callId == callId {
                let endReason = (ext["endReason"] as? String) ?? ""
                clearLocalCall(callId: callId, systemReason: .remoteEnded)
                if endReason == "dropped" {
                    postToast("对方网络异常，通话已结束")
                }
            }

        case .participantJoined:
            updateParticipantFromSignal(callId: callId, version: incomingVersion, ext: ext, newStatus: .joined)

        case .participantLeft:
            updateParticipantFromSignal(callId: callId, version: incomingVersion, ext: ext, newStatus: .left)

        case .participantDropped:
            updateParticipantFromSignal(callId: callId, version: incomingVersion, ext: ext, newStatus: .dropped)

        case .reconnecting:
            if var call = activeCall, call.callId == callId {
                isReconnecting = true
                let nextStatus: EMCallSessionStatus = (call.callType == .single) ? .reconnecting : call.status
                call = replacingStatus(call, status: nextStatus, stateVersion: max(call.stateVersion, incomingVersion))
                activeCall = call
                notifyActiveCallChanged()
                notifyMediaStateChanged()
            }

        case .reconnected:
            if var call = activeCall, call.callId == callId {
                isReconnecting = false
                let nextStatus: EMCallSessionStatus = (call.callType == .single) ? .connected : .active
                call = replacingStatus(call, status: nextStatus, stateVersion: max(call.stateVersion, incomingVersion))
                activeCall = call
                notifyActiveCallChanged()
                notifyMediaStateChanged()
            }
        }

        return true
    }

    // MARK: - 5. 媒体控制（静音 / 摄像头 / 免提 / 翻转）

    public func toggleMuteAudio() {
        setMuteAudio(!isAudioMuted)
    }

    public func setMuteAudio(_ muted: Bool) {
        isAudioMuted = muted
        rtcEngine.setMuteAudio(muted)
        notifyMediaStateChanged()
    }

    public func toggleVideo() {
        setEnableVideo(!isVideoEnabled)
    }

    public func setEnableVideo(_ enabled: Bool) {
        isVideoEnabled = enabled
        rtcEngine.setEnableVideo(enabled)
        notifyMediaStateChanged()
    }

    public func toggleSpeakerphone() {
        setSpeakerphone(!isSpeakerphoneEnabled)
    }

    public func setSpeakerphone(_ enabled: Bool) {
        isSpeakerphoneEnabled = enabled
        rtcEngine.setSpeakerphone(enabled)
        notifyMediaStateChanged()
    }

    public func switchCamera() {
        rtcEngine.switchCamera()
    }

    // MARK: - 6. 通话 UI 调度（全屏与悬浮窗切换）

    /// 弹出全屏通话控制器
    public func presentCallUI() {
        isMinimized = false
        floatingWindow?.dismiss()
        floatingWindow = nil

        if presentedCallVC != nil {
            presentedCallVC?.refreshUI()
            return
        }
        guard let topVC = Self.findTopViewController() else { return }
        let callVC = EMCallViewController(manager: self)
        callVC.modalPresentationStyle = .fullScreen
        presentedCallVC = callVC
        topVC.present(callVC, animated: true)
    }

    /// 最小化通话界面为桌面悬浮小窗
    public func minimizeCallUI() {
        guard activeCall != nil else { return }
        isMinimized = true
        if let vc = presentedCallVC {
            vc.dismiss(animated: true) { [weak self] in
                self?.showFloatingWindow()
            }
            presentedCallVC = nil
        } else {
            showFloatingWindow()
        }
    }

    /// 从悬浮小窗恢复全屏通话界面
    public func restoreCallUI() {
        presentCallUI()
    }

    /// 关闭所有通话界面与悬浮小窗
    public func dismissCallUI() {
        isMinimized = false
        floatingWindow?.dismiss()
        floatingWindow = nil
        if let vc = presentedCallVC {
            vc.dismiss(animated: true)
            presentedCallVC = nil
        }
    }

    private func showFloatingWindow() {
        guard activeCall != nil, floatingWindow == nil else { return }
        let fw = EMCallFloatingWindow(manager: self)
        fw.onTapRestore = { [weak self] in
            self?.restoreCallUI()
        }
        fw.show()
        floatingWindow = fw
    }

    // MARK: - 7. 资料解析辅助

    /// 获取已缓存的展示昵称（未命中时回退 userId）
    public func displayName(for userId: String) -> String {
        if let nick = userProfiles[userId]?.nickname, !nick.isEmpty {
            return nick
        }
        return userId
    }

    /// 获取已缓存的用户头像地址（未命中或为空时返回 nil）
    public func avatarUrl(for userId: String) -> String? {
        guard let url = userProfiles[userId]?.avatarUrl, !url.isEmpty else {
            return nil
        }
        return url
    }

    /// 主动写入或更新一批用户资料缓存，并通知通话界面与群通话横幅刷新
    public func updateProfiles(_ profiles: [EMCallUserProfile]) {
        guard !profiles.isEmpty else { return }
        for profile in profiles {
            userProfiles[profile.userId] = profile
        }
        notifyActiveCallChanged()
        notifyGroupBannersChanged(groupId: nil)
    }

    /// 异步批量预取参与者用户资料
    public func prefetchProfiles(for userIds: [String]) {
        guard let provider = configuration?.userProfileProvider else { return }
        let missing = Array(Set(userIds)).filter { !$0.isEmpty && userProfiles[$0] == nil }
        guard !missing.isEmpty else { return }
        Task { @MainActor [weak self] in
            let fetched = await provider(missing)
            guard let self else { return }
            for profile in fetched {
                self.userProfiles[profile.userId] = profile
            }
            self.notifyActiveCallChanged()
            self.notifyGroupBannersChanged(groupId: nil)
        }
    }

    // MARK: - 内部核心逻辑

    private func requireClient() throws -> EMCallServerClientProtocol {
        guard let serverClient else {
            throw EMCallError.notConfigured
        }
        return serverClient
    }

    private func bindRtcCallbacks() {
        rtcEngine.onTokenWillExpire = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.handleRtcTokenWillExpire()
            }
        }
        rtcEngine.onRemoteUserJoined = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isReconnecting = false
                self.notifyMediaStateChanged()
            }
        }
        rtcEngine.onRemoteUserOffline = { [weak self] _ in
            // 铁律：声网 RTC 掉线回调仅做 UI 弱网提示，绝不直接终结业务状态
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isReconnecting = true
                self.notifyMediaStateChanged()
            }
        }
    }

    /// 响应声网 Token 临期事件，自动向 AppServer 申请续期并注入 RTC 引擎
    public func handleRtcTokenWillExpire() async {
        guard let call = activeCall, call.status.isActive, let client = serverClient else { return }
        do {
            let res = try await client.renewToken(callId: call.callId)
            activeRtcCredentials = res.rtc
            rtcEngine.renewToken(res.rtc.rtcToken)
        } catch {
            // 续期失败将在下次心跳或重连同步时兜底处理
        }
    }

    private func applyAuthoritativeSnapshot(
        _ snapshot: EMCallSnapshot,
        rtc: EMCallRtcCredentials?,
        forceSync: Bool = false
    ) {
        if !forceSync,
           let localVer = lastAppliedVersionByCallId[snapshot.callId],
           snapshot.stateVersion < localVer {
            return
        }
        lastAppliedVersionByCallId[snapshot.callId] = snapshot.stateVersion

        if snapshot.status.isTerminal {
            clearLocalCall(callId: snapshot.callId, systemReason: .remoteEnded)
            return
        }

        activeCall = snapshot
        if let rtc {
            activeRtcCredentials = rtc
        }
        isReconnecting = (snapshot.status == .reconnecting)
            || snapshot.participants.contains { $0.status == .reconnecting }

        var idsToFetch = snapshot.participants.map { $0.userId }
        idsToFetch.append(snapshot.initiatorId)
        prefetchProfiles(for: idsToFetch)

        notifyActiveCallChanged()
        notifyMediaStateChanged()
    }

    private func joinRtcIfNeeded(call: EMCallSnapshot, rtc: EMCallRtcCredentials, forceRejoin: Bool = false) {
        if !forceRejoin, hasJoinedRtcCallId == call.callId {
            return
        }
        hasJoinedRtcCallId = call.callId
        isAudioMuted = false
        isVideoEnabled = (call.mediaType == .video)
        isSpeakerphoneEnabled = (call.mediaType == .video)
        rtcEngine.joinChannel(
            appId: rtc.appId,
            channelName: rtc.channelName,
            token: rtc.rtcToken,
            uid: UInt(max(0, rtc.rtcUid)),
            mediaType: call.mediaType
        )
        notifyMediaStateChanged()
    }

    private func startHeartbeatIfNeeded() {
        guard heartbeatTask == nil, let call = activeCall, call.status.isActive else { return }
        let interval = max(0.05, configuration?.heartbeatIntervalSeconds ?? 5.0)
        let callId = call.callId
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                guard let self else { break }
                await self.sendSingleHeartbeat(callId: callId)
                if self.activeCall?.callId != callId {
                    break
                }
            }
        }
    }

    /// 执行单次心跳保活（暴露给单元测试直接触发或定时器循环调用）
    public func sendSingleHeartbeat(callId: String) async {
        guard let client = serverClient, activeCall?.callId == callId else { return }
        do {
            let res = try await client.heartbeat(callId: callId)
            applyAuthoritativeSnapshot(res.call, rtc: nil)
            if res.recovered {
                isReconnecting = false
                notifyMediaStateChanged()
            }
        } catch let err as EMCallError {
            if case .serverError(_, let code, _) = err,
               code == "CALL_ALREADY_ENDED" || code == "CALL_NOT_FOUND" {
                clearLocalCall(callId: callId, systemReason: .remoteEnded)
            }
        } catch {
            // 弱网心跳偶发失败不立即结束，等待下周期或服务端宽限期裁决
        }
    }

    private func stopHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    private func clearLocalCall(callId: String, systemReason: CXCallEndedReason) {
        stopHeartbeat()
        if hasJoinedRtcCallId == callId {
            rtcEngine.leaveChannel()
            hasJoinedRtcCallId = nil
        }
        systemBridge.reportCallEnded(callId: callId, reason: systemReason)
        if activeCall?.callId == callId {
            activeCall = nil
            activeRtcCredentials = nil
            isReconnecting = false
            isAudioMuted = false
            isVideoEnabled = false
            isSpeakerphoneEnabled = false
            dismissCallUI()
            notifyActiveCallChanged()
            notifyMediaStateChanged()
        }
    }

    // MARK: - CMD 信令细分处理

    private func handleIncomingInviteSignal(callId: String, version: Int, ext: [String: Any]) {
        let callType = EMCallType(rawValue: (ext["callType"] as? String) ?? "single") ?? .single
        let mediaType = EMCallMediaType(rawValue: (ext["mediaType"] as? String) ?? "audio") ?? .audio
        let conversationId = (ext["conversationId"] as? String) ?? ""
        let channelName = (ext["channelName"] as? String) ?? ""
        let initiatorId = (ext["initiatorId"] as? String) ?? ""
        let me = currentUserId ?? ""

        var participants: [EMCallParticipantSnapshot] = []
        if !initiatorId.isEmpty {
            participants.append(EMCallParticipantSnapshot(userId: initiatorId, rtcUid: 0, status: .joined))
        }
        if let invitees = ext["invitees"] as? [String] {
            for uid in invitees where uid != initiatorId {
                participants.append(EMCallParticipantSnapshot(userId: uid, rtcUid: 0, status: .invited))
            }
        } else if !me.isEmpty && me != initiatorId {
            participants.append(EMCallParticipantSnapshot(userId: me, rtcUid: 0, status: .invited))
        }

        let snapshot = EMCallSnapshot(
            callId: callId,
            callType: callType,
            mediaType: mediaType,
            conversationId: conversationId,
            channelName: channelName,
            initiatorId: initiatorId,
            status: callType == .group ? .active : .inviting,
            stateVersion: max(1, version),
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            participants: participants
        )

        if callType == .group, !conversationId.isEmpty {
            updateGroupBanner(with: snapshot)
        }

        // 若本地已有进行中通话，忽略来电弹窗（服务端占线或由群横幅承接）
        if let existing = activeCall, existing.status.isActive, existing.callId != callId {
            return
        }

        applyAuthoritativeSnapshot(snapshot, rtc: nil)

        // 自动向 AppServer 上报已振铃
        Task { @MainActor [weak self] in
            _ = try? await self?.reportRinging(callId: callId)
        }

        if configuration?.autoPresentUI == true {
            presentCallUI()
        }
    }

    private func handleAcceptedSignal(callId: String, version: Int, ext: [String: Any]) {
        guard var call = activeCall, call.callId == callId else { return }
        let userId = (ext["userId"] as? String) ?? ""
        let rtcUid = parseInt(ext["rtcUid"]) ?? 0
        var list = call.participants
        if let idx = list.firstIndex(where: { $0.userId == userId }) {
            let old = list[idx]
            list[idx] = EMCallParticipantSnapshot(
                userId: old.userId,
                rtcUid: rtcUid > 0 ? rtcUid : old.rtcUid,
                status: .joined,
                deviceId: old.deviceId,
                joinedAt: Int64(Date().timeIntervalSince1970 * 1000)
            )
        } else if !userId.isEmpty {
            list.append(EMCallParticipantSnapshot(userId: userId, rtcUid: rtcUid, status: .joined))
        }

        let nextStatus: EMCallSessionStatus = (call.callType == .single) ? .connected : .active
        call = EMCallSnapshot(
            callId: call.callId,
            callType: call.callType,
            mediaType: call.mediaType,
            conversationId: call.conversationId,
            channelName: call.channelName,
            initiatorId: call.initiatorId,
            status: nextStatus,
            endReason: call.endReason,
            stateVersion: max(call.stateVersion, version),
            createdAt: call.createdAt,
            connectedAt: call.connectedAt ?? Int64(Date().timeIntervalSince1970 * 1000),
            endedAt: call.endedAt,
            durationSec: call.durationSec,
            participants: list
        )
        activeCall = call
        if call.callType == .single {
            systemBridge.reportOutgoingCallConnected(callId: callId)
        } else {
            updateGroupBanner(with: call)
        }
        startHeartbeatIfNeeded()
        notifyActiveCallChanged()
    }

    private func updateParticipantFromSignal(
        callId: String,
        version: Int,
        ext: [String: Any],
        newStatus: EMCallParticipantStatus
    ) {
        let userId = (ext["userId"] as? String) ?? ""
        let rtcUid = parseInt(ext["rtcUid"]) ?? 0
        guard var call = activeCall, call.callId == callId else { return }
        var list = call.participants
        if let idx = list.firstIndex(where: { $0.userId == userId }) {
            let old = list[idx]
            list[idx] = EMCallParticipantSnapshot(
                userId: old.userId,
                rtcUid: rtcUid > 0 ? rtcUid : old.rtcUid,
                status: newStatus,
                deviceId: old.deviceId,
                joinedAt: old.joinedAt,
                leftAt: old.leftAt
            )
        } else if !userId.isEmpty {
            list.append(EMCallParticipantSnapshot(userId: userId, rtcUid: rtcUid, status: newStatus))
        }
        call = EMCallSnapshot(
            callId: call.callId,
            callType: call.callType,
            mediaType: call.mediaType,
            conversationId: call.conversationId,
            channelName: call.channelName,
            initiatorId: call.initiatorId,
            status: call.status,
            endReason: call.endReason,
            stateVersion: max(call.stateVersion, version),
            createdAt: call.createdAt,
            connectedAt: call.connectedAt,
            endedAt: call.endedAt,
            durationSec: call.durationSec,
            participants: list
        )
        activeCall = call
        if call.callType == .group {
            updateGroupBanner(with: call)
        }
        prefetchProfiles(for: [userId])
        notifyActiveCallChanged()
    }

    private func updateGroupBanner(with snapshot: EMCallSnapshot) {
        guard snapshot.callType == .group, !snapshot.conversationId.isEmpty else { return }
        if snapshot.status.isActive {
            groupActiveCalls[snapshot.conversationId] = snapshot
        } else {
            groupActiveCalls.removeValue(forKey: snapshot.conversationId)
        }
        notifyGroupBannersChanged(groupId: snapshot.conversationId)
    }

    private func replacingStatus(
        _ call: EMCallSnapshot,
        status: EMCallSessionStatus,
        stateVersion: Int
    ) -> EMCallSnapshot {
        EMCallSnapshot(
            callId: call.callId,
            callType: call.callType,
            mediaType: call.mediaType,
            conversationId: call.conversationId,
            channelName: call.channelName,
            initiatorId: call.initiatorId,
            status: status,
            endReason: call.endReason,
            stateVersion: stateVersion,
            createdAt: call.createdAt,
            connectedAt: call.connectedAt,
            endedAt: call.endedAt,
            durationSec: call.durationSec,
            participants: call.participants
        )
    }

    private func parseInt(_ raw: Any?) -> Int? {
        if let v = raw as? Int { return v }
        if let v = raw as? NSNumber { return v.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    // MARK: - 通知派发

    private func notifyActiveCallChanged() {
        listeners.removeAll { $0.value == nil }
        for item in listeners {
            item.value?.callManager(self, didUpdateActiveCall: activeCall)
        }
        var info: [String: Any] = [:]
        if let cid = activeCall?.callId { info["callId"] = cid }
        NotificationCenter.default.post(name: EMCallNotifications.stateDidChange, object: self, userInfo: info)
    }

    private func notifyGroupBannersChanged(groupId: String?) {
        listeners.removeAll { $0.value == nil }
        for item in listeners {
            item.value?.callManager(self, didUpdateGroupActiveCalls: groupActiveCalls)
        }
        var info: [String: Any] = [:]
        if let groupId { info["groupId"] = groupId }
        NotificationCenter.default.post(name: EMCallNotifications.groupBannerDidChange, object: self, userInfo: info)
    }

    private func notifyMediaStateChanged() {
        listeners.removeAll { $0.value == nil }
        for item in listeners {
            item.value?.callManagerDidUpdateMediaState(self)
        }
    }

    private func postToast(_ message: String) {
        NotificationCenter.default.post(
            name: EMCallNotifications.toastMessage,
            object: self,
            userInfo: ["message": message]
        )
    }

    /// 查找当前应用最顶层可见 ViewController
    private static func findTopViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var vc = keyWindow?.rootViewController
        while let presented = vc?.presentedViewController {
            vc = presented
        }
        return vc
    }
}

// MARK: - EMCallSystemBridgeDelegate

extension EMCallManager: EMCallSystemBridgeDelegate {
    public func systemBridge(_ bridge: EMCallSystemBridge, verifyIncomingCall callId: String) async -> Bool {
        do {
            let snap = try await getCallSnapshot(callId: callId)
            // 仅 INVITING / RINGING / ACTIVE 视为仍可接听的有效来电
            let stillValid = snap.status == .inviting || snap.status == .ringing || snap.status == .active
            if stillValid {
                applyAuthoritativeSnapshot(snap, rtc: nil)
                _ = try? await reportRinging(callId: callId)
            }
            return stillValid
        } catch {
            // 若服务端 404（不存在）或已结束，明确返回 false 毫秒级关闭系统来电界面
            return false
        }
    }

    public func systemBridge(_ bridge: EMCallSystemBridge, didUpdateVoipToken tokenHex: String) {
        Task { @MainActor [weak self] in
            await self?.registerPushDevice(apnsVoipToken: tokenHex)
        }
    }

    public func systemBridge(_ bridge: EMCallSystemBridge, didAnswerCall callId: String) async throws {
        _ = try await acceptCall(callId: callId)
    }

    public func systemBridge(_ bridge: EMCallSystemBridge, didEndCall callId: String) async throws {
        guard let call = activeCall, call.callId == callId else { return }
        let me = currentUserId ?? ""
        if call.callType == .single && (call.status == .inviting || call.status == .ringing) {
            if call.initiatorId == me {
                _ = try await cancelCall(callId: callId)
            } else {
                _ = try await rejectCall(callId: callId)
            }
        } else {
            _ = try await hangupCall(callId: callId)
        }
    }

    public func systemBridge(_ bridge: EMCallSystemBridge, didSetMuted muted: Bool, callId: String) {
        setMuteAudio(muted)
    }
}
