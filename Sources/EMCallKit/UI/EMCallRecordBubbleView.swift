import UIKit

/// 标准通话记录气泡视图（解析 `emkit_call_record` 自定义消息载荷，供聊天页自定义消息渲染器使用）
@MainActor
public final class EMCallRecordBubbleView: UIView {
    /// 点击话单气泡回调（宿主可据此触发一键回拨）
    public var onTap: ((EMCallRecordPayload) -> Void)?

    public let payload: EMCallRecordPayload

    private let iconView = UIImageView()
    private let summaryLabel = UILabel()

    /// 初始化通话记录气泡
    /// - Parameters:
    ///   - payload: 已解析的 `EMCallRecordPayload`
    ///   - isOutgoing: 是否为己方发出的消息气泡
    ///   - onTap: 点击回调（可选）
    public init(
        payload: EMCallRecordPayload,
        isOutgoing: Bool = false,
        onTap: ((EMCallRecordPayload) -> Void)? = nil
    ) {
        self.payload = payload
        self.onTap = onTap
        super.init(frame: .zero)
        setupUI(isOutgoing: isOutgoing)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupUI(isOutgoing: Bool) {
        layer.cornerRadius = 14
        backgroundColor = isOutgoing
            ? UIColor(red: 0.13, green: 0.72, blue: 0.48, alpha: 1.0)
            : UIColor.secondarySystemBackground
        layer.borderWidth = isOutgoing ? 0 : 0.8
        layer.borderColor = UIColor.separator.cgColor

        let iconName: String
        if payload.status == .rejected || payload.status == .cancelled || payload.status == .timeout || payload.status == .busy {
            iconName = payload.mediaType == .video ? "video.slash.fill" : "phone.down.fill"
        } else {
            iconName = payload.mediaType == .video ? "video.fill" : "phone.fill"
        }

        iconView.image = UIImage(systemName: iconName)
        iconView.tintColor = isOutgoing ? .white : UIColor(red: 0.13, green: 0.72, blue: 0.48, alpha: 1.0)
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        summaryLabel.text = payload.summaryText
        summaryLabel.textColor = isOutgoing ? .white : .label
        summaryLabel.font = .systemFont(ofSize: 15, weight: .medium)
        summaryLabel.numberOfLines = 1
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(summaryLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            summaryLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            summaryLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            summaryLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])

        isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    @objc private func handleTap() {
        onTap?(payload)
    }
}
