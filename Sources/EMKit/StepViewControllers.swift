import UIKit

// MARK: - UserProfileViewController (step: userProfile)

/// Extends KitBaseViewController<Void>: "加好友" calls complete(()) to signal ok.
/// Back detection lives in KitBaseViewController.viewDidDisappear — no extra logic needed here.
public final class UserProfileViewController: KitBaseViewController<Void> {
    public let userId: String
    public private(set) lazy var addFriendButton: UIButton = {
        let b = UIButton(type: .system)
        b.setTitle("加好友", for: .normal)
        b.accessibilityIdentifier = "addFriendButton"
        return b
    }()

    public init(userId: String) {
        self.userId = userId
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "用户详情"

        let label = UILabel()
        label.text = "用户：\(userId)"
        label.translatesAutoresizingMaskIntoConstraints = false
        addFriendButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        view.addSubview(addFriendButton)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            addFriendButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            addFriendButton.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 20),
        ])
        addFriendButton.addTarget(self, action: #selector(didTapAdd), for: .touchUpInside)
    }

    @objc public func didTapAdd() { complete(()) }

    /// Test entry point: simulates "加好友" tap without UIKit event machinery.
    public func simulateTapAddFriend() { complete(()) }
}

// MARK: - RequestComposeViewController (step: requestCompose)

/// Extends KitBaseViewController<String>: "发送" calls complete(reason) to signal ok.
///
/// Draft preservation:
/// - Opened with initialReason pre-filled in reasonField.
/// - onDraftChange injected by RequestComposeStep; RequestComposeViewController calls it
///   in willSignalBack() — only when the user backs out (not when sending).
/// - This avoids touching the session directly in the VC (the step owns that mapping).
/// - In tests, setting reasonField.text directly works because willSignalBack reads it
///   synchronously in viewDidDisappear, before the .back continuation resumes.
public final class RequestComposeViewController: KitBaseViewController<String> {
    public private(set) lazy var reasonField: UITextField = {
        let f = UITextField()
        f.placeholder = "申请理由"
        f.borderStyle = .roundedRect
        f.accessibilityIdentifier = "reasonField"
        return f
    }()
    public private(set) lazy var sendButton: UIButton = {
        let b = UIButton(type: .system)
        b.setTitle("发送", for: .normal)
        b.accessibilityIdentifier = "sendButton"
        return b
    }()

    /// Injected by step. Called with the current draft text when the user backs out.
    public var onDraftChange: ((String) -> Void)?

    private let initialReason: String?

    public init(initialReason: String? = nil) {
        self.initialReason = initialReason
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "好友申请"
        reasonField.text = initialReason
        reasonField.translatesAutoresizingMaskIntoConstraints = false
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(reasonField)
        view.addSubview(sendButton)
        NSLayoutConstraint.activate([
            reasonField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            reasonField.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            reasonField.widthAnchor.constraint(equalToConstant: 240),
            sendButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            sendButton.topAnchor.constraint(equalTo: reasonField.bottomAnchor, constant: 20),
        ])
        sendButton.addTarget(self, action: #selector(didTapSend), for: .touchUpInside)
    }

    @objc public func didTapSend() { complete(reasonField.text ?? "") }

    /// Test entry point: sets the reason field and simulates "发送" tap.
    public func simulateTapSend(reason: String? = nil) {
        if let r = reason { reasonField.text = r }
        complete(reasonField.text ?? "")
    }

    /// Called by KitBaseViewController.viewDidDisappear only on back (not on complete).
    /// Saves current draft via onDraftChange so the step can persist it in session.data.
    public override func willSignalBack() {
        onDraftChange?(reasonField.text ?? "")
    }
}
