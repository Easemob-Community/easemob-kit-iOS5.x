import UIKit

// MARK: - EmFlowStep protocol

/// A single step in a flow. Receives the shared context and the navigation adapter.
/// Returns StepResult<Void>: .ok (advance), .back (retreat), or .cancel (abort).
/// Can throw to signal an unrecoverable error (triggers flow.failed event).
///
/// Note: "EmFlow" prefix avoids collision with Flutter's built-in `Flow` widget name.
/// iOS has no such conflict but we use the same name across all 6 platforms for consistency.
public protocol EmFlowStep: AnyObject {
    var id: String { get }
    @MainActor
    func run(ctx: FlowContext, adapter: UIKitNavAdapter) async throws -> StepResult<Void>
}

// MARK: - EmFlow

/// An ordered list of steps that the host can mutate before or during a session.
public final class EmFlow: @unchecked Sendable {
    private var steps: [any EmFlowStep] = []
    private let lock = NSLock()

    public init() {}

    public func append(_ step: any EmFlowStep) {
        lock.lock(); defer { lock.unlock() }
        steps.append(step)
    }

    public func insertBefore(stepId: String, step: any EmFlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps.insert(step, at: idx)
    }

    public func insertAfter(stepId: String, step: any EmFlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps.insert(step, at: idx + 1)
    }

    public func replace(stepId: String, with step: any EmFlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps[idx] = step
    }

    public func remove(stepId: String) {
        lock.lock(); defer { lock.unlock() }
        steps.removeAll { $0.id == stepId }
    }

    var currentSteps: [any EmFlowStep] {
        lock.lock(); defer { lock.unlock() }
        return steps
    }
}

// MARK: - EmFlowRunner

/// Runs steps sequentially, handling back/cancel/error.
/// On completion, emits a flow event and removes the session from Kit.
/// On completion (all steps done or cancel/error), calls adapter.popToEntry() to restore nav.
@MainActor
public final class EmFlowRunner {
    private let flow: EmFlow
    private let adapter: UIKitNavAdapter
    private let ctx: FlowContext
    private let kit: Kit

    public init(flow: EmFlow, adapter: UIKitNavAdapter, ctx: FlowContext, kit: Kit) {
        self.flow = flow
        self.adapter = adapter
        self.ctx = ctx
        self.kit = kit
    }

    public func run() async {
        let steps = flow.currentSteps
        let sessionId = ctx.sessionId
        let flowName = ctx.data.groupId  // placeholder; we store flowName in session
        // Retrieve flowName from session via kit
        let actualFlowName = kit.activeSessions[sessionId]?.flowName ?? ""

        guard !steps.isEmpty else {
            kit.removeSession(sessionId)
            kit.emitFlowEvent(.completed(flowName: actualFlowName, sessionId: sessionId))
            return
        }

        var i = 0
        while i < steps.count {
            let step = steps[i]
            let result: StepResult<Void>
            do {
                result = try await step.run(ctx: ctx, adapter: adapter)
            } catch {
                kit.removeSession(sessionId)
                kit.emitFlowEvent(.failed(flowName: actualFlowName, sessionId: sessionId, error: error))
                adapter.popToEntry()
                return
            }

            switch result {
            case .ok:
                i += 1
            case .back:
                if i == 0 {
                    kit.removeSession(sessionId)
                    kit.emitFlowEvent(.cancelled(flowName: actualFlowName, sessionId: sessionId))
                    adapter.popToEntry()
                    return
                }
                i -= 1
            case .cancel:
                kit.removeSession(sessionId)
                kit.emitFlowEvent(.cancelled(flowName: actualFlowName, sessionId: sessionId))
                adapter.popToEntry()
                return
            }
        }

        kit.removeSession(sessionId)
        kit.emitFlowEvent(.completed(flowName: actualFlowName, sessionId: sessionId))
        adapter.popToEntry()
    }
}

// MARK: - FlowRegistry

public final class FlowRegistry: @unchecked Sendable {
    private var flows: [String: EmFlow] = [:]
    private let lock = NSLock()

    public subscript(name: String) -> EmFlow {
        lock.lock(); defer { lock.unlock() }
        if let f = flows[name] { return f }
        let f = EmFlow()
        flows[name] = f
        return f
    }
}
