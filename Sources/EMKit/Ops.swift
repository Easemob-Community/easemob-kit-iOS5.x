import Foundation

// MARK: - contact.sendRequest

public struct SendRequestInput: Sendable {
    public let userId: String
    public let reason: String?
    public init(userId: String, reason: String? = nil) {
        self.userId = userId
        self.reason = reason
    }
}

public struct SendRequestOutput: Sendable {
    public let requestId: String
    public init(requestId: String) {
        self.requestId = requestId
    }
}

public let contactSendRequest = Op<SendRequestInput, SendRequestOutput>("contact.sendRequest")

// MARK: - groupMember.tap intent

public struct GroupMemberPayload: Sendable {
    public let groupId: String
    public let userId: String
    public init(groupId: String, userId: String) {
        self.groupId = groupId
        self.userId = userId
    }
}

public let groupMemberTap = Intent<GroupMemberPayload>("groupMember.tap")

// MARK: - contact.add flow name

public let contactAddFlowName = "contact.add"
