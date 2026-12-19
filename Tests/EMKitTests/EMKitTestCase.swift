import XCTest
import UIKit
@testable import EMKit

// MARK: - Test helpers

/// Wait on the main actor until `condition` returns true or `timeout` elapses.
/// Gives other Swift tasks one turn per iteration via Task.yield().
/// Does NOT flush the UIKit run loop — call flushUIKit() separately before popViewController
/// when the VC was pushed from inside a Swift Concurrency task.
@MainActor
func waitUntil(
    timeout: TimeInterval = 5.0,
    condition: @escaping @MainActor () -> Bool
) async {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline && !condition() {
        await Task.yield()
    }
}

/// Flush one UIKit run-loop cycle via a GCD main-queue hop.
///
/// **Why this is needed before popViewController on a task-pushed VC:**
/// When pushViewController(animated:false) runs inside a Swift Concurrency task
/// (e.g. inside adapter.push() awaited by EmFlowRunner), UIKit defers its own
/// lifecycle callbacks — viewWillAppear, viewDidAppear — to the NEXT run-loop cycle.
/// Task.yield() gives other Swift tasks a turn but does NOT drive the UIKit run loop.
/// If we pop immediately after detecting the pushed VC (via nav.topViewController),
/// UIKit may not have recorded the VC as "appeared", so viewDidDisappear+isMovingFromParent
/// might not fire — breaking the single back-detection mechanism.
///
/// One DispatchQueue.main.async hop (delay = 0, NOT asyncAfter) processes one run-loop
/// iteration, flushing UIKit's pending push-lifecycle callbacks. Only use this before
/// a programmatic pop from test code; do NOT call it before simulateTap*() since those
/// call complete() which handles the pop internally.
@MainActor
func flushUIKit() async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.async { cont.resume() }
    }
}

// MARK: - Base test case

@MainActor
class EMKitTestCase: XCTestCase {
    var kit: Kit!
    var fakeSdk: FakeSdk!
    var nav: UINavigationController!
    var window: UIWindow!
    var groupDetail: GroupDetailViewController!

    override func setUp() async throws {
        try await super.setUp()

        // Use singleton; reset clears all state between tests.
        kit = Kit.shared
        kit.reset()

        fakeSdk = FakeSdk()

        // Register default contact.sendRequest implementation.
        // Uses try because FakeSdk.sendFriendRequest now throws (for T9 fail test).
        let sdk = fakeSdk!
        kit.register(contactSendRequest) { input, _ in
            let reqId = try sdk.sendFriendRequest(userId: input.userId, reason: input.reason)
            return SendRequestOutput(requestId: reqId)
        }

        // Set up default contact.add flow with just the send step.
        kit.flows[contactAddFlowName].append(SendStep(kit: kit))

        // Create nav hierarchy.
        groupDetail = GroupDetailViewController(groupId: "g1", userId: "u1", kit: kit)
        nav = UINavigationController(rootViewController: groupDetail)
        groupDetail.setNavigationController(nav)

        // No KitNavDelegate: back detection is in KitBaseViewController.viewDidDisappear.

        window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = nav
        window.makeKeyAndVisible()

        await waitUntil { self.nav.viewControllers.count == 1 }
    }

    override func tearDown() async throws {
        window.rootViewController = nil
        window.isHidden = true
        window = nil
        nav = nil
        groupDetail = nil
        fakeSdk = nil
        kit = nil
        try await super.tearDown()
    }
}
