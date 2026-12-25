import AVFoundation
import AVKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 加号分页网格视图（对齐设计稿 15：白底圆角图标方块 + 下方居中文字）

/// 聊天页底部加号面板：分页网格展示全部一期及后续期入口
@MainActor
public final class ComposerPlusGridView: UIView {

    private let scrollView = UIScrollView()
    private let pageControl = UIPageControl()
    private var actions: [KitAction] = []
    private var theme: EMKitTheme = .default

    /// 每行图标个数（默认 4）
    public let columnsPerRow: Int = 4
    /// 每页行数（默认 2，即 4 × 2 = 8 项/页）
    public let rowsPerPage: Int = 2
    /// 允许的最大分页数（默认 3 页，超出页数上限的入口自动截断）
    public let maxPages: Int = 3
    /// 当前实际分页数（便于单测断言）
    public private(set) var pageCount: Int = 1
    /// 受 `maxPages` 约束后实际展示的入口总数（便于单测断言）
    public private(set) var visibleActionCount: Int = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = theme.backgroundColor

        let topBorder = UIView()
        topBorder.backgroundColor = theme.lineColor
        topBorder.translatesAutoresizingMaskIntoConstraints = false

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        pageControl.currentPageIndicatorTintColor = theme.primaryColor
        pageControl.pageIndicatorTintColor = theme.lineColor
        pageControl.translatesAutoresizingMaskIntoConstraints = false

        addSubview(topBorder)
        addSubview(scrollView)
        addSubview(pageControl)

        NSLayoutConstraint.activate([
            topBorder.topAnchor.constraint(equalTo: topAnchor),
            topBorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBorder.heightAnchor.constraint(equalToConstant: 0.5),

            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: pageControl.topAnchor, constant: -4),

            pageControl.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageControl.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            pageControl.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private var lastLayoutSize: CGSize = .zero

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastLayoutSize, bounds.width > 0 else { return }
        lastLayoutSize = bounds.size
        rebuildPages()
    }

    /// 绑定动作列表并重新分页布局
    public func configure(actions: [KitAction], theme: EMKitTheme = .default) {
        self.actions = actions
        self.theme = theme
        backgroundColor = theme.backgroundColor
        pageControl.currentPageIndicatorTintColor = theme.primaryColor
        lastLayoutSize = .zero
        setNeedsLayout()
    }

    private func rebuildPages() {
        scrollView.subviews.forEach { $0.removeFromSuperview() }
        // 按 4 × 2 = 8 项/页分页并受 maxPages 上限约束
        let pagination = EMPanelLayoutCalculator.plusPanelPagination(
            itemCount: actions.count,
            columns: columnsPerRow,
            rows: rowsPerPage,
            maxPages: maxPages
        )
        let pageSize = pagination.itemsPerPage
        let width = max(bounds.width, 320)
        let height = max(scrollView.bounds.height, 160)
        pageCount = pagination.pageCount
        visibleActionCount = pagination.visibleItemCount
        pageControl.numberOfPages = pageCount
        pageControl.isHidden = pageCount <= 1

        scrollView.contentSize = CGSize(width: width * CGFloat(pageCount), height: height)

        let itemWidth = width / CGFloat(columnsPerRow)
        let itemHeight = height / CGFloat(rowsPerPage)

        for (index, action) in actions.prefix(visibleActionCount).enumerated() {
            let page = index / pageSize
            let indexInPage = index % pageSize
            let row = indexInPage / columnsPerRow
            let col = indexInPage % columnsPerRow

            let x = CGFloat(page) * width + CGFloat(col) * itemWidth
            let y = CGFloat(row) * itemHeight

            let container = UIControl(frame: CGRect(x: x, y: y, width: itemWidth, height: itemHeight))
            container.tag = index
            // 绑定无障碍标识便于 UI 自动化与单元测试定位单个加号入口
            container.accessibilityIdentifier = "emkit_plus_action_\(action.id)"
            container.addTarget(self, action: #selector(didTapItem(_:)), for: .touchUpInside)

            let iconBoxSize: CGFloat = 50
            let iconBox = UIView(frame: CGRect(
                x: (itemWidth - iconBoxSize) / 2,
                y: 4,
                width: iconBoxSize,
                height: iconBoxSize
            ))
            iconBox.backgroundColor = theme.surfaceColor
            iconBox.layer.cornerRadius = 14
            iconBox.layer.borderWidth = 0.5
            iconBox.layer.borderColor = theme.lineColor.cgColor
            iconBox.isUserInteractionEnabled = false

            // 根据动作语义样式决定图标前景色
            let iconTintColor: UIColor = (action.style == .destructive)
                ? theme.badgeColor
                : (action.style == .primary ? theme.primaryColor : theme.incomingTextColor)
            // 通过统一动作图标渲染器挂载图标容器（iconViewBuilder > iconImage > SF Symbol > 内置默认映射）
            let iconContainer = EMActionIconRenderer.makeIconContainer(
                for: action,
                tintColor: iconTintColor,
                pointSize: 20,
                weight: .regular
            )
            iconContainer.frame = CGRect(x: 13, y: 13, width: 24, height: 24)
            iconBox.addSubview(iconContainer)

            let titleLabel = UILabel(frame: CGRect(x: 4, y: iconBoxSize + 8, width: itemWidth - 8, height: 16))
            titleLabel.text = action.label
            titleLabel.font = .systemFont(ofSize: 11.5)
            titleLabel.textColor = theme.mutedColor
            titleLabel.textAlignment = .center
            titleLabel.isUserInteractionEnabled = false

            container.addSubview(iconBox)
            container.addSubview(titleLabel)
            scrollView.addSubview(container)
        }
    }

    @objc private func didTapItem(_ sender: UIControl) {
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

// MARK: - 底部常用表情面板（高度自适应 clamp(200, H*0.36, 300)）

/// 聊天页底部常用表情面板：网格展示常用 Emoji，支持一键插入与删除
@MainActor
public final class ComposerEmojiPanelView: UIView {
    /// 内置常用表情集合
    public static let defaultEmojis: [String] = [
        "😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂",
        "🙂", "😉", "😊", "😇", "🥰", "😍", "🤩", "😘",
        "😋", "😜", "🤪", "🤨", "🤔", "🤫", "🤗", "🤭",
        "😏", "😒", "🙄", "😬", "😌", "😔", "😪", "😴",
        "😷", "🤒", "🥵", "🥶", "😱", "😭", "😡", "🤯",
        "👍", "👎", "👏", "🙌", "🤝", "🙏", "❤️", "🎉",
    ]

    private let scrollView = UIScrollView()
    private let deleteButton = UIButton(type: .system)
    private var theme: EMKitTheme = .default
    /// 选中某个表情回调
    public var onSelectEmoji: ((String) -> Void)?
    /// 点击退格删除按钮回调
    public var onTapDelete: (() -> Void)?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "emkit_emoji_panel"

        let topBorder = UIView()
        topBorder.backgroundColor = theme.lineColor
        topBorder.translatesAutoresizingMaskIntoConstraints = false

        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        deleteButton.setImage(UIImage(systemName: "delete.left"), for: .normal)
        deleteButton.tintColor = theme.incomingTextColor
        deleteButton.backgroundColor = theme.surfaceColor
        deleteButton.layer.cornerRadius = 10
        deleteButton.layer.borderWidth = 0.5
        deleteButton.layer.borderColor = theme.lineColor.cgColor
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        deleteButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(topBorder)
        addSubview(scrollView)
        addSubview(deleteButton)

        NSLayoutConstraint.activate([
            topBorder.topAnchor.constraint(equalTo: topAnchor),
            topBorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBorder.heightAnchor.constraint(equalToConstant: 0.5),

            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            deleteButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            deleteButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            deleteButton.widthAnchor.constraint(equalToConstant: 48),
            deleteButton.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private var lastWidth: CGFloat = 0

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, abs(bounds.width - lastWidth) > 0.5 else { return }
        lastWidth = bounds.width
        rebuildGrid()
    }

    /// 配置主题配色
    public func configure(theme: EMKitTheme) {
        self.theme = theme
        backgroundColor = theme.backgroundColor
        deleteButton.tintColor = theme.incomingTextColor
        deleteButton.backgroundColor = theme.surfaceColor
        deleteButton.layer.borderColor = theme.lineColor.cgColor
    }

    private func rebuildGrid() {
        scrollView.subviews.forEach { $0.removeFromSuperview() }
        let cols = 8
        let contentWidth = max(240, scrollView.bounds.width)
        let cellWidth = contentWidth / CGFloat(cols)
        let cellHeight: CGFloat = 40

        for (idx, emoji) in Self.defaultEmojis.enumerated() {
            let row = idx / cols
            let col = idx % cols
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(emoji, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 25)
            btn.frame = CGRect(x: CGFloat(col) * cellWidth, y: CGFloat(row) * cellHeight, width: cellWidth, height: cellHeight)
            btn.addTarget(self, action: #selector(handleTapEmoji(_:)), for: .touchUpInside)
            scrollView.addSubview(btn)
        }
        let rows = (Self.defaultEmojis.count + cols - 1) / cols
        scrollView.contentSize = CGSize(width: contentWidth, height: CGFloat(rows) * cellHeight + 44)
    }

    @objc private func handleTapEmoji(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < Self.defaultEmojis.count else { return }
        onSelectEmoji?(Self.defaultEmojis[sender.tag])
    }

    @objc private func handleDelete() {
        onTapDelete?()
    }
}

// MARK: - 按住说话录音中居中浮层 HUD

/// 微信风格按住说话录音浮层（支持实时计时与上滑取消状态切换）
@MainActor
final class EMVoiceRecordingHUD: UIView {
    private let iconView = UIImageView()
    private let timerLabel = UILabel()
    private let hintLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 0.86)
        layer.cornerRadius = 16
        clipsToBounds = true
        isUserInteractionEnabled = false
        accessibilityIdentifier = "emkit_voice_recording_hud"

        iconView.image = UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .medium))
        iconView.tintColor = .white
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        timerLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        timerLabel.textColor = .white
        timerLabel.textAlignment = .center
        timerLabel.text = "0:00"
        timerLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.font = .systemFont(ofSize: 12, weight: .medium)
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.88)
        hintLabel.textAlignment = .center
        hintLabel.text = "松开发送，上滑取消"
        hintLabel.layer.cornerRadius = 6
        hintLabel.clipsToBounds = true
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(timerLabel)
        addSubview(hintLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 154),
            heightAnchor.constraint(equalToConstant: 154),

            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 44),
            iconView.heightAnchor.constraint(equalToConstant: 44),

            timerLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 12),
            timerLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            timerLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            hintLabel.topAnchor.constraint(equalTo: timerLabel.bottomAnchor, constant: 12),
            hintLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            hintLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            hintLabel.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 更新录音秒数与是否处于上滑取消态
    func update(seconds: Int, isCancelling: Bool, dangerColor: UIColor) {
        let clamped = max(0, seconds)
        timerLabel.text = String(format: "%d:%02d", clamped / 60, clamped % 60)
        if isCancelling {
            iconView.image = UIImage(systemName: "arrow.uturn.backward.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .medium))
            iconView.tintColor = dangerColor
            hintLabel.text = "松开手指，取消发送"
            hintLabel.backgroundColor = dangerColor.withAlphaComponent(0.9)
        } else {
            iconView.image = UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .medium))
            iconView.tintColor = .white
            hintLabel.text = "松开发送，上滑取消"
            hintLabel.backgroundColor = .clear
        }
    }
}

// MARK: - 固定尺寸位置卡片气泡（232 × 68pt，单行尾部省略）

/// 默认位置消息气泡视图：固定宽度 232pt、固定高度 68pt，标题与地址均单行尾部省略
@MainActor
final class EMLocationBubbleView: UIView {
    /// 固定宽度常量
    static let fixedWidth: CGFloat = 232
    /// 固定高度常量
    static let fixedHeight: CGFloat = 68

    let titleLabel = UILabel()
    let addressLabel = UILabel()
    private let pinBox = UIView()
    private let pinIcon = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 12
        clipsToBounds = true
        accessibilityIdentifier = "emkit_location_bubble"

        titleLabel.font = .systemFont(ofSize: 14.5, weight: .semibold)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addressLabel.font = .systemFont(ofSize: 11.5)
        addressLabel.numberOfLines = 1
        addressLabel.lineBreakMode = .byTruncatingTail
        addressLabel.translatesAutoresizingMaskIntoConstraints = false

        pinBox.layer.cornerRadius = 8
        pinBox.translatesAutoresizingMaskIntoConstraints = false

        pinIcon.image = UIImage(systemName: "mappin.and.ellipse")
        pinIcon.tintColor = .white
        pinIcon.contentMode = .scaleAspectFit
        pinIcon.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(addressLabel)
        addSubview(pinBox)
        pinBox.addSubview(pinIcon)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.fixedWidth),
            heightAnchor.constraint(equalToConstant: Self.fixedHeight),

            pinBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            pinBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            pinBox.widthAnchor.constraint(equalToConstant: 40),
            pinBox.heightAnchor.constraint(equalToConstant: 40),

            pinIcon.centerXAnchor.constraint(equalTo: pinBox.centerXAnchor),
            pinIcon.centerYAnchor.constraint(equalTo: pinBox.centerYAnchor),
            pinIcon.widthAnchor.constraint(equalToConstant: 20),
            pinIcon.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: pinBox.leadingAnchor, constant: -10),

            addressLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            addressLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            addressLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 配置位置卡片显示
    func configure(location: Location, isOutgoing: Bool, theme: EMKitTheme) {
        backgroundColor = isOutgoing ? theme.outgoingBubbleColor : theme.incomingBubbleColor
        layer.borderWidth = isOutgoing ? 0 : 0.8
        layer.borderColor = theme.lineColor.cgColor
        titleLabel.text = (location.name?.isEmpty == false) ? location.name : "位置"
        titleLabel.textColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
        let fallbackCoord = String(format: "%.4f, %.4f", location.latitude, location.longitude)
        addressLabel.text = (location.address?.isEmpty == false) ? location.address : fallbackCoord
        addressLabel.textColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.78) : theme.mutedColor
        pinBox.backgroundColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.22) : theme.primaryColor
    }
}

// MARK: - 微信风格文件附件卡片（文件名 + 大小 + 折角图标 + 下载进度）

/// 微信风格文件气泡视图：强制固定高度 64pt、最大宽度 236pt，文件名单行中间省略（保留扩展名），副标题单行尾部省略
@MainActor
final class EMFileBubbleView: UIView {
    /// 文件气泡强制固定高度（64pt）
    static let fixedHeight: CGFloat = 64
    /// 文件气泡强制最大/固定宽度（236pt）
    static let fixedWidth: CGFloat = 236

    let nameLabel = UILabel()
    let metaLabel = UILabel()
    private let progressBar = UIProgressView(progressViewStyle: .default)
    private let iconBox = UIView()
    private let iconImage = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        layer.cornerRadius = 12
        layer.borderWidth = 0.8
        layer.borderColor = UIColor(red: 228 / 255.0, green: 233 / 255.0, blue: 231 / 255.0, alpha: 1).cgColor
        clipsToBounds = true
        accessibilityIdentifier = "emkit_file_bubble"

        // 文件名强制单行 + 中间省略
        nameLabel.font = .systemFont(ofSize: 14.5, weight: .medium)
        nameLabel.textColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 1)
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        // 副标题强制单行 + 尾部省略
        metaLabel.font = .systemFont(ofSize: 11.5)
        metaLabel.textColor = UIColor(red: 126 / 255.0, green: 140 / 255.0, blue: 136 / 255.0, alpha: 1)
        metaLabel.numberOfLines = 1
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        progressBar.trackTintColor = UIColor(red: 228 / 255.0, green: 233 / 255.0, blue: 231 / 255.0, alpha: 1)
        progressBar.progressTintColor = UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1)
        progressBar.isHidden = true
        progressBar.translatesAutoresizingMaskIntoConstraints = false

        iconBox.layer.cornerRadius = 8
        iconBox.translatesAutoresizingMaskIntoConstraints = false

        iconImage.tintColor = .white
        iconImage.contentMode = .scaleAspectFit
        iconImage.translatesAutoresizingMaskIntoConstraints = false

        addSubview(nameLabel)
        addSubview(metaLabel)
        addSubview(progressBar)
        addSubview(iconBox)
        iconBox.addSubview(iconImage)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.fixedWidth),
            heightAnchor.constraint(equalToConstant: Self.fixedHeight),

            iconBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            iconBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 40),
            iconBox.heightAnchor.constraint(equalToConstant: 44),

            iconImage.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            iconImage.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            iconImage.widthAnchor.constraint(equalToConstant: 20),
            iconImage.heightAnchor.constraint(equalToConstant: 20),

            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 13),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(equalTo: iconBox.leadingAnchor, constant: -10),

            metaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
            metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            metaLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            progressBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            progressBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(
        attachment: Attachment,
        isOutgoing: Bool,
        theme: EMKitTheme = .default,
        uploadProgress: Int?,
        downloadProgress: Int?
    ) {
        // 按收发方向读取主题配色，去除硬编码白底与固定绿
        backgroundColor = isOutgoing ? theme.outgoingBubbleColor : theme.incomingBubbleColor
        layer.borderWidth = isOutgoing ? 0 : 0.8
        layer.borderColor = theme.lineColor.cgColor

        let primaryText = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
        let secondaryText = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.78) : theme.mutedColor
        nameLabel.textColor = primaryText
        metaLabel.textColor = secondaryText
        progressBar.trackTintColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.28) : theme.lineColor
        progressBar.progressTintColor = isOutgoing ? theme.outgoingTextColor : theme.primaryColor

        let fileName = attachment.fileName ?? "未知文件"
        // 超长文件名先经过保留扩展名的中间省略工具处理，配合 UILabel .byTruncatingMiddle 双重兜底
        nameLabel.text = EMTextTruncator.middleTruncateFileName(fileName, maxLength: 26)
        let sizeText = Self.formatSize(attachment.sizeBytes ?? 0)
        let hasLocal = MessageCollectionViewCell.hasValidLocalFile(attachment.localPath)

        if isOutgoing {
            if let pct = uploadProgress {
                metaLabel.text = "\(sizeText) · 上传中 \(pct)%"
                progressBar.isHidden = false
                progressBar.progress = Float(max(0, min(100, pct))) / 100.0
            } else {
                metaLabel.text = "\(sizeText) · 已上传"
                progressBar.isHidden = true
            }
        } else {
            if let pct = downloadProgress {
                metaLabel.text = "\(sizeText) · 下载中 \(pct)%"
                progressBar.isHidden = false
                progressBar.progress = Float(max(0, min(100, pct))) / 100.0
            } else if hasLocal {
                metaLabel.text = "\(sizeText) · 已下载"
                progressBar.isHidden = true
            } else {
                metaLabel.text = "\(sizeText) · 点击下载"
                progressBar.isHidden = true
            }
        }

        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "mp3", "m4a", "wav", "aac":
            iconBox.backgroundColor = UIColor(red: 92 / 255.0, green: 107 / 255.0, blue: 145 / 255.0, alpha: 1)
            iconImage.image = UIImage(systemName: "waveform")
        case "pdf":
            iconBox.backgroundColor = UIColor(red: 214 / 255.0, green: 79 / 255.0, blue: 79 / 255.0, alpha: 1)
            iconImage.image = UIImage(systemName: "doc.richtext.fill")
        case "zip", "rar", "7z", "tar", "gz":
            iconBox.backgroundColor = UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1)
            iconImage.image = UIImage(systemName: "doc.zipper")
        case "md", "txt", "json", "swift", "ts", "kt":
            iconBox.backgroundColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.22) : theme.primaryColor
            iconImage.image = UIImage(systemName: "doc.text.fill")
        default:
            iconBox.backgroundColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.22) : UIColor(red: 74 / 255.0, green: 91 / 255.0, blue: 181 / 255.0, alpha: 1)
            iconImage.image = UIImage(systemName: "doc.fill")
        }
    }

    private static func formatSize(_ bytes: Int) -> String {
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f M", Double(bytes) / (1024.0 * 1024.0))
        } else if bytes >= 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        } else {
            return "\(max(1, bytes)) B"
        }
    }
}

// MARK: - 微信风格语音消息气泡（弹性宽度 + 三道声波逐级律动动画）

/// 绘制三道声波弧线的轻量自定义视图，支持 1→2→3 逐级律动播放动画
@MainActor
final class EMVoiceWaveView: UIView {
    private var arcLayers: [CAShapeLayer] = []
    private var animTimer: Timer?
    private var step: Int = 3
    private var isOutgoing: Bool = true
    private var waveColor: UIColor = .white

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        for _ in 0..<3 {
            let l = CAShapeLayer()
            l.fillColor = UIColor.clear.cgColor
            l.lineCap = .round
            l.lineWidth = 1.8
            layer.addSublayer(l)
            arcLayers.append(l)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rebuildArcs()
    }

    func configure(isOutgoing: Bool, color: UIColor, playing: Bool) {
        self.isOutgoing = isOutgoing
        self.waveColor = color
        rebuildArcs()
        if playing {
            startAnimating()
        } else {
            stopAnimating()
        }
    }

    private func rebuildArcs() {
        let h = bounds.height > 0 ? bounds.height : 18
        let w = bounds.width > 0 ? bounds.width : 18
        let center = CGPoint(x: isOutgoing ? w - 3 : 3, y: h / 2)
        let radii: [CGFloat] = [3.2, 7.0, 10.8]
        let startAngle: CGFloat = isOutgoing ? (.pi * 0.72) : (-.pi * 0.28)
        let endAngle: CGFloat = isOutgoing ? (.pi * 1.28) : (.pi * 0.28)

        for (idx, l) in arcLayers.enumerated() {
            l.strokeColor = waveColor.cgColor
            let path = UIBezierPath(arcCenter: center, radius: radii[idx], startAngle: startAngle, endAngle: endAngle, clockwise: true)
            l.path = path.cgPath
        }
        updateVisibility()
    }

    private func updateVisibility() {
        for (idx, l) in arcLayers.enumerated() {
            l.opacity = idx < step ? 1.0 : 0.18
        }
    }

    func startAnimating() {
        guard animTimer == nil else { return }
        step = 1
        updateVisibility()
        animTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.step = (self.step % 3) + 1
                self.updateVisibility()
            }
        }
    }

    func stopAnimating() {
        animTimer?.invalidate()
        animTimer = nil
        step = 3
        updateVisibility()
    }

    deinit {
        animTimer?.invalidate()
    }
}

/// 微信风格语音条：宽度随 `1" ~ 60"` 线性钳制，播放时展示声波动画
@MainActor
final class EMVoiceBubbleView: UIView {
    /// 语音气泡最小宽度（对应 1 秒）
    static let minWidth: CGFloat = 86
    /// 语音气泡最大宽度（对应 60 秒）
    static let maxWidth: CGFloat = 206

    private let durationLabel = UILabel()
    private let waveView = EMVoiceWaveView()
    private let stack = UIStackView()
    private var widthConstraint: NSLayoutConstraint!

    /// 根据语音时长（秒）按 `1" ~ 60"` 线性钳制计算气泡宽度
    static func bubbleWidth(forDurationSec sec: Int) -> CGFloat {
        let clamped = min(60, max(1, sec))
        let ratio = CGFloat(clamped - 1) / 59.0
        return round(minWidth + ratio * (maxWidth - minWidth))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        durationLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        waveView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            waveView.widthAnchor.constraint(equalToConstant: 18),
            waveView.heightAnchor.constraint(equalToConstant: 18),
        ])

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        widthConstraint = widthAnchor.constraint(equalToConstant: 96)
        NSLayoutConstraint.activate([
            widthConstraint,
            heightAnchor.constraint(equalToConstant: 40),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(durationSec: Int, isOutgoing: Bool, textColor: UIColor, isPlaying: Bool, uploadProgress: Int?, downloadProgress: Int?) {
        let sec = max(1, durationSec)
        if let pct = uploadProgress {
            durationLabel.text = "上传中 \(pct)%"
        } else if let pct = downloadProgress {
            durationLabel.text = "下载中 \(pct)%"
        } else {
            durationLabel.text = "\(sec)\""
        }
        durationLabel.textColor = textColor
        waveView.configure(isOutgoing: isOutgoing, color: textColor, playing: isPlaying)

        // 语音气泡宽度随 1"~60" 线性钳制映射到 [86pt, 206pt]
        let isBusy = uploadProgress != nil || downloadProgress != nil
        let targetWidth = Self.bubbleWidth(forDurationSec: sec)
        widthConstraint.constant = isBusy ? 124 : targetWidth

        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        if isOutgoing {
            // 发送方（右对齐）：[弹性空白][3"][声波]
            stack.addArrangedSubview(spacer)
            stack.addArrangedSubview(durationLabel)
            stack.addArrangedSubview(waveView)
        } else {
            // 接收方（左对齐）：[声波][3"][弹性空白]
            stack.addArrangedSubview(waveView)
            stack.addArrangedSubview(durationLabel)
            stack.addArrangedSubview(spacer)
        }
    }
}

// MARK: - 微信风格视频消息气泡（封面 + 时长 + 播放/下载/进度三态）

/// 视频消息覆盖层状态
enum VideoOverlayState {
    /// 已就绪（发送方本地已有视频，或接收方已下载完成）：显示播放按钮
    case readyToPlay
    /// 接收方尚未下载：显示下载按钮
    case needDownload
    /// 接收方正在下载（0...100）：显示环形进度条与百分比
    case downloading(Int)
}

/// 微信风格视频气泡视图：圆角封面缩略图 + 右下角格式化时长 + 中央三态浮层
@MainActor
final class EMVideoBubbleView: UIView {
    private let coverImageView = UIImageView()
    private let bottomGradient = CAGradientLayer()
    private let durationLabel = UILabel()
    private let centerCircle = UIView()
    private let centerIconView = UIImageView()
    private let progressLabel = UILabel()
    private let progressTrackLayer = CAShapeLayer()
    private let progressRingLayer = CAShapeLayer()
    private var currentKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 26 / 255.0, green: 34 / 255.0, blue: 32 / 255.0, alpha: 1)
        layer.cornerRadius = 12
        clipsToBounds = true

        coverImageView.contentMode = .scaleAspectFill
        coverImageView.clipsToBounds = true
        coverImageView.translatesAutoresizingMaskIntoConstraints = false

        bottomGradient.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.55).cgColor,
        ]
        bottomGradient.locations = [0.55, 1.0]

        durationLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        durationLabel.textColor = .white
        durationLabel.textAlignment = .right
        durationLabel.translatesAutoresizingMaskIntoConstraints = false

        centerCircle.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        centerCircle.layer.cornerRadius = 24
        centerCircle.layer.borderWidth = 1.6
        centerCircle.layer.borderColor = UIColor.white.withAlphaComponent(0.92).cgColor
        centerCircle.translatesAutoresizingMaskIntoConstraints = false

        centerIconView.tintColor = .white
        centerIconView.contentMode = .scaleAspectFit
        centerIconView.translatesAutoresizingMaskIntoConstraints = false

        progressLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        progressLabel.textColor = .white
        progressLabel.textAlignment = .center
        progressLabel.isHidden = true
        progressLabel.translatesAutoresizingMaskIntoConstraints = false

        // 环形下载进度条图层
        let ringPath = UIBezierPath(
            arcCenter: CGPoint(x: 24, y: 24),
            radius: 21,
            startAngle: -.pi / 2,
            endAngle: .pi * 1.5,
            clockwise: true
        )
        progressTrackLayer.path = ringPath.cgPath
        progressTrackLayer.fillColor = UIColor.clear.cgColor
        progressTrackLayer.strokeColor = UIColor.white.withAlphaComponent(0.28).cgColor
        progressTrackLayer.lineWidth = 2.6
        progressTrackLayer.isHidden = true

        progressRingLayer.path = ringPath.cgPath
        progressRingLayer.fillColor = UIColor.clear.cgColor
        progressRingLayer.strokeColor = UIColor.white.cgColor
        progressRingLayer.lineWidth = 2.8
        progressRingLayer.lineCap = .round
        progressRingLayer.strokeEnd = 0
        progressRingLayer.isHidden = true

        addSubview(coverImageView)
        coverImageView.layer.addSublayer(bottomGradient)
        addSubview(durationLabel)
        addSubview(centerCircle)
        centerCircle.layer.addSublayer(progressTrackLayer)
        centerCircle.layer.addSublayer(progressRingLayer)
        centerCircle.addSubview(centerIconView)
        centerCircle.addSubview(progressLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 196),
            heightAnchor.constraint(equalToConstant: 152),

            coverImageView.topAnchor.constraint(equalTo: topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: trailingAnchor),

            durationLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            durationLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            centerCircle.centerXAnchor.constraint(equalTo: centerXAnchor),
            centerCircle.centerYAnchor.constraint(equalTo: centerYAnchor),
            centerCircle.widthAnchor.constraint(equalToConstant: 48),
            centerCircle.heightAnchor.constraint(equalToConstant: 48),

            centerIconView.centerXAnchor.constraint(equalTo: centerCircle.centerXAnchor),
            centerIconView.centerYAnchor.constraint(equalTo: centerCircle.centerYAnchor),
            centerIconView.widthAnchor.constraint(equalToConstant: 20),
            centerIconView.heightAnchor.constraint(equalToConstant: 20),

            progressLabel.centerXAnchor.constraint(equalTo: centerCircle.centerXAnchor),
            progressLabel.centerYAnchor.constraint(equalTo: centerCircle.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bottomGradient.frame = coverImageView.bounds
    }

    /// 配置视频封面、格式化时长与中央三态（播放 / 下载 / 下载进度）
    func configure(attachment: Attachment, state: VideoOverlayState, cacheKey: String) {
        currentKey = cacheKey
        let sec = max(1, (attachment.durationMs ?? 1000) / 1000)
        durationLabel.text = String(format: "%d:%02d", sec / 60, sec % 60)

        switch state {
        case .readyToPlay:
            centerCircle.layer.borderWidth = 1.6
            centerIconView.isHidden = false
            centerIconView.image = UIImage(systemName: "play.fill")
            progressLabel.isHidden = true
            progressTrackLayer.isHidden = true
            progressRingLayer.isHidden = true
        case .needDownload:
            centerCircle.layer.borderWidth = 1.6
            centerIconView.isHidden = false
            centerIconView.image = UIImage(systemName: "arrow.down")
            progressLabel.isHidden = true
            progressTrackLayer.isHidden = true
            progressRingLayer.isHidden = true
        case .downloading(let pct):
            let clamped = max(0, min(100, pct))
            centerCircle.layer.borderWidth = 0
            centerIconView.isHidden = true
            progressLabel.isHidden = false
            progressLabel.text = "\(clamped)%"
            progressTrackLayer.isHidden = false
            progressRingLayer.isHidden = false
            progressRingLayer.strokeEnd = CGFloat(clamped) / 100.0
        }

        // 加载封面图：优先远端/本地 thumbnailUrl，若无则从本地视频抽帧
        coverImageView.image = nil
        let thumbUrl = attachment.thumbnailUrl
        let localVideoPath = attachment.localPath
        Task { [weak self] in
            var loaded: UIImage?
            if let thumbUrl, !thumbUrl.isEmpty {
                if thumbUrl.hasPrefix("http") {
                    loaded = await EMImageCache.shared.load(urlString: thumbUrl)
                } else {
                    loaded = await EMImageCache.shared.load(urlString: nil, localPath: thumbUrl)
                }
            }
            if loaded == nil, let localVideoPath, FileManager.default.fileExists(atPath: localVideoPath) {
                let key = "vframe:\(localVideoPath)"
                if let cached = EMImageCache.shared.image(for: key) {
                    loaded = cached
                } else {
                    let asset = AVURLAsset(url: URL(fileURLWithPath: localVideoPath))
                    let gen = AVAssetImageGenerator(asset: asset)
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: 480, height: 480)
                    if let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) {
                        let img = UIImage(cgImage: cg)
                        EMImageCache.shared.setImage(img, for: key)
                        loaded = img
                    }
                }
            }
            guard let self, self.currentKey == cacheKey else { return }
            self.coverImageView.image = loaded
        }
    }
}

// MARK: - 消息单元格（UICollectionViewCell，对齐设计稿 03 & 04 及微信居中时间分组）

/// 消息列表单元格：带居中时间分组条、左右头像、翡翠绿/白底微直角气泡、微信风视频三态卡片与长按回调
@MainActor
final class MessageCollectionViewCell: UICollectionViewCell {
    static let reuseId = "EMKit.MessageCell"

    private let timeHeaderLabel = UILabel()
    private var timeHeaderHeightConstraint: NSLayoutConstraint!
    private let selectCheckView = UIImageView()
    private var selectCheckWidthConstraint: NSLayoutConstraint!
    private let avatarView = EMAvatarView()
    private let senderLabel = UILabel()
    private let bubbleTopStack = UIStackView()
    /// 气泡外侧/左侧状态插槽容器（挂载 `SlotIds.messageBubbleLeadingStatus`，如单双勾/群已读人数圆圈）
    let leadingStatusStack = UIStackView()
    /// 消息气泡容器（internal 便于作为 Popover 浮层菜单锚点）
    let bubbleContainer = UIView()
    private let contentLabel = UILabel()
    private let thumbImageView = UIImageView()
    private let imageProgressOverlay = UILabel()
    private let videoBubbleView = EMVideoBubbleView()
    private let fileBubbleView = EMFileBubbleView()
    private let voiceBubbleView = EMVoiceBubbleView()
    private let locationBubbleView = EMLocationBubbleView()
    /// 对方语音消息未听小红点（位于气泡右侧外沿，点击播放后立即消失）
    let voiceUnreadDotView = UIView()
    /// 居中无头像系统灰条视图（`MessageType.notice` 专用）
    let noticeMessageView = EMNoticeMessageView()
    /// `SlotIds.messageItem` 整行插槽容器（宿主注册后完全接管整行渲染，无头像与气泡壳）
    let fullRowSlotContainer = UIView()
    private let bubbleBottomStack = UIStackView()
    private let statusStack = UIStackView()
    private let statusLabel = UILabel()

    private var outgoingConstraints: [NSLayoutConstraint] = []
    private var incomingConstraints: [NSLayoutConstraint] = []
    private var imageHeightConstraint: NSLayoutConstraint!
    private var imageWidthConstraint: NSLayoutConstraint!
    private var videoConstraints: [NSLayoutConstraint] = []
    private var fileConstraints: [NSLayoutConstraint] = []
    private var voiceConstraints: [NSLayoutConstraint] = []
    private var locationConstraints: [NSLayoutConstraint] = []
    /// 标准气泡行底部与关键垂直约束（在整行插槽或灰条模式下停用，避免 AutoLayout 冲突）
    private var standardModeConstraints: [NSLayoutConstraint] = []
    /// 居中系统灰条模式约束
    private var noticeModeConstraints: [NSLayoutConstraint] = []
    /// `SlotIds.messageItem` 整行插槽模式约束
    private var fullRowSlotModeConstraints: [NSLayoutConstraint] = []
    /// 空插槽高度归零约束：避免无子视图的 UIStackView 被 AutoLayout 拉伸导致气泡错位
    private var bubbleTopZeroHeightConstraint: NSLayoutConstraint!
    private var bubbleBottomZeroHeightConstraint: NSLayoutConstraint!
    private var statusZeroHeightConstraint: NSLayoutConstraint!
    private var customBubbleView: UIView?
    private var currentMsgId: String?

    var onLongPressBubble: (() -> Void)?
    var onTapBubble: (() -> Void)?
    /// 长按发送者头像回调（用于发出 `Intents.messageAvatarLongPress` 意图）
    var onLongPressAvatar: (() -> Void)?
    /// 点击系统灰条内高亮实体回调（用于发出 `Intents.messageNoticeEntityTap` 意图）
    var onTapNoticeSegment: ((NoticeSegment) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupViews() {
        timeHeaderLabel.font = .systemFont(ofSize: 11.5)
        timeHeaderLabel.textAlignment = .center
        timeHeaderLabel.setContentHuggingPriority(.required, for: .vertical)
        timeHeaderLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        timeHeaderLabel.translatesAutoresizingMaskIntoConstraints = false

        selectCheckView.contentMode = .scaleAspectFit
        selectCheckView.isHidden = true
        selectCheckView.translatesAutoresizingMaskIntoConstraints = false

        avatarView.isUserInteractionEnabled = true
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        let avatarLongPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPressAvatar(_:)))
        avatarLongPress.minimumPressDuration = 0.45
        avatarView.addGestureRecognizer(avatarLongPress)

        senderLabel.font = .systemFont(ofSize: 11)
        senderLabel.setContentHuggingPriority(.required, for: .vertical)
        senderLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        senderLabel.translatesAutoresizingMaskIntoConstraints = false

        bubbleTopStack.axis = .vertical
        bubbleTopStack.spacing = 4
        bubbleTopStack.translatesAutoresizingMaskIntoConstraints = false

        leadingStatusStack.axis = .horizontal
        leadingStatusStack.spacing = 4
        leadingStatusStack.alignment = .center
        leadingStatusStack.isHidden = true
        leadingStatusStack.translatesAutoresizingMaskIntoConstraints = false

        bubbleContainer.layer.masksToBounds = true
        bubbleContainer.translatesAutoresizingMaskIntoConstraints = false

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        bubbleContainer.addGestureRecognizer(longPress)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapBubble))
        bubbleContainer.addGestureRecognizer(tap)

        contentLabel.font = .systemFont(ofSize: 15)
        contentLabel.numberOfLines = 0
        contentLabel.translatesAutoresizingMaskIntoConstraints = false

        thumbImageView.contentMode = .scaleAspectFill
        thumbImageView.clipsToBounds = true
        thumbImageView.layer.cornerRadius = 10
        thumbImageView.isHidden = true
        thumbImageView.translatesAutoresizingMaskIntoConstraints = false

        imageProgressOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        imageProgressOverlay.textColor = .white
        imageProgressOverlay.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        imageProgressOverlay.textAlignment = .center
        imageProgressOverlay.isHidden = true
        imageProgressOverlay.translatesAutoresizingMaskIntoConstraints = false
        thumbImageView.addSubview(imageProgressOverlay)
        NSLayoutConstraint.activate([
            imageProgressOverlay.topAnchor.constraint(equalTo: thumbImageView.topAnchor),
            imageProgressOverlay.bottomAnchor.constraint(equalTo: thumbImageView.bottomAnchor),
            imageProgressOverlay.leadingAnchor.constraint(equalTo: thumbImageView.leadingAnchor),
            imageProgressOverlay.trailingAnchor.constraint(equalTo: thumbImageView.trailingAnchor),
        ])

        videoBubbleView.isHidden = true
        videoBubbleView.translatesAutoresizingMaskIntoConstraints = false

        fileBubbleView.isHidden = true
        fileBubbleView.translatesAutoresizingMaskIntoConstraints = false

        voiceBubbleView.isHidden = true
        voiceBubbleView.translatesAutoresizingMaskIntoConstraints = false

        locationBubbleView.isHidden = true
        locationBubbleView.translatesAutoresizingMaskIntoConstraints = false

        // 对方语音未听小红点（8 × 8pt 圆形红点）
        voiceUnreadDotView.layer.cornerRadius = 4
        voiceUnreadDotView.clipsToBounds = true
        voiceUnreadDotView.isHidden = true
        voiceUnreadDotView.accessibilityIdentifier = "emkit_voice_unread_dot"
        voiceUnreadDotView.translatesAutoresizingMaskIntoConstraints = false

        // 居中系统灰条视图
        noticeMessageView.isHidden = true
        noticeMessageView.translatesAutoresizingMaskIntoConstraints = false
        noticeMessageView.onTapSegment = { [weak self] seg in
            self?.onTapNoticeSegment?(seg)
        }

        // `SlotIds.messageItem` 整行插槽容器
        fullRowSlotContainer.isHidden = true
        fullRowSlotContainer.translatesAutoresizingMaskIntoConstraints = false

        bubbleBottomStack.axis = .vertical
        bubbleBottomStack.spacing = 4
        bubbleBottomStack.translatesAutoresizingMaskIntoConstraints = false

        statusStack.axis = .horizontal
        statusStack.spacing = 6
        statusStack.alignment = .center
        statusStack.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 10.5)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(timeHeaderLabel)
        contentView.addSubview(selectCheckView)
        contentView.addSubview(avatarView)
        contentView.addSubview(senderLabel)
        contentView.addSubview(bubbleTopStack)
        contentView.addSubview(leadingStatusStack)
        contentView.addSubview(bubbleContainer)
        contentView.addSubview(voiceUnreadDotView)
        contentView.addSubview(bubbleBottomStack)
        contentView.addSubview(statusStack)
        contentView.addSubview(noticeMessageView)
        contentView.addSubview(fullRowSlotContainer)
        bubbleContainer.addSubview(contentLabel)
        bubbleContainer.addSubview(thumbImageView)
        bubbleContainer.addSubview(videoBubbleView)
        bubbleContainer.addSubview(fileBubbleView)
        bubbleContainer.addSubview(voiceBubbleView)
        bubbleContainer.addSubview(locationBubbleView)

        timeHeaderHeightConstraint = timeHeaderLabel.heightAnchor.constraint(equalToConstant: 0)
        selectCheckWidthConstraint = selectCheckView.widthAnchor.constraint(equalToConstant: 0)
        imageWidthConstraint = thumbImageView.widthAnchor.constraint(equalToConstant: 186)
        imageHeightConstraint = thumbImageView.heightAnchor.constraint(equalToConstant: 146)
        bubbleTopZeroHeightConstraint = bubbleTopStack.heightAnchor.constraint(equalToConstant: 0)
        bubbleBottomZeroHeightConstraint = bubbleBottomStack.heightAnchor.constraint(equalToConstant: 0)
        statusZeroHeightConstraint = statusStack.heightAnchor.constraint(equalToConstant: 0)
        videoConstraints = [
            videoBubbleView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
            videoBubbleView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
            videoBubbleView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
            videoBubbleView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
        ]
        fileConstraints = [
            fileBubbleView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
            fileBubbleView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
            fileBubbleView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
            fileBubbleView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
        ]
        voiceConstraints = [
            voiceBubbleView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
            voiceBubbleView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
            voiceBubbleView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
            voiceBubbleView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
        ]
        locationConstraints = [
            locationBubbleView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
            locationBubbleView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
            locationBubbleView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
            locationBubbleView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
        ]

        // 通用约束（所有模式共享时间头与单元格宽度）
        NSLayoutConstraint.activate([
            contentView.widthAnchor.constraint(equalToConstant: UIScreen.main.bounds.width),

            timeHeaderLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            timeHeaderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            timeHeaderLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            timeHeaderHeightConstraint,

            selectCheckView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            selectCheckView.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),
            selectCheckWidthConstraint,
            selectCheckView.heightAnchor.constraint(equalToConstant: 22),

            avatarView.topAnchor.constraint(equalTo: timeHeaderLabel.bottomAnchor, constant: 6),
            avatarView.widthAnchor.constraint(equalToConstant: 36),
            avatarView.heightAnchor.constraint(equalToConstant: 36),

            senderLabel.topAnchor.constraint(equalTo: timeHeaderLabel.bottomAnchor, constant: 4),

            bubbleTopStack.topAnchor.constraint(equalTo: senderLabel.bottomAnchor, constant: 3),
            bubbleTopStack.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.68),

            bubbleContainer.topAnchor.constraint(equalTo: bubbleTopStack.bottomAnchor, constant: 2),
            bubbleContainer.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.68),

            voiceUnreadDotView.leadingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor, constant: 8),
            voiceUnreadDotView.centerYAnchor.constraint(equalTo: bubbleContainer.centerYAnchor),
            voiceUnreadDotView.widthAnchor.constraint(equalToConstant: 8),
            voiceUnreadDotView.heightAnchor.constraint(equalToConstant: 8),

            contentLabel.topAnchor.constraint(equalTo: bubbleContainer.topAnchor, constant: 9),
            contentLabel.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: -9),
            contentLabel.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor, constant: 12),
            contentLabel.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor, constant: -12),

            thumbImageView.topAnchor.constraint(equalTo: bubbleContainer.topAnchor),
            thumbImageView.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor),
            thumbImageView.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
            thumbImageView.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),

            bubbleBottomStack.topAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: 4),
            bubbleBottomStack.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.68),

            statusStack.topAnchor.constraint(equalTo: bubbleBottomStack.bottomAnchor, constant: 2),
        ])

        // 标准气泡行底部闭合约束
        standardModeConstraints = [
            statusStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
        ]

        // 居中无头像灰条模式约束
        noticeModeConstraints = [
            noticeMessageView.topAnchor.constraint(equalTo: timeHeaderLabel.bottomAnchor, constant: 6),
            noticeMessageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            noticeMessageView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            noticeMessageView.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 24),
            noticeMessageView.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -24),
        ]

        // `SlotIds.messageItem` 整行插槽模式约束
        fullRowSlotModeConstraints = [
            fullRowSlotContainer.topAnchor.constraint(equalTo: timeHeaderLabel.bottomAnchor, constant: 4),
            fullRowSlotContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            fullRowSlotContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            fullRowSlotContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ]

        NSLayoutConstraint.activate(standardModeConstraints)

        // 己方消息约束（右对齐，leadingStatusStack 位于气泡外侧即左侧）
        outgoingConstraints = [
            avatarView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            senderLabel.trailingAnchor.constraint(equalTo: avatarView.leadingAnchor, constant: -10),
            bubbleTopStack.trailingAnchor.constraint(equalTo: avatarView.leadingAnchor, constant: -10),
            bubbleContainer.trailingAnchor.constraint(equalTo: avatarView.leadingAnchor, constant: -10),
            leadingStatusStack.trailingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor, constant: -6),
            leadingStatusStack.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: -2),
            bubbleBottomStack.trailingAnchor.constraint(equalTo: avatarView.leadingAnchor, constant: -10),
            statusStack.trailingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor),
        ]

        // 对方消息约束（左对齐，多选模式时自动跟随 selectCheckView 右移，leadingStatusStack 位于气泡外侧即右侧）
        incomingConstraints = [
            avatarView.leadingAnchor.constraint(equalTo: selectCheckView.trailingAnchor, constant: 4),
            senderLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            bubbleTopStack.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            bubbleContainer.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            leadingStatusStack.leadingAnchor.constraint(equalTo: bubbleContainer.trailingAnchor, constant: 6),
            leadingStatusStack.bottomAnchor.constraint(equalTo: bubbleContainer.bottomAnchor, constant: -2),
            bubbleBottomStack.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            statusStack.leadingAnchor.constraint(equalTo: bubbleContainer.leadingAnchor),
        ]
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            onLongPressBubble?()
        }
    }

    @objc private func handleTapBubble() {
        onTapBubble?()
    }

    @objc private func handleLongPressAvatar(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            onLongPressAvatar?()
        }
    }

    func configure(
        with message: Message,
        isGroup: Bool,
        showTimeHeader: Bool,
        uploadProgress: Int?,
        downloadProgress: Int?,
        isPlayingVoice: Bool,
        isMultiSelecting: Bool,
        isSelectedForMulti: Bool,
        isHighlighted: Bool,
        hostViewController: UIViewController?,
        kit: Kit
    ) {
        currentMsgId = message.messageId
        let isOutgoing = message.direction == .send
        let theme = kit.theme

        // 回跳定位高亮闪烁背景
        contentView.backgroundColor = isHighlighted
            ? theme.primaryColor.withAlphaComponent(0.14)
            : .clear

        // 多选模式复选框
        if isMultiSelecting {
            selectCheckView.isHidden = false
            selectCheckWidthConstraint.constant = 24
            selectCheckView.image = UIImage(systemName: isSelectedForMulti ? "checkmark.circle.fill" : "circle")
            selectCheckView.tintColor = isSelectedForMulti ? theme.primaryColor : theme.mutedColor
        } else {
            selectCheckView.isHidden = true
            selectCheckWidthConstraint.constant = 0
        }

        // 居中时间分组条（与微信一致：间隔 > 5 分钟才显示）
        if showTimeHeader && message.timestamp > 0 {
            timeHeaderLabel.text = Self.formatGroupTime(message.timestamp)
            timeHeaderLabel.textColor = theme.mutedColor
            timeHeaderLabel.isHidden = false
            timeHeaderHeightConstraint.constant = 26
        } else {
            timeHeaderLabel.text = nil
            timeHeaderLabel.isHidden = true
            timeHeaderHeightConstraint.constant = 0
        }

        // 渲染上下文（供整行插槽与气泡插槽复用）
        let slotCtx = SlotRenderContext(
            conversationId: message.conversationId,
            conversationType: message.conversationType,
            message: message,
            viewController: hostViewController,
            kit: kit
        )

        // 先停用三套模式约束，随后按当前渲染模式互斥启用
        NSLayoutConstraint.deactivate(standardModeConstraints)
        NSLayoutConstraint.deactivate(noticeModeConstraints)
        NSLayoutConstraint.deactivate(fullRowSlotModeConstraints)
        fullRowSlotContainer.subviews.forEach { $0.removeFromSuperview() }
        fullRowSlotContainer.isHidden = true
        noticeMessageView.isHidden = true
        voiceUnreadDotView.isHidden = true

        // 1) 优先检查 `SlotIds.messageItem` 整行插槽：若命中则完全接管整行（无头像与气泡壳）
        let fullRowViews = kit.renderSlotViews(for: SlotIds.messageItem, context: slotCtx)
        if let firstRowView = fullRowViews.first {
            setStandardBubbleElementsHidden(true)
            fullRowSlotContainer.isHidden = false
            firstRowView.translatesAutoresizingMaskIntoConstraints = false
            fullRowSlotContainer.addSubview(firstRowView)
            NSLayoutConstraint.activate([
                firstRowView.topAnchor.constraint(equalTo: fullRowSlotContainer.topAnchor),
                firstRowView.bottomAnchor.constraint(equalTo: fullRowSlotContainer.bottomAnchor),
                firstRowView.leadingAnchor.constraint(equalTo: fullRowSlotContainer.leadingAnchor),
                firstRowView.trailingAnchor.constraint(equalTo: fullRowSlotContainer.trailingAnchor),
            ])
            NSLayoutConstraint.activate(fullRowSlotModeConstraints)
            return
        }

        // 2) 若为系统灰条消息（MessageType.notice）：渲染居中无头像灰底圆角胶囊
        if message.type == .notice {
            setStandardBubbleElementsHidden(true)
            noticeMessageView.isHidden = false
            let body = message.notice ?? NoticeBody(
                segments: [NoticeSegment(kind: .text, text: message.text ?? "")],
                fallbackText: message.text
            )
            noticeMessageView.configure(notice: body, theme: theme)
            NSLayoutConstraint.activate(noticeModeConstraints)
            return
        }

        // 3) 标准消息气泡行模式
        setStandardBubbleElementsHidden(false)
        NSLayoutConstraint.activate(standardModeConstraints)

        NSLayoutConstraint.deactivate(outgoingConstraints)
        NSLayoutConstraint.deactivate(incomingConstraints)
        NSLayoutConstraint.activate(isOutgoing ? outgoingConstraints : incomingConstraints)

        // 渲染气泡上方插槽（SlotIds.messageBubbleTop，如引用块，多渲染器有序叠加）
        bubbleTopStack.arrangedSubviews.forEach { bubbleTopStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let topSlotViews = kit.renderSlotViews(for: SlotIds.messageBubbleTop, context: slotCtx)
        bubbleTopStack.alignment = isOutgoing ? .trailing : .leading
        for v in topSlotViews {
            bubbleTopStack.addArrangedSubview(v)
        }
        bubbleTopStack.isHidden = topSlotViews.isEmpty
        bubbleTopZeroHeightConstraint.isActive = topSlotViews.isEmpty

        // 从数据层按发送者 ID 查询真实昵称与头像（含当前登录用户自己）；无昵称回退 userId，头像加载失败自动回退首字
        let senderId = isOutgoing ? (SdkBridge.shared.currentUserId ?? message.from) : message.from
        let senderUser = SdkBridge.shared.user(for: senderId)
        let resolvedNickname = senderUser?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displaySender: String
        if let resolvedNickname, !resolvedNickname.isEmpty {
            displaySender = resolvedNickname
        } else if !senderId.isEmpty {
            displaySender = senderId
        } else {
            displaySender = isOutgoing ? "我" : message.from
        }
        avatarView.configure(
            name: displaySender,
            seed: senderId.isEmpty ? displaySender : senderId,
            avatarUrl: senderUser?.avatarUrl,
            cornerRadius: theme.avatarCornerRadius,
            fontSize: 14
        )

        // 按主题控制发送者昵称展示（群聊接收方默认展示；单聊接收方与己方由主题开关控制）
        senderLabel.textColor = theme.mutedColor
        let shouldShowSender: Bool
        if isOutgoing {
            shouldShowSender = theme.showOutgoingSenderName
        } else {
            shouldShowSender = isGroup || theme.showSingleChatSenderName
        }
        if shouldShowSender {
            senderLabel.text = displaySender
            senderLabel.isHidden = false
        } else {
            senderLabel.text = ""
            senderLabel.isHidden = true
        }

        // 渲染气泡外侧状态插槽（SlotIds.messageBubbleLeadingStatus，如单双勾/群已读人数圆圈）
        leadingStatusStack.arrangedSubviews.forEach { leadingStatusStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let leadingViews = kit.renderSlotViews(for: SlotIds.messageBubbleLeadingStatus, context: slotCtx)
        for v in leadingViews {
            leadingStatusStack.addArrangedSubview(v)
        }
        leadingStatusStack.isHidden = leadingViews.isEmpty

        // 设计稿气泡圆角与边框：支持 bubbleUniformCorners 切换四角均匀圆角或微直角
        bubbleContainer.layer.cornerRadius = theme.bubbleCornerRadius
        if theme.bubbleUniformCorners {
            bubbleContainer.layer.maskedCorners = [
                .layerMinXMinYCorner, .layerMaxXMinYCorner,
                .layerMinXMaxYCorner, .layerMaxXMaxYCorner,
            ]
        } else {
            bubbleContainer.layer.maskedCorners = isOutgoing
                ? [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                : [.layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        }
        bubbleContainer.backgroundColor = isOutgoing ? theme.outgoingBubbleColor : theme.incomingBubbleColor
        bubbleContainer.layer.borderWidth = isOutgoing ? 0 : 0.8
        bubbleContainer.layer.borderColor = theme.lineColor.cgColor

        // 清理旧自定义气泡与富媒体视图
        customBubbleView?.removeFromSuperview()
        customBubbleView = nil
        thumbImageView.isHidden = true
        thumbImageView.image = nil
        imageWidthConstraint.isActive = false
        imageHeightConstraint.isActive = false
        videoBubbleView.isHidden = true
        NSLayoutConstraint.deactivate(videoConstraints)
        fileBubbleView.isHidden = true
        NSLayoutConstraint.deactivate(fileConstraints)
        voiceBubbleView.isHidden = true
        NSLayoutConstraint.deactivate(voiceConstraints)
        locationBubbleView.isHidden = true
        NSLayoutConstraint.deactivate(locationConstraints)

        // 构造上下文感知消息渲染上下文（若已注册上下文渲染器，提供默认文本视图供二次包装）
        var defaultContentView: UIView?
        if kit.hasContextMessageRenderer(for: message) && message.type == .text {
            let lbl = UILabel()
            lbl.font = .systemFont(ofSize: 15)
            lbl.numberOfLines = 0
            lbl.textColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
            lbl.text = renderText(for: message)
            defaultContentView = lbl
        }
        let renderCtx = EMMessageRenderContext(
            message: message,
            isOutgoing: isOutgoing,
            uploadProgress: uploadProgress,
            downloadProgress: downloadProgress,
            isPlayingVoice: isPlayingVoice,
            readAckCount: 0,
            defaultView: defaultContentView,
            kit: kit
        )

        if let customView = kit.renderCustomMessageBubble(with: renderCtx) {
            bubbleContainer.backgroundColor = .clear
            bubbleContainer.layer.borderWidth = 0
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
        } else if message.type == .video, let att = message.attachment {
            // 微信风格视频气泡：圆角封面 + 时长 + 发送方上传进度/播放 / 接收方下载与实时进度
            bubbleContainer.backgroundColor = .clear
            bubbleContainer.layer.borderWidth = 0
            contentLabel.isHidden = true
            videoBubbleView.isHidden = false
            NSLayoutConstraint.activate(videoConstraints)

            let hasLocalFile = Self.hasValidLocalFile(att.localPath)
            let state: VideoOverlayState
            if let pct = uploadProgress ?? downloadProgress {
                state = .downloading(pct)
            } else if isOutgoing || hasLocalFile {
                state = .readyToPlay
            } else {
                state = .needDownload
            }
            videoBubbleView.configure(attachment: att, state: state, cacheKey: message.messageId)
        } else if message.type == .file, let att = message.attachment {
            // 文件卡片：按收发方向读取主题气泡底色与文字色 + 文件名/大小/上传或下载进度 + 右侧文档图标
            bubbleContainer.backgroundColor = .clear
            bubbleContainer.layer.borderWidth = 0
            contentLabel.isHidden = true
            fileBubbleView.isHidden = false
            NSLayoutConstraint.activate(fileConstraints)
            fileBubbleView.configure(
                attachment: att,
                isOutgoing: isOutgoing,
                theme: theme,
                uploadProgress: uploadProgress,
                downloadProgress: downloadProgress
            )
        } else if message.type == .voice, let att = message.attachment {
            // 微信风格语音条：宽度随 1"~60" 线性钳制 + 播放时三道声波逐级律动动画 + 对方未听小红点
            contentLabel.isHidden = true
            voiceBubbleView.isHidden = false
            NSLayoutConstraint.activate(voiceConstraints)
            let sec = max(1, (att.durationMs ?? 1000) / 1000)
            let txtColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
            voiceBubbleView.configure(
                durationSec: sec,
                isOutgoing: isOutgoing,
                textColor: txtColor,
                isPlaying: isPlayingVoice,
                uploadProgress: uploadProgress,
                downloadProgress: downloadProgress
            )
            // 对方语音消息未听时显示红点，播放后置 isListened = true 立即隐藏
            let showUnreadDot = (!isOutgoing) && (message.isListened != true)
            voiceUnreadDotView.backgroundColor = theme.badgeColor
            voiceUnreadDotView.isHidden = !showUnreadDot
        } else if message.type == .location, let loc = message.location {
            // 默认位置卡片：强制固定 232 × 68pt，单行尾部省略
            bubbleContainer.backgroundColor = .clear
            bubbleContainer.layer.borderWidth = 0
            contentLabel.isHidden = true
            locationBubbleView.isHidden = false
            NSLayoutConstraint.activate(locationConstraints)
            locationBubbleView.configure(location: loc, isOutgoing: isOutgoing, theme: theme)
        } else if message.type == .image, let att = message.attachment {
            // 微信风格纯净圆角图片气泡（无外层绿框/白框，带上传/下载进度蒙层）
            bubbleContainer.backgroundColor = .clear
            bubbleContainer.layer.borderWidth = 0
            thumbImageView.layer.cornerRadius = 12
            contentLabel.isHidden = true
            thumbImageView.isHidden = false
            imageWidthConstraint.isActive = true
            imageHeightConstraint.isActive = true
            thumbImageView.backgroundColor = theme.softColor
            if let pct = uploadProgress {
                imageProgressOverlay.isHidden = false
                imageProgressOverlay.text = "上传 \(pct)%"
            } else if let pct = downloadProgress {
                imageProgressOverlay.isHidden = false
                imageProgressOverlay.text = "下载 \(pct)%"
            } else {
                imageProgressOverlay.isHidden = true
            }
            let msgId = message.messageId
            Task { [weak self] in
                let img = await EMImageCache.shared.load(urlString: att.thumbnailUrl ?? att.remoteUrl, localPath: att.localPath)
                guard let self, self.currentMsgId == msgId else { return }
                if let img {
                    self.thumbImageView.image = img
                } else {
                    self.thumbImageView.isHidden = true
                    self.imageWidthConstraint.isActive = false
                    self.imageHeightConstraint.isActive = false
                    self.contentLabel.isHidden = false
                    self.contentLabel.textColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
                    self.contentLabel.text = "🖼️ 图片：\(att.fileName ?? "image")"
                }
            }
        } else {
            contentLabel.isHidden = false
            contentLabel.textColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
            contentLabel.text = renderText(for: message)
        }

        // 渲染气泡下方插槽（SlotIds.messageBubbleBottom，如 Reaction 胶囊、Thread 话题条、译文卡片，多渲染器有序叠加）
        bubbleBottomStack.arrangedSubviews.forEach { bubbleBottomStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let bottomSlotViews = kit.renderSlotViews(for: SlotIds.messageBubbleBottom, context: slotCtx)
        bubbleBottomStack.alignment = isOutgoing ? .trailing : .leading
        for v in bottomSlotViews {
            bubbleBottomStack.addArrangedSubview(v)
        }
        bubbleBottomStack.isHidden = bottomSlotViews.isEmpty
        bubbleBottomZeroHeightConstraint.isActive = bottomSlotViews.isEmpty

        // 渲染状态区（发送状态 + SlotIds.messageStatus 多渲染器叠加，如「已编辑」角标）
        statusStack.arrangedSubviews.forEach { statusStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        statusLabel.textColor = theme.mutedColor
        if isOutgoing {
            switch message.status {
            case .sending: statusLabel.text = "发送中..."
            case .failed:
                statusLabel.text = "发送失败"
                statusLabel.textColor = theme.badgeColor
            case .sent, .received:
                statusLabel.text = nil
            }
        } else {
            statusLabel.text = nil
        }
        if let txt = statusLabel.text, !txt.isEmpty {
            statusStack.addArrangedSubview(statusLabel)
        }
        for v in kit.renderSlotViews(for: SlotIds.messageStatus, context: slotCtx) {
            statusStack.addArrangedSubview(v)
        }
        statusStack.isHidden = statusStack.arrangedSubviews.isEmpty
        statusZeroHeightConstraint.isActive = statusStack.arrangedSubviews.isEmpty
    }

    static func hasValidLocalFile(_ path: String?) -> Bool {
        guard let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return false }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        return size > 0
    }

    private func renderText(for message: Message) -> String {
        switch message.type {
        case .text:
            return message.text ?? ""
        case .image:
            return "🖼️ 图片：\(message.attachment?.fileName ?? "image")"
        case .voice:
            let sec = max(1, (message.attachment?.durationMs ?? 1000) / 1000)
            return "🎙️ 语音  \(sec)″"
        case .video:
            return "🎬 视频：\(message.attachment?.fileName ?? "video.mp4")"
        case .file:
            let name = message.attachment?.fileName ?? "未知文件"
            let sizeKB = max(1, (message.attachment?.sizeBytes ?? 1024) / 1024)
            return "📄 文件：\(name)\n大小：\(sizeKB) KB"
        case .location:
            let title = message.location?.name ?? "位置"
            let addr = message.location?.address ?? ""
            return "📍 \(title)\(addr.isEmpty ? "" : "\n\(addr)")"
        case .userCard:
            let name = message.card?.nickname ?? message.card?.userId ?? ""
            return "🪪 个人名片\n\(name)"
        case .combine:
            let title = message.combine?.title ?? "聊天记录"
            let summary = message.combine?.summary ?? ""
            return "📋 \(title)\(summary.isEmpty ? "" : "\n\(summary)")"
        case .notice:
            return message.notice?.plainText ?? message.text ?? ""
        }
    }

    /// 统一切换标准消息气泡行元素的显隐（用于整行插槽与居中系统灰条模式）
    private func setStandardBubbleElementsHidden(_ hidden: Bool) {
        avatarView.isHidden = hidden
        senderLabel.isHidden = hidden
        bubbleTopStack.isHidden = hidden
        leadingStatusStack.isHidden = hidden
        bubbleContainer.isHidden = hidden
        bubbleBottomStack.isHidden = hidden
        statusStack.isHidden = hidden
        if hidden {
            selectCheckView.isHidden = true
            voiceUnreadDotView.isHidden = true
        }
    }

    private static func formatGroupTime(_ ms: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if cal.isDateInToday(date) {
            f.dateFormat = "HH:mm"
        } else if cal.isDateInYesterday(date) {
            f.dateFormat = "'昨天' HH:mm"
        } else if let days = cal.dateComponents([.day], from: date, to: Date()).day, days < 7 {
            f.dateFormat = "EEEE HH:mm"
        } else {
            f.dateFormat = "M月d日 HH:mm"
        }
        return f.string(from: date)
    }
}

// MARK: - 基于 UICollectionView 的聊天页

/// 一期聊天页（对应 PageIds.chat），支持完整键盘跟随、长按消息菜单、语音录制与真实相册/视频/文件选择发送
@MainActor
public final class ChatViewController: UIViewController {

    public let conversationId: String
    public let conversationType: ConversationType
    private let displayName: String?
    private let kit: Kit

    private var messages: [Message] = []
    /// 正在上传中的附件进度（localId -> 0...100）
    private var attachmentUploadProgress: [String: Int] = [:]
    /// 正在下载中的附件进度（视频/文件/语音/图片，messageId -> 0...100）
    private var attachmentDownloadProgress: [String: Int] = [:]
    /// 当前正在播放的语音消息 ID（用于驱动三道声波律动动画）
    private var playingVoiceMessageId: String?
    /// 是否处于多选模式
    private var isMultiSelecting = false
    /// 多选模式下已选中的消息 ID 集合
    private var selectedMessageIds: Set<String> = []
    /// 当前临时高亮定位的消息 ID（用于引用/置顶回跳动画）
    private var highlightedMessageId: String?
    /// 聊天页底层背景容器（挂载 `SlotIds.chatBackground`，不拦截触摸事件）
    private let chatBackgroundContainer = UIView()
    /// 聊天页顶部横幅插槽容器（SlotIds.chatBanner，支持多渲染器有序叠加）
    private let chatBannerStack = UIStackView()
    /// 输入栏上方插槽容器（SlotIds.composerTop，如引用预览条）
    private let composerTopStack = UIStackView()
    /// 空插槽高度归零约束：避免无子视图的 UIStackView 挤占 collectionView 高度导致空白
    private var chatBannerZeroHeightConstraint: NSLayoutConstraint!
    private var composerTopZeroHeightConstraint: NSLayoutConstraint!
    /// 多选模式底部操作栏（逐条转发 / 合并转发 / 批量删除）
    private let multiSelectBar = UIView()
    private let multiForwardBtn = UIButton(type: .system)
    private let multiCombineBtn = UIButton(type: .system)
    private let multiDeleteBtn = UIButton(type: .system)
    private var savedRightBarButtonItem: UIBarButtonItem?
    /// 用户资料变更订阅令牌（用于在资料回填或修改后实时刷新头像与昵称）
    private var userListenerToken: UUID?
    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 4
        layout.estimatedItemSize = CGSize(width: UIScreen.main.bounds.width, height: 68)
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = kit.theme.backgroundColor
        cv.alwaysBounceVertical = true
        cv.keyboardDismissMode = .interactive
        cv.contentInset = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        cv.register(MessageCollectionViewCell.self, forCellWithReuseIdentifier: MessageCollectionViewCell.reuseId)
        cv.dataSource = self
        cv.delegate = self
        cv.translatesAutoresizingMaskIntoConstraints = false
        return cv
    }()

    private let inputBar = UIView()
    /// 供内置 `@` 提及浮层锚定在输入栏正上方的顶部锚点
    var composerAnchorTop: NSLayoutYAxisAnchor { inputBar.topAnchor }
    private let voiceToggleBtn = UIButton(type: .system)
    private let inputTextView = UITextView()
    private let placeholderLabel = UILabel()
    private var inputTextHeightConstraint: NSLayoutConstraint!
    private let holdToTalkBtn = UIButton(type: .system)
    private let emojiBtn = UIButton(type: .system)
    private let plusButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .system)
    private let plusGridView = ComposerPlusGridView()
    private let emojiPanelView = ComposerEmojiPanelView()
    private let voiceRecordingHUD = EMVoiceRecordingHUD()

    private var plusGridHeightConstraint: NSLayoutConstraint!
    private var bottomAnchorConstraint: NSLayoutConstraint!
    private var isPlusPanelVisible = false
    private var isEmojiPanelVisible = false
    private var isVoiceMode = false
    private var currentKeyboardHeight: CGFloat = 0
    /// 当前已弹出的 Popover 浮层菜单弱引用（用于在列表滚动时立即平滑关闭）
    weak var activePopoverMenu: EMMessagePopoverMenuView?

    private var audioRecorder: AVAudioRecorder?
    private var audioPlayer: AVAudioPlayer?
    private var recordingStartTime: Date?
    private var recordingURL: URL?
    private var recordingTimer: Timer?
    private var isCancellingRecording = false

    public init(
        conversationId: String,
        conversationType: ConversationType,
        displayName: String? = nil,
        kit: Kit = .shared
    ) {
        self.conversationId = conversationId
        self.conversationType = conversationType
        self.displayName = displayName
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = displayName ?? conversationId
        self.hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        configureNavigationHeaderActions()

        setupLayout()
        configurePlusGrid()
        registerKeyboardObservers()
        registerChatSlotObservers()
        refreshSlotBars()

        // 点击消息区空白处收起键盘和加号面板
        let bgTap = UITapGestureRecognizer(target: self, action: #selector(dismissInput))
        bgTap.cancelsTouchesInView = false
        collectionView.addGestureRecognizer(bgTap)

        // 订阅消息窗口与全附件上传进度
        SdkBridge.shared.subscribeMessages(conversationId: conversationId) { [weak self] list in
            guard let self else { return }
            self.messages = list
            self.ensureProfilesForCurrentChat()
            self.refreshSlotBars()
            self.collectionView.reloadData()
            self.scrollToBottom(animated: false)
        }
        SdkBridge.shared.subscribeUploadProgress { [weak self] progressMap in
            guard let self else { return }
            self.attachmentUploadProgress = progressMap
            self.collectionView.reloadData()
        }
        // 订阅用户资料缓存变更：个人资料修改或异步回填完成时立即刷新标题栏与气泡头像/昵称
        userListenerToken = SdkBridge.shared.subscribeUsers { [weak self] users in
            guard let self else { return }
            if self.conversationType == .single,
               let peerNick = users[self.conversationId]?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines),
               !peerNick.isEmpty {
                self.title = peerNick
            }
            self.collectionView.reloadData()
        }
        // 进入聊天页立即补齐当前用户与单聊对端资料
        ensureProfilesForCurrentChat()

        // 加载历史消息、拉取置顶消息并标记已读
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            _ = try? await self.kit.run(
                Ops.messageLoadHistory,
                MessageLoadHistoryInput(conversationId: self.conversationId, type: self.conversationType, limit: 20),
                ctx: ctx
            )
            _ = try? await self.kit.run(
                Ops.messageLoadPinned,
                MessageLoadPinnedInput(conversationId: self.conversationId, type: self.conversationType),
                ctx: ctx
            )
            try? await self.kit.run(
                Ops.conversationMarkRead,
                ConversationMarkReadInput(conversationId: self.conversationId, type: self.conversationType),
                ctx: ctx
            )
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 首次视图布局完成后刷新一次估算布局并定位到底部，避免 viewDidLoad 时 bounds 为 0 导致滚动偏移
        if !messages.isEmpty {
            collectionView.collectionViewLayout.invalidateLayout()
            collectionView.reloadData()
            collectionView.layoutIfNeeded()
            scrollToBottom(animated: false)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        let convId = conversationId
        let token = userListenerToken
        Task { @MainActor in
            SdkBridge.shared.removeMessageWindowListeners(conversationId: convId)
            if let token {
                SdkBridge.shared.removeUserListener(token)
            }
        }
    }

    /// 收集当前会话缺失资料的 userId（含当前登录用户、单聊对端与全部消息发送者）并批量拉取回填
    private func ensureProfilesForCurrentChat() {
        var ids: [String] = []
        if let me = SdkBridge.shared.currentUserId, !me.isEmpty {
            ids.append(me)
        }
        if conversationType == .single {
            ids.append(conversationId)
        }
        for msg in messages where !msg.from.isEmpty {
            ids.append(msg.from)
        }
        SdkBridge.shared.ensureUserProfiles(for: ids)
    }

    /// 配置导航栏右侧按钮（接入 `ActionListIds.chatHeaderActions` 扩展点，未定制时保持默认详情入口）
    private func configureNavigationHeaderActions() {
        let defaultDetail: KitAction
        if conversationType == .group {
            defaultDetail = KitAction(id: "chatHeader.detail", label: "群详情", icon: "ellipsis") { [weak self] in
                self?.didTapGroupDetail()
            }
        } else {
            defaultDetail = KitAction(id: "chatHeader.detail", label: "资料", icon: "person.circle") { [weak self] in
                self?.didTapPeerProfile()
            }
        }
        let resolved = kit.resolveActions(for: ActionListIds.chatHeaderActions, defaults: [defaultDetail])
        if resolved.count == 1 && resolved[0].id == defaultDetail.id {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                image: UIImage(systemName: defaultDetail.icon ?? "ellipsis"),
                style: .plain,
                target: self,
                action: conversationType == .group ? #selector(didTapGroupDetail) : #selector(didTapPeerProfile)
            )
            return
        }
        // UIBarButtonItem 从右向左排列，reverse 后保证与 resolved 列表从左到右一致
        let items: [UIBarButtonItem] = resolved.reversed().map { action in
            let uiAction = UIAction(
                title: action.label,
                image: action.icon.flatMap { UIImage(systemName: $0) }
            ) { _ in
                action.perform()
            }
            let item = UIBarButtonItem(primaryAction: uiAction)
            item.accessibilityLabel = action.label
            return item
        }
        navigationItem.rightBarButtonItems = items
    }

    // MARK: - 布局

    private func setupLayout() {
        let theme = kit.theme

        inputBar.backgroundColor = theme.surfaceColor
        inputBar.translatesAutoresizingMaskIntoConstraints = false

        let topLine = UIView()
        topLine.backgroundColor = theme.lineColor
        topLine.translatesAutoresizingMaskIntoConstraints = false
        inputBar.addSubview(topLine)

        // 统一 22pt 图标尺寸，确保语音、emoji、加号三个按钮视觉完全一致
        let barIconConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)

        voiceToggleBtn.setImage(UIImage(systemName: "waveform.circle", withConfiguration: barIconConfig), for: .normal)
        voiceToggleBtn.tintColor = theme.incomingTextColor
        voiceToggleBtn.addTarget(self, action: #selector(toggleVoiceMode), for: .touchUpInside)
        voiceToggleBtn.translatesAutoresizingMaskIntoConstraints = false

        // 自动撑高多行输入框（38pt 起，最多 4 行 104pt 后内部滚动，圆角读取 theme.composerCornerRadius）
        inputTextView.font = .systemFont(ofSize: 15)
        inputTextView.textColor = theme.incomingTextColor
        inputTextView.backgroundColor = theme.backgroundColor
        inputTextView.layer.cornerRadius = theme.composerCornerRadius
        inputTextView.layer.borderWidth = 0.5
        inputTextView.layer.borderColor = theme.lineColor.cgColor
        inputTextView.textContainerInset = UIEdgeInsets(top: 9, left: 10, bottom: 9, right: 10)
        inputTextView.isScrollEnabled = false
        inputTextView.returnKeyType = .send
        inputTextView.delegate = self
        inputTextView.translatesAutoresizingMaskIntoConstraints = false
        inputTextView.accessibilityIdentifier = "chat_input_field"

        placeholderLabel.text = "发消息..."
        placeholderLabel.font = .systemFont(ofSize: 15)
        placeholderLabel.textColor = theme.mutedColor
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        inputTextView.addSubview(placeholderLabel)

        holdToTalkBtn.setTitle("按住 说话", for: .normal)
        holdToTalkBtn.setTitleColor(theme.incomingTextColor, for: .normal)
        holdToTalkBtn.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .medium)
        holdToTalkBtn.backgroundColor = theme.backgroundColor
        holdToTalkBtn.layer.cornerRadius = theme.composerCornerRadius
        holdToTalkBtn.layer.borderWidth = 0.5
        holdToTalkBtn.layer.borderColor = theme.lineColor.cgColor
        holdToTalkBtn.isHidden = true
        holdToTalkBtn.addTarget(self, action: #selector(startRecording), for: .touchDown)
        holdToTalkBtn.addTarget(self, action: #selector(handleRecordingDragExit), for: .touchDragExit)
        holdToTalkBtn.addTarget(self, action: #selector(handleRecordingDragEnter), for: .touchDragEnter)
        holdToTalkBtn.addTarget(self, action: #selector(finishRecording), for: .touchUpInside)
        holdToTalkBtn.addTarget(self, action: #selector(cancelRecording), for: [.touchUpOutside, .touchCancel])
        holdToTalkBtn.translatesAutoresizingMaskIntoConstraints = false

        emojiBtn.setImage(UIImage(systemName: "face.smiling", withConfiguration: barIconConfig), for: .normal)
        emojiBtn.tintColor = theme.incomingTextColor
        emojiBtn.addTarget(self, action: #selector(didTapEmoji), for: .touchUpInside)
        emojiBtn.translatesAutoresizingMaskIntoConstraints = false

        plusButton.setImage(UIImage(systemName: "plus.circle", withConfiguration: barIconConfig), for: .normal)
        plusButton.tintColor = theme.incomingTextColor
        plusButton.addTarget(self, action: #selector(togglePlusPanel), for: .touchUpInside)
        plusButton.translatesAutoresizingMaskIntoConstraints = false
        plusButton.accessibilityIdentifier = "chat_plus_button"

        sendButton.setTitle("发送", for: .normal)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.backgroundColor = theme.primaryColor
        sendButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        sendButton.layer.cornerRadius = 16
        sendButton.isHidden = true
        sendButton.addTarget(self, action: #selector(didTapSend), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.accessibilityIdentifier = "chat_send_button"

        plusGridView.translatesAutoresizingMaskIntoConstraints = false
        plusGridView.isHidden = true

        emojiPanelView.configure(theme: theme)
        emojiPanelView.translatesAutoresizingMaskIntoConstraints = false
        emojiPanelView.isHidden = true
        emojiPanelView.onSelectEmoji = { [weak self] emoji in
            guard let self else { return }
            self.inputTextView.text = (self.inputTextView.text ?? "") + emoji
            self.updateInputAppearance()
        }
        emojiPanelView.onTapDelete = { [weak self] in
            guard let self, let current = self.inputTextView.text, !current.isEmpty else { return }
            self.inputTextView.text = String(current.dropLast())
            self.updateInputAppearance()
        }

        voiceRecordingHUD.isHidden = true
        voiceRecordingHUD.translatesAutoresizingMaskIntoConstraints = false

        chatBannerStack.axis = .vertical
        chatBannerStack.spacing = 0
        chatBannerStack.translatesAutoresizingMaskIntoConstraints = false

        composerTopStack.axis = .vertical
        composerTopStack.spacing = 0
        composerTopStack.translatesAutoresizingMaskIntoConstraints = false

        // 多选模式底部工具栏（逐条转发 / 合并转发 / 批量删除）
        multiSelectBar.backgroundColor = theme.surfaceColor
        multiSelectBar.isHidden = true
        multiSelectBar.translatesAutoresizingMaskIntoConstraints = false
        let multiTopLine = UIView()
        multiTopLine.backgroundColor = theme.lineColor
        multiTopLine.translatesAutoresizingMaskIntoConstraints = false
        multiSelectBar.addSubview(multiTopLine)

        multiForwardBtn.setTitle("逐条转发", for: .normal)
        multiForwardBtn.setTitleColor(theme.primaryColor, for: .normal)
        multiForwardBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        multiForwardBtn.addTarget(self, action: #selector(didTapMultiForward), for: .touchUpInside)

        multiCombineBtn.setTitle("合并转发", for: .normal)
        multiCombineBtn.setTitleColor(theme.primaryColor, for: .normal)
        multiCombineBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        multiCombineBtn.addTarget(self, action: #selector(didTapMultiCombine), for: .touchUpInside)

        multiDeleteBtn.setTitle("删除", for: .normal)
        multiDeleteBtn.setTitleColor(theme.badgeColor, for: .normal)
        multiDeleteBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        multiDeleteBtn.addTarget(self, action: #selector(didTapMultiDelete), for: .touchUpInside)

        let multiStack = UIStackView(arrangedSubviews: [multiForwardBtn, multiCombineBtn, multiDeleteBtn])
        multiStack.axis = .horizontal
        multiStack.distribution = .fillEqually
        multiStack.translatesAutoresizingMaskIntoConstraints = false
        multiSelectBar.addSubview(multiStack)
        NSLayoutConstraint.activate([
            multiTopLine.topAnchor.constraint(equalTo: multiSelectBar.topAnchor),
            multiTopLine.leadingAnchor.constraint(equalTo: multiSelectBar.leadingAnchor),
            multiTopLine.trailingAnchor.constraint(equalTo: multiSelectBar.trailingAnchor),
            multiTopLine.heightAnchor.constraint(equalToConstant: 0.5),
            multiStack.topAnchor.constraint(equalTo: multiSelectBar.topAnchor),
            multiStack.bottomAnchor.constraint(equalTo: multiSelectBar.bottomAnchor),
            multiStack.leadingAnchor.constraint(equalTo: multiSelectBar.leadingAnchor),
            multiStack.trailingAnchor.constraint(equalTo: multiSelectBar.trailingAnchor),
        ])

        chatBackgroundContainer.isUserInteractionEnabled = false
        chatBackgroundContainer.backgroundColor = .clear
        chatBackgroundContainer.accessibilityIdentifier = "chat_background_slot"
        chatBackgroundContainer.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(chatBackgroundContainer)
        view.addSubview(chatBannerStack)
        view.addSubview(collectionView)
        view.addSubview(composerTopStack)
        view.addSubview(inputBar)
        view.addSubview(multiSelectBar)
        view.addSubview(plusGridView)
        view.addSubview(emojiPanelView)
        view.addSubview(voiceRecordingHUD)
        inputBar.addSubview(voiceToggleBtn)
        inputBar.addSubview(inputTextView)
        inputBar.addSubview(holdToTalkBtn)
        inputBar.addSubview(emojiBtn)
        inputBar.addSubview(plusButton)
        inputBar.addSubview(sendButton)

        plusGridHeightConstraint = plusGridView.heightAnchor.constraint(equalToConstant: 0)
        bottomAnchorConstraint = plusGridView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        inputTextHeightConstraint = inputTextView.heightAnchor.constraint(equalToConstant: 38)
        chatBannerZeroHeightConstraint = chatBannerStack.heightAnchor.constraint(equalToConstant: 0)
        composerTopZeroHeightConstraint = composerTopStack.heightAnchor.constraint(equalToConstant: 0)
        chatBannerZeroHeightConstraint.isActive = true
        composerTopZeroHeightConstraint.isActive = true

        NSLayoutConstraint.activate([
            chatBackgroundContainer.topAnchor.constraint(equalTo: collectionView.topAnchor),
            chatBackgroundContainer.bottomAnchor.constraint(equalTo: collectionView.bottomAnchor),
            chatBackgroundContainer.leadingAnchor.constraint(equalTo: collectionView.leadingAnchor),
            chatBackgroundContainer.trailingAnchor.constraint(equalTo: collectionView.trailingAnchor),

            chatBannerStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            chatBannerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chatBannerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            collectionView.topAnchor.constraint(equalTo: chatBannerStack.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: composerTopStack.topAnchor),

            composerTopStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            composerTopStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            composerTopStack.bottomAnchor.constraint(equalTo: inputBar.topAnchor),

            multiSelectBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            multiSelectBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            multiSelectBar.topAnchor.constraint(equalTo: inputBar.topAnchor),
            multiSelectBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            topLine.topAnchor.constraint(equalTo: inputBar.topAnchor),
            topLine.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 0.5),

            inputBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: plusGridView.topAnchor),

            // 多行撑高时：语音、emoji、加号、发送按钮全部稳稳底对齐（距离 inputBar 底部 12pt）
            voiceToggleBtn.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 10),
            voiceToggleBtn.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -12),
            voiceToggleBtn.widthAnchor.constraint(equalToConstant: 32),
            voiceToggleBtn.heightAnchor.constraint(equalToConstant: 32),

            inputTextView.topAnchor.constraint(equalTo: inputBar.topAnchor, constant: 9),
            inputTextView.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -9),
            inputTextView.leadingAnchor.constraint(equalTo: voiceToggleBtn.trailingAnchor, constant: 6),
            inputTextView.trailingAnchor.constraint(equalTo: emojiBtn.leadingAnchor, constant: -6),
            inputTextHeightConstraint,

            placeholderLabel.leadingAnchor.constraint(equalTo: inputTextView.leadingAnchor, constant: 15),
            placeholderLabel.topAnchor.constraint(equalTo: inputTextView.topAnchor, constant: 9),

            holdToTalkBtn.leadingAnchor.constraint(equalTo: inputTextView.leadingAnchor),
            holdToTalkBtn.trailingAnchor.constraint(equalTo: inputTextView.trailingAnchor),
            holdToTalkBtn.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -9),
            holdToTalkBtn.heightAnchor.constraint(equalToConstant: 38),

            emojiBtn.trailingAnchor.constraint(equalTo: plusButton.leadingAnchor, constant: -6),
            emojiBtn.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -12),
            emojiBtn.widthAnchor.constraint(equalToConstant: 32),
            emojiBtn.heightAnchor.constraint(equalToConstant: 32),

            plusButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -10),
            plusButton.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -12),
            plusButton.widthAnchor.constraint(equalToConstant: 32),
            plusButton.heightAnchor.constraint(equalToConstant: 32),

            sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -10),
            sendButton.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -11),
            sendButton.widthAnchor.constraint(equalToConstant: 56),
            sendButton.heightAnchor.constraint(equalToConstant: 34),

            plusGridView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            plusGridView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomAnchorConstraint,
            plusGridHeightConstraint,

            emojiPanelView.topAnchor.constraint(equalTo: plusGridView.topAnchor),
            emojiPanelView.bottomAnchor.constraint(equalTo: plusGridView.bottomAnchor),
            emojiPanelView.leadingAnchor.constraint(equalTo: plusGridView.leadingAnchor),
            emojiPanelView.trailingAnchor.constraint(equalTo: plusGridView.trailingAnchor),

            voiceRecordingHUD.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            voiceRecordingHUD.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
        ])
    }

    // MARK: - 键盘高度跟随与二期插槽/多选协调

    private func registerChatSlotObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRefreshChatUI(_:)),
            name: EMKitChatNotifications.refreshUI,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollToMessage(_:)),
            name: EMKitChatNotifications.scrollToMessage,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEnterMultiSelect(_:)),
            name: EMKitChatNotifications.enterMultiSelect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMentionInsertText(_:)),
            name: EMKitChatNotifications.mentionInsertText,
            object: nil
        )
    }

    @objc private func handleRefreshChatUI(_ note: Notification) {
        if let convId = note.userInfo?["conversationId"] as? String, !convId.isEmpty, convId != conversationId {
            return
        }
        refreshSlotBars()
        collectionView.reloadData()
    }

    @objc private func handleScrollToMessage(_ note: Notification) {
        if let convId = note.userInfo?["conversationId"] as? String, !convId.isEmpty, convId != conversationId {
            return
        }
        guard let msgId = note.userInfo?["messageId"] as? String,
              let idx = messages.firstIndex(where: { $0.messageId == msgId || $0.localId == msgId }) else {
            EMToast.show("原消息不在当前已加载列表中", in: view)
            return
        }
        highlightedMessageId = messages[idx].messageId
        collectionView.reloadData()
        collectionView.scrollToItem(at: IndexPath(item: idx, section: 0), at: .centeredVertically, animated: true)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, idx < self.messages.count, self.highlightedMessageId == self.messages[idx].messageId else { return }
            self.highlightedMessageId = nil
            self.collectionView.reloadData()
        }
    }

    @objc private func handleEnterMultiSelect(_ note: Notification) {
        if let convId = note.userInfo?["conversationId"] as? String, !convId.isEmpty, convId != conversationId {
            return
        }
        let initialId = note.userInfo?["messageId"] as? String
        enterMultiSelectMode(initialMessageId: initialId)
    }

    /// 处理 `@` 提及插件发来的文本插入指令（支持直接插入或替换末尾 `@关键词`）
    @objc private func handleMentionInsertText(_ note: Notification) {
        guard let targetConv = note.userInfo?["conversationId"] as? String,
              targetConv == conversationId,
              let insertText = note.userInfo?["text"] as? String else { return }
        let replaceAtKeyword = (note.userInfo?["replaceAtKeyword"] as? Bool) ?? false
        var current = inputTextView.text ?? ""
        if replaceAtKeyword, let atIdx = current.lastIndex(of: "@") {
            current.replaceSubrange(atIdx..<current.endIndex, with: insertText)
        } else {
            current.append(insertText)
        }
        inputTextView.text = current
        updateInputAppearance()
        inputTextView.becomeFirstResponder()
    }

    /// 刷新聊天页级插槽（`chat.background`、`chat.headerTitle`、`chat.banner` 与 `composer.top`）
    private func refreshSlotBars() {
        let ctx = SlotRenderContext(
            conversationId: conversationId,
            conversationType: conversationType,
            message: nil,
            viewController: self,
            kit: kit
        )

        // 1. 底层背景插槽（SlotIds.chatBackground，铺满消息区底层且不拦截触摸）
        chatBackgroundContainer.subviews.forEach { $0.removeFromSuperview() }
        let bgViews = kit.renderSlotViews(for: SlotIds.chatBackground, context: ctx)
        for bg in bgViews {
            bg.isUserInteractionEnabled = false
            bg.translatesAutoresizingMaskIntoConstraints = false
            chatBackgroundContainer.addSubview(bg)
            NSLayoutConstraint.activate([
                bg.topAnchor.constraint(equalTo: chatBackgroundContainer.topAnchor),
                bg.bottomAnchor.constraint(equalTo: chatBackgroundContainer.bottomAnchor),
                bg.leadingAnchor.constraint(equalTo: chatBackgroundContainer.leadingAnchor),
                bg.trailingAnchor.constraint(equalTo: chatBackgroundContainer.trailingAnchor),
            ])
        }
        // 有自定义背景时将列表背景置透明以便透出水印/壁纸，否则恢复主题背景色
        collectionView.backgroundColor = bgViews.isEmpty ? kit.theme.backgroundColor : .clear

        // 2. 导航栏标题区插槽（SlotIds.chatHeaderTitle，若注册了渲染器则直接设为 navigationItem.titleView）
        let headerTitleViews = kit.renderSlotViews(for: SlotIds.chatHeaderTitle, context: ctx)
        if let firstTitleView = headerTitleViews.first {
            navigationItem.titleView = firstTitleView
        } else {
            navigationItem.titleView = nil
        }

        // 3. 顶部横幅插槽（SlotIds.chatBanner）
        chatBannerStack.arrangedSubviews.forEach { chatBannerStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let bannerViews = kit.renderSlotViews(for: SlotIds.chatBanner, context: ctx)
        for v in bannerViews {
            chatBannerStack.addArrangedSubview(v)
        }
        chatBannerZeroHeightConstraint.isActive = bannerViews.isEmpty
        chatBannerStack.isHidden = bannerViews.isEmpty

        // 4. 输入栏上方插槽（SlotIds.composerTop）
        composerTopStack.arrangedSubviews.forEach { composerTopStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let composerViews = kit.renderSlotViews(for: SlotIds.composerTop, context: ctx)
        for v in composerViews {
            composerTopStack.addArrangedSubview(v)
        }
        composerTopZeroHeightConstraint.isActive = composerViews.isEmpty
        composerTopStack.isHidden = composerViews.isEmpty
    }

    /// 进入多选模式
    private func enterMultiSelectMode(initialMessageId: String?) {
        dismissInput()
        isMultiSelecting = true
        selectedMessageIds = []
        if let initialMessageId { selectedMessageIds.insert(initialMessageId) }
        savedRightBarButtonItem = navigationItem.rightBarButtonItem
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(exitMultiSelectMode)
        )
        inputBar.isHidden = true
        multiSelectBar.isHidden = false
        updateMultiSelectBarState()
        collectionView.reloadData()
    }

    /// 退出多选模式
    @objc private func exitMultiSelectMode() {
        isMultiSelecting = false
        selectedMessageIds.removeAll()
        if let saved = savedRightBarButtonItem {
            navigationItem.rightBarButtonItem = saved
            savedRightBarButtonItem = nil
        }
        inputBar.isHidden = false
        multiSelectBar.isHidden = true
        collectionView.reloadData()
    }

    private func updateMultiSelectBarState() {
        let count = selectedMessageIds.count
        let enabled = count > 0
        multiForwardBtn.isEnabled = enabled
        multiCombineBtn.isEnabled = enabled
        multiDeleteBtn.isEnabled = enabled
        multiForwardBtn.setTitle(enabled ? "逐条转发(\(count))" : "逐条转发", for: .normal)
        multiCombineBtn.setTitle(enabled ? "合并转发(\(count))" : "合并转发", for: .normal)
        multiDeleteBtn.setTitle(enabled ? "删除(\(count))" : "删除", for: .normal)
    }

    /// 按消息时间顺序返回当前多选的消息列表
    private func selectedOrderedMessages() -> [Message] {
        messages.filter { selectedMessageIds.contains($0.messageId) }
    }

    @objc private func didTapMultiForward() {
        let picked = selectedOrderedMessages()
        guard !picked.isEmpty else { return }
        let picker = ForwardTargetViewController(kit: kit) { [weak self] targets in
            guard let self else { return }
            Task { @MainActor in
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageForwardFlow)
                do {
                    _ = try await self.kit.run(
                        Ops.messageForward,
                        MessageForwardInput(messageIds: picked.map(\.messageId), targets: targets),
                        ctx: ctx
                    )
                    self.exitMultiSelectMode()
                    EMToast.show("已逐条转发 \(picked.count) 条消息", in: self.view)
                } catch {
                    EMToast.show("转发失败：\(error.localizedDescription)", in: self.view)
                }
            }
        }
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    @objc private func didTapMultiCombine() {
        let picked = selectedOrderedMessages()
        guard !picked.isEmpty else { return }
        let titleText = conversationType == .group
            ? "\(displayName ?? "群聊")的聊天记录"
            : "\(displayName ?? conversationId)的聊天记录"
        let summaryLines = picked.prefix(4).map { "\($0.from)：\($0.previewText)" }.joined(separator: "\n")
        let picker = ForwardTargetViewController(kit: kit) { [weak self] targets in
            guard let self else { return }
            Task { @MainActor in
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageForwardCombineFlow)
                do {
                    _ = try await self.kit.run(
                        Ops.messageForwardCombine,
                        MessageForwardCombineInput(
                            messageIds: picked.map(\.messageId),
                            targets: targets,
                            title: titleText,
                            summary: summaryLines,
                            compatibleText: "[聊天记录] 请升级客户端查看"
                        ),
                        ctx: ctx
                    )
                    self.exitMultiSelectMode()
                    EMToast.show("已合并转发 \(picked.count) 条消息", in: self.view)
                } catch {
                    EMToast.show("合并转发失败：\(error.localizedDescription)", in: self.view)
                }
            }
        }
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    @objc private func didTapMultiDelete() {
        let ids = Array(selectedMessageIds)
        guard !ids.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            for id in ids {
                try? await self.kit.run(Ops.messageDelete, MessageDeleteInput(messageId: id), ctx: ctx)
            }
            self.exitMultiSelectMode()
            EMToast.show("已删除 \(ids.count) 条消息", in: self.view)
        }
    }

    private func registerKeyboardObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardWillShow(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let keyboardHeight = max(0, frame.height - view.safeAreaInsets.bottom)
        currentKeyboardHeight = frame.height

        if isPlusPanelVisible || isEmojiPanelVisible {
            isPlusPanelVisible = false
            isEmojiPanelVisible = false
            plusGridView.isHidden = true
            emojiPanelView.isHidden = true
            plusGridHeightConstraint.constant = 0
            updatePlusButtonIcon()
        }
        bottomAnchorConstraint.constant = -keyboardHeight
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        } completion: { _ in
            self.scrollToBottom(animated: true)
        }
    }

    @objc private func handleKeyboardWillHide(_ note: Notification) {
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        currentKeyboardHeight = 0
        bottomAnchorConstraint.constant = 0
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func dismissInput() {
        view.endEditing(true)
        if isPlusPanelVisible || isEmojiPanelVisible {
            isPlusPanelVisible = false
            isEmojiPanelVisible = false
            plusGridView.isHidden = true
            emojiPanelView.isHidden = true
            plusGridHeightConstraint.constant = 0
            updatePlusButtonIcon()
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }
    }

    /// 同步右侧加号按钮图标：展开加号面板时切换为 `xmark.circle`（×），收起时恢复 `plus.circle`
    private func updatePlusButtonIcon() {
        let barIconConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
        let symbolName = isPlusPanelVisible ? "xmark.circle" : "plus.circle"
        plusButton.setImage(UIImage(systemName: symbolName, withConfiguration: barIconConfig), for: .normal)
    }

    private func scrollToBottom(animated: Bool) {
        guard !messages.isEmpty, collectionView.bounds.height > 0 else { return }
        let last = IndexPath(item: messages.count - 1, section: 0)
        collectionView.scrollToItem(at: last, at: .bottom, animated: animated)
    }

    // MARK: - 输入栏动作

    private func updateInputAppearance() {
        let raw = inputTextView.text ?? ""
        placeholderLabel.isHidden = !raw.isEmpty
        let hasText = !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isHidden = !hasText
        plusButton.isHidden = hasText

        // 自动计算多行高度（单行 38pt，最多 4 行 104pt，超出开启内部滚动）
        let targetWidth = max(120, inputTextView.bounds.width)
        let fitting = inputTextView.sizeThatFits(CGSize(width: targetWidth, height: .greatestFiniteMagnitude)).height
        let clamped = min(104, max(38, ceil(fitting)))
        inputTextView.isScrollEnabled = fitting > 104
        if abs(inputTextHeightConstraint.constant - clamped) > 0.5 {
            inputTextHeightConstraint.constant = clamped
            view.layoutIfNeeded()
        }
    }

    @objc private func toggleVoiceMode() {
        isVoiceMode.toggle()
        let barIconConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
        if isVoiceMode {
            dismissInput()
            voiceToggleBtn.setImage(UIImage(systemName: "keyboard", withConfiguration: barIconConfig), for: .normal)
            inputTextView.isHidden = true
            holdToTalkBtn.isHidden = false
            sendButton.isHidden = true
            plusButton.isHidden = false
        } else {
            voiceToggleBtn.setImage(UIImage(systemName: "waveform.circle", withConfiguration: barIconConfig), for: .normal)
            inputTextView.isHidden = false
            holdToTalkBtn.isHidden = true
            updateInputAppearance()
            inputTextView.becomeFirstResponder()
        }
    }

    @objc private func didTapEmoji() {
        if isVoiceMode {
            toggleVoiceMode()
        }
        isEmojiPanelVisible.toggle()
        if isEmojiPanelVisible {
            isPlusPanelVisible = false
            updatePlusButtonIcon()
            inputTextView.resignFirstResponder()
            plusGridView.isHidden = true
            emojiPanelView.isHidden = false
            // 表情面板高度按屏幕高度自适应：clamp(200, H * 0.36, 300)
            let screenH = view.bounds.height > 0 ? view.bounds.height : UIScreen.main.bounds.height
            plusGridHeightConstraint.constant = EMPanelLayoutCalculator.adaptivePanelHeight(forScreenHeight: screenH)
        } else {
            emojiPanelView.isHidden = true
            plusGridHeightConstraint.constant = 0
        }
        UIView.animate(withDuration: 0.2) {
            self.view.layoutIfNeeded()
        } completion: { _ in
            if self.isEmojiPanelVisible {
                self.scrollToBottom(animated: true)
            }
        }
    }

    @objc private func startRecording() {
        isCancellingRecording = false
        holdToTalkBtn.backgroundColor = kit.theme.softColor
        holdToTalkBtn.setTitle("松开 结束", for: .normal)

        // 显示居中录音中浮层 HUD 并启动实时秒数计时
        voiceRecordingHUD.update(seconds: 0, isCancelling: false, dangerColor: kit.theme.badgeColor)
        voiceRecordingHUD.isHidden = false
        view.bringSubviewToFront(voiceRecordingHUD)

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("emkit_voice_\(Int(Date().timeIntervalSince1970)).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        audioRecorder = try? AVAudioRecorder(url: url, settings: settings)
        audioRecorder?.record()
        recordingURL = url
        recordingStartTime = Date()

        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.recordingStartTime else { return }
                let sec = Int(Date().timeIntervalSince(start))
                self.voiceRecordingHUD.update(
                    seconds: sec,
                    isCancelling: self.isCancellingRecording,
                    dangerColor: self.kit.theme.badgeColor
                )
            }
        }
    }

    @objc private func handleRecordingDragExit() {
        isCancellingRecording = true
        holdToTalkBtn.setTitle("松开手指，取消发送", for: .normal)
        let sec = recordingStartTime.map { Int(Date().timeIntervalSince($0)) } ?? 0
        voiceRecordingHUD.update(seconds: sec, isCancelling: true, dangerColor: kit.theme.badgeColor)
    }

    @objc private func handleRecordingDragEnter() {
        isCancellingRecording = false
        holdToTalkBtn.setTitle("松开 结束", for: .normal)
        let sec = recordingStartTime.map { Int(Date().timeIntervalSince($0)) } ?? 0
        voiceRecordingHUD.update(seconds: sec, isCancelling: false, dangerColor: kit.theme.badgeColor)
    }

    @objc private func cancelRecording() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        voiceRecordingHUD.isHidden = true
        holdToTalkBtn.backgroundColor = kit.theme.backgroundColor
        holdToTalkBtn.setTitle("按住 说话", for: .normal)

        audioRecorder?.stop()
        audioRecorder = nil
        if let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordingURL = nil
        recordingStartTime = nil
        isCancellingRecording = false
    }

    @objc private func finishRecording() {
        if isCancellingRecording {
            cancelRecording()
            return
        }
        recordingTimer?.invalidate()
        recordingTimer = nil
        voiceRecordingHUD.isHidden = true
        holdToTalkBtn.backgroundColor = kit.theme.backgroundColor
        holdToTalkBtn.setTitle("按住 说话", for: .normal)

        audioRecorder?.stop()
        audioRecorder = nil
        guard let url = recordingURL, let start = recordingStartTime else { return }
        let durationMs = max(1000, Int(Date().timeIntervalSince(start) * 1000))
        recordingURL = nil
        recordingStartTime = nil

        guard FileManager.default.fileExists(atPath: url.path) else {
            EMToast.show("录音时间太短或麦克风不可用", in: view)
            return
        }
        let att = Attachment(localPath: url.path, fileName: url.lastPathComponent, mimeType: "audio/m4a", durationMs: durationMs)
        sendAttachmentMessage(type: .voice, attachment: att)
    }

    // MARK: - 加号面板与真实系统媒体选择

    private func configurePlusGrid() {
        let defaults: [KitAction] = [
            KitAction(id: ComposerPlusActions.image, label: "相册", icon: "photo", placement: .plusGrid) { [weak self] in
                self?.presentPhotoPicker(videoOnly: false)
            },
            KitAction(id: ComposerPlusActions.camera, label: "拍摄", icon: "camera", placement: .plusGrid) { [weak self] in
                self?.presentCameraOrFallback()
            },
            KitAction(id: ComposerPlusActions.video, label: "视频", icon: "video", placement: .plusGrid) { [weak self] in
                self?.presentPhotoPicker(videoOnly: true)
            },
            KitAction(id: ComposerPlusActions.file, label: "文件", icon: "doc", placement: .plusGrid) { [weak self] in
                self?.presentDocumentPicker()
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
        plusGridView.configure(actions: resolved, theme: kit.theme)
    }

    private func presentPhotoPicker(videoOnly: Bool) {
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = videoOnly ? .videos : .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func presentCameraOrFallback() {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = self
            present(picker, animated: true)
        } else {
            EMToast.show("模拟器无摄像头，已自动打开相册", in: view)
            presentPhotoPicker(videoOnly: false)
        }
    }

    private func presentDocumentPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func sendAttachmentMessage(type: MessageType, attachment: Attachment) {
        if isPlusPanelVisible {
            dismissInput()
        }
        let from = SdkBridge.shared.currentUserId ?? ""
        let msg = Message.makeAttachment(
            conversationId: conversationId,
            conversationType: conversationType,
            from: from,
            to: conversationId,
            type: type,
            attachment: attachment
        )
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: PageIds.chat)
            _ = try? await self.kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
            self.scrollToBottom(animated: true)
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
            self.scrollToBottom(animated: true)
        }
    }

    private func sendSelfUserCard() {
        Task { [weak self] in
            guard let self else { return }
            let from = SdkBridge.shared.currentUserId ?? "unknown"
            let selfUser = SdkBridge.shared.user(for: from)
            let card = UserCard(
                userId: from,
                nickname: (selfUser?.nickname?.isEmpty == false) ? selfUser?.nickname : from,
                avatarUrl: selfUser?.avatarUrl
            )
            let msg = Message.makeUserCard(
                conversationId: self.conversationId,
                conversationType: self.conversationType,
                from: from,
                to: self.conversationId,
                card: card
            )
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.messageSendCardFlow)
            _ = try? await self.kit.run(Ops.messageSend, MessageSendInput(message: msg), ctx: ctx)
            self.scrollToBottom(animated: true)
        }
    }

    @objc private func togglePlusPanel() {
        isPlusPanelVisible.toggle()
        updatePlusButtonIcon()
        if isPlusPanelVisible {
            isEmojiPanelVisible = false
            emojiPanelView.isHidden = true
            inputTextView.resignFirstResponder()
            plusGridView.isHidden = false
            // 加号面板高度按屏幕高度自适应：clamp(200, H * 0.36, 300)
            let screenH = view.bounds.height > 0 ? view.bounds.height : UIScreen.main.bounds.height
            plusGridHeightConstraint.constant = EMPanelLayoutCalculator.adaptivePanelHeight(forScreenHeight: screenH)
        } else {
            plusGridView.isHidden = true
            plusGridHeightConstraint.constant = 0
        }
        UIView.animate(withDuration: 0.2) {
            self.view.layoutIfNeeded()
        } completion: { _ in
            if self.isPlusPanelVisible {
                self.scrollToBottom(animated: true)
            }
        }
    }

    @objc private func didTapSend() {
        let text = inputTextView.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return }
        inputTextView.text = ""
        updateInputAppearance()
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
            self.scrollToBottom(animated: true)
        }
    }

    @objc private func didTapGroupDetail() {
        let vc = GroupInfoDetailViewController(groupId: conversationId, kit: kit)
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func didTapPeerProfile() {
        let cached = SdkBridge.shared.user(for: conversationId)
        let peer = User(
            userId: conversationId,
            nickname: (cached?.nickname?.isEmpty == false) ? cached?.nickname : displayName,
            avatarUrl: cached?.avatarUrl
        )
        let vc = UserProfilePageViewController(user: peer, kit: kit)
        navigationController?.pushViewController(vc, animated: true)
    }

    // MARK: - 单击预览 & 长按菜单

    private func handleTapMessage(_ msg: Message) {
        // 多选模式下点击消息气泡直接切换勾选状态
        if isMultiSelecting {
            if selectedMessageIds.contains(msg.messageId) {
                selectedMessageIds.remove(msg.messageId)
            } else {
                selectedMessageIds.insert(msg.messageId)
            }
            updateMultiSelectBarState()
            collectionView.reloadData()
            return
        }
        switch msg.type {
        case .image:
            guard let att = msg.attachment else { return }
            let viewer = ImagePreviewViewController(urlString: att.remoteUrl ?? att.thumbnailUrl, localPath: att.localPath)
            viewer.modalPresentationStyle = UIModalPresentationStyle.fullScreen
            present(viewer, animated: true)
        case .voice:
            handleTapVoiceMessage(msg)
        case .location:
            if let loc = msg.location {
                Task { [weak self] in
                    guard let self else { return }
                    try? await self.kit.run(
                        Ops.locationView,
                        LocationViewInput(location: loc, messageId: msg.messageId),
                        ctx: self.kit.makeInternalCtx(flowName: PageIds.chat)
                    )
                }
            }
        case .userCard:
            if let card = msg.card {
                let vc = UserProfilePageViewController(user: User(userId: card.userId, nickname: card.nickname, avatarUrl: card.avatarUrl), kit: kit)
                navigationController?.pushViewController(vc, animated: true)
            }
        case .file:
            handleTapFileMessage(msg)
        case .video:
            handleTapVideoMessage(msg)
        case .combine:
            Task { [weak self] in
                guard let self else { return }
                let payload = MessageCombineTapPayload(messageId: msg.messageId)
                let consumed = await self.kit.intents.emit(Intents.messageCombineTap, payload)
                if !consumed {
                    let detailVC = CombineDetailViewController(
                        messageId: msg.messageId,
                        title: msg.combine?.title ?? "聊天记录",
                        kit: self.kit
                    )
                    self.navigationController?.pushViewController(detailVC, animated: true)
                }
            }
        case .text, .notice:
            break
        }
    }

    /// 处理点击语音气泡：立即消除对方语音未听小红点（置 `isListened = true`）；再次点击停止；未下载则自动下载；播放期间触发声波动画
    func handleTapVoiceMessage(_ msg: Message) {
        // 若为接收方未听语音，点击即立即标记已听以消除小红点
        if msg.direction == .receive && msg.isListened != true {
            SdkBridge.shared.markVoiceMessageListened(
                conversationId: conversationId,
                messageId: msg.messageId
            )
        }
        if playingVoiceMessageId == msg.messageId {
            audioPlayer?.stop()
            audioPlayer = nil
            playingVoiceMessageId = nil
            collectionView.reloadData()
            return
        }
        if let path = msg.attachment?.localPath, MessageCollectionViewCell.hasValidLocalFile(path) {
            playVoiceFile(at: path, messageId: msg.messageId)
            return
        }
        guard attachmentDownloadProgress[msg.messageId] == nil else { return }
        let msgId = msg.messageId
        attachmentDownloadProgress[msgId] = 0
        collectionView.reloadData()

        Task { [weak self] in
            guard let self else { return }
            do {
                let localPath = try await SdkBridge.shared.downloadAttachment(messageId: msgId) { [weak self] pct in
                    self?.attachmentDownloadProgress[msgId] = pct
                }
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                if !localPath.isEmpty {
                    self.playVoiceFile(at: localPath, messageId: msgId)
                } else {
                    self.collectionView.reloadData()
                }
            } catch {
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                self.collectionView.reloadData()
                EMToast.show("语音下载失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    private func playVoiceFile(at path: String, messageId: String) {
        audioPlayer?.stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            player.delegate = self
            player.play()
            audioPlayer = player
            playingVoiceMessageId = messageId
            collectionView.reloadData()
        } catch {
            playingVoiceMessageId = nil
            collectionView.reloadData()
            EMToast.show("语音播放失败", in: view)
        }
    }

    /// 处理点击文件卡片：已下载则提示/打开；未下载则实时显示下载进度条
    private func handleTapFileMessage(_ msg: Message) {
        if let localPath = msg.attachment?.localPath, MessageCollectionViewCell.hasValidLocalFile(localPath) {
            let docController = UIDocumentInteractionController(url: URL(fileURLWithPath: localPath))
            docController.delegate = self
            if !docController.presentPreview(animated: true) {
                EMToast.show("文件已就绪：\(msg.attachment?.fileName ?? "附件")", in: view)
            }
            return
        }
        guard attachmentDownloadProgress[msg.messageId] == nil else { return }
        let msgId = msg.messageId
        attachmentDownloadProgress[msgId] = 0
        collectionView.reloadData()

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await SdkBridge.shared.downloadAttachment(messageId: msgId) { [weak self] pct in
                    guard let self else { return }
                    self.attachmentDownloadProgress[msgId] = pct
                    self.collectionView.reloadData()
                }
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                self.collectionView.reloadData()
                EMToast.show("文件已下载完成", in: self.view)
            } catch {
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                self.collectionView.reloadData()
                EMToast.show("文件下载失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    /// 处理点击视频气泡：本地已存在直接全屏播放；未下载则启动带实时进度的下载
    private func handleTapVideoMessage(_ msg: Message) {
        if let localPath = msg.attachment?.localPath, MessageCollectionViewCell.hasValidLocalFile(localPath) {
            let playerVC = AVPlayerViewController()
            playerVC.player = AVPlayer(url: URL(fileURLWithPath: localPath))
            present(playerVC, animated: true) {
                playerVC.player?.play()
            }
            return
        }
        // 已在下载中不重复触发
        guard attachmentDownloadProgress[msg.messageId] == nil else { return }
        let msgId = msg.messageId
        attachmentDownloadProgress[msgId] = 0
        collectionView.reloadData()

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await SdkBridge.shared.downloadAttachment(messageId: msgId) { [weak self] pct in
                    guard let self else { return }
                    self.attachmentDownloadProgress[msgId] = pct
                    self.collectionView.reloadData()
                }
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                self.collectionView.reloadData()
                EMToast.show("视频已下载完成，点击播放", in: self.view)
            } catch {
                self.attachmentDownloadProgress.removeValue(forKey: msgId)
                self.collectionView.reloadData()
                EMToast.show("视频下载失败：\(error.localizedDescription)", in: self.view)
            }
        }
    }

    private func presentMessageActions(for message: Message, anchorView: UIView? = nil) {
        // 1. 构造核心基础动作（复制、撤回、删除），由内置插件与外部插件通过 customizeMessageActions 扩展
        var defaults: [KitAction] = []
        if message.type == .text, let text = message.text {
            defaults.append(KitAction(
                id: MessageLongPressActions.copy,
                label: "复制",
                icon: "doc.on.doc",
                placement: .menu
            ) { [weak self] in
                UIPasteboard.general.string = text
                if let self {
                    EMToast.show("已复制到剪贴板", in: self.view)
                    self.kit.emitEvent(EventNames.feedback, payload: FeedbackPayload(kind: "info", messageKey: "copied"))
                }
            })
        }
        if message.direction == .send {
            defaults.append(KitAction(
                id: MessageLongPressActions.recall,
                label: "撤回",
                icon: "arrow.uturn.backward",
                placement: .menu
            ) { [weak self] in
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
        defaults.append(KitAction(
            id: MessageLongPressActions.delete,
            label: "删除",
            icon: "trash",
            style: .destructive,
            placement: .menu
        ) { [weak self] in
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

        let actionCtx = MessageActionContext(
            conversationId: conversationId,
            conversationType: conversationType,
            message: message,
            viewController: self,
            kit: kit
        )
        let resolved = kit.resolveMessageActions(context: actionCtx, defaults: defaults)

        // 第 4 档：若宿主注入了自定义 messageMenuPresenter，优先完全交由宿主呈现
        if let customPresenter = kit.messageMenuPresenter {
            customPresenter(actionCtx, resolved, anchorView)
            return
        }

        // 内置 Popover 5 列分页网格气泡浮层风格（弹出时默认收起键盘，并记录弱引用以支持滚动平滑关闭）
        if kit.messageMenuStyle == .popover {
            let hostContainer = view.window ?? view!
            activePopoverMenu = EMMessagePopoverMenuView.present(
                in: hostContainer,
                anchorView: anchorView,
                context: actionCtx,
                actions: resolved,
                theme: kit.theme,
                keyboardHeight: currentKeyboardHeight,
                dismissKeyboardOnPresent: true
            )
            return
        }

        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        for item in resolved {
            let alertStyle: UIAlertAction.Style = (item.style == .destructive) ? .destructive : .default
            sheet.addAction(UIAlertAction(title: item.label, style: alertStyle) { _ in
                item.perform()
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }
}

// MARK: - UITextViewDelegate / AVAudioPlayerDelegate / UIDocumentInteractionControllerDelegate

extension ChatViewController: UITextViewDelegate, AVAudioPlayerDelegate, UIDocumentInteractionControllerDelegate {
    public func textViewDidChange(_ textView: UITextView) {
        updateInputAppearance()
        // 群聊输入框文本变化时检测是否处于 `@关键词` 态并通知 builtin.mention 插件弹出/更新成员浮层
        if conversationType == .group {
            let currentText = textView.text ?? ""
            let keyword = EMKitMentionPlugin.extractActiveAtKeyword(from: currentText)
            var userInfo: [String: Any] = [
                "conversationId": conversationId,
                "conversationType": conversationType.rawValue,
                "text": currentText,
            ]
            if let keyword {
                userInfo["keyword"] = keyword
            }
            NotificationCenter.default.post(
                name: EMKitChatNotifications.mentionInputChanged,
                object: self,
                userInfo: userInfo
            )
        }
    }

    public func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\n" {
            didTapSend()
            return false
        }
        // 群聊支持整块退格删除紧邻的 `@昵称 `
        if conversationType == .group, text.isEmpty, range.length == 1, let current = textView.text, !current.isEmpty {
            let ns = current as NSString
            if range.location + range.length <= ns.length {
                let prefix = ns.substring(to: range.location + range.length)
                if prefix.hasSuffix(" "), let atRange = prefix.range(of: "@", options: .backwards) {
                    let mentionToken = String(prefix[atRange.lowerBound...])
                    // 仅当 `@` 到末尾空格之间无其他空格时视为完整 `@昵称 ` 块并整块删除
                    let body = mentionToken.dropFirst().dropLast()
                    if !body.isEmpty && !body.contains(" ") && !body.contains("\n") {
                        let startOffset = (prefix[..<atRange.lowerBound] as NSString).length
                        let removeRange = NSRange(location: startOffset, length: (mentionToken as NSString).length)
                        textView.text = ns.replacingCharacters(in: removeRange, with: "")
                        updateInputAppearance()
                        return false
                    }
                }
            }
        }
        return true
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.playingVoiceMessageId = nil
            self?.collectionView.reloadData()
        }
    }

    public func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
        self
    }
}

// MARK: - UICollectionViewDataSource & UICollectionViewDelegate

extension ChatViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    /// 消息列表开始滚动时立即平滑关闭已打开的 Popover 浮层菜单与 `@` 提及选择浮层
    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if let popover = activePopoverMenu {
            popover.dismiss(animated: true)
            activePopoverMenu = nil
        }
        NotificationCenter.default.post(
            name: EMKitChatNotifications.mentionDismissPicker,
            object: nil,
            userInfo: ["conversationId": conversationId]
        )
    }

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MessageCollectionViewCell.reuseId, for: indexPath) as! MessageCollectionViewCell
        let msg = messages[indexPath.item]
        let showTimeHeader: Bool
        if indexPath.item == 0 {
            showTimeHeader = true
        } else {
            let prev = messages[indexPath.item - 1]
            showTimeHeader = abs(msg.timestamp - prev.timestamp) >= 5 * 60 * 1000
        }
        let uploadPct = attachmentUploadProgress[msg.localId] ?? attachmentUploadProgress[msg.messageId]
        cell.configure(
            with: msg,
            isGroup: conversationType == .group,
            showTimeHeader: showTimeHeader,
            uploadProgress: uploadPct,
            downloadProgress: attachmentDownloadProgress[msg.messageId],
            isPlayingVoice: playingVoiceMessageId == msg.messageId,
            isMultiSelecting: isMultiSelecting,
            isSelectedForMulti: selectedMessageIds.contains(msg.messageId),
            isHighlighted: highlightedMessageId == msg.messageId,
            hostViewController: self,
            kit: kit
        )
        cell.onTapBubble = { [weak self] in
            self?.handleTapMessage(msg)
        }
        cell.onLongPressBubble = { [weak self, weak cell] in
            guard let self, !self.isMultiSelecting, msg.type != .notice else { return }
            self.presentMessageActions(for: msg, anchorView: cell?.bubbleContainer)
        }
        cell.onTapNoticeSegment = { [weak self] segment in
            guard let self else { return }
            let payload = MessageNoticeEntityTapPayload(
                conversationId: self.conversationId,
                conversationType: self.conversationType,
                messageId: msg.messageId,
                segment: segment
            )
            Task { @MainActor in
                _ = await self.kit.intents.emit(Intents.messageNoticeEntityTap, payload)
            }
        }
        cell.onLongPressAvatar = { [weak self] in
            guard let self, !self.isMultiSelecting else { return }
            let targetUserId = (msg.direction == .send)
                ? (SdkBridge.shared.currentUserId ?? msg.from)
                : msg.from
            let payload = MessageAvatarLongPressPayload(
                conversationId: self.conversationId,
                conversationType: self.conversationType,
                userId: targetUserId
            )
            Task { @MainActor in
                _ = await self.kit.intents.emit(Intents.messageAvatarLongPress, payload)
            }
        }
        return cell
    }
}

// MARK: - PHPickerViewControllerDelegate / UIImagePickerControllerDelegate / UIDocumentPickerDelegate

extension ChatViewController: PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate {
    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }

        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, _ in
                guard let url else { return }
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("emkit_\(UUID().uuidString)_\(url.lastPathComponent)")
                try? FileManager.default.copyItem(at: url, to: dest)
                let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? 0
                Task { @MainActor in
                    let att = Attachment(localPath: dest.path, fileName: url.lastPathComponent, mimeType: "video/mp4", sizeBytes: size, durationMs: 3000)
                    self?.sendAttachmentMessage(type: .video, attachment: att)
                }
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
                guard let img = obj as? UIImage, let data = img.jpegData(compressionQuality: 0.85) else { return }
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("emkit_\(UUID().uuidString).jpg")
                try? data.write(to: dest)
                Task { @MainActor in
                    let att = Attachment(localPath: dest.path, fileName: dest.lastPathComponent, mimeType: "image/jpeg", sizeBytes: data.count)
                    self?.sendAttachmentMessage(type: .image, attachment: att)
                }
            }
        }
    }

    public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard let img = info[.originalImage] as? UIImage, let data = img.jpegData(compressionQuality: 0.85) else { return }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("emkit_cam_\(UUID().uuidString).jpg")
        try? data.write(to: dest)
        let att = Attachment(localPath: dest.path, fileName: dest.lastPathComponent, mimeType: "image/jpeg", sizeBytes: data.count)
        sendAttachmentMessage(type: .image, attachment: att)
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("emkit_\(UUID().uuidString)_\(url.lastPathComponent)")
        try? FileManager.default.copyItem(at: url, to: dest)
        let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? 0
        let att = Attachment(localPath: dest.path, fileName: url.lastPathComponent, mimeType: "application/octet-stream", sizeBytes: size)
        sendAttachmentMessage(type: .file, attachment: att)
    }
}

// MARK: - 图片全屏预览器

/// 图片消息全屏查看器（点击任意处关闭）
@MainActor
private final class ImagePreviewViewController: UIViewController {
    private let urlString: String?
    private let localPath: String?
    private let imageView = UIImageView()

    init(urlString: String?, localPath: String?) {
        self.urlString = urlString
        self.localPath = localPath
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)

        let closeBtn = UIButton(type: .system)
        closeBtn.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28)), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.addTarget(self, action: #selector(closeSelf), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            closeBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])

        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closeSelf)))

        Task { [weak self] in
            guard let self else { return }
            self.imageView.image = await EMImageCache.shared.load(urlString: self.urlString, localPath: self.localPath)
        }
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }
}
