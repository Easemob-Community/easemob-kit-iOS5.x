import XCTest
import UIKit
@testable import EMKit

// MARK: - T7: Intent rebind — host handler fires, flow does not run

@MainActor
final class T7IntentRebindTests: EMKitTestCase {

    func testT7_intentRebind() async throws {
        var receivedPayload: GroupMemberPayload?

        kit.intents.bind(groupMemberTap) { payload in
            receivedPayload = payload
        }

        groupDetail.didTapMember()

        await waitUntil { receivedPayload != nil }

        XCTAssertEqual(receivedPayload?.groupId, "g1")
        XCTAssertEqual(receivedPayload?.userId, "u1")
        XCTAssertEqual(fakeSdk.calls.count, 0, "Flow must not run when intent is rebound")

        // Nav stack unchanged
        XCTAssertEqual(nav.viewControllers.count, 1)
        XCTAssert(nav.topViewController === groupDetail)
    }
}
