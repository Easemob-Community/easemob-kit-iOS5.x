import XCTest
import UIKit
@testable import EMKit

// MARK: - T4: Intercept changes reason and receives output

@MainActor
final class T4InterceptTests: EMKitTestCase {

    override func setUp() async throws {
        try await super.setUp()
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: RequestComposeStep())
    }

    func testT4_intercept() async throws {
        var interceptedOutput: SendRequestOutput?

        kit.intercept(contactSendRequest) { input, next in
            let modified = SendRequestInput(userId: input.userId, reason: (input.reason ?? "") + " [via demo]")
            let output = try await next(modified)
            interceptedOutput = output
            return output
        }

        groupDetail.didTapMember()

        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController"); return
        }
        profileVC.simulateTapAddFriend()

        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController"); return
        }
        composeVC.simulateTapSend(reason: "hello")

        await waitUntil { self.fakeSdk.calls.count == 1 }
        XCTAssertEqual(fakeSdk.calls[0].reason, "hello [via demo]")

        await waitUntil { interceptedOutput != nil }
        XCTAssertNotNil(interceptedOutput)
        XCTAssertTrue(interceptedOutput!.requestId.hasPrefix("req-"))

        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssert(nav.topViewController === groupDetail)
    }
}
