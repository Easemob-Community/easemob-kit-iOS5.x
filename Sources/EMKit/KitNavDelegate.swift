import UIKit

/// A UINavigationController delegate that fires `onPop` closures
/// attached to view controllers when they are popped off the stack.
///
/// Back-detection approach:
///   We use `didShow` to compare the current stack against `previousStack` and detect pops.
///
///   Known pitfall: when `pushViewController(animated: false)` is called from inside a Swift
///   Concurrency task (via Task.yield), UIKit defers `willShow`/`didShow` to the next run loop
///   cycle. If the host pops the VC before that deferred `didShow` fires, the pushed VC is
///   never recorded in `previousStack` and its `onPop` is silently skipped.
///
///   Fix: steps call `KitNavDelegate.syncAfterPush(on:)` immediately after pushing, which
///   updates `previousStack` synchronously from within the Swift task.
///
/// This is reliable for:
///   - Swipe-to-go-back (interactive pop gesture)
///   - Nav bar back button tap
///   - Programmatic popViewController calls
///   - Push from Swift task followed by an immediate pop from the host
///
/// The delegate is stored strongly on the UINavigationController via objc association
/// so it isn't released while the nav controller lives.
public final class KitNavDelegate: NSObject, UINavigationControllerDelegate {
    private var previousStack: [UIViewController] = []

    public static func install(on nav: UINavigationController) {
        let delegate = KitNavDelegate()
        delegate.previousStack = nav.viewControllers
        nav.delegate = delegate
        // Retain via association
        objc_setAssociatedObject(nav, &KitNavDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static var key: UInt8 = 0

    /// Call this immediately after `nav.pushViewController(vc, animated: false)` when pushing
    /// from inside a Swift Concurrency task. UIKit can defer `willShow`/`didShow` to the next
    /// run loop cycle in that context, so we sync `previousStack` here synchronously to
    /// guarantee the VC is tracked before any subsequent pop could fire `didShow` first.
    public static func syncAfterPush(on nav: UINavigationController) {
        guard let delegate = objc_getAssociatedObject(nav, &key) as? KitNavDelegate else { return }
        delegate.previousStack = nav.viewControllers
    }

    public func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        // No-op — syncAfterPush handles the push-from-task case explicitly.
    }

    public func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        let currentStack = navigationController.viewControllers
        // VCs in previous but not in current were popped — fire their onPop.
        for vc in previousStack {
            if !currentStack.contains(vc) {
                vc.onPop?()
            }
        }
        previousStack = currentStack
    }
}
