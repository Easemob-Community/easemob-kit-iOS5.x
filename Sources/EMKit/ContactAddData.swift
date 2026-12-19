import Foundation

/// Typed data for the contact-add flow.
/// Replaces the round-1 [String: Any] dictionary.
/// Pages only receive fields they need; steps map between this struct and page I/O.
public struct ContactAddData: Sendable {
    public var groupId: String
    public var userId: String
    /// Draft reason typed by the user; persisted across back navigations.
    public var reason: String?
    /// Set by SendStep on successful request.
    public var requestId: String?

    public init(groupId: String, userId: String, reason: String? = nil) {
        self.groupId = groupId
        self.userId = userId
        self.reason = reason
    }
}
