import UIKit

// MARK: - 内置 5 列网格 Popover 气泡长按菜单

/// 内置 5 列网格 Popover 浮层菜单（当 `kit.messageMenuStyle == .popover` 时弹出）：
/// - 带指向消息气泡的三角箭头
/// - 5 列网格图标 + 文字按钮，自动隐藏不可用（`visible == false` 或 `style == .disabled`）动作
/// - 底部分割线 + 快捷 Reaction 表情条（👍❤️😄🤨😭）
@MainActor
public final class EMMessagePopoverMenuView: UIView {

    /// 快捷 Reaction 默认表情列表
    public static let defaultQuickReactions: [String] = ["👍", "❤️", "😄", "🤨", "😭"]

    /// 每行最大动作列数
    public static let columnsPerRow: Int = 5

    /// 实际展示的可用动作列表（已过滤不可见与禁用项）
    public private(set) var visibleActions: [KitAction] = []

    /// 当前挂载的卡片容器（便于布局与测试检查）
    public let cardView = UIView()

    /// 指向锚点气泡的三角箭头图层
    private let arrowLayer = CAShapeLayer()

    /// 动作上下文（用于快捷表情回应执行 Op）
    private let actionContext: MessageActionContext

    /// 当前主题配置
    private let theme: EMKitTheme

    /// 快捷 Reaction 表情列表
    public let quickReactions: [String]

    /// 动作网格按钮列表（按索引映射到 visibleActions）
    private var actionButtons: [UIControl] = []

    /// 快捷表情按钮列表
    private var reactionButtons: [UIButton] = []

    /// 弹出动画与点击遮罩关闭回调
    private var onDismiss: (() -> Void)?

    /// 初始化 Popover 菜单视图
    public init(
        context: MessageActionContext,
        actions: [KitAction],
        theme: EMKitTheme = .default,
        quickReactions: [String] = EMMessagePopoverMenuView.defaultQuickReactions
    ) {
        self.actionContext = context
        self.theme = theme
        self.quickReactions = quickReactions
        // 自动过滤不可见或禁用的动作
        self.visibleActions = actions.filter { $0.visible && $0.style != .disabled }
        super.init(frame: .zero)
        accessibilityIdentifier = "emkit_message_popover_menu"
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 在目标容器视图中锚定消息气泡弹出 5 列网格 Popover 菜单
    @discardableResult
    public static func present(
        in containerView: UIView,
        anchorView: UIView?,
        context: MessageActionContext,
        actions: [KitAction],
        theme: EMKitTheme = .default,
        quickReactions: [String] = EMMessagePopoverMenuView.defaultQuickReactions
    ) -> EMMessagePopoverMenuView {
        // 先移除已有同类型浮层，避免叠加
        containerView.subviews
            .compactMap { $0 as? EMMessagePopoverMenuView }
            .forEach { $0.dismiss(animated: false) }

        let menu = EMMessagePopoverMenuView(
            context: context,
            actions: actions,
            theme: theme,
            quickReactions: quickReactions
        )
        menu.frame = containerView.bounds
        menu.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        containerView.addSubview(menu)
        menu.positionCard(relativeTo: anchorView, in: containerView)

        // 轻盈缩放 + 淡入动效
        menu.cardView.alpha = 0
        menu.cardView.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut]) {
            menu.cardView.alpha = 1
            menu.cardView.transform = .identity
        }
        return menu
    }

    /// 关闭并移除当前 Popover 菜单
    public func dismiss(animated: Bool = true) {
        let cleanup: () -> Void = {
            self.removeFromSuperview()
            self.onDismiss?()
        }
        if !animated {
            cleanup()
            return
        }
        UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseIn]) {
            self.cardView.alpha = 0
            self.cardView.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        } completion: { _ in
            cleanup()
        }
    }

    // MARK: - 视图构建

    private func setupUI() {
        backgroundColor = UIColor.black.withAlphaComponent(0.08)

        // 点击遮罩空白区域自动关闭
        let tapBg = UITapGestureRecognizer(target: self, action: #selector(handleTapBackground(_:)))
        tapBg.cancelsTouchesInView = false
        addGestureRecognizer(tapBg)

        // 浮层卡片样式（纯白表面 + 柔和投影 + 细边框）
        cardView.backgroundColor = theme.surfaceColor
        cardView.layer.cornerRadius = 14
        cardView.layer.borderWidth = 0.6
        cardView.layer.borderColor = theme.lineColor.cgColor
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.16
        cardView.layer.shadowOffset = CGSize(width: 0, height: 6)
        cardView.layer.shadowRadius = 16
        cardView.accessibilityIdentifier = "emkit_popover_card"
        addSubview(cardView)

        // 三角箭头图层
        arrowLayer.fillColor = theme.surfaceColor.cgColor
        arrowLayer.strokeColor = theme.lineColor.cgColor
        arrowLayer.lineWidth = 0.6
        cardView.layer.addSublayer(arrowLayer)

        let mainStack = UIStackView()
        mainStack.axis = .vertical
        mainStack.spacing = 0
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 10),
            mainStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -8),
            mainStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 8),
            mainStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -8),
        ])

        // 1. 5 列网格动作区
        if !visibleActions.isEmpty {
            let gridStack = UIStackView()
            gridStack.axis = .vertical
            gridStack.spacing = 8
            gridStack.accessibilityIdentifier = "emkit_popover_actions_grid"

            let cols = Self.columnsPerRow
            let totalRows = (visibleActions.count + cols - 1) / cols
            for row in 0..<totalRows {
                let rowStack = UIStackView()
                rowStack.axis = .horizontal
                rowStack.distribution = .fillEqually
                rowStack.spacing = 4

                let startIdx = row * cols
                for col in 0..<cols {
                    let idx = startIdx + col
                    if idx < visibleActions.count {
                        let btn = makeActionItemView(action: visibleActions[idx], index: idx)
                        actionButtons.append(btn)
                        rowStack.addArrangedSubview(btn)
                    } else {
                        // 末尾不足 5 列时填充透明占位，保持严格 5 列对齐
                        let spacer = UIView()
                        spacer.isUserInteractionEnabled = false
                        rowStack.addArrangedSubview(spacer)
                    }
                }
                gridStack.addArrangedSubview(rowStack)
            }
            mainStack.addArrangedSubview(gridStack)
        }

        // 2. 底部分割线 + 快捷 Reaction 表情条
        if !quickReactions.isEmpty {
            if !visibleActions.isEmpty {
                let dividerWrapper = UIView()
                dividerWrapper.translatesAutoresizingMaskIntoConstraints = false
                let divider = UIView()
                divider.backgroundColor = theme.lineColor
                divider.translatesAutoresizingMaskIntoConstraints = false
                dividerWrapper.addSubview(divider)
                NSLayoutConstraint.activate([
                    dividerWrapper.heightAnchor.constraint(equalToConstant: 13),
                    divider.leadingAnchor.constraint(equalTo: dividerWrapper.leadingAnchor, constant: 4),
                    divider.trailingAnchor.constraint(equalTo: dividerWrapper.trailingAnchor, constant: -4),
                    divider.centerYAnchor.constraint(equalTo: dividerWrapper.centerYAnchor),
                    divider.heightAnchor.constraint(equalToConstant: 0.6),
                ])
                mainStack.addArrangedSubview(dividerWrapper)
            }

            let reactionStack = UIStackView()
            reactionStack.axis = .horizontal
            reactionStack.distribution = .fillEqually
            reactionStack.alignment = .center
            reactionStack.spacing = 4
            reactionStack.accessibilityIdentifier = "emkit_popover_reaction_bar"

            let existingReactions = SdkBridge.shared.messageReactions[actionContext.message.messageId]
                ?? actionContext.message.reactions
                ?? []

            for (idx, emoji) in quickReactions.enumerated() {
                let isAdded = existingReactions.first(where: { $0.reaction == emoji })?.isAddedBySelf == true
                let btn = UIButton(type: .system)
                btn.tag = idx
                btn.setTitle(emoji, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 22)
                btn.backgroundColor = isAdded ? theme.primaryColor.withAlphaComponent(0.14) : .clear
                btn.layer.cornerRadius = 10
                btn.translatesAutoresizingMaskIntoConstraints = false
                btn.heightAnchor.constraint(equalToConstant: 36).isActive = true
                btn.addTarget(self, action: #selector(handleTapReaction(_:)), for: .touchUpInside)
                reactionButtons.append(btn)
                reactionStack.addArrangedSubview(btn)
            }
            mainStack.addArrangedSubview(reactionStack)
        }
    }

    /// 构造单个网格动作项（上方 SF Symbol 图标 + 下方居中短标题）
    private func makeActionItemView(action: KitAction, index: Int) -> UIControl {
        let item = UIControl()
        item.tag = index
        item.layer.cornerRadius = 8
        item.addTarget(self, action: #selector(handleTapAction(_:)), for: .touchUpInside)
        item.accessibilityLabel = action.label
        item.accessibilityIdentifier = "emkit_popover_action_\(action.id)"

        let tintColor: UIColor = (action.style == .destructive)
            ? theme.badgeColor
            : (action.style == .primary ? theme.primaryColor : theme.incomingTextColor)

        let iconView = UIImageView()
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        iconView.image = UIImage(systemName: action.icon ?? "ellipsis.circle", withConfiguration: symbolConfig)
        iconView.tintColor = tintColor
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = action.label
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = tintColor
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8
        titleLabel.isUserInteractionEnabled = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        item.addSubview(iconView)
        item.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            item.heightAnchor.constraint(equalToConstant: 50),

            iconView.topAnchor.constraint(equalTo: item.topAnchor, constant: 6),
            iconView.centerXAnchor.constraint(equalTo: item.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 4),
            titleLabel.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: item.trailingAnchor, constant: -2),
            titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: item.bottomAnchor, constant: -4),
        ])
        return item
    }

    // MARK: - 锚点定位与三角箭头绘制

    /// 根据锚点气泡位置计算浮层坐标（优先气泡上方，空间不足自动翻转到下方，防左右越界）
    private func positionCard(relativeTo anchorView: UIView?, in containerView: UIView) {
        let containerWidth = max(containerView.bounds.width, 320)
        let containerHeight = max(containerView.bounds.height, 568)
        let horizontalPadding: CGFloat = 12
        let cardWidth = min(312, containerWidth - horizontalPadding * 2)

        // 计算卡片自适应高度
        let fittingSize = cardView.systemLayoutSizeFitting(
            CGSize(width: cardWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let cardHeight = max(fittingSize.height, 56)

        // 换算锚点在容器中的坐标
        let anchorRect: CGRect
        if let anchorView, anchorView.window != nil || anchorView.superview != nil {
            anchorRect = anchorView.convert(anchorView.bounds, to: containerView)
        } else {
            anchorRect = CGRect(x: containerWidth / 2 - 40, y: containerHeight / 2 - 20, width: 80, height: 40)
        }

        let safeTop = containerView.safeAreaInsets.top + 12
        let safeBottom = containerView.safeAreaInsets.bottom + 12
        let arrowHeight: CGFloat = 8
        let gap: CGFloat = 10

        // 水平居中对齐锚点，且防左右越界
        var cardX = anchorRect.midX - cardWidth / 2
        cardX = max(horizontalPadding, min(cardX, containerWidth - horizontalPadding - cardWidth))

        // 优先放在气泡上方；若顶部空间不够则自动翻转至气泡下方
        let preferAboveY = anchorRect.minY - cardHeight - gap
        let pointsDown: Bool
        var cardY: CGFloat
        if preferAboveY >= safeTop {
            pointsDown = true
            cardY = preferAboveY
        } else {
            pointsDown = false
            cardY = min(anchorRect.maxY + gap, containerHeight - safeBottom - cardHeight)
        }

        cardView.frame = CGRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight)

        // 绘制指向锚点中心 X 的三角箭头
        let arrowWidth: CGFloat = 14
        let rawArrowX = anchorRect.midX - cardX
        let arrowCenterX = max(22, min(rawArrowX, cardWidth - 22))
        let path = UIBezierPath()
        if pointsDown {
            // 卡片在上方，箭头向下指向气泡
            let baseY = cardHeight - 0.5
            path.move(to: CGPoint(x: arrowCenterX - arrowWidth / 2, y: baseY))
            path.addLine(to: CGPoint(x: arrowCenterX, y: baseY + arrowHeight))
            path.addLine(to: CGPoint(x: arrowCenterX + arrowWidth / 2, y: baseY))
            path.close()
        } else {
            // 卡片在下方，箭头向上指向气泡
            let baseY: CGFloat = 0.5
            path.move(to: CGPoint(x: arrowCenterX - arrowWidth / 2, y: baseY))
            path.addLine(to: CGPoint(x: arrowCenterX, y: baseY - arrowHeight))
            path.addLine(to: CGPoint(x: arrowCenterX + arrowWidth / 2, y: baseY))
            path.close()
        }
        arrowLayer.path = path.cgPath
    }

    // MARK: - 交互事件

    @objc private func handleTapBackground(_ gesture: UITapGestureRecognizer) {
        let loc = gesture.location(in: self)
        if !cardView.frame.contains(loc) {
            dismiss(animated: true)
        }
    }

    @objc private func handleTapAction(_ sender: UIControl) {
        guard sender.tag >= 0, sender.tag < visibleActions.count else { return }
        let action = visibleActions[sender.tag]
        dismiss(animated: true)
        action.perform()
    }

    @objc private func handleTapReaction(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < quickReactions.count else { return }
        let emoji = quickReactions[sender.tag]
        let ctx = actionContext
        dismiss(animated: true)

        let existing = SdkBridge.shared.messageReactions[ctx.message.messageId] ?? ctx.message.reactions ?? []
        let alreadyAdded = existing.first(where: { $0.reaction == emoji })?.isAddedBySelf == true
        Task { @MainActor in
            let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
            do {
                if alreadyAdded {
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
                if let hostView = ctx.viewController?.view ?? ctx.kit.topViewController()?.view {
                    EMToast.show("表情回应失败：\(error.localizedDescription)", in: hostView)
                }
            }
        }
    }
}
