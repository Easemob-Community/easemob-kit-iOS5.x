import XCTest
@testable import EMCallKit

// MARK: - 内存 Mock AppServer 客户端（覆盖全部 CallKit REST 接口）

private final class MockCallServerClient: EMCallServerClientProtocol, @unchecked Sendable {
    let lock = NSLock()

    var recordedRequestIds: [String: [String]] = [:]
    var inviteHandler: ((EMCallType, EMCallMediaType, String?, String?, [String]?, String?, String) async throws -> EMCallInviteResponse)?
    var ringHandler: ((String, String?, String) async throws -> EMCallSnapshot)?
    var acceptHandler: ((String, String?, String) async throws -> EMCallAcceptResponse)?
    var rejectHandler: ((String, String?, String) async throws -> EMCallSnapshot)?
    var cancelHandler: ((String, String?, String) async throws -> EMCallSnapshot)?
    var hangupHandler: ((String, String?, String) async throws -> EMCallSnapshot)?
    var joinHandler: ((String, String?, String) async throws -> EMCallAcceptResponse)?
    var inviteMoreHandler: ((String, [String], String) async throws -> EMCallSnapshot)?
    var heartbeatHandler: ((String) async throws -> EMCallHeartbeatResponse)?
    var renewTokenHandler: ((String) async throws -> EMCallRenewTokenResponse)?
    var getSnapshotHandler: ((String) async throws -> EMCallSnapshot)?
    var getActiveCallsHandler: (([String]) async throws -> EMCallActiveCallsResponse)?

    var registeredPushTokens: [String] = []
    var unregisteredDeviceIds: [String] = []
    var heartbeatCallCount: Int = 0
    var renewTokenCallCount: Int = 0

    private func record(endpoint: String, requestId: String) {
        lock.withLock {
            var arr = recordedRequestIds[endpoint] ?? []
            arr.append(requestId)
            recordedRequestIds[endpoint] = arr
        }
    }

    func invite(
        callType: EMCallType,
        mediaType: EMCallMediaType,
        calleeId: String?,
        groupId: String?,
        invitees: [String]?,
        deviceId: String?,
        requestId: String
    ) async throws -> EMCallInviteResponse {
        record(endpoint: "invite", requestId: requestId)
        if let h = inviteHandler {
            return try await h(callType, mediaType, calleeId, groupId, invitees, deviceId, requestId)
        }
        fatalError("未配置 inviteHandler")
    }

    func ring(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        record(endpoint: "ring", requestId: requestId)
        if let h = ringHandler {
            return try await h(callId, deviceId, requestId)
        }
        return EMCallSnapshot(
            callId: callId,
            callType: .single,
            mediaType: .audio,
            conversationId: "conv",
            channelName: "ch-\(callId)",
            initiatorId: "alice",
            status: .ringing,
            stateVersion: 2
        )
    }

    func accept(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse {
        record(endpoint: "accept", requestId: requestId)
        if let h = acceptHandler {
            return try await h(callId, deviceId, requestId)
        }
        fatalError("未配置 acceptHandler")
    }

    func reject(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        record(endpoint: "reject", requestId: requestId)
        if let h = rejectHandler {
            return try await h(callId, deviceId, requestId)
        }
        fatalError("未配置 rejectHandler")
    }

    func cancel(callId: String, deviceId: String?, requestId: String) async throws -> EMCallSnapshot {
        record(endpoint: "cancel", requestId: requestId)
        if let h = cancelHandler {
            return try await h(callId, deviceId, requestId)
        }
        fatalError("未配置 cancelHandler")
    }

    func hangup(callId: String, reason: String?, requestId: String) async throws -> EMCallSnapshot {
        record(endpoint: "hangup", requestId: requestId)
        if let h = hangupHandler {
            return try await h(callId, reason, requestId)
        }
        fatalError("未配置 hangupHandler")
    }

    func joinGroupCall(callId: String, deviceId: String?, requestId: String) async throws -> EMCallAcceptResponse {
        record(endpoint: "join", requestId: requestId)
        if let h = joinHandler {
            return try await h(callId, deviceId, requestId)
        }
        fatalError("未配置 joinHandler")
    }

    func inviteMore(callId: String, invitees: [String], requestId: String) async throws -> EMCallSnapshot {
        record(endpoint: "inviteMore", requestId: requestId)
        if let h = inviteMoreHandler {
            return try await h(callId, invitees, requestId)
        }
        fatalError("未配置 inviteMoreHandler")
    }

    func heartbeat(callId: String) async throws -> EMCallHeartbeatResponse {
        lock.withLock { heartbeatCallCount += 1 }
        if let h = heartbeatHandler {
            return try await h(callId)
        }
        return EMCallHeartbeatResponse(
            call: EMCallSnapshot(
                callId: callId,
                callType: .single,
                mediaType: .audio,
                conversationId: "alice:bob",
                channelName: "ch-\(callId)",
                initiatorId: "alice",
                status: .connected,
                stateVersion: 5
            ),
            recovered: false
        )
    }

    func renewToken(callId: String) async throws -> EMCallRenewTokenResponse {
        lock.withLock { renewTokenCallCount += 1 }
        if let h = renewTokenHandler {
            return try await h(callId)
        }
        return EMCallRenewTokenResponse(
            rtc: EMCallRtcCredentials(
                appId: "app-id",
                channelName: "ch-\(callId)",
                rtcUid: 1001,
                rtcToken: "renewed-token-xyz",
                expiresIn: 3600
            )
        )
    }

    func getCallSnapshot(callId: String) async throws -> EMCallSnapshot {
        if let h = getSnapshotHandler {
            return try await h(callId)
        }
        throw EMCallError.serverError(httpStatus: 404, code: "CALL_NOT_FOUND", message: "通话不存在")
    }

    func getActiveCalls(groupIds: [String]) async throws -> EMCallActiveCallsResponse {
        if let h = getActiveCallsHandler {
            return try await h(groupIds)
        }
        return EMCallActiveCallsResponse()
    }

    func registerPushDevice(
        deviceId: String,
        platform: String,
        apnsVoipToken: String?,
        fcmToken: String?,
        vendorToken: String?,
        vendorChannel: String?
    ) async throws -> EMCallPushDeviceRecord {
        if let token = apnsVoipToken {
            lock.withLock { registeredPushTokens.append(token) }
        }
        return EMCallPushDeviceRecord(
            userId: "alice",
            deviceId: deviceId,
            platform: platform,
            apnsVoipToken: apnsVoipToken ?? ""
        )
    }

    func unregisterPushDevice(deviceId: String) async throws -> Bool {
        lock.withLock { unregisteredDeviceIds.append(deviceId) }
        return true
    }
}

// MARK: - EMCallKit 全场景单元测试

@MainActor
final class EMCallKitTests: XCTestCase {

    private func makeManager(
        userId: String = "alice",
        deviceId: String = "ios-dev-1",
        heartbeatInterval: TimeInterval = 60.0
    ) -> (EMCallManager, MockCallServerClient, EMMockCallRtcEngine) {
        let server = MockCallServerClient()
        let rtc = EMMockCallRtcEngine()
        let manager = EMCallManager(
            rtcEngine: rtc,
            serverClient: server,
            observeAppLifecycle: false
        )
        let config = EMCallConfiguration(
            serverBaseURLProvider: { "http://localhost:3000" },
            authTokenProvider: { "jwt-token-test" },
            currentUserIdProvider: { userId },
            deviceId: deviceId,
            heartbeatIntervalSeconds: heartbeatInterval,
            autoPresentUI: false
        )
        manager.configure(config, rtcEngine: rtc, serverClient: server)
        return (manager, server, rtc)
    }

    // MARK: 1. 1v1 完整状态机（发起 -> 振铃 -> 接听 -> 媒体控制 -> 挂断）与 requestId 幂等键

    func testSingleCallFullLifecycleAndIdempotency() async throws {
        let (manager, server, rtc) = makeManager(userId: "alice", deviceId: "ios-alice-1")

        let rtcCred = EMCallRtcCredentials(
            appId: "agora-app",
            channelName: "call_c1",
            rtcUid: 101,
            rtcToken: "token-alice",
            expiresIn: 3600
        )
        let invitingSnap = EMCallSnapshot(
            callId: "c1",
            callType: .single,
            mediaType: .video,
            conversationId: "alice:bob",
            channelName: "call_c1",
            initiatorId: "alice",
            status: .inviting,
            stateVersion: 1,
            participants: [
                EMCallParticipantSnapshot(userId: "alice", rtcUid: 101, status: .joined, deviceId: "ios-alice-1"),
                EMCallParticipantSnapshot(userId: "bob", rtcUid: 102, status: .invited),
            ]
        )
        server.inviteHandler = { _, _, _, _, _, _, _ in
            EMCallInviteResponse(busy: false, call: invitingSnap, rtc: rtcCred)
        }
        server.hangupHandler = { callId, _, _ in
            EMCallSnapshot(
                callId: callId,
                callType: .single,
                mediaType: .video,
                conversationId: "alice:bob",
                channelName: "call_c1",
                initiatorId: "alice",
                status: .ended,
                endReason: "normal",
                stateVersion: 4
            )
        }

        // 1. 发起 1v1 视频通话
        let started = try await manager.startSingleCall(calleeId: "bob", mediaType: .video)
        XCTAssertEqual(started.callId, "c1")
        XCTAssertEqual(manager.activeCall?.status, .inviting)
        XCTAssertEqual(rtc.joinedChannels.count, 1)
        XCTAssertEqual(rtc.joinedChannels.first?.channelName, "call_c1")
        XCTAssertEqual(server.recordedRequestIds["invite"]?.count, 1)
        XCTAssertFalse(server.recordedRequestIds["invite"]?.first?.isEmpty ?? true)

        // 2. 收到被叫振铃 CMD (version=2)
        let handledRing = manager.handleCmdSignal(
            action: EMCallSignalAction.ringing.rawValue,
            ext: ["callId": "c1", "stateVersion": 2]
        )
        XCTAssertTrue(handledRing)
        XCTAssertEqual(manager.activeCall?.status, .ringing)

        // 3. 收到被叫接听 CMD (version=3)
        manager.handleCmdSignal(
            action: EMCallSignalAction.accepted.rawValue,
            ext: ["callId": "c1", "userId": "bob", "rtcUid": 102, "stateVersion": 3]
        )
        XCTAssertEqual(manager.activeCall?.status, .connected)

        // 4. 验证媒体控制
        manager.toggleMuteAudio()
        XCTAssertTrue(rtc.isAudioMuted)
        manager.toggleVideo()
        XCTAssertFalse(rtc.isVideoEnabled)
        manager.switchCamera()
        XCTAssertEqual(rtc.cameraSwitchCount, 1)

        // 5. 主动挂断
        let ended = try await manager.hangupCall(callId: "c1")
        XCTAssertEqual(ended.status, .ended)
        XCTAssertNil(manager.activeCall)
        XCTAssertEqual(rtc.leaveCount, 1)
        XCTAssertEqual(server.recordedRequestIds["hangup"]?.count, 1)
    }

    // MARK: 2. 1v1 被叫占线拦截

    func testSingleCallPeerBusy() async {
        let (manager, server, rtc) = makeManager(userId: "alice")
        server.inviteHandler = { _, _, _, _, _, _, _ in
            let busySnap = EMCallSnapshot(
                callId: "c-busy",
                callType: .single,
                mediaType: .audio,
                conversationId: "alice:bob",
                channelName: "call_busy",
                initiatorId: "alice",
                status: .busy,
                stateVersion: 1
            )
            return EMCallInviteResponse(busy: true, call: busySnap, rtc: nil)
        }

        do {
            _ = try await manager.startSingleCall(calleeId: "bob", mediaType: .audio)
            XCTFail("对方占线时应当抛出 EMCallError.peerBusy")
        } catch let error as EMCallError {
            XCTAssertEqual(error, .peerBusy)
        } catch {
            XCTFail("非预期错误：\(error)")
        }
        XCTAssertNil(manager.activeCall)
        XCTAssertTrue(rtc.joinedChannels.isEmpty)
    }

    // MARK: 3. 多端协同停铃（emkit.call.handled_on_other_device）

    func testMultiDeviceStopRingingOnHandledByOtherDevice() async throws {
        let (manager, _, rtc) = makeManager(userId: "bob", deviceId: "ios-bob-device-2")

        // 本机收到来电邀请 CMD (version=1)
        manager.handleCmdSignal(
            action: EMCallSignalAction.invite.rawValue,
            ext: [
                "callId": "c-multi",
                "callType": "single",
                "mediaType": "audio",
                "conversationId": "alice:bob",
                "channelName": "ch_multi",
                "initiatorId": "alice",
                "stateVersion": 1,
            ]
        )
        XCTAssertEqual(manager.activeCall?.callId, "c-multi")

        // 若是本设备自身触发的 handled_on_other_device，不应误清
        manager.handleCmdSignal(
            action: EMCallSignalAction.handledOnOtherDevice.rawValue,
            ext: [
                "callId": "c-multi",
                "handledAction": "accept",
                "handledByDeviceId": "ios-bob-device-2",
                "stateVersion": 2,
            ]
        )
        XCTAssertNotNil(manager.activeCall)

        // 若由另一台设备（ios-bob-device-1）接听，本机应立即停铃并清除通话状态
        manager.handleCmdSignal(
            action: EMCallSignalAction.handledOnOtherDevice.rawValue,
            ext: [
                "callId": "c-multi",
                "handledAction": "accept",
                "handledByDeviceId": "ios-bob-device-1",
                "stateVersion": 3,
            ]
        )
        XCTAssertNil(manager.activeCall)
        XCTAssertFalse(rtc.isInChannel)
    }

    // MARK: 4. 群组多人通话（发起 -> 群横幅 -> 中途拉人 -> 主动加入 -> 个人离开 -> 房间结束清横幅）

    func testGroupCallBannerInviteMoreJoinAndLeave() async throws {
        let (manager, server, rtc) = makeManager(userId: "alice", deviceId: "ios-alice")

        let groupSnapV1 = EMCallSnapshot(
            callId: "g-call-1",
            callType: .group,
            mediaType: .video,
            conversationId: "group-100",
            channelName: "ch_group_100",
            initiatorId: "alice",
            status: .active,
            stateVersion: 1,
            participants: [
                EMCallParticipantSnapshot(userId: "alice", rtcUid: 1, status: .joined),
                EMCallParticipantSnapshot(userId: "bob", rtcUid: 2, status: .invited),
            ]
        )
        let rtcCred = EMCallRtcCredentials(
            appId: "agora-app",
            channelName: "ch_group_100",
            rtcUid: 1,
            rtcToken: "tok-g-1",
            expiresIn: 3600
        )

        server.inviteHandler = { _, _, _, _, _, _, _ in
            EMCallInviteResponse(call: groupSnapV1, rtc: rtcCred)
        }
        server.inviteMoreHandler = { callId, invitees, _ in
            EMCallSnapshot(
                callId: callId,
                callType: .group,
                mediaType: .video,
                conversationId: "group-100",
                channelName: "ch_group_100",
                initiatorId: "alice",
                status: .active,
                stateVersion: 2,
                participants: groupSnapV1.participants + invitees.map {
                    EMCallParticipantSnapshot(userId: $0, rtcUid: 3, status: .invited)
                }
            )
        }
        server.hangupHandler = { callId, _, _ in
            // 仅自己离开，群房间仍保持 ACTIVE
            EMCallSnapshot(
                callId: callId,
                callType: .group,
                mediaType: .video,
                conversationId: "group-100",
                channelName: "ch_group_100",
                initiatorId: "alice",
                status: .active,
                stateVersion: 4,
                participants: [
                    EMCallParticipantSnapshot(userId: "alice", rtcUid: 1, status: .left),
                    EMCallParticipantSnapshot(userId: "bob", rtcUid: 2, status: .joined),
                    EMCallParticipantSnapshot(userId: "charlie", rtcUid: 3, status: .joined),
                ]
            )
        }
        server.joinHandler = { callId, _, _ in
            EMCallAcceptResponse(
                call: EMCallSnapshot(
                    callId: callId,
                    callType: .group,
                    mediaType: .video,
                    conversationId: "group-100",
                    channelName: "ch_group_100",
                    initiatorId: "alice",
                    status: .active,
                    stateVersion: 5,
                    participants: [
                        EMCallParticipantSnapshot(userId: "alice", rtcUid: 1, status: .joined),
                        EMCallParticipantSnapshot(userId: "bob", rtcUid: 2, status: .joined),
                        EMCallParticipantSnapshot(userId: "charlie", rtcUid: 3, status: .joined),
                    ]
                ),
                rtc: rtcCred
            )
        }

        // 发起群通话 -> 群横幅自动生效
        _ = try await manager.startGroupCall(groupId: "group-100", invitees: ["bob"], mediaType: .video)
        XCTAssertEqual(manager.groupActiveCalls["group-100"]?.callId, "g-call-1")
        XCTAssertEqual(rtc.joinedChannels.count, 1)

        // 中途拉人 charlie
        let afterInviteMore = try await manager.inviteMore(callId: "g-call-1", invitees: ["charlie"])
        XCTAssertEqual(afterInviteMore.participants.count, 3)

        // 个人离开 -> 本地退出通话，但群横幅仍在（因房间仍 ACTIVE）
        _ = try await manager.hangupCall(callId: "g-call-1")
        XCTAssertNil(manager.activeCall)
        XCTAssertEqual(rtc.leaveCount, 1)
        XCTAssertNotNil(manager.groupActiveCalls["group-100"])

        // 从群横幅重新主动加入
        _ = try await manager.joinGroupCall(callId: "g-call-1")
        XCTAssertEqual(manager.activeCall?.callId, "g-call-1")
        XCTAssertEqual(rtc.joinedChannels.count, 2)

        // 房间收到 ENDED 广播 -> 清理通话并撤下群横幅
        manager.handleCmdSignal(
            action: EMCallSignalAction.ended.rawValue,
            ext: [
                "callId": "g-call-1",
                "conversationId": "group-100",
                "stateVersion": 6,
                "endReason": "normal",
            ]
        )
        XCTAssertNil(manager.activeCall)
        XCTAssertNil(manager.groupActiveCalls["group-100"])
    }

    // MARK: 5. 弱网 stateVersion 严格单调递增过滤乱序包

    func testStateVersionStrictMonotonicFiltering() async throws {
        let (manager, server, _) = makeManager(userId: "alice")
        let snapV5 = EMCallSnapshot(
            callId: "c-ver",
            callType: .single,
            mediaType: .audio,
            conversationId: "alice:bob",
            channelName: "ch_ver",
            initiatorId: "alice",
            status: .connected,
            stateVersion: 5
        )
        server.inviteHandler = { _, _, _, _, _, _, _ in
            EMCallInviteResponse(call: snapV5, rtc: nil)
        }

        _ = try await manager.startSingleCall(calleeId: "bob", mediaType: .audio)
        XCTAssertEqual(manager.activeCall?.stateVersion, 5)
        XCTAssertEqual(manager.activeCall?.status, .connected)

        // 延迟到达的旧包 version=3（ringing）与同版本 version=5（ended）均必须被严格丢弃
        manager.handleCmdSignal(
            action: EMCallSignalAction.ringing.rawValue,
            ext: ["callId": "c-ver", "stateVersion": 3]
        )
        XCTAssertEqual(manager.activeCall?.status, .connected)

        manager.handleCmdSignal(
            action: EMCallSignalAction.ended.rawValue,
            ext: ["callId": "c-ver", "stateVersion": 5]
        )
        XCTAssertNotNil(manager.activeCall)
        XCTAssertEqual(manager.activeCall?.status, .connected)

        // 更高版本 version=6（reconnecting）正常生效
        manager.handleCmdSignal(
            action: EMCallSignalAction.reconnecting.rawValue,
            ext: ["callId": "c-ver", "stateVersion": 6]
        )
        XCTAssertEqual(manager.activeCall?.status, .reconnecting)
        XCTAssertTrue(manager.isReconnecting)

        // 更高版本 version=7（reconnected）恢复通话
        manager.handleCmdSignal(
            action: EMCallSignalAction.reconnected.rawValue,
            ext: ["callId": "c-ver", "stateVersion": 7]
        )
        XCTAssertEqual(manager.activeCall?.status, .connected)
        XCTAssertFalse(manager.isReconnecting)
    }

    // MARK: 6. 切前台 / IM 重连快照对齐（恢复宽限期内通话 & 清理幽灵通话）

    func testSyncActiveCallsRestoresGracePeriodCallAndCleansGhostCall() async {
        let (manager, server, rtc) = makeManager(userId: "alice")

        // 场景 A：宽限期内重连恢复，服务端下发 myActiveCall + 新 myActiveRtc + 群横幅
        let recoveredCall = EMCallSnapshot(
            callId: "c-recover",
            callType: .single,
            mediaType: .video,
            conversationId: "alice:bob",
            channelName: "ch_recover",
            initiatorId: "alice",
            status: .reconnecting,
            stateVersion: 8,
            participants: [
                EMCallParticipantSnapshot(userId: "alice", rtcUid: 11, status: .reconnecting),
                EMCallParticipantSnapshot(userId: "bob", rtcUid: 22, status: .joined),
            ]
        )
        let recoveredRtc = EMCallRtcCredentials(
            appId: "agora-app",
            channelName: "ch_recover",
            rtcUid: 11,
            rtcToken: "fresh-recover-token",
            expiresIn: 3600
        )
        let groupBanner = EMCallSnapshot(
            callId: "g-banner-1",
            callType: .group,
            mediaType: .audio,
            conversationId: "grp-9",
            channelName: "ch_grp_9",
            initiatorId: "bob",
            status: .active,
            stateVersion: 2
        )
        server.getActiveCallsHandler = { _ in
            EMCallActiveCallsResponse(
                myActiveCall: recoveredCall,
                myActiveRtc: recoveredRtc,
                groupActiveCalls: [groupBanner]
            )
        }
        server.heartbeatHandler = { _ in
            EMCallHeartbeatResponse(
                call: EMCallSnapshot(
                    callId: "c-recover",
                    callType: .single,
                    mediaType: .video,
                    conversationId: "alice:bob",
                    channelName: "ch_recover",
                    initiatorId: "alice",
                    status: .connected,
                    stateVersion: 9
                ),
                recovered: true
            )
        }

        await manager.syncActiveCalls(groupIds: ["grp-9"])
        XCTAssertEqual(manager.activeCall?.callId, "c-recover")
        XCTAssertEqual(rtc.joinedChannels.last?.token, "fresh-recover-token")
        XCTAssertEqual(manager.groupActiveCalls["grp-9"]?.callId, "g-banner-1")

        // 场景 B：服务端已无活跃通话时，再次 syncActiveCalls 必须立即清理本地残留通话
        server.getActiveCallsHandler = { _ in
            EMCallActiveCallsResponse(myActiveCall: nil, myActiveRtc: nil, groupActiveCalls: [])
        }
        await manager.syncActiveCalls(groupIds: ["grp-9"])
        XCTAssertNil(manager.activeCall)
        XCTAssertTrue(manager.groupActiveCalls.isEmpty)
        XCTAssertEqual(rtc.leaveCount, 1)
    }

    // MARK: 7. 心跳保活（自动收敛 CALL_ALREADY_ENDED）与 RTC Token 临期续期

    func testHeartbeatAndRtcTokenRenewal() async throws {
        let (manager, server, rtc) = makeManager(userId: "alice", heartbeatInterval: 0.08)

        let activeSnap = EMCallSnapshot(
            callId: "c-hb",
            callType: .single,
            mediaType: .audio,
            conversationId: "alice:bob",
            channelName: "ch_hb",
            initiatorId: "alice",
            status: .connected,
            stateVersion: 2
        )
        let rtcCred = EMCallRtcCredentials(
            appId: "agora-app",
            channelName: "ch_hb",
            rtcUid: 55,
            rtcToken: "initial-token",
            expiresIn: 60
        )
        server.acceptHandler = { _, _, _ in
            EMCallAcceptResponse(call: activeSnap, rtc: rtcCred)
        }
        server.renewTokenHandler = { _ in
            EMCallRenewTokenResponse(
                rtc: EMCallRtcCredentials(
                    appId: "agora-app",
                    channelName: "ch_hb",
                    rtcUid: 55,
                    rtcToken: "renewed-token-999",
                    expiresIn: 3600
                )
            )
        }

        _ = try await manager.acceptCall(callId: "c-hb")
        // 等待心跳定时至少触发一次
        try? await Task.sleep(nanoseconds: 180_000_000)
        XCTAssertGreaterThanOrEqual(server.heartbeatCallCount, 1)

        // 触发声网 RTC Token 临期回调 -> 自动续期并调用 rtc.renewToken
        await manager.handleRtcTokenWillExpire()
        XCTAssertEqual(server.renewTokenCallCount, 1)
        XCTAssertEqual(rtc.renewedTokens.last, "renewed-token-999")

        // 模拟服务端返回 CALL_ALREADY_ENDED -> 心跳自动清理本地通话
        server.heartbeatHandler = { _ in
            throw EMCallError.serverError(httpStatus: 409, code: "CALL_ALREADY_ENDED", message: "通话已结束")
        }
        await manager.sendSingleHeartbeat(callId: "c-hb")
        XCTAssertNil(manager.activeCall)
        XCTAssertEqual(rtc.leaveCount, 1)
    }

    // MARK: 8. VoIP Push 防幽灵来电校验 & 话单载荷/UI 组件验证

    func testVoipPushGhostCallGuardAndRecordBubbleParsing() async {
        let (manager, server, _) = makeManager(userId: "bob")

        // 服务端返回已取消快照 -> verifyIncomingCall 应返回 false
        server.getSnapshotHandler = { callId in
            EMCallSnapshot(
                callId: callId,
                callType: .single,
                mediaType: .video,
                conversationId: "alice:bob",
                channelName: "ch_ghost",
                initiatorId: "alice",
                status: .cancelled,
                stateVersion: 2
            )
        }

        let valid = await manager.systemBridge(manager.systemBridge, verifyIncomingCall: "c-ghost-1")
        XCTAssertFalse(valid)
        XCTAssertNil(manager.activeCall)

        // 上报与解绑推送设备 Token
        await manager.registerPushDevice(apnsVoipToken: "deadbeef0123")
        XCTAssertEqual(server.registeredPushTokens, ["deadbeef0123"])
        await manager.unregisterPushDevice()
        XCTAssertEqual(server.unregisteredDeviceIds, [manager.deviceId])

        // 话单自定义消息载荷解析与 UI 组件实例化
        let payload = EMCallRecordPayload(customExt: [
            "callId": "c-rec-1",
            "callType": "single",
            "mediaType": "video",
            "status": "ENDED",
            "endReason": "normal",
            "durationSec": "192",
            "summaryText": "视频通话 03:12",
        ])
        XCTAssertNotNil(payload)
        XCTAssertEqual(payload?.durationSec, 192)
        XCTAssertEqual(payload?.summaryText, "视频通话 03:12")

        let bubble = EMCallRecordBubbleView(payload: payload!, isOutgoing: true)
        XCTAssertEqual(bubble.payload.callId, "c-rec-1")

        let groupSnap = EMCallSnapshot(
            callId: "g-ui-1",
            callType: .group,
            mediaType: .audio,
            conversationId: "grp-1",
            channelName: "ch-1",
            initiatorId: "alice",
            status: .active,
            stateVersion: 1
        )
        let banner = EMGroupCallBannerView(snapshot: groupSnap, initiatorDisplayName: "林知夏")
        XCTAssertEqual(banner.snapshot.callId, "g-ui-1")
        // 校验版本迭代、用户头像资料更新与振铃状态中文文案
        manager.updateProfiles([
            EMCallUserProfile(userId: "alice", nickname: "林晚", avatarUrl: "https://example.com/a.png")
        ])
        XCTAssertEqual(manager.displayName(for: "alice"), "林晚")
        XCTAssertEqual(manager.avatarUrl(for: "alice"), "https://example.com/a.png")
        XCTAssertEqual(EMCallParticipantStatus.ringing.displayLabel, "振铃中")
        XCTAssertEqual(EMCallKitVersion, "0.1.1")
    }
}
