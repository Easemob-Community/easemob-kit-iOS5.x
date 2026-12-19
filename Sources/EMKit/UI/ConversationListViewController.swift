import UIKit

// MARK: - 会话列表单元格

/// 会话列表单元格：展示头像占位、会话名称、预览文案、时间、免打扰与未读角标
final class ConversationCell: UITableViewCell {
    static let reuseId = "EMKit.ConversationCell"

    private let avatarView = UILabel()
    private let titleLabel = UILabel()
    private let previewLabel = UILabel()
    private let timeLabel = UILabel()
    private let badgeLabel = UILabel()
    private let statusLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupViews() {
        avatarView.font = .systemFont(ofSize: 16, weight: .semibold)
        avatarView.textColor = .white
        avatarView.textAlignment = .center
        avatarView.layer.cornerRadius = 22
        avatarView.layer.masksToBounds = true
        avatarView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 16, weight: .medium)
        titleLabel.textColor = .label
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        previewLabel.font = .systemFont(ofSize: 13)
        previewLabel.textColor = .secondaryLabel
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.translatesAutoresizingMaskIntoConstraints = false

        timeLabel.font = .systemFont(ofSize: 12)
        timeLabel.textColor = .tertiaryLabel
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabel
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 11, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.backgroundColor = .systemRed
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 9
        badgeLabel.layer.masksToBounds = true
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(previewLabel)
        contentView.addSubview(timeLabel)
        contentView.addSubview(statusLabel)
        contentView.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 44),
            avatarView.heightAnchor.constraint(equalToConstant: 44),

            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -8),

            timeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            timeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            previewLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            previewLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            previewLabel.trailingAnchor.constraint(lessThanOrEqualTo: badgeLabel.leadingAnchor, constant: -8),
            previewLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12),

            badgeLabel.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            badgeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            badgeLabel.heightAnchor.constraint(equalToConstant: 18),

            statusLabel.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: badgeLabel.leadingAnchor, constant: -6),
        ])
    }

    func configure(with conv: Conversation, theme: EMKitTheme) {
        let displayName = conv.name ?? conv.conversationId
        avatarView.text = String(displayName.prefix(1)).uppercased()
        avatarView.backgroundColor = conv.type == .group ? .systemIndigo : theme.primaryColor

        titleLabel.text = conv.isPinned ? "📌 \(displayName)" : displayName
        previewLabel.text = conv.lastMessage?.previewText ?? "暂无消息"
        statusLabel.text = conv.isMuted ? "🔕" : ""
        timeLabel.text = Self.formatTime(conv.lastMessageAt)

        if conv.unreadCount > 0 {
            badgeLabel.isHidden = false
            badgeLabel.text = conv.unreadCount > 99 ? "99+" : " \(conv.unreadCount) "
        } else {
            badgeLabel.isHidden = true
        }
        backgroundColor = conv.isPinned ? .tertiarySystemBackground : theme.backgroundColor
    }

    private static func formatTime(_ ms: Int) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 会话列表页面

/// 一期会话列表页面（对应 PageIds.conversationList）
@MainActor
public final class ConversationListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var conversations: [Conversation] = []

    /// 自定义点击会话回调（不设置时默认推入 `ChatViewController`）
    public var onSelectConversation: ((Conversation) -> Void)?

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "会话"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        // 右上角：发起单聊/建群菜单按钮
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add,
            target: self,
            action: #selector(didTapAdd)
        )

        tableView.register(ConversationCell.self, forCellReuseIdentifier: ConversationCell.reuseId)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 68
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // 订阅数据层会话变更
        SdkBridge.shared.subscribeConversations { [weak self] list in
            self?.conversations = list
            self?.tableView.reloadData()
        }

        // 触发一次会话加载
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.kit.run(
                Ops.conversationLoadList,
                ConversationLoadListInput(),
                ctx: self.kit.makeInternalCtx(flowName: PageIds.conversationList)
            )
        }
    }

    @objc private func didTapAdd() {
        let sheet = UIAlertController(title: "新建", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "发起单聊", style: .default) { [weak self] _ in
            self?.promptNewSingleChat()
        })
        sheet.addAction(UIAlertAction(title: "创建群聊", style: .default) { [weak self] _ in
            self?.promptCreateGroup()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptNewSingleChat() {
        let alert = UIAlertController(title: "发起单聊", message: "请输入对方用户 ID", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "例如 emkit_bot" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "进入聊天", style: .default) { [weak self] _ in
            guard let self, let uid = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty else { return }
            let chatVC = ChatViewController(conversationId: uid, conversationType: .single, kit: self.kit)
            self.navigationController?.pushViewController(chatVC, animated: true)
        })
        present(alert, animated: true)
    }

    private func promptCreateGroup() {
        let alert = UIAlertController(title: "创建群聊", message: "输入群名称和成员 ID（逗号分隔）", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "群名称" }
        alert.addTextField { $0.placeholder = "成员 ID，如 emkit_bot" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "创建", style: .default) { [weak self] _ in
            guard let self else { return }
            let name = alert.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "新建群聊"
            let rawMembers = alert.textFields?[1].text ?? ""
            let members = rawMembers.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.groupCreateFlow)
                if let out = try? await self.kit.run(Ops.groupCreate, GroupCreateInput(name: name.isEmpty ? "新建群聊" : name, memberIds: members, allowMemberInvite: true), ctx: ctx) {
                    let chatVC = ChatViewController(conversationId: out.groupId, conversationType: .group, kit: self.kit)
                    self.navigationController?.pushViewController(chatVC, animated: true)
                }
            }
        })
        present(alert, animated: true)
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

extension ConversationListViewController: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        conversations.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ConversationCell.reuseId, for: indexPath) as! ConversationCell
        cell.configure(with: conversations[indexPath.row], theme: kit.theme)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let conv = conversations[indexPath.row]
        if let onSelectConversation {
            onSelectConversation(conv)
            return
        }
        let chatVC = ChatViewController(conversationId: conv.conversationId, conversationType: conv.type, kit: kit)
        navigationController?.pushViewController(chatVC, animated: true)
    }

    public func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let conv = conversations[indexPath.row]
        let ctx = kit.makeInternalCtx(flowName: PageIds.conversationList)

        let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            Task { @MainActor in
                try? await self?.kit.run(
                    Ops.conversationDelete,
                    ConversationDeleteInput(conversationId: conv.conversationId, type: conv.type, deleteMessages: true),
                    ctx: ctx
                )
                done(true)
            }
        }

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
        pinAction.backgroundColor = .systemBlue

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
        muteAction.backgroundColor = .systemOrange

        return UISwipeActionsConfiguration(actions: [deleteAction, muteAction, pinAction])
    }
}
