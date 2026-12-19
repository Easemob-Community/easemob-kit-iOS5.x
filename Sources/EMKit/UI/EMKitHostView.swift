import SwiftUI
import UIKit

// MARK: - UIKit 开箱即用主 Tab 容器

/// EMKit 开箱即用主界面：包含“会话”与“通讯录”两个 Tab
@MainActor
public final class EMKitTabBarController: UITabBarController {

    private let kit: Kit

    public init(kit: Kit = .shared) {
        self.kit = kit
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        let convVC = ConversationListViewController(kit: kit)
        let convNav = UINavigationController(rootViewController: convVC)
        convNav.tabBarItem = UITabBarItem(
            title: "会话",
            image: UIImage(systemName: "bubble.left.and.bubble.right"),
            selectedImage: UIImage(systemName: "bubble.left.and.bubble.right.fill")
        )

        let contactVC = ContactListViewController(kit: kit)
        let contactNav = UINavigationController(rootViewController: contactVC)
        contactNav.tabBarItem = UITabBarItem(
            title: "通讯录",
            image: UIImage(systemName: "person.2"),
            selectedImage: UIImage(systemName: "person.2.fill")
        )

        viewControllers = [convNav, contactNav]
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
