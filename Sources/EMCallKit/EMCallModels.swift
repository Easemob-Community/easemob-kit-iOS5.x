import Foundation

/// EMCallKit 独立音视频通话套件当前版本号（SemVer，从 0.1.0 起步）
public let EMCallKitVersion = "0.1.1"

/// 通话话单自定义消息事件名（与 server-demo 写入的 customEvent 保持六端统一）
public let EMCallRecordCustomEvent = "emkit_call_record"

// MARK: - 基础枚举

/// 通话类型：单聊 1v1 或群组多人
public enum EMCallType: String, Codable, Sendable, Equatable {
    case single
    case group
}

/// 媒体类型：语音或视频
public enum EMCallMediaType: String, Codable, Sendable, Equatable {
    case audio
    case video

    /// 中文展示名称
    public var displayName: String {
        switch self {
        case .audio: return "语音通话"
        case .video: return "视频通话"
        }
    }
}

/// 房间级状态（与 AppServer 权威状态机完全对齐）
public enum EMCallSessionStatus: String, Codable, Sendable, Equatable {
    case inviting = "INVITING"
    case ringing = "RINGING"
    case connected = "CONNECTED"
    case reconnecting = "RECONNECTING"
    case active = "ACTIVE"
    case ended = "ENDED"
    case cancelled = "CANCELLED"
    case rejected = "REJECTED"
    case timeout = "TIMEOUT"
    case busy = "BUSY"

    /// 是否处于未结束的活跃状态
    public var isActive: Bool {
        switch self {
        case .inviting, .ringing, .connected, .reconnecting, .active:
            return true
        case .ended, .cancelled, .rejected, .timeout, .busy:
            return false
        }
    }

    /// 是否已进入终态
    public var isTerminal: Bool {
        !isActive
    }
}

/// 成员级状态（与 AppServer 权威状态机完全对齐）
public enum EMCallParticipantStatus: String, Codable, Sendable, Equatable {
    case invited = "INVITED"
    case ringing = "RINGING"
    case joined = "JOINED"
    case reconnecting = "RECONNECTING"
    case left = "LEFT"
    case rejected = "REJECTED"
    case timeout = "TIMEOUT"
    case dropped = "DROPPED"
    case busy = "BUSY"

    /// 是否占用通话资源（处于振铃或在房状态）
    public var isBusy: Bool {
        switch self {
        case .invited, .ringing, .joined, .reconnecting:
            return true
        case .left, .rejected, .timeout, .dropped, .busy:
            return false
        }
    }

    /// 是否已在房或断线宽限期中
    public var isInRoom: Bool {
        self == .joined || self == .reconnecting
    }

    /// 中文状态文案（供群聊宫格角标展示）
    public var displayLabel: String {
        switch self {
        case .invited: return "呼叫中"
        case .ringing: return "振铃中"
        case .joined: return "通话中"
        case .reconnecting: return "重连中"
        case .left: return "已离开"
        case .rejected: return "已拒绝"
        case .timeout: return "未接听"
        case .dropped: return "已掉线"
        case .busy: return "忙线"
        }
    }
}

/// 环信 CMD 穿透信令 Action 常量（与 server-demo 完全对齐）
public enum EMCallSignalAction: String, Sendable {
    case invite = "emkit.call.invite"
    case ringing = "emkit.call.ringing"
    case accepted = "emkit.call.accepted"
    case handledOnOtherDevice = "emkit.call.handled_on_other_device"
    case rejected = "emkit.call.rejected"
    case participantRejected = "emkit.call.participant_rejected"
    case cancelled = "emkit.call.cancelled"
    case ended = "emkit.call.ended"
    case timeout = "emkit.call.timeout"
    case participantLeft = "emkit.call.participant_left"
    case participantJoined = "emkit.call.participant_joined"
    case reconnecting = "emkit.call.reconnecting"
    case reconnected = "emkit.call.reconnected"
    case participantDropped = "emkit.call.participant_dropped"
}

// MARK: - 服务端权威快照与接口模型

/// 声网 RTC 接入凭证
public struct EMCallRtcCredentials: Codable, Sendable, Equatable {
    /// 声网 App ID
    public let appId: String
    /// RTC 频道名
    public let channelName: String
    /// 当前用户在频道中的唯一整型 UID
    public let rtcUid: Int
    /// 短期有效的 RTC Token
    public let rtcToken: String
    /// Token 有效期（秒）
    public let expiresIn: Int

    public init(appId: String, channelName: String, rtcUid: Int, rtcToken: String, expiresIn: Int) {
        self.appId = appId
        self.channelName = channelName
        self.rtcUid = rtcUid
        self.rtcToken = rtcToken
        self.expiresIn = expiresIn
    }
}

/// 成员状态快照
public struct EMCallParticipantSnapshot: Codable, Sendable, Equatable {
    public let userId: String
    public let rtcUid: Int
    public let status: EMCallParticipantStatus
    public let deviceId: String
    public let joinedAt: Int64?
    public let leftAt: Int64?
    public let lastHeartbeatAt: Int64?
    public let reconnectDeadlineAt: Int64?

    public init(
        userId: String,
        rtcUid: Int,
        status: EMCallParticipantStatus,
        deviceId: String = "",
        joinedAt: Int64? = nil,
        leftAt: Int64? = nil,
        lastHeartbeatAt: Int64? = nil,
        reconnectDeadlineAt: Int64? = nil
    ) {
        self.userId = userId
        self.rtcUid = rtcUid
        self.status = status
        self.deviceId = deviceId
        self.joinedAt = joinedAt
        self.leftAt = leftAt
        self.lastHeartbeatAt = lastHeartbeatAt
        self.reconnectDeadlineAt = reconnectDeadlineAt
    }
}

/// 通话房间权威快照
public struct EMCallSnapshot: Codable, Sendable, Equatable {
    public let callId: String
    public let callType: EMCallType
    public let mediaType: EMCallMediaType
    public let conversationId: String
    public let channelName: String
    public let initiatorId: String
    public let status: EMCallSessionStatus
    public let endReason: String
    public let stateVersion: Int
    public let createdAt: Int64
    public let connectedAt: Int64?
    public let endedAt: Int64?
    public let durationSec: Int
    public let participants: [EMCallParticipantSnapshot]

    public init(
        callId: String,
        callType: EMCallType,
        mediaType: EMCallMediaType,
        conversationId: String,
        channelName: String,
        initiatorId: String,
        status: EMCallSessionStatus,
        endReason: String = "",
        stateVersion: Int,
        createdAt: Int64 = 0,
        connectedAt: Int64? = nil,
        endedAt: Int64? = nil,
        durationSec: Int = 0,
        participants: [EMCallParticipantSnapshot] = []
    ) {
        self.callId = callId
        self.callType = callType
        self.mediaType = mediaType
        self.conversationId = conversationId
        self.channelName = channelName
        self.initiatorId = initiatorId
        self.status = status
        self.endReason = endReason
        self.stateVersion = stateVersion
        self.createdAt = createdAt
        self.connectedAt = connectedAt
        self.endedAt = endedAt
        self.durationSec = durationSec
        self.participants = participants
    }

    /// 查找指定成员快照
    public func participant(for userId: String) -> EMCallParticipantSnapshot? {
        participants.first { $0.userId == userId }
    }

    /// 1v1 场景下查找对端成员 userId
    public func peerUserId(currentUserId: String) -> String? {
        if let peer = participants.first(where: { $0.userId != currentUserId }) {
            return peer.userId
        }
        return initiatorId != currentUserId ? initiatorId : nil
    }

    /// 当前在房成员列表（JOINED 或 RECONNECTING）
    public var inRoomParticipants: [EMCallParticipantSnapshot] {
        participants.filter { $0.status.isInRoom }
    }
}

// MARK: - REST API 响应模型

/// POST /api/calls/invite 响应
public struct EMCallInviteResponse: Codable, Sendable, Equatable {
    public let busy: Bool?
    public let call: EMCallSnapshot
    public let rtc: EMCallRtcCredentials?

    public init(busy: Bool? = nil, call: EMCallSnapshot, rtc: EMCallRtcCredentials? = nil) {
        self.busy = busy
        self.call = call
        self.rtc = rtc
    }
}

/// POST /api/calls/:callId/accept 与 /join 响应
public struct EMCallAcceptResponse: Codable, Sendable, Equatable {
    public let call: EMCallSnapshot
    public let rtc: EMCallRtcCredentials

    public init(call: EMCallSnapshot, rtc: EMCallRtcCredentials) {
        self.call = call
        self.rtc = rtc
    }
}

/// 返回单个通话快照的通用响应（ring / reject / cancel / hangup / invite-more / GET /:callId）
public struct EMCallSnapshotResponse: Codable, Sendable, Equatable {
    public let call: EMCallSnapshot

    public init(call: EMCallSnapshot) {
        self.call = call
    }
}

/// POST /api/calls/:callId/heartbeat 响应
public struct EMCallHeartbeatResponse: Codable, Sendable, Equatable {
    public let call: EMCallSnapshot
    public let recovered: Bool

    public init(call: EMCallSnapshot, recovered: Bool) {
        self.call = call
        self.recovered = recovered
    }
}

/// POST /api/calls/:callId/token/renew 响应
public struct EMCallRenewTokenResponse: Codable, Sendable, Equatable {
    public let rtc: EMCallRtcCredentials

    public init(rtc: EMCallRtcCredentials) {
        self.rtc = rtc
    }
}

/// GET /api/calls/active 响应
public struct EMCallActiveCallsResponse: Codable, Sendable, Equatable {
    public let myActiveCall: EMCallSnapshot?
    public let myActiveRtc: EMCallRtcCredentials?
    public let groupActiveCalls: [EMCallSnapshot]

    public init(
        myActiveCall: EMCallSnapshot? = nil,
        myActiveRtc: EMCallRtcCredentials? = nil,
        groupActiveCalls: [EMCallSnapshot] = []
    ) {
        self.myActiveCall = myActiveCall
        self.myActiveRtc = myActiveRtc
        self.groupActiveCalls = groupActiveCalls
    }
}

/// 离线推送设备记录（POST /api/push/devices）
public struct EMCallPushDeviceRecord: Codable, Sendable, Equatable {
    public let userId: String
    public let deviceId: String
    public let platform: String
    public let apnsVoipToken: String
    public let fcmToken: String
    public let vendorToken: String
    public let vendorChannel: String
    public let updatedAt: Int64

    public init(
        userId: String,
        deviceId: String,
        platform: String,
        apnsVoipToken: String = "",
        fcmToken: String = "",
        vendorToken: String = "",
        vendorChannel: String = "",
        updatedAt: Int64 = 0
    ) {
        self.userId = userId
        self.deviceId = deviceId
        self.platform = platform
        self.apnsVoipToken = apnsVoipToken
        self.fcmToken = fcmToken
        self.vendorToken = vendorToken
        self.vendorChannel = vendorChannel
        self.updatedAt = updatedAt
    }
}

/// POST /api/push/devices 响应包装
public struct EMCallPushDeviceResponse: Codable, Sendable, Equatable {
    public let device: EMCallPushDeviceRecord

    public init(device: EMCallPushDeviceRecord) {
        self.device = device
    }
}

/// DELETE /api/push/devices/:deviceId 响应包装
public struct EMCallDeletePushDeviceResponse: Codable, Sendable, Equatable {
    public let deleted: Bool

    public init(deleted: Bool) {
        self.deleted = deleted
    }
}

// MARK: - 通话话单与用户资料模型

/// 话单自定义消息（customEvent = "emkit_call_record"）结构化载荷
public struct EMCallRecordPayload: Sendable, Equatable {
    public let callId: String
    public let callType: EMCallType
    public let mediaType: EMCallMediaType
    public let status: EMCallSessionStatus
    public let endReason: String
    public let durationSec: Int
    public let summaryText: String

    public init(
        callId: String,
        callType: EMCallType,
        mediaType: EMCallMediaType,
        status: EMCallSessionStatus,
        endReason: String = "",
        durationSec: Int = 0,
        summaryText: String
    ) {
        self.callId = callId
        self.callType = callType
        self.mediaType = mediaType
        self.status = status
        self.endReason = endReason
        self.durationSec = durationSec
        self.summaryText = summaryText
    }

    /// 从环信自定义消息的 customExt 字典解析话单载荷
    public init?(customExt: [String: String]) {
        guard let callId = customExt["callId"], !callId.isEmpty else {
            return nil
        }
        let callType = EMCallType(rawValue: customExt["callType"] ?? "single") ?? .single
        let mediaType = EMCallMediaType(rawValue: customExt["mediaType"] ?? "audio") ?? .audio
        let status = EMCallSessionStatus(rawValue: customExt["status"] ?? "ENDED") ?? .ended
        let endReason = customExt["endReason"] ?? ""
        let durationSec = Int(customExt["durationSec"] ?? "0") ?? 0
        let summaryText = customExt["summaryText"] ?? mediaType.displayName
        self.init(
            callId: callId,
            callType: callType,
            mediaType: mediaType,
            status: status,
            endReason: endReason,
            durationSec: durationSec,
            summaryText: summaryText
        )
    }
}

/// 独立的用户资料模型（零 EMKit 依赖，由宿主按需提供头像与昵称）
public struct EMCallUserProfile: Sendable, Equatable {
    public let userId: String
    public let nickname: String
    public let avatarUrl: String?

    public init(userId: String, nickname: String, avatarUrl: String? = nil) {
        self.userId = userId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
    }
}

// MARK: - 错误定义与通知名

/// EMCallKit 统一错误类型
public enum EMCallError: LocalizedError, Sendable, Equatable {
    /// 尚未配置 EMCallManager
    case notConfigured
    /// 未登录或缺少鉴权 Token
    case unauthorized
    /// 请求参数或 URL 无效
    case invalidRequest(String)
    /// AppServer 返回的业务错误（含 HTTP 状态码、服务端 code 与文案）
    case serverError(httpStatus: Int, code: String, message: String)
    /// 网络通信失败
    case networkFailure(String)
    /// 对方正忙
    case peerBusy
    /// 当前已在通话中
    case alreadyInCall

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "EMCallKit 尚未完成初始化配置"
        case .unauthorized:
            return "未登录或缺少 AppServer 鉴权凭证"
        case .invalidRequest(let msg):
            return msg
        case .serverError(_, _, let message):
            return message
        case .networkFailure(let msg):
            return "网络请求失败：\(msg)"
        case .peerBusy:
            return "对方正在通话中，请稍后再拨"
        case .alreadyInCall:
            return "当前已有进行中的通话"
        }
    }
}

/// EMCallKit 通知中心事件常量
public enum EMCallNotifications {
    /// 当前活跃通话状态变更（userInfo 可选携带 "callId"）
    public static let stateDidChange = Notification.Name("EMCallKit.stateDidChange")
    /// 群聊进行中通话横幅变更（userInfo 可选携带 "groupId"）
    public static let groupBannerDidChange = Notification.Name("EMCallKit.groupBannerDidChange")
    /// 通话提示消息（如占线、弱网、重连成功，userInfo 携带 "message": String）
    public static let toastMessage = Notification.Name("EMCallKit.toastMessage")
}
