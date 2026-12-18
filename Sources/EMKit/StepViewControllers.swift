import UIKit

// MARK: - UserProfileViewController (step: userProfile)

public final class UserProfileViewController: UIViewController {
    public let userId: String
    private(set) public var onAddFriend: (() -> Void)?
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

    @objc public func didTapAdd() {
        onAddFriend?()
    }

    public func setOnAddFriend(_ handler: @escaping () -> Void) {
        onAddFriend = handler
    }

    /// Test entry point: simulates "加好友" tap without UIKit event machinery.
    public func simulateTapAddFriend() {
        onAddFriend?()
    }

    /// Fire onPop when this VC is actually popped off the navigation stack.
    /// viewDidDisappear with isMovingFromParent is reliable for animated:false pops
    /// even when called from tests or from Swift Concurrency tasks — unlike
    /// UINavigationControllerDelegate.didShow which UIKit can defer in those contexts.
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent {
            onPop?()
        }
    }
}

// MARK: - RequestComposeViewController (step: requestCompose)

public final class RequestComposeViewController: UIViewController {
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

    private var onSend: ((String) -> Void)?

    public init(initialReason: String? = nil) {
        super.init(nibName: nil, bundle: nil)
        self._initialReason = initialReason
    }
    private var _initialReason: String?
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "好友申请"

        reasonField.text = _initialReason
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

    @objc public func didTapSend() {
        onSend?(reasonField.text ?? "")
    }

    public func setOnSend(_ handler: @escaping (String) -> Void) {
        onSend = handler
    }

    /// Test entry point: simulates "发送" tap without UIKit event machinery.
    public func simulateTapSend(reason: String? = nil) {
        reasonField.text = reason ?? reasonField.text
        onSend?(reasonField.text ?? "")
    }

    /// Fire onPop when this VC is popped. viewDidDisappear+isMovingFromParent is
    /// reliable for animated:false pops regardless of UIKit delegate timing.
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent {
            onPop?()
        }
    }
}
