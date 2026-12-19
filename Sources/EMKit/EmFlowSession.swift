import Foundation

/// A flow session created when a flow starts.
/// Lives in Kit's session table; destroyed when the flow completes, is cancelled, or fails.
/// Pages hold only the sessionId; they read/write data via FlowContext which wraps the session.
public final class EmFlowSession: @unchecked Sendable {
    public let sessionId: String
    public let flowName: String
    /// Mutable typed data shared between steps. Only accessed on @MainActor.
    public var data: ContactAddData

    init(sessionId: String, flowName: String, data: ContactAddData) {
        self.sessionId = sessionId
        self.flowName = flowName
        self.data = data
    }
}
