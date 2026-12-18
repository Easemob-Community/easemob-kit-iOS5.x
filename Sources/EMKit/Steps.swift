import UIKit

// MARK: - SendStep (non-UI step: calls contact.sendRequest)

public final class SendStep: FlowStep {
    public let id: String = "send"
    private let kit: Kit

    public init(kit: Kit) {
        self.kit = kit
    }

    @MainActor
    public func run(ctx: FlowContext, nav: UINavigationController) async -> StepResult<Void> {
        let userId = ctx.data["userId"] as? String ?? ""
        let reason = ctx.data["reason"] as? String
        do {
            let output = try await kit.run(
                contactSendRequest,
                SendRequestInput(userId: userId, reason: reason),
                ctx: ctx
            )
            ctx.data["requestId"] = output.requestId
            return .ok(())
        } catch {
            return .cancel
        }
    }
}

// MARK: - UserProfileStep

public final class UserProfileStep: FlowStep {
    public let id: String = "userProfile"

    public init() {}

    @MainActor
    public func run(ctx: FlowContext, nav: UINavigationController) async -> StepResult<Void> {
        let userId = ctx.data["userId"] as? String ?? ""
        let vc = UserProfileViewController(userId: userId)
        // Force viewDidLoad so target-actions are wired before any test interaction.
        vc.loadViewIfNeeded()

        return await withCheckedContinuation { continuation in
            var resumed = false

            // "加好友" tapped: mark resumed BEFORE popping so delegate's onPop is a no-op
            vc.setOnAddFriend {
                guard !resumed else { return }
                resumed = true
                nav.popViewController(animated: false)
                continuation.resume(returning: .ok(()))
            }

            // System back (nav bar / swipe): delegate fires onPop after pop completes.
            // Use Task { @MainActor in } so the resume is a Swift Concurrency task visible
            // to Task.yield() in waitUntil (DispatchQueue.main.async is not).
            vc.onPop = {
                guard !resumed else { return }
                resumed = true
                Task { @MainActor in
                    continuation.resume(returning: .back)
                }
            }

            nav.pushViewController(vc, animated: false)
            // Sync previousStack now: UIKit defers didShow when pushing from a Swift task,
            // so we must record the new VC immediately to detect subsequent pops correctly.
            KitNavDelegate.syncAfterPush(on: nav)
        }
    }
}

// MARK: - RequestComposeStep

public final class RequestComposeStep: FlowStep {
    public let id: String = "requestCompose"

    public init() {}

    @MainActor
    public func run(ctx: FlowContext, nav: UINavigationController) async -> StepResult<Void> {
        let vc = RequestComposeViewController(initialReason: ctx.data["reason"] as? String)
        vc.loadViewIfNeeded()

        return await withCheckedContinuation { continuation in
            var resumed = false

            vc.setOnSend { reason in
                guard !resumed else { return }
                resumed = true
                ctx.data["reason"] = reason
                nav.popViewController(animated: false)
                continuation.resume(returning: .ok(()))
            }

            // System back: capture draft synchronously, then resume with .back via Swift task.
            vc.onPop = {
                guard !resumed else { return }
                resumed = true
                let draft = vc.reasonField.text
                Task { @MainActor in
                    if let d = draft, !d.isEmpty {
                        ctx.data["reason"] = d
                    }
                    continuation.resume(returning: .back)
                }
            }

            nav.pushViewController(vc, animated: false)
            KitNavDelegate.syncAfterPush(on: nav)
        }
    }
}

// MARK: - HostStep (presentForResult wrapper)

/// Wraps a host-provided VC so a host page can participate in a flow.
/// mapOutput receives the value and the shared FlowContext so it can write to ctx.data.
public final class HostStep<T: Sendable>: FlowStep {
    public let id: String
    private let makeVC: () -> (UIViewController, PresentationHandle<T>)
    private let mapOutput: (T, FlowContext) -> Void

    /// - makeVC: factory returning (vc, handle). Host calls handle.complete(value) to finish.
    /// - mapOutput: called with (value, ctx) on completion; write to ctx.data here.
    public init(
        id: String,
        makeVC: @escaping () -> (UIViewController, PresentationHandle<T>),
        mapOutput: @escaping (T, FlowContext) -> Void
    ) {
        self.id = id
        self.makeVC = makeVC
        self.mapOutput = mapOutput
    }

    @MainActor
    public func run(ctx: FlowContext, nav: UINavigationController) async -> StepResult<Void> {
        let (vc, handle) = makeVC()
        vc.loadViewIfNeeded()

        return await withCheckedContinuation { continuation in
            var resumed = false

            handle.onComplete = { [weak self] value in
                guard !resumed else { return }
                resumed = true
                self?.mapOutput(value, ctx)
                nav.popViewController(animated: false)
                continuation.resume(returning: .ok(()))
            }

            handle.onCancel = {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: .cancel)
            }

            vc.onPop = {
                guard !resumed else { return }
                resumed = true
                Task { @MainActor in
                    continuation.resume(returning: .back)
                }
            }

            nav.pushViewController(vc, animated: false)
            KitNavDelegate.syncAfterPush(on: nav)
        }
    }
}
