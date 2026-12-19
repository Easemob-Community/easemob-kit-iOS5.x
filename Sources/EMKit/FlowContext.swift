import Foundation

/// Context passed to steps and op implementations.
/// Wraps EmFlowSession so steps access typed data without touching the session directly.
public final class FlowContext: @unchecked Sendable {
    private let session: EmFlowSession

    /// The session ID — the only token pages should hold.
    public var sessionId: String { session.sessionId }

    /// Typed flow data. Steps read/write this; pages use onDraftChange callbacks, not direct access.
    public var data: ContactAddData {
        get { session.data }
        set { session.data = newValue }
    }

    init(session: EmFlowSession) {
        self.session = session
    }
}
