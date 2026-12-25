import UIKit

// MARK: - 简单内存图片缓存

/// 异步头像/图片内存缓存（主线程安全使用）
@MainActor
final class EMImageCache {
    static let shared = EMImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 120
    }

    /// 获取已缓存图片
    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    /// 写入缓存
    func setImage(_ image: UIImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }

    /// 异步加载本地或远端图片
    func load(urlString: String?, localPath: String? = nil) async -> UIImage? {
        if let localPath, !localPath.isEmpty, FileManager.default.fileExists(atPath: localPath) {
            if let cached = image(for: localPath) { return cached }
            if let img = UIImage(contentsOfFile: localPath) {
                setImage(img, for: localPath)
                return img
            }
        }
        guard let urlString, !urlString.isEmpty else { return nil }
        // 兼容直接传入本地文件路径的头像或图片
        if urlString.hasPrefix("/"), FileManager.default.fileExists(atPath: urlString) {
            if let cached = image(for: urlString) { return cached }
            if let img = UIImage(contentsOfFile: urlString) {
                setImage(img, for: urlString)
                return img
            }
        }
        guard let url = URL(string: urlString) else { return nil }
        if let cached = image(for: urlString) { return cached }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let img = UIImage(data: data) {
                setImage(img, for: urlString)
                return img
            }
        } catch {
            return nil
        }
        return nil
    }
}

// MARK: - 统一头像视图

/// 设计稿风格头像视图：支持首字母彩色占位（翡翠绿/靛蓝/琥珀/玫瑰）与远端头像异步加载
@MainActor
public final class EMAvatarView: UIView {
    private let imageView = UIImageView()
    private let initialsLabel = UILabel()
    private var currentUrl: String?
    /// 配置的头像圆角半径（>= 18 或 999 时自动按 min(w, h) / 2 裁成正圆）
    private var configuredCornerRadius: CGFloat = 10

    /// 设计稿四组确定性头像底色
    private static let palette: [UIColor] = [
        UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1),  // --s-brand 翡翠绿
        UIColor(red: 74 / 255.0, green: 91 / 255.0, blue: 181 / 255.0, alpha: 1),   // --s-indigo 靛蓝
        UIColor(red: 201 / 255.0, green: 122 / 255.0, blue: 22 / 255.0, alpha: 1),  // --s-amber 琥珀
        UIColor(red: 194 / 255.0, green: 72 / 255.0, blue: 106 / 255.0, alpha: 1),  // --s-rose 玫瑰
    ]

    public override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true

        initialsLabel.font = .systemFont(ofSize: 16, weight: .semibold)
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

    public override func layoutSubviews() {
        super.layoutSubviews()
        applyResolvedCornerRadius()
    }

    /// 根据 configuredCornerRadius 与当前尺寸计算实际圆角：传入 >= 18（如 999）时自动裁成正圆
    private func applyResolvedCornerRadius() {
        if configuredCornerRadius >= 18 {
            let minSide = min(bounds.width, bounds.height)
            if minSide > 0 {
                layer.cornerRadius = minSide / 2.0
            } else {
                layer.cornerRadius = configuredCornerRadius
            }
        } else {
            layer.cornerRadius = max(0, configuredCornerRadius)
        }
    }

    /// 配置头像显示（支持圆角半径、首字配色、可选远端图片）
    public func configure(
        name: String,
        seed: String? = nil,
        avatarUrl: String? = nil,
        isGroup: Bool = false,
        cornerRadius: CGFloat = 12,
        fontSize: CGFloat = 16
    ) {
        configuredCornerRadius = cornerRadius
        applyResolvedCornerRadius()
        initialsLabel.font = .systemFont(ofSize: fontSize, weight: .semibold)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        initialsLabel.text = trimmed.isEmpty ? "?" : String(trimmed.prefix(1)).uppercased()

        let hashSeed = (seed ?? name).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        if isGroup {
            backgroundColor = Self.palette[1]
        } else {
            backgroundColor = Self.palette[abs(hashSeed) % Self.palette.count]
        }

        currentUrl = avatarUrl
        imageView.image = nil
        imageView.isHidden = true

        guard let avatarUrl, !avatarUrl.isEmpty else { return }
        if let cached = EMImageCache.shared.image(for: avatarUrl) {
            imageView.image = cached
            imageView.isHidden = false
            return
        }
        Task { [weak self] in
            let loaded = await EMImageCache.shared.load(urlString: avatarUrl)
            guard let self, self.currentUrl == avatarUrl, let loaded else { return }
            self.imageView.image = loaded
            self.imageView.isHidden = false
        }
    }
}

// MARK: - 设计稿圆角搜索栏

/// 设计稿风格搜索栏容器（浅灰绿圆角胶囊，支持实时文本变更回调）
@MainActor
final class EMSearchBarView: UIView, UITextFieldDelegate {
    let textField = UITextField()
    var onTextChanged: ((String) -> Void)?
    var onSubmit: ((String) -> Void)?

    init(placeholder: String, theme: EMKitTheme) {
        super.init(frame: .zero)
        backgroundColor = theme.surfaceColor

        let box = UIView()
        box.backgroundColor = theme.backgroundColor
        box.layer.cornerRadius = 11
        box.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        icon.tintColor = theme.mutedColor
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false

        textField.placeholder = placeholder
        textField.font = .systemFont(ofSize: 14)
        textField.textColor = theme.incomingTextColor
        textField.clearButtonMode = .whileEditing
        textField.returnKeyType = .search
        textField.autocapitalizationType = .none
        textField.autocorrectionType = .no
        textField.delegate = self
        textField.addTarget(self, action: #selector(handleEditingChanged), for: .editingChanged)
        textField.translatesAutoresizingMaskIntoConstraints = false

        addSubview(box)
        box.addSubview(icon)
        box.addSubview(textField)

        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            box.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            box.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            box.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            box.heightAnchor.constraint(equalToConstant: 38),

            icon.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            textField.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            textField.topAnchor.constraint(equalTo: box.topAnchor),
            textField.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    @objc private func handleEditingChanged() {
        onTextChanged?(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        onSubmit?(textField.text ?? "")
        return true
    }
}

// MARK: - 轻提示条

/// 顶部/底部轻量提示气泡（用于复制、发送好友申请及插件反馈）
@MainActor
public enum EMToast {
    public static func show(_ text: String, in view: UIView) {
        let label = UILabel()
        label.text = "  \(text)  "
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.backgroundColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 0.88)
        label.layer.cornerRadius = 18
        label.clipsToBounds = true
        label.textAlignment = .center
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -70),
            label.heightAnchor.constraint(equalToConstant: 36),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
        ])

        UIView.animate(withDuration: 0.2) {
            label.alpha = 1
        } completion: { _ in
            UIView.animate(withDuration: 0.25, delay: 1.4, options: []) {
                label.alpha = 0
            } completion: { _ in
                label.removeFromSuperview()
            }
        }
    }
}

// MARK: - 全局导航与标签栏外观辅助

extension EMKitTheme {
    /// 应用设计稿标准的导航栏与标签栏样式（翡翠绿强调 + 干净纯白表面）
    @MainActor
    public func applyNavigationBarAppearance(to nav: UINavigationController) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = surfaceColor
        appearance.shadowColor = lineColor
        appearance.titleTextAttributes = [
            .foregroundColor: incomingTextColor,
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
        ]
        nav.navigationBar.standardAppearance = appearance
        nav.navigationBar.scrollEdgeAppearance = appearance
        nav.navigationBar.tintColor = primaryColor
    }
}
