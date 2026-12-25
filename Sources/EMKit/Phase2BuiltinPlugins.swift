import UIKit

// MARK: - 1. 内置消息引用插件（builtin.quote）

/// 引用块在消息气泡中的渲染位置
public enum EMQuotePlacement: String, Sendable, Equatable {
    /// 渲染在气泡上方 `SlotIds.messageBubbleTop`（默认，保持一期/二期既有视觉）
    case top
    /// 渲染在气泡下方 `SlotIds.messageBubbleBottom`
    case bottom
}

/// 内置引用插件：
/// - 长按消息菜单注入「引用」动作
/// - 输入栏上方 `composer.top` 展示引用预览条（可点击关闭）
/// - `beforeSendMiddleware` 自动写入 `ext["msgQuote"]` 与 `message.quote` 并清空引用态
/// - 按 `placement` 配置挂载到 `message.bubbleTop` 或 `message.bubbleBottom` 渲染引用块，点击发出 `Intents.messageQuoteTap` 滚动高亮原消息
@MainActor
public final class BuiltinQuotePlugin: EmPlugin {
    public let id = BuiltinPluginIds.quote
    public let version = EMKitVersion.current

    /// 引用块渲染位置（默认 `.top`，支持 `.bottom`）
    public let placement: EMQuotePlacement

    /// 按会话隔离的待引用消息表：conversationId → QuoteRef
    public private(set) var pendingQuotes: [String: QuoteRef] = [:]

    public init(placement: EMQuotePlacement = .top) {
        self.placement = placement
    }

    /// 供业务或单元测试设置待引用消息
    public func setPendingQuote(_ quote: QuoteRef?, for conversationId: String) {
        if let quote {
            pendingQuotes[conversationId] = quote
        } else {
            pendingQuotes.removeValue(forKey: conversationId)
        }
        NotificationCenter.default.post(
            name: EMKitChatNotifications.refreshUI,
            object: nil,
            userInfo: ["conversationId": conversationId]
        )
    }

    public func onLogout() {
        pendingQuotes.removeAll()
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 长按消息菜单注入「引用」动作
        api.customizeMessageActions { [weak self] ctx, actions in
            var result = actions
            let quoteAction = KitAction(
                id: MessageLongPressActions.reply,
                label: "引用",
                icon: "arrowshape.turn.up.left",
                placement: .menu
            ) { [weak self] in
                guard let self else { return }
                let ref = QuoteRef(
                    msgId: ctx.message.messageId,
                    msgSender: ctx.message.from,
                    msgType: ctx.message.type,
                    msgPreview: ctx.message.previewText
                )
                self.setPendingQuote(ref, for: ctx.conversationId)
            }
            if let copyIdx = result.firstIndex(where: { $0.id == MessageLongPressActions.copy }) {
                result.insert(quoteAction, at: copyIdx + 1)
            } else {
                result.insert(quoteAction, at: 0)
            }
            return result
        }

        // 2. 输入栏上方 composer.top 渲染引用预览条
        api.registerSlotRenderer(for: SlotIds.composerTop, priority: 10) { [weak self] ctx in
            guard let self, let quote = self.pendingQuotes[ctx.conversationId] else { return nil }
            return QuoteComposerPreviewBar(
                quote: quote,
                theme: ctx.kit.theme,
                onClose: { [weak self] in
                    self?.setPendingQuote(nil, for: ctx.conversationId)
                }
            )
        }

        // 3. 发送前中间件：自动写入 ext["msgQuote"] 与 quote 字段，并清空当前会话引用条
        api.addBeforeSendMiddleware { [weak self] message in
            guard let self else { return message }
            let pending = await MainActor.run { self.pendingQuotes[message.conversationId] }
            guard let quote = message.quote ?? pending else { return message }
            var updated = message
            updated.quote = quote
            if let encoded = QuoteCodec.encode(quote) {
                updated.ext[QuoteCodec.extKey] = encoded
            }
            if pending != nil {
                await MainActor.run {
                    self.setPendingQuote(nil, for: message.conversationId)
                }
            }
            return updated
        }

        // 4. 按 placement 配置在 message.bubbleTop 或 message.bubbleBottom 渲染引用块，点击回跳原消息
        let quoteSlotId = (placement == .top) ? SlotIds.messageBubbleTop : SlotIds.messageBubbleBottom
        api.registerSlotRenderer(for: quoteSlotId, priority: 10) { ctx in
            guard let message = ctx.message,
                  let quote = message.quote ?? QuoteCodec.decode(fromStringExt: message.ext) else {
                return nil
            }
            let isOutgoing = message.direction == .send
            return QuoteBubbleBlockView(
                quote: quote,
                isOutgoing: isOutgoing,
                theme: ctx.kit.theme,
                onTap: {
                    Task { @MainActor in
                        let payload = MessageQuoteTapPayload(
                            conversationId: ctx.conversationId,
                            messageId: message.messageId,
                            quotedMessageId: quote.msgId
                        )
                        let consumed = await ctx.kit.intents.emit(Intents.messageQuoteTap, payload)
                        if !consumed {
                            NotificationCenter.default.post(
                                name: EMKitChatNotifications.scrollToMessage,
                                object: nil,
                                userInfo: ["conversationId": ctx.conversationId, "messageId": quote.msgId]
                            )
                        }
                    }
                }
            )
        }

        // 5. 默认绑定 message.quoteTap 意图：通知聊天页滚动高亮原消息
        api.bindIntent(Intents.messageQuoteTap) { payload in
            await MainActor.run {
                NotificationCenter.default.post(
                    name: EMKitChatNotifications.scrollToMessage,
                    object: nil,
                    userInfo: ["conversationId": payload.conversationId, "messageId": payload.quotedMessageId]
                )
            }
        }
    }
}

/// 输入栏上方的引用预览条视图
@MainActor
private final class QuoteComposerPreviewBar: UIView {
    private let onClose: () -> Void

    init(quote: QuoteRef, theme: EMKitTheme, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(frame: .zero)
        backgroundColor = theme.softColor

        let accent = UIView()
        accent.backgroundColor = theme.primaryColor
        accent.layer.cornerRadius = 1.5
        accent.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = "回复 \(quote.msgSender)：\(quote.msgPreview)"
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = theme.mutedColor
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = UIButton(type: .system)
        closeBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeBtn.tintColor = theme.mutedColor
        closeBtn.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false

        addSubview(accent)
        addSubview(label)
        addSubview(closeBtn)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 36),

            accent.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            accent.centerYAnchor.constraint(equalTo: centerYAnchor),
            accent.widthAnchor.constraint(equalToConstant: 3),
            accent.heightAnchor.constraint(equalToConstant: 18),

            label.leadingAnchor.constraint(equalTo: accent.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            closeBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            closeBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 24),
            closeBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func didTapClose() {
        onClose()
    }
}

/// 气泡顶部的引用块视图（点击定位原消息）
@MainActor
private final class QuoteBubbleBlockView: UIControl {
    private let onTap: () -> Void

    init(quote: QuoteRef, isOutgoing: Bool, theme: EMKitTheme, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        backgroundColor = isOutgoing
            ? theme.primaryColor.withAlphaComponent(0.10)
            : theme.softColor
        layer.cornerRadius = 8
        clipsToBounds = true
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        let bar = UIView()
        bar.backgroundColor = theme.primaryColor
        bar.layer.cornerRadius = 1
        bar.isUserInteractionEnabled = false
        bar.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = "\(quote.msgSender)：\(quote.msgPreview)"
        label.font = .systemFont(ofSize: 12)
        label.textColor = theme.mutedColor
        label.numberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(bar)
        addSubview(label)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            bar.widthAnchor.constraint(equalToConstant: 2.5),

            label.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func handleTap() {
        onTap()
    }
}

// MARK: - 2. 内置消息编辑插件（builtin.edit）

/// 内置消息编辑插件：
/// - 己方已发送文本消息长按菜单注入「编辑」动作
/// - 弹出编辑框提交 `Ops.messageEdit`
/// - `message.status` 插槽渲染「已编辑」标注
@MainActor
public final class BuiltinEditPlugin: EmPlugin {
    public let id = BuiltinPluginIds.edit
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 1. 仅对己方文本消息注入「编辑」动作
        api.customizeMessageActions { ctx, actions in
            guard ctx.message.direction == .send, ctx.message.type == .text else { return actions }
            var result = actions
            let editAction = KitAction(
                id: MessageLongPressActions.edit,
                label: "编辑",
                icon: "pencil",
                placement: .menu
            ) {
                guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
                let alert = UIAlertController(title: "编辑消息", message: nil, preferredStyle: .alert)
                alert.addTextField { tf in
                    tf.text = ctx.message.text
                    tf.placeholder = "请输入新的消息内容"
                }
                alert.addAction(UIAlertAction(title: "取消", style: .cancel))
                alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in
                    let newText = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    guard !newText.isEmpty, newText != ctx.message.text else { return }
                    Task { @MainActor in
                        let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
                        do {
                            _ = try await ctx.kit.run(
                                Ops.messageEdit,
                                MessageEditInput(messageId: ctx.message.messageId, text: newText),
                                ctx: opCtx
                            )
                            EMToast.show("消息已编辑", in: vc.view)
                        } catch {
                            EMToast.show("编辑失败：\(error.localizedDescription)", in: vc.view)
                        }
                    }
                })
                vc.present(alert, animated: true)
            }
            result.append(editAction)
            return result
        }

        // 2. 消息状态区域 message.status 渲染「已编辑」角标
        api.registerSlotRenderer(for: SlotIds.messageStatus, priority: 10) { ctx in
            guard let msg = ctx.message, msg.isEdited == true else { return nil }
            let label = UILabel()
            label.text = "已编辑"
            label.font = .systemFont(ofSize: 10.5)
            label.textColor = ctx.kit.theme.mutedColor
            return label
        }
    }
}

// MARK: - 3. 内置消息置顶插件（builtin.pin）

/// 内置消息置顶插件：
/// - 消息长按菜单注入「置顶 / 取消置顶」动作
/// - 聊天页顶部 `chat.banner` 渲染置顶横幅
/// - 点击横幅打开 `PinnedMessagesViewController`（跳转原消息 / 取消置顶）
@MainActor
public final class BuiltinPinPlugin: EmPlugin {
    public let id = BuiltinPluginIds.pin
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 1. 长按菜单注入「置顶 / 取消置顶」
        api.customizeMessageActions { ctx, actions in
            var result = actions
            let pinnedList = SdkBridge.shared.pinnedMessages[ctx.conversationId] ?? []
            let isPinned = (ctx.message.isPinned == true)
                || pinnedList.contains(where: { $0.messageId == ctx.message.messageId })
            let pinAction = KitAction(
                id: MessageLongPressActions.pin,
                label: isPinned ? "取消置顶" : "置顶",
                icon: isPinned ? "pin.slash" : "pin",
                placement: .menu
            ) {
                Task { @MainActor in
                    let opCtx = ctx.kit.makeInternalCtx(flowName: PageIds.chat)
                    let hostView = ctx.viewController?.view ?? ctx.kit.topViewController()?.view
                    do {
                        if isPinned {
                            try await ctx.kit.run(
                                Ops.messageUnpin,
                                MessageUnpinInput(messageId: ctx.message.messageId),
                                ctx: opCtx
                            )
                            if let hostView { EMToast.show("已取消置顶", in: hostView) }
                        } else {
                            _ = try await ctx.kit.run(
                                Ops.messagePin,
                                MessagePinInput(messageId: ctx.message.messageId),
                                ctx: opCtx
                            )
                            if let hostView { EMToast.show("已置顶消息", in: hostView) }
                        }
                    } catch {
                        if let hostView { EMToast.show("操作失败：\(error.localizedDescription)", in: hostView) }
                    }
                }
            }
            result.append(pinAction)
            return result
        }

        // 2. 聊天页顶部 chat.banner 渲染置顶横幅
        api.registerSlotRenderer(for: SlotIds.chatBanner, priority: 10) { ctx in
            let list = SdkBridge.shared.pinnedMessages[ctx.conversationId] ?? []
            guard let latest = list.first else { return nil }
            let previewMsg = SdkBridge.shared.findMessage(messageId: latest.messageId)
            let summary = previewMsg.map { "\($0.from)：\($0.previewText)" } ?? "置顶消息"
            return PinnedBannerView(
                summary: summary,
                count: list.count,
                theme: ctx.kit.theme,
                onTap: {
                    Task { @MainActor in
                        let payload = ChatPinnedBannerTapPayload(
                            conversationId: ctx.conversationId,
                            type: ctx.conversationType
                        )
                        let consumed = await ctx.kit.intents.emit(Intents.chatPinnedBannerTap, payload)
                        if !consumed {
                            Self.openPinnedPage(
                                conversationId: ctx.conversationId,
                                conversationType: ctx.conversationType,
                                from: ctx.viewController ?? ctx.kit.topViewController(),
                                kit: ctx.kit
                            )
                        }
                    }
                }
            )
        }

        // 3. 绑定 chat.pinnedBannerTap 意图
        api.bindIntent(Intents.chatPinnedBannerTap) { payload in
            await MainActor.run {
                let topVC = Kit.shared.topViewController()
                Self.openPinnedPage(
                    conversationId: payload.conversationId,
                    conversationType: payload.type,
                    from: topVC,
                    kit: .shared
                )
            }
        }
    }

    private static func openPinnedPage(
        conversationId: String,
        conversationType: ConversationType,
        from vc: UIViewController?,
        kit: Kit
    ) {
        let page = PinnedMessagesViewController(
            conversationId: conversationId,
            conversationType: conversationType,
            kit: kit
        )
        if let nav = vc?.navigationController {
            nav.pushViewController(page, animated: true)
        } else if let nav = vc as? UINavigationController {
            nav.pushViewController(page, animated: true)
        } else {
            let nav = UINavigationController(rootViewController: page)
            vc?.present(nav, animated: true)
        }
    }
}

/// 聊天页顶部置顶消息横幅视图
@MainActor
private final class PinnedBannerView: UIControl {
    private let onTap: () -> Void

    init(summary: String, count: Int, theme: EMKitTheme, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        backgroundColor = theme.surfaceColor
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        let pinIcon = UIImageView(image: UIImage(systemName: "pin.fill"))
        pinIcon.tintColor = theme.primaryColor
        pinIcon.contentMode = .scaleAspectFit
        pinIcon.isUserInteractionEnabled = false
        pinIcon.translatesAutoresizingMaskIntoConstraints = false

        let textLabel = UILabel()
        textLabel.text = summary
        textLabel.font = .systemFont(ofSize: 13, weight: .medium)
        textLabel.textColor = theme.incomingTextColor
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.isUserInteractionEnabled = false
        textLabel.translatesAutoresizingMaskIntoConstraints = false

        let countLabel = UILabel()
        countLabel.text = count > 1 ? "\(count)条置顶 ›" : "查看 ›"
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = theme.mutedColor
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countLabel.isUserInteractionEnabled = false
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        let bottomLine = UIView()
        bottomLine.backgroundColor = theme.lineColor
        bottomLine.isUserInteractionEnabled = false
        bottomLine.translatesAutoresizingMaskIntoConstraints = false

        addSubview(pinIcon)
        addSubview(textLabel)
        addSubview(countLabel)
        addSubview(bottomLine)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 40),

            pinIcon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            pinIcon.centerYAnchor.constraint(equalTo: centerYAnchor),
            pinIcon.widthAnchor.constraint(equalToConstant: 15),
            pinIcon.heightAnchor.constraint(equalToConstant: 15),

            textLabel.leadingAnchor.constraint(equalTo: pinIcon.trailingAnchor, constant: 8),
            textLabel.trailingAnchor.constraint(lessThanOrEqualTo: countLabel.leadingAnchor, constant: -8),
            textLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            countLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            bottomLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }

    @objc private func handleTap() {
        onTap()
    }
}

// MARK: - 4. 内置消息转发与多选插件（builtin.forward）

/// 内置消息转发与多选插件：
/// - 消息长按菜单注入「转发」与「多选」动作
/// - 全局注册 `MessageTypeIds.combine` 合并转发卡片渲染器
/// - 绑定 `Intents.messageCombineTap` 打开 `CombineDetailViewController`
@MainActor
public final class BuiltinForwardPlugin: EmPlugin {
    public let id = BuiltinPluginIds.forward
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        // 1. 长按菜单注入「转发」和「多选」
        api.customizeMessageActions { ctx, actions in
            var result = actions
            let forwardAction = KitAction(
                id: MessageLongPressActions.forward,
                label: "转发",
                icon: "arrowshape.turn.up.right",
                placement: .menu
            ) {
                guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
                let picker = ForwardTargetViewController(kit: ctx.kit) { targets in
                    Task { @MainActor in
                        let opCtx = ctx.kit.makeInternalCtx(flowName: FlowNames.messageForwardFlow)
                        do {
                            _ = try await ctx.kit.run(
                                Ops.messageForward,
                                MessageForwardInput(messageIds: [ctx.message.messageId], targets: targets),
                                ctx: opCtx
                            )
                            EMToast.show("已转发到 \(targets.count) 个会话", in: vc.view)
                        } catch {
                            EMToast.show("转发失败：\(error.localizedDescription)", in: vc.view)
                        }
                    }
                }
                let nav = UINavigationController(rootViewController: picker)
                vc.present(nav, animated: true)
            }

            let multiSelectAction = KitAction(
                id: MessageLongPressActions.multiSelect,
                label: "多选",
                icon: "checkmark.circle",
                placement: .menu
            ) {
                NotificationCenter.default.post(
                    name: EMKitChatNotifications.enterMultiSelect,
                    object: nil,
                    userInfo: ["conversationId": ctx.conversationId, "messageId": ctx.message.messageId]
                )
            }

            result.append(forwardAction)
            result.append(multiSelectAction)
            return result
        }

        // 2. 全局注册合并转发消息气泡渲染器
        try api.registerMessageRenderer(for: MessageTypeIds.combine) { message in
            guard let combine = message.combine else { return nil }
            return CombineCardBubbleView(combine: combine, theme: Kit.shared.theme)
        }

        // 3. 绑定 message.combineTap 意图：打开聊天记录详情页
        api.bindIntent(Intents.messageCombineTap) { payload in
            await MainActor.run {
                guard let vc = Kit.shared.topViewController() else { return }
                let msg = SdkBridge.shared.findMessage(messageId: payload.messageId)
                let detailVC = CombineDetailViewController(
                    messageId: payload.messageId,
                    title: msg?.combine?.title ?? "聊天记录",
                    kit: .shared
                )
                if let nav = vc.navigationController {
                    nav.pushViewController(detailVC, animated: true)
                } else {
                    vc.present(UINavigationController(rootViewController: detailVC), animated: true)
                }
            }
        }
    }
}

/// 微信风格合并转发卡片气泡视图
@MainActor
public final class CombineCardBubbleView: UIView {
    public init(combine: CombineBody, theme: EMKitTheme) {
        super.init(frame: .zero)
        backgroundColor = theme.surfaceColor
        layer.cornerRadius = 12
        layer.borderWidth = 0.8
        layer.borderColor = theme.lineColor.cgColor
        clipsToBounds = true

        let titleLabel = UILabel()
        titleLabel.text = combine.title.isEmpty ? "聊天记录" : combine.title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = theme.incomingTextColor
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let summaryLabel = UILabel()
        summaryLabel.text = combine.summary.isEmpty ? "点击查看聊天记录详情" : combine.summary
        summaryLabel.font = .systemFont(ofSize: 12.5)
        summaryLabel.textColor = theme.mutedColor
        summaryLabel.numberOfLines = 3
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false

        let divider = UIView()
        divider.backgroundColor = theme.lineColor
        divider.translatesAutoresizingMaskIntoConstraints = false

        let footerLabel = UILabel()
        footerLabel.text = "聊天记录"
        footerLabel.font = .systemFont(ofSize: 11)
        footerLabel.textColor = theme.mutedColor
        footerLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(summaryLabel)
        addSubview(divider)
        addSubview(footerLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 232),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            summaryLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            summaryLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            summaryLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

            divider.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            divider.heightAnchor.constraint(equalToConstant: 0.5),

            footerLabel.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 6),
            footerLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            footerLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard 初始化") }
}

// MARK: - 5. 内置消息举报插件（builtin.report）

/// 内置消息举报插件：
/// - 消息长按菜单注入「举报」动作
/// - 打开 `ReportMessageViewController` 选择举报类别并提交 `Ops.messageReport`
@MainActor
public final class BuiltinReportPlugin: EmPlugin {
    public let id = BuiltinPluginIds.report
    public let version = EMKitVersion.current

    public init() {}

    public func install(api: EmPluginAPI) throws {
        api.customizeMessageActions { ctx, actions in
            var result = actions
            let reportAction = KitAction(
                id: MessageLongPressActions.report,
                label: "举报",
                icon: "exclamationmark.triangle",
                style: .destructive,
                placement: .menu
            ) {
                guard let vc = ctx.viewController ?? ctx.kit.topViewController() else { return }
                let reportVC = ReportMessageViewController(messageId: ctx.message.messageId, kit: ctx.kit)
                let nav = UINavigationController(rootViewController: reportVC)
                vc.present(nav, animated: true)
            }
            result.append(reportAction)
            return result
        }
    }
}
