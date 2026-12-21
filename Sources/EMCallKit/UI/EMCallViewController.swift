import UIKit

/// 独立通话全屏控制器（纯 UIKit 实现）：
/// - 支持呼出等待、来电振铃、1v1 语音/视频（画中画小窗 + 弱网重连提示 + 静音/免提/摄像头/翻转/最小化）；
/// - 支持群组多人宫格（自适应网格 + 中途拉人 + 独立离开群通话）。
@MainActor
public final class EMCallViewController: UIViewController {
    private let manager: EMCallManager

    // MARK: - 1v1 视觉元素

    /// 远端全屏视频容器（1v1 视频通话时展示）
    private let remoteVideoContainer = UIView()
    /// 本地画中画可拖拽小窗（1v1 视频通话时展示）
    private let localPipContainer = UIView()
    /// 语音/等待态中心信息栈（头像 + 昵称 + 状态/时长）
    private let centerInfoStack = UIStackView()
    private let peerAvatarView = UIView()
    private let peerAvatarLabel = UILabel()
    private let peerNameLabel = UILabel()
    private let statusLabel = UILabel()

    // MARK: - 群组多人宫格元素

    private lazy var groupGridView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 8
        layout.sectionInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = .clear
        cv.register(GroupParticipantCell.self, forCellWithReuseIdentifier: GroupParticipantCell.reuseId)
        cv.dataSource = self
        cv.delegate = self
        cv.translatesAutoresizingMaskIntoConstraints = false
        return cv
    }()

    // MARK: - 顶部栏与弱网提示条

    private let topBar = UIView()
    private let minimizeButton = UIButton(type: .system)
    private let topTimerLabel = UILabel()
    private let inviteMoreButton = UIButton(type: .system)
    private let weakNetworkBanner = UILabel()

    // MARK: - 底部控制区

    /// 通话中 / 呼出态控制栏（静音、免提、摄像头、翻转镜头 + 挂断/离开）
    private let controlsStack = UIStackView()
    private let muteButton = CallCircleActionButton(title: "静音", systemIcon: "mic.slash.fill")
    private let speakerButton = CallCircleActionButton(title: "免提", systemIcon: "speaker.wave.2.fill")
    private let videoButton = CallCircleActionButton(title: "摄像头", systemIcon: "video.fill")
    private let switchCameraButton = CallCircleActionButton(title: "翻转", systemIcon: "camera.rotate.fill")

    /// 主操作按钮行（挂断 / 取消 / 接听 + 拒绝）
    private let primaryActionStack = UIStackView()
    private let rejectButton = CallCircleActionButton(title: "拒绝", systemIcon: "phone.down.fill", tint: .systemRed)
    private let acceptButton = CallCircleActionButton(title: "接听", systemIcon: "phone.fill", tint: .systemGreen)
    private let hangupButton = CallCircleActionButton(title: "挂断", systemIcon: "phone.down.fill", tint: .systemRed)

    /// 实时通话时长计时器
    private var durationTimer: Timer?
    private var lastBoundRemoteUid: UInt?
    private var participantsCache: [EMCallParticipantSnapshot] = []

    public init(manager: EMCallManager = .shared) {
        self.manager = manager
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.13, alpha: 1.0)
        setupHierarchy()
        setupActions()
        manager.addListener(self)
        startDurationTimer()
        refreshUI()
    }

    deinit {
        durationTimer?.invalidate()
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            durationTimer?.invalidate()
            durationTimer = nil
            manager.removeListener(self)
        }
    }

    // MARK: - 布局构建

    private func setupHierarchy() {
        remoteVideoContainer.backgroundColor = .clear
        remoteVideoContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(remoteVideoContainer)

        groupGridView.isHidden = true
        view.addSubview(groupGridView)

        // 中心 1v1 头像与状态
        centerInfoStack.axis = .vertical
        centerInfoStack.alignment = .center
        centerInfoStack.spacing = 12
        centerInfoStack.translatesAutoresizingMaskIntoConstraints = false

        peerAvatarView.backgroundColor = UIColor(red: 0.15, green: 0.65, blue: 0.48, alpha: 1.0)
        peerAvatarView.layer.cornerRadius = 48
        peerAvatarView.translatesAutoresizingMaskIntoConstraints = false
        peerAvatarLabel.textColor = .white
        peerAvatarLabel.font = .systemFont(ofSize: 36, weight: .semibold)
        peerAvatarLabel.translatesAutoresizingMaskIntoConstraints = false
        peerAvatarView.addSubview(peerAvatarLabel)

        peerNameLabel.textColor = .white
        peerNameLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        peerNameLabel.textAlignment = .center

        statusLabel.textColor = UIColor.white.withAlphaComponent(0.8)
        statusLabel.font = .systemFont(ofSize: 15, weight: .regular)
        statusLabel.textAlignment = .center

        centerInfoStack.addArrangedSubview(peerAvatarView)
        centerInfoStack.addArrangedSubview(peerNameLabel)
        centerInfoStack.addArrangedSubview(statusLabel)
        view.addSubview(centerInfoStack)

        // 本地画中画小窗（支持拖拽）
        localPipContainer.backgroundColor = UIColor(white: 0.16, alpha: 1.0)
        localPipContainer.layer.cornerRadius = 12
        localPipContainer.layer.borderWidth = 1
        localPipContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        localPipContainer.clipsToBounds = true
        localPipContainer.isHidden = true
        localPipContainer.frame = CGRect(x: UIScreen.main.bounds.width - 124, y: 110, width: 108, height: 156)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePipPan(_:)))
        localPipContainer.addGestureRecognizer(pan)
        view.addSubview(localPipContainer)

        // 顶部栏
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        minimizeButton.setImage(UIImage(systemName: "arrow.down.right.and.arrow.up.left"), for: .normal)
        minimizeButton.tintColor = .white
        minimizeButton.accessibilityLabel = "最小化通话"
        minimizeButton.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(minimizeButton)

        topTimerLabel.textColor = .white
        topTimerLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        topTimerLabel.textAlignment = .center
        topTimerLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topTimerLabel)

        inviteMoreButton.setImage(UIImage(systemName: "person.badge.plus"), for: .normal)
        inviteMoreButton.tintColor = .white
        inviteMoreButton.accessibilityLabel = "邀请更多成员"
        inviteMoreButton.isHidden = true
        inviteMoreButton.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(inviteMoreButton)

        // 弱网重连提示横幅
        weakNetworkBanner.text = "当前网络不稳定，正在尝试重连..."
        weakNetworkBanner.textColor = .white
        weakNetworkBanner.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.9)
        weakNetworkBanner.font = .systemFont(ofSize: 13, weight: .medium)
        weakNetworkBanner.textAlignment = .center
        weakNetworkBanner.layer.cornerRadius = 14
        weakNetworkBanner.clipsToBounds = true
        weakNetworkBanner.isHidden = true
        weakNetworkBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(weakNetworkBanner)

        // 底部功能控制栏
        controlsStack.axis = .horizontal
        controlsStack.distribution = .equalSpacing
        controlsStack.alignment = .center
        controlsStack.spacing = 20
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.addArrangedSubview(muteButton)
        controlsStack.addArrangedSubview(speakerButton)
        controlsStack.addArrangedSubview(videoButton)
        controlsStack.addArrangedSubview(switchCameraButton)
        view.addSubview(controlsStack)

        // 主操作按钮栏（拒绝/接听 或 挂断/离开）
        primaryActionStack.axis = .horizontal
        primaryActionStack.distribution = .equalCentering
        primaryActionStack.alignment = .center
        primaryActionStack.spacing = 72
        primaryActionStack.translatesAutoresizingMaskIntoConstraints = false
        primaryActionStack.addArrangedSubview(rejectButton)
        primaryActionStack.addArrangedSubview(hangupButton)
        primaryActionStack.addArrangedSubview(acceptButton)
        view.addSubview(primaryActionStack)

        NSLayoutConstraint.activate([
            remoteVideoContainer.topAnchor.constraint(equalTo: view.topAnchor),
            remoteVideoContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            remoteVideoContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            remoteVideoContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            topBar.heightAnchor.constraint(equalToConstant: 44),

            minimizeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            minimizeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            minimizeButton.widthAnchor.constraint(equalToConstant: 40),
            minimizeButton.heightAnchor.constraint(equalToConstant: 40),

            topTimerLabel.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            topTimerLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            inviteMoreButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            inviteMoreButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            inviteMoreButton.widthAnchor.constraint(equalToConstant: 40),
            inviteMoreButton.heightAnchor.constraint(equalToConstant: 40),

            weakNetworkBanner.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 8),
            weakNetworkBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            weakNetworkBanner.widthAnchor.constraint(greaterThanOrEqualToConstant: 230),
            weakNetworkBanner.heightAnchor.constraint(equalToConstant: 28),

            peerAvatarView.widthAnchor.constraint(equalToConstant: 96),
            peerAvatarView.heightAnchor.constraint(equalToConstant: 96),
            peerAvatarLabel.centerXAnchor.constraint(equalTo: peerAvatarView.centerXAnchor),
            peerAvatarLabel.centerYAnchor.constraint(equalTo: peerAvatarView.centerYAnchor),

            centerInfoStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            centerInfoStack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -80),
            centerInfoStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            centerInfoStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),

            groupGridView.topAnchor.constraint(equalTo: weakNetworkBanner.bottomAnchor, constant: 8),
            groupGridView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            groupGridView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            groupGridView.bottomAnchor.constraint(equalTo: controlsStack.topAnchor, constant: -16),

            primaryActionStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            primaryActionStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            controlsStack.bottomAnchor.constraint(equalTo: primaryActionStack.topAnchor, constant: -26),
            controlsStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
    }

    private func setupActions() {
        minimizeButton.addTarget(self, action: #selector(didTapMinimize), for: .touchUpInside)
        inviteMoreButton.addTarget(self, action: #selector(didTapInviteMore), for: .touchUpInside)
        muteButton.onTap = { [weak self] in self?.manager.toggleMuteAudio() }
        speakerButton.onTap = { [weak self] in self?.manager.toggleSpeakerphone() }
        videoButton.onTap = { [weak self] in self?.manager.toggleVideo() }
        switchCameraButton.onTap = { [weak self] in self?.manager.switchCamera() }

        acceptButton.onTap = { [weak self] in
            guard let self, let callId = self.manager.activeCall?.callId else { return }
            Task { @MainActor in
                _ = try? await self.manager.acceptCall(callId: callId)
            }
        }
        rejectButton.onTap = { [weak self] in
            guard let self, let callId = self.manager.activeCall?.callId else { return }
            Task { @MainActor in
                _ = try? await self.manager.rejectCall(callId: callId)
            }
        }
        hangupButton.onTap = { [weak self] in
            guard let self, let call = self.manager.activeCall else { return }
            Task { @MainActor in
                if call.callType == .single && (call.status == .inviting || call.status == .ringing) {
                    _ = try? await self.manager.cancelCall(callId: call.callId)
                } else {
                    _ = try? await self.manager.hangupCall(callId: call.callId)
                }
            }
        }
    }

    // MARK: - 状态刷新

    /// 根据 EMCallManager 当前快照刷新全部 UI 元素
    public func refreshUI() {
        guard let call = manager.activeCall else { return }
        let me = manager.currentUserId ?? ""
        let myParticipant = call.participant(for: me)
        let isIncomingPending = (myParticipant?.status == .invited || myParticipant?.status == .ringing)
            && call.initiatorId != me
        let isVideo = (call.mediaType == .video)
        let isGroup = (call.callType == .group)

        // 顶部栏与弱网提示
        weakNetworkBanner.isHidden = !manager.isReconnecting
        inviteMoreButton.isHidden = !(isGroup && !isIncomingPending)

        // 群组多人宫格 vs 1v1 视图切换
        if isGroup {
            remoteVideoContainer.isHidden = true
            localPipContainer.isHidden = true
            centerInfoStack.isHidden = !isIncomingPending
            groupGridView.isHidden = isIncomingPending
            participantsCache = call.participants
            groupGridView.reloadData()

            if isIncomingPending {
                let initiatorName = manager.displayName(for: call.initiatorId)
                peerAvatarLabel.text = String(initiatorName.prefix(1)).uppercased()
                peerNameLabel.text = initiatorName
                statusLabel.text = "邀请你加入群\(call.mediaType.displayName)..."
            }
        } else {
            groupGridView.isHidden = true
            let peerId = call.peerUserId(currentUserId: me) ?? call.initiatorId
            let peerName = manager.displayName(for: peerId)
            peerAvatarLabel.text = String(peerName.prefix(1)).uppercased()
            peerNameLabel.text = peerName

            let showVideoViews = isVideo && (call.status == .connected || call.status == .reconnecting || !isIncomingPending)
            remoteVideoContainer.isHidden = !showVideoViews
            localPipContainer.isHidden = !(isVideo && manager.isVideoEnabled && !isIncomingPending)
            centerInfoStack.isHidden = (isVideo && call.status == .connected)

            if isVideo && !isIncomingPending {
                manager.rtcEngine.setupLocalVideo(in: localPipContainer)
                if let peer = call.participants.first(where: { $0.userId != me }), peer.rtcUid > 0 {
                    let uid = UInt(peer.rtcUid)
                    if lastBoundRemoteUid != uid {
                        lastBoundRemoteUid = uid
                        manager.rtcEngine.setupRemoteVideo(uid: uid, in: remoteVideoContainer)
                    }
                }
            }

            switch call.status {
            case .inviting:
                statusLabel.text = isIncomingPending ? "邀请你进行\(call.mediaType.displayName)..." : "正在呼叫..."
            case .ringing:
                statusLabel.text = isIncomingPending ? "来电振铃中..." : "正在等待对方接听..."
            case .connected:
                statusLabel.text = formattedDuration(for: call)
            case .reconnecting:
                statusLabel.text = "网络重连中..."
            case .active:
                statusLabel.text = "通话中"
            default:
                statusLabel.text = "通话已结束"
            }
        }

        // 底部按钮态
        acceptButton.isHidden = !isIncomingPending
        rejectButton.isHidden = !isIncomingPending
        hangupButton.isHidden = isIncomingPending
        hangupButton.setTitle(isGroup ? "离开" : (call.status == .inviting || call.status == .ringing ? "取消" : "挂断"))

        controlsStack.isHidden = isIncomingPending
        videoButton.isHidden = !isVideo
        switchCameraButton.isHidden = !(isVideo && manager.isVideoEnabled)

        muteButton.setSelected(manager.isAudioMuted)
        speakerButton.setSelected(manager.isSpeakerphoneEnabled)
        videoButton.setSelected(!manager.isVideoEnabled)

        updateTimerText()
    }

    // MARK: - 交互事件

    @objc private func didTapMinimize() {
        manager.minimizeCallUI()
    }

    @objc private func didTapInviteMore() {
        manager.requestInviteMore(from: self)
    }

    @objc private func handlePipPan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view)
        var center = CGPoint(
            x: localPipContainer.center.x + translation.x,
            y: localPipContainer.center.y + translation.y
        )
        let halfW = localPipContainer.bounds.width / 2 + 12
        let halfH = localPipContainer.bounds.height / 2 + view.safeAreaInsets.top + 56
        center.x = min(max(center.x, halfW), view.bounds.width - halfW)
        center.y = min(max(center.y, halfH), view.bounds.height - 160)
        localPipContainer.center = center
        gesture.setTranslation(.zero, in: view)
    }

    // MARK: - 实时计时器

    private func startDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateTimerText()
            }
        }
    }

    private func updateTimerText() {
        guard let call = manager.activeCall else {
            topTimerLabel.text = ""
            return
        }
        if call.status == .connected || call.status == .active || call.status == .reconnecting {
            let text = formattedDuration(for: call)
            topTimerLabel.text = text
            if call.callType == .single && call.status == .connected {
                statusLabel.text = text
            }
        } else {
            topTimerLabel.text = call.mediaType.displayName
        }
    }

    private func formattedDuration(for call: EMCallSnapshot) -> String {
        let sec: Int
        if let connectedAt = call.connectedAt, connectedAt > 0 {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            sec = max(call.durationSec, Int(max(0, nowMs - connectedAt) / 1000))
        } else {
            sec = max(0, call.durationSec)
        }
        return String(format: "%02d:%02d", sec / 60, sec % 60)
    }
}

// MARK: - EMCallManagerListener

extension EMCallViewController: EMCallManagerListener {
    public func callManager(_ manager: EMCallManager, didUpdateActiveCall call: EMCallSnapshot?) {
        refreshUI()
    }

    public func callManagerDidUpdateMediaState(_ manager: EMCallManager) {
        refreshUI()
    }
}

// MARK: - 群组宫格 UICollectionViewDataSource & DelegateFlowLayout

extension EMCallViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        participantsCache.count
    }

    public func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: GroupParticipantCell.reuseId,
            for: indexPath
        ) as! GroupParticipantCell
        let item = participantsCache[indexPath.item]
        let name = manager.displayName(for: item.userId)
        let isVideo = manager.activeCall?.mediaType == .video
        cell.configure(participant: item, displayName: name, isVideoCall: isVideo)
        if isVideo && item.status.isInRoom {
            if item.userId == manager.currentUserId {
                manager.rtcEngine.setupLocalVideo(in: cell.videoContainer)
            } else if item.rtcUid > 0 {
                manager.rtcEngine.setupRemoteVideo(uid: UInt(item.rtcUid), in: cell.videoContainer)
            }
        }
        return cell
    }

    public func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let count = max(1, participantsCache.count)
        let columns: CGFloat = count <= 4 ? 2 : 3
        let totalSpacing = 24 + (columns - 1) * 8
        let width = floor((collectionView.bounds.width - totalSpacing) / columns)
        let height = count <= 2 ? width * 1.25 : width
        return CGSize(width: max(80, width), height: max(80, height))
    }
}

// MARK: - 内部子组件：圆形控制按钮与群聊成员宫格 Cell

private final class CallCircleActionButton: UIView {
    var onTap: (() -> Void)?
    private let circleButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let baseTint: UIColor?

    init(title: String, systemIcon: String, tint: UIColor? = nil) {
        self.baseTint = tint
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        circleButton.setImage(UIImage(systemName: systemIcon), for: .normal)
        circleButton.tintColor = .white
        circleButton.backgroundColor = tint ?? UIColor.white.withAlphaComponent(0.18)
        circleButton.layer.cornerRadius = 30
        circleButton.translatesAutoresizingMaskIntoConstraints = false
        circleButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        titleLabel.text = title
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.88)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(circleButton)
        addSubview(titleLabel)
        NSLayoutConstraint.activate([
            circleButton.topAnchor.constraint(equalTo: topAnchor),
            circleButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            circleButton.widthAnchor.constraint(equalToConstant: 60),
            circleButton.heightAnchor.constraint(equalToConstant: 60),

            titleLabel.topAnchor.constraint(equalTo: circleButton.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func setTitle(_ text: String) {
        titleLabel.text = text
    }

    func setSelected(_ selected: Bool) {
        guard baseTint == nil else { return }
        circleButton.backgroundColor = selected ? .white : UIColor.white.withAlphaComponent(0.18)
        circleButton.tintColor = selected ? .black : .white
    }

    @objc private func handleTap() {
        onTap?()
    }
}

private final class GroupParticipantCell: UICollectionViewCell {
    static let reuseId = "EMCallGroupParticipantCell"

    let videoContainer = UIView()
    private let avatarBadge = UILabel()
    private let nameLabel = UILabel()
    private let stateBadge = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = UIColor(white: 0.16, alpha: 1.0)
        contentView.layer.cornerRadius = 12
        contentView.clipsToBounds = true

        videoContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(videoContainer)

        avatarBadge.backgroundColor = UIColor(red: 0.15, green: 0.65, blue: 0.48, alpha: 1.0)
        avatarBadge.textColor = .white
        avatarBadge.font = .systemFont(ofSize: 24, weight: .semibold)
        avatarBadge.textAlignment = .center
        avatarBadge.layer.cornerRadius = 28
        avatarBadge.clipsToBounds = true
        avatarBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatarBadge)

        nameLabel.textColor = .white
        nameLabel.font = .systemFont(ofSize: 12, weight: .medium)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        stateBadge.textColor = .white
        stateBadge.font = .systemFont(ofSize: 10, weight: .semibold)
        stateBadge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        stateBadge.layer.cornerRadius = 8
        stateBadge.clipsToBounds = true
        stateBadge.textAlignment = .center
        stateBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stateBadge)

        NSLayoutConstraint.activate([
            videoContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            videoContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            videoContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            videoContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            avatarBadge.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            avatarBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: -8),
            avatarBadge.widthAnchor.constraint(equalToConstant: 56),
            avatarBadge.heightAnchor.constraint(equalToConstant: 56),

            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            nameLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -8),

            stateBadge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stateBadge.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            stateBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            stateBadge.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func configure(participant: EMCallParticipantSnapshot, displayName: String, isVideoCall: Bool) {
        avatarBadge.text = String(displayName.prefix(1)).uppercased()
        avatarBadge.isHidden = isVideoCall && participant.status == .joined
        nameLabel.text = displayName
        stateBadge.text = " \(participant.status.displayLabel) "
        stateBadge.backgroundColor = participant.status == .reconnecting
            ? UIColor.systemOrange.withAlphaComponent(0.85)
            : UIColor.black.withAlphaComponent(0.55)
    }
}
