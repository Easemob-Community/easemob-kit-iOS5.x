import Foundation

/// Fake SDK for spike testing. Records all calls.
public final class FakeSdk: @unchecked Sendable {
    public struct Call: Sendable {
        public let userId: String
        public let reason: String?
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    private var _nextId: Int = 1

    public init() {}

    public func sendFriendRequest(userId: String, reason: String? = nil) -> String {
        lock.lock(); defer { lock.unlock() }
        _calls.append(Call(userId: userId, reason: reason))
        let id = "req-\(_nextId)"
        _nextId += 1
        return id
    }

    public var calls: [Call] {
        lock.lock(); defer { lock.unlock() }
        return _calls
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        _calls = []
        _nextId = 1
    }
}
