import UIKit

// MARK: - 通用联系人行单元格

/// 带圆角头像的联系人行单元格（通讯录、搜索结果、发起单聊复用）
@MainActor
final class ContactRowCell: UITableViewCell {
    static let reuseId = "EMKit.ContactRowCell"

    private let avatarView = EMAvatarView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        avatarView.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = .systemFont(ofSize: 15.5, weight: .medium)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        subLabel.font = .systemFont(ofSize: 12)
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(subLabel)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 40),
            avatarView.heightAnchor.constraint(equalToConstant: 40),

            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            nameLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),

            subLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            subLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(title: String, subtitle: String?, avatarUrl: String?, seed: String, theme: EMKitTheme) {
        avatarView.configure(name: title, seed: seed, avatarUrl: avatarUrl, cornerRadius: theme.avatarCornerRadius, fontSize: 15)
        nameLabel.text = title
        nameLabel.textColor = theme.incomingTextColor
        subLabel.text = subtitle
        subLabel.textColor = theme.mutedColor
        backgroundColor = theme.surfaceColor
        contentView.backgroundColor = theme.surfaceColor
    }
}

// MARK: - 通讯录彩色图标入口单元格

/// 通讯录顶部功能入口行（「新的朋友」「我的群聊」）
@MainActor
private final class ContactEntryCell: UITableViewCell {
    private let iconBox = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let badgeLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator

        iconBox.layer.cornerRadius = 11
        iconBox.translatesAutoresizingMaskIntoConstraints = false

        iconView.tintColor = .white
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 15.5, weight: .medium)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 11, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 9.5
        badgeLabel.layer.masksToBounds = true
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(iconBox)
        iconBox.addSubview(iconView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            iconBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            iconBox.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 40),
            iconBox.heightAnchor.constraint(equalToConstant: 40),

            iconView.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            badgeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            badgeLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 19),
            badgeLabel.heightAnchor.constraint(equalToConstant: 19),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(title: String, systemIcon: String, iconBg: UIColor, badgeCount: Int, theme: EMKitTheme) {
        iconBox.backgroundColor = iconBg
        iconView.image = UIImage(systemName: systemIcon)
        titleLabel.text = title
        titleLabel.textColor = theme.incomingTextColor
        badgeLabel.backgroundColor = theme.badgeColor
        if badgeCount > 0 {
            badgeLabel.isHidden = false
            badgeLabel.text = badgeCount > 99 ? " 99+ " : " \(badgeCount) "
        } else {
            badgeLabel.isHidden = true
        }
        backgroundColor = theme.surfaceColor
        contentView.backgroundColor = theme.surfaceColor
    }
}

// MARK: - 右侧自定义竖排字母索引条

/// 通讯录右侧竖排 `A–Z #` 字母索引条：
/// 支持点击与 `UIPanGestureRecognizer` 连续上下滑动定位，当前命中字母以翡翠绿圆底白字高亮。
@MainActor
private final class ContactSectionIndexBar: UIView {
    private let theme: EMKitTheme
    private let letters = ContactIndexHelper.allLetters
    private let stackView = UIStackView()
    private var itemLabels: [UILabel] = []
    private var availableLetters: Set<String> = []
    private var activeLetter: String?
    private var lastPanLetter: String?
    private let feedbackGenerator = UISelectionFeedbackGenerator()

    /// 选中字母回调（letter: 命中的字母，isFromPan: 是否处于连续滑动状态）
    var onSelectLetter: ((String, Bool) -> Void)?
    /// 手势结束回调（用于平滑隐藏居中放大字母气泡）
    var onEndInteraction: (() -> Void)?

    init(theme: EMKitTheme) {
        self.theme = theme
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        accessibilityIdentifier = "contact_section_index_bar"

        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.distribution = .fillEqually
        stackView.spacing = 1
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        for letter in letters {
            let lbl = UILabel()
            lbl.text = letter
            lbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textAlignment = .center
            lbl.textColor = theme.mutedColor
            lbl.layer.cornerRadius = 8
            lbl.layer.masksToBounds = true
            lbl.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                lbl.widthAnchor.constraint(equalToConstant: 16),
                lbl.heightAnchor.constraint(equalToConstant: 16),
            ])
            itemLabels.append(lbl)
            stackView.addArrangedSubview(lbl)
        }

        // 支持单击与连续上下拖拽滑动
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tapGesture)

        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(panGesture)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    /// 更新当前通讯录实际包含联系人的字母集合
    func updateAvailableLetters(_ available: Set<String>) {
        availableLetters = available
        refreshAppearance()
    }

    /// 更新当前高亮字母（翡翠绿圆底白字）
    func updateActiveLetter(_ letter: String?) {
        guard activeLetter != letter else { return }
        activeLetter = letter
        refreshAppearance()
    }

    private func refreshAppearance() {
        for (idx, lbl) in itemLabels.enumerated() {
            let letter = letters[idx]
            if letter == activeLetter {
                lbl.backgroundColor = theme.primaryColor
                lbl.textColor = .white
            } else {
                lbl.backgroundColor = .clear
                // 有联系人的字母更清晰，无联系人的字母淡显
                lbl.textColor = availableLetters.contains(letter)
                    ? theme.incomingTextColor.withAlphaComponent(0.72)
                    : theme.mutedColor.withAlphaComponent(0.45)
            }
        }
    }

    /// 根据纵向坐标计算当前命中的索引字母
    private func letter(at point: CGPoint) -> String? {
        guard stackView.bounds.height > 0 else { return nil }
        let localY = point.y - stackView.frame.minY
        let clampedY = max(0, min(localY, stackView.bounds.height - 0.01))
        let itemHeight = stackView.bounds.height / CGFloat(letters.count)
        let index = min(max(Int(clampedY / itemHeight), 0), letters.count - 1)
        return letters[index]
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let letter = letter(at: gesture.location(in: self)) else { return }
        feedbackGenerator.selectionChanged()
        updateActiveLetter(letter)
        onSelectLetter?(letter, false)
        onEndInteraction?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if gesture.state == .began {
                feedbackGenerator.prepare()
            }
            guard let letter = letter(at: gesture.location(in: self)) else { return }
            if letter != lastPanLetter {
                lastPanLetter = letter
                feedbackGenerator.selectionChanged()
                updateActiveLetter(letter)
                onSelectLetter?(letter, true)
            }
        case .ended, .cancelled, .failed:
            lastPanLetter = nil
            onEndInteraction?()
        default:
            break
        }
    }
}

// MARK: - 通讯录页面

/// 一期通讯录页面（对应 PageIds.contactList，支持中文拼音 A–Z / # 分组、右侧字母索引条与居中放大气泡）
@MainActor
public final class ContactListViewController: UIViewController {

    private let kit: Kit
    private lazy var searchBarView = EMSearchBarView(placeholder: "搜索联系人", theme: kit.theme)
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private lazy var indexBar = ContactSectionIndexBar(theme: kit.theme)
    private let indexBubbleLabel = UILabel()

    private var allContacts: [User] = []
    private var filteredContacts: [User] = []
    private var sections: [ContactIndexSection] = []
    private var searchKeyword: String = ""
    private var pendingRequestCount: Int = 0
    private var isDraggingIndexBar: Bool = false
    private var hideBubbleWorkItem: DispatchWorkItem?
    /// 用户资料变更订阅令牌（用于在资料回填或修改后实时刷新通讯录头像与昵称）
    private var userListenerToken: UUID?

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "通讯录"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        if let nav = navigationController {
            kit.theme.applyNavigationBarAppearance(to: nav)
        }

        // 右上角添加好友按钮（进入真模糊搜索加好友页）
        let addBtn = UIButton(type: .system)
        addBtn.setImage(UIImage(systemName: "person.badge.plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        addBtn.tintColor = kit.theme.primaryColor
        addBtn.backgroundColor = kit.theme.softColor
        addBtn.layer.cornerRadius = 15
        addBtn.frame = CGRect(x: 0, y: 0, width: 32, height: 30)
        addBtn.addTarget(self, action: #selector(didTapAddContact), for: .touchUpInside)
        addBtn.accessibilityIdentifier = "contact_add_button"
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: addBtn)

        searchBarView.translatesAutoresizingMaskIntoConstraints = false
        searchBarView.onTextChanged = { [weak self] text in
            self?.searchKeyword = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self?.applyFilter()
        }

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 68, bottom: 0, right: 24)
        tableView.keyboardDismissMode = .onDrag
        tableView.register(ContactRowCell.self, forCellReuseIdentifier: ContactRowCell.reuseId)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 60
        tableView.tableFooterView = UIView()
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
        tableView.translatesAutoresizingMaskIntoConstraints = false

        refreshControl.tintColor = kit.theme.primaryColor
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        tableView.refreshControl = refreshControl

        // 右侧竖排 A–Z # 字母索引条
        indexBar.translatesAutoresizingMaskIntoConstraints = false
        indexBar.onSelectLetter = { [weak self] letter, isFromPan in
            self?.handleIndexLetterSelected(letter, isFromPan: isFromPan)
        }
        indexBar.onEndInteraction = { [weak self] in
            self?.scheduleHideIndexBubble()
        }

        // 屏幕中央半透明大号字母提示气泡
        indexBubbleLabel.font = .systemFont(ofSize: 30, weight: .bold)
        indexBubbleLabel.textColor = .white
        indexBubbleLabel.textAlignment = .center
        indexBubbleLabel.backgroundColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 0.78)
        indexBubbleLabel.layer.cornerRadius = 32
        indexBubbleLabel.layer.masksToBounds = true
        indexBubbleLabel.alpha = 0
        indexBubbleLabel.isUserInteractionEnabled = false
        indexBubbleLabel.accessibilityIdentifier = "contact_index_bubble"
        indexBubbleLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchBarView)
        view.addSubview(tableView)
        view.addSubview(indexBar)
        view.addSubview(indexBubbleLabel)

        NSLayoutConstraint.activate([
            searchBarView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchBarView.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            indexBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -2),
            indexBar.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),
            indexBar.widthAnchor.constraint(equalToConstant: 22),

            indexBubbleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            indexBubbleLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            indexBubbleLabel.widthAnchor.constraint(equalToConstant: 64),
            indexBubbleLabel.heightAnchor.constraint(equalToConstant: 64),
        ])

        SdkBridge.shared.subscribeContacts { [weak self] list in
            self?.allContacts = list
            self?.applyFilter()
        }
        // 订阅用户资料缓存变更：当资料回填或修改时同步刷新通讯录分组与头像
        userListenerToken = SdkBridge.shared.subscribeUsers { [weak self] users in
            guard let self, !self.allContacts.isEmpty else { return }
            self.allContacts = self.allContacts.map { existing in
                users[existing.userId] ?? existing
            }
            self.applyFilter()
        }
        SdkBridge.shared.subscribeContactRequests { [weak self] reqs in
            guard let self else { return }
            self.pendingRequestCount = reqs.filter { $0.status == .pending }.count
            self.navigationController?.tabBarItem.badgeValue = self.pendingRequestCount > 0 ? "\(self.pendingRequestCount)" : nil
            self.navigationController?.tabBarItem.badgeColor = self.kit.theme.badgeColor
            self.tableView.reloadData()
        }

        loadContacts()
    }

    deinit {
        if let token = userListenerToken {
            Task { @MainActor in
                SdkBridge.shared.removeUserListener(token)
            }
        }
    }

    @objc private func handleRefresh() {
        loadContacts()
    }

    private func loadContacts() {
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.kit.run(
                Ops.contactLoadList,
                (),
                ctx: self.kit.makeInternalCtx(flowName: PageIds.contactList)
            )
            self.refreshControl.endRefreshing()
        }
    }

    /// 过滤搜索关键字，并对好友列表执行中文拼音 A–Z / # 分组排序
    private func applyFilter() {
        if searchKeyword.isEmpty {
            filteredContacts = allContacts
        } else {
            let kw = searchKeyword.lowercased()
            filteredContacts = allContacts.filter {
                $0.userId.lowercased().contains(kw) || ($0.nickname ?? "").lowercased().contains(kw)
            }
        }
        sections = ContactIndexHelper.groupAndSort(filteredContacts)
        let available = Set(sections.map(\.letter))
        indexBar.updateAvailableLetters(available)
        indexBar.isHidden = sections.isEmpty
        if let firstLetter = sections.first?.letter {
            indexBar.updateActiveLetter(firstLetter)
        } else {
            indexBar.updateActiveLetter(nil)
        }
        tableView.reloadData()
    }

    /// 处理索引条点击或连续滑动命中字母：弹出居中大号气泡并定位到目标分组
    private func handleIndexLetterSelected(_ letter: String, isFromPan: Bool) {
        isDraggingIndexBar = isFromPan
        showIndexBubble(letter: letter)

        if let secIdx = sections.firstIndex(where: { $0.letter == letter }) {
            let tableSection = secIdx + 1
            if tableView.numberOfSections > tableSection,
               tableView.numberOfRows(inSection: tableSection) > 0 {
                tableView.scrollToRow(at: IndexPath(row: 0, section: tableSection), at: .top, animated: false)
            }
        }
    }

    /// 展示屏幕中央放大字母气泡
    private func showIndexBubble(letter: String) {
        hideBubbleWorkItem?.cancel()
        hideBubbleWorkItem = nil
        indexBubbleLabel.text = letter
        if indexBubbleLabel.alpha < 1 {
            UIView.animate(withDuration: 0.12) {
                self.indexBubbleLabel.alpha = 1
            }
        }
    }

    /// 松手后延迟平滑隐藏居中放大字母气泡
    private func scheduleHideIndexBubble() {
        isDraggingIndexBar = false
        hideBubbleWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            UIView.animate(withDuration: 0.22) {
                self.indexBubbleLabel.alpha = 0
            }
        }
        hideBubbleWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    @objc private func didTapAddContact() {
        let vc = AddContactViewController(kit: kit)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }
}

extension ContactListViewController: UITableViewDataSource, UITableViewDelegate {
    public func numberOfSections(in tableView: UITableView) -> Int {
        // Section 0 为「新的朋友 / 我的群聊」固定入口区，其余为 A–Z / # 联系人分区
        1 + sections.count
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return 2
        }
        return sections[section - 1].users.count
    }

    public func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? 0 : 26
    }

    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section > 0 else { return nil }
        let header = UIView()
        header.backgroundColor = kit.theme.backgroundColor

        let label = UILabel()
        label.text = sections[section - 1].letter
        label.font = .systemFont(ofSize: 12.5, weight: .semibold)
        label.textColor = kit.theme.mutedColor
        label.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            label.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        return header
    }

    public func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        // 固定入口区与首个字母分区之间保留 8pt 浅灰间隔
        (section == 0 && !sections.isEmpty) ? 8 : 0
    }

    public func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard section == 0, !sections.isEmpty else { return nil }
        let footer = UIView()
        footer.backgroundColor = kit.theme.backgroundColor
        return footer
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = ContactEntryCell(style: .default, reuseIdentifier: nil)
            if indexPath.row == 0 {
                cell.configure(
                    title: "新的朋友",
                    systemIcon: "person.badge.plus",
                    iconBg: UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1),
                    badgeCount: pendingRequestCount,
                    theme: kit.theme
                )
            } else {
                cell.configure(
                    title: "我的群聊",
                    systemIcon: "person.3.fill",
                    iconBg: kit.theme.primaryColor,
                    badgeCount: 0,
                    theme: kit.theme
                )
            }
            return cell
        } else {
            let cell = tableView.dequeueReusableCell(withIdentifier: ContactRowCell.reuseId, for: indexPath) as! ContactRowCell
            let user = sections[indexPath.section - 1].users[indexPath.row]
            cell.configure(
                title: ContactIndexHelper.displayName(for: user),
                subtitle: "ID: \(user.userId)",
                avatarUrl: user.avatarUrl,
                seed: user.userId,
                theme: kit.theme
            )
            cell.accessoryType = .none
            return cell
        }
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                let vc = ContactRequestListViewController(kit: kit)
                vc.hidesBottomBarWhenPushed = true
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let vc = GroupListViewController(kit: kit)
                vc.hidesBottomBarWhenPushed = true
                navigationController?.pushViewController(vc, animated: true)
            }
        } else {
            let user = sections[indexPath.section - 1].users[indexPath.row]
            let vc = UserProfilePageViewController(user: user, kit: kit)
            vc.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(vc, animated: true)
        }
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // 手动滚动列表时同步高亮右侧索引条对应的首可见分区字母
        guard !isDraggingIndexBar, !sections.isEmpty else { return }
        if let firstContactIndex = tableView.indexPathsForVisibleRows?.first(where: { $0.section > 0 }) {
            let secIdx = firstContactIndex.section - 1
            if secIdx >= 0, secIdx < sections.count {
                indexBar.updateActiveLetter(sections[secIdx].letter)
            }
        }
    }
}

// MARK: - 添加好友（真模糊搜索页面）

/// 添加好友页面：调用 Ops.contactSearchUser（由 Demo 对接 server-demo 真模糊搜索），支持输入附言发送好友申请
@MainActor
public final class AddContactViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let kit: Kit
    private lazy var searchBarView = EMSearchBarView(placeholder: "输入用户名或昵称搜索（回车搜索）", theme: kit.theme)
    private let searchButton = UIButton(type: .system)
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let tipLabel = UILabel()
    private var results: [User] = []

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "添加好友"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        let headerBar = UIView()
        headerBar.backgroundColor = kit.theme.surfaceColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false

        searchBarView.translatesAutoresizingMaskIntoConstraints = false
        searchBarView.onSubmit = { [weak self] kw in
            self?.performSearch(kw)
        }

        searchButton.setTitle("搜索", for: .normal)
        searchButton.setTitleColor(.white, for: .normal)
        searchButton.backgroundColor = kit.theme.primaryColor
        searchButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        searchButton.layer.cornerRadius = 10
        searchButton.translatesAutoresizingMaskIntoConstraints = false
        searchButton.addTarget(self, action: #selector(didTapSearch), for: .touchUpInside)

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 64
        tableView.translatesAutoresizingMaskIntoConstraints = false

        tipLabel.text = "输入对方用户名或昵称关键字搜索用户"
        tipLabel.font = .systemFont(ofSize: 13.5)
        tipLabel.textColor = kit.theme.mutedColor
        tipLabel.textAlignment = .center
        tipLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(headerBar)
        headerBar.addSubview(searchBarView)
        headerBar.addSubview(searchButton)
        view.addSubview(tableView)
        view.addSubview(tipLabel)

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            searchBarView.topAnchor.constraint(equalTo: headerBar.topAnchor),
            searchBarView.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor),
            searchBarView.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor),
            searchBarView.trailingAnchor.constraint(equalTo: searchButton.leadingAnchor, constant: 6),

            searchButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -16),
            searchButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor, constant: -2),
            searchButton.widthAnchor.constraint(equalToConstant: 60),
            searchButton.heightAnchor.constraint(equalToConstant: 38),

            tableView.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tipLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            tipLabel.topAnchor.constraint(equalTo: tableView.topAnchor, constant: 48),
        ])
    }

    @objc private func didTapSearch() {
        searchBarView.textField.resignFirstResponder()
        performSearch(searchBarView.textField.text ?? "")
    }

    private func performSearch(_ raw: String) {
        let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else {
            tipLabel.text = "请输入搜索关键字"
            tipLabel.isHidden = false
            results = []
            tableView.reloadData()
            return
        }
        tipLabel.text = "正在搜索..."
        tipLabel.isHidden = false
        Task { [weak self] in
            guard let self else { return }
            let ctx = self.kit.makeInternalCtx(flowName: FlowNames.contactAddFlow)
            if let out = try? await self.kit.run(Ops.contactSearchUser, ContactSearchUserInput(keyword: kw), ctx: ctx) {
                let me = SdkBridge.shared.currentUserId
                self.results = out.items.filter { $0.userId != me }
                if self.results.isEmpty {
                    self.tipLabel.text = "未找到匹配「\(kw)」的用户"
                    self.tipLabel.isHidden = false
                } else {
                    self.tipLabel.isHidden = true
                }
                self.tableView.reloadData()
            } else {
                self.tipLabel.text = "搜索失败，请确认网络或 AppServer 服务"
                self.tipLabel.isHidden = false
            }
        }
    }

    private func promptSendRequest(to user: User) {
        let alert = UIAlertController(
            title: "添加 \(user.nickname ?? user.userId)",
            message: "请输入好友申请附言（对方将在新的朋友中看到）",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "例如：你好，我是..."
            tf.text = "你好，请求添加你为好友"
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "发送申请", style: .default) { [weak self] _ in
            guard let self else { return }
            let reason = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.contactAddFlow, userId: user.userId)
                do {
                    try await self.kit.run(
                        Ops.contactSendRequest,
                        ContactSendRequestInput(userId: user.userId, reason: reason),
                        ctx: ctx
                    )
                    EMToast.show("好友申请已发送", in: self.view)
                } catch {
                    EMToast.show("发送失败：\(error.localizedDescription)", in: self.view)
                }
            }
        })
        present(alert, animated: true)
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let user = results[indexPath.row]
        let cell = ContactRowCell(style: .default, reuseIdentifier: nil)
        cell.configure(
            title: user.nickname ?? user.userId,
            subtitle: "ID: \(user.userId)",
            avatarUrl: user.avatarUrl,
            seed: user.userId,
            theme: kit.theme
        )

        let addBtn = UIButton(type: .system)
        addBtn.setTitle("添加", for: .normal)
        addBtn.setTitleColor(.white, for: .normal)
        addBtn.backgroundColor = kit.theme.primaryColor
        addBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        addBtn.layer.cornerRadius = 8
        addBtn.frame = CGRect(x: 0, y: 0, width: 60, height: 30)
        addBtn.tag = indexPath.row
        addBtn.addTarget(self, action: #selector(didTapRowAdd(_:)), for: .touchUpInside)
        cell.accessoryView = addBtn
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        promptSendRequest(to: results[indexPath.row])
    }

    @objc private func didTapRowAdd(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < results.count else { return }
        promptSendRequest(to: results[sender.tag])
    }
}

// MARK: - 好友申请列表页面

/// 好友申请单元格：展示头像、姓名、完整附言及直接可点的「同意 / 拒绝」按钮
@MainActor
private final class ContactRequestCell: UITableViewCell {
    static let reuseId = "EMKit.ContactRequestCell"

    private let avatarView = EMAvatarView()
    private let nameLabel = UILabel()
    private let reasonLabel = UILabel()
    private let acceptBtn = UIButton(type: .system)
    private let declineBtn = UIButton(type: .system)
    private let statusLabel = UILabel()

    var onAccept: (() -> Void)?
    var onDecline: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        avatarView.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = .systemFont(ofSize: 15.5, weight: .semibold)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        reasonLabel.font = .systemFont(ofSize: 12.5)
        reasonLabel.numberOfLines = 2
        reasonLabel.translatesAutoresizingMaskIntoConstraints = false

        acceptBtn.setTitle("同意", for: .normal)
        acceptBtn.setTitleColor(.white, for: .normal)
        acceptBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        acceptBtn.layer.cornerRadius = 8
        acceptBtn.addTarget(self, action: #selector(handleAccept), for: .touchUpInside)
        acceptBtn.translatesAutoresizingMaskIntoConstraints = false

        declineBtn.setTitle("拒绝", for: .normal)
        declineBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        declineBtn.layer.cornerRadius = 8
        declineBtn.addTarget(self, action: #selector(handleDecline), for: .touchUpInside)
        declineBtn.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(reasonLabel)
        contentView.addSubview(acceptBtn)
        contentView.addSubview(declineBtn)
        contentView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 44),
            avatarView.heightAnchor.constraint(equalToConstant: 44),

            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            nameLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: declineBtn.leadingAnchor, constant: -8),

            reasonLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            reasonLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            reasonLabel.trailingAnchor.constraint(lessThanOrEqualTo: declineBtn.leadingAnchor, constant: -8),
            reasonLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12),

            acceptBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            acceptBtn.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            acceptBtn.widthAnchor.constraint(equalToConstant: 56),
            acceptBtn.heightAnchor.constraint(equalToConstant: 32),

            declineBtn.trailingAnchor.constraint(equalTo: acceptBtn.leadingAnchor, constant: -8),
            declineBtn.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            declineBtn.widthAnchor.constraint(equalToConstant: 52),
            declineBtn.heightAnchor.constraint(equalToConstant: 32),

            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            statusLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    func configure(with req: ContactRequest, theme: EMKitTheme) {
        let name = req.nickname ?? req.userId
        avatarView.configure(name: name, seed: req.userId, avatarUrl: req.avatarUrl, cornerRadius: theme.avatarCornerRadius, fontSize: 16)
        nameLabel.text = name
        nameLabel.textColor = theme.incomingTextColor
        reasonLabel.text = (req.reason?.isEmpty == false) ? req.reason : "请求添加你为好友"
        reasonLabel.textColor = theme.mutedColor

        acceptBtn.backgroundColor = theme.primaryColor
        declineBtn.backgroundColor = theme.softColor
        declineBtn.setTitleColor(theme.mutedColor, for: .normal)
        statusLabel.textColor = theme.mutedColor

        let isPending = req.status == .pending
        acceptBtn.isHidden = !isPending
        declineBtn.isHidden = !isPending
        statusLabel.isHidden = isPending
        statusLabel.text = req.status == .accepted ? "已同意" : "已拒绝"

        backgroundColor = theme.surfaceColor
        contentView.backgroundColor = theme.surfaceColor
    }

    @objc private func handleAccept() { onAccept?() }
    @objc private func handleDecline() { onDecline?() }
}

/// 一期好友申请列表页面（对应 PageIds.contactRequestList）
@MainActor
public final class ContactRequestListViewController: UIViewController {

    private let kit: Kit
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var requests: [ContactRequest] = []

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "新的朋友"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        tableView.backgroundColor = kit.theme.backgroundColor
        tableView.separatorColor = kit.theme.lineColor
        tableView.register(ContactRequestCell.self, forCellReuseIdentifier: ContactRequestCell.reuseId)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.estimatedRowHeight = 76
        tableView.rowHeight = UITableView.automaticDimension
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = "暂无好友申请"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = kit.theme.mutedColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(tableView)
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -20),
        ])

        SdkBridge.shared.subscribeContactRequests { [weak self] list in
            guard let self else { return }
            self.requests = list
            self.emptyLabel.isHidden = !list.isEmpty
            self.tableView.reloadData()
        }
    }
}

extension ContactRequestListViewController: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        requests.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ContactRequestCell.reuseId, for: indexPath) as! ContactRequestCell
        let req = requests[indexPath.row]
        cell.configure(with: req, theme: kit.theme)
        cell.onAccept = { [weak self] in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.contactRequestList, userId: req.userId)
                try? await self.kit.run(Ops.contactAcceptRequest, ContactAcceptRequestInput(userId: req.userId), ctx: ctx)
                EMToast.show("已同意好友申请", in: self.view)
            }
        }
        cell.onDecline = { [weak self] in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: PageIds.contactRequestList, userId: req.userId)
                try? await self.kit.run(Ops.contactDeclineRequest, ContactDeclineRequestInput(userId: req.userId), ctx: ctx)
                EMToast.show("已拒绝好友申请", in: self.view)
            }
        }
        return cell
    }
}

// MARK: - 用户资料页

/// 一期用户资料页（对应 PageIds.userProfile，对齐设计稿 09）
@MainActor
public final class UserProfilePageViewController: UIViewController {

    private let user: User
    private let kit: Kit

    public init(user: User, kit: Kit = .shared) {
        self.user = user
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
        self.title = "用户资料"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = kit.theme.backgroundColor

        let card = UIView()
        card.backgroundColor = kit.theme.surfaceColor
        card.layer.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false

        let avatar = EMAvatarView()
        avatar.configure(
            name: user.nickname ?? user.userId,
            seed: user.userId,
            avatarUrl: user.avatarUrl,
            cornerRadius: kit.theme.avatarCornerRadius,
            fontSize: 26
        )
        avatar.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = UILabel()
        nameLabel.text = user.nickname ?? user.userId
        nameLabel.font = .systemFont(ofSize: 20, weight: .bold)
        nameLabel.textColor = kit.theme.incomingTextColor
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let idLabel = UILabel()
        idLabel.text = "环信 ID：\(user.userId)"
        idLabel.font = .systemFont(ofSize: 13.5)
        idLabel.textColor = kit.theme.mutedColor
        idLabel.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(avatar)
        card.addSubview(nameLabel)
        card.addSubview(idLabel)

        let sendBtn = UIButton(type: .system)
        sendBtn.setTitle("发消息", for: .normal)
        sendBtn.backgroundColor = kit.theme.primaryColor
        sendBtn.setTitleColor(.white, for: .normal)
        sendBtn.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        sendBtn.layer.cornerRadius = 12
        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        sendBtn.addTarget(self, action: #selector(didTapSendMessage), for: .touchUpInside)

        let removeBtn = UIButton(type: .system)
        removeBtn.setTitle("删除好友", for: .normal)
        removeBtn.backgroundColor = kit.theme.surfaceColor
        removeBtn.setTitleColor(kit.theme.badgeColor, for: .normal)
        removeBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        removeBtn.layer.cornerRadius = 12
        removeBtn.layer.borderWidth = 1
        removeBtn.layer.borderColor = kit.theme.lineColor.cgColor
        removeBtn.translatesAutoresizingMaskIntoConstraints = false
        removeBtn.addTarget(self, action: #selector(didTapRemoveContact), for: .touchUpInside)

        view.addSubview(card)
        view.addSubview(sendBtn)
        view.addSubview(removeBtn)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            avatar.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            avatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            avatar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            avatar.widthAnchor.constraint(equalToConstant: 64),
            avatar.heightAnchor.constraint(equalToConstant: 64),

            nameLabel.topAnchor.constraint(equalTo: avatar.topAnchor, constant: 8),
            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),

            idLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
            idLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            idLabel.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),

            sendBtn.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 24),
            sendBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            sendBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            sendBtn.heightAnchor.constraint(equalToConstant: 48),

            removeBtn.topAnchor.constraint(equalTo: sendBtn.bottomAnchor, constant: 12),
            removeBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            removeBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            removeBtn.heightAnchor.constraint(equalToConstant: 46),
        ])
    }

    @objc private func didTapSendMessage() {
        let chatVC = ChatViewController(conversationId: user.userId, conversationType: .single, displayName: user.nickname, kit: kit)
        chatVC.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(chatVC, animated: true)
    }

    @objc private func didTapRemoveContact() {
        let alert = UIAlertController(
            title: "删除好友",
            message: "确定将 \(user.nickname ?? user.userId) 从好友列表中删除？",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                let ctx = self.kit.makeInternalCtx(flowName: FlowNames.contactRemoveFlow, userId: self.user.userId)
                try? await self.kit.run(Ops.contactRemove, ContactRemoveInput(userId: self.user.userId), ctx: ctx)
                self.navigationController?.popViewController(animated: true)
            }
        })
        present(alert, animated: true)
    }
}
