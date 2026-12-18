import XCTest
import UIKit
@testable import EMKit

// MARK: - T3: Back semantics and draft preservation

@MainActor
final class T3BackSemanticsTests: EMKitTestCase {

    override func setUp() async throws {
        try await super.setUp()
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: RequestComposeStep())
    }

    func testT3_backPreservesDraft() async throws {
        groupDetail.didTapMember()

        // --- First visit to userProfile ---
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController"); return
        }

        profileVC.simulateTapAddFriend()

        // --- requestCompose: type draft, then system back ---
        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController"); return
        }
        // Set the field text directly (simulates user typing)
        composeVC.reasonField.text = "draft"

        // Simulate system back (pop without sending)
        nav.popViewController(animated: false)

        // --- Back to userProfile ---
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        XCTAssert(nav.topViewController is UserProfileViewController)

        guard let profileVC2 = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected new UserProfileViewController"); return
        }
        profileVC2.simulateTapAddFriend()

        // --- requestCompose again: draft must be preserved ---
        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC2 = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController with draft"); return
        }
        XCTAssertEqual(composeVC2.reasonField.text, "draft", "Draft must be preserved after back")

        // --- Two consecutive backs to cancel flow ---
        nav.popViewController(animated: false) // compose → profile
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        nav.popViewController(animated: false) // profile → groupDetail (first step back = cancel)
        await waitUntil { self.nav.viewControllers.count == 1 }

        XCTAssertEqual(fakeSdk.calls.count, 0, "Flow was cancelled, FakeSdk must not be called")
        XCTAssert(nav.topViewController === groupDetail)
    }
}
