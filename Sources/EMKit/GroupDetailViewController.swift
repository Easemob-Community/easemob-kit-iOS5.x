import UIKit

/// The "group detail" page that hosts the member button.
/// On tap, emits groupMember.tap intent; if unhandled, runs contact.add flow.
/// Creates an EmFlowSession and UIKitNavAdapter and hands them to EmFlowRunner.
public final class GroupDetailViewController: UIViewController {
    public let groupId: String
    public let userId: String
    private let kit: Kit

    /// Injected nav for test environments where self.navigationController may be nil.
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

    /// Provide the nav controller for test environments.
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

        // Create typed session in kit's session table.
        let data = ContactAddData(groupId: payload.groupId, userId: payload.userId)
        let session = kit.createSession(flowName: contactAddFlowName, data: data)
        let ctx = FlowContext(session: session)

        // Navigation adapter: all UIKit nav API lives here.
        let adapter = UIKitNavAdapter(nav: nav)

        let runner = EmFlowRunner(
            flow: kit.flows[contactAddFlowName],
            adapter: adapter,
            ctx: ctx,
            kit: kit
        )
        // Runner handles pop-to-entry, session removal, and flow event emission.
        await runner.run()
    }
}
