import Foundation

// MARK: - PresentationHandle

/// Given to host VCs so they can signal completion or cancellation.
public final class PresentationHandle<T: Sendable>: @unchecked Sendable {
    // Set by HostStep before pushing
    var onComplete: ((T) -> Void)?
    var onCancel: (() -> Void)?

    public init() {}

    public func complete(_ value: T) {
        onComplete?(value)
    }

    public func cancel() {
        onCancel?()
    }
}
