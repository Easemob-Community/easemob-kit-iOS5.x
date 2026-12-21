import UIKit

/// 群聊顶部进行中通话横幅视图（适配 `SlotIds.chatBanner` 插槽，展示当前在房人数并支持一键加入）
@MainActor
public final class EMGroupCallBannerView: UIView {
    /// 点击「加入」按钮回调
    public var onJoinTap: ((EMCallSnapshot) -> Void)?

    public let snapshot: EMCallSnapshot

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let joinButton = UIButton(type: .system)

    /// 初始化群通话顶部横幅
    /// - Parameters:
    ///   - snapshot: 群通话权威快照
    ///   - initiatorDisplayName: 发起人展示昵称
    ///   - onJoinTap: 点击「加入」回调
    public init(
        snapshot: EMCallSnapshot,
        initiatorDisplayName: String? = nil,
        onJoinTap: ((EMCallSnapshot) -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.onJoinTap = onJoinTap
        super.init(frame: .zero)
        setupUI(initiatorDisplayName: initiatorDisplayName ?? snapshot.initiatorId)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    private func setupUI(initiatorDisplayName: String) {
        backgroundColor = UIColor(red: 0.91, green: 0.98, blue: 0.94, alpha: 1.0)
        translatesAutoresizingMaskIntoConstraints = false

        let bottomLine = UIView()
        bottomLine.backgroundColor = UIColor(red: 0.78, green: 0.92, blue: 0.84, alpha: 1.0)
        bottomLine.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomLine)

        iconView.image = UIImage(systemName: snapshot.mediaType == .video ? "video.fill" : "phone.fill")
        iconView.tintColor = UIColor(red: 0.11, green: 0.68, blue: 0.42, alpha: 1.0)
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let activeCount = max(1, snapshot.inRoomParticipants.count)
        titleLabel.text = "\(initiatorDisplayName) 等 \(activeCount) 人正在\(snapshot.mediaType.displayName)"
        titleLabel.textColor = UIColor(red: 0.08, green: 0.42, blue: 0.25, alpha: 1.0)
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        joinButton.setTitle("加入", for: .normal)
        joinButton.setTitleColor(.white, for: .normal)
        joinButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        joinButton.backgroundColor = UIColor(red: 0.11, green: 0.68, blue: 0.42, alpha: 1.0)
        joinButton.layer.cornerRadius = 14
        joinButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 14, bottom: 5, right: 14)
        joinButton.translatesAutoresizingMaskIntoConstraints = false
        joinButton.addTarget(self, action: #selector(handleJoinTap), for: .touchUpInside)

        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(joinButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 46),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            joinButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            joinButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            joinButton.heightAnchor.constraint(equalToConstant: 28),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: joinButton.leadingAnchor, constant: -10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            bottomLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    @objc private func handleJoinTap() {
        onJoinTap?(snapshot)
    }
}
