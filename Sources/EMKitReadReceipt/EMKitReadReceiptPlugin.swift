import EMKit
import UIKit

// MARK: - 已读回执插件配置（EMKitReadReceipt）

/// `EMKitReadReceiptPlugin` 配置项
public struct EMKitReadReceiptConfig: Sendable, Equatable {
    /// 发送群聊消息时是否自动标记 `isNeedGroupAck = true`（默认开启）
    public var enableGroupReadReceipt: Bool
    /// 收到需要群已读回执的消息时是否自动调用 `Ops.messageSendGroupReadAck`（默认开启）
    public var autoSendGroupReadAckOnReceive: Bool
    /// 单聊展示已读单/双勾时是否启用（默认开启）
    public var enableSingleReadReceipt: Bool

    public init(
        enableGroupReadReceipt: Bool = true,
        autoSendGroupReadAckOnReceive: Bool = true,
        enableSingleReadReceipt: Bool = true
    ) {
        self.enableGroupReadReceipt = enableGroupReadReceipt
        self.autoSendGroupReadAckOnReceive = autoSendGroupReadAckOnReceive
        self.enableSingleReadReceipt = enableSingleReadReceipt
    }

    /// 默认配置
    public static let `default` = EMKitReadReceiptConfig()
}

// MARK: - 独立 SPM 外部插件：EMKitReadReceipt（id: "plugin.readReceipt"）

/// 单聊/群聊消息已读回执统计插件（独立 SPM Product：`EMKitReadReceipt`）：
/// - 挂载 `SlotIds.messageBubbleLeadingStatus`：
///   - 单聊展示单勾（已送达）与主题色双勾（对方已读）；
///   - 群聊展示蓝色/主题色已读人数圆圈（如 `12`）或未读空心圆环；
/// - 点击群聊已读人数圆圈触发 `Intents.messageReadAckDetailTap`，默认推入 `EMMessageReadAckDetailViewController` 分页展示已读群成员列表。
@MainActor
public final class EMKitReadReceiptPlugin: EmPlugin {
    /// 插件唯一标识
    public static let pluginId = "plugin.readReceipt"

    public let id = EMKitReadReceiptPlugin.pluginId
    public let version = EMKitVersion.current

    /// 插件配置
    public var config: EMKitReadReceiptConfig

    public init(config: EMKitReadReceiptConfig = .default) {
        self.config = config
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 发消息前中间件：群聊发送时按需自动标记需要群已读回执
        api.addBeforeSendMiddleware { [weak self] message in
            guard let self else { return message }
            let needGroupAck = await MainActor.run { self.config.enableGroupReadReceipt }
            guard needGroupAck,
                  message.conversationType == .group,
                  message.type != .notice else {
                return message
            }
            var updated = message
            if updated.isNeedGroupAck == nil {
                updated.isNeedGroupAck = true
            }
            return updated
        }

        // 2. 收消息后中间件：收到需要群已读回执的群消息时自动发送群已读回执
        api.addAfterReceiveMiddleware { [weak self] message in
            guard let self else { return message }
            let shouldAutoAck = await MainActor.run { self.config.autoSendGroupReadAckOnReceive }
            if shouldAutoAck,
               message.conversationType == .group,
               message.direction == .receive,
               message.isNeedGroupAck == true {
                Task { @MainActor in
                    let opCtx = Kit.shared.makeInternalCtx(flowName: EMKitReadReceiptPlugin.pluginId)
                    try? await Kit.shared.run(
                        Ops.messageSendGroupReadAck,
                        MessageSendGroupReadAckInput(
                            groupId: message.conversationId,
                            messageId: message.messageId
                        ),
                        ctx: opCtx
                    )
                }
            }
            return message
        }

        // 3. 挂载气泡左侧状态插槽 `SlotIds.messageBubbleLeadingStatus`（priority: 10）
        api.registerSlotRenderer(for: SlotIds.messageBubbleLeadingStatus, priority: 10) { [weak self] ctx in
            guard let self, let message = ctx.message else { return nil }
            // 仅对己方已发送成功且非系统灰条的消息展示已读回执指示器
            guard message.direction == .send,
                  message.type != .notice,
                  message.status == .sent else {
                return nil
            }

            switch message.conversationType {
            case .single:
                guard self.config.enableSingleReadReceipt else { return nil }
                return EMReadReceiptIndicatorView(
                    mode: .single(isRead: message.isReadAcked == true),
                    theme: ctx.kit.theme
                )
            case .group:
                let count = message.groupAckCount ?? 0
                guard message.isNeedGroupAck == true || count > 0 else { return nil }
                let indicator = EMReadReceiptIndicatorView(
                    mode: .group(readCount: count),
                    theme: ctx.kit.theme
                )
                // 点击已读圆圈或未读圆环触发 `Intents.messageReadAckDetailTap`
                indicator.onTap = {
                    let payload = MessageReadAckDetailTapPayload(
                        groupId: message.conversationId,
                        messageId: message.messageId
                    )
                    Task { @MainActor in
                        _ = await ctx.kit.intents.emit(Intents.messageReadAckDetailTap, payload)
                    }
                }
                return indicator
            }
        }

        // 4. 默认绑定 `Intents.messageReadAckDetailTap`：推入群消息已读成员详情页
        api.bindIntent(Intents.messageReadAckDetailTap) { payload in
            await MainActor.run {
                let detailVC = EMMessageReadAckDetailViewController(
                    groupId: payload.groupId,
                    messageId: payload.messageId,
                    kit: .shared
                )
                guard let topVC = Kit.shared.topViewController() else { return }
                if let nav = topVC.navigationController {
                    nav.pushViewController(detailVC, animated: true)
                } else if let nav = topVC as? UINavigationController {
                    nav.pushViewController(detailVC, animated: true)
                } else {
                    let nav = UINavigationController(rootViewController: detailVC)
                    topVC.present(nav, animated: true)
                }
            }
        }
    }
}

// MARK: - 气泡左侧已读状态指示器视图（单聊单/双勾 + 群聊已读人数圆圈/未读圆环）

/// 挂载于 `SlotIds.messageBubbleLeadingStatus` 的已读回执状态指示视图
@MainActor
public final class EMReadReceiptIndicatorView: UIControl {

    /// 渲染模式
    public enum Mode: Equatable {
        /// 单聊：已送达（单勾）或对方已读（主题色双勾）
        case single(isRead: Bool)
        /// 群聊：已读人数（>0 展示蓝色/主题色数字圆圈，0 展示未读空心圆环）
        case group(readCount: Int)
    }

    /// 当前渲染模式（便于单测断言）
    public let mode: Mode
    /// 展示文本（供单测与无障碍读取）
    public private(set) var displayText: String = ""
    /// 点击回调（群聊模式触发已读详情页）
    public var onTap: (() -> Void)?

    private let badgeLabel = UILabel()
    private let ringView = UIView()

    public init(mode: Mode, theme: EMKitTheme = .default) {
        self.mode = mode
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setupUI(theme: theme)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupUI(theme: EMKitTheme) {
        switch mode {
        case .single(let isRead):
            // 单聊：已读展示主题色双勾 ✓✓，已送达展示辅助色单勾 ✓
            let symbol = isRead ? "✓✓" : "✓"
            displayText = symbol
            accessibilityIdentifier = isRead ? "emkit_read_receipt_double_check" : "emkit_read_receipt_single_check"
            accessibilityLabel = isRead ? "已读" : "已送达"

            badgeLabel.text = symbol
            badgeLabel.font = .systemFont(ofSize: 11, weight: isRead ? .bold : .semibold)
            badgeLabel.textColor = isRead ? theme.primaryColor : theme.mutedColor
            badgeLabel.textAlignment = .center
            badgeLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(badgeLabel)

            NSLayoutConstraint.activate([
                badgeLabel.topAnchor.constraint(equalTo: topAnchor),
                badgeLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
                badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
                badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
                heightAnchor.constraint(greaterThanOrEqualToConstant: 18),
            ])

        case .group(let readCount):
            if readCount > 0 {
                // 群聊有成员已读：蓝色实心圆圈内展示数字（超过 99 显示 99+）
                let text = readCount > 99 ? "99+" : "\(readCount)"
                displayText = text
                accessibilityIdentifier = "emkit_read_receipt_group_count"
                accessibilityLabel = "\(readCount)人已读"

                let circleColor = UIColor(red: 37 / 255.0, green: 99 / 255.0, blue: 235 / 255.0, alpha: 1)
                badgeLabel.text = text
                badgeLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
                badgeLabel.textColor = .white
                badgeLabel.backgroundColor = circleColor
                badgeLabel.textAlignment = .center
                badgeLabel.layer.cornerRadius = 10
                badgeLabel.layer.masksToBounds = true
                badgeLabel.translatesAutoresizingMaskIntoConstraints = false
                addSubview(badgeLabel)

                let minWidth: CGFloat = readCount > 99 ? 28 : 20
                NSLayoutConstraint.activate([
                    badgeLabel.topAnchor.constraint(equalTo: topAnchor),
                    badgeLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
                    badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
                    badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
                    badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth),
                    badgeLabel.heightAnchor.constraint(equalToConstant: 20),
                ])
            } else {
                // 群聊暂无成员已读：展示未读空心圆环
                displayText = "0"
                accessibilityIdentifier = "emkit_read_receipt_group_ring"
                accessibilityLabel = "暂无成员已读"

                ringView.backgroundColor = .clear
                ringView.layer.cornerRadius = 8
                ringView.layer.borderWidth = 1.6
                ringView.layer.borderColor = theme.mutedColor.withAlphaComponent(0.65).cgColor
                ringView.isUserInteractionEnabled = false
                ringView.translatesAutoresizingMaskIntoConstraints = false
                addSubview(ringView)

                NSLayoutConstraint.activate([
                    ringView.topAnchor.constraint(equalTo: topAnchor, constant: 1),
                    ringView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
                    ringView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 1),
                    ringView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
                    ringView.widthAnchor.constraint(equalToConstant: 16),
                    ringView.heightAnchor.constraint(equalToConstant: 16),
                ])
            }
        }
    }

    @objc private func handleTap() {
        onTap?()
    }
}

// MARK: - 群消息已读成员详情页（对应 PageIds.messageReadAckDetail）

/// 群消息已读成员详情页：调用 `Ops.messageFetchGroupReadAcks` 分页加载并展示已读群成员列表
@MainActor
public final class EMMessageReadAckDetailViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    /// 群组 ID
    public let groupId: String
    /// 消息 ID
    public let messageId: String
    /// 每页拉取数量
    public let pageSize: Int
    /// Kit 实例
    private let kit: Kit

    /// 当前已加载的已读回执列表（便于单测断言分页结果）
    public private(set) var items: [GroupReadAckItem] = []
    /// 下一页游标（非空说明仍有更多数据）
    public private(set) var nextCursor: String?
    /// 服务端或缓存返回的已读总人数
    public private(set) var totalCount: Int = 0
    /// 是否正在加载中
    private var isLoading: Bool = false

    private let summaryLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private let loadMoreButton = UIButton(type: .system)
    private var userListenerToken: UUID?

    public init(groupId: String, messageId: String, pageSize: Int = 20, kit: Kit = .shared) {
        self.groupId = groupId
        self.messageId = messageId
        self.pageSize = max(1, pageSize)
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "已读详情"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    deinit {
        if let token = userListenerToken {
            Task { @MainActor in
                SdkBridge.shared.removeUserListener(token)
            }
        }
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        if navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "关闭",
                style: .done,
                target: self,
                action: #selector(didTapClose)
            )
        }

        summaryLabel.font = .systemFont(ofSize: 13, weight: .medium)
        summaryLabel.textColor = kit.theme.mutedColor
        summaryLabel.text = "已读成员（0）"
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 58
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.accessibilityIdentifier = "emkit_read_ack_detail_table"

        loadMoreButton.setTitle("加载更多", for: .normal)
        loadMoreButton.setTitleColor(kit.theme.primaryColor, for: .normal)
        loadMoreButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        loadMoreButton.frame = CGRect(x: 0, y: 0, width: 200, height: 44)
        loadMoreButton.addTarget(self, action: #selector(didTapLoadMore), for: .touchUpInside)

        emptyLabel.text = "暂无成员已读"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(summaryLabel)
        view.addSubview(tableView)
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            summaryLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            summaryLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            summaryLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),
        ])

        // 订阅用户资料缓存更新，资料补齐后自动刷新成员头像与昵称
        userListenerToken = SdkBridge.shared.subscribeUsers { [weak self] _ in
            self?.tableView.reloadData()
        }

        Task { [weak self] in
            await self?.loadPage(reset: true)
        }
    }

    /// 加载一页已读成员数据（`reset == true` 为首页加载，`false` 为加载下一页）
    public func loadPage(reset: Bool) async {
        guard !isLoading else { return }
        if !reset && nextCursor == nil { return }
        isLoading = true
        defer { isLoading = false }

        let ctx = kit.makeInternalCtx(flowName: PageIds.messageReadAckDetail, groupId: groupId)
        let cursorToUse = reset ? nil : nextCursor
        do {
            let output = try await kit.run(
                Ops.messageFetchGroupReadAcks,
                MessageFetchGroupReadAcksInput(
                    groupId: groupId,
                    messageId: messageId,
                    cursor: cursorToUse,
                    pageSize: pageSize
                ),
                ctx: ctx
            )
            if reset {
                items = output.items
            } else {
                let existingIds = Set(items.map(\.ackId))
                items.append(contentsOf: output.items.filter { !existingIds.contains($0.ackId) })
            }
            nextCursor = output.hasMore ? output.cursor : nil
            totalCount = items.count
            updateUIState()
        } catch {
            EMToast.show("拉取已读列表失败：\(error.localizedDescription)", in: view)
        }
    }

    private func updateUIState() {
        summaryLabel.text = "已读成员（\(totalCount)）"
        emptyLabel.isHidden = !items.isEmpty
        tableView.tableFooterView = (nextCursor != nil) ? loadMoreButton : UIView()
        tableView.reloadData()
    }

    @objc private func didTapLoadMore() {
        Task { [weak self] in
            await self?.loadPage(reset: false)
        }
    }

    @objc private func didTapClose() {
        dismiss(animated: true)
    }

    // MARK: - UITableViewDataSource

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = kit.theme.surfaceColor
        cell.selectionStyle = .none

        let displayName = SdkBridge.shared.displayName(for: item.from)
        let cachedUser = SdkBridge.shared.user(for: item.from)

        let avatar = EMAvatarView()
        avatar.configure(
            name: displayName,
            seed: item.from,
            avatarUrl: cachedUser?.avatarUrl,
            cornerRadius: kit.theme.avatarCornerRadius,
            fontSize: 14
        )
        avatar.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = UILabel()
        nameLabel.text = displayName
        nameLabel.font = .systemFont(ofSize: 15, weight: .medium)
        nameLabel.textColor = kit.theme.incomingTextColor
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let timeLabel = UILabel()
        timeLabel.text = Self.formatAckTime(item.timestamp)
        timeLabel.font = .systemFont(ofSize: 12)
        timeLabel.textColor = kit.theme.mutedColor
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.contentView.addSubview(avatar)
        cell.contentView.addSubview(nameLabel)
        cell.contentView.addSubview(timeLabel)

        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            avatar.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 38),
            avatar.heightAnchor.constraint(equalToConstant: 38),

            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -12),
            nameLabel.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),

            timeLabel.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            timeLabel.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
        ])
        return cell
    }

    /// 格式化阅读回执时间戳（支持秒级与毫秒级时间戳）
    private static func formatAckTime(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let seconds = timestamp > 10_000_000_000 ? TimeInterval(timestamp) / 1000.0 : TimeInterval(timestamp)
        let date = Date(timeIntervalSince1970: seconds)
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}
