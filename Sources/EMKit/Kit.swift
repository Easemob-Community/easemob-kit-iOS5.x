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

// MARK: - Kit (main entry point)

@MainActor
public final class Kit {

    // op storage
    private var entries: [String: AnyOpEntry] = [:]

    // flows
    public let flows: FlowRegistry

    // intents
    public let intents: IntentRegistry

    public init() {
        flows = FlowRegistry()
        intents = IntentRegistry()
    }

    // MARK: register / override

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

    // MARK: intercept

    public func intercept<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        fn: @escaping @Sendable (I, (I) async throws -> O) async throws -> O
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.interceptors.append(fn)
    }

    // MARK: on (listener)

    public func on<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        listener: @escaping @Sendable (I, O) -> Void
    ) {
        guard let entry = entries[op.name] as? OpEntry<I, O> else { return }
        entry.listeners.append(listener)
    }

    // MARK: run

    public func run<I: Sendable, O: Sendable>(
        _ op: Op<I, O>,
        _ input: I,
        ctx: FlowContext = FlowContext()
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
