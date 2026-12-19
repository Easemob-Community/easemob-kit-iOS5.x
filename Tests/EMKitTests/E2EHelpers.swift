import Foundation
import XCTest
@testable import EMKit

// MARK: - E2E test constants

let deviceUser = "emkit_ios_a"
let serverDemoUrl = ProcessInfo.processInfo.environment["SERVER_DEMO_URL"] ?? "http://localhost:3000"
let peerBotUrl = ProcessInfo.processInfo.environment["PEER_BOT_URL"] ?? "http://localhost:3918"
let testPassword = "emkit-e2e-pass"
let peerBotUser = "emkit_bot"

// MARK: - Server helpers (run on background, non-main actor)

struct ServerDemoLogin: Decodable {
    let appKey: String
    let token: String
    let expiresIn: Int
}

struct BotSendResponse: Decodable {
    // Fields are optional so any JSON object decodes successfully;
    // the return value is discarded in all callers, so we just need
    // the decode to not throw on unexpected server responses.
    let serverId: String?
    let timestamp: Int64?
}

struct BotInboxMessage: Decodable {
    let serverId: String
    let from: String
    let to: String
    let type: String
    let text: String?
    let timestamp: Int64
    let receivedAt: Int64

    // ext might be missing or empty
    let ext: [String: String]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serverId = try c.decode(String.self, forKey: .serverId)
        from = try c.decode(String.self, forKey: .from)
        to = try c.decode(String.self, forKey: .to)
        type = try c.decode(String.self, forKey: .type)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        timestamp = try c.decode(Int64.self, forKey: .timestamp)
        receivedAt = try c.decode(Int64.self, forKey: .receivedAt)
        ext = try c.decodeIfPresent([String: String].self, forKey: .ext)
    }

    private enum CodingKeys: String, CodingKey {
        case serverId, from, to, type, text, timestamp, receivedAt, ext
    }
}

struct BotInboxResponse: Decodable {
    let messages: [BotInboxMessage]
}

struct BotHealth: Decodable {
    let connected: Bool
    let relogins: Int
    let inboxSize: Int
}

/// If the peer bot is disconnected, force a re-login and wait for connected.
func ensureBotConnected() async throws {
    let h: BotHealth = try await get(url: "\(peerBotUrl)/health")
    if h.connected { return }
    struct OkBody: Decodable { let ok: Bool }
    let _: OkBody = try await post(url: "\(peerBotUrl)/relogin", body: [:])
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
        let h2: BotHealth = try await get(url: "\(peerBotUrl)/health")
        if h2.connected { return }
        try? await Task.sleep(nanoseconds: 200_000_000)
    }
}

/// POST JSON to server, return decoded response. Throws on non-2xx.
func post<T: Decodable>(url: String, body: [String: Any]) async throws -> T {
    var req = URLRequest(url: URL(string: url)!)
    req.httpMethod = "POST"
    req.addValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (data, resp) = try await URLSession.shared.data(for: req)
    if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
        let text = String(data: data, encoding: .utf8) ?? ""
        throw NSError(domain: "E2E", code: http.statusCode,
                      userInfo: [NSLocalizedDescriptionKey: "POST \(url) failed \(http.statusCode): \(text)"])
    }
    return try JSONDecoder().decode(T.self, from: data)
}

func get<T: Decodable>(url: String) async throws -> T {
    let req = URLRequest(url: URL(string: url)!)
    let (data, resp) = try await URLSession.shared.data(for: req)
    if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
        let text = String(data: data, encoding: .utf8) ?? ""
        throw NSError(domain: "E2E", code: http.statusCode,
                      userInfo: [NSLocalizedDescriptionKey: "GET \(url) failed \(http.statusCode): \(text)"])
    }
    return try JSONDecoder().decode(T.self, from: data)
}

/// Login to server-demo, return (token, appKey)
func serverLogin(userId: String = deviceUser) async throws -> (token: String, appKey: String) {
    let resp: ServerDemoLogin = try await post(
        url: "\(serverDemoUrl)/api/login",
        body: ["username": userId, "password": testPassword]
    )
    return (resp.token, resp.appKey)
}

/// Ensure device user is registered via server-demo and peer-bot
func ensureDeviceUser() async throws {
    // 1. 先在 server-demo 幂等注册测试账号（已存在时返回 409，忽略）
    var regReq = URLRequest(url: URL(string: "\(serverDemoUrl)/api/register")!)
    regReq.httpMethod = "POST"
    regReq.addValue("application/json", forHTTPHeaderField: "Content-Type")
    regReq.httpBody = try JSONSerialization.data(withJSONObject: ["username": deviceUser, "password": testPassword])
    _ = try? await URLSession.shared.data(for: regReq)

    // 2. 通知 peer-bot 确保对端账号存在
    var req = URLRequest(url: URL(string: "\(peerBotUrl)/users/ensure")!)
    req.httpMethod = "POST"
    req.addValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: ["users": [deviceUser]])
    _ = try? await URLSession.shared.data(for: req)
}

/// Have bot send a message to deviceUser
func botSend(text: String, ext: [String: String]? = nil) async throws -> BotSendResponse {
    var body: [String: Any] = ["to": deviceUser, "text": text]
    if let ext { body["ext"] = ext }
    return try await post(url: "\(peerBotUrl)/send", body: body)
}

/// Get bot inbox filtered by from=deviceUser and since=ms
func botInbox(since: Int64) async throws -> [BotInboxMessage] {
    let resp: BotInboxResponse = try await get(
        url: "\(peerBotUrl)/inbox?from=\(deviceUser)&since=\(since)"
    )
    return resp.messages
}

/// Poll the bot inbox until `predicate` is satisfied or the timeout elapses.
func pollBotInbox(
    since: Int64,
    timeout: TimeInterval = 15,
    predicate: @escaping ([BotInboxMessage]) -> Bool
) async throws -> [BotInboxMessage] {
    let deadline = Date().addingTimeInterval(timeout)
    var latest: [BotInboxMessage] = []
    while true {
        latest = try await botInbox(since: since)
        if predicate(latest) || Date() >= deadline { return latest }
        try? await Task.sleep(nanoseconds: 300_000_000)
    }
}

// MARK: - Build a kit config from server-demo

func makeKitConfig() -> KitConfig {
    KitConfig { userId in
        try await serverLogin(userId: userId)
    }
}

// MARK: - E2E base test case

@MainActor
class E2ETestCase: XCTestCase {
    var kit: Kit!
    var bridge: SdkBridge { SdkBridge.shared }
    var connectionStates: [ConnectionState] = []

    override func setUp() async throws {
        try await super.setUp()
        kit = Kit.shared
        kit.reset()
        connectionStates = []

        // Wire connection state listener
        SdkBridge.shared.connectionChangedListeners.removeAll()
        SdkBridge.shared.connectionChangedListeners.append { [weak self] state in
            self?.connectionStates.append(state)
        }

        // Setup kit with server-demo token provider
        kit.setup(config: makeKitConfig())

        // Ensure device user exists
        try await ensureDeviceUser()
        // Ensure the peer bot is connected (it may have dropped earlier)
        try? await ensureBotConnected()
    }

    override func tearDown() async throws {
        // Logout if still logged in
        if EMKitSDKClient.shared.isLoggedIn {
            try? await SdkBridge.shared.logout()
        }
        SdkBridge.shared.removeMessageWindowListeners(conversationId: peerBotUser)
        SdkBridge.shared.clearMemory()
        SdkBridge.shared.unregisterDelegates()
        try await super.tearDown()
    }

    func makeCtx(_ flowName: String = "test") -> FlowContext {
        FlowContext(session: EmFlowSession(
            sessionId: UUID().uuidString,
            flowName: flowName,
            data: ContactAddData(groupId: "", userId: "")
        ))
    }

    /// Login through the kit and wait until connection.changed reports connected.
    func loginAndWaitConnected() async throws {
        connectionStates = []
        try await kit.login(userId: deviceUser)
        await e2eWait(timeout: 20) { self.connectionStates.contains(.connected) }
        XCTAssertTrue(connectionStates.contains(.connected),
                      "Expected .connected state, got: \(connectionStates)")
    }
}

// MARK: - SDK client wrapper (avoid import HyphenateChat in tests)

import HyphenateChat

/// Thin wrapper to expose minimal SDK state for test teardown
public final class EMKitSDKClient {
    public static let shared = EMKitSDKClient()
    private init() {}

    public var isLoggedIn: Bool {
        EMClient.shared().isLoggedIn
    }
}

// MARK: - waitUntil for E2E

@MainActor
func e2eWait(timeout: TimeInterval = 20.0, condition: @escaping @MainActor () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline && !condition() {
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
    }
}
