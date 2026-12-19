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

    // MARK: T3a: popViewController(animated: false) — primary path

    func testT3_backPreservesDraft() async throws {
        groupDetail.didTapMember()

        // --- First visit to userProfile ---
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController"); return
        }
        // simulateTapAddFriend calls complete() internally — no flush needed; complete()
        // handles the pop correctly regardless of whether viewDidAppear fired.
        profileVC.simulateTapAddFriend()

        // --- requestCompose: type draft, then system back (animated: false) ---
        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController"); return
        }
        // Setting text directly works because willSignalBack() reads reasonField.text
        // synchronously in viewDidDisappear — before the .back continuation resumes.
        composeVC.reasonField.text = "draft"

        // Flush UIKit run loop before every test-initiated pop.
        // The VC was pushed inside a Swift task; UIKit defers viewWillAppear/viewDidAppear.
        // Without this hop, UIKit may not set isMovingFromParent = true on viewDidDisappear,
        // breaking the single back-detection mechanism in KitBaseViewController.
        await flushUIKit()
        nav.popViewController(animated: false)

        // --- Back to userProfile (flow re-runs UserProfileStep) ---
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
        await flushUIKit()
        nav.popViewController(animated: false) // compose → profile
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        await flushUIKit()
        nav.popViewController(animated: false) // profile → groupDetail (first step back = cancel)
        await waitUntil { self.nav.viewControllers.count == 1 }

        XCTAssertEqual(fakeSdk.calls.count, 0, "Flow was cancelled, FakeSdk must not be called")
        XCTAssert(nav.topViewController === groupDetail)
    }

    // MARK: T3b: popViewController(animated: true)
    // Interactive swipe isn't testable in unit tests; animated:true with animations disabled
    // exercises the same viewDidDisappear + isMovingFromParent path deterministically.

    func testT3_backAnimatedTrue() async throws {
        // Disable animations so animated:true pop fires viewDidDisappear synchronously.
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }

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
        composeVC.reasonField.text = "draft-animated"

        // Same flush requirement as animated:false — UIKit defers push lifecycle regardless.
        await flushUIKit()
        nav.popViewController(animated: true)

        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC2 = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController after animated back"); return
        }
        profileVC2.simulateTapAddFriend()

        await waitUntil { self.nav.topViewController is RequestComposeViewController }
        guard let composeVC2 = nav.topViewController as? RequestComposeViewController else {
            XCTFail("Expected RequestComposeViewController with draft"); return
        }
        XCTAssertEqual(composeVC2.reasonField.text, "draft-animated",
                       "Draft must be preserved after animated:true back")

        // Cancel the flow with two backs
        await flushUIKit()
        nav.popViewController(animated: false)
        await waitUntil { self.nav.topViewController is UserProfileViewController }
        await flushUIKit()
        nav.popViewController(animated: false)
        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssertEqual(fakeSdk.calls.count, 0)
    }
}
