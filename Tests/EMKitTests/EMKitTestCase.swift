import XCTest
import UIKit
@testable import EMKit

// MARK: - Test helpers

/// Yield the main actor repeatedly until `condition` returns true or `timeout` elapses.
/// Each iteration does one Task.yield() (lets @MainActor Swift tasks run one step)
/// plus a 5 ms DispatchQueue.main.asyncAfter to let UIKit process its run loop.
/// When the condition first becomes true, we do one final asyncAfter before returning
/// so that UIKit can flush deferred lifecycle callbacks (viewWillAppear, didShow) that
/// arise when a VC is pushed from inside a Swift Concurrency task; without this pause
/// the caller's next UIKit call (e.g. popViewController) would race those callbacks.
@MainActor
func waitUntil(
    timeout: TimeInterval = 5.0,
    condition: @escaping @MainActor () -> Bool
) async {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() {
            // Final run-loop tick to flush deferred UIKit push-lifecycle callbacks.
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { cont.resume() }
            }
            return
        }
        // Yield once to let pending @MainActor Swift Concurrency tasks make progress.
        await Task.yield()
        if condition() {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { cont.resume() }
            }
            return
        }
        // Then suspend 5ms via a continuation backed by DispatchQueue.main.asyncAfter,
        // which lets the UIKit run loop process view loading and transitions.
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { cont.resume() }
        }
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
        kit = Kit()
        fakeSdk = FakeSdk()

        // Register default contact.sendRequest implementation
        let sdk = fakeSdk!
        kit.register(contactSendRequest) { input, _ in
            let reqId = sdk.sendFriendRequest(userId: input.userId, reason: input.reason)
            return SendRequestOutput(requestId: reqId)
        }

        // Set up default contact.add flow with just the send step
        kit.flows[contactAddFlowName].append(SendStep(kit: kit))

        // Create nav hierarchy
        groupDetail = GroupDetailViewController(groupId: "g1", userId: "u1", kit: kit)
        nav = UINavigationController(rootViewController: groupDetail)
        groupDetail.setNavigationController(nav)

        // Install back-detection delegate
        KitNavDelegate.install(on: nav)

        // Put in a window so layout is real
        window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = nav
        window.makeKeyAndVisible()

        // Wait for VC to appear
        await waitUntil { self.nav.viewControllers.count == 1 }
    }

    override func tearDown() async throws {
        window.rootViewController = nil
        window.isHidden = true
        window = nil
        nav = nil
        groupDetail = nil
        kit = nil
        fakeSdk = nil
        try await super.tearDown()
    }
}
