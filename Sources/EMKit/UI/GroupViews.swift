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

/// 一期群详情页面（对应 PageIds.groupDetail，对齐 Flutter 三段圆角卡片样式）
/// - 顶部卡片：群头像 + 群名称 + 群 ID（及可选群简介）
/// - 中间卡片：「群成员（人数 + 右箭头）」与「群话题（触发后续期 featureUnavailable 事件）」
/// - 底部卡片：红色「退出群聊 / 解散群聊」按钮（按群主身份自动切换，带二次确认）
@MainActor
public final class GroupInfoDetailViewController: UIViewController {

    private let groupId: String
    private let kit: Kit
    private var group: Group?

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    // 顶部群基础信息卡片控件
    private let groupAvatarView = EMAvatarView()
    private let groupNameLabel = UILabel()
    private let groupIdLabel = UILabel()
    private let groupDescLabel = UILabel()

    // 中间功能入口卡片控件
    private let memberCountLabel = UILabel()

    /// 自定义分区插槽容器（挂载 `SlotIds.groupDetailSections`，插在基础信息与底部危险操作之间）
    private let customSectionsStack = UIStackView()

    // 底部危险操作按钮
    private let dangerButton = UIButton(type: .system)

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
        if let nav = navigationController {
            kit.theme.applyNavigationBarAppearance(to: nav)
        }

        setupUI()
        // 先用内存缓存占位渲染，再异步拉取最新群详情
        group = SdkBridge.shared.groups.first(where: { $0.groupId == groupId })
        applyGroupData()

        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.groupDetail, groupId: self.groupId)
            if let out = try? await self.kit.run(Ops.groupFetchInfo, GroupFetchInfoInput(groupId: self.groupId), ctx: ctx) {
                self.group = out.group
                self.applyGroupData()
            }
        }
    }

    private func setupUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -24),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        // 1. 顶部圆角白卡片：群头像 + 群名称 + 群 ID
        let headerCard = makeCardView(cornerRadius: 14)

        groupAvatarView.translatesAutoresizingMaskIntoConstraints = false
        groupNameLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        groupNameLabel.textColor = kit.theme.incomingTextColor
        groupNameLabel.numberOfLines = 1

        groupIdLabel.font = .systemFont(ofSize: 12)
        groupIdLabel.textColor = kit.theme.mutedColor
        groupIdLabel.numberOfLines = 1

        groupDescLabel.font = .systemFont(ofSize: 13)
        groupDescLabel.textColor = kit.theme.mutedColor
        groupDescLabel.numberOfLines = 2
        groupDescLabel.isHidden = true

        let infoStack = UIStackView(arrangedSubviews: [groupNameLabel, groupIdLabel, groupDescLabel])
        infoStack.axis = .vertical
        infoStack.spacing = 4
        infoStack.translatesAutoresizingMaskIntoConstraints = false

        headerCard.addSubview(groupAvatarView)
        headerCard.addSubview(infoStack)

        NSLayoutConstraint.activate([
            groupAvatarView.leadingAnchor.constraint(equalTo: headerCard.leadingAnchor, constant: 16),
            groupAvatarView.centerYAnchor.constraint(equalTo: headerCard.centerYAnchor),
            groupAvatarView.topAnchor.constraint(greaterThanOrEqualTo: headerCard.topAnchor, constant: 16),
            groupAvatarView.bottomAnchor.constraint(lessThanOrEqualTo: headerCard.bottomAnchor, constant: -16),
            groupAvatarView.widthAnchor.constraint(equalToConstant: 52),
            groupAvatarView.heightAnchor.constraint(equalToConstant: 52),

            infoStack.leadingAnchor.constraint(equalTo: groupAvatarView.trailingAnchor, constant: 14),
            infoStack.trailingAnchor.constraint(equalTo: headerCard.trailingAnchor, constant: -16),
            infoStack.topAnchor.constraint(equalTo: headerCard.topAnchor, constant: 16),
            infoStack.bottomAnchor.constraint(equalTo: headerCard.bottomAnchor, constant: -16),
        ])

        // 2. 中间圆角白卡片：群成员 + 群话题
        let actionsCard = makeCardView(cornerRadius: 14)
        let actionsStack = UIStackView()
        actionsStack.axis = .vertical
        actionsStack.spacing = 0
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        actionsCard.addSubview(actionsStack)

        NSLayoutConstraint.activate([
            actionsStack.topAnchor.constraint(equalTo: actionsCard.topAnchor),
            actionsStack.bottomAnchor.constraint(equalTo: actionsCard.bottomAnchor),
            actionsStack.leadingAnchor.constraint(equalTo: actionsCard.leadingAnchor),
            actionsStack.trailingAnchor.constraint(equalTo: actionsCard.trailingAnchor),
        ])

        let membersRow = makeActionRow(
            iconName: "person.2",
            iconColor: kit.theme.primaryColor,
            title: "群成员",
            subtitleLabel: memberCountLabel,
            action: #selector(didTapMembers)
        )
        membersRow.accessibilityIdentifier = "group_detail_members_row"

        let dividerContainer = UIView()
        dividerContainer.translatesAutoresizingMaskIntoConstraints = false
        let divider = UIView()
        divider.backgroundColor = kit.theme.lineColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        dividerContainer.addSubview(divider)
        NSLayoutConstraint.activate([
            dividerContainer.heightAnchor.constraint(equalToConstant: 1),
            divider.leadingAnchor.constraint(equalTo: dividerContainer.leadingAnchor, constant: 52),
            divider.trailingAnchor.constraint(equalTo: dividerContainer.trailingAnchor),
            divider.topAnchor.constraint(equalTo: dividerContainer.topAnchor),
            divider.bottomAnchor.constraint(equalTo: dividerContainer.bottomAnchor),
        ])

        let topicRow = makeActionRow(
            iconName: "bubble.left.and.bubble.right",
            iconColor: UIColor(red: 74 / 255.0, green: 91 / 255.0, blue: 181 / 255.0, alpha: 1),
            title: "群话题",
            subtitleLabel: nil,
            action: #selector(didTapGroupTopics)
        )
        topicRow.accessibilityIdentifier = "group_detail_topic_row"

        actionsStack.addArrangedSubview(membersRow)
        actionsStack.addArrangedSubview(dividerContainer)
        actionsStack.addArrangedSubview(topicRow)

        // 自定义扩展分区插槽容器（SlotIds.groupDetailSections）
        customSectionsStack.axis = .vertical
        customSectionsStack.spacing = 14
        customSectionsStack.isHidden = true
        customSectionsStack.accessibilityIdentifier = "group_detail_custom_sections"

        // 3. 底部独立圆角白卡片：红色「退出群聊 / 解散群聊」按钮
        dangerButton.backgroundColor = kit.theme.surfaceColor
        dangerButton.tintColor = kit.theme.badgeColor
        dangerButton.setTitleColor(kit.theme.badgeColor, for: .normal)
        dangerButton.titleLabel?.font = .systemFont(ofSize: 15.5, weight: .semibold)
        dangerButton.layer.cornerRadius = 12
        dangerButton.layer.borderWidth = 1
        dangerButton.layer.borderColor = kit.theme.lineColor.cgColor
        dangerButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        dangerButton.addTarget(self, action: #selector(didTapDangerAction), for: .touchUpInside)
        dangerButton.accessibilityIdentifier = "group_detail_danger_button"

        contentStack.addArrangedSubview(headerCard)
        contentStack.addArrangedSubview(actionsCard)
        contentStack.addArrangedSubview(customSectionsStack)
        contentStack.setCustomSpacing(20, after: customSectionsStack)
        contentStack.addArrangedSubview(dangerButton)
        refreshCustomSections()
    }

    /// 渲染并挂载 `SlotIds.groupDetailSections` 自定义扩展分区
    public func refreshCustomSections() {
        customSectionsStack.arrangedSubviews.forEach {
            customSectionsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        let ctx = SlotRenderContext(
            conversationId: groupId,
            conversationType: .group,
            message: nil,
            viewController: self,
            kit: kit
        )
        let views = kit.renderSlotViews(for: SlotIds.groupDetailSections, context: ctx)
        for v in views {
            customSectionsStack.addArrangedSubview(v)
        }
        customSectionsStack.isHidden = views.isEmpty
    }

    /// 创建统一样式的纯白圆角卡片容器
    private func makeCardView(cornerRadius: CGFloat) -> UIView {
        let card = UIView()
        card.backgroundColor = kit.theme.surfaceColor
        card.layer.cornerRadius = cornerRadius
        card.layer.borderWidth = 1
        card.layer.borderColor = kit.theme.lineColor.cgColor
        card.clipsToBounds = true
        return card
    }

    /// 创建中间卡片内的可点击功能行（左侧图标 + 标题/可选副标题 + 右侧灰色箭头）
    private func makeActionRow(
        iconName: String,
        iconColor: UIColor,
        title: String,
        subtitleLabel: UILabel?,
        action: Selector
    ) -> UIControl {
        let row = UIControl()
        row.backgroundColor = kit.theme.surfaceColor
        row.addTarget(self, action: action, for: .touchUpInside)
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconView = UIImageView(image: UIImage(systemName: iconName))
        iconView.tintColor = iconColor
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .systemFont(ofSize: 15.5, weight: .medium)
        titleLbl.textColor = kit.theme.incomingTextColor

        let textStack = UIStackView(arrangedSubviews: [titleLbl])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.isUserInteractionEnabled = false
        textStack.translatesAutoresizingMaskIntoConstraints = false

        if let sub = subtitleLabel {
            sub.font = .systemFont(ofSize: 12)
            sub.textColor = kit.theme.mutedColor
            textStack.addArrangedSubview(sub)
        }

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = kit.theme.mutedColor
        chevron.contentMode = .scaleAspectFit
        chevron.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(iconView)
        row.addSubview(textStack)
        row.addSubview(chevron)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: subtitleLabel == nil ? 54 : 62),

            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 14),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -12),
            textStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            chevron.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12),
            chevron.heightAnchor.constraint(equalToConstant: 16),
        ])

        return row
    }

    /// 是否为当前群的群主
    private var isGroupOwner: Bool {
        guard let ownerId = group?.ownerId, !ownerId.isEmpty else { return false }
        return ownerId == SdkBridge.shared.currentUserId
    }

    /// 将当前群数据渲染到界面各卡片
    private func applyGroupData() {
        let displayTitle: String
        if let name = group?.name, !name.isEmpty {
            displayTitle = name
        } else {
            displayTitle = groupId
        }
        groupAvatarView.configure(
            name: displayTitle,
            seed: groupId,
            avatarUrl: nil,
            isGroup: true,
            cornerRadius: kit.theme.avatarCornerRadius,
            fontSize: 20
        )
        groupNameLabel.text = displayTitle
        groupIdLabel.text = "群 ID: \(groupId)"

        let descText = (group?.description?.isEmpty == false) ? group?.description : group?.announcement
        if let descText, !descText.isEmpty {
            groupDescLabel.text = descText
            groupDescLabel.isHidden = false
        } else {
            groupDescLabel.isHidden = true
        }

        memberCountLabel.text = "\(group?.memberCount ?? 0) 人"

        let iconName = isGroupOwner ? "trash" : "rectangle.portrait.and.arrow.right"
        let titleText = isGroupOwner ? " 解散群聊" : " 退出群聊"
        dangerButton.setImage(UIImage(systemName: iconName), for: .normal)
        dangerButton.setTitle(titleText, for: .normal)
    }

    @objc private func didTapMembers() {
        let vc = GroupMemberListViewController(groupId: groupId, kit: kit)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func didTapGroupTopics() {
        // 先发出 groupDetail.threadsTap 意图，若已安装 EMKitThread 插件则进入群话题列表，否则回退触发「下期见」
        Task { @MainActor [weak self] in
            guard let self else { return }
            let consumed = await self.kit.intents.emit(
                Intents.groupDetailThreadsTap,
                GroupDetailThreadsTapPayload(groupId: self.groupId)
            )
            if !consumed {
                self.kit.emitFeatureUnavailable(FeatureIds.messageThread)
            }
        }
    }

    @objc private func didTapDangerAction() {
        let isDestroy = isGroupOwner
        let title = isDestroy ? "解散群聊" : "退出群聊"
        let msg = isDestroy ? "解散后所有成员将被移出，确定解散该群聊吗？" : "确定要退出当前群聊吗？"
        let alert = UIAlertController(title: title, message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: isDestroy ? "解散" : "退出", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(
                    flowName: isDestroy ? FlowNames.groupDestroyFlow : FlowNames.groupLeaveFlow,
                    groupId: self.groupId
                )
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
