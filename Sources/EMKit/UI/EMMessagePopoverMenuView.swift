import UIKit

// MARK: - Popover 布局方向与可单测布局计算器

/// Popover 菜单相对锚点气泡的弹出方向
public enum EMPopoverPlacement: String, Sendable, Equatable {
    /// 位于气泡上方（三角箭头向下指向气泡）
    case above
    /// 位于气泡下方（三角箭头向上指向气泡）
    case below
}

/// `EMPopoverLayoutCalculator` 的输入参数
public struct EMPopoverLayoutInput: Sendable, Equatable {
    /// 锚点气泡在容器坐标系中的矩形区域
    public var anchorRect: CGRect
    /// 容器视口尺寸
    public var viewportSize: CGSize
    /// 容器安全区边距
    public var safeAreaInsets: UIEdgeInsets
    /// 当前弹出的系统键盘高度（未弹出为 0）
    public var keyboardHeight: CGFloat
    /// 可用动作总数
    public var itemCount: Int
    /// 每行动作列数（默认 5）
    public var columns: Int
    /// 每页最大动作行数（默认 2，即 5×2 = 10 项/页）
    public var maxRowsPerPage: Int
    /// 允许的最大分页数（默认 3，超出页数上限的项截断）
    public var maxPages: Int
    /// 是否展示底部快捷 Reaction 表情条
    public var hasReactionBar: Bool

    public init(
        anchorRect: CGRect,
        viewportSize: CGSize,
        safeAreaInsets: UIEdgeInsets = .zero,
        keyboardHeight: CGFloat = 0,
        itemCount: Int,
        columns: Int = 5,
        maxRowsPerPage: Int = 2,
        maxPages: Int = 3,
        hasReactionBar: Bool = true
    ) {
        self.anchorRect = anchorRect
        self.viewportSize = viewportSize
        self.safeAreaInsets = safeAreaInsets
        self.keyboardHeight = keyboardHeight
        self.itemCount = itemCount
        self.columns = columns
        self.maxRowsPerPage = maxRowsPerPage
        self.maxPages = maxPages
        self.hasReactionBar = hasReactionBar
    }
}

/// `EMPopoverLayoutCalculator` 的输出结果
public struct EMPopoverLayoutResult: Sendable, Equatable {
    /// 计算后的浮层卡片矩形（已完成水平钳制、方向翻转与键盘避让）
    public var cardFrame: CGRect
    /// 最终弹出方向（`.above` / `.below`）
    public var placement: EMPopoverPlacement
    /// 相对 `cardFrame.minX` 的三角箭头中心 X 坐标（对齐锚点中心并钳制在圆角安全范围内）
    public var arrowCenterX: CGFloat
    /// 实际展示页数（受 `maxPages` 约束，至少 1）
    public var pageCount: Int
    /// 单页可容纳动作数（`columns * effectiveRowsPerPage`）
    public var itemsPerPage: Int
    /// 受 `maxPages` 约束后实际展示的动作总数
    public var visibleItemCount: Int
    /// 每页实际行数（受短屏高度约束时可能自动压减至 1 行）
    public var rowsPerPage: Int
    /// 是否需要显示分页圆点指示器（`pageCount > 1`）
    public var showsPageControl: Bool
    /// 避让键盘与底部安全区后的可用底部最大 Y 坐标
    public var usableBottomY: CGFloat
    /// 避让顶部安全区后的可用顶部最小 Y 坐标
    public var usableTopY: CGFloat
}

/// 无 UI 副作用的纯值 Popover 布局计算器（供 `EMMessagePopoverMenuView` 与单元测试直接复用）
public enum EMPopoverLayoutCalculator {
    /// 左右安全留白
    public static let horizontalPadding: CGFloat = 12
    /// 上下安全留白
    public static let verticalPadding: CGFloat = 12
    /// 卡片与锚点气泡之间的垂直间距（含三角箭头高度）
    public static let anchorGap: CGFloat = 10
    /// 单行动作网格高度
    public static let actionRowHeight: CGFloat = 50
    /// 行间距
    public static let actionRowSpacing: CGFloat = 8
    /// 分页圆点指示器高度
    public static let pageControlHeight: CGFloat = 18
    /// 分割线容器高度
    public static let dividerHeight: CGFloat = 13
    /// 底部 Reaction 条高度
    public static let reactionBarHeight: CGFloat = 36
    /// 卡片内顶部留白
    public static let cardTopPadding: CGFloat = 10
    /// 卡片内底部留白
    public static let cardBottomPadding: CGFloat = 8
    /// Reaction 条单行最多展示的快捷表情数（超出截断并配合右侧 `+` 按钮）
    public static let maxQuickReactionsPerRow: Int = 6

    /// 计算 Popover 卡片的最终位置、弹出方向、三角箭头位置与分页参数
    public static func calculate(_ input: EMPopoverLayoutInput) -> EMPopoverLayoutResult {
        let viewportWidth = max(input.viewportSize.width, 320)
        let viewportHeight = max(input.viewportSize.height, 400)
        let safeCols = max(1, input.columns)
        let safeMaxPages = max(1, input.maxPages)
        let rawMaxRows = max(1, input.maxRowsPerPage)
        let safeItemCount = max(0, input.itemCount)

        // 计算顶部与底部可用边界（同时避让安全区与系统键盘高度）
        let usableTopY = input.safeAreaInsets.top + verticalPadding
        let bottomObstruction = max(input.safeAreaInsets.bottom, max(0, input.keyboardHeight))
        let usableBottomY = max(usableTopY + 80, viewportHeight - bottomObstruction - verticalPadding)
        let usableTotalHeight = usableBottomY - usableTopY

        // 计算卡片宽度（最大 312pt，小屏按左右留白钳制）
        let cardWidth = min(312, viewportWidth - horizontalPadding * 2)

        // 短屏或键盘弹出时根据可用高度约束每页行数，防止浮层超出可视区
        var effectiveMaxRows = rawMaxRows
        while effectiveMaxRows > 1 {
            let candidateHeight = estimateCardHeight(
                itemCount: safeItemCount,
                columns: safeCols,
                rowsPerPage: effectiveMaxRows,
                maxPages: safeMaxPages,
                hasReactionBar: input.hasReactionBar
            )
            if candidateHeight <= usableTotalHeight {
                break
            }
            effectiveMaxRows -= 1
        }

        let itemsPerPage = safeCols * effectiveMaxRows
        let maxVisibleItems = itemsPerPage * safeMaxPages
        let visibleItemCount = min(safeItemCount, maxVisibleItems)
        let pageCount = visibleItemCount == 0
            ? 1
            : min(safeMaxPages, max(1, (visibleItemCount + itemsPerPage - 1) / itemsPerPage))
        let actualRows = visibleItemCount == 0
            ? 0
            : min(effectiveMaxRows, (visibleItemCount + safeCols - 1) / safeCols)
        let showsPageControl = pageCount > 1

        // 估算最终卡片高度（确保不低于最小可视高度 56pt 且不超过可用总高）
        let rawCardHeight = estimateCardHeight(
            itemCount: visibleItemCount,
            columns: safeCols,
            rowsPerPage: max(1, actualRows),
            maxPages: safeMaxPages,
            hasReactionBar: input.hasReactionBar,
            forceShowsPageControl: showsPageControl
        )
        let cardHeight = min(usableTotalHeight, max(56, rawCardHeight))

        // 水平方向以锚点中心对齐，并钳制在左右留白内
        var cardX = input.anchorRect.midX - cardWidth / 2
        cardX = max(horizontalPadding, min(cardX, viewportWidth - horizontalPadding - cardWidth))

        // 垂直方向优先放在气泡上方；上方空间不足则自动翻转至气泡下方
        let spaceAbove = input.anchorRect.minY - anchorGap - usableTopY
        let spaceBelow = usableBottomY - (input.anchorRect.maxY + anchorGap)

        let placement: EMPopoverPlacement
        var cardY: CGFloat
        if spaceAbove >= cardHeight {
            placement = .above
            cardY = input.anchorRect.minY - anchorGap - cardHeight
        } else if spaceBelow >= cardHeight {
            placement = .below
            cardY = input.anchorRect.maxY + anchorGap
        } else if spaceAbove >= spaceBelow {
            // 上下都不足（极短屏或超大锚点）时取空间较大的一侧并钳制在可用区间内
            placement = .above
            cardY = max(usableTopY, min(input.anchorRect.minY - anchorGap - cardHeight, usableBottomY - cardHeight))
        } else {
            placement = .below
            cardY = max(usableTopY, min(input.anchorRect.maxY + anchorGap, usableBottomY - cardHeight))
        }

        // 计算相对卡片左边缘的三角箭头中心 X（留出 22pt 圆角安全区）
        let rawArrowX = input.anchorRect.midX - cardX
        let arrowCenterX = max(22, min(rawArrowX, cardWidth - 22))

        return EMPopoverLayoutResult(
            cardFrame: CGRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight),
            placement: placement,
            arrowCenterX: arrowCenterX,
            pageCount: pageCount,
            itemsPerPage: itemsPerPage,
            visibleItemCount: visibleItemCount,
            rowsPerPage: max(1, actualRows),
            showsPageControl: showsPageControl,
            usableBottomY: usableBottomY,
            usableTopY: usableTopY
        )
    }

    /// 根据动作行数、分页指示器与 Reaction 条精确估算卡片高度
    private static func estimateCardHeight(
        itemCount: Int,
        columns: Int,
        rowsPerPage: Int,
        maxPages: Int,
        hasReactionBar: Bool,
        forceShowsPageControl: Bool? = nil
    ) -> CGFloat {
        var height = cardTopPadding + cardBottomPadding
        if itemCount > 0 {
            let itemsPerPage = max(1, columns * rowsPerPage)
            let actualRows = min(rowsPerPage, (itemCount + columns - 1) / columns)
            height += CGFloat(actualRows) * actionRowHeight
            if actualRows > 1 {
                height += CGFloat(actualRows - 1) * actionRowSpacing
            }
            let pages = min(maxPages, max(1, (itemCount + itemsPerPage - 1) / itemsPerPage))
            let showDots = forceShowsPageControl ?? (pages > 1)
            if showDots {
                height += 4 + pageControlHeight
            }
        }
        if hasReactionBar {
            if itemCount > 0 {
                height += dividerHeight
            }
            height += reactionBarHeight
        }
        return height
    }
}

// MARK: - 表情面板与加号面板自适应高度与分页计算器

/// 底部扩展面板（表情面板 / 加号面板）自适应高度与分页计算工具
public enum EMPanelLayoutCalculator {
    /// 面板最小高度
    public static let minPanelHeight: CGFloat = 200
    /// 面板最大高度
    public static let maxPanelHeight: CGFloat = 300
    /// 面板占屏幕高度比例
    public static let heightRatio: CGFloat = 0.36

    /// 按屏幕高度自适应计算表情面板 / 加号面板高度：`clamp(200, H * 0.36, 300)`
    public static func adaptivePanelHeight(forScreenHeight screenHeight: CGFloat) -> CGFloat {
        let raw = floor(screenHeight * heightRatio)
        return min(maxPanelHeight, max(minPanelHeight, raw))
    }

    /// 计算加号面板分页结果（默认 `4 × 2 = 8` 项/页，受 `maxPages` 上限约束）
    public static func plusPanelPagination(
        itemCount: Int,
        columns: Int = 4,
        rows: Int = 2,
        maxPages: Int = 3
    ) -> (pageCount: Int, itemsPerPage: Int, visibleItemCount: Int) {
        let safeCols = max(1, columns)
        let safeRows = max(1, rows)
        let safeMaxPages = max(1, maxPages)
        let itemsPerPage = safeCols * safeRows
        let safeCount = max(0, itemCount)
        let visibleItemCount = min(safeCount, itemsPerPage * safeMaxPages)
        let pageCount = visibleItemCount == 0
            ? 1
            : min(safeMaxPages, max(1, (visibleItemCount + itemsPerPage - 1) / itemsPerPage))
        return (pageCount, itemsPerPage, visibleItemCount)
    }
}

// MARK: - 统一动作图标视图渲染器（Popover 网格与加号面板共用）

/// 统一动作图标渲染器：按 `iconViewBuilder > iconImage > UIImage(systemName: action.icon) > 内置默认 SF Symbol 映射 > ellipsis.circle` 优先级生成固定容器内的图标视图
@MainActor
public enum EMActionIconRenderer {
    /// 图标解析命中的来源档位（供调试与单元测试验证渲染优先级）
    public enum ResolvedSource: String, Sendable, Equatable {
        /// 最高优先级：宿主传入的自定义 UIView（iconViewBuilder）
        case customView
        /// 第二优先级：宿主传入的真实 UIImage（iconImage）
        case image
        /// 第三优先级：action.icon 指定的有效系统 SF Symbol
        case systemSymbol
        /// 第四优先级：内置动作 ID 默认 SF Symbol 映射或 ellipsis.circle 兜底
        case builtinFallback
    }

    /// 图标容器辅助标识（供 UI 自动化与单元测试定位）
    public static let containerAccessibilityIdentifier = "emkit_action_icon_container"

    /// 图标内部默认 UIImageView 辅助标识（供单元测试验证图片渲染）
    public static let imageViewAccessibilityIdentifier = "emkit_action_icon_image_view"

    /// 内置动作 ID 到默认 SF Symbol 名称的映射表
    public static let builtinSymbolMap: [String: String] = [
        // 消息长按常用动作（覆盖 copy/reply/forward/recall/delete/pin/edit/translate/report/favorite/remind/todo 等）
        "copy": "doc.on.doc",
        "reply": "arrowshape.turn.up.left",
        "quote": "arrowshape.turn.up.left",
        "forward": "arrowshape.turn.up.right",
        "recall": "arrow.uturn.backward",
        "delete": "trash",
        "pin": "pin",
        "unpin": "pin.slash",
        "edit": "pencil",
        "translate": "globe",
        "report": "exclamationmark.bubble",
        "favorite": "star",
        "collect": "star",
        "remind": "bell",
        "todo": "checkmark.circle",
        "multiSelect": "checkmark.circle",
        "multi_select": "checkmark.circle",
        "reaction": "face.smiling",
        "thread": "text.bubble",
        "voiceToText": "waveform",
        // 加号面板常用动作
        "image": "photo",
        "camera": "camera",
        "video": "video",
        "file": "doc",
        "location": "location",
        "card": "person.crop.rectangle",
        "quickReply": "bolt",
        "callAudio": "phone",
        "callVideo": "video.fill",
    ]

    /// 根据动作 ID 返回内置默认 SF Symbol 名称，未命中时兜底返回 `ellipsis.circle`
    public static func defaultSymbolName(for actionId: String) -> String {
        // 先精确匹配动作 ID，再尝试小写匹配，最后兜底 ellipsis.circle
        if let exact = builtinSymbolMap[actionId] {
            return exact
        }
        if let lower = builtinSymbolMap[actionId.lowercased()] {
            return lower
        }
        return "ellipsis.circle"
    }

    /// 判定当前动作实际命中的图标来源档位（无 UI 副作用）
    public static func resolveSource(for action: KitAction) -> ResolvedSource {
        // 1. 最高优先级：自定义视图构造器
        if action.iconViewBuilder != nil {
            return .customView
        }
        // 2. 第二优先级：真实 UIImage
        if action.iconImage != nil {
            return .image
        }
        // 3. 第三优先级：显式传入且可解析的系统 SF Symbol 名称
        if let iconName = action.icon, !iconName.isEmpty, UIImage(systemName: iconName) != nil {
            return .systemSymbol
        }
        // 4. 第四优先级：内置默认 SF Symbol 映射或兜底
        return .builtinFallback
    }

    /// 构造固定尺寸图标容器并按统一优先级挂载图标内容
    public static func makeIconContainer(
        for action: KitAction,
        tintColor: UIColor,
        pointSize: CGFloat = 17,
        weight: UIImage.SymbolWeight = .medium
    ) -> UIView {
        // 创建承载图标的固定容器，关闭交互透传给外层 UIControl
        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        container.accessibilityIdentifier = containerAccessibilityIdentifier

        // 1. 最高优先级：宿主通过 iconViewBuilder 提供自定义 UIView
        if let builder = action.iconViewBuilder {
            let customView = builder()
            // 统一使用 AutoLayout 填满图标容器，确保各类自定义视图（含 UIHostingController.view）尺寸受控
            customView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(customView)
            NSLayoutConstraint.activate([
                customView.topAnchor.constraint(equalTo: container.topAnchor),
                customView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                customView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                customView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
            return container
        }

        // 构造用于第 2 / 3 / 4 档的 UIImageView
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = tintColor
        imageView.isUserInteractionEnabled = false
        imageView.accessibilityIdentifier = imageViewAccessibilityIdentifier
        imageView.translatesAutoresizingMaskIntoConstraints = false

        // 2. 第二优先级：宿主传入的真实 UIImage
        if let customImage = action.iconImage {
            imageView.image = customImage
        } else {
            // 3. 第三优先级：action.icon 指定的系统 SF Symbol
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            if let iconName = action.icon,
               !iconName.isEmpty,
               let symbolImage = UIImage(systemName: iconName, withConfiguration: symbolConfig) {
                imageView.image = symbolImage
            } else {
                // 4. 第四优先级：内置动作 ID 默认 SF Symbol 映射，最终兜底 ellipsis.circle
                let fallbackName = defaultSymbolName(for: action.id)
                imageView.image = UIImage(systemName: fallbackName, withConfiguration: symbolConfig)
                    ?? UIImage(systemName: "ellipsis.circle", withConfiguration: symbolConfig)
            }
        }

        // 将 UIImageView 铺满图标容器
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }
}

// MARK: - 内置 5 列分页网格 Popover 气泡长按菜单

/// 内置 5 列分页网格 Popover 浮层菜单（当 `kit.messageMenuStyle == .popover` 时弹出）：
/// - 支持 `EMPopoverLayoutCalculator` 动态定位（上方空间不足自动翻转下方、水平钳制、键盘避让、三角箭头精准对齐锚点中心）；
/// - 超过 10 项（`5 × 2`）自动启用横向分页 `UIScrollView` + `UIPageControl` 圆点指示器，并受 `maxPages`（默认 3）约束；
/// - 底部 Reaction 快捷条单行最多 6 个表情 + 最右侧 `+` 按钮；
/// - 弹出时默认收起键盘，并监听 `keyboardWillChangeFrameNotification` 动态避让重算；支持滚动列表时外部调用 `dismiss(animated:)` 平滑关闭。
@MainActor
public final class EMMessagePopoverMenuView: UIView {

    /// 快捷 Reaction 默认表情列表（单行最多 6 个 + 右侧 `+` 按钮，默认 5 个与 v0.3.0 兼容）
    public static let defaultQuickReactions: [String] = ["👍", "❤️", "😄", "🤨", "😭"]

    /// 每行最大动作列数
    public static let columnsPerRow: Int = 5

    /// 每页最大行数（默认 2 行，即每页最多 10 项）
    public static let defaultMaxRowsPerPage: Int = 2

    /// 最大分页数（默认 3 页，即最多展示 30 项）
    public static let defaultMaxPages: Int = 3

    /// 实际展示的可用动作列表（已过滤不可见/禁用项并受 `maxPages` 上限约束）
    public private(set) var visibleActions: [KitAction] = []

    /// 实际展示的快捷 Reaction 表情列表（最多 6 个）
    public private(set) var displayedReactions: [String] = []

    /// 当前挂载的卡片容器（便于布局与测试检查）
    public let cardView = UIView()

    /// 动作分页滚动容器（便于单测检查分页与总页数）
    public let actionsScrollView = UIScrollView()

    /// 分页圆点指示器（页数 > 1 时显示）
    public let pageControl = UIPageControl()

    /// 快捷 Reaction 条容器（包含最多 6 个表情按钮 + 1 个 `+` 按钮）
    public let reactionBarStack = UIStackView()

    /// 最近一次布局计算结果（供单测直接校验翻转、箭头与分页）
    public private(set) var lastLayoutResult: EMPopoverLayoutResult?

    /// 是否已经关闭
    public private(set) var isDismissed: Bool = false

    /// 指向锚点气泡的三角箭头图层
    private let arrowLayer = CAShapeLayer()

    /// 动作上下文（用于快捷表情回应执行 Op）
    private let actionContext: MessageActionContext

    /// 当前主题配置
    private let theme: EMKitTheme

    /// 原始快捷 Reaction 表情列表
    public let quickReactions: [String]

    /// 每页最大行数
    public let maxRowsPerPage: Int

    /// 最大分页数
    public let maxPages: Int

    /// 弹出时是否默认收起键盘
    public let dismissKeyboardOnPresent: Bool

    /// 键盘高度变化时是否直接关闭浮层（默认 false：自动重算位置避让键盘）
    public let dismissOnKeyboardChange: Bool

    /// 点击 Reaction 条右侧 `+` 按钮回调（为空时弹出内置扩展表情选择器）
    public var onTapMoreReaction: (() -> Void)?

    /// 当前锚点视图弱引用（供键盘高度变化时动态重算位置）
    private weak var anchorView: UIView?

    /// 当前宿主容器弱引用
    private weak var hostContainerView: UIView?

    /// 当前记录的键盘高度
    private var currentKeyboardHeight: CGFloat = 0

    /// 动作网格按钮列表（按索引映射到 visibleActions）
    private var actionButtons: [UIControl] = []

    /// 快捷表情按钮列表
    private var reactionButtons: [UIButton] = []

    /// 动作分页区域高度约束
    private var actionsScrollHeightConstraint: NSLayoutConstraint?

    /// 关闭回调
    private var onDismiss: (() -> Void)?

    /// 初始化 Popover 菜单视图
    public init(
        context: MessageActionContext,
        actions: [KitAction],
        theme: EMKitTheme = .default,
        quickReactions: [String] = EMMessagePopoverMenuView.defaultQuickReactions,
        maxRowsPerPage: Int = EMMessagePopoverMenuView.defaultMaxRowsPerPage,
        maxPages: Int = EMMessagePopoverMenuView.defaultMaxPages,
        dismissKeyboardOnPresent: Bool = true,
        dismissOnKeyboardChange: Bool = false
    ) {
        self.actionContext = context
        self.theme = theme
        self.quickReactions = quickReactions
        self.maxRowsPerPage = max(1, maxRowsPerPage)
        self.maxPages = max(1, maxPages)
        self.dismissKeyboardOnPresent = dismissKeyboardOnPresent
        self.dismissOnKeyboardChange = dismissOnKeyboardChange
        // 自动过滤不可见或禁用动作，并按单页上限 * maxPages 截断
        let filtered = actions.filter { $0.visible && $0.style != .disabled }
        let maxTotal = Self.columnsPerRow * self.maxRowsPerPage * self.maxPages
        self.visibleActions = Array(filtered.prefix(maxTotal))
        // Reaction 条单行最多展示 6 个表情
        self.displayedReactions = Array(quickReactions.prefix(EMPopoverLayoutCalculator.maxQuickReactionsPerRow))
        super.init(frame: .zero)
        accessibilityIdentifier = "emkit_message_popover_menu"
        setupUI()
        registerKeyboardObserver()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// 在目标容器视图中锚定消息气泡弹出 5 列分页网格 Popover 菜单
    @discardableResult
    public static func present(
        in containerView: UIView,
        anchorView: UIView?,
        context: MessageActionContext,
        actions: [KitAction],
        theme: EMKitTheme = .default,
        quickReactions: [String] = EMMessagePopoverMenuView.defaultQuickReactions,
        keyboardHeight: CGFloat = 0,
        dismissKeyboardOnPresent: Bool = true,
        maxRowsPerPage: Int = EMMessagePopoverMenuView.defaultMaxRowsPerPage,
        maxPages: Int = EMMessagePopoverMenuView.defaultMaxPages,
        onDismiss: (() -> Void)? = nil
    ) -> EMMessagePopoverMenuView {
        // 先移除已有同类型浮层，避免叠加
        containerView.subviews
            .compactMap { $0 as? EMMessagePopoverMenuView }
            .forEach { $0.dismiss(animated: false) }

        // 默认收起键盘，避免键盘遮挡浮层
        if dismissKeyboardOnPresent {
            containerView.endEditing(true)
        }

        let menu = EMMessagePopoverMenuView(
            context: context,
            actions: actions,
            theme: theme,
            quickReactions: quickReactions,
            maxRowsPerPage: maxRowsPerPage,
            maxPages: maxPages,
            dismissKeyboardOnPresent: dismissKeyboardOnPresent
        )
        menu.anchorView = anchorView
        menu.hostContainerView = containerView
        menu.currentKeyboardHeight = dismissKeyboardOnPresent ? 0 : keyboardHeight
        menu.onDismiss = onDismiss
        menu.frame = containerView.bounds
        menu.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        containerView.addSubview(menu)
        menu.repositionCard(animated: false)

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
        guard !isDismissed else { return }
        isDismissed = true
        NotificationCenter.default.removeObserver(self)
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
            mainStack.topAnchor.constraint(equalTo: cardView.topAnchor, constant: EMPopoverLayoutCalculator.cardTopPadding),
            mainStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -EMPopoverLayoutCalculator.cardBottomPadding),
            mainStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 8),
            mainStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -8),
        ])

        // 1. 横向分页 5 列网格动作区（超 10 项自动分页，带 UIPageControl 圆点）
        if !visibleActions.isEmpty {
            actionsScrollView.isPagingEnabled = true
            actionsScrollView.showsHorizontalScrollIndicator = false
            actionsScrollView.delegate = self
            actionsScrollView.accessibilityIdentifier = "emkit_popover_actions_grid"
            actionsScrollView.translatesAutoresizingMaskIntoConstraints = false
            let heightConstraint = actionsScrollView.heightAnchor.constraint(equalToConstant: EMPopoverLayoutCalculator.actionRowHeight)
            heightConstraint.isActive = true
            actionsScrollHeightConstraint = heightConstraint
            mainStack.addArrangedSubview(actionsScrollView)

            pageControl.currentPageIndicatorTintColor = theme.primaryColor
            pageControl.pageIndicatorTintColor = theme.lineColor
            pageControl.hidesForSinglePage = true
            pageControl.isUserInteractionEnabled = false
            pageControl.accessibilityIdentifier = "emkit_popover_page_control"
            pageControl.translatesAutoresizingMaskIntoConstraints = false
            pageControl.heightAnchor.constraint(equalToConstant: EMPopoverLayoutCalculator.pageControlHeight).isActive = true
            pageControl.isHidden = true
            mainStack.addArrangedSubview(pageControl)
        }

        // 2. 底部分割线 + 快捷 Reaction 表情条（单行最多 6 个 + 最右侧 `+` 按钮）
        if !displayedReactions.isEmpty {
            if !visibleActions.isEmpty {
                let dividerWrapper = UIView()
                dividerWrapper.translatesAutoresizingMaskIntoConstraints = false
                let divider = UIView()
                divider.backgroundColor = theme.lineColor
                divider.translatesAutoresizingMaskIntoConstraints = false
                dividerWrapper.addSubview(divider)
                NSLayoutConstraint.activate([
                    dividerWrapper.heightAnchor.constraint(equalToConstant: EMPopoverLayoutCalculator.dividerHeight),
                    divider.leadingAnchor.constraint(equalTo: dividerWrapper.leadingAnchor, constant: 4),
                    divider.trailingAnchor.constraint(equalTo: dividerWrapper.trailingAnchor, constant: -4),
                    divider.centerYAnchor.constraint(equalTo: dividerWrapper.centerYAnchor),
                    divider.heightAnchor.constraint(equalToConstant: 0.6),
                ])
                mainStack.addArrangedSubview(dividerWrapper)
            }

            reactionBarStack.axis = .horizontal
            reactionBarStack.distribution = .fillEqually
            reactionBarStack.alignment = .center
            reactionBarStack.spacing = 2
            reactionBarStack.accessibilityIdentifier = "emkit_popover_reaction_bar"

            let existingReactions = SdkBridge.shared.messageReactions[actionContext.message.messageId]
                ?? actionContext.message.reactions
                ?? []

            for (idx, emoji) in displayedReactions.enumerated() {
                let isAdded = existingReactions.first(where: { $0.reaction == emoji })?.isAddedBySelf == true
                let btn = UIButton(type: .system)
                btn.tag = idx
                btn.setTitle(emoji, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 21)
                btn.backgroundColor = isAdded ? theme.primaryColor.withAlphaComponent(0.14) : .clear
                btn.layer.cornerRadius = 10
                btn.translatesAutoresizingMaskIntoConstraints = false
                btn.heightAnchor.constraint(equalToConstant: EMPopoverLayoutCalculator.reactionBarHeight).isActive = true
                btn.addTarget(self, action: #selector(handleTapReaction(_:)), for: .touchUpInside)
                reactionButtons.append(btn)
                reactionBarStack.addArrangedSubview(btn)
            }

            // 最右侧 `+` 按钮（触发更多表情回应）
            let moreBtn = UIButton(type: .system)
            moreBtn.setImage(
                UIImage(systemName: "plus.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)),
                for: .normal
            )
            moreBtn.tintColor = theme.mutedColor
            moreBtn.layer.cornerRadius = 10
            moreBtn.accessibilityIdentifier = "emkit_popover_reaction_more"
            moreBtn.translatesAutoresizingMaskIntoConstraints = false
            moreBtn.heightAnchor.constraint(equalToConstant: EMPopoverLayoutCalculator.reactionBarHeight).isActive = true
            moreBtn.addTarget(self, action: #selector(handleTapMoreReaction), for: .touchUpInside)
            reactionBarStack.addArrangedSubview(moreBtn)

            mainStack.addArrangedSubview(reactionBarStack)
        }
    }

    /// 按计算结果重构动作分页网格内容
    private func rebuildActionPages(layout: EMPopoverLayoutResult) {
        actionsScrollView.subviews.forEach { $0.removeFromSuperview() }
        actionButtons.removeAll()
        guard !visibleActions.isEmpty else { return }

        let pageWidth = max(160, layout.cardFrame.width - 16)
        let cols = Self.columnsPerRow
        let rowsPerPage = max(1, layout.rowsPerPage)
        let itemsPerPage = cols * rowsPerPage
        let displayCount = min(visibleActions.count, layout.visibleItemCount)
        let pageCount = max(1, layout.pageCount)

        let gridHeight = CGFloat(rowsPerPage) * EMPopoverLayoutCalculator.actionRowHeight
            + CGFloat(max(0, rowsPerPage - 1)) * EMPopoverLayoutCalculator.actionRowSpacing
        actionsScrollHeightConstraint?.constant = gridHeight
        actionsScrollView.contentSize = CGSize(width: pageWidth * CGFloat(pageCount), height: gridHeight)

        pageControl.numberOfPages = pageCount
        pageControl.currentPage = 0
        pageControl.isHidden = !layout.showsPageControl

        let itemWidth = pageWidth / CGFloat(cols)
        let rowHeight = EMPopoverLayoutCalculator.actionRowHeight
        let rowSpacing = EMPopoverLayoutCalculator.actionRowSpacing

        for idx in 0..<displayCount {
            let page = idx / itemsPerPage
            let inPage = idx % itemsPerPage
            let row = inPage / cols
            let col = inPage % cols

            let x = CGFloat(page) * pageWidth + CGFloat(col) * itemWidth
            let y = CGFloat(row) * (rowHeight + rowSpacing)

            let btn = makeActionItemView(action: visibleActions[idx], index: idx)
            btn.frame = CGRect(x: x, y: y, width: itemWidth, height: rowHeight)
            actionButtons.append(btn)
            actionsScrollView.addSubview(btn)
        }
    }

    /// 构造单个网格动作项（上方统一优先级图标容器 + 下方居中短标题）
    private func makeActionItemView(action: KitAction, index: Int) -> UIControl {
        let item = UIControl()
        item.tag = index
        item.layer.cornerRadius = 8
        item.addTarget(self, action: #selector(handleTapAction(_:)), for: .touchUpInside)
        item.accessibilityLabel = action.label
        item.accessibilityIdentifier = "emkit_popover_action_\(action.id)"

        // 根据动作语义样式决定图标与标题前景色
        let tintColor: UIColor = (action.style == .destructive)
            ? theme.badgeColor
            : (action.style == .primary ? theme.primaryColor : theme.incomingTextColor)

        // 使用统一动作图标渲染器（iconViewBuilder > iconImage > SF Symbol > 内置默认映射）
        let iconContainer = EMActionIconRenderer.makeIconContainer(
            for: action,
            tintColor: tintColor,
            pointSize: 17,
            weight: .medium
        )
        iconContainer.translatesAutoresizingMaskIntoConstraints = false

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

        item.addSubview(iconContainer)
        item.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            iconContainer.topAnchor.constraint(equalTo: item.topAnchor, constant: 6),
            iconContainer.centerXAnchor.constraint(equalTo: item.centerXAnchor),
            iconContainer.widthAnchor.constraint(equalToConstant: 22),
            iconContainer.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.topAnchor.constraint(equalTo: iconContainer.bottomAnchor, constant: 4),
            titleLabel.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: item.trailingAnchor, constant: -2),
            titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: item.bottomAnchor, constant: -4),
        ])
        return item
    }

    // MARK: - 锚点定位、键盘动态避让与三角箭头绘制

    /// 监听键盘高度变化，动态重算浮层位置（或按配置自动关闭）
    private func registerKeyboardObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardWillChangeFrame(_ note: Notification) {
        guard !isDismissed, let containerView = hostContainerView ?? superview else { return }
        guard let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let localFrame = containerView.convert(endFrame, from: nil)
        let overlap = max(0, containerView.bounds.maxY - localFrame.minY)
        currentKeyboardHeight = overlap
        if dismissOnKeyboardChange && overlap > 0 {
            dismiss(animated: true)
            return
        }
        repositionCard(animated: true)
    }

    /// 调用 `EMPopoverLayoutCalculator` 重新计算卡片坐标、分页布局与三角箭头
    public func repositionCard(animated: Bool = false) {
        guard let containerView = hostContainerView ?? superview else { return }
        let containerSize = CGSize(
            width: max(containerView.bounds.width, 320),
            height: max(containerView.bounds.height, 400)
        )

        // 换算锚点在容器中的坐标
        let anchorRect: CGRect
        if let anchorView, anchorView.window != nil || anchorView.superview != nil {
            anchorRect = anchorView.convert(anchorView.bounds, to: containerView)
        } else {
            anchorRect = CGRect(
                x: containerSize.width / 2 - 40,
                y: containerSize.height / 2 - 20,
                width: 80,
                height: 40
            )
        }

        let input = EMPopoverLayoutInput(
            anchorRect: anchorRect,
            viewportSize: containerSize,
            safeAreaInsets: containerView.safeAreaInsets,
            keyboardHeight: currentKeyboardHeight,
            itemCount: visibleActions.count,
            columns: Self.columnsPerRow,
            maxRowsPerPage: maxRowsPerPage,
            maxPages: maxPages,
            hasReactionBar: !displayedReactions.isEmpty
        )
        let result = EMPopoverLayoutCalculator.calculate(input)
        lastLayoutResult = result
        rebuildActionPages(layout: result)

        let applyLayout: () -> Void = {
            self.cardView.frame = result.cardFrame
            self.updateArrowPath(result: result)
        }
        if animated {
            UIView.animate(withDuration: 0.2, animations: applyLayout)
        } else {
            applyLayout()
        }
    }

    /// 绘制指向锚点中心 X 的三角箭头
    private func updateArrowPath(result: EMPopoverLayoutResult) {
        let arrowWidth: CGFloat = 14
        let arrowHeight: CGFloat = 8
        let arrowCenterX = result.arrowCenterX
        let cardHeight = result.cardFrame.height

        let path = UIBezierPath()
        switch result.placement {
        case .above:
            // 卡片在上方，箭头向下指向气泡
            let baseY = cardHeight - 0.5
            path.move(to: CGPoint(x: arrowCenterX - arrowWidth / 2, y: baseY))
            path.addLine(to: CGPoint(x: arrowCenterX, y: baseY + arrowHeight))
            path.addLine(to: CGPoint(x: arrowCenterX + arrowWidth / 2, y: baseY))
            path.close()
        case .below:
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
        guard sender.tag >= 0, sender.tag < displayedReactions.count else { return }
        let emoji = displayedReactions[sender.tag]
        toggleReaction(emoji)
    }

    @objc private func handleTapMoreReaction() {
        if let onTapMoreReaction {
            dismiss(animated: true)
            onTapMoreReaction()
            return
        }
        let ctx = actionContext
        dismiss(animated: true)
        guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
        // 默认内置扩展表情选择弹窗
        let moreEmojis = ["🎉", "👏", "🙏", "👌", "🤝", "😮", "😢", "😡"]
        let sheet = UIAlertController(title: "更多表情回应", message: nil, preferredStyle: .actionSheet)
        for emoji in moreEmojis {
            sheet.addAction(UIAlertAction(title: emoji, style: .default) { _ in
                Self.performToggleReaction(emoji, context: ctx)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        vc.present(sheet, animated: true)
    }

    private func toggleReaction(_ emoji: String) {
        let ctx = actionContext
        dismiss(animated: true)
        Self.performToggleReaction(emoji, context: ctx)
    }

    private static func performToggleReaction(_ emoji: String, context ctx: MessageActionContext) {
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

extension EMMessagePopoverMenuView: UIScrollViewDelegate {
    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        let width = max(scrollView.bounds.width, 1)
        pageControl.currentPage = Int(round(scrollView.contentOffset.x / width))
    }
}
