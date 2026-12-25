import UIKit
import XCTest
@testable import EMKit

/// `EMKit v0.4.2` 动作图标能力升级单元测试：
/// 验证 `KitAction` 的 `iconViewBuilder`、`iconImage`、`icon`（SF Symbol）与内置默认映射四档渲染优先级，
/// 以及 `EMMessagePopoverMenuView`（5 列网格）与 `ComposerPlusGridView`（加号面板）的实际视图挂载结果。
@MainActor
final class ActionIconViewUpgradeTests: EMKitTestCase {

    // MARK: - 辅助工具

    /// 生成一张 16×16 纯色测试用 UIImage，避免依赖外部图片资源
    private func makeSolidImage(color: UIColor = .systemBlue) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
    }

    /// 递归查找指定 accessibilityIdentifier 的首个子视图
    private func findSubview(in root: UIView, accessibilityIdentifier: String) -> UIView? {
        if root.accessibilityIdentifier == accessibilityIdentifier {
            return root
        }
        for sub in root.subviews {
            if let found = findSubview(in: sub, accessibilityIdentifier: accessibilityIdentifier) {
                return found
            }
        }
        return nil
    }

    // MARK: - 1. 版本号与内置默认 SF Symbol 映射校验

    func testVersionAndBuiltinSymbolMapping() {
        // 验证语义化版本号已迭代至 0.4.2
        XCTAssertEqual(EMKitVersion.current, "0.4.2")

        // 验证核心常用动作 ID 均命中预期默认 SF Symbol
        let expectedPairs: [(String, String)] = [
            ("copy", "doc.on.doc"),
            ("reply", "arrowshape.turn.up.left"),
            ("forward", "arrowshape.turn.up.right"),
            ("recall", "arrow.uturn.backward"),
            ("delete", "trash"),
            ("pin", "pin"),
            ("edit", "pencil"),
            ("translate", "globe"),
            ("report", "exclamationmark.bubble"),
            ("favorite", "star"),
            ("remind", "bell"),
            ("todo", "checkmark.circle"),
        ]
        for (actionId, expectedSymbol) in expectedPairs {
            XCTAssertEqual(
                EMActionIconRenderer.defaultSymbolName(for: actionId),
                expectedSymbol,
                "动作 \(actionId) 应映射到默认 SF Symbol \(expectedSymbol)"
            )
        }

        // 未知动作 ID 必须兜底返回 ellipsis.circle
        XCTAssertEqual(
            EMActionIconRenderer.defaultSymbolName(for: "unknown_custom_action"),
            "ellipsis.circle"
        )
    }

    // MARK: - 2. 三档优先级解析校验（iconViewBuilder > iconImage > SF Symbol > 内置映射）

    func testIconSourceResolutionPriority() {
        let customImage = makeSolidImage()

        // 1) 同时提供 iconViewBuilder、iconImage 与 icon → 必须优先命中 customView
        let actionCustom = KitAction(
            id: "copy",
            label: "自定义视图",
            icon: "doc.on.doc",
            iconImage: customImage,
            iconViewBuilder: { UILabel() }
        )
        XCTAssertEqual(EMActionIconRenderer.resolveSource(for: actionCustom), .customView)

        // 2) 未提供 iconViewBuilder，同时提供 iconImage 与 icon → 必须优先命中 image
        let actionImage = KitAction(
            id: "copy",
            label: "真实图片",
            icon: "doc.on.doc",
            iconImage: customImage
        )
        XCTAssertEqual(EMActionIconRenderer.resolveSource(for: actionImage), .image)

        // 3) 仅提供有效 SF Symbol 名称 → 命中 systemSymbol
        let actionSymbol = KitAction(
            id: "custom_star",
            label: "系统图标",
            icon: "star.fill"
        )
        XCTAssertEqual(EMActionIconRenderer.resolveSource(for: actionSymbol), .systemSymbol)

        // 4) icon 为空或无效 SF Symbol 名称 → 回退 builtinFallback
        let actionNilIcon = KitAction(id: "favorite", label: "收藏")
        XCTAssertEqual(EMActionIconRenderer.resolveSource(for: actionNilIcon), .builtinFallback)

        let actionInvalidIcon = KitAction(id: "todo", label: "待办", icon: "non_existent_sf_symbol_xyz")
        XCTAssertEqual(EMActionIconRenderer.resolveSource(for: actionInvalidIcon), .builtinFallback)
    }

    // MARK: - 3. Popover 5 列网格渲染三档优先级端到端校验

    func testPopoverMenuRendersIconPriorityCorrectly() {
        let customImage = makeSolidImage(color: .systemOrange)
        let customBadgeId = "custom_popover_badge_view"

        // 构造覆盖全部 4 档来源的动作列表
        let actions: [KitAction] = [
            KitAction(
                id: "act_custom",
                label: "角标视图",
                icon: "star",
                iconImage: customImage,
                iconViewBuilder: {
                    let badgeView = UILabel()
                    badgeView.text = "NEW"
                    badgeView.accessibilityIdentifier = customBadgeId
                    return badgeView
                }
            ),
            KitAction(
                id: "act_image",
                label: "图片图标",
                icon: "star",
                iconImage: customImage
            ),
            KitAction(
                id: "act_symbol",
                label: "系统图标",
                icon: "heart.fill"
            ),
            KitAction(
                id: "remind",
                label: "提醒",
                icon: nil
            ),
            KitAction(
                id: "unknown_biz",
                label: "更多",
                icon: "invalid_symbol_name_for_test"
            ),
        ]

        // 准备宿主容器与消息上下文
        let sampleMsg = Message.makeText(
            messageId: "m_icon_pop_1",
            conversationId: "alice",
            conversationType: .single,
            from: "alice",
            to: "me",
            text: "图标测试消息"
        )
        let hostView = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let actionCtx = MessageActionContext(
            conversationId: "alice",
            conversationType: .single,
            message: sampleMsg,
            viewController: nil,
            kit: .shared
        )

        let popover = EMMessagePopoverMenuView.present(
            in: hostView,
            anchorView: nil,
            context: actionCtx,
            actions: actions,
            theme: .default
        )

        // 1) 校验 iconViewBuilder：图标容器内挂载了自定义 UILabel，且不回退为默认 UIImageView
        let customItem = findSubview(in: popover, accessibilityIdentifier: "emkit_popover_action_act_custom")
        XCTAssertNotNil(customItem)
        let customContainer = customItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.containerAccessibilityIdentifier)
        }
        XCTAssertNotNil(customContainer)
        XCTAssertNotNil(customContainer.flatMap { findSubview(in: $0, accessibilityIdentifier: customBadgeId) })
        XCTAssertNil(customContainer.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier)
        })

        // 2) 校验 iconImage：图标容器内 UIImageView 使用宿主传入的 UIImage 实例
        let imageItem = findSubview(in: popover, accessibilityIdentifier: "emkit_popover_action_act_image")
        let imageView = imageItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(imageView)
        XCTAssertTrue(imageView?.image === customImage, "Popover 应优先渲染 action.iconImage")

        // 3) 校验 SF Symbol：图标容器内 UIImageView 渲染非空系统图标
        let symbolItem = findSubview(in: popover, accessibilityIdentifier: "emkit_popover_action_act_symbol")
        let symbolImageView = symbolItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(symbolImageView?.image, "Popover 应渲染 action.icon 指定的 SF Symbol")

        // 4) 校验内置默认映射（remind）与兜底（unknown_biz）：均渲染非空兜底图标
        let remindItem = findSubview(in: popover, accessibilityIdentifier: "emkit_popover_action_remind")
        let remindImageView = remindItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(remindImageView?.image, "未传 icon 时应命中内置默认 SF Symbol 映射")

        let unknownItem = findSubview(in: popover, accessibilityIdentifier: "emkit_popover_action_unknown_biz")
        let unknownImageView = unknownItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(unknownImageView?.image, "无效 icon 且未知 id 时应兜底渲染 ellipsis.circle")
    }

    // MARK: - 4. 加号面板（ComposerPlusGridView）三档图标渲染校验

    func testPlusGridRendersIconPriorityCorrectly() {
        let customImage = makeSolidImage(color: .systemGreen)
        let customPlusId = "custom_plus_icon_view"

        // 构造加号面板测试动作（覆盖自定义视图、真实图片、SF Symbol 与内置默认映射）
        let actions: [KitAction] = [
            KitAction(
                id: "plus_custom",
                label: "自定义入口",
                icon: "bolt",
                iconImage: customImage,
                iconViewBuilder: {
                    let dot = UIView()
                    dot.backgroundColor = .systemRed
                    dot.accessibilityIdentifier = customPlusId
                    return dot
                },
                placement: .plusGrid
            ),
            KitAction(
                id: "plus_image",
                label: "图片入口",
                icon: "bolt",
                iconImage: customImage,
                placement: .plusGrid
            ),
            KitAction(
                id: "plus_symbol",
                label: "符号入口",
                icon: "paperplane",
                placement: .plusGrid
            ),
            KitAction(
                id: "favorite",
                label: "收藏夹",
                icon: nil,
                placement: .plusGrid
            ),
        ]

        let plusView = ComposerPlusGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 240))
        plusView.configure(actions: actions, theme: .default)
        plusView.layoutIfNeeded()

        // 1) 自定义 UIView 优先挂载
        let customItem = findSubview(in: plusView, accessibilityIdentifier: "emkit_plus_action_plus_custom")
        XCTAssertNotNil(customItem)
        XCTAssertNotNil(customItem.flatMap { findSubview(in: $0, accessibilityIdentifier: customPlusId) })

        // 2) 真实 UIImage 次优先挂载
        let imageItem = findSubview(in: plusView, accessibilityIdentifier: "emkit_plus_action_plus_image")
        let imageView = imageItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertTrue(imageView?.image === customImage, "加号面板应优先渲染 action.iconImage")

        // 3) SF Symbol 与内置默认映射均可正常渲染非空图像
        let symbolItem = findSubview(in: plusView, accessibilityIdentifier: "emkit_plus_action_plus_symbol")
        let symbolImageView = symbolItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(symbolImageView?.image)

        let fallbackItem = findSubview(in: plusView, accessibilityIdentifier: "emkit_plus_action_favorite")
        let fallbackImageView = fallbackItem.flatMap {
            findSubview(in: $0, accessibilityIdentifier: EMActionIconRenderer.imageViewAccessibilityIdentifier) as? UIImageView
        }
        XCTAssertNotNil(fallbackImageView?.image)
    }
}
