import XCTest
import UIKit
@testable import EMKit

// MARK: - Host page used in T5

/// Extends KitBaseViewController<String> so the standard adapter push/back mechanism applies.
/// Host calls complete("from host") to signal ok; system back signals .back as usual.
final class HostComposeVC: KitBaseViewController<String> {
    private(set) lazy var doneButton: UIButton = {
        let b = UIButton(type: .system)
        b.setTitle("Host Done", for: .normal)
        b.accessibilityIdentifier = "hostDoneButton"
        return b
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(doneButton)
        NSLayoutConstraint.activate([
            doneButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            doneButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        doneButton.addTarget(self, action: #selector(didTap), for: .touchUpInside)
    }

    @objc func didTap() { complete("from host") }

    /// Test entry point.
    func simulateDone() { complete("from host") }
}

// MARK: - T5: Host page replaces requestCompose step via HostStep / presentForResult

@MainActor
final class T5HostStepTests: EMKitTestCase {

    override func setUp() async throws {
        try await super.setUp()
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: UserProfileStep())
        kit.flows[contactAddFlowName].insertBefore(stepId: "send", step: RequestComposeStep())

        // Replace requestCompose step with a host-provided KitBaseViewController<String>.
        kit.flows[contactAddFlowName].replace(stepId: "requestCompose", with: HostStep<String>(
            id: "requestCompose",
            makeVC: { HostComposeVC() },
            mapOutput: { value, ctx in
                ctx.data.reason = value
            }
        ))
    }

    func testT5_hostStep() async throws {
        groupDetail.didTapMember()

        await waitUntil { self.nav.topViewController is UserProfileViewController }
        guard let profileVC = nav.topViewController as? UserProfileViewController else {
            XCTFail("Expected UserProfileViewController"); return
        }
        profileVC.simulateTapAddFriend()

        await waitUntil { self.nav.topViewController is HostComposeVC }
        guard let hostVC = nav.topViewController as? HostComposeVC else {
            XCTFail("Expected HostComposeVC, got \(type(of: nav.topViewController!))"); return
        }
        hostVC.simulateDone()

        await waitUntil { self.fakeSdk.calls.count == 1 }
        XCTAssertEqual(fakeSdk.calls.count, 1)
        XCTAssertEqual(fakeSdk.calls[0].reason, "from host")

        await waitUntil { self.nav.viewControllers.count == 1 }
        XCTAssert(nav.topViewController === groupDetail)
    }
}
