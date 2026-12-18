import Foundation

/// Context passed to operation implementations and flow steps.
/// data is a free-form dictionary for sharing state between steps.
public final class FlowContext: @unchecked Sendable {
    public var data: [String: Any] = [:]

    public init() {}
}
