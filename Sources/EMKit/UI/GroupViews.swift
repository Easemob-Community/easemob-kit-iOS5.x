import UIKit

// MARK: - 群列表页面

/// 一期群列表页面（对应 PageIds.groupList）
@MainActor
public final class GroupListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var groups: [Group] = []

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "群聊"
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

        SdkBridge.shared.subscribeGroups { [weak self] list in
            self?.groups = list
            self?.tableView.reloadData()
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
}

extension GroupListViewController: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let group = groups[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = group.name ?? group.groupId
        cell.detailTextLabel?.text = "群 ID: \(group.groupId) · \(group.memberCount) 人"
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let group = groups[indexPath.row]
        let chatVC = ChatViewController(conversationId: group.groupId, conversationType: .group, kit: kit)
        navigationController?.pushViewController(chatVC, animated: true)
    }
}

// MARK: - 群详情页面

/// 一期群详情页面（对应 PageIds.groupDetail）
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
        self.title = "群详情"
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
        section == 0 ? 3 : 2
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        if indexPath.section == 0 {
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "群名称"
                cell.detailTextLabel?.text = group?.name ?? groupId
            case 1:
                cell.textLabel?.text = "群成员"
                cell.detailTextLabel?.text = "\(group?.memberCount ?? 0) 人"
                cell.accessoryType = .disclosureIndicator
            default:
                cell.textLabel?.text = "群公告"
                cell.detailTextLabel?.text = group?.announcement ?? "暂无"
            }
        } else {
            if indexPath.row == 0 {
                cell.textLabel?.text = "退出群聊"
                cell.textLabel?.textColor = .systemOrange
            } else {
                cell.textLabel?.text = "解散群聊"
                cell.textLabel?.textColor = .systemRed
            }
        }
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 && indexPath.row == 1 {
            navigationController?.pushViewController(GroupMemberListViewController(groupId: groupId, kit: kit), animated: true)
        } else if indexPath.section == 1 {
            let isDestroy = indexPath.row == 1
            Task { [weak self] in
                guard let self else { return }
                let ctx = self.kit.makeInternalCtx(flowName: isDestroy ? FlowNames.groupDestroyFlow : FlowNames.groupLeaveFlow, groupId: self.groupId)
                if isDestroy {
                    try? await self.kit.run(Ops.groupDestroy, GroupDestroyInput(groupId: self.groupId), ctx: ctx)
                } else {
                    try? await self.kit.run(Ops.groupLeave, GroupLeaveInput(groupId: self.groupId), ctx: ctx)
                }
                self.navigationController?.popToRootViewController(animated: true)
            }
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
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = member.userId
        cell.detailTextLabel?.text = member.role.rawValue
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let member = members[indexPath.row]
        let vc = UserProfilePageViewController(user: User(userId: member.userId), kit: kit)
        navigationController?.pushViewController(vc, animated: true)
    }
}
