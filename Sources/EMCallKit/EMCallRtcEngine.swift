import UIKit
#if canImport(AgoraRtcKit)
import AgoraRtcKit
#endif

// MARK: - RTC 引擎协议抽象

/// 声网 RTC 媒体引擎抽象协议（支持官方 AgoraRtcKit 适配器与单元测试 Mock 引擎无缝切换）
@MainActor
public protocol EMCallRtcEngine: AnyObject {
    /// RTC Token 即将过期回调（触发后由 EMCallManager 自动向 AppServer 申请续期）
    var onTokenWillExpire: (() -> Void)? { get set }
    /// 远端成员加入频道回调（参数为声网整型 rtcUid）
    var onRemoteUserJoined: ((UInt) -> Void)? { get set }
    /// 远端成员离线回调（仅用于 UI 弱网提示，绝不直接终结业务状态）
    var onRemoteUserOffline: ((UInt) -> Void)? { get set }
    /// 本地 RTC 网络连接状态变更回调
    var onConnectionStateChanged: ((Bool) -> Void)? { get set }

    /// 加入音视频频道
    func joinChannel(
        appId: String,
        channelName: String,
        token: String,
        uid: UInt,
        mediaType: EMCallMediaType
    )

    /// 离开当前音视频频道并释放采集资源
    func leaveChannel()

    /// 刷新频道 Token（响应 onTokenWillExpire）
    func renewToken(_ token: String)

    /// 设置本地麦克风静音状态
    func setMuteAudio(_ muted: Bool)

    /// 开启或关闭本地视频采集与推送
    func setEnableVideo(_ enabled: Bool)

    /// 开启或关闭扬声器免提
    func setSpeakerphone(_ enabled: Bool)

    /// 切换前后置摄像头
    func switchCamera()

    /// 绑定本地视频渲染视图（传 nil 解绑）
    func setupLocalVideo(in view: UIView?)

    /// 绑定指定远端成员视频渲染视图（传 nil 解绑）
    func setupRemoteVideo(uid: UInt, in view: UIView?)
}

// MARK: - 声网官方 SDK 适配器（条件编译）

/// 默认声网 RTC 适配器：
/// - 宿主引入 `AgoraRtcKit` 时，自动直连官方 `AgoraRtcEngineKit`；
/// - 未引入 `AgoraRtcKit`（如纯信令调试/CI 模拟器）时，提供清晰占位提示并保持完全可编译。
@MainActor
public final class EMAgoraRtcAdapter: NSObject, EMCallRtcEngine {
    public var onTokenWillExpire: (() -> Void)?
    public var onRemoteUserJoined: ((UInt) -> Void)?
    public var onRemoteUserOffline: ((UInt) -> Void)?
    public var onConnectionStateChanged: ((Bool) -> Void)?

    #if canImport(AgoraRtcKit)
    private var agoraKit: AgoraRtcEngineKit?
    private var currentAppId: String?
    #endif

    private var currentChannel: String?
    private var currentUid: UInt = 0
    private var isVideoEnabled: Bool = false

    public override init() {
        super.init()
    }

    public func joinChannel(
        appId: String,
        channelName: String,
        token: String,
        uid: UInt,
        mediaType: EMCallMediaType
    ) {
        currentChannel = channelName
        currentUid = uid
        isVideoEnabled = (mediaType == .video)

        #if canImport(AgoraRtcKit)
        if agoraKit == nil || currentAppId != appId {
            let config = AgoraRtcEngineConfig()
            config.appId = appId
            agoraKit = AgoraRtcEngineKit.sharedEngine(with: config, delegate: self)
            currentAppId = appId
        }
        guard let engine = agoraKit else { return }
        engine.setChannelProfile(.communication)
        engine.enableAudio()
        if mediaType == .video {
            engine.enableVideo()
            engine.startPreview()
            engine.setDefaultAudioRouteToSpeakerphone(true)
        } else {
            engine.disableVideo()
            engine.setDefaultAudioRouteToSpeakerphone(false)
        }
        let mediaOptions = AgoraRtcChannelMediaOptions()
        mediaOptions.publishMicrophoneTrack = true
        mediaOptions.publishCameraTrack = (mediaType == .video)
        mediaOptions.autoSubscribeAudio = true
        mediaOptions.autoSubscribeVideo = (mediaType == .video)
        mediaOptions.clientRoleType = .broadcaster
        engine.joinChannel(byToken: token, channelId: channelName, uid: uid, mediaOptions: mediaOptions)
        #else
        print("[EMCallKit][AgoraAdapter] 当前工程未链接 AgoraRtcKit，已进入占位模式（channel=\(channelName), uid=\(uid), media=\(mediaType.rawValue)）。请在宿主 SPM 中添加 AgoraRtcEngine_iOS 以启用真实音视频推拉流。")
        onConnectionStateChanged?(true)
        #endif
    }

    public func leaveChannel() {
        currentChannel = nil
        currentUid = 0
        #if canImport(AgoraRtcKit)
        agoraKit?.stopPreview()
        agoraKit?.leaveChannel(nil)
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式已离开频道。")
        #endif
    }

    public func renewToken(_ token: String) {
        #if canImport(AgoraRtcKit)
        agoraKit?.renewToken(token)
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式已接收续期 Token（length=\(token.count)）。")
        #endif
    }

    public func setMuteAudio(_ muted: Bool) {
        #if canImport(AgoraRtcKit)
        agoraKit?.muteLocalAudioStream(muted)
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式设置静音：\(muted)")
        #endif
    }

    public func setEnableVideo(_ enabled: Bool) {
        isVideoEnabled = enabled
        #if canImport(AgoraRtcKit)
        if enabled {
            agoraKit?.enableVideo()
            agoraKit?.muteLocalVideoStream(false)
            agoraKit?.startPreview()
        } else {
            agoraKit?.muteLocalVideoStream(true)
            agoraKit?.stopPreview()
        }
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式设置本地视频：\(enabled)")
        #endif
    }

    public func setSpeakerphone(_ enabled: Bool) {
        #if canImport(AgoraRtcKit)
        agoraKit?.setEnableSpeakerphone(enabled)
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式设置免提：\(enabled)")
        #endif
    }

    public func switchCamera() {
        #if canImport(AgoraRtcKit)
        agoraKit?.switchCamera()
        #else
        print("[EMCallKit][AgoraAdapter] 占位模式切换前后置摄像头")
        #endif
    }

    public func setupLocalVideo(in view: UIView?) {
        #if canImport(AgoraRtcKit)
        let canvas = AgoraRtcVideoCanvas()
        canvas.uid = 0
        canvas.renderMode = .hidden
        canvas.view = view
        agoraKit?.setupLocalVideo(canvas)
        #else
        // 未链接 AgoraRtcKit 时不遮挡本地小窗中央头像，仅在底部角落渲染柔和状态标签
        installPlaceholderBadge(in: view, text: isVideoEnabled ? "本地预览" : "摄像头已关")
        #endif
    }

    public func setupRemoteVideo(uid: UInt, in view: UIView?) {
        #if canImport(AgoraRtcKit)
        let canvas = AgoraRtcVideoCanvas()
        canvas.uid = uid
        canvas.renderMode = .hidden
        canvas.view = view
        agoraKit?.setupRemoteVideo(canvas)
        #else
        // 未链接 AgoraRtcKit 时不向远端容器叠加调试文字，避免与底部操作栏或宫格昵称重叠
        view?.viewWithTag(placeholderTag)?.removeFromSuperview()
        #endif
    }

    #if !canImport(AgoraRtcKit)
    private let placeholderTag = 987_654

    /// 在未链接 AgoraRtcKit 时向视频容器底部渲染柔和的中文占位角标，不遮挡中央头像与昵称
    private func installPlaceholderBadge(in view: UIView?, text: String) {
        guard let view else { return }
        view.viewWithTag(placeholderTag)?.removeFromSuperview()
        let label = UILabel()
        label.tag = placeholderTag
        label.text = "  \(text)  "
        label.textColor = UIColor.white.withAlphaComponent(0.72)
        label.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textAlignment = .center
        label.numberOfLines = 1
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
            label.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -6),
        ])
    }
    #endif
}

#if canImport(AgoraRtcKit)
extension EMAgoraRtcAdapter: AgoraRtcEngineDelegate {
    nonisolated public func rtcEngine(_ engine: AgoraRtcEngineKit, tokenPrivilegeWillExpire token: String) {
        Task { @MainActor in
            self.onTokenWillExpire?()
        }
    }

    nonisolated public func rtcEngine(_ engine: AgoraRtcEngineKit, didJoinedOfUid uid: UInt, elapsed: Int) {
        Task { @MainActor in
            self.onRemoteUserJoined?(uid)
        }
    }

    nonisolated public func rtcEngine(_ engine: AgoraRtcEngineKit, didOfflineOfUid uid: UInt, reason: AgoraUserOfflineReason) {
        Task { @MainActor in
            self.onRemoteUserOffline?(uid)
        }
    }

    nonisolated public func rtcEngine(
        _ engine: AgoraRtcEngineKit,
        connectionChangedTo state: AgoraConnectionState,
        reason: AgoraConnectionChangedReason
    ) {
        let connected = (state == .connected)
        Task { @MainActor in
            self.onConnectionStateChanged?(connected)
        }
    }
}
#endif

// MARK: - 单元测试与模拟器用 Mock RTC 引擎

/// 供单元测试与模拟器联调使用的 Mock RTC 引擎，记录所有媒体控制轨迹并支持主动触发事件
@MainActor
public final class EMMockCallRtcEngine: EMCallRtcEngine {
    public struct JoinRecord: Equatable {
        public let appId: String
        public let channelName: String
        public let token: String
        public let uid: UInt
        public let mediaType: EMCallMediaType
    }

    public var onTokenWillExpire: (() -> Void)?
    public var onRemoteUserJoined: ((UInt) -> Void)?
    public var onRemoteUserOffline: ((UInt) -> Void)?
    public var onConnectionStateChanged: ((Bool) -> Void)?

    /// 历史进房调用记录
    public private(set) var joinedChannels: [JoinRecord] = []
    /// 历史 Token 续期记录
    public private(set) var renewedTokens: [String] = []
    /// 离开频道次数
    public private(set) var leaveCount: Int = 0
    /// 当前是否处于进房状态
    public private(set) var isInChannel: Bool = false
    /// 当前本地静音状态
    public private(set) var isAudioMuted: Bool = false
    /// 当前本地视频开关状态
    public private(set) var isVideoEnabled: Bool = false
    /// 当前扬声器免提状态
    public private(set) var isSpeakerphoneEnabled: Bool = false
    /// 切换摄像头次数
    public private(set) var cameraSwitchCount: Int = 0

    public init() {}

    public func joinChannel(
        appId: String,
        channelName: String,
        token: String,
        uid: UInt,
        mediaType: EMCallMediaType
    ) {
        joinedChannels.append(JoinRecord(appId: appId, channelName: channelName, token: token, uid: uid, mediaType: mediaType))
        isInChannel = true
        isVideoEnabled = (mediaType == .video)
        isSpeakerphoneEnabled = (mediaType == .video)
        onConnectionStateChanged?(true)
    }

    public func leaveChannel() {
        leaveCount += 1
        isInChannel = false
    }

    public func renewToken(_ token: String) {
        renewedTokens.append(token)
    }

    public func setMuteAudio(_ muted: Bool) {
        isAudioMuted = muted
    }

    public func setEnableVideo(_ enabled: Bool) {
        isVideoEnabled = enabled
    }

    public func setSpeakerphone(_ enabled: Bool) {
        isSpeakerphoneEnabled = enabled
    }

    public func switchCamera() {
        cameraSwitchCount += 1
    }

    public func setupLocalVideo(in view: UIView?) {}

    public func setupRemoteVideo(uid: UInt, in view: UIView?) {}

    /// 模拟声网触发 Token 临期事件
    public func simulateTokenWillExpire() {
        onTokenWillExpire?()
    }

    /// 模拟远端成员进房
    public func simulateRemoteUserJoined(uid: UInt) {
        onRemoteUserJoined?(uid)
    }

    /// 模拟远端成员掉线
    public func simulateRemoteUserOffline(uid: UInt) {
        onRemoteUserOffline?(uid)
    }
}
