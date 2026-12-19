import UIKit

// MARK: - 加号分页网格视图（默认每行 4 个、每页 2 行）

/// 聊天页底部加号面板：分页网格展示全部一期及后续期入口
@MainActor
public final class ComposerPlusGridView: UIView {

    private let scrollView = UIScrollView()
    private let pageControl = UIPageControl()
    private var actions: [KitAction] = []

    /// 每行图标个数（默认 4）
    public let columnsPerRow: Int = 4
    /// 每页行数（默认 2）
    public let rowsPerPage: Int = 2

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        pageControl.currentPageIndicatorTintColor = .label
        pageControl.pageIndicatorTintColor = .tertiaryLabel
        pageControl.translatesAutoresizingMaskIntoConstraints = false

        addSubview(scrollView)
        addSubview(pageControl)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: pageControl.topAnchor, constant: -4),

            pageControl.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageControl.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            pageControl.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 绑定动作列表并重新分页布局
    public func configure(actions: [KitAction]) {
        self.actions = actions
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        rebuildPages()
    }

    private func rebuildPages() {
        scrollView.subviews.forEach { $0.removeFromSuperview() }
        let pageSize = columnsPerRow * rowsPerPage
        let width = max(bounds.width, 320)
        let height = max(scrollView.bounds.height, 150)
        let pageCount = max(1, (actions.count + pageSize - 1) / pageSize)
        pageControl.numberOfPages = pageCount
        pageControl.isHidden = pageCount <= 1

        scrollView.contentSize = CGSize(width: width * CGFloat(pageCount), height: height)

        let itemWidth = width / CGFloat(columnsPerRow)
        let itemHeight = height / CGFloat(rowsPerPage)

        for (index, action) in actions.enumerated() {
            let page = index / pageSize
            let indexInPage = index % pageSize
            let row = indexInPage / columnsPerRow
            let col = indexInPage % columnsPerRow

            let x = CGFloat(page) * width + CGFloat(col) * itemWidth
            let y = CGFloat(row) * itemHeight
            let button = UIButton(type: .system)
            button.frame = CGRect(x: x + 6, y: y + 4, width: itemWidth - 12, height: itemHeight - 8)
            button.backgroundColor = .systemBackground
            button.layer.cornerRadius = 10
            button.tag = index
            button.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
            button.setTitle(action.label, for: .normal)
            button.setTitleColor(.label, for: .normal)
            if let iconName = action.icon, let img = UIImage(systemName: iconName) {
                button.setImage(img, for: .normal)
                button.tintColor = .systemBlue
            }
            button.addTarget(self, action: #selector(didTapItem(_:)), for: .touchUpInside)
            scrollView.addSubview(button)
        }
    }

    @objc private func didTapItem(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < actions.count else { return }
        actions[sender.tag].perform()
    }
}

extension ComposerPlusGridView: UIScrollViewDelegate {
    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        let width = max(scrollView.bounds.width, 1)
        pageControl.currentPage = Int(round(scrollView.contentOffset.x / width))
    }
}

// MARK: - 消息单元格（UICollectionViewCell）

/// 消息列表单元格：支持 7 种一期消息类型与全局自定义消息气泡插槽
final class MessageCollectionViewCell: UICollectionViewCell {
    static let reuseId = "EMKit.MessageCell"

    private let bubbleContainer = UIView()
    private let senderLabel = UILabel()
    private let contentLabel = UILabel()
    private let statusLabel = UILabel()
    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private var customBubbleView: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupViews() {
        senderLabel.font = .systemFont(ofSize: 11)
        senderLabel.textColor = .secondaryLabel
        senderLabel.translatesAutoresizingMaskIntoConstraints = false

        bubbleContainer.layer.masksToBounds = true
        bubbleContainer.translatesAutoresizingMaskIntoConstraints = false

        contentLabel.font = .systemFont(ofSize: 15)
        contentLabel.numberOfLines = 0
        contentLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 10)
        statusLabel.textColor = .tertiaryLabel
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(senderLabel)
        contentView.addSubview(bubbleContainer)
        contentView.addSubview(statusLabel)
        bubbleContainer.addSubview(contentLabel)

        leadingConstraint = bubbleContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14)
        trailingConstraint = bubbleContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)

        NSLayoutConstraint.activate([
            senderLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            senderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            senderLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            bubbleContainer.topAnchor.constraint(equalTo: senderLabel.bottomAnchor, constant: 4),
            bubbleContainer.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.75),

            contentLabel.topAnchor.constraint(equalTo: bubbleContainer.topAnchor, constant: 10),
            contentLabel.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: -10),
            contentLabel.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor, constant: 12),
            contentLabel.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor, constant: -12),

            statusLabel.topAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: 2),
            statusLabel.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
        ])
    }

    @MainActor
    func configure(with message: Message, kit: Kit) {
        let isOutgoing = message.direction == .send
        let theme = kit.theme

        senderLabel.text = isOutgoing ? "我" : message.from
        senderLabel.textAlignment = isOutgoing ? .right : .left

        leadingConstraint.isActive = !isOutgoing
        trailingConstraint.isActive = isOutgoing

        bubbleContainer.layer.cornerRadius = theme.bubbleCornerRadius
        bubbleContainer.backgroundColor = isOutgoing ? theme.outgoingBubbleColor : theme.incomingBubbleColor

        // 先移除旧自定义气泡
        customBubbleView?.removeFromSuperview()
        customBubbleView = nil

        // 优先尝试全局消息渲染器插槽
        if let customView = kit.renderCustomMessageBubble(message) {
            contentLabel.isHidden = true
            customView.translatesAutoresizingMaskIntoConstraints = false
            bubbleContainer.addSubview(customView)
            NSLayoutConstraint.activate([
                customView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
                customView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
                customView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
                customView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
            ])
            customBubbleView = customView
        } else {
            contentLabel.isHidden = false
            contentLabel.textColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
            contentLabel.text = renderText(for: message)
        }

        switch message.status {
        case .sending: statusLabel.text = "发送中..."
        case .sent: statusLabel.text = "已发送"
        case .failed: statusLabel.text = "发送失败"
        case .received: statusLabel.text = ""
        }
    }

    private func renderText(for message: Message) -> String {
        switch message.type {
        case .text:
            return message.text ?? ""
        case .image:
            return "🖼️ 图片: \(message.attachment?.fileName ?? "image")"
        case .voice:
            let sec = max(1, (message.attachment?.durationMs ?? 1000) / 1000)
            return "🎙️ 语音 \(sec)″"
        case .video:
            return "🎬 视频: \(message.attachment?.fileName ?? "video")"
        case .file:
            return "📄 文件: \(message.attachment?.fileName ?? "file")"
        case .location:
            let title = message.location?.name ?? "位置"
            let addr = message.location?.address ?? ""
            return "📍 \(title)\n\(addr)"
        case .userCard:
            return "🪪 名片: \(message.card?.nickname ?? message.card?.userId ?? "")"
        }
    }
}

// MARK: - 基于 UICollectionView 的聊天页

/// 一期聊天页（对应 PageIds.chat），核心消息列表基于 `UICollectionView`
@MainActor
public final class ChatViewController: UIViewController {

    public let conversationId: String
    public let conversationType: ConversationType
    private let kit: Kit

    private var messages: [Message] = []
    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 6
        layout.estimatedItemSize = CGSize(width: UIScreen.main.bounds.width, height: 72)
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = kit.theme.backgroundColor
        cv.alwaysBounceVertical = true
        cv.register(MessageCollectionViewCell.self, forCellWithReuseIdentifier: MessageCollectionViewCell.reuseId)
        cv.dataSource = self
        cv.delegate = self
        cv.translatesAutoresizingMaskIntoConstraints = false
        return cv
    }()

    private let inputBar = UIView()
    private let textField = UITextField()
    private let plusButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .system)
    private let plusGridView = ComposerPlusGridView()
    private var plusGridHeightConstraint: NSLayoutConstraint!
    private var isPlusPanelVisible = false

    public init(conversationId: String, conversationType: ConversationType, kit: Kit = .shared) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = conversationId
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        // 群聊右上角进入群详情
        if conversationType == .group {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "群详情",
                style: .plain,
                target: self,
                action: #selector(didTapGroupDetail)
            )
        }

        setupLayout()
        configurePlusGrid()

        // 订阅消息窗口
        SdkBridge.shared.subscribeMessages(conversationId: conversationId) { [weak self] list in
            guard let self else { return }
            self.messages = list
            self.collectionView.reloadData()
            if !list.isEmpty {
                let last = IndexPath(item: list.count - 1, section: 0)
                self.collectionView.scrollToItem(at: last, at: .bottom, animated: false)
            }
        }

        // 加载初始消息并标记已读
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            _ = try? await self.kit.run(
                Ops.messageLoadHistory,
                MessageLoadHistoryInput(conversationId: self.conversationId, type: self.conversationType, limit: 20),
                ctx: ctx
            )
            try? await self.kit.run(
                Ops.conversationMarkRead,
                ConversationMarkReadInput(conversationId: self.conversationId, type: self.conversationType),
                ctx: ctx
            )
        }
    }

    deinit {
        let convId = conversationId
        Task { @MainActor in
            SdkBridge.shared.removeMessageWindowListeners(conversationId: convId)
        }
    }

    private func setupLayout() {
        inputBar.backgroundColor = .secondarySystemBackground
        inputBar.translatesAutoresizingMaskIntoConstraints = false

        plusButton.setTitle("+", for: .normal)
        plusButton.titleLabel?.font = .systemFont(ofSize: 22, weight: .medium)
        plusButton.addTarget(self, action: #selector(togglePlusPanel), for: .touchUpInside)
        plusButton.translatesAutoresizingMaskIntoConstraints = false

        textField.placeholder = "输入消息..."
        textField.borderStyle = .roundedRect
        textField.translatesAutoresizingMaskIntoConstraints = false

        sendButton.setTitle("发送", for: .normal)
        sendButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        sendButton.addTarget(self, action: #selector(didTapSend), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false

        plusGridView.translatesAutoresizingMaskIntoConstraints = false
        plusGridView.isHidden = true

        view.addSubview(collectionView)
        view.addSubview(inputBar)
        view.addSubview(plusGridView)
        inputBar.addSubview(plusButton)
        inputBar.addSubview(textField)
        inputBar.addSubview(sendButton)

        plusGridHeightConstraint = plusGridView.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: inputBar.topAnchor),

            inputBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: plusGridView.topAnchor),
            inputBar.heightAnchor.constraint(equalToConstant: 54),

            plusButton.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 10),
            plusButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            plusButton.widthAnchor.constraint(equalToConstant: 36),

            textField.leadingAnchor.constraint(equalTo: plusButton.trailingAnchor, constant: 6),
            textField.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            textField.heightAnchor.constraint(equalToConstant: 36),

            sendButton.leadingAnchor.constraint(equalTo: textField.trailingAnchor, constant: 8),
            sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -12),
            sendButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 48),

            plusGridView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            plusGridView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            plusGridView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            plusGridHeightConstraint,
        ])
    }

    private func configurePlusGrid() {
        // 默认完整展示全部一期 + 后续期入口；点击后续期入口发出 feature.unavailable
        let defaults: [KitAction] = [
            KitAction(id: ComposerPlusActions.image, label: "相册", icon: "photo", placement: .plusGrid) { [weak self] in
                self?.triggerOp(Ops.mediaPickImage, input: MediaPickImageInput(maxCount: 1))
            },
            KitAction(id: ComposerPlusActions.camera, label: "拍摄", icon: "camera", placement: .plusGrid) { [weak self] in
                self?.triggerOp(Ops.mediaCapture, input: MediaCaptureInput(mode: .photo))
            },
            KitAction(id: ComposerPlusActions.video, label: "视频", icon: "video", placement: .plusGrid) { [weak self] in
                self?.triggerOp(Ops.mediaPickVideo, input: ())
            },
            KitAction(id: ComposerPlusActions.file, label: "文件", icon: "doc", placement: .plusGrid) { [weak self] in
                self?.triggerOp(Ops.filePick, input: ())
            },
            KitAction(id: ComposerPlusActions.location, label: "位置", icon: "location", placement: .plusGrid) { [weak self] in
                self?.sendSampleLocation()
            },
            KitAction(id: ComposerPlusActions.card, label: "名片", icon: "person.crop.rectangle", placement: .plusGrid) { [weak self] in
                self?.sendSelfUserCard()
            },
            KitAction(id: ComposerPlusActions.quickReply, label: "快捷回复", icon: "bolt", placement: .plusGrid) { [weak self] in
                self?.kit.emitFeatureUnavailable(FeatureIds.quickReply)
            },
            KitAction(id: ComposerPlusActions.callAudio, label: "语音通话", icon: "phone", placement: .plusGrid) { [weak self] in
                self?.kit.emitFeatureUnavailable(FeatureIds.callAudio)
            },
            KitAction(id: ComposerPlusActions.callVideo, label: "视频通话", icon: "video.fill", placement: .plusGrid) { [weak self] in
                self?.kit.emitFeatureUnavailable(FeatureIds.callVideo)
            },
        ]
        let resolved = kit.resolveActions(for: ActionListIds.composerPlus, defaults: defaults)
        plusGridView.configure(actions: resolved)
    }

    private func triggerOp<I: Sendable, O: Sendable>(_ op: Op<I, O>, input: I) {
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.kit.run(op, input, ctx: self.kit.makeInternalCtx(flowName: PageIds.chat))
        }
    }

    private func sendSampleLocation() {
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageSendLocationFlow)
            guard let picked = try? await self.kit.run(Ops.locationPick, (), ctx: ctx) else { return }
            let from = SdkBridge.shared.currentUserId ?? ""
            let msg = Message.makeLocation(
                conversationId: self.conversationId,
                conversationType: self.conversationType,
                from: from,
                to: self.conversationId,
                location: picked.location
            )
            _ = try? await self.kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
        }
    }

    private func sendSelfUserCard() {
        Task { [weak self] in
            guard let self else { return }
            let from = SdkBridge.shared.currentUserId ?? "unknown"
            let card = UserCard(userId: from, nickname: from)
            let msg = Message.makeUserCard(
                conversationId: self.conversationId,
                conversationType: self.conversationType,
                from: from,
                to: self.conversationId,
                card: card
            )
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageSendCardFlow)
            _ = try? await self.kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
        }
    }

    @objc private func togglePlusPanel() {
        isPlusPanelVisible.toggle()
        textField.resignFirstResponder()
        plusGridView.isHidden = !isPlusPanelVisible
        plusGridHeightConstraint.constant = isPlusPanelVisible ? 200 : 0
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func didTapSend() {
        let text = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return }
        textField.text = nil
        let from = SdkBridge.shared.currentUserId ?? ""
        let msg = Message.makeText(
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: conversationId,
            text: text
        )
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            _ = try? await self.kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
        }
    }

    @objc private func didTapGroupDetail() {
        let vc = GroupInfoDetailViewController(groupId: conversationId, kit: kit)
        navigationController?.pushViewController(vc, animated: true)
    }

    private func presentMessageActions(for message: Message) {
        let sheet = UIAlertController(title: "消息操作", message: nil, preferredStyle: .actionSheet)
        if message.type == .text, let text = message.text {
            sheet.addAction(UIAlertAction(title: "复制", style: .default) { [weak self] _ in
                UIPasteboard.general.string = text
                self?.kit.emitEvent(EventNames.feedback, payload: FeedbackPayload(kind: "info", messageKey: "copied"))
            })
        }
        if message.direction == .send {
            sheet.addAction(UIAlertAction(title: "撤回", style: .default) { [weak self] _ in
                guard let self else { return }
                Task {
                    let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageRecallFlow)
                    try? await self.kit.run(
                        Ops.messageRecall,
                        MessageRecallInput(messageId: message.messageId),
                        ctx: ctx
                    )
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
                try? await self.kit.run(
                    Ops.messageDelete,
                    MessageDeleteInput(messageId: message.messageId),
                    ctx: ctx
                )
            }
        })
        // 后续期入口保留并触发 feature.unavailable
        sheet.addAction(UIAlertAction(title: "翻译", style: .default) { [weak self] _ in
            self?.kit.emitFeatureUnavailable(FeatureIds.messageTranslate)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }
}

// MARK: - UICollectionViewDataSource & UICollectionViewDelegate

extension ChatViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MessageCollectionViewCell.reuseId, for: indexPath) as! MessageCollectionViewCell
        cell.configure(with: messages[indexPath.item], kit: kit)
        return cell
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let msg = messages[indexPath.item]
        if msg.type == .location, let loc = msg.location {
            Task { [weak self] in
                guard let self else { return }
                try? await self.kit.run(
                    Ops.locationView,
                    LocationViewInput(location: loc, messageId: msg.messageId),
                    ctx: self.kit.makeInternalCtx(flowName: PageIds.chat)
                )
            }
        } else {
            presentMessageActions(for: msg)
        }
    }
}
