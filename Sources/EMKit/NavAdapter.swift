import UIKit

// MARK: - PageResult

/// What a pushed page returns to the flow runner.
public enum PageResult<T: Sendable>: Sendable {
    case ok(T)
    case back
}

// MARK: - KitBaseViewController

/// Base class for all step view controllers.
///
/// **Single back-detection mechanism (iOS):**
/// viewDidDisappear + isMovingFromParent (or isBeingDismissed for modal).
/// No KitNavDelegate stack diffing, no onPop association, no syncAfterPush.
///
/// Design:
/// - `complete(_:)`: called by the VC when the user confirms an action.
///   It clears resultHandler, pops self off the nav stack (or dismisses), then signals .ok.
/// - `viewDidDisappear`: fires when UIKit removes the VC (pop or dismiss).
///   If resultHandler is still set, it means the removal came from the OUTSIDE (system back,
///   programmatic popViewController from test/host). Calls willSignalBack() first so subclasses
///   can save state (e.g. draft), then signals .back.
///
/// **Why willSignalBack instead of always saving?**
/// complete() clears resultHandler BEFORE the pop, so viewDidDisappear finds resultHandler == nil
/// and skips willSignalBack. This guarantees willSignalBack fires ONLY on back, not on completion.
open class KitBaseViewController<T: Sendable>: UIViewController {
    fileprivate var resultHandler: ((PageResult<T>) -> Void)?

    // Set by UIKitNavAdapter before push.
    func setResultHandler(_ handler: @escaping (PageResult<T>) -> Void) {
        resultHandler = handler
    }

    /// Called by the VC when the user successfully completes the page (e.g. taps "发送").
    /// Pops self from the navigation stack (or dismisses if modal), then signals .ok(value).
    public func complete(_ value: T) {
        guard let h = resultHandler else { return }
        resultHandler = nil                            // clear BEFORE pop so viewDidDisappear is a no-op
        if let nav = navigationController {
            nav.popViewController(animated: false)
        } else {
            dismiss(animated: false)
        }
        h(.ok(value))
    }

    /// Override to save state (e.g. draft) when the VC is about to signal .back.
    /// Called only when back is detected (resultHandler still set), never when complete() was used.
    open func willSignalBack() { }

    /// **The single iOS back-detection mechanism.**
    /// Fires when this VC disappears from the screen.
    /// isMovingFromParent: popped from a UINavigationController (swipe, back button, pop call).
    /// isBeingDismissed: dismissed from modal presentation.
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isMovingFromParent || isBeingDismissed else { return }
        // If resultHandler is nil, complete() was already called — do nothing.
        guard resultHandler != nil else { return }
        willSignalBack()
        let h = resultHandler
        resultHandler = nil
        // Defer resume via Task so it's visible to Task.yield() in waitUntil.
        // The pop's synchronous callstack hasn't unwound yet; deferring avoids
        // resuming a continuation while deep inside a UIKit call frame.
        Task { @MainActor in h?(.back) }
    }
}

// MARK: - UIKitNavAdapter

/// Navigation adapter for iOS.
/// All UINavigationController API lives here; FlowRunner and steps use only this adapter.
///
/// **Adapter contract:**
/// - push<T>(_ vc): pushes vc onto the host nav, waits for the VC to signal ok or back.
/// - popToEntry(): called by EmFlowRunner after the flow ends to restore the nav stack.
///
/// Back detection delegates entirely to KitBaseViewController.viewDidDisappear.
/// No delegate, no stack diffing, no syncAfterPush.
@MainActor
public final class UIKitNavAdapter {
    private let nav: UINavigationController
    private let entryCount: Int

    public init(nav: UINavigationController) {
        self.nav = nav
        self.entryCount = nav.viewControllers.count
    }

    /// Push a step VC and await its result (ok or back).
    public func push<T: Sendable>(_ vc: KitBaseViewController<T>) async -> PageResult<T> {
        vc.loadViewIfNeeded()
        return await withCheckedContinuation { continuation in
            vc.setResultHandler { result in
                continuation.resume(returning: result)
            }
            self.nav.pushViewController(vc, animated: false)
        }
    }

    /// Pop all VCs the flow pushed, returning to the entry point.
    public func popToEntry() {
        guard nav.viewControllers.count > entryCount, entryCount > 0 else { return }
        let target = nav.viewControllers[entryCount - 1]
        nav.popToViewController(target, animated: false)
    }
}
