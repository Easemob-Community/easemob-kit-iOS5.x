import EMKit
import UIKit

// MARK: - 独立 SPM 外部插件：EMKitTranslate（id: "plugin.translate"）

/// 宿主自定义翻译回调：传入原消息与目标语言代码，返回译文字符串
public typealias TranslateProvider = @Sendable (Message, String) async throws -> String

/// 译文展示布局样式
public enum EMTranslateDisplayStyle: String, Sendable, Equatable {
    /// 渲染在消息气泡下方独立卡片 `SlotIds.messageBubbleBottom`（默认，向后兼容）
    case belowBubble
    /// 通过 `registerMessageRendererWithContext` 包装原文与译文在同一气泡内，带分割线与 `Translated` 标注
    case insideBubble
}

/// 消息翻译插件（独立 SPM Product：`EMKitTranslate`）：
/// - 支持构造注入 `translateProvider` 自定义接管（未传时默认调用 `Ops.messageTranslate` 走环信 SDK）
/// - 支持 `style` 切换气泡下方卡片（`.belowBubble`）或气泡内置分割线译文（`.insideBubble`）
/// - 若环信应用未开通翻译服务，优雅发出 `EventNames.feedback` 并弹出提示，不崩溃
/// - 文本消息长按菜单注入「翻译 / 收起译文」动作
@MainActor
public final class EMKitTranslatePlugin: EmPlugin {
    /// 插件唯一标识
    public let id = "plugin.translate"
    /// 插件版本号
    public let version = EMKitVersion.current

    /// 默认目标翻译语言代码（如 "zh-Hans" / "en"）
    public let targetLanguage: String
    /// 译文展示样式（默认 `.belowBubble`，支持 `.insideBubble`）
    public let style: EMTranslateDisplayStyle
    /// 宿主可选注入的自定义翻译提供器
    public let translateProvider: TranslateProvider?

    public init(
        targetLanguage: String = "zh-Hans",
        style: EMTranslateDisplayStyle = .belowBubble,
        translateProvider: TranslateProvider? = nil
    ) {
        self.targetLanguage = targetLanguage
        self.style = style
        self.translateProvider = translateProvider
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 文本消息长按菜单注入「翻译 / 收起译文」动作
        api.customizeMessageActions { [weak self] ctx, actions in
            guard let self, ctx.message.type == .text else { return actions }
            var result = actions
            let existing = SdkBridge.shared.translations[ctx.message.messageId] ?? ctx.message.translation
            let isTranslated = existing != nil
            let translateAction = KitAction(
                id: MessageLongPressActions.translate,
                label: isTranslated ? "收起译文" : "翻译",
                icon: "globe",
                placement: .menu
            ) { [weak self] in
                guard let self else { return }
                if isTranslated {
                    SdkBridge.shared.clearMessageTranslation(messageId: ctx.message.messageId)
                } else {
                    self.performTranslate(ctx: ctx)
                }
            }
            result.append(translateAction)
            return result
        }

        // 2. 按 style 挂载译文视图：.belowBubble 挂载气泡下方插槽；.insideBubble 通过上下文渲染器包装在同一气泡内
        switch style {
        case .belowBubble:
            api.registerSlotRenderer(for: SlotIds.messageBubbleBottom, priority: 40) { ctx in
                guard let message = ctx.message,
                      let translation = SdkBridge.shared.translations[message.messageId] ?? message.translation,
                      !translation.translatedText.isEmpty else {
                    return nil
                }
                return TranslationCardView(
                    translation: translation,
                    theme: ctx.kit.theme,
                    onCollapse: {
                        SdkBridge.shared.clearMessageTranslation(messageId: message.messageId)
                    }
                )
            }
        case .insideBubble:
            try api.registerMessageRendererWithContext(for: MessageTypeIds.text) { ctx in
                let message = ctx.message
                guard let translation = SdkBridge.shared.translations[message.messageId] ?? message.translation,
                      !translation.translatedText.isEmpty else {
                    // 未翻译消息返回 nil，自动回退 Kit 默认文本气泡
                    return nil
                }
                return InsideBubbleTranslationView(
                    context: ctx,
                    translation: translation,
                    onCollapse: {
                        SdkBridge.shared.clearMessageTranslation(messageId: message.messageId)
                    }
                )
            }
        }
    }

    /// 执行消息翻译：优先调用自定义 `translateProvider`，否则走 `Ops.messageTranslate`
    private func performTranslate(ctx: MessageActionContext) {
        let message = ctx.message
        let lang = targetLanguage
        let provider = translateProvider
        Task { @MainActor in
            let hostView = ctx.viewController?.view ?? ctx.kit.topViewController()?.view
            do {
                if let provider {
                    let translatedText = try await provider(message, lang)
                    let result = TranslationResult(
                        messageId: message.messageId,
                        languageCode: lang,
                        translatedText: translatedText
                    )
                    SdkBridge.shared.applyMessageTranslation(result)
                } else {
                    let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
                    let out = try await ctx.kit.run(
                        Ops.messageTranslate,
                        MessageTranslateInput(messageId: message.messageId, targetLanguages: [lang]),
                        ctx: opCtx
                    )
                    SdkBridge.shared.applyMessageTranslation(out.result)
                }
            } catch {
                // 未开通翻译服务或网络异常时优雅反馈
                ctx.kit.emitEvent(
                    EventNames.feedback,
                    payload: FeedbackPayload(kind: "warning", messageKey: "translate.unavailable")
                )
                if let hostView {
                    EMToast.show("翻译暂不可用：\(error.localizedDescription)", in: hostView)
                }
            }
        }
    }
}

// MARK: - 气泡下方译文卡片视图

/// 展示消息译文内容与「收起」按钮的圆角卡片
@MainActor
private final class TranslationCardView: UIView {
    private let onCollapse: () -> Void

    init(translation: TranslationResult, theme: EMKitTheme, onCollapse: @escaping () -> Void) {
        self.onCollapse = onCollapse
        super.init(frame: .zero)
        backgroundColor = theme.surfaceColor
        layer.cornerRadius = 10
        layer.borderWidth = 0.8
        layer.borderColor = theme.lineColor.cgColor

        let headerLabel = UILabel()
        headerLabel.text = "译文 · \(translation.languageCode)"
        headerLabel.font = .systemFont(ofSize: 11, weight: .medium)
        headerLabel.textColor = theme.primaryColor
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        let collapseBtn = UIButton(type: .system)
        collapseBtn.setTitle("收起", for: .normal)
        collapseBtn.setTitleColor(theme.mutedColor, for: .normal)
        collapseBtn.titleLabel?.font = .systemFont(ofSize: 11.5)
        collapseBtn.addTarget(self, action: #selector(didTapCollapse), for: .touchUpInside)
        collapseBtn.translatesAutoresizingMaskIntoConstraints = false

        let bodyLabel = UILabel()
        bodyLabel.text = translation.translatedText
        bodyLabel.font = .systemFont(ofSize: 13.5)
        bodyLabel.textColor = theme.incomingTextColor
        bodyLabel.numberOfLines = 0
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(headerLabel)
        addSubview(collapseBtn)
        addSubview(bodyLabel)

        NSLayoutConstraint.activate([
            headerLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            headerLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),

            collapseBtn.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            collapseBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            collapseBtn.leadingAnchor.constraint(greaterThanOrEqualTo: headerLabel.trailingAnchor, constant: 8),

            bodyLabel.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 4),
            bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            bodyLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func didTapCollapse() {
        onCollapse()
    }
}

// MARK: - 气泡内置原文 + 分割线 + 译文 + Translated 标注视图

/// 当 `EMKitTranslatePlugin(style: .insideBubble)` 时，将原文、分割线、译文与 `Translated` 标注统一封装在同一气泡内
@MainActor
private final class InsideBubbleTranslationView: UIView {
    private let onCollapse: () -> Void

    init(context: EMMessageRenderContext, translation: TranslationResult, onCollapse: @escaping () -> Void) {
        self.onCollapse = onCollapse
        super.init(frame: .zero)
        let theme = context.kit.theme
        let isOutgoing = context.isOutgoing

        accessibilityIdentifier = "emkit_translate_inside_bubble"
        backgroundColor = isOutgoing ? theme.outgoingBubbleColor : theme.incomingBubbleColor
        layer.cornerRadius = theme.bubbleCornerRadius
        if theme.bubbleUniformCorners {
            layer.maskedCorners = [
                .layerMinXMinYCorner, .layerMaxXMinYCorner,
                .layerMinXMaxYCorner, .layerMaxXMaxYCorner,
            ]
        } else {
            layer.maskedCorners = isOutgoing
                ? [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                : [.layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        }
        layer.borderWidth = isOutgoing ? 0 : 0.8
        layer.borderColor = theme.lineColor.cgColor
        clipsToBounds = true

        let primaryTextColor = isOutgoing ? theme.outgoingTextColor : theme.incomingTextColor
        let secondaryTextColor = isOutgoing ? theme.outgoingTextColor.withAlphaComponent(0.76) : theme.mutedColor

        // 原文视图：优先复用 Kit 传入的 defaultView，未提供时自建原文标签
        let originalView: UIView
        if let provided = context.defaultView {
            originalView = provided
        } else {
            let lbl = UILabel()
            lbl.text = context.message.text ?? ""
            lbl.font = .systemFont(ofSize: 15)
            lbl.textColor = primaryTextColor
            lbl.numberOfLines = 0
            originalView = lbl
        }

        // 气泡内分割线
        let divider = UIView()
        divider.backgroundColor = isOutgoing
            ? theme.outgoingTextColor.withAlphaComponent(0.28)
            : theme.lineColor
        divider.accessibilityIdentifier = "emkit_translate_inside_divider"
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 0.6).isActive = true

        // 译文正文
        let translatedLabel = UILabel()
        translatedLabel.text = translation.translatedText
        translatedLabel.font = .systemFont(ofSize: 14.5)
        translatedLabel.textColor = primaryTextColor
        translatedLabel.numberOfLines = 0
        translatedLabel.accessibilityIdentifier = "emkit_translate_inside_text"

        // 底部 Translated 标注 + 收起按钮
        let footerRow = UIStackView()
        footerRow.axis = .horizontal
        footerRow.alignment = .center
        footerRow.spacing = 6

        let tagLabel = UILabel()
        tagLabel.text = "Translated · \(translation.languageCode)"
        tagLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        tagLabel.textColor = secondaryTextColor
        tagLabel.accessibilityIdentifier = "emkit_translate_inside_tag"

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let collapseBtn = UIButton(type: .system)
        collapseBtn.setTitle("收起", for: .normal)
        collapseBtn.setTitleColor(secondaryTextColor, for: .normal)
        collapseBtn.titleLabel?.font = .systemFont(ofSize: 10.5)
        collapseBtn.addTarget(self, action: #selector(didTapCollapse), for: .touchUpInside)

        footerRow.addArrangedSubview(tagLabel)
        footerRow.addArrangedSubview(spacer)
        footerRow.addArrangedSubview(collapseBtn)

        let stack = UIStackView(arrangedSubviews: [originalView, divider, translatedLabel, footerRow])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func didTapCollapse() {
        onCollapse()
    }
}
