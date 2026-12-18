import Foundation

// MARK: - IntentRegistry

/// Type-erased storage: handlers stored as (Any) async -> Void to avoid
/// Swift runtime cast failures between @Sendable and non-Sendable function types.
public final class IntentRegistry: @unchecked Sendable {
    private var handlers: [String: @Sendable (Any) async -> Void] = [:]
    private let lock = NSLock()

    public init() {}

    public func bind<P: Sendable>(_ intent: Intent<P>, _ handler: @escaping @Sendable (P) async -> Void) {
        lock.lock(); defer { lock.unlock() }
        handlers[intent.name] = { payload in
            if let p = payload as? P {
                await handler(p)
            }
        }
    }

    /// Emit an intent. If a host handler is bound, it runs and returns true.
    /// Otherwise returns false (caller should run the default).
    @discardableResult
    public func emit<P: Sendable>(_ intent: Intent<P>, _ payload: P) async -> Bool {
        let fn: (@Sendable (Any) async -> Void)?
        lock.lock()
        fn = handlers[intent.name]
        lock.unlock()
        guard let fn else { return false }
        await fn(payload)
        return true
    }

    public func isBound<P>(_ intent: Intent<P>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return handlers[intent.name] != nil
    }

    public func clearAll() {
        lock.lock(); defer { lock.unlock() }
        handlers = [:]
    }
}
