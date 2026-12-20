import EMKit
import UIKit

// MARK: - 独立 SPM 外部插件：EMKitThread（id: "plugin.thread"）

/// 群话题插件（独立 SPM Product：`EMKitThread`）：
/// - 群聊消息长按菜单注入「话题」动作（已有话题直接进入，无话题创建并进入）
/// - 气泡下方 `message.bubbleBottom`（priority: 30）渲染群消息话题入口条
/// - 绑定 `Intents.groupDetailThreadsTap` 与 `Intents.messageThreadTap`
/// - 提供 `ThreadListViewController` 与 `ThreadChatViewController`
@MainActor
public final class EMKitThreadPlugin: EmPlugin {
    /// 插件唯一标识
    public let id = "plugin.thread"
    /// 插件版本号
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 1. 群消息长按菜单注入「话题」动作
        api.customizeMessageActions { ctx, actions in
            guard ctx.conversationType == .group else { return actions }
            var result = actions
            let existingThread = ctx.message.threadInfo
                ?? SdkBridge.shared.threadsById.values.first(where: { $0.messageId == ctx.message.messageId })
            let label = existingThread == nil ? "创建话题" : "查看话题"
            let threadAction = KitAction(
                id: MessageLongPressActions.thread,
                label: label,
                icon: "bubble.left.and.bubble.right",
                placement: .menu
            ) {
                guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
                if let existingThread {
                    Self.openThreadChat(thread: existingThread, from: vc, kit: ctx.kit)
                } else {
                    Self.promptCreateThread(
                        groupId: ctx.conversationId,
                        message: ctx.message,
                        from: vc,
                        kit: ctx.kit
                    )
                }
            }
            result.append(threadAction)
            return result
        }

        // 2. 气泡下方 message.bubbleBottom 渲染群消息话题入口条
        api.registerSlotRenderer(for: SlotIds.messageBubbleBottom, priority: 30) { ctx in
            guard ctx.conversationType == .group,
                  let message = ctx.message,
                  let thread = message.threadInfo
                      ?? SdkBridge.shared.threadsById.values.first(where: { $0.messageId == message.messageId }) else {
                return nil
            }
            return ThreadEntryStripView(
                thread: thread,
                theme: ctx.kit.theme,
                onTap: {
                    Task { @MainActor in
                        let payload = MessageThreadTapPayload(
                            groupId: ctx.conversationId,
                            threadId: thread.threadId,
                            messageId: message.messageId
                        )
                        let consumed = await ctx.kit.intents.emit(Intents.messageThreadTap, payload)
                        if !consumed {
                            Self.openThreadChat(
                                thread: thread,
                                from: ctx.viewController ?? ctx.kit.topViewController(),
                                kit: ctx.kit
                            )
                        }
                    }
                }
            )
        }

        // 3. 绑定群详情「群话题」入口意图 → 打开 ThreadListViewController
        api.bindIntent(Intents.groupDetailThreadsTap) { payload in
            await MainActor.run {
                guard let vc = Kit.shared.topViewController() else { return }
                let listVC = ThreadListViewController(groupId: payload.groupId, kit: .shared)
                if let nav = vc.navigationController {
                    nav.pushViewController(listVC, animated: true)
                } else {
                    vc.present(UINavigationController(rootViewController: listVC), animated: true)
                }
            }
        }

        // 4. 绑定消息话题条点击意图 → 打开 ThreadChatViewController
        api.bindIntent(Intents.messageThreadTap) { payload in
            await MainActor.run {
                guard let vc = Kit.shared.topViewController() else { return }
                let thread = SdkBridge.shared.threadsById[payload.threadId]
                    ?? ChatThreadInfo(
                        threadId: payload.threadId,
                        threadName: "群话题",
                        parentId: payload.groupId,
                        messageId: payload.messageId,
                        messageCount: 0,
                        memberCount: 1,
                        createdAt: Int(Date().timeIntervalSince1970 * 1000)
                    )
                Self.openThreadChat(thread: thread, from: vc, kit: .shared)
            }
        }
    }

    private static func promptCreateThread(
        groupId: String,
        message: Message,
        from vc: UIViewController,
        kit: Kit
    ) {
        let alert = UIAlertController(title: "创建群话题", message: "输入话题名称开始讨论", preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "话题名称（最多 64 字）"
            tf.text = String(message.previewText.prefix(20))
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "创建", style: .default) { _ in
            let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return }
            Task { @MainActor in
                let ctx = kit.makeInternalCtx(flowName: FlowNames.threadCreateFlow, groupId: groupId)
                do {
                    let out = try await kit.run(
                        Ops.threadCreate,
                        ThreadCreateInput(groupId: groupId, messageId: message.messageId, name: name),
                        ctx: ctx
                    )
                    Self.openThreadChat(thread: out.thread, from: vc, kit: kit)
                } catch {
                    EMToast.show("创建话题失败：\(error.localizedDescription)", in: vc.view)
                }
            }
        })
        vc.present(alert, animated: true)
    }

    private static func openThreadChat(thread: ChatThreadInfo, from vc: UIViewController?, kit: Kit) {
        let chatVC = ThreadChatViewController(thread: thread, kit: kit)
        if let nav = vc?.navigationController {
            nav.pushViewController(chatVC, animated: true)
        } else if let nav = vc as? UINavigationController {
            nav.pushViewController(chatVC, animated: true)
        } else {
            vc?.present(UINavigationController(rootViewController: chatVC), animated: true)
        }
    }
}

// MARK: - 气泡下方话题入口条视图

/// 展示在群消息气泡下方的话题摘要入口条
@MainActor
private final class ThreadEntryStripView: UIControl {
    private let onTap: () -> Void

    init(thread: ChatThreadInfo, theme: EMKitTheme, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        backgroundColor = theme.surfaceColor
        layer.cornerRadius = 10
        layer.borderWidth = 0.8
        layer.borderColor = theme.lineColor.cgColor
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        let icon = UIImageView(image: UIImage(systemName: "bubble.left.and.bubble.right.fill"))
        icon.tintColor = theme.primaryColor
        icon.contentMode = .scaleAspectFit
        icon.isUserInteractionEnabled = false
        icon.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = UILabel()
        titleLbl.text = thread.threadName.isEmpty ? "群话题" : thread.threadName
        titleLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLbl.textColor = theme.incomingTextColor
        titleLbl.isUserInteractionEnabled = false
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        let metaLbl = UILabel()
        let preview = thread.lastMessagePreview ?? "点击进入讨论"
        metaLbl.text = "\(thread.messageCount) 条回复 · \(preview)"
        metaLbl.font = .systemFont(ofSize: 11.5)
        metaLbl.textColor = theme.mutedColor
        metaLbl.lineBreakMode = .byTruncatingTail
        metaLbl.isUserInteractionEnabled = false
        metaLbl.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [titleLbl, metaLbl])
        stack.axis = .vertical
        stack.spacing = 2
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),

            stack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func handleTap() {
        onTap()
    }
}

// MARK: - 群话题列表页（PageIds.threadList）

/// 展示指定群组下的全部话题列表，点击进入 `ThreadChatViewController`
@MainActor
public final class ThreadListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let groupId: String
    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var threads: [ChatThreadInfo] = []

    public init(groupId: String, kit: Kit = .shared) {
        self.groupId = groupId
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "群话题"
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 68
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = "当前群聊暂无话题\n长按群消息可创建新话题"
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
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        SdkBridge.shared.subscribeThreads(groupId: groupId) { [weak self] list in
            guard let self else { return }
            self.threads = list
            self.emptyLabel.isHidden = !list.isEmpty
            self.tableView.reloadData()
        }

        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.threadList, groupId: self.groupId)
            _ = try? await self.kit.run(
                Ops.threadLoadList,
                ThreadLoadListInput(groupId: self.groupId, limit: 20),
                ctx: ctx
            )
        }
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        threads.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = threads[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        cell.textLabel?.text = item.threadName.isEmpty ? item.threadId : item.threadName
        cell.textLabel?.font = .systemFont(ofSize: 15.5, weight: .semibold)
        cell.textLabel?.textColor = kit.theme.incomingTextColor
        let preview = item.lastMessagePreview ?? "暂无新回复"
        cell.detailTextLabel?.text = "\(item.messageCount) 条回复 · \(preview)"
        cell.detailTextLabel?.font = .systemFont(ofSize: 12.5)
        cell.detailTextLabel?.textColor = kit.theme.mutedColor
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = threads[indexPath.row]
        let vc = ThreadChatViewController(thread: item, kit: kit)
        navigationController?.pushViewController(vc, animated: true)
    }
}

// MARK: - 群话题聊天页（PageIds.threadChat）

/// 群话题聊天页：展示父消息预览、话题消息列表、底部发送栏，以及右上角话题管理菜单（改名 / 退出 / 解散）
@MainActor
public final class ThreadChatViewController: UIViewController, UITableViewDataSource {
    private var thread: ChatThreadInfo
    private let kit: Kit

    private let parentCard = UIView()
    private let parentLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let inputBar = UIView()
    private let inputField = UITextField()
    private let sendButton = UIButton(type: .system)
    private var messages: [Message] = []

    public init(thread: ChatThreadInfo, kit: Kit = .shared) {
        self.thread = thread
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = thread.threadName.isEmpty ? "群话题" : thread.threadName
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            style: .plain,
            target: self,
            action: #selector(didTapManageThread)
        )

        setupLayout()

        // 订阅话题消息窗口
        SdkBridge.shared.subscribeMessages(conversationId: thread.threadId) { [weak self] list in
            guard let self else { return }
            self.messages = list
            self.tableView.reloadData()
        }

        // 进入话题自动加入并拉取详情与历史消息
        Task { [weak self] in
            guard let self else { return }
            _ = try? await SdkBridge.shared.joinThread(threadId: self.thread.threadId)
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.threadChat, groupId: self.thread.parentId)
            if let out = try? await self.kit.run(
                Ops.threadFetchDetail,
                ThreadFetchDetailInput(threadId: self.thread.threadId),
                ctx: ctx
            ) {
                self.thread = out.thread
                self.title = out.thread.threadName
            }
            _ = try? await SdkBridge.shared.openMessageWindow(
                conversationId: self.thread.threadId,
                type: .group,
                limit: 30
            )
        }
    }

    private func setupLayout() {
        parentCard.backgroundColor = kit.theme.softColor
        parentCard.translatesAutoresizingMaskIntoConstraints = false

        let parentMsg = SdkBridge.shared.findMessage(messageId: thread.messageId)
        parentLabel.text = parentMsg.map { "原消息（\($0.from)）：\($0.previewText)" } ?? "关联群消息：\(thread.messageId)"
        parentLabel.font = .systemFont(ofSize: 13)
        parentLabel.textColor = kit.theme.mutedColor
        parentLabel.numberOfLines = 2
        parentLabel.translatesAutoresizingMaskIntoConstraints = false
        parentCard.addSubview(parentLabel)

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorStyle = .none
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 56
        tableView.allowsSelection = false
        tableView.translatesAutoresizingMaskIntoConstraints = false

        inputBar.backgroundColor = kit.theme.surfaceColor
        inputBar.translatesAutoresizingMaskIntoConstraints = false

        inputField.placeholder = "在话题中回复..."
        inputField.font = .systemFont(ofSize: 15)
        inputField.backgroundColor = kit.theme.backgroundColor
        inputField.layer.cornerRadius = 18
        inputField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        inputField.leftViewMode = .always
        inputField.translatesAutoresizingMaskIntoConstraints = false

        sendButton.setTitle("发送", for: .normal)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.backgroundColor = kit.theme.primaryColor
        sendButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        sendButton.layer.cornerRadius = 16
        sendButton.addTarget(self, action: #selector(didTapSend), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false

        inputBar.addSubview(inputField)
        inputBar.addSubview(sendButton)

        view.addSubview(parentCard)
        view.addSubview(tableView)
        view.addSubview(inputBar)

        NSLayoutConstraint.activate([
            parentCard.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            parentCard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            parentCard.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            parentLabel.topAnchor.constraint(equalTo: parentCard.topAnchor, constant: 10),
            parentLabel.bottomAnchor.constraint(equalTo: parentCard.bottomAnchor, constant: -10),
            parentLabel.leadingAnchor.constraint(equalTo: parentCard.leadingAnchor, constant: 14),
            parentLabel.trailingAnchor.constraint(equalTo: parentCard.trailingAnchor, constant: -14),

            tableView.topAnchor.constraint(equalTo: parentCard.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: inputBar.topAnchor),

            inputBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            inputBar.heightAnchor.constraint(equalToConstant: 56),

            inputField.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 12),
            inputField.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -8),
            inputField.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            inputField.heightAnchor.constraint(equalToConstant: 38),

            sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -12),
            sendButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 58),
            sendButton.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @objc private func didTapSend() {
        let text = inputField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return }
        inputField.text = ""
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await SdkBridge.shared.sendThreadTextMessage(threadId: self.thread.threadId, text: text)
            } catch {
                EMToast.show("发送失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    @objc private func didTapManageThread() {
        let sheet = UIAlertController(title: "话题管理", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "修改话题名称", style: .default) { [weak self] _ in
            self?.promptRenameThread()
        })
        sheet.addAction(UIAlertAction(title: "退出话题", style: .default) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.threadChat, groupId: self.thread.parentId)
                try? await self.kit.run(Ops.threadLeave, ThreadLeaveInput(threadId: self.thread.threadId), ctx: ctx)
                self.navigationController?.popViewController(animated: true)
            }
        })
        sheet.addAction(UIAlertAction(title: "解散话题", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.threadChat, groupId: self.thread.parentId)
                try? await self.kit.run(Ops.threadDestroy, ThreadDestroyInput(threadId: self.thread.threadId), ctx: ctx)
                self.navigationController?.popViewController(animated: true)
            }
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptRenameThread() {
        let alert = UIAlertController(title: "修改话题名称", message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = self.thread.threadName
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "确定", style: .default) { [weak self] _ in
            guard let self else { return }
            let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.threadChat, groupId: self.thread.parentId)
                do {
                    try await self.kit.run(
                        Ops.threadUpdateName,
                        ThreadUpdateNameInput(threadId: self.thread.threadId, name: name),
                        ctx: ctx
                    )
                    self.thread.threadName = name
                    self.title = name
                } catch {
                    EMToast.show("修改失败：\(error.localizedDescription)", in: self.view)
                }
            }
        })
        present(alert, animated: true)
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        messages.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let msg = messages[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.backgroundColor
        cell.textLabel?.text = msg.from
        cell.textLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        cell.textLabel?.textColor = kit.theme.mutedColor
        cell.detailTextLabel?.text = msg.previewText
        cell.detailTextLabel?.font = .systemFont(ofSize: 15)
        cell.detailTextLabel?.textColor = kit.theme.incomingTextColor
        cell.detailTextLabel?.numberOfLines = 0
        return cell
    }
}
