import Foundation

/// Events emitted by Kit when a flow session ends.
/// Listeners registered via Kit.onFlowEvent(_:) receive these on the main actor.
public enum FlowEvent: @unchecked Sendable {
    case completed(flowName: String, sessionId: String)
    case cancelled(flowName: String, sessionId: String)
    /// error is from the failing op (e.g. SDK error from contactSendRequest).
    case failed(flowName: String, sessionId: String, error: any Error)
}
