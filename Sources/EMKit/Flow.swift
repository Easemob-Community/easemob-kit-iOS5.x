import UIKit

// MARK: - Step protocol

/// A flow step receives context and a navigation controller, then returns a StepResult<Void>.
public protocol FlowStep: AnyObject {
    var id: String { get }
    /// Execute the step. Must be called on MainActor.
    @MainActor
    func run(ctx: FlowContext, nav: UINavigationController) async -> StepResult<Void>
}

// MARK: - Flow

/// An ordered list of steps that can be mutated by host.
public final class Flow: @unchecked Sendable {
    private var steps: [any FlowStep] = []
    private let lock = NSLock()

    public init() {}

    public func append(_ step: any FlowStep) {
        lock.lock(); defer { lock.unlock() }
        steps.append(step)
    }

    public func insertBefore(stepId: String, step: any FlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps.insert(step, at: idx)
    }

    public func insertAfter(stepId: String, step: any FlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps.insert(step, at: idx + 1)
    }

    public func replace(stepId: String, with step: any FlowStep) {
        lock.lock(); defer { lock.unlock() }
        guard let idx = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps[idx] = step
    }

    public func remove(stepId: String) {
        lock.lock(); defer { lock.unlock() }
        steps.removeAll { $0.id == stepId }
    }

    var currentSteps: [any FlowStep] {
        lock.lock(); defer { lock.unlock() }
        return steps
    }
}

// MARK: - FlowRunner

/// Runs flow steps sequentially, handling back/cancel.
@MainActor
public final class FlowRunner {
    private let flow: Flow
    private let nav: UINavigationController
    private let ctx: FlowContext

    public init(flow: Flow, nav: UINavigationController, ctx: FlowContext = FlowContext()) {
        self.flow = flow
        self.nav = nav
        self.ctx = ctx
    }

    /// Run the flow. Returns when the flow completes or is cancelled.
    /// stepIndex tracks current position (for back support).
    public func run() async {
        let steps = flow.currentSteps
        guard !steps.isEmpty else { return }
        await runFrom(index: 0, steps: steps)
    }

    private func runFrom(index: Int, steps: [any FlowStep]) async {
        var i = index
        while i < steps.count {
            let step = steps[i]
            let result = await step.run(ctx: ctx, nav: nav)
            switch result {
            case .ok:
                i += 1
            case .back:
                if i == 0 {
                    // first step back = cancel
                    return
                }
                i -= 1
                // Pop the current top (the previous step's VC will re-push on re-run)
                // The step manages its own VC; just go back
            case .cancel:
                return
            }
        }
        // All steps done
    }
}

// MARK: - FlowRegistry

public final class FlowRegistry: @unchecked Sendable {
    private var flows: [String: Flow] = [:]
    private let lock = NSLock()

    public subscript(name: String) -> Flow {
        lock.lock(); defer { lock.unlock() }
        if let f = flows[name] { return f }
        let f = Flow()
        flows[name] = f
        return f
    }
}
