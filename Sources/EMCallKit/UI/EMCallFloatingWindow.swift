import UIKit

/// 通话最小化悬浮小窗（纯 UIKit 实现，支持全屏拖拽、松手自动吸边、点击恢复全屏通话）
@MainActor
public final class EMCallFloatingWindow {
    /// 点击悬浮小窗恢复全屏回调
    public var onTapRestore: (() -> Void)?

    private let manager: EMCallManager
    private var containerView: UIView?
    private let iconView = UIImageView()
    private let textLabel = UILabel()
    private var timer: Timer?

    public init(manager: EMCallManager = .shared) {
        self.manager = manager
    }

    deinit {
        timer?.invalidate()
    }

    /// 将悬浮小窗挂载到当前应用主 Window 顶层
    public func show() {
        guard containerView == nil,
              let keyWindow = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) else {
            return
        }

        let card = UIView(frame: CGRect(x: keyWindow.bounds.width - 96, y: 120, width: 80, height: 84))
        card.backgroundColor = UIColor(red: 0.11, green: 0.72, blue: 0.45, alpha: 0.96)
        card.layer.cornerRadius = 16
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.28
        card.layer.shadowRadius = 8
        card.layer.shadowOffset = CGSize(width: 0, height: 4)

        iconView.tintColor = .white
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        textLabel.textColor = .white
        textLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        textLabel.textAlignment = .center
        textLabel.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(iconView)
        card.addSubview(textLabel)
        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            iconView.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),

            textLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8),
            textLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 4),
            textLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        card.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        card.addGestureRecognizer(pan)

        keyWindow.addSubview(card)
        containerView = card

        refreshContent()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshContent()
            }
        }
    }

    /// 移除悬浮小窗并释放计时器
    public func dismiss() {
        timer?.invalidate()
        timer = nil
        containerView?.removeFromSuperview()
        containerView = nil
    }

    private func refreshContent() {
        guard let call = manager.activeCall else {
            dismiss()
            return
        }
        iconView.image = UIImage(systemName: call.mediaType == .video ? "video.fill" : "phone.fill")
        if call.status == .connected || call.status == .active {
            let sec: Int
            if let connectedAt = call.connectedAt, connectedAt > 0 {
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                sec = max(call.durationSec, Int(max(0, nowMs - connectedAt) / 1000))
            } else {
                sec = max(0, call.durationSec)
            }
            textLabel.text = String(format: "%02d:%02d", sec / 60, sec % 60)
        } else if call.status == .reconnecting {
            textLabel.text = "重连中"
        } else {
            textLabel.text = "等待中"
        }
    }

    @objc private func handleTap() {
        onTapRestore?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let card = containerView, let superview = card.superview else { return }
        let translation = gesture.translation(in: superview)
        card.center = CGPoint(x: card.center.x + translation.x, y: card.center.y + translation.y)
        gesture.setTranslation(.zero, in: superview)

        if gesture.state == .ended || gesture.state == .cancelled {
            let targetX: CGFloat = card.center.x < superview.bounds.width / 2
                ? card.bounds.width / 2 + 12
                : superview.bounds.width - card.bounds.width / 2 - 12
            let minY = superview.safeAreaInsets.top + card.bounds.height / 2 + 12
            let maxY = superview.bounds.height - superview.safeAreaInsets.bottom - card.bounds.height / 2 - 12
            let targetY = min(max(card.center.y, minY), maxY)
            UIView.animate(withDuration: 0.25) {
                card.center = CGPoint(x: targetX, y: targetY)
            }
        }
    }
}
