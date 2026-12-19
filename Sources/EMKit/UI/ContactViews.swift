import UIKit

// MARK: - 通讯录页面

/// 一期通讯录页面（对应 PageIds.contactList）
@MainActor
public final class ContactListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var contacts: [User] = []
    private var pendingRequestCount: Int = 0

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "通讯录"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "加好友",
            style: .plain,
            target: self,
            action: #selector(didTapAddContact)
        )

        tableView.dataSource = self
        tableView.delegate = self
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        SdkBridge.shared.subscribeContacts { [weak self] list in
            self?.contacts = list
            self?.tableView.reloadData()
        }
        SdkBridge.shared.subscribeContactRequests { [weak self] reqs in
            self?.pendingRequestCount = reqs.filter { $0.status == .pending }.count
            self?.tableView.reloadData()
        }
    }

    @objc private func didTapAddContact() {
        let alert = UIAlertController(title: "添加好友", message: "输入对方用户 ID 与申请附言", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "用户 ID" }
        alert.addTextField { $0.placeholder = "申请附言（可选）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "发送申请", style: .default) { [weak self] _ in
            guard let self, let uid = alert.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty else { return }
            let reason = alert.textFields?[1].text
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.contactAddFlow, userId: uid)
                try? await self.kit.run(Ops.contactSendRequest, ContactSendRequestInput(userId: uid, reason: reason), ctx: ctx)
            }
        })
        present(alert, animated: true)
    }
}

extension ContactListViewController: UITableViewDataSource, UITableViewDelegate {
    public func numberOfSections(in tableView: UITableView) -> Int { 2 }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 2 : contacts.count
    }

    public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : "好友 (\(contacts.count))"
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                cell.textLabel?.text = "新的好友申请"
                cell.detailTextLabel?.text = pendingRequestCount > 0 ? "\(pendingRequestCount) 条待处理" : nil
            } else {
                cell.textLabel?.text = "我的群聊"
            }
        } else {
            let user = contacts[indexPath.row]
            cell.textLabel?.text = user.nickname ?? user.userId
            cell.detailTextLabel?.text = user.userId
        }
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                navigationController?.pushViewController(ContactRequestListViewController(kit: kit), animated: true)
            } else {
                navigationController?.pushViewController(GroupListViewController(kit: kit), animated: true)
            }
        } else {
            let user = contacts[indexPath.row]
            navigationController?.pushViewController(UserProfilePageViewController(user: user, kit: kit), animated: true)
        }
    }
}

// MARK: - 好友申请列表页面

/// 一期好友申请列表页面（对应 PageIds.contactRequestList）
@MainActor
public final class ContactRequestListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var requests: [ContactRequest] = []

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "好友申请"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.dataSource = self
        tableView.delegate = self
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        SdkBridge.shared.subscribeContactRequests { [weak self] list in
            self?.requests = list
            self?.tableView.reloadData()
        }
    }
}

extension ContactRequestListViewController: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        requests.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let req = requests[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = req.nickname ?? req.userId
        cell.detailTextLabel?.text = "\(req.reason ?? "请求添加你为好友") · [\(req.status.rawValue)]"
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let req = requests[indexPath.row]
        guard req.status == .pending else { return }
        let sheet = UIAlertController(title: "好友申请", message: req.userId, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "同意", style: .default) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.contactRequestList, userId: req.userId)
                try? await self.kit.run(Ops.contactAcceptRequest, ContactAcceptRequestInput(userId: req.userId), ctx: ctx)
            }
        })
        sheet.addAction(UIAlertAction(title: "拒绝", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.contactRequestList, userId: req.userId)
                try? await self.kit.run(Ops.contactDeclineRequest, ContactDeclineRequestInput(userId: req.userId), ctx: ctx)
            }
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }
}

// MARK: - 用户资料页

/// 一期用户资料页（对应 PageIds.userProfile）
@MainActor
public final class UserProfilePageViewController: UIViewController {

    private let user: User
    private let kit: Kit

    public init(user: User, kit: Kit = .shared) {
        self.user = user
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "用户资料"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        let nameLabel = UILabel()
        nameLabel.text = user.nickname ?? user.userId
        nameLabel.font = .systemFont(ofSize: 22, weight: .bold)
        nameLabel.textAlignment = .center

        let idLabel = UILabel()
        idLabel.text = "ID: \(user.userId)"
        idLabel.font = .systemFont(ofSize: 14)
        idLabel.textColor = .secondaryLabel
        idLabel.textAlignment = .center

        let sendBtn = UIButton(type: .system)
        sendBtn.setTitle("发消息", for: .normal)
        sendBtn.backgroundColor = kit.theme.primaryColor
        sendBtn.setTitleColor(.white, for: .normal)
        sendBtn.layer.cornerRadius = 10
        sendBtn.heightAnchor.constraint(equalToConstant: 44).isActive = true
        sendBtn.addTarget(self, action: #selector(didTapSendMessage), for: .touchUpInside)

        let removeBtn = UIButton(type: .system)
        removeBtn.setTitle("删除好友", for: .normal)
        removeBtn.setTitleColor(.systemRed, for: .normal)
        removeBtn.heightAnchor.constraint(equalToConstant: 44).isActive = true
        removeBtn.addTarget(self, action: #selector(didTapRemoveContact), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [nameLabel, idLabel, sendBtn, removeBtn])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 40),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])
    }

    @objc private func didTapSendMessage() {
        let chatVC = ChatViewController(conversationId: user.userId, conversationType: .single, kit: kit)
        navigationController?.pushViewController(chatVC, animated: true)
    }

    @objc private func didTapRemoveContact() {
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.contactRemoveFlow, userId: self.user.userId)
            try? await self.kit.run(Ops.contactRemove, ContactRemoveInput(userId: self.user.userId), ctx: ctx)
            self.navigationController?.popViewController(animated: true)
        }
    }
}
