import XCTest
import UIKit
@testable import EMKit

// MARK: - T10: Session table cleanup

@MainActor
final class T10SessionCleanupTests: EMKitTestCase {

    // T10a: session is removed after flow completes successfully
    func testT10_sessionRemovedOnComplete() async throws {
        groupDetail.didTapMember()

        await waitUntil { self.fakeSdk.calls.count == 1 }
        // Let any remaining async cleanup settle
        await Task.yield()

        XCTAssertTrue(kit.activeSessions.isEmpty,
                      "Session table must be empty after flow completes")
    }

    // T10b: session is removed after flow is cancelled
    func testT10_sessionRemovedOnCancel() async throws {
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())

        groupDetail.didTapMember()
        await waitUntil { self.nav.topViewController is UserProfileViewController }

        await flushUIKit()
        nav.popViewController(animated: false) // back from first step = cancel
        // Wait for session removal directly — avoids timing ambiguity with nav stack check.
        await waitUntil { self.kit.activeSessions.isEmpty }

        XCTAssertTrue(kit.activeSessions.isEmpty,
                      "Session table must be empty after flow is cancelled")
    }

    // T10c: session is removed after flow fails
    func testT10_sessionRemovedOnFail() async throws {
        fakeSdk.shouldFail = true
        // Use a flow event to anchor the assertion: removeSession is called before
        // emitFlowEvent in the runner, so when the event fires the session is gone.
        var eventReceived = false
        kit.onFlowEvent { _ in eventReceived = true }

        groupDetail.didTapMember()

        await waitUntil { eventReceived }

        XCTAssertTrue(kit.activeSessions.isEmpty,
                      "Session table must be empty after flow fails")
    }
}
