import EMKit
import UIKit

// MARK: - 独立 SPM 外部插件：EMKitReaction（id: "plugin.reaction"）

/// 表情回应插件（独立 SPM Product：`EMKitReaction`）：
/// - 消息长按菜单注入「表情回应」，弹出快捷表情栏
/// - 气泡下方 `message.bubbleBottom`（priority: 20）渲染回应胶囊流（计数 / 己方高亮 / 点击切换）
/// - 长按胶囊或点击详情弹出 `ReactionDetailViewController` 展示回应成员列表
@MainActor
public final class EMKitReactionPlugin: EmPlugin {
    /// 插件唯一标识
    public let id = "plugin.reaction"
    /// 插件版本号
    public let version = EMKitVersion.current

    /// 快捷表情列表（默认 6 个高频表情，支持宿主构造时自定义）
    public let quickEmojis: [String]

    public init(quickEmojis: [String] = ["👍", "❤️", "😂", "😮", "😢", "🙏"]) {
        self.quickEmojis = quickEmojis.isEmpty ? ["👍", "❤️", "😂", "😮", "😢", "🙏"] : quickEmojis
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 消息长按菜单注入「表情回应」快捷入口
        api.customizeMessageActions { [weak self] ctx, actions in
            guard let self else { return actions }
            var result = actions
            let reactionAction = KitAction(
                id: MessageLongPressActions.reaction,
                label: "表情回应",
                icon: "face.smiling",
                placement: .menu
            ) { [weak self] in
                guard let self else { return }
                self.presentQuickEmojiPicker(for: ctx)
            }
            result.insert(reactionAction, at: 0)
            return result
        }

        // 2. 气泡下方 message.bubbleBottom 渲染回应胶囊流（与其他插件有序叠加）
        api.registerSlotRenderer(for: SlotIds.messageBubbleBottom, priority: 20) { ctx in
            guard let message = ctx.message else { return nil }
            let items = SdkBridge.shared.messageReactions[message.messageId] ?? message.reactions ?? []
            guard !items.isEmpty else { return nil }
            return ReactionCapsuleBarView(
                messageId: message.messageId,
                items: items,
                theme: ctx.kit.theme,
                onToggle: { item in
                    Task { @MainActor in
                        let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
                        do {
                            if item.isAddedBySelf {
                                try await ctx.kit.run(
                                    Ops.messageReactionRemove,
                                    MessageReactionRemoveInput(messageId: message.messageId, reaction: item.reaction),
                                    ctx: opCtx
                                )
                            } else {
                                try await ctx.kit.run(
                                    Ops.messageReactionAdd,
                                    MessageReactionAddInput(messageId: message.messageId, reaction: item.reaction),
                                    ctx: opCtx
                                )
                            }
                        } catch {
                            if let hostView = ctx.viewController?.view ?? ctx.kit.topViewController()?.view {
                                EMToast.show("表情回应操作失败：\(error.localizedDescription)", in: hostView)
                            }
                        }
                    }
                },
                onShowDetail: { item in
                    guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
                    let detailVC = ReactionDetailViewController(
                        messageId: message.messageId,
                        reaction: item.reaction,
                        initialUsers: item.userList,
                        kit: ctx.kit
                    )
                    let nav = UINavigationController(rootViewController: detailVC)
                    if let sheet = nav.sheetPresentationController {
                        sheet.detents = [.medium(), .large()]
                    }
                    vc.present(nav, animated: true)
                }
            )
        }
    }

    /// 弹出快捷表情选择面板（支持一键添加/取消）
    private func presentQuickEmojiPicker(for ctx: MessageActionContext) {
        guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
        let existing = SdkBridge.shared.messageReactions[ctx.message.messageId] ?? ctx.message.reactions ?? []
        let sheet = UIAlertController(title: "选择表情回应", message: nil, preferredStyle: .actionSheet)
        for emoji in quickEmojis {
            let added = existing.first(where: { $0.reaction == emoji })?.isAddedBySelf == true
            let title = added ? "\(emoji)  （已回应 · 点击取消）" : emoji
            sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                Task { @MainActor in
                    let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
                    do {
                        if added {
                            try await ctx.kit.run(
                                Ops.messageReactionRemove,
                                MessageReactionRemoveInput(messageId: ctx.message.messageId, reaction: emoji),
                                ctx: opCtx
                            )
                        } else {
                            try await ctx.kit.run(
                                Ops.messageReactionAdd,
                                MessageReactionAddInput(messageId: ctx.message.messageId, reaction: emoji),
                                ctx: opCtx
                            )
                        }
                    } catch {
                        EMToast.show("表情回应失败：\(error.localizedDescription)", in: vc.view)
                    }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        vc.present(sheet, animated: true)
    }
}

// MARK: - 气泡下方回应胶囊流视图

/// 展示单条消息所有表情回应胶囊（单击切换己方回应，长按查看回应成员详情）
@MainActor
private final class ReactionCapsuleBarView: UIView {
    private let items: [ReactionItem]
    private let onToggle: (ReactionItem) -> Void
    private let onShowDetail: (ReactionItem) -> Void

    init(
        messageId: String,
        items: [ReactionItem],
        theme: EMKitTheme,
        onToggle: @escaping (ReactionItem) -> Void,
        onShowDetail: @escaping (ReactionItem) -> Void
    ) {
        self.items = items
        self.onToggle = onToggle
        self.onShowDetail = onShowDetail
        super.init(frame: .zero)

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])

        for (index, item) in items.prefix(6).enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = index
            btn.setTitle("\(item.reaction) \(item.count)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: item.isAddedBySelf ? .semibold : .regular)
            btn.setTitleColor(item.isAddedBySelf ? theme.primaryColor : theme.incomingTextColor, for: .normal)
            btn.backgroundColor = item.isAddedBySelf
                ? theme.primaryColor.withAlphaComponent(0.14)
                : theme.surfaceColor
            btn.layer.cornerRadius = 12
            btn.layer.borderWidth = 0.8
            btn.layer.borderColor = (item.isAddedBySelf ? theme.primaryColor : theme.lineColor).cgColor
            btn.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
            btn.addTarget(self, action: #selector(didTapCapsule(_:)), for: .touchUpInside)

            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressCapsule(_:)))
            longPress.minimumPressDuration = 0.35
            btn.addGestureRecognizer(longPress)
            stack.addArrangedSubview(btn)
        }
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func didTapCapsule(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < items.count else { return }
        onToggle(items[sender.tag])
    }

    @objc private func didLongPressCapsule(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let tag = gesture.view?.tag, tag >= 0, tag < items.count else { return }
        onShowDetail(items[tag])
    }
}

// MARK: - 表情回应成员详情弹窗

/// 展示对某条消息添加指定表情的成员清单（调用 `Ops.messageReactionDetail`）
@MainActor
public final class ReactionDetailViewController: UIViewController, UITableViewDataSource {
    private let messageId: String
    private let reaction: String
    private let kit: Kit
    private var userIds: [String]
    private let tableView = UITableView(frame: .zero, style: .plain)

    public init(messageId: String, reaction: String, initialUsers: [String] = [], kit: Kit = .shared) {
        self.messageId = messageId
        self.reaction = reaction
        self.userIds = initialUsers
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "\(reaction) 回应成员"
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "关闭",
            style: .done,
            target: self,
            action: #selector(didTapClose)
        )

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.dataSource = self
        tableView.rowHeight = 52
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
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            if let out = try? await self.kit.run(
                Ops.messageReactionDetail,
                MessageReactionDetailInput(messageId: self.messageId, reaction: self.reaction, limit: 50),
                ctx: ctx
            ), !out.userIds.isEmpty {
                self.userIds = out.userIds
                self.tableView.reloadData()
            }
        }
    }

    @objc private func didTapClose() {
        dismiss(animated: true)
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        userIds.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let uid = userIds[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        let user = SdkBridge.shared.userCache[uid]
        cell.textLabel?.text = user?.nickname ?? uid
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        cell.detailTextLabel?.text = "ID: \(uid)"
        cell.detailTextLabel?.textColor = kit.theme.mutedColor
        return cell
    }
}
