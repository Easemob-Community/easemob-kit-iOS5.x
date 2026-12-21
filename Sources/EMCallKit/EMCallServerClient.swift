import Foundation

// MARK: - AppServer CallKit REST 客户端协议

/// AppServer CallKit REST 通信协议（抽象为协议便于单元测试注入 Mock 客户端）
public protocol EMCallServerClientProtocol: Sendable {
    /// 发起 1v1 或群组多人通话（POST /api/calls/invite）
    func invite(
        callType: EMCallType,
        mediaType: EMCallMediaType,
        calleeId: String?,
        groupId: String?,
        invitees: [String]?,
        deviceId: String?,
        requestId: String
    ) async throws -> EMCallInviteResponse

    /// 被叫上报已振铃（POST /api/calls/:callId/ring）
    func ring(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot

    /// 接听通话（POST /api/calls/:callId/accept）
    func accept(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse

    /// 拒绝通话（POST /api/calls/:callId/reject）
    func reject(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot

    /// 主叫取消呼叫（POST /api/calls/:callId/cancel）
    func cancel(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot

    /// 挂断或离开群通话（POST /api/calls/:callId/hangup）
    func hangup(callId: String, reason: String?, requestId: String) async throws -> EMCallSnapshot

    /// 群成员主动加入进行中的群通话（POST /api/calls/:callId/join）
    func joinGroupCall(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse

    /// 群通话中途继续拉人（POST /api/calls/:callId/invite-more）
    func inviteMore(callId: String, invitees: [String], requestId: String) async throws -> EMCallSnapshot

    /// 通话中心跳保活（POST /api/calls/:callId/heartbeat）
    func heartbeat(callId: String) async throws -> EMCallHeartbeatResponse

    /// 声网 RTC Token 临期续期（POST /api/calls/:callId/token/renew）
    func renewToken(callId: String) async throws -> EMCallRenewTokenResponse

    /// 查询单通通话权威快照（GET /api/calls/:callId）
    func getCallSnapshot(callId: String) async throws -> EMCallSnapshot

    /// 查询当前用户活跃通话及指定群组的进行中通话（GET /api/calls/active）
    func getActiveCalls(groupIds: [String]) async throws -> EMCallActiveCallsResponse

    /// 上报/刷新离线推送设备 Token（POST /api/push/devices）
    func registerPushDevice(
        deviceId: String,
        platform: String,
        apnsVoipToken: String?,
        fcmToken: String?,
        vendorToken: String?,
        vendorChannel: String?
    ) async throws -> EMCallPushDeviceRecord

    /// 解绑离线推送设备（DELETE /api/push/devices/:deviceId）
    func unregisterPushDevice(deviceId: String) async throws -> Bool
}

// MARK: - 基于 URLSession 的默认 AppServer 客户端实现

/// 对接 server-demo v1.1.0 的标准 CallKit HTTP 客户端
public final class EMCallServerClient: EMCallServerClientProtocol, @unchecked Sendable {
    private let baseURLProvider: @Sendable () -> String
    private let authTokenProvider: @Sendable () -> String?
    private let session: URLSession
    private let decoder: JSONDecoder

    /// 初始化 CallKit HTTP 客户端
    /// - Parameters:
    ///   - baseURLProvider: 返回 AppServer 根地址（如 `http://localhost:3000`）
    ///   - authTokenProvider: 返回当前登录用户的 Bearer JWT / sessionToken
    ///   - session: 自定义 URLSession，默认使用 `.shared`
    public init(
        baseURLProvider: @escaping @Sendable () -> String,
        authTokenProvider: @escaping @Sendable () -> String?,
        session: URLSession = .shared
    ) {
        self.baseURLProvider = baseURLProvider
        self.authTokenProvider = authTokenProvider
        self.session = session
        self.decoder = JSONDecoder()
    }

    public func invite(
        callType: EMCallType,
        mediaType: EMCallMediaType,
        calleeId: String?,
        groupId: String?,
        invitees: [String]?,
        deviceId: String?,
        requestId: String
    ) async throws -> EMCallInviteResponse {
        var body: [String: Any] = [
            "callType": callType.rawValue,
            "mediaType": mediaType.rawValue,
            "requestId": requestId,
        ]
        if let calleeId, !calleeId.isEmpty { body["calleeId"] = calleeId }
        if let groupId, !groupId.isEmpty { body["groupId"] = groupId }
        if let invitees, !invitees.isEmpty { body["invitees"] = invitees }
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        return try await request(method: "POST", path: "/api/calls/invite", body: body)
    }

    public func ring(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        var body: [String: Any] = ["requestId": requestId]
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        let res: EMCallSnapshotResponse = try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/ring",
            body: body
        )
        return res.call
    }

    public func accept(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse {
        var body: [String: Any] = ["requestId": requestId]
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        return try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/accept",
            body: body
        )
    }

    public func reject(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        var body: [String: Any] = ["requestId": requestId]
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        let res: EMCallSnapshotResponse = try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/reject",
            body: body
        )
        return res.call
    }

    public func cancel(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        var body: [String: Any] = ["requestId": requestId]
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        let res: EMCallSnapshotResponse = try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/cancel",
            body: body
        )
        return res.call
    }

    public func hangup(callId: String, reason: String?, requestId: String) async throws -> EMCallSnapshot {
        var body: [String: Any] = ["requestId": requestId]
        if let reason, !reason.isEmpty { body["reason"] = reason }
        let res: EMCallSnapshotResponse = try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/hangup",
            body: body
        )
        return res.call
    }

    public func joinGroupCall(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse {
        var body: [String: Any] = ["requestId": requestId]
        if let deviceId, !deviceId.isEmpty { body["deviceId"] = deviceId }
        return try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/join",
            body: body
        )
    }

    public func inviteMore(callId: String, invitees: [String], requestId: String) async throws -> EMCallSnapshot {
        let body: [String: Any] = [
            "invitees": invitees,
            "requestId": requestId,
        ]
        let res: EMCallSnapshotResponse = try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/invite-more",
            body: body
        )
        return res.call
    }

    public func heartbeat(callId: String) async throws -> EMCallHeartbeatResponse {
        try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/heartbeat",
            body: [:]
        )
    }

    public func renewToken(callId: String) async throws -> EMCallRenewTokenResponse {
        try await request(
            method: "POST",
            path: "/api/calls/\(encodePath(callId))/token/renew",
            body: [:]
        )
    }

    public func getCallSnapshot(callId: String) async throws -> EMCallSnapshot {
        let res: EMCallSnapshotResponse = try await request(
            method: "GET",
            path: "/api/calls/\(encodePath(callId))",
            body: nil
        )
        return res.call
    }

    public func getActiveCalls(groupIds: [String]) async throws -> EMCallActiveCallsResponse {
        let cleaned = groupIds.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var path = "/api/calls/active"
        if !cleaned.isEmpty {
            let joined = cleaned.joined(separator: ",")
            let encoded = joined.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? joined
            path += "?groupIds=\(encoded)"
        }
        return try await request(method: "GET", path: path, body: nil)
    }

    public func registerPushDevice(
        deviceId: String,
        platform: String,
        apnsVoipToken: String?,
        fcmToken: String?,
        vendorToken: String?,
        vendorChannel: String?
    ) async throws -> EMCallPushDeviceRecord {
        var body: [String: Any] = [
            "deviceId": deviceId,
            "platform": platform,
        ]
        if let apnsVoipToken, !apnsVoipToken.isEmpty { body["apnsVoipToken"] = apnsVoipToken }
        if let fcmToken, !fcmToken.isEmpty { body["fcmToken"] = fcmToken }
        if let vendorToken, !vendorToken.isEmpty { body["vendorToken"] = vendorToken }
        if let vendorChannel, !vendorChannel.isEmpty { body["vendorChannel"] = vendorChannel }
        let res: EMCallPushDeviceResponse = try await request(
            method: "POST",
            path: "/api/push/devices",
            body: body
        )
        return res.device
    }

    public func unregisterPushDevice(deviceId: String) async throws -> Bool {
        let res: EMCallDeletePushDeviceResponse = try await request(
            method: "DELETE",
            path: "/api/push/devices/\(encodePath(deviceId))",
            body: nil
        )
        return res.deleted
    }

    // MARK: - 内部请求封装

    private func encodePath(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? segment
    }

    private func request<T: Decodable>(method: String, path: String, body: [String: Any]?) async throws -> T {
        let base = baseURLProvider().trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !base.isEmpty, let url = URL(string: "\(base)\(path)") else {
            throw EMCallError.invalidRequest("无效的 AppServer 地址：\(base)\(path)")
        }
        guard let token = authTokenProvider(), !token.isEmpty else {
            throw EMCallError.unauthorized
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw EMCallError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw EMCallError.networkFailure("响应格式异常")
        }

        if !(200...299).contains(http.statusCode) {
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let code = (dict["code"] as? String) ?? "HTTP_\(http.statusCode)"
                let message = (dict["error"] as? String) ?? "服务端请求失败（HTTP \(http.statusCode)）"
                throw EMCallError.serverError(httpStatus: http.statusCode, code: code, message: message)
            }
            throw EMCallError.serverError(
                httpStatus: http.statusCode,
                code: "HTTP_\(http.statusCode)",
                message: "服务端请求失败（HTTP \(http.statusCode)）"
            )
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw EMCallError.networkFailure("响应解码失败：\(error.localizedDescription)")
        }
    }
}
