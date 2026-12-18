import XCTest
import UIKit
@testable import EMKit

// MARK: - T6: Override contact.sendRequest — FakeSdk not called, on() receives "host-1"

@MainActor
final class T6OverrideTests: EMKitTestCase {

    func testT6_override() async throws {
        var listenedOutput: SendRequestOutput?
        kit.on(contactSendRequest) { _, output in
            listenedOutput = output
        }

        // Override: skip FakeSdk, return fixed requestId
        kit.override(contactSendRequest) { _, _ in
            return SendRequestOutput(requestId: "host-1")
        }

        groupDetail.didTapMember()

        await waitUntil { listenedOutput != nil }

        XCTAssertEqual(fakeSdk.calls.count, 0, "FakeSdk must not be called")
        XCTAssertEqual(listenedOutput?.requestId, "host-1")

        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssert(nav.topViewController === groupDetail)
    }
}
