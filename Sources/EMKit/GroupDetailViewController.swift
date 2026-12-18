import UIKit

/// The "group detail" page that hosts the member button, emitting groupMember.tap on tap.
public final class GroupDetailViewController: UIViewController {
    public let groupId: String
    public let userId: String
    private let kit: Kit
    /// Injected nav controller — used instead of self.navigationController for test reliability.
    private weak var injectedNav: UINavigationController?

    public private(set) lazy var memberButton: UIButton = {
        let b = UIButton(type: .system)
        b.setTitle("成员：\(userId)", for: .normal)
        b.accessibilityIdentifier = "memberButton"
        return b
    }()

    public init(groupId: String, userId: String, kit: Kit) {
        self.groupId = groupId
        self.userId = userId
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Call this after embedding in a UINavigationController.
    public func setNavigationController(_ nav: UINavigationController) {
        injectedNav = nav
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "群详情"

        memberButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(memberButton)
        NSLayoutConstraint.activate([
            memberButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            memberButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        memberButton.addTarget(self, action: #selector(didTapMember), for: .touchUpInside)
    }

    @objc public func didTapMember() {
        let payload = GroupMemberPayload(groupId: groupId, userId: userId)
        Task { @MainActor in
            let consumed = await self.kit.intents.emit(groupMemberTap, payload)
            if !consumed {
                await self.runContactAddFlow(payload: payload)
            }
        }
    }

    @MainActor
    private func runContactAddFlow(payload: GroupMemberPayload) async {
        guard let nav = injectedNav ?? navigationController else { return }
        let ctx = FlowContext()
        ctx.data["userId"] = payload.userId
        ctx.data["groupId"] = payload.groupId

        let entryCount = nav.viewControllers.count

        let flow = kit.flows[contactAddFlowName]
        let runner = FlowRunner(flow: flow, nav: nav, ctx: ctx)
        await runner.run()

        // Pop any VCs pushed by the flow back to group detail
        if nav.viewControllers.count > entryCount {
            nav.popToViewController(nav.viewControllers[entryCount - 1], animated: false)
        }
    }
}
