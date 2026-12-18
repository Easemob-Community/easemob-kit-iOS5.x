import Foundation

/// Result type for a flow step.
public enum StepResult<T: Sendable>: Sendable {
    case ok(T)
    case back
    case cancel
}
