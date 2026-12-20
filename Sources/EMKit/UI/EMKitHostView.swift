import SwiftUI
import UIKit

// MARK: - UIKit 开箱即用主 Tab 容器

/// EMKit 开箱即用主界面：包含「消息」「通讯录」与可选「我的」Tab，统一应用翡翠绿设计稿外观
@MainActor
public final class EMKitTabBarController: UITabBarController {

    private let kit: Kit
    private let profileViewController: UIViewController?

    public init(kit: Kit = .shared, profileViewController: UIViewController? = nil) {
        self.kit = kit
        self.profileViewController = profileViewController
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        // 统一配置设计稿翡翠绿底部 TabBar 外观
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = kit.theme.surfaceColor
        tabAppearance.shadowColor = kit.theme.lineColor
        tabBar.standardAppearance = tabAppearance
        tabBar.scrollEdgeAppearance = tabAppearance
        tabBar.tintColor = kit.theme.primaryColor
        tabBar.unselectedItemTintColor = kit.theme.mutedColor

        let convVC = ConversationListViewController(kit: kit)
        let convNav = UINavigationController(rootViewController: convVC)
        kit.theme.applyNavigationBarAppearance(to: convNav)
        convNav.tabBarItem = UITabBarItem(
            title: "消息",
            image: UIImage(systemName: "message"),
            selectedImage: UIImage(systemName: "message.fill")
        )

        let contactVC = ContactListViewController(kit: kit)
        let contactNav = UINavigationController(rootViewController: contactVC)
        kit.theme.applyNavigationBarAppearance(to: contactNav)
        contactNav.tabBarItem = UITabBarItem(
            title: "通讯录",
            image: UIImage(systemName: "person.2"),
            selectedImage: UIImage(systemName: "person.2.fill")
        )

        var tabs: [UIViewController] = [convNav, contactNav]
        if let profileVC = profileViewController {
            let profileNav = UINavigationController(rootViewController: profileVC)
            kit.theme.applyNavigationBarAppearance(to: profileNav)
            profileNav.tabBarItem = UITabBarItem(
                title: "我的",
                image: UIImage(systemName: "person.crop.circle"),
                selectedImage: UIImage(systemName: "person.crop.circle.fill")
            )
            tabs.append(profileNav)
        }
        viewControllers = tabs
    }
}

// MARK: - SwiftUI 封装入口（EMKitHostView）

/// SwiftUI 宿主可直接嵌入的 EMKit 主入口视图（底层封装 UIKit 实现，支持 iOS 15+）
public struct EMKitHostView: UIViewControllerRepresentable {

    private let kit: Kit

    public init(kit: Kit = .shared) {
        self.kit = kit
    }

    public func makeUIViewController(context: Context) -> EMKitTabBarController {
        EMKitTabBarController(kit: kit)
    }

    public func updateUIViewController(_ uiViewController: EMKitTabBarController, context: Context) {
        // 状态由 SdkBridge @MainActor 数据层驱动，无需额外刷新
    }
}

/// 便捷工具：将任意 SwiftUI View 包装为 UIView，用于 EMKit 的 UIView 插槽
@MainActor
public func makeSlotView<V: View>(_ swiftUIView: V) -> UIView {
    let host = UIHostingController(rootView: swiftUIView)
    host.view.backgroundColor = .clear
    return host.view
}
