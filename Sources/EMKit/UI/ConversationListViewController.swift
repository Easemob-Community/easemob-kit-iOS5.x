import UIKit

// MARK: - 会话列表单元格

/// 设计稿风格会话列表单元格：圆角彩色头像、名称、时间、预览、免打扰图标与红底未读角标
@MainActor
final class ConversationCell: UITableViewCell {
    static let reuseId = "EMKit.ConversationCell"

    private let avatarView = EMAvatarView()
    private let titleLabel = UILabel()
    private let pinIcon = UIImageView()
    private let previewLabel = UILabel()
    private let timeLabel = UILabel()
    private let muteIcon = UIImageView()
    private let badgeLabel = UILabel()
    private let separatorLine = UIView()
    /// 未读角标位于行尾时的约束组（默认）
    private var trailingBadgeConstraints: [NSLayoutConstraint] = []
    /// 未读角标叠加在头像右上角时的约束组（`theme.unreadBadgeOnAvatar == true`）
    private var avatarBadgeConstraints: [NSLayoutConstraint] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupViews() {
        selectionStyle = .default
        avatarView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        pinIcon.image = UIImage(systemName: "pin.fill")
        pinIcon.contentMode = .scaleAspectFit
        pinIcon.translatesAutoresizingMaskIntoConstraints = false

        previewLabel.font = .systemFont(ofSize: 13.5)
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.translatesAutoresizingMaskIntoConstraints = false

        timeLabel.font = .systemFont(ofSize: 12)
        timeLabel.textAlignment = .right
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        muteIcon.image = UIImage(systemName: "bell.slash.fill")
        muteIcon.contentMode = .scaleAspectFit
        muteIcon.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 11, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 9.5
        badgeLabel.layer.masksToBounds = true
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        separatorLine.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(pinIcon)
        contentView.addSubview(previewLabel)
        contentView.addSubview(timeLabel)
        contentView.addSubview(muteIcon)
        contentView.addSubview(badgeLabel)
        contentView.addSubview(separatorLine)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 46),
            avatarView.heightAnchor.constraint(equalToConstant: 46),

            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            titleLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: pinIcon.leadingAnchor, constant: -4),

            pinIcon.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            pinIcon.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -6),
            pinIcon.widthAnchor.constraint(equalToConstant: 12),
            pinIcon.heightAnchor.constraint(equalToConstant: 12),

            timeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            timeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            previewLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            previewLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            previewLabel.trailingAnchor.constraint(lessThanOrEqualTo: muteIcon.leadingAnchor, constant: -6),

            muteIcon.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            muteIcon.widthAnchor.constraint(equalToConstant: 13),
            muteIcon.heightAnchor.constraint(equalToConstant: 13),

            badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 19),
            badgeLabel.heightAnchor.constraint(equalToConstant: 19),

            separatorLine.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            separatorLine.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            separatorLine.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separatorLine.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        // 行尾角标布局约束（默认）
        trailingBadgeConstraints = [
            badgeLabel.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            badgeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            muteIcon.trailingAnchor.constraint(equalTo: badgeLabel.leadingAnchor, constant: -6),
        ]

        // 头像右上角角标布局约束（unreadBadgeOnAvatar = true）
        avatarBadgeConstraints = [
            badgeLabel.topAnchor.constraint(equalTo: avatarView.topAnchor, constant: -4),
            badgeLabel.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 4),
            muteIcon.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ]
        NSLayoutConstraint.activate(trailingBadgeConstraints)
    }

    func configure(with conv: Conversation, theme: EMKitTheme) {
        // 单聊优先读取最新用户资料缓存，确保头像与昵称实时同步
        let cachedUser = conv.type == .single ? SdkBridge.shared.user(for: conv.conversationId) : nil
        let resolvedName: String
        if let cachedNick = cachedUser?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines), !cachedNick.isEmpty {
            resolvedName = cachedNick
        } else if let convName = conv.name?.trimmingCharacters(in: .whitespacesAndNewlines), !convName.isEmpty {
            resolvedName = convName
        } else {
            resolvedName = conv.conversationId
        }
        let resolvedAvatar = (cachedUser?.avatarUrl?.isEmpty == false) ? cachedUser?.avatarUrl : conv.avatarUrl
        avatarView.configure(
            name: resolvedName,
            seed: conv.conversationId,
            avatarUrl: resolvedAvatar,
            isGroup: conv.type == .group,
            cornerRadius: theme.avatarCornerRadius,
            fontSize: 17
        )

        titleLabel.text = resolvedName
        titleLabel.textColor = theme.incomingTextColor
        pinIcon.tintColor = theme.primaryColor
        pinIcon.isHidden = !conv.isPinned

        // 若会话存在未读 `@我` / `@所有人` 提醒，在预览前高亮红色 `[有人@我]` 标签
        let basePreview = conv.lastMessage?.previewText ?? "暂无消息"
        if conv.hasMentionMe == true {
            let attr = NSMutableAttributedString(
                string: "[有人@我] ",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13.5, weight: .semibold),
                    .foregroundColor: theme.badgeColor,
                ]
            )
            attr.append(NSAttributedString(
                string: basePreview,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13.5, weight: .regular),
                    .foregroundColor: theme.mutedColor,
                ]
            ))
            previewLabel.attributedText = attr
        } else {
            previewLabel.attributedText = nil
            previewLabel.text = basePreview
            previewLabel.textColor = theme.mutedColor
        }

        timeLabel.text = Self.formatTime(conv.lastMessageAt)
        timeLabel.textColor = theme.mutedColor

        muteIcon.tintColor = theme.mutedColor
        muteIcon.isHidden = !conv.isMuted

        // 根据主题切换未读角标位置（头像右上角 vs 行尾）
        NSLayoutConstraint.deactivate(trailingBadgeConstraints)
        NSLayoutConstraint.deactivate(avatarBadgeConstraints)
        if theme.unreadBadgeOnAvatar {
            NSLayoutConstraint.activate(avatarBadgeConstraints)
            badgeLabel.layer.borderWidth = 1.5
            badgeLabel.layer.borderColor = theme.surfaceColor.cgColor
            contentView.bringSubviewToFront(badgeLabel)
        } else {
            NSLayoutConstraint.activate(trailingBadgeConstraints)
            badgeLabel.layer.borderWidth = 0
        }

        badgeLabel.backgroundColor = conv.isMuted ? theme.mutedColor : theme.badgeColor
        if conv.unreadCount > 0 {
            badgeLabel.isHidden = false
            badgeLabel.text = conv.unreadCount > 99 ? " 99+ " : " \(conv.unreadCount) "
        } else {
            badgeLabel.isHidden = true
        }

        separatorLine.backgroundColor = theme.lineColor
        backgroundColor = conv.isPinned ? theme.softColor : theme.surfaceColor
        contentView.backgroundColor = backgroundColor
    }

    private static func formatTime(_ ms: Int) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        let cal = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = cal.isDateInToday(date) ? "HH:mm" : "MM/dd"
        return formatter.string(from: date)
    }
}

// MARK: - 会话列表页面

/// 一期会话列表页面（对应 PageIds.conversationList，严格对齐设计稿 02）
@MainActor
public final class ConversationListViewController: UIViewController {

    private let kit: Kit
    private lazy var searchBarView = EMSearchBarView(placeholder: "搜索会话或消息", theme: kit.theme)
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    /// 自定义空态插槽容器（挂载 `SlotIds.listEmptyState`）
    private let emptyStateContainer = UIView()
    private let refreshControl = UIRefreshControl()

    private var allConversations: [Conversation] = []
    private var filteredConversations: [Conversation] = []
    private var searchKeyword: String = ""
    /// 用户资料变更订阅令牌（用于在资料回填或修改后实时刷新会话头像与昵称）
    private var userListenerToken: UUID?

    /// 自定义点击会话回调（不设置时默认推入 `ChatViewController`）
    public var onSelectConversation: ((Conversation) -> Void)?

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "消息"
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

        // 右上角设计稿风格圆形 + 菜单按钮
        let addBtn = UIButton(type: .system)
        addBtn.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        addBtn.tintColor = kit.theme.primaryColor
        addBtn.backgroundColor = kit.theme.softColor
        addBtn.layer.cornerRadius = 15
        addBtn.frame = CGRect(x: 0, y: 0, width: 30, height: 30)
        addBtn.addTarget(self, action: #selector(didTapAdd), for: .touchUpInside)
        addBtn.accessibilityIdentifier = "conv_add_button"
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: addBtn)

        searchBarView.translatesAutoresizingMaskIntoConstraints = false
        searchBarView.onTextChanged = { [weak self] text in
            self?.searchKeyword = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self?.applyFilter()
        }

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .onDrag
        tableView.register(ConversationCell.self, forCellReuseIdentifier: ConversationCell.reuseId)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 72
        tableView.translatesAutoresizingMaskIntoConstraints = false

        refreshControl.tintColor = kit.theme.primaryColor
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        tableView.refreshControl = refreshControl

        emptyLabel.text = "暂无会话\n点击右上角「+」发起单聊、建群或添加好友"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        emptyStateContainer.isHidden = true
        emptyStateContainer.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchBarView)
        view.addSubview(tableView)
        view.addSubview(emptyLabel)
        view.addSubview(emptyStateContainer)

        NSLayoutConstraint.activate([
            searchBarView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchBarView.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor, constant: -30),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),

            emptyStateContainer.topAnchor.constraint(equalTo: tableView.topAnchor),
            emptyStateContainer.bottomAnchor.constraint(equalTo: tableView.bottomAnchor),
            emptyStateContainer.leadingAnchor.constraint(equalTo: tableView.leadingAnchor),
            emptyStateContainer.trailingAnchor.constraint(equalTo: tableView.trailingAnchor),
        ])

        // 订阅数据层会话变更
        SdkBridge.shared.subscribeConversations { [weak self] list in
            guard let self else { return }
            self.allConversations = list
            self.applyFilter()
            let totalUnread = list.filter { !$0.isMuted }.reduce(0) { $0 + $1.unreadCount }
            self.navigationController?.tabBarItem.badgeValue = totalUnread > 0 ? (totalUnread > 99 ? "99+" : "\(totalUnread)") : nil
            self.navigationController?.tabBarItem.badgeColor = self.kit.theme.badgeColor
        }
        // 订阅用户资料缓存变更，资料回填或修改时立即刷新会话列表
        userListenerToken = SdkBridge.shared.subscribeUsers { [weak self] _ in
            self?.tableView.reloadData()
        }

        loadConversations()
    }

    deinit {
        if let token = userListenerToken {
            Task { @MainActor in
                SdkBridge.shared.removeUserListener(token)
            }
        }
    }

    @objc private func handleRefresh() {
        loadConversations()
    }

    private func loadConversations() {
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.kit.run(
                Ops.conversationLoadList,
                ConversationLoadListInput(),
                ctx: self.kit.makeInternalCtx(flowName: PageIds.conversationList)
            )
            self.refreshControl.endRefreshing()
        }
    }

    private func applyFilter() {
        if searchKeyword.isEmpty {
            filteredConversations = allConversations
        } else {
            let kw = searchKeyword.lowercased()
            filteredConversations = allConversations.filter { conv in
                (conv.name ?? "").lowercased().contains(kw)
                    || conv.conversationId.lowercased().contains(kw)
                    || (conv.lastMessage?.previewText.lowercased().contains(kw) ?? false)
            }
        }
        updateEmptyStateView()
        tableView.reloadData()
    }

    /// 刷新空态展示：优先挂载 `SlotIds.listEmptyState`，未注册时回退默认 `emptyLabel`
    private func updateEmptyStateView() {
        let isEmpty = filteredConversations.isEmpty
        guard isEmpty else {
            emptyLabel.isHidden = true
            emptyStateContainer.isHidden = true
            emptyStateContainer.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        let ctx = SlotRenderContext(
            conversationId: "",
            conversationType: .single,
            message: nil,
            viewController: self,
            kit: kit
        )
        let customViews = kit.renderSlotViews(for: SlotIds.listEmptyState, context: ctx)
        emptyStateContainer.subviews.forEach { $0.removeFromSuperview() }
        if let firstCustom = customViews.first {
            emptyLabel.isHidden = true
            emptyStateContainer.isHidden = false
            firstCustom.translatesAutoresizingMaskIntoConstraints = false
            emptyStateContainer.addSubview(firstCustom)
            NSLayoutConstraint.activate([
                firstCustom.centerXAnchor.constraint(equalTo: emptyStateContainer.centerXAnchor),
                firstCustom.centerYAnchor.constraint(equalTo: emptyStateContainer.centerYAnchor),
                firstCustom.leadingAnchor.constraint(greaterThanOrEqualTo: emptyStateContainer.leadingAnchor, constant: 16),
                firstCustom.trailingAnchor.constraint(lessThanOrEqualTo: emptyStateContainer.trailingAnchor, constant: -16),
            ])
        } else {
            emptyStateContainer.isHidden = true
            emptyLabel.isHidden = false
        }
    }

    @objc private func didTapAdd() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "发起单聊", style: .default) { [weak self] _ in
            guard let self else { return }
            let picker = StartSingleChatViewController(kit: self.kit)
            picker.hidesBottomBarWhenPushed = true
            self.navigationController?.pushViewController(picker, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "发起群聊", style: .default) { [weak self] _ in
            guard let self else { return }
            let createVC = CreateGroupViewController(kit: self.kit)
            createVC.hidesBottomBarWhenPushed = true
            self.navigationController?.pushViewController(createVC, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "添加好友", style: .default) { [weak self] _ in
            guard let self else { return }
            let addVC = AddContactViewController(kit: self.kit)
            addVC.hidesBottomBarWhenPushed = true
            self.navigationController?.pushViewController(addVC, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

extension ConversationListViewController: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredConversations.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ConversationCell.reuseId, for: indexPath) as! ConversationCell
        cell.configure(with: filteredConversations[indexPath.row], theme: kit.theme)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let conv = filteredConversations[indexPath.row]
        // 点击进入会话时立即清零内存未读数与 `@我` 提醒，消除红点角标零延迟，并异步同步 SDK 标已读
        if conv.unreadCount > 0 || conv.hasMentionMe == true {
            SdkBridge.shared.clearConversationUnreadLocally(conversationId: conv.conversationId)
            let markCtx = kit.makeInternalCtx(flowName: PageIds.conversationList)
            let targetId = conv.conversationId
            let targetType = conv.type
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await self.kit.run(
                    Ops.conversationMarkRead,
                    ConversationMarkReadInput(conversationId: targetId, type: targetType),
                    ctx: markCtx
                )
            }
        }
        if let onSelectConversation {
            onSelectConversation(conv)
            return
        }
        let cachedNick = conv.type == .single ? SdkBridge.shared.user(for: conv.conversationId)?.nickname : nil
        let targetName = (cachedNick?.isEmpty == false ? cachedNick : conv.name)
        let chatVC = ChatViewController(conversationId: conv.conversationId, conversationType: conv.type, displayName: targetName, kit: kit)
        chatVC.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(chatVC, animated: true)
    }

    public func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let conv = filteredConversations[indexPath.row]
        let ctx = kit.makeInternalCtx(flowName: PageIds.conversationList)

        let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            guard let self else { done(false); return }
            let alert = UIAlertController(title: "删除会话", message: "确定删除与 \(conv.name ?? conv.conversationId) 的会话记录？", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in done(false) })
            alert.addAction(UIAlertAction(title: "删除", style: .destructive) { _ in
                Task { @MainActor in
                    try? await self.kit.run(
                        Ops.conversationDelete,
                        ConversationDeleteInput(conversationId: conv.conversationId, type: conv.type, deleteMessages: true),
                        ctx: ctx
                    )
                    done(true)
                }
            })
            self.present(alert, animated: true)
        }
        deleteAction.backgroundColor = kit.theme.badgeColor

        let pinAction = UIContextualAction(style: .normal, title: conv.isPinned ? "取消置顶" : "置顶") { [weak self] _, _, done in
            Task { @MainActor in
                try? await self?.kit.run(
                    Ops.conversationSetPinned,
                    ConversationSetPinnedInput(conversationId: conv.conversationId, type: conv.type, pinned: !conv.isPinned),
                    ctx: ctx
                )
                done(true)
            }
        }
        pinAction.backgroundColor = kit.theme.primaryColor

        let muteAction = UIContextualAction(style: .normal, title: conv.isMuted ? "取消免打扰" : "免打扰") { [weak self] _, _, done in
            Task { @MainActor in
                try? await self?.kit.run(
                    Ops.conversationSetMuted,
                    ConversationSetMutedInput(conversationId: conv.conversationId, type: conv.type, muted: !conv.isMuted),
                    ctx: ctx
                )
                done(true)
            }
        }
        muteAction.backgroundColor = UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1)

        return UISwipeActionsConfiguration(actions: [deleteAction, muteAction, pinAction])
    }
}

// MARK: - 发起单聊（选择好友或搜索进入聊天）

/// 发起单聊页面：展示好友列表并支持输入用户 ID 直接发起单聊
@MainActor
final class StartSingleChatViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let kit: Kit
    private lazy var searchBarView = EMSearchBarView(placeholder: "搜索好友或输入用户 ID 回车", theme: kit.theme)
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var contacts: [User] = []
    private var filtered: [User] = []

    init(kit: Kit) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "发起单聊"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        searchBarView.translatesAutoresizingMaskIntoConstraints = false
        searchBarView.onTextChanged = { [weak self] text in
            self?.filter(text)
        }
        searchBarView.onSubmit = { [weak self] text in
            let uid = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let self, !uid.isEmpty else { return }
            self.openChat(userId: uid, displayName: nil)
        }

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 60
        tableView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchBarView)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            searchBarView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchBarView.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        SdkBridge.shared.subscribeContacts { [weak self] list in
            guard let self else { return }
            self.contacts = list
            self.filter(self.searchBarView.textField.text ?? "")
        }
    }

    private func filter(_ keyword: String) {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        filtered = kw.isEmpty ? contacts : contacts.filter {
            $0.userId.lowercased().contains(kw) || ($0.nickname ?? "").lowercased().contains(kw)
        }
        tableView.reloadData()
    }

    private func openChat(userId: String, displayName: String?) {
        let chatVC = ChatViewController(conversationId: userId, conversationType: .single, displayName: displayName, kit: kit)
        chatVC.hidesBottomBarWhenPushed = true
        if var vcs = navigationController?.viewControllers {
            vcs.removeLast()
            vcs.append(chatVC)
            navigationController?.setViewControllers(vcs, animated: true)
        } else {
            navigationController?.pushViewController(chatVC, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filtered.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        let u = filtered[indexPath.row]
        cell.configure(title: u.nickname ?? u.userId, subtitle: u.userId, avatarUrl: u.avatarUrl, seed: u.userId, theme: kit.theme)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let u = filtered[indexPath.row]
        openChat(userId: u.userId, displayName: u.nickname)
    }
}
