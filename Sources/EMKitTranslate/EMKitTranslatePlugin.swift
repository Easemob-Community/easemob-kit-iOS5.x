import EMKit
import UIKit

// MARK: - 独立 SPM 外部插件：EMKitTranslate（id: "plugin.translate"）

/// 宿主自定义翻译回调：传入原消息与目标语言代码，返回译文字符串
public typealias TranslateProvider = @Sendable (Message, String) async throws -> String

/// 消息翻译插件（独立 SPM Product：`EMKitTranslate`）：
/// - 支持构造注入 `translateProvider` 自定义接管（未传时默认调用 `Ops.messageTranslate` 走环信 SDK）
/// - 若环信应用未开通翻译服务，优雅发出 `EventNames.feedback` 并弹出提示，不崩溃
/// - 文本消息长按菜单注入「翻译 / 收起译文」动作
/// - 气泡下方 `message.bubbleBottom`（priority: 40）渲染译文卡片（含目标语言与「收起」按钮）
@MainActor
public final class EMKitTranslatePlugin: EmPlugin {
    /// 插件唯一标识
    public let id = "plugin.translate"
    /// 插件版本号
    public let version = EMKitVersion.current

    /// 默认目标翻译语言代码（如 "zh-Hans" / "en"）
    public let targetLanguage: String
    /// 宿主可选注入的自定义翻译提供器
    public let translateProvider: TranslateProvider?

    public init(
        targetLanguage: String = "zh-Hans",
        translateProvider: TranslateProvider? = nil
    ) {
        self.targetLanguage = targetLanguage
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

        // 2. 气泡下方 message.bubbleBottom 渲染译文卡片（含收起按钮）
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
