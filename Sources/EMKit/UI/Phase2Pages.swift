import UIKit

// MARK: - 1. 会话置顶消息列表页（PageIds.pinnedMessages）

/// 会话置顶消息列表页：展示当前会话的全部置顶消息，支持点击回跳原消息与取消置顶
@MainActor
public final class PinnedMessagesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let conversationId: String
    private let conversationType: ConversationType
    private let kit: Kit
    private let onLocateMessage: ((String) -> Void)?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let emptyLabel = UILabel()
    private var items: [PinnedMessageInfo] = []

    public init(
        conversationId: String,
        conversationType: ConversationType,
        kit: Kit = .shared,
        onLocateMessage: ((String) -> Void)? = nil
    ) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.kit = kit
        self.onLocateMessage = onLocateMessage
        super.init(nibName: nil, bundle: nil)
        self.title = "置顶消息"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = "当前会话暂无置顶消息"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.textAlignment = .center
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

        // 订阅当前会话置顶消息变更
        SdkBridge.shared.subscribePinnedMessages(conversationId: conversationId) { [weak self] list in
            guard let self else { return }
            self.items = list
            self.emptyLabel.isHidden = !list.isEmpty
            self.tableView.reloadData()
        }

        // 主动向服务端同步最新置顶列表
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.pinnedMessages)
            _ = try? await self.kit.run(
                Ops.messageLoadPinned,
                MessageLoadPinnedInput(conversationId: self.conversationId, type: self.conversationType),
                ctx: ctx
            )
        }
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let info = items[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        let msg = SdkBridge.shared.findMessage(messageId: info.messageId)
        let sender = msg?.from ?? info.operatorId
        let preview = msg?.previewText ?? "消息 \(info.messageId)"
        cell.textLabel?.text = "\(sender)：\(preview)"
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        cell.textLabel?.textColor = kit.theme.incomingTextColor
        cell.textLabel?.numberOfLines = 2
        cell.detailTextLabel?.text = "由 \(info.operatorId.isEmpty ? "成员" : info.operatorId) 置顶 · 点击定位原消息"
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.textColor = kit.theme.mutedColor

        // 右侧「取消置顶」按钮
        let unpinBtn = UIButton(type: .system)
        unpinBtn.setTitle("取消置顶", for: .normal)
        unpinBtn.setTitleColor(kit.theme.badgeColor, for: .normal)
        unpinBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        unpinBtn.sizeToFit()
        unpinBtn.tag = indexPath.row
        unpinBtn.addTarget(self, action: #selector(didTapUnpin(_:)), for: .touchUpInside)
        cell.accessoryView = unpinBtn
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let info = items[indexPath.row]
        if let onLocateMessage {
            onLocateMessage(info.messageId)
        } else {
            NotificationCenter.default.post(
                name: EMKitChatNotifications.scrollToMessage,
                object: nil,
                userInfo: ["conversationId": conversationId, "messageId": info.messageId]
            )
        }
        navigationController?.popViewController(animated: true)
    }

    @objc private func didTapUnpin(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0, idx < items.count else { return }
        let msgId = items[idx].messageId
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.pinnedMessages)
            do {
                try await self.kit.run(Ops.messageUnpin, MessageUnpinInput(messageId: msgId), ctx: ctx)
                EMToast.show("已取消置顶", in: self.view)
            } catch {
                EMToast.show("取消置顶失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }
}

// MARK: - 2. 合并转发聊天记录详情页（PageIds.combineDetail）

/// 合并转发聊天记录详情页：拉取并展示合并转发消息内部包含的历史记录列表
@MainActor
public final class CombineDetailViewController: UIViewController, UITableViewDataSource {

    private let messageId: String
    private let titleText: String
    private let kit: Kit

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)
    private let emptyLabel = UILabel()
    private var records: [Message] = []

    public init(messageId: String, title: String = "聊天记录", kit: Kit = .shared) {
        self.messageId = messageId
        self.titleText = title
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = title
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
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 66
        tableView.allowsSelection = false
        tableView.translatesAutoresizingMaskIntoConstraints = false

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.text = "暂无可展示的聊天记录"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(tableView)
        view.addSubview(loadingIndicator)
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        loadingIndicator.startAnimating()
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.combineDetail)
            do {
                let out = try await self.kit.run(
                    Ops.messageDownloadCombine,
                    MessageDownloadCombineInput(messageId: self.messageId),
                    ctx: ctx
                )
                self.records = out.messages
                self.loadingIndicator.stopAnimating()
                self.emptyLabel.isHidden = !self.records.isEmpty
                self.tableView.reloadData()
            } catch {
                self.loadingIndicator.stopAnimating()
                self.emptyLabel.text = "聊天记录解析失败：\(error.localizedDescription)"
                self.emptyLabel.isHidden = false
            }
        }
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        records.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let msg = records[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        let dateStr = Self.formatTime(msg.timestamp)
        cell.textLabel?.text = "\(msg.from)  ·  \(dateStr)"
        cell.textLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        cell.textLabel?.textColor = kit.theme.mutedColor
        cell.detailTextLabel?.text = msg.previewText
        cell.detailTextLabel?.font = .systemFont(ofSize: 15)
        cell.detailTextLabel?.textColor = kit.theme.incomingTextColor
        cell.detailTextLabel?.numberOfLines = 0
        return cell
    }

    private static func formatTime(_ ms: Int) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }
}

// MARK: - 3. 选择转发目标会话页（PageIds.forwardTarget）

/// 转发目标条目模型（统一收敛最近会话、联系人与群组）
public struct ForwardTargetCandidate: Sendable, Equatable {
    public let conversationId: String
    public let type: ConversationType
    public let title: String
    public let subtitle: String

    public init(conversationId: String, type: ConversationType, title: String, subtitle: String) {
        self.conversationId = conversationId
        self.type = type
        self.title = title
        self.subtitle = subtitle
    }
}

/// 选择转发目标会话页：支持多选目标并回传 `[ForwardTarget]`
@MainActor
public final class ForwardTargetViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let kit: Kit
    private let onConfirm: ([ForwardTarget]) -> Void

    private let tableView = UITableView(frame: .zero, style: .plain)
    private var candidates: [ForwardTargetCandidate] = []
    private var selectedKeys: Set<String> = []
    private var confirmBtn: UIBarButtonItem!

    public init(kit: Kit = .shared, onConfirm: @escaping ([ForwardTarget]) -> Void) {
        self.kit = kit
        self.onConfirm = onConfirm
        super.init(nibName: nil, bundle: nil)
        self.title = "选择转发目标"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        confirmBtn = UIBarButtonItem(title: "发送", style: .done, target: self, action: #selector(didTapConfirm))
        confirmBtn.tintColor = kit.theme.primaryColor
        confirmBtn.isEnabled = false
        navigationItem.rightBarButtonItem = confirmBtn

        if presentingViewController != nil && navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "取消",
                style: .plain,
                target: self,
                action: #selector(didTapCancel)
            )
        }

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

        buildCandidates()
        tableView.reloadData()
    }

    private func buildCandidates() {
        var seen = Set<String>()
        var list: [ForwardTargetCandidate] = []

        // 1. 优先列出最近会话
        for conv in SdkBridge.shared.conversations {
            let key = "\(conv.type.rawValue):\(conv.conversationId)"
            guard seen.insert(key).inserted else { continue }
            list.append(ForwardTargetCandidate(
                conversationId: conv.conversationId,
                type: conv.type,
                title: conv.name ?? conv.conversationId,
                subtitle: conv.type == .group ? "最近群聊" : "最近单聊"
            ))
        }
        // 2. 补充好友联系人
        for user in SdkBridge.shared.contacts {
            let key = "\(ConversationType.single.rawValue):\(user.userId)"
            guard seen.insert(key).inserted else { continue }
            list.append(ForwardTargetCandidate(
                conversationId: user.userId,
                type: .single,
                title: user.nickname ?? user.userId,
                subtitle: "好友 · \(user.userId)"
            ))
        }
        // 3. 补充已加入群组
        for group in SdkBridge.shared.groups {
            let key = "\(ConversationType.group.rawValue):\(group.groupId)"
            guard seen.insert(key).inserted else { continue }
            list.append(ForwardTargetCandidate(
                conversationId: group.groupId,
                type: .group,
                title: group.name ?? group.groupId,
                subtitle: "群聊 · \(group.memberCount) 人"
            ))
        }
        candidates = list
    }

    @objc private func didTapCancel() {
        dismiss(animated: true)
    }

    @objc private func didTapConfirm() {
        let targets = candidates.compactMap { item -> ForwardTarget? in
            let key = "\(item.type.rawValue):\(item.conversationId)"
            guard selectedKeys.contains(key) else { return nil }
            return ForwardTarget(conversationId: item.conversationId, type: item.type)
        }
        guard !targets.isEmpty else { return }
        if presentingViewController != nil && navigationController?.viewControllers.first === self {
            dismiss(animated: true) { [onConfirm] in
                onConfirm(targets)
            }
        } else {
            navigationController?.popViewController(animated: true)
            onConfirm(targets)
        }
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        candidates.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = candidates[indexPath.row]
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        cell.configure(
            title: item.title,
            subtitle: item.subtitle,
            avatarUrl: nil,
            seed: item.conversationId,
            theme: kit.theme
        )
        let key = "\(item.type.rawValue):\(item.conversationId)"
        let isSelected = selectedKeys.contains(key)
        let icon = UIImageView(image: UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle"))
        icon.tintColor = isSelected ? kit.theme.primaryColor : kit.theme.mutedColor
        cell.accessoryView = icon
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = candidates[indexPath.row]
        let key = "\(item.type.rawValue):\(item.conversationId)"
        if selectedKeys.contains(key) {
            selectedKeys.remove(key)
        } else {
            selectedKeys.insert(key)
        }
        confirmBtn.isEnabled = !selectedKeys.isEmpty
        confirmBtn.title = selectedKeys.isEmpty ? "发送" : "发送(\(selectedKeys.count))"
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}

// MARK: - 4. 消息举报页（PageIds.reportMessage）

/// 消息举报页：选择举报类别并填写补充说明后提交 `Ops.messageReport`
@MainActor
public final class ReportMessageViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    /// 默认举报类别清单（六端统一文案）
    public static let defaultTags: [String] = [
        "垃圾广告",
        "涉黄低俗",
        "违法违规",
        "欺诈诈骗",
        "骚扰辱骂",
        "其他",
    ]

    private let messageId: String
    private let kit: Kit
    private let tags: [String]
    private var selectedTag: String

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let reasonTextView = UITextView()
    private let submitButton = UIButton(type: .system)

    public init(messageId: String, kit: Kit = .shared, tags: [String] = ReportMessageViewController.defaultTags) {
        self.messageId = messageId
        self.kit = kit
        self.tags = tags.isEmpty ? Self.defaultTags : tags
        self.selectedTag = self.tags[0]
        super.init(nibName: nil, bundle: nil)
        self.title = "举报消息"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        if presentingViewController != nil && navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "取消",
                style: .plain,
                target: self,
                action: #selector(didTapCancel)
            )
        }

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.translatesAutoresizingMaskIntoConstraints = false

        // 底部补充说明 + 提交按钮容器
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 196))
        let noteTitle = UILabel()
        noteTitle.text = "补充说明（选填）"
        noteTitle.font = .systemFont(ofSize: 13, weight: .medium)
        noteTitle.textColor = kit.theme.mutedColor
        noteTitle.translatesAutoresizingMaskIntoConstraints = false

        reasonTextView.font = .systemFont(ofSize: 14.5)
        reasonTextView.textColor = kit.theme.incomingTextColor
        reasonTextView.backgroundColor = kit.theme.surfaceColor
        reasonTextView.layer.cornerRadius = 12
        reasonTextView.layer.borderWidth = 0.8
        reasonTextView.layer.borderColor = kit.theme.lineColor.cgColor
        reasonTextView.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        reasonTextView.translatesAutoresizingMaskIntoConstraints = false

        submitButton.setTitle("提交举报", for: .normal)
        submitButton.setTitleColor(.white, for: .normal)
        submitButton.backgroundColor = kit.theme.badgeColor
        submitButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        submitButton.layer.cornerRadius = 12
        submitButton.addTarget(self, action: #selector(didTapSubmit), for: .touchUpInside)
        submitButton.translatesAutoresizingMaskIntoConstraints = false

        footer.addSubview(noteTitle)
        footer.addSubview(reasonTextView)
        footer.addSubview(submitButton)
        NSLayoutConstraint.activate([
            noteTitle.topAnchor.constraint(equalTo: footer.topAnchor, constant: 6),
            noteTitle.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 20),

            reasonTextView.topAnchor.constraint(equalTo: noteTitle.bottomAnchor, constant: 8),
            reasonTextView.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16),
            reasonTextView.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -16),
            reasonTextView.heightAnchor.constraint(equalToConstant: 92),

            submitButton.topAnchor.constraint(equalTo: reasonTextView.bottomAnchor, constant: 16),
            submitButton.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16),
            submitButton.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -16),
            submitButton.heightAnchor.constraint(equalToConstant: 46),
        ])
        tableView.tableFooterView = footer

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    @objc private func didTapCancel() {
        dismiss(animated: true)
    }

    @objc private func didTapSubmit() {
        submitButton.isEnabled = false
        let reason = reasonTextView.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageReportFlow)
            do {
                try await self.kit.run(
                    Ops.messageReport,
                    MessageReportInput(
                        messageId: self.messageId,
                        tag: self.selectedTag,
                        reason: (reason?.isEmpty == false) ? reason : nil
                    ),
                    ctx: ctx
                )
                EMToast.show("举报已提交，感谢您的反馈", in: self.view)
                try? await Task.sleep(nanoseconds: 450_000_000)
                if self.presentingViewController != nil && self.navigationController?.viewControllers.first === self {
                    self.dismiss(animated: true)
                } else {
                    self.navigationController?.popViewController(animated: true)
                }
            } catch {
                self.submitButton.isEnabled = true
                EMToast.show("举报失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "请选择举报类别"
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tags.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let tag = tags[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        cell.textLabel?.text = tag
        cell.textLabel?.font = .systemFont(ofSize: 15)
        cell.textLabel?.textColor = kit.theme.incomingTextColor
        cell.accessoryType = (tag == selectedTag) ? .checkmark : .none
        cell.tintColor = kit.theme.primaryColor
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        selectedTag = tags[indexPath.row]
        tableView.reloadData()
    }
}
