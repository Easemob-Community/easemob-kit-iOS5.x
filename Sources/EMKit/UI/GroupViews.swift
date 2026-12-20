import UIKit

// MARK: - 发起群聊页面（多选好友建群）

/// 发起群聊页面：输入群名称并从好友列表勾选成员，避免手打逗号分隔 ID
@MainActor
public final class CreateGroupViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let kit: Kit
    private let nameField = UITextField()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var contacts: [User] = []
    private var selectedIds: Set<String> = []
    private var createBarBtn: UIBarButtonItem!

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "发起群聊"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        createBarBtn = UIBarButtonItem(title: "创建", style: .done, target: self, action: #selector(didTapCreate))
        createBarBtn.tintColor = kit.theme.primaryColor
        navigationItem.rightBarButtonItem = createBarBtn

        let nameCard = UIView()
        nameCard.backgroundColor = kit.theme.surfaceColor
        nameCard.translatesAutoresizingMaskIntoConstraints = false

        let nameTitle = UILabel()
        nameTitle.text = "群名称"
        nameTitle.font = .systemFont(ofSize: 13, weight: .medium)
        nameTitle.textColor = kit.theme.mutedColor
        nameTitle.translatesAutoresizingMaskIntoConstraints = false

        nameField.placeholder = "请输入群聊名称（如：项目讨论组）"
        nameField.font = .systemFont(ofSize: 15)
        nameField.textColor = kit.theme.incomingTextColor
        nameField.backgroundColor = kit.theme.backgroundColor
        nameField.layer.cornerRadius = 10
        nameField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        nameField.leftViewMode = .always
        nameField.clearButtonMode = .whileEditing
        nameField.translatesAutoresizingMaskIntoConstraints = false

        let sectionHint = UILabel()
        sectionHint.text = "选择群成员（可多选，也可直接创建空群）"
        sectionHint.font = .systemFont(ofSize: 12.5)
        sectionHint.textColor = kit.theme.mutedColor
        sectionHint.translatesAutoresizingMaskIntoConstraints = false

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 60
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = "暂无好友可选，可直接填写群名称创建群聊"
        emptyLabel.font = .systemFont(ofSize: 13.5)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(nameCard)
        nameCard.addSubview(nameTitle)
        nameCard.addSubview(nameField)
        view.addSubview(sectionHint)
        view.addSubview(tableView)
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            nameCard.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            nameCard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            nameCard.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            nameTitle.topAnchor.constraint(equalTo: nameCard.topAnchor, constant: 12),
            nameTitle.leadingAnchor.constraint(equalTo: nameCard.leadingAnchor, constant: 16),

            nameField.topAnchor.constraint(equalTo: nameTitle.bottomAnchor, constant: 6),
            nameField.leadingAnchor.constraint(equalTo: nameCard.leadingAnchor, constant: 16),
            nameField.trailingAnchor.constraint(equalTo: nameCard.trailingAnchor, constant: -16),
            nameField.bottomAnchor.constraint(equalTo: nameCard.bottomAnchor, constant: -14),
            nameField.heightAnchor.constraint(equalToConstant: 42),

            sectionHint.topAnchor.constraint(equalTo: nameCard.bottomAnchor, constant: 12),
            sectionHint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),

            tableView.topAnchor.constraint(equalTo: sectionHint.bottomAnchor, constant: 8),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: tableView.topAnchor, constant: 40),
        ])

        SdkBridge.shared.subscribeContacts { [weak self] list in
            guard let self else { return }
            self.contacts = list
            self.emptyLabel.isHidden = !list.isEmpty
            self.tableView.reloadData()
        }
    }

    private func updateCreateTitle() {
        createBarBtn.title = selectedIds.isEmpty ? "创建" : "创建(\(selectedIds.count))"
    }

    @objc private func didTapCreate() {
        nameField.resignFirstResponder()
        let rawName = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let groupName = rawName.isEmpty ? "新建群聊" : rawName
        createBarBtn.isEnabled = false

        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.groupCreateFlow)
            do {
                let out = try await self.kit.run(
                    Ops.groupCreate,
                    GroupCreateInput(name: groupName, memberIds: Array(self.selectedIds), allowMemberInvite: true),
                    ctx: ctx
                )
                let chatVC = ChatViewController(conversationId: out.groupId, conversationType: .group, displayName: groupName, kit: self.kit)
                chatVC.hidesBottomBarWhenPushed = true
                if var vcs = self.navigationController?.viewControllers {
                    vcs.removeLast()
                    vcs.append(chatVC)
                    self.navigationController?.setViewControllers(vcs, animated: true)
                } else {
                    self.navigationController?.pushViewController(chatVC, animated: true)
                }
            } catch {
                self.createBarBtn.isEnabled = true
                EMToast.show("创建群聊失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        contacts.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let user = contacts[indexPath.row]
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        cell.configure(
            title: user.nickname ?? user.userId,
            subtitle: "ID: \(user.userId)",
            avatarUrl: user.avatarUrl,
            seed: user.userId,
            theme: kit.theme
        )
        let isSelected = selectedIds.contains(user.userId)
        let imgName = isSelected ? "checkmark.circle.fill" : "circle"
        let checkView = UIImageView(image: UIImage(systemName: imgName))
        checkView.tintColor = isSelected ? kit.theme.primaryColor : kit.theme.mutedColor
        cell.accessoryView = checkView
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let uid = contacts[indexPath.row].userId
        if selectedIds.contains(uid) {
            selectedIds.remove(uid)
        } else {
            selectedIds.insert(uid)
        }
        updateCreateTitle()
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}

// MARK: - 群列表页面

/// 一期群列表页面（对应 PageIds.groupList）
@MainActor
public final class GroupListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var groups: [Group] = []

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "我的群聊"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "plus"),
            style: .plain,
            target: self,
            action: #selector(didTapCreateGroup)
        )

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 64
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = "暂未加入任何群聊\n点击右上角「+」创建群聊"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(tableView)
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -20),
        ])

        SdkBridge.shared.subscribeGroups { [weak self] list in
            guard let self else { return }
            self.groups = list
            self.emptyLabel.isHidden = !list.isEmpty
            self.tableView.reloadData()
        }

        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.kit.run(
                Ops.groupLoadJoined,
                GroupLoadJoinedInput(),
                ctx: self.kit.makeInternalCtx(flowName: PageIds.groupList)
            )
        }
    }

    @objc private func didTapCreateGroup() {
        let vc = CreateGroupViewController(kit: kit)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }
}

extension GroupListViewController: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let group = groups[indexPath.row]
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        cell.configure(
            title: group.name ?? group.groupId,
            subtitle: "群 ID: \(group.groupId) · \(group.memberCount) 人",
            avatarUrl: nil,
            seed: group.groupId,
            theme: kit.theme
        )
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let group = groups[indexPath.row]
        let chatVC = ChatViewController(conversationId: group.groupId, conversationType: .group, displayName: group.name, kit: kit)
        chatVC.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(chatVC, animated: true)
    }
}

// MARK: - 群详情页面

/// 一期群详情页面（对应 PageIds.groupDetail，对齐设计稿 07，危险操作带二次确认）
@MainActor
public final class GroupInfoDetailViewController: UIViewController {

    private let groupId: String
    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var group: Group?

    public init(groupId: String, kit: Kit = .shared) {
        self.groupId = groupId
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "群聊资料"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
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

        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.groupDetail, groupId: self.groupId)
            if let out = try? await self.kit.run(Ops.groupFetchInfo, GroupFetchInfoInput(groupId: self.groupId), ctx: ctx) {
                self.group = out.group
                self.tableView.reloadData()
            }
        }
    }
}

extension GroupInfoDetailViewController: UITableViewDataSource, UITableViewDelegate {
    public func numberOfSections(in tableView: UITableView) -> Int { 2 }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 4 : 2
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        cell.textLabel?.textColor = kit.theme.incomingTextColor
        cell.detailTextLabel?.textColor = kit.theme.mutedColor

        if indexPath.section == 0 {
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "群名称"
                cell.detailTextLabel?.text = group?.name ?? groupId
            case 1:
                cell.textLabel?.text = "群 ID"
                cell.detailTextLabel?.text = groupId
            case 2:
                cell.textLabel?.text = "群成员"
                cell.detailTextLabel?.text = "\(group?.memberCount ?? 0) 人"
                cell.accessoryType = .disclosureIndicator
            default:
                cell.textLabel?.text = "群公告"
                cell.detailTextLabel?.text = (group?.announcement?.isEmpty == false) ? group?.announcement : "暂无"
            }
        } else {
            cell.textLabel?.textAlignment = .center
            if indexPath.row == 0 {
                cell.textLabel?.text = "退出群聊"
                cell.textLabel?.textColor = UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1)
            } else {
                cell.textLabel?.text = "解散群聊"
                cell.textLabel?.textColor = kit.theme.badgeColor
            }
        }
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 && indexPath.row == 2 {
            let vc = GroupMemberListViewController(groupId: groupId, kit: kit)
            vc.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(vc, animated: true)
        } else if indexPath.section == 1 {
            let isDestroy = indexPath.row == 1
            let title = isDestroy ? "解散群聊" : "退出群聊"
            let msg = isDestroy ? "解散后所有成员将被移出，确定继续？" : "确定退出当前群聊？"
            let alert = UIAlertController(title: title, message: msg, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: title, style: .destructive) { [weak self] _ in
                guard let self else { return }
                Task {
                    let ctx = self.kit.makeInternalCtx(flowName: isDestroy ? FlowNames.groupDestroyFlow : FlowNames.groupLeaveFlow, groupId: self.groupId)
                    if isDestroy {
                        try? await self.kit.run(Ops.groupDestroy, GroupDestroyInput(groupId: self.groupId), ctx: ctx)
                    } else {
                        try? await self.kit.run(Ops.groupLeave, GroupLeaveInput(groupId: self.groupId), ctx: ctx)
                    }
                    self.navigationController?.popToRootViewController(animated: true)
                }
            })
            present(alert, animated: true)
        }
    }
}

// MARK: - 群成员列表页面

/// 一期群成员列表页面（对应 PageIds.groupMemberList）
@MainActor
public final class GroupMemberListViewController: UIViewController {

    private let groupId: String
    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var members: [GroupMember] = []

    public init(groupId: String, kit: Kit = .shared) {
        self.groupId = groupId
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "群成员"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 60
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.groupMemberList, groupId: self.groupId)
            if let out = try? await self.kit.run(Ops.groupLoadMembers, GroupLoadMembersInput(groupId: self.groupId), ctx: ctx) {
                self.members = out.items
                self.tableView.reloadData()
            }
        }
    }
}

extension GroupMemberListViewController: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        members.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let member = members[indexPath.row]
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        let roleText: String
        switch member.role {
        case .owner: roleText = "群主"
        case .admin: roleText = "管理员"
        case .member: roleText = "成员"
        }
        cell.configure(
            title: member.userId,
            subtitle: roleText,
            avatarUrl: nil,
            seed: member.userId,
            theme: kit.theme
        )
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let member = members[indexPath.row]
        let vc = UserProfilePageViewController(user: User(userId: member.userId), kit: kit)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }
}
