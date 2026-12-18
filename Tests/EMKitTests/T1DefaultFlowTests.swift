import XCTest
import UIKit
@testable import EMKit

// MARK: - T1: Default flow

@MainActor
final class T1DefaultFlowTests: EMKitTestCase {

    func testT1_defaultFlow() async throws {
        var listenedOutput: SendRequestOutput?
        kit.on(contactSendRequest) { _, output in
            listenedOutput = output
        }

        // Tap member button
        groupDetail.didTapMember()

        // Wait for FakeSdk to be called
        await waitUntil { self.fakeSdk.calls.count == 1 }

        XCTAssertEqual(fakeSdk.calls.count, 1)
        XCTAssertEqual(fakeSdk.calls[0].userId, "u1")
        XCTAssertNil(fakeSdk.calls[0].reason, "Default flow has no reason")

        // on() listener should fire
        await waitUntil { listenedOutput != nil }
        XCTAssertNotNil(listenedOutput)
        XCTAssertTrue(listenedOutput!.requestId.hasPrefix("req-"))

        // Nav stack should be back to just groupDetail
        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssertEqual(nav.viewControllers.count, 1)
        XCTAssert(nav.topViewController === groupDetail)
    }
}
