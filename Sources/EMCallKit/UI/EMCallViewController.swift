import UIKit

/// 独立通话全屏控制器（纯 UIKit 实现）：
/// - 支持呼出等待、来电振铃、1v1 语音/视频（真实头像+昵称、远端画面+可拖拽画中画小窗、弱网重连提示、静音/免提/摄像头/翻转/最小化）；
/// - 支持群组多人自适应宫格（真实头像+中文昵称、通话中/振铃中状态角标、右上角「+ 拉人」、底部独立「离开」按钮）。
@MainActor
public final class EMCallViewController: UIViewController {
    private let manager: EMCallManager

    // MARK: - 背景渐变层

    /// 深青墨蓝渐变背景层，避免通话页纯黑单调
    private let backgroundGradientLayer = CAGradientLayer()

    // MARK: - 1v1 视觉元素

    /// 远端全屏视频容器（1v1 视频通话时展示）
    private let remoteVideoContainer = UIView()
    /// 远端视频画面的背景氛围渐变层
    private let remoteAmbientGradientLayer = CAGradientLayer()
    /// 1v1 视频接通态左上角对方信息胶囊（真实头像 + 中文昵称 + 通话态）
    private let peerVideoInfoPill = UIView()
    private let peerPillAvatarView = EMCallAvatarView()
    private let peerPillNameLabel = UILabel()
    private let peerPillSubLabel = UILabel()

    /// 本地画中画可拖拽小窗（1v1 视频通话时展示）
    private let localPipContainer = UIView()
    /// 本地画中画内的本地头像占位（未链接 AgoraRtcKit 或摄像头关闭时展示）
    private let localPipAvatarView = EMCallAvatarView()
    /// 本地画中画内的视频流承接容器
    private let localPipVideoView = UIView()
    /// 标记是否已完成首次画中画安全区定位（用户拖拽后不再覆盖位置）
    private var hasPositionedLocalPip = false

    /// 语音/等待态/视频占位中心信息栈（大号真实头像 + 中文昵称 + 状态/时长）
    private let centerInfoStack = UIStackView()
    private let peerAvatarRing = UIView()
    private let peerAvatarView = EMCallAvatarView()
    private let peerNameLabel = UILabel()
    private let statusLabel = UILabel()

    // MARK: - 群组多人宫格元素

    private lazy var groupGridView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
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
    private let topTimerPill = UIView()
    private let topTimerDot = UIView()
    private let topTimerLabel = UILabel()
    private let inviteMoreButton = UIButton(type: .system)
    private let weakNetworkBanner = UILabel()

    // MARK: - 底部控制区

    /// 通话中 / 呼出态控制栏（静音、免提、摄像头、翻转镜头）
    private let controlsStack = UIStackView()
    private let muteButton = CallCircleActionButton(title: "静音", systemIcon: "mic.slash.fill")
    private let speakerButton = CallCircleActionButton(title: "免提", systemIcon: "speaker.wave.2.fill")
    private let videoButton = CallCircleActionButton(title: "摄像头", systemIcon: "video.fill")
    private let switchCameraButton = CallCircleActionButton(title: "翻转", systemIcon: "camera.rotate.fill")

    /// 主操作按钮行（挂断 / 取消 / 离开 或 拒绝 + 接听）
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

    public override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.06, green: 0.10, blue: 0.12, alpha: 1.0)
        setupBackgroundGradient()
        setupHierarchy()
        setupActions()
        manager.addListener(self)
        startDurationTimer()
        refreshUI()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backgroundGradientLayer.frame = view.bounds
        remoteAmbientGradientLayer.frame = remoteVideoContainer.bounds
        // 首次布局完成后将本地画中画小窗稳妥放置在安全区右上角（避开顶部栏）
        if !hasPositionedLocalPip && view.bounds.width > 0 {
            hasPositionedLocalPip = true
            let pipWidth: CGFloat = 108
            let pipHeight: CGFloat = 152
            let topY = view.safeAreaInsets.top + 64
            let leftX = view.bounds.width - pipWidth - 16
            localPipContainer.frame = CGRect(x: leftX, y: topY, width: pipWidth, height: pipHeight)
        }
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

    private func setupBackgroundGradient() {
        // 深翡翠夜色渐变底色，与 EMKit 翡翠绿品牌色一脉相承
        backgroundGradientLayer.colors = [
            UIColor(red: 0.05, green: 0.14, blue: 0.15, alpha: 1.0).cgColor,
            UIColor(red: 0.07, green: 0.10, blue: 0.14, alpha: 1.0).cgColor,
            UIColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 1.0).cgColor,
        ]
        backgroundGradientLayer.locations = [0.0, 0.55, 1.0]
        backgroundGradientLayer.startPoint = CGPoint(x: 0.2, y: 0.0)
        backgroundGradientLayer.endPoint = CGPoint(x: 0.8, y: 1.0)
        view.layer.insertSublayer(backgroundGradientLayer, at: 0)
    }

    private func setupHierarchy() {
        // 远端视频容器（铺满全屏，底带深青氛围渐变）
        remoteVideoContainer.backgroundColor = .clear
        remoteVideoContainer.translatesAutoresizingMaskIntoConstraints = false
        remoteAmbientGradientLayer.colors = [
            UIColor(red: 0.06, green: 0.20, blue: 0.20, alpha: 1.0).cgColor,
            UIColor(red: 0.08, green: 0.13, blue: 0.18, alpha: 1.0).cgColor,
            UIColor(red: 0.04, green: 0.07, blue: 0.10, alpha: 1.0).cgColor,
        ]
        remoteAmbientGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        remoteAmbientGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        remoteVideoContainer.layer.addSublayer(remoteAmbientGradientLayer)
        view.addSubview(remoteVideoContainer)

        // 群组多人宫格
        groupGridView.isHidden = true
        view.addSubview(groupGridView)

        // 中心 1v1 头像与状态信息栈
        centerInfoStack.axis = .vertical
        centerInfoStack.alignment = .center
        centerInfoStack.spacing = 12
        centerInfoStack.translatesAutoresizingMaskIntoConstraints = false

        peerAvatarRing.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        peerAvatarRing.layer.cornerRadius = 56
        peerAvatarRing.layer.borderWidth = 1.5
        peerAvatarRing.layer.borderColor = UIColor(red: 0.15, green: 0.72, blue: 0.56, alpha: 0.55).cgColor
        peerAvatarRing.translatesAutoresizingMaskIntoConstraints = false

        peerAvatarView.translatesAutoresizingMaskIntoConstraints = false
        peerAvatarRing.addSubview(peerAvatarView)

        peerNameLabel.textColor = .white
        peerNameLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        peerNameLabel.textAlignment = .center

        statusLabel.textColor = UIColor.white.withAlphaComponent(0.82)
        statusLabel.font = .systemFont(ofSize: 15, weight: .regular)
        statusLabel.textAlignment = .center

        centerInfoStack.addArrangedSubview(peerAvatarRing)
        centerInfoStack.addArrangedSubview(peerNameLabel)
        centerInfoStack.addArrangedSubview(statusLabel)
        view.addSubview(centerInfoStack)

        // 1v1 视频接通态左上角对方信息胶囊（展示对方真实头像 + 中文昵称 + 状态）
        peerVideoInfoPill.backgroundColor = UIColor.black.withAlphaComponent(0.36)
        peerVideoInfoPill.layer.cornerRadius = 24
        peerVideoInfoPill.layer.borderWidth = 0.8
        peerVideoInfoPill.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        peerVideoInfoPill.isHidden = true
        peerVideoInfoPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(peerVideoInfoPill)

        peerPillAvatarView.translatesAutoresizingMaskIntoConstraints = false
        peerVideoInfoPill.addSubview(peerPillAvatarView)

        peerPillNameLabel.textColor = .white
        peerPillNameLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        peerPillNameLabel.lineBreakMode = .byTruncatingTail
        peerPillNameLabel.translatesAutoresizingMaskIntoConstraints = false
        peerVideoInfoPill.addSubview(peerPillNameLabel)

        peerPillSubLabel.textColor = UIColor(red: 0.45, green: 0.92, blue: 0.72, alpha: 1.0)
        peerPillSubLabel.font = .systemFont(ofSize: 11, weight: .medium)
        peerPillSubLabel.translatesAutoresizingMaskIntoConstraints = false
        peerVideoInfoPill.addSubview(peerPillSubLabel)

        // 本地画中画小窗（支持拖拽，内置己方真实头像占位 + 视频流承接层）
        localPipContainer.backgroundColor = UIColor(red: 0.11, green: 0.17, blue: 0.21, alpha: 1.0)
        localPipContainer.layer.cornerRadius = 14
        localPipContainer.layer.borderWidth = 1.2
        localPipContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        localPipContainer.clipsToBounds = true
        localPipContainer.isHidden = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePipPan(_:)))
        localPipContainer.addGestureRecognizer(pan)
        view.addSubview(localPipContainer)

        localPipAvatarView.translatesAutoresizingMaskIntoConstraints = false
        localPipContainer.addSubview(localPipAvatarView)

        localPipVideoView.backgroundColor = .clear
        localPipVideoView.translatesAutoresizingMaskIntoConstraints = false
        localPipContainer.addSubview(localPipVideoView)

        // 顶部栏（安全区下方，包含最小化、居中计时胶囊、群组「+ 拉人」）
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        minimizeButton.setImage(UIImage(systemName: "arrow.down.right.and.arrow.up.left"), for: .normal)
        minimizeButton.tintColor = .white
        minimizeButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        minimizeButton.layer.cornerRadius = 20
        minimizeButton.accessibilityLabel = "最小化通话"
        minimizeButton.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(minimizeButton)

        topTimerPill.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        topTimerPill.layer.cornerRadius = 15
        topTimerPill.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topTimerPill)

        topTimerDot.backgroundColor = UIColor(red: 0.18, green: 0.82, blue: 0.56, alpha: 1.0)
        topTimerDot.layer.cornerRadius = 3.5
        topTimerDot.translatesAutoresizingMaskIntoConstraints = false
        topTimerPill.addSubview(topTimerDot)

        topTimerLabel.textColor = .white
        topTimerLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        topTimerLabel.textAlignment = .center
        topTimerLabel.translatesAutoresizingMaskIntoConstraints = false
        topTimerPill.addSubview(topTimerLabel)

        inviteMoreButton.setImage(UIImage(systemName: "plus"), for: .normal)
        inviteMoreButton.setTitle(" 拉人", for: .normal)
        inviteMoreButton.tintColor = .white
        inviteMoreButton.setTitleColor(.white, for: .normal)
        inviteMoreButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        inviteMoreButton.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        inviteMoreButton.layer.cornerRadius = 16
        inviteMoreButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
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

        // 底部功能控制栏（静音、免提、摄像头、翻转）
        controlsStack.axis = .horizontal
        controlsStack.distribution = .equalSpacing
        controlsStack.alignment = .center
        controlsStack.spacing = 18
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

            topTimerPill.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            topTimerPill.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            topTimerPill.heightAnchor.constraint(equalToConstant: 30),

            topTimerDot.leadingAnchor.constraint(equalTo: topTimerPill.leadingAnchor, constant: 12),
            topTimerDot.centerYAnchor.constraint(equalTo: topTimerPill.centerYAnchor),
            topTimerDot.widthAnchor.constraint(equalToConstant: 7),
            topTimerDot.heightAnchor.constraint(equalToConstant: 7),

            topTimerLabel.leadingAnchor.constraint(equalTo: topTimerDot.trailingAnchor, constant: 6),
            topTimerLabel.trailingAnchor.constraint(equalTo: topTimerPill.trailingAnchor, constant: -12),
            topTimerLabel.centerYAnchor.constraint(equalTo: topTimerPill.centerYAnchor),

            inviteMoreButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            inviteMoreButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            inviteMoreButton.heightAnchor.constraint(equalToConstant: 32),

            peerVideoInfoPill.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),
            peerVideoInfoPill.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            peerVideoInfoPill.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -140),
            peerVideoInfoPill.heightAnchor.constraint(equalToConstant: 48),

            peerPillAvatarView.leadingAnchor.constraint(equalTo: peerVideoInfoPill.leadingAnchor, constant: 6),
            peerPillAvatarView.centerYAnchor.constraint(equalTo: peerVideoInfoPill.centerYAnchor),
            peerPillAvatarView.widthAnchor.constraint(equalToConstant: 36),
            peerPillAvatarView.heightAnchor.constraint(equalToConstant: 36),

            peerPillNameLabel.topAnchor.constraint(equalTo: peerVideoInfoPill.topAnchor, constant: 7),
            peerPillNameLabel.leadingAnchor.constraint(equalTo: peerPillAvatarView.trailingAnchor, constant: 8),
            peerPillNameLabel.trailingAnchor.constraint(equalTo: peerVideoInfoPill.trailingAnchor, constant: -14),

            peerPillSubLabel.topAnchor.constraint(equalTo: peerPillNameLabel.bottomAnchor, constant: 1),
            peerPillSubLabel.leadingAnchor.constraint(equalTo: peerPillNameLabel.leadingAnchor),
            peerPillSubLabel.trailingAnchor.constraint(equalTo: peerPillNameLabel.trailingAnchor),

            localPipAvatarView.centerXAnchor.constraint(equalTo: localPipContainer.centerXAnchor),
            localPipAvatarView.centerYAnchor.constraint(equalTo: localPipContainer.centerYAnchor, constant: -8),
            localPipAvatarView.widthAnchor.constraint(equalToConstant: 52),
            localPipAvatarView.heightAnchor.constraint(equalToConstant: 52),

            localPipVideoView.topAnchor.constraint(equalTo: localPipContainer.topAnchor),
            localPipVideoView.bottomAnchor.constraint(equalTo: localPipContainer.bottomAnchor),
            localPipVideoView.leadingAnchor.constraint(equalTo: localPipContainer.leadingAnchor),
            localPipVideoView.trailingAnchor.constraint(equalTo: localPipContainer.trailingAnchor),

            weakNetworkBanner.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 8),
            weakNetworkBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            weakNetworkBanner.widthAnchor.constraint(greaterThanOrEqualToConstant: 230),
            weakNetworkBanner.heightAnchor.constraint(equalToConstant: 28),

            peerAvatarRing.widthAnchor.constraint(equalToConstant: 112),
            peerAvatarRing.heightAnchor.constraint(equalToConstant: 112),
            peerAvatarView.centerXAnchor.constraint(equalTo: peerAvatarRing.centerXAnchor),
            peerAvatarView.centerYAnchor.constraint(equalTo: peerAvatarRing.centerYAnchor),
            peerAvatarView.widthAnchor.constraint(equalToConstant: 100),
            peerAvatarView.heightAnchor.constraint(equalToConstant: 100),

            centerInfoStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            centerInfoStack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -54),
            centerInfoStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            centerInfoStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),

            groupGridView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),
            groupGridView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            groupGridView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            groupGridView.bottomAnchor.constraint(equalTo: controlsStack.topAnchor, constant: -16),

            primaryActionStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            primaryActionStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            controlsStack.bottomAnchor.constraint(equalTo: primaryActionStack.topAnchor, constant: -24),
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
            peerVideoInfoPill.isHidden = true
            centerInfoStack.isHidden = !isIncomingPending
            groupGridView.isHidden = isIncomingPending
            participantsCache = call.participants
            groupGridView.reloadData()

            if isIncomingPending {
                let initiatorName = manager.displayName(for: call.initiatorId)
                let initiatorAvatar = manager.avatarUrl(for: call.initiatorId)
                peerAvatarView.configure(
                    name: initiatorName,
                    seed: call.initiatorId,
                    avatarUrl: initiatorAvatar,
                    cornerRadius: 50,
                    fontSize: 36
                )
                peerNameLabel.text = initiatorName
                statusLabel.text = "邀请你加入群\(call.mediaType.displayName)..."
            }
        } else {
            groupGridView.isHidden = true
            let peerId = call.peerUserId(currentUserId: me) ?? call.initiatorId
            let peerName = manager.displayName(for: peerId)
            let peerAvatar = manager.avatarUrl(for: peerId)

            peerAvatarView.configure(
                name: peerName,
                seed: peerId,
                avatarUrl: peerAvatar,
                cornerRadius: 50,
                fontSize: 36
            )
            peerNameLabel.text = peerName

            let showVideoViews = isVideo && (call.status == .connected || call.status == .reconnecting || !isIncomingPending)
            remoteVideoContainer.isHidden = !showVideoViews
            localPipContainer.isHidden = !(isVideo && manager.isVideoEnabled && !isIncomingPending)

            // 1v1 视频接通态左上角始终展示对方真实头像与中文昵称胶囊
            let showVideoInfoPill = isVideo && (call.status == .connected || call.status == .reconnecting)
            peerVideoInfoPill.isHidden = !showVideoInfoPill
            if showVideoInfoPill {
                peerPillAvatarView.configure(
                    name: peerName,
                    seed: peerId,
                    avatarUrl: peerAvatar,
                    cornerRadius: 18,
                    fontSize: 15
                )
                peerPillNameLabel.text = peerName
                peerPillSubLabel.text = call.status == .reconnecting ? "网络重连中" : "高清视频通话中"
            }

            // 未链接 AgoraRtcKit 时（如纯信令/模拟器环境）保留中央人物真实头像，避免全黑背景
            #if canImport(AgoraRtcKit)
            centerInfoStack.isHidden = (isVideo && call.status == .connected)
            #else
            centerInfoStack.isHidden = false
            #endif

            // 刷新画中画小窗中的己方真实头像占位
            let myName = manager.displayName(for: me.isEmpty ? "我" : me)
            let myAvatar = manager.avatarUrl(for: me)
            localPipAvatarView.configure(
                name: myName,
                seed: me,
                avatarUrl: myAvatar,
                cornerRadius: 26,
                fontSize: 20
            )

            if isVideo && !isIncomingPending {
                manager.rtcEngine.setupLocalVideo(in: localPipVideoView)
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
        center.y = min(max(center.y, halfH), view.bounds.height - 180)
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
            topTimerDot.isHidden = true
            return
        }
        if call.status == .connected || call.status == .active || call.status == .reconnecting {
            let text = formattedDuration(for: call)
            topTimerLabel.text = text
            topTimerDot.isHidden = false
            topTimerDot.backgroundColor = call.status == .reconnecting
                ? .systemOrange
                : UIColor(red: 0.18, green: 0.82, blue: 0.56, alpha: 1.0)
            if call.callType == .single && call.status == .connected {
                statusLabel.text = text
            }
        } else {
            topTimerLabel.text = call.mediaType.displayName
            topTimerDot.isHidden = true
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
        let avatarUrl = manager.avatarUrl(for: item.userId)
        let isVideo = manager.activeCall?.mediaType == .video
        cell.configure(
            participant: item,
            displayName: name,
            avatarUrl: avatarUrl,
            isSelf: item.userId == manager.currentUserId,
            isVideoCall: isVideo
        )
        #if canImport(AgoraRtcKit)
        if isVideo && item.status.isInRoom {
            if item.userId == manager.currentUserId {
                manager.rtcEngine.setupLocalVideo(in: cell.videoContainer)
            } else if item.rtcUid > 0 {
                manager.rtcEngine.setupRemoteVideo(uid: UInt(item.rtcUid), in: cell.videoContainer)
            }
        }
        #endif
        return cell
    }

    public func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let count = max(1, participantsCache.count)
        let columns: CGFloat = count <= 4 ? 2 : 3
        let totalSpacing = 28 + (columns - 1) * 10
        let width = floor((collectionView.bounds.width - totalSpacing) / columns)
        let height = count <= 2 ? width * 1.25 : width * 1.08
        return CGSize(width: max(80, width), height: max(80, height))
    }
}

// MARK: - 内部图片缓存与真实头像视图（零外部依赖）

/// 轻量级内存图片缓存，供 EMCallKit 异步加载远端与本地头像图片
@MainActor
private final class EMCallImageCache {
    static let shared = EMCallImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
    }

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func load(urlString: String?) async -> UIImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if let cached = image(for: urlString) { return cached }
        // 兼容直接传入本地文件路径
        if urlString.hasPrefix("/"), FileManager.default.fileExists(atPath: urlString) {
            if let img = UIImage(contentsOfFile: urlString) {
                cache.setObject(img, forKey: urlString as NSString)
                return img
            }
        }
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let img = UIImage(data: data) {
                cache.setObject(img, forKey: urlString as NSString)
                return img
            }
        } catch {
            return nil
        }
        return nil
    }
}

/// 通话头像视图：优先展示真实头像图片，未设置或加载失败时优雅回退设计稿四色圆底首字占位
@MainActor
private final class EMCallAvatarView: UIView {
    private let initialsLabel = UILabel()
    private let imageView = UIImageView()
    private var currentUrl: String?

    private static let palette: [UIColor] = [
        UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1),
        UIColor(red: 74 / 255.0, green: 91 / 255.0, blue: 181 / 255.0, alpha: 1),
        UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1),
        UIColor(red: 194 / 255.0, green: 72 / 255.0, blue: 106 / 255.0, alpha: 1),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true

        initialsLabel.textColor = .white
        initialsLabel.textAlignment = .center
        initialsLabel.translatesAutoresizingMaskIntoConstraints = false

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isHidden = true
        imageView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(initialsLabel)
        addSubview(imageView)

        NSLayoutConstraint.activate([
            initialsLabel.topAnchor.constraint(equalTo: topAnchor),
            initialsLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
            initialsLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            initialsLabel.trailingAnchor.constraint(equalTo: trailingAnchor),

            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(
        name: String,
        seed: String? = nil,
        avatarUrl: String? = nil,
        cornerRadius: CGFloat,
        fontSize: CGFloat
    ) {
        layer.cornerRadius = cornerRadius
        initialsLabel.font = .systemFont(ofSize: fontSize, weight: .semibold)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        initialsLabel.text = trimmed.isEmpty ? "?" : String(trimmed.prefix(1)).uppercased()

        let hashSeed = (seed ?? name).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        backgroundColor = Self.palette[abs(hashSeed) % Self.palette.count]

        currentUrl = avatarUrl
        imageView.image = nil
        imageView.isHidden = true

        guard let avatarUrl, !avatarUrl.isEmpty else { return }
        if let cached = EMCallImageCache.shared.image(for: avatarUrl) {
            imageView.image = cached
            imageView.isHidden = false
            return
        }
        Task { [weak self] in
            let loaded = await EMCallImageCache.shared.load(urlString: avatarUrl)
            guard let self, self.currentUrl == avatarUrl, let loaded else { return }
            self.imageView.image = loaded
            self.imageView.isHidden = false
        }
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
    private let avatarView = EMCallAvatarView()
    private let namePill = UIView()
    private let nameLabel = UILabel()
    private let statePill = UIView()
    private let stateDot = UIView()
    private let stateLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = UIColor(red: 0.12, green: 0.16, blue: 0.20, alpha: 1.0)
        contentView.layer.cornerRadius = 14
        contentView.layer.borderWidth = 0.8
        contentView.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        contentView.clipsToBounds = true

        videoContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(videoContainer)

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatarView)

        namePill.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        namePill.layer.cornerRadius = 10
        namePill.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(namePill)

        nameLabel.textColor = .white
        nameLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        namePill.addSubview(nameLabel)

        statePill.backgroundColor = UIColor.black.withAlphaComponent(0.50)
        statePill.layer.cornerRadius = 10
        statePill.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statePill)

        stateDot.layer.cornerRadius = 3
        stateDot.translatesAutoresizingMaskIntoConstraints = false
        statePill.addSubview(stateDot)

        stateLabel.textColor = .white
        stateLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        stateLabel.translatesAutoresizingMaskIntoConstraints = false
        statePill.addSubview(stateLabel)

        NSLayoutConstraint.activate([
            videoContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            videoContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            videoContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            videoContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            avatarView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: -6),
            avatarView.widthAnchor.constraint(equalToConstant: 68),
            avatarView.heightAnchor.constraint(equalToConstant: 68),

            namePill.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            namePill.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            namePill.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -8),
            namePill.heightAnchor.constraint(equalToConstant: 22),

            nameLabel.leadingAnchor.constraint(equalTo: namePill.leadingAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(equalTo: namePill.trailingAnchor, constant: -8),
            nameLabel.centerYAnchor.constraint(equalTo: namePill.centerYAnchor),

            statePill.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            statePill.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            statePill.heightAnchor.constraint(equalToConstant: 20),

            stateDot.leadingAnchor.constraint(equalTo: statePill.leadingAnchor, constant: 7),
            stateDot.centerYAnchor.constraint(equalTo: statePill.centerYAnchor),
            stateDot.widthAnchor.constraint(equalToConstant: 6),
            stateDot.heightAnchor.constraint(equalToConstant: 6),

            stateLabel.leadingAnchor.constraint(equalTo: stateDot.trailingAnchor, constant: 4),
            stateLabel.trailingAnchor.constraint(equalTo: statePill.trailingAnchor, constant: -7),
            stateLabel.centerYAnchor.constraint(equalTo: statePill.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func configure(
        participant: EMCallParticipantSnapshot,
        displayName: String,
        avatarUrl: String?,
        isSelf: Bool,
        isVideoCall: Bool
    ) {
        avatarView.configure(
            name: displayName,
            seed: participant.userId,
            avatarUrl: avatarUrl,
            cornerRadius: 34,
            fontSize: 26
        )
        // 链接真实 AgoraRtcKit 且在房时隐藏占位头像让位于实时视频流；未链接或非视频时清晰展示真实头像
        #if canImport(AgoraRtcKit)
        avatarView.isHidden = isVideoCall && participant.status == .joined
        #else
        avatarView.isHidden = false
        #endif

        nameLabel.text = isSelf ? "\(displayName) (我)" : displayName
        stateLabel.text = participant.status.displayLabel

        switch participant.status {
        case .joined:
            stateDot.backgroundColor = UIColor(red: 0.18, green: 0.85, blue: 0.56, alpha: 1.0)
            statePill.backgroundColor = UIColor.black.withAlphaComponent(0.50)
        case .invited, .ringing:
            stateDot.backgroundColor = UIColor(red: 1.0, green: 0.76, blue: 0.24, alpha: 1.0)
            statePill.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        case .reconnecting:
            stateDot.backgroundColor = .white
            statePill.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.88)
        default:
            stateDot.backgroundColor = UIColor.white.withAlphaComponent(0.5)
            statePill.backgroundColor = UIColor.black.withAlphaComponent(0.50)
        }
    }
}
