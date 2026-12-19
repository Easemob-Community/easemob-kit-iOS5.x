import UIKit

// MARK: - Type-erased op storage

private protocol AnyOpEntry: AnyObject {}

private final class OpEntry<I: Sendable, O: Sendable>: AnyOpEntry {
    var impl: (I, FlowContext) async throws -> O
    var interceptors: [(I, (I) async throws -> O) async throws -> O] = []
    var listeners: [(I, O) -> Void] = []

    init(impl: @escaping (I, FlowContext) async throws -> O) {
        self.impl = impl
    }
}

// MARK: - Kit (global singleton + main entry point)

@MainActor
public final class Kit {

    /// Global singleton. Tests call Kit.shared.reset() in setUp.
    public static let shared = Kit()

    // op storage
    private var entries: [String: AnyOpEntry] = [:]

    // flows
    public private(set) var flows: FlowRegistry

    // intents
    public private(set) var intents: IntentRegistry

    // session table: sessionId → session
    private var sessions: [String: EmFlowSession] = [:]

    // flow event listeners
    private var flowEventListeners: [(FlowEvent) -> Void] = []

    public init() {
        flows = FlowRegistry()
        intents = IntentRegistry()
    }

    /// Clear all registrations, sessions and listeners. Use in test setUp.
    public func reset() {
        entries = [:]
        flows = FlowRegistry()
        intents = IntentRegistry()
        sessions = [:]
        flowEventListeners = []
    }

    // MARK: - Session table

    @discardableResult
    public func createSession(flowName: String, data: ContactAddData) -> EmFlowSession {
        let session = EmFlowSession(sessionId: UUID().uuidString, flowName: flowName, data: data)
        sessions[session.sessionId] = session
        return session
    }

    public func removeSession(_ sessionId: String) {
        sessions.removeValue(forKey: sessionId)
    }

    /// All currently-active flow sessions. Empty after every flow ends.
    public var activeSessions: [String: EmFlowSession] { sessions }

    // MARK: - Flow events

    /// Register a listener for flow lifecycle events (completed / cancelled / failed).
    public func onFlowEvent(_ listener: @escaping (FlowEvent) -> Void) {
        flowEventListeners.append(listener)
    }

    func emitFlowEvent(_ event: FlowEvent) {
        for l in flowEventListeners { l(event) }
    }

    // MARK: - register / override

    public func register<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) {
        entries[op.name] = OpEntry(impl: impl)
    }

    public func override<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        impl: @escaping @Sendable (I, FlowContext) async throws -> O
    ) {
        if let entry = entries[op.name] as? OpEntry<I, O> {
            entry.impl = impl
        } else {
            entries[op.name] = OpEntry(impl: impl)
        }
    }

    // MARK: - intercept

    public func intercept<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        fn: @escaping @Sendable (I, (I) async throws -> O) async throws -> O
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.interceptors.append(fn)
    }

    // MARK: - on (listener)

    public func on<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        listener: @escaping @Sendable (I, O) -> Void
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.listeners.append(listener)
    }

    // MARK: - run

    public func run<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        _ input: I,
        ctx: FlowContext
    ) async throws -> O {
        guard let entry = entries[op.name] as? OpEntry<I, O> else {
            throw KitError.notRegistered(op.name)
        }

        let core: (I) async throws -> O = { [weak entry] i in
            guard let entry else { throw KitError.notRegistered(op.name) }
            return try await entry.impl(i, ctx)
        }

        let chain = entry.interceptors.reversed().reduce(core) { next, interceptor in
            { input in try await interceptor(input, next) }
        }

        let output = try await chain(input)

        for listener in entry.listeners {
            listener(input, output)
        }
        return output
    }
}
