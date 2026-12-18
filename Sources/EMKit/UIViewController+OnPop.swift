import UIKit

private var onPopKey: UInt8 = 0

extension UIViewController {
    /// Set by flow steps. Called by KitNavDelegate when this VC is popped.
    public var onPop: (() -> Void)? {
        get { objc_getAssociatedObject(self, &onPopKey) as? () -> Void }
        set { objc_setAssociatedObject(self, &onPopKey, newValue, .OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }
}
