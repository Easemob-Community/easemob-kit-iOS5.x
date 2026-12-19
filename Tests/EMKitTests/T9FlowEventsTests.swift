import XCTest
import UIKit
@testable import EMKit

// MARK: - T9: Flow lifecycle events (completed / cancelled / failed)

@MainActor
final class T9FlowEventsTests: EMKitTestCase {

    // T9a: successful flow emits flow.completed
    func testT9_completed() async throws {
        var events: [FlowEvent] = []
        kit.onFlowEvent { events.append($0) }

        groupDetail.didTapMember()

        await waitUntil { !events.isEmpty }

        XCTAssertEqual(events.count, 1)
        if case .completed(let flowName, _) = events[0] {
            XCTAssertEqual(flowName, contactAddFlowName)
        } else {
            XCTFail("Expected .completed, got \(events[0])")
        }
    }

    // T9b: cancellation emits flow.cancelled
    // Set up a UI step; user backs out from the first step (= cancel).
    func testT9_cancelled() async throws {
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())

        var events: [FlowEvent] = []
        kit.onFlowEvent { events.append($0) }

        groupDetail.didTapMember()

        await waitUntil { self.nav.topViewController is UserProfileViewController }
        await flushUIKit()
        nav.popViewController(animated: false) // back from first step = cancel

        await waitUntil { !events.isEmpty }

        XCTAssertEqual(events.count, 1)
        if case .cancelled(let flowName, _) = events[0] {
            XCTAssertEqual(flowName, contactAddFlowName)
        } else {
            XCTFail("Expected .cancelled, got \(events[0])")
        }
    }

    // T9c: SDK failure emits flow.failed
    func testT9_failed() async throws {
        fakeSdk.shouldFail = true

        var events: [FlowEvent] = []
        kit.onFlowEvent { events.append($0) }

        groupDetail.didTapMember()

        await waitUntil { !events.isEmpty }

        XCTAssertEqual(events.count, 1)
        if case .failed(let flowName, _, _) = events[0] {
            XCTAssertEqual(flowName, contactAddFlowName)
        } else {
            XCTFail("Expected .failed, got \(events[0])")
        }

        // FakeSdk was not called successfully
        XCTAssertEqual(fakeSdk.calls.count, 0)
    }
}
