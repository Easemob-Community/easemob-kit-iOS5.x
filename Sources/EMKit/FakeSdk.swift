import Foundation

/// Fake SDK for spike testing. Records all calls and can be set to fail.
public final class FakeSdk: @unchecked Sendable {
    public struct Call: Sendable {
        public let userId: String
        public let reason: String?
    }

    public enum FakeSdkError: Error, Sendable {
        case sendFailed
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    private var _nextId: Int = 1
    private var _shouldFail: Bool = false

    public init() {}

    /// When true, sendFriendRequest throws FakeSdkError.sendFailed.
    public var shouldFail: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _shouldFail }
        set { lock.lock(); defer { lock.unlock() }; _shouldFail = newValue }
    }

    public func sendFriendRequest(userId: String, reason: String? = nil) throws -> String {
        lock.lock(); defer { lock.unlock() }
        if _shouldFail { throw FakeSdkError.sendFailed }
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
        _shouldFail = false
    }
}
