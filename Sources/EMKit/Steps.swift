import UIKit

// MARK: - SendStep (non-UI: calls contact.sendRequest op)

public final class SendStep: EmFlowStep {
    public let id: String = "send"
    private let kit: Kit

    public init(kit: Kit) { self.kit = kit }

    public func run(ctx: FlowContext, adapter: UIKitNavAdapter) async throws -> StepResult<Void> {
        let output = try await kit.run(
            contactSendRequest,
            SendRequestInput(userId: ctx.data.userId, reason: ctx.data.reason),
            ctx: ctx
        )
        ctx.data.requestId = output.requestId
        return .ok(())
    }
}

// MARK: - UserProfileStep

public final class UserProfileStep: EmFlowStep {
    public let id: String = "userProfile"
    public init() {}

    public func run(ctx: FlowContext, adapter: UIKitNavAdapter) async throws -> StepResult<Void> {
        let vc = UserProfileViewController(userId: ctx.data.userId)
        vc.loadViewIfNeeded()
        let result = await adapter.push(vc)
        switch result {
        case .ok: return .ok(())
        case .back: return .back
        }
    }
}

// MARK: - RequestComposeStep

public final class RequestComposeStep: EmFlowStep {
    public let id: String = "requestCompose"
    public init() {}

    public func run(ctx: FlowContext, adapter: UIKitNavAdapter) async throws -> StepResult<Void> {
        let vc = RequestComposeViewController(initialReason: ctx.data.reason)
        vc.loadViewIfNeeded()

        // Inject draft-change callback: saves draft into session data when user backs out.
        // The VC calls this in willSignalBack() — only on back, not on send.
        // This avoids the VC touching the session directly (step owns the ctx mapping).
        vc.onDraftChange = { [weak ctx] draft in
            ctx?.data.reason = draft.isEmpty ? nil : draft
        }

        let result = await adapter.push(vc)
        switch result {
        case .ok(let reason):
            // User tapped 发送; write the confirmed reason into session data.
            ctx.data.reason = reason.isEmpty ? nil : reason
            return .ok(())
        case .back:
            // Draft already saved via onDraftChange → willSignalBack.
            return .back
        }
    }
}

// MARK: - HostStep (presentForResult wrapper)

/// Wraps a host-provided KitBaseViewController<T> so a host page can participate in a flow.
/// The host VC calls complete(value) to signal completion, or the user backs out normally.
///
/// Modal support: KitBaseViewController.viewDidDisappear checks isBeingDismissed in addition
/// to isMovingFromParent, so both push-pop and modal-present-dismiss are handled uniformly.
public final class HostStep<T: Sendable>: EmFlowStep {
    public let id: String
    private let makeVC: () -> KitBaseViewController<T>
    private let mapOutput: (T, FlowContext) -> Void

    /// - makeVC: factory returning a KitBaseViewController<T> subclass.
    ///   The VC calls complete(value) when the host user is done.
    /// - mapOutput: called with (value, ctx) when complete fires; write to ctx.data here.
    public init(
        id: String,
        makeVC: @escaping () -> KitBaseViewController<T>,
        mapOutput: @escaping (T, FlowContext) -> Void
    ) {
        self.id = id
        self.makeVC = makeVC
        self.mapOutput = mapOutput
    }

    public func run(ctx: FlowContext, adapter: UIKitNavAdapter) async throws -> StepResult<Void> {
        let vc = makeVC()
        vc.loadViewIfNeeded()
        let result = await adapter.push(vc)
        switch result {
        case .ok(let value):
            mapOutput(value, ctx)
            return .ok(())
        case .back:
            return .back
        }
    }
}
