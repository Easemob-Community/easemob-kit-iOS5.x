import XCTest
import UIKit
@testable import EMKit

// MARK: - T2: Insert steps (userProfile + requestCompose before send)

@MainActor
final class T2InsertStepsTests: EMKitTestCase {

    override func setUp() async throws {
        try await super.setUp()
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: RequestComposeStep())
    }

    func testT2_insertSteps() async throws {
        groupDetail.didTapMember()

        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController, got \(type(of: nav.topViewController!))"); return
        }
        XCTAssertEqual(profileVC.userId, "u1")

        // Simulate "加好友" tap
        profileVC.simulateTapAddFriend()

        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController, got \(type(of: nav.topViewController!))"); return
        }

        // Simulate typing reason and tapping "发送"
        composeVC.simulateTapSend(reason: "hi")

        await waitUntil { self.fakeSdk.calls.count == 1 }
        XCTAssertEqual(fakeSdk.calls[0].reason, "hi")

        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssert(nav.topViewController === groupDetail)
    }
}
