# EMKit 自定义与扩展指南 (iOS)

本文档面向基于 **EMKit (`0.3.3`)** 进行深度品牌化与业务定制的 iOS 开发者，系统介绍 EMKit 的**五档 UI 定制体系**、**四档行为介入体系**、**多渲染器有序叠加插槽系统**、**消息管道与全局渲染器**、**路由与流程步骤编排**以及**二期内置插件与独立 SPM 外部插件开发与冲突治理**。

---

## 目录

- [自定义能力速查表](#自定义能力速查表)
- [第 1 档：主题 Token 覆写](#第-1-档主题-token-覆写)
- [第 2 档：内置交互与呈现配置](#第-2-档内置交互与呈现配置)
- [第 3–4 档：菜单动作定制与自定义呈现器](#第-34-档菜单动作定制与自定义呈现器)
- [第 5 档：UIView / SwiftUI 局部插槽与整页替换](#第-5-档uiview--swiftui-局部插槽与整页替换)
- [消息中间件管道与全局渲染器（端到端位置地图卡片案例）](#消息中间件管道与全局渲染器端到端位置地图卡片案例)
- [Op 四档介入、意图改绑、流程编排与数据层写入](#op-四档介入意图改绑流程编排与数据层写入)
- [插件开发与冲突治理](#插件开发与冲突治理)

---

## 自定义能力速查表

EMKit 将 UI 定制与业务行为介入解耦为两套由浅入深的体系，所有公开标识符均由 `Catalog.swift` 统一定义：

### 五档 UI 定制

| 档位 | 定制范围 | 核心 API / 标识符 | 典型场景 |
| --- | --- | --- | --- |
| **第 1 档** | 品牌色与基础视觉 Token | `EMKitTheme`、`KitConfig(theme:)`、`theme.applyNavigationBarAppearance(to:)` | 覆写默认翡翠绿 `#0E8A78` 品牌色、气泡色、背景色与圆角 |
| **第 2 档** | 内置交互触发与呈现样式 | 长按菜单（气泡/底部面板）、会话操作（侧滑/长按）、`KitActionPlacement` | 保持默认业务逻辑，按偏好调整交互触发与呈现风格 |
| **第 3 档** | 菜单与面板动作列表 | `Kit.shared.customizeActions(for:customizer:)`、`ActionListIds`、`KitAction` | 增删改查加号面板、消息长按、会话操作、资料页动作 |
| **第 4 档** | 自定义动作呈现器 | `Kit.shared.resolveActions(for:defaults:)` + 宿主自绘菜单并回调 `action.perform()` | 用业务自己的弹出菜单/气泡浮层绘制动作列表，业务逻辑仍由 Kit 执行 |
| **第 5 档** | 局部渲染插槽与整页替换 | `registerMessageRenderer(for:renderer:)`、`registerSlotRenderer(for:priority:renderer:)`、`makeSlotView(_:)`、`SlotIds`、`HostStep<T>` | 用 `UIView` 或 SwiftUI `View` 定制消息气泡、在同一插槽有序叠加多个插件视图（如 Reaction + Thread + Translate），或用宿主页面替换流程中的整页 |

### 二期独立 SPM 插件产品（按需集成）

从 `0.3.0` 起，`Package.swift` 暴露 4 个独立 library product：`EMKit`（核心库 + 11 个内置插件）、`EMKitReaction`、`EMKitThread`、`EMKitTranslate`。宿主按需勾选产品并在 `KitConfig(plugins:)` 中显式注入：

```swift
import EMKit
import EMKitReaction
import EMKitThread
import EMKitTranslate

let config = KitConfig(
    tokenProvider: { userId in try await MyAppServer.fetchToken(userId: userId) },
    plugins: [
        EMKitReactionPlugin(),
        EMKitThreadPlugin(),
        EMKitTranslatePlugin(targetLanguage: "zh-Hans"), // 也支持传入 translateProvider 自定义接管
    ]
)
Kit.shared.setup(config: config)
```

### 四档行为介入

| 档位 | 介入方式 | 核心 API | 典型场景 |
| --- | --- | --- | --- |
| **第 0 档** | 不配置（默认） | 直接使用 Kit 内置 Op 与流程 | 开箱即用 |
| **第 1 档** | 观察结果 | `Kit.shared.on(_:listener:)`、`Kit.shared.onEvent(_:listener:)` | 埋点上报、同步本地业务状态 |
| **第 2 档** | 洋葱式拦截 | `Kit.shared.intercept(_:fn:)` | 改写输入参数、前置风控校验、加工返回结果或抛出 `KitError.cancelled` 取消 |
| **第 3 档** | 替换实现 | `Kit.shared.override(_:impl:)`、`intents.bind(_:_:)`、`flows[...]` | 用业务 AppServer 替换模糊搜索、替换位置查看页、改绑点击路由、编排流程步骤 |

---

## 第 1 档：主题 Token 覆写

EMKit 内置默认主题 `EMKitTheme.default` 采用翡翠绿（`#0E8A78`）+ 浅灰绿背景（`#F2F5F4`）+ 纯白卡片（`#FFFFFF`）。你可以直接修改任意 Token 并在 `Kit.shared.setup(config:)` 时一次性注入：

```swift
import UIKit
import EMKit

var brandTheme = EMKitTheme.default
// 覆写默认翡翠绿 #0E8A78 为品牌深海蓝
brandTheme.primaryColor = UIColor(red: 0.08, green: 0.42, blue: 0.85, alpha: 1)
brandTheme.outgoingBubbleColor = UIColor(red: 0.08, green: 0.42, blue: 0.85, alpha: 1)
brandTheme.incomingBubbleColor = .white
brandTheme.outgoingTextColor = .white
brandTheme.incomingTextColor = UIColor(red: 0.09, green: 0.13, blue: 0.16, alpha: 1)
brandTheme.backgroundColor = UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
brandTheme.surfaceColor = .white
brandTheme.mutedColor = UIColor(red: 0.48, green: 0.53, blue: 0.58, alpha: 1)
brandTheme.lineColor = UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 1)
brandTheme.softColor = UIColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 1)
brandTheme.badgeColor = UIColor(red: 0.90, green: 0.28, blue: 0.30, alpha: 1)
brandTheme.bubbleCornerRadius = 14

let config = KitConfig(
    tokenProvider: { userId in
        try await MyAppServer.fetchEasemobToken(userId: userId)
    },
    theme: brandTheme
)
Kit.shared.setup(config: config)
```

若宿主自行创建了 `UINavigationController` 并推入 EMKit 页面，可调用：

```swift
Kit.shared.theme.applyNavigationBarAppearance(to: myNavigationController)
```

使导航栏背景、标题色、返回按钮 tint 与当前主题保持一致。

#### 实拍效果对比

| 默认翡翠绿主题（`#0E8A78`） | 第 1 档主题 Token 覆写（品牌深海蓝 `#2563EB` + 圆角 14） |
| :---: | :---: |
| <img src="images/06_chat.png" width="260" alt="默认翡翠绿聊天页" /> | <img src="images/custom/custom_01_theme_brand.png" width="260" alt="品牌深海蓝主题聊天页" /> |

---

## 第 2 档：内置交互与呈现配置

EMKit 将每次交互拆解为相互独立的三个维度：**动作（`KitAction`）**、**触发方式（Trigger）**与**呈现样式（Presenter）**。

在 `0.2.4` 中，内置交互默认约定如下：
- **消息操作**：默认通过 **长按气泡** 触发底部操作面板（`UIAlertController(.actionSheet)`），包含复制、撤回（己方发送消息）、删除以及后续期预留入口（引用、转发、多选、翻译、举报等）；单击气泡执行内容交互（图片全屏预览、视频下载/全屏播放、语音下载/播放、文件下载/系统文档预览、位置查看、名片跳转）。
- **会话列表操作**：默认提供 **左滑操作（trailingSwipe）** 展示「置顶 / 取消置顶」「免打扰 / 取消免打扰」「删除（带二次确认）」，与 `ActionListIds.conversationSwipe` / `ActionListIds.conversationLongPress` 对应。
- **动作放置位（`KitActionPlacement`）**：统一使用 `.menu`、`.leadingSwipe`、`.trailingSwipe`、`.plusGrid`、`.header` 标记动作所属区域。

> **版本说明**：若需要把消息长按面板切换为自定义气泡浮层菜单，或把会话列表操作改为长按弹出，当前 `0.2.4` 可结合下方第 3–4 档的 `ActionListIds`、`resolveActions(for:defaults:)` 与 `Intents.messageLongPress` / `Intents.conversationLongPress` 实现；后续次版本将在此基础上继续补充内置气泡菜单 Presenter 的一键配置开关。

---

## 第 3–4 档：菜单动作定制与自定义呈现器

### 第 3 档：定制动作列表（`customizeActions`）

EMKit 所有内置动作列表均通过 `ActionListIds` 标识：
- `ActionListIds.composerPlus`（聊天页 4×2 分页加号面板，默认 9 项）
- `ActionListIds.messageLongPress`（消息长按菜单）
- `ActionListIds.conversationLongPress` / `ActionListIds.conversationSwipe`（会话长按 / 侧滑）
- `ActionListIds.chatHeaderActions`（聊天页标题栏）
- `ActionListIds.userProfileActions`、`ActionListIds.groupDetailActions`、`ActionListIds.groupMemberActions`

通过 `Kit.shared.customizeActions(for:customizer:)` 可以对默认动作列表进行**过滤、排序、修改文案或追加自定义业务动作**：

```swift
// 示例：定制聊天页加号面板——隐藏“语音通话/视频通话”，并在末尾追加“发送订单”业务入口
Kit.shared.customizeActions(for: ActionListIds.composerPlus) { defaults in
    var items = defaults.filter { action in
        action.id != ComposerPlusActions.callAudio && action.id != ComposerPlusActions.callVideo
    }

    let sendOrderAction = KitAction(
        id: "host.sendOrder",
        label: "发送订单",
        icon: "doc.text.fill",
        style: .primary,
        placement: .plusGrid,
        visible: true
    ) {
        // 点击时触发宿主业务选单逻辑
        MyOrderRouter.presentOrderPicker()
    }
    items.append(sendOrderAction)
    return items
}
```

也可以将某一项的 `visible` 设为 `false` 来隐藏它；`Kit.shared.resolveActions(for:defaults:)` 会依次执行所有定制器并自动过滤掉 `visible == false` 的项。

#### 实拍效果对比

| 默认加号面板（9 项，含语音/视频通话） | 第 3 档 `customizeActions` 定制（隐藏音视频 + 追加「发送订单」） |
| :---: | :---: |
| <img src="images/08_chat_plus.png" width="260" alt="默认加号面板" /> | <img src="images/custom/custom_02_plus_actions.png" width="260" alt="定制加号面板（追加发送订单）" /> |

### 第 4 档：自绘呈现器（保留 Kit 业务逻辑）

当你需要完全自绘气泡弹出菜单或自定义底部抽屉时，只需让 Kit 计算最终可见动作列表，宿主负责绘制 UI 并在点击时调用 `action.perform()`：

```swift
@MainActor
func presentCustomPopoverMenu(
    for listId: String,
    defaults: [KitAction],
    anchorView: UIView,
    from controller: UIViewController
) {
    // 1. 交给 Kit 执行全部插件与宿主注册的 customizeActions 规则
    let actions = Kit.shared.resolveActions(for: listId, defaults: defaults)

    // 2. 宿主用自己的气泡浮层组件绘制按钮，点击时直接触发 action.perform()
    let menu = MyCustomBubbleMenu(actions: actions) { tappedAction in
        tappedAction.perform()
    }
    menu.show(from: anchorView, in: controller.view)
}
```

---

## 第 5 档：UIView / SwiftUI 局部插槽与整页替换

### 1. 消息气泡与局部插槽（同时支持 `UIView` 与 SwiftUI `View`）

EMKit 在 `Catalog.swift` 中统一定义了全部标准插槽 ID（`SlotIds`）：
- `SlotIds.messageBubbleTop`（气泡上方）
- `SlotIds.messageBubbleBottom`（气泡下方，如表情回应）
- `SlotIds.messageStatus`（消息状态区域）
- `SlotIds.composerTop`（输入框上方，如引用预览）
- `SlotIds.composerBottom`（输入框下方）
- `SlotIds.conversationItemTrailing`（会话列表项右侧）
- `SlotIds.chatBanner`（聊天页顶部横幅）

在 `0.2.4` 中：
- **全局消息气泡渲染插槽**已通过 `Kit.shared.registerMessageRenderer(for:ownerId:replaces:renderer:)` 完整开放。渲染闭包签名为 `@MainActor (Message) -> UIView?`：返回 `nil` 时自动回退到 Kit 默认气泡渲染；返回自定义 `UIView` 时在聊天页与插件中全局生效。
- **SwiftUI 视图零样板接入**：使用 `EMKit` 提供的 `makeSlotView(_:)` 函数，即可把任意 SwiftUI `View` 包装为 `UIView` 返回给插槽：

```swift
import SwiftUI
import EMKit

try Kit.shared.registerMessageRenderer(for: MessageTypeIds.userCard) { message in
    guard let card = message.card else { return nil }
    return makeSlotView(
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(Kit.shared.theme.primaryColor))
                    .frame(width: 36, height: 36)
                    .overlay(
                        Text(String((card.nickname ?? card.userId).prefix(1)))
                            .foregroundColor(.white)
                            .font(.headline)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.nickname ?? card.userId)
                        .font(.system(size: 15, weight: .semibold))
                    Text("ID: \(card.userId)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Divider()
            Text("个人名片")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .frame(width: 220, alignment: .leading)
        .background(Color.white)
        .cornerRadius(12)
    )
}
```

> **提示**：容器级 `header / item / footer` 与 `SlotIds` 对应各区域局部渲染插槽的注册入口已支持通过 `registerSlotRenderer(for:ownerId:priority:renderer:)` 按优先级有序叠加。

#### 实拍效果对比

| 默认聊天页（无额外业务插槽） | 第 5 档局部插槽（`chat.banner` 顶部横幅 + `message.bubbleBottom` 业务标签） |
| :---: | :---: |
| <img src="images/06_chat.png" width="260" alt="默认聊天页" /> | <img src="images/custom/custom_03_slots.png" width="260" alt="顶部横幅与气泡底部业务标签插槽" /> |

### 2. 整页替换（`HostStep<T>` + `KitBaseViewController<T>`）

若要将多步骤流程中的某一整页替换为宿主的自定义页面，只需让宿主页面继承 `KitBaseViewController<T>`，完成时调用 `complete(value)`，然后通过 `HostStep<T>` 替换对应步骤即可（详见下方「流程步骤编排」章节）。

---

## 消息中间件管道与全局渲染器（端到端位置地图卡片案例）

EMKit 提供两条全局生效的消息中间件管道与全局消息渲染器：
- **发消息前中间件**：`Kit.shared.addBeforeSendMiddleware(_:)`，签名为 `@Sendable (Message) async throws -> Message?`。可改写 `message.ext` / 内容，返回 `nil` 表示取消本次发送。
- **收消息后中间件**：`Kit.shared.addAfterReceiveMiddleware(_:)`，签名为 `@Sendable (Message) async throws -> Message?`。可加工消息或补全兜底字段，返回 `nil` 表示过滤丢弃该消息。
- **全局消息渲染器**：`Kit.shared.registerMessageRenderer(for:renderer:)`，按 `MessageTypeIds`（如 `MessageTypeIds.location`、`MessageTypeIds.userCard`）注册一次，收发双方统一生效。

### 完整端到端案例：位置静态地图卡片（收发双方向统一渲染）

以下代码直接取材自真实 Demo 接入实践：发送位置前自动在 `ext["thumbnailUrl"]` 写入静态地图图 URL；接收对端位置消息时若缺少 `thumbnailUrl` 则自动兜底补齐；通过 `registerMessageRenderer(for: MessageTypeIds.location)` 用微信风静态地图卡片渲染气泡；并覆写 `Ops.locationView` 接管点击查看行为。

```swift
import UIKit
import EMKit

// 1. 构造静态地图缩略图 URL（生产环境可替换为高德/腾讯/苹果地图静态图服务）
let buildMapThumbUrl: @Sendable (Location) -> String = { loc in
    let encodedName = (loc.name ?? "位置")
        .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    return "https://your-map-server.example.com/api/static-map?lat=\(loc.latitude)&lng=\(loc.longitude)&name=\(encodedName)"
}

// 2. 发送前中间件：自动补充 ext["thumbnailUrl"]，确保对端也能直接读取同一张地图缩略图
Kit.shared.addBeforeSendMiddleware { message in
    guard message.type == .location, let loc = message.location else { return message }
    var updated = message
    if updated.ext["thumbnailUrl"]?.isEmpty ?? true {
        updated.ext["thumbnailUrl"] = buildMapThumbUrl(loc)
    }
    return updated
}

// 3. 接收后中间件：若对端客户端未带 thumbnailUrl，收方本地自动兜底补齐
Kit.shared.addAfterReceiveMiddleware { message in
    guard message.type == .location, let loc = message.location else { return message }
    var updated = message
    if updated.ext["thumbnailUrl"]?.isEmpty ?? true {
        updated.ext["thumbnailUrl"] = buildMapThumbUrl(loc)
    }
    return updated
}

// 4. 注册全局位置消息气泡渲染器（收发双方向统一生效）
try? Kit.shared.registerMessageRenderer(for: MessageTypeIds.location) { message in
    guard let loc = message.location else { return nil }
    let thumb = (message.ext["thumbnailUrl"]?.isEmpty == false)
        ? message.ext["thumbnailUrl"]
        : buildMapThumbUrl(loc)
    return LocationMapCardBubbleView(
        title: loc.name ?? "位置",
        address: loc.address ?? String(format: "%.4f, %.4f", loc.latitude, loc.longitude),
        thumbnailUrl: thumb
    )
}

// 5. 覆写 location.view 操作：点击位置卡片时打开宿主的地图详情页或弹窗
Kit.shared.override(Ops.locationView) { input, _ in
    let loc = input.location
    await MainActor.run {
        MyMapRouter.openMapDetail(
            latitude: loc.latitude,
            longitude: loc.longitude,
            name: loc.name,
            address: loc.address
        )
    }
}
```

配套的 `LocationMapCardBubbleView` 实现：

```swift
/// 微信风格位置消息卡片：上方名称与地址，下方加载静态地图图片
@MainActor
final class LocationMapCardBubbleView: UIView {
    private let titleLabel = UILabel()
    private let addrLabel = UILabel()
    private let mapImageView = UIImageView()

    init(title: String, address: String, thumbnailUrl: String?) {
        super.init(frame: .zero)
        backgroundColor = .white
        layer.cornerRadius = 12
        layer.borderWidth = 0.8
        layer.borderColor = UIColor(red: 228 / 255.0, green: 233 / 255.0, blue: 231 / 255.0, alpha: 1).cgColor
        clipsToBounds = true

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 1)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addrLabel.text = address
        addrLabel.font = .systemFont(ofSize: 11.5)
        addrLabel.textColor = UIColor(red: 126 / 255.0, green: 140 / 255.0, blue: 136 / 255.0, alpha: 1)
        addrLabel.lineBreakMode = .byTruncatingTail
        addrLabel.translatesAutoresizingMaskIntoConstraints = false

        mapImageView.contentMode = .scaleAspectFill
        mapImageView.clipsToBounds = true
        mapImageView.backgroundColor = UIColor(red: 237 / 255.0, green: 243 / 255.0, blue: 241 / 255.0, alpha: 1)
        mapImageView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(addrLabel)
        addSubview(mapImageView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 230),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            addrLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            addrLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            addrLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

            mapImageView.topAnchor.constraint(equalTo: addrLabel.bottomAnchor, constant: 8),
            mapImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mapImageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mapImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            mapImageView.heightAnchor.constraint(equalToConstant: 110),
        ])

        if let urlStr = thumbnailUrl, let url = URL(string: urlStr) {
            Task { [weak self] in
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    self?.mapImageView.image = img
                }
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }
}
```

#### 实拍效果对比

| 默认聊天页气泡 | 消息管道 + `registerMessageRenderer` 位置静态地图卡片（收发双方向） |
| :---: | :---: |
| <img src="images/06_chat.png" width="260" alt="默认聊天页气泡" /> | <img src="images/custom/custom_04_custom_renderer.png" width="260" alt="自定义位置静态地图卡片双方向渲染" /> |

---

## Op 四档介入、意图改绑、流程编排与数据层写入

### 1. Op 四档介入（`on` / `intercept` / `override`）

EMKit 中所有业务动作都是带类型的 `Op<I, O>`（定义在 `Ops` 枚举中，例如 `Ops.messageSend`、`Ops.groupCreate`、`Ops.contactSearchUser` 等）。

```swift
// 1. 观察操作输出（on）：用于埋点或业务同步，不影响原链路
Kit.shared.on(Ops.groupCreate) { input, output in
    print("新建群聊成功: \(input.name), groupId: \(output.groupId)")
}

// 2. 洋葱式拦截（intercept）：可改写输入、前置风控取消、或加工输出
Kit.shared.intercept(Ops.messageSend) { input, next in
    if let text = input.message.text, text.contains("敏感词") {
        throw KitError.cancelled
    }
    let output = try await next(input)
    print("消息发送完成: \(output.message.messageId)")
    return output
}

// 3. 完全替换实现（override）：例如接入业务 AppServer 真模糊搜索好友
Kit.shared.override(Ops.contactSearchUser) { input, _ in
    let list = try await MyAppServer.searchUsers(keyword: input.keyword)
    return ContactSearchUserOutput(items: list)
}
```

### 2. 意图改绑（`intents.bind`）

页面交互会发出命名意图（定义在 `Intents` 枚举中），宿主可以用 `Kit.shared.intents.bind(_:_:)` 接管路由，跳转至宿主自己的业务页面：

```swift
// 点击群成员时，不走默认流程，改为打开宿主业务名片页
Kit.shared.intents.bind(Intents.groupMemberTap) { payload in
    await MainActor.run {
        MyBusinessRouter.openEmployeeProfile(
            groupId: payload.groupId,
            userId: payload.userId
        )
    }
}
```

### 3. 流程步骤编排与宿主页面接入（`EmFlow` / `HostStep<T>`）

多步骤业务（如添加好友 `contactAddFlowName` / `FlowNames.contactAddFlow`）由 `EmFlow` 维护有序步骤列表，支持 `append`、`insertBefore(stepId:step:)`、`insertAfter(stepId:step:)`、`replace(stepId:with:)`、`remove(stepId:)`。

宿主页面通过继承 `KitBaseViewController<T>` 并包装为 `HostStep<T>` 即可无侵入地参与流程：
- 页面正常完成时调用 `complete(value)`，自动出栈并向流程返回 `.ok(value)`；
- 用户点击系统返回按钮、侧滑返回或关闭模态页时，`KitBaseViewController.viewDidDisappear` 通过 `isMovingFromParent || isBeingDismissed` 自动识别并返回 `.back`（会先回调 `willSignalBack()` 供保存草稿）。

```swift
// 1. 编写一个继承 KitBaseViewController<String> 的宿主页面（等价于 presentForResult 约定）
final class RiskVerifyViewController: KitBaseViewController<String> {
    @objc func didPassVerify() {
        // 交回验证凭证，自动推进到下一步
        complete("verify_token_123")
    }
}

// 2. 用 HostStep 包装宿主页面，通过 insertBefore 插入到发送好友申请步骤之前
let verifyStep = HostStep<String>(
    id: "host.riskVerify",
    makeVC: { RiskVerifyViewController() },
    mapOutput: { token, ctx in
        // 将结果写入流程共享上下文（ctx.data）
        ctx.data.reason = "\(ctx.data.reason ?? "") [verified:\(token)]"
    }
)

let flow = Kit.shared.flows[contactAddFlowName]
flow.insertBefore(stepId: "send", step: verifyStep)
// 如需移除某一步或替换某一步：
// flow.remove(stepId: "requestCompose")
// flow.replace(stepId: "userProfile", with: customProfileStep)
```

流程执行由 `EmFlowRunner(flow:adapter:ctx:kit:)` 配合 `UIKitNavAdapter(nav:)` 驱动；流程结束（完成 / 取消 / 失败）后会自动清理会话、弹出流程内推入的全部页面回到入口页，并发出 `FlowEvent` 与 `flow.*` 事件。

### 4. 主动向数据层写入用户资料（`SdkBridge.shared.upsertUsers`）

当宿主通过业务接口拉取到好友或群成员的中文昵称与头像时，随时调用 `upsertUsers(_:)` 按 `userId` 幂等写入内存缓存：

```swift
let users = [
    User(userId: "cn_lin", nickname: "林知夏", avatarUrl: "https://cdn.example.com/lin.png"),
    User(userId: "cn_chen", nickname: "陈小明", avatarUrl: "https://cdn.example.com/chen.png"),
]
SdkBridge.shared.upsertUsers(users)
```

写入后 `SdkBridge` 会自动更新联系人缓存并触发 `ContactListViewController` 重新按 `ContactIndexHelper` 拼音索引分组渲染，不会与后续到达的 SDK 回调产生重复数据。

---

## 插件开发与冲突治理

EMKit 鼓励将地图、音视频通话、表情回应、翻译等扩展能力封装为独立插件（`EmPlugin`），避免修改 Kit 核心源码。

### 1. 插件加载顺序与内置插件

调用 `Kit.shared.setup(config:)` 或 `try Kit.shared.setupStrict(config:)` 时，按以下固定顺序生效：
1. **Kit 内置插件**（默认自动安装）：
   - `builtin.coreUI`（`BuiltinCoreUIPlugin`：`dialog.confirm`、`members.select`、`contact.pick`）
   - `builtin.location`（`BuiltinLocationPlugin`：`location.pick`、`location.view`）
   - `builtin.card`（`BuiltinCardPlugin`：名片消息默认气泡渲染）
   - `builtin.file`（`BuiltinFilePlugin`：`file.pick`）
   - `builtin.media`（`BuiltinMediaPlugin`：`media.pickImage`、`media.pickVideo`、`media.capture`）
   - `builtin.voice`（`BuiltinVoicePlugin`：`voice.record`）
2. **宿主显式传入的 `config.plugins`**（按数组顺序加载，不依赖运行时自动扫描）
3. **宿主在 `setup` 之后注册的 `intercept` / `override` / `customizeActions` 等配置**（优先级最高）

### 2. 编写自定义插件并使用 `replaces` 替换内置插件

以下示例实现一个自定义地图插件，替换内置的 `builtin.location`（`BuiltinPluginIds.location`）：

```swift
import UIKit
import EMKit

@MainActor
public final class AMapLocationPlugin: EmPlugin {
    public let id = "com.example.plugin.amap"
    public let version = "1.0.0"
    /// 显式声明替换内置位置插件（若替换其他第三方插件，也必须在此声明，否则 setupStrict 报错）
    public let replaces: [String] = [BuiltinPluginIds.location]

    private let apiKey: String

    public init(apiKey: String) {
        self.apiKey = apiKey
    }

    public func install(api: EmPluginAPI) throws {
        // 1. 替换选点操作
        try api.register(Ops.locationPick) { _, _ in
            let picked = try await AMapPickerService.pickLocation(apiKey: self.apiKey)
            return LocationPickOutput(location: picked)
        }

        // 2. 替换查看位置操作
        try api.register(Ops.locationView) { input, _ in
            await MainActor.run {
                AMapViewerService.open(location: input.location)
            }
        }

        // 3. 注册自定义位置消息气泡渲染器
        try api.registerMessageRenderer(for: MessageTypeIds.location) { message in
            guard let loc = message.location else { return nil }
            return AMapBubbleView(location: loc)
        }
    }

    public func onLogin(userId: String) {
        // 登录成功时初始化用户级缓存
    }

    public func onLogout() {
        // 登出时清理地图插件缓存
    }
}
```

在 `setupStrict` 中显式注入插件：

```swift
let config = KitConfig(
    tokenProvider: { userId in
        try await MyAppServer.fetchEasemobToken(userId: userId)
    },
    plugins: [
        AMapLocationPlugin(apiKey: "your-amap-key")
    ]
)
try Kit.shared.setupStrict(config: config)
```

### 3. 冲突治理与依赖校验

- **所有权唯一**：每个 Op（`register`）和每个消息渲染器（`registerMessageRenderer`）只能有一个所有者。
- **插件冲突检测**：如果两个第三方插件同时注册同一个 Op 或消息渲染器，且后加载插件未在 `replaces` 中显式声明替换前一个插件的 `id`，`setupStrict(config:)` 会直接抛出 `KitError.pluginConflict(resource:existingOwner:newOwner:)`，明确指出冲突资源与双方插件 ID。
- **前置依赖校验**：插件可通过 `requires: [String]` 声明依赖的其他插件 ID；若前置插件尚未安装，`setupStrict(config:)` 会抛出 `KitError.pluginDependencyMissing(pluginId:required:)`。
- **替换内置插件属于正常扩展**：第三方插件替换 `builtin.*` 或 `kit` 所注册的资源时不会触发冲突错误。

---

## v0.4.x ~ v0.5.0 扩展能力与 P0 插件完整示例

### 1. `KitAction` 自定义 `UIImage` 与 `UIView` 图标（Popover / 加号面板统一生效）

自 `v0.4.2` 起，`KitAction` 图标渲染严格遵循四档优先级：`iconViewBuilder`（任意自定义 `UIView`） > `iconImage`（真实 `UIImage`） > `icon`（SF Symbol 名称） > 内置默认 SF Symbol 映射，在 5 列网格 Popover 长按菜单与底部加号面板中一致生效：

```swift
import EMKit
import SwiftUI
import UIKit

// 1. 传入真实本地/网络 UIImage（iconImage）
let orderAction = KitAction(
    id: "custom.sendOrder",
    label: "发送订单",
    iconImage: UIImage(named: "ic_order_bag"),
    placement: .plusGrid
) {
    MyOrderRouter.openOrderPicker()
}

// 2. 传入任意自定义 UIView（iconViewBuilder，例如带红点角标的图标或 SwiftUI 包装视图）
let vipAction = KitAction(
    id: "custom.vipService",
    label: "专属客服",
    iconViewBuilder: {
        let box = UIView()
        let img = UIImageView(image: UIImage(systemName: "crown.fill"))
        img.tintColor = UIColor.systemOrange
        img.contentMode = .scaleAspectFit
        img.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        let dot = UIView(frame: CGRect(x: 18, y: 0, width: 6, height: 6))
        dot.backgroundColor = .systemRed
        dot.layer.cornerRadius = 3
        box.addSubview(img)
        box.addSubview(dot)
        return box
    },
    placement: .plusGrid
) {
    MyVipService.open()
}

Kit.shared.customizeActions(for: ActionListIds.composerPlus) { defaults in
    defaults + [orderAction, vipAction]
}
```

### 2. 内置系统灰条插件 `EMKitNoticePlugin`（`builtin.notice`）

`EMKitNoticePlugin` 在 `Kit.shared.setup(config:)` 时默认加载，自动在好友通过、建群、拉人、踢人、撤回消息时写入居中无头像灰条，且支持点击高亮人名跳转资料页。宿主可通过 `replaces: [EMKitNoticePlugin.pluginId]` 自定义灰条模板或关闭自动写入：

```swift
import EMKit

// 自定义系统灰条模板并替换默认内置插件
var noticeConfig = EMKitNoticeConfig.default
noticeConfig.contactAcceptedTemplate = { userId, displayName in
    NoticeBody(
        templateId: "contact.accepted",
        segments: [
            NoticeSegment(kind: .text, text: "已与 "),
            NoticeSegment(kind: .user, text: displayName, userId: userId),
            NoticeSegment(kind: .text, text: " 成为好友，快来聊天吧！"),
        ],
        fallbackText: "已与 \(displayName) 成为好友，快来聊天吧！"
    )
}

// 宿主也可以主动通过 Ops.messageInsertNotice 插入自定义业务灰条
Task { @MainActor in
    let body = NoticeBody(
        templateId: "order.paid",
        segments: [
            NoticeSegment(kind: .text, text: "订单已支付，"),
            NoticeSegment(kind: .action, text: "查看详情", actionId: "open_order", payload: ["orderId": "ORD_1001"]),
        ]
    )
    _ = try? await Kit.shared.run(
        Ops.messageInsertNotice,
        MessageInsertNoticeInput(conversationId: "peer_a", conversationType: .single, notice: body),
        ctx: Kit.shared.makeInternalCtx()
    )
}
```

### 3. 内置群 `@` 提及插件 `EMKitMentionPlugin`（`builtin.mention`）

`EMKitMentionPlugin` 默认随核心 Kit 加载，无需额外引入 SPM Product：
- 群聊输入 `@` 自动弹出 `EMMentionPickerView`（支持关键词过滤、群主/管理员 `@所有人`、最大高度 240pt、长昵称单行省略、列表滚动自动关闭）；
- 群聊长按成员头像（`Intents.messageAvatarLongPress`）自动在输入框插入 `@昵称 ` 并记录目标 `userId`；
- `beforeSend` 自动写入环信标准扩展字段 `ext["em_at_list"]`（`"ALL"` 或 JSON 数组 `["u1","u2"]`）；
- `afterReceive` 自动识别 `@我` / `@所有人` 并将 `conversation.hasMentionMe` 置 `true`，会话列表预览前自动高亮红色 `[有人@我]`，进入会话自动清除。

```swift
import EMKit

// 如需调整浮层最大高度或关闭 `@所有人`，可在安装后直接修改已加载插件的配置：
if let mentionPlugin = Kit.shared.installedPlugins.first(where: { $0.id == EMKitMentionPlugin.pluginId }) as? EMKitMentionPlugin {
    mentionPlugin.config = EMKitMentionConfig(
        enabled: true,
        maxPickerHeight: 220,
        allowMentionAll: true
    )
}
```

### 4. 独立产品 `EMKitReadReceipt`（单聊双勾 + 群聊已读人数圆圈 + 已读详情页）

在 Xcode SPM 依赖中勾选 `EMKitReadReceipt` 产品，并在 `KitConfig.plugins` 中显式注入：

```swift
import EMKit
import EMKitReadReceipt

let readReceiptPlugin = EMKitReadReceiptPlugin(
    config: EMKitReadReceiptConfig(
        enableGroupReadReceipt: true,       // 群聊发送自动标记需要群已读回执
        autoSendGroupReadAckOnReceive: true, // 收到需回执群消息自动发送已读回执
        enableSingleReadReceipt: true       // 单聊展示已送达单勾 / 已读主题色双勾
    )
)

let config = KitConfig(
    tokenProvider: { userId in try await MyAppServer.fetchToken(userId: userId) },
    plugins: [readReceiptPlugin]
)
try Kit.shared.setupStrict(config: config)

// 如需接管点击群聊已读人数圆圈的跳转行为，可重绑 Intents.messageReadAckDetailTap：
Kit.shared.intents.bind(Intents.messageReadAckDetailTap) { payload in
    await MainActor.run {
        let vc = EMMessageReadAckDetailViewController(
            groupId: payload.groupId,
            messageId: payload.messageId,
            pageSize: 20,
            kit: .shared
        )
        Kit.shared.topViewController()?.navigationController?.pushViewController(vc, animated: true)
    }
}
```

### 5. 独立产品 `EMKitPresence`（在线状态，未安装时零请求）

环信 Presence 为增值服务，未安装 `EMKitPresence` 时核心 Kit 零 Presence 请求、零代理注册。在 Xcode SPM 依赖中勾选 `EMKitPresence` 产品并注入：

```swift
import EMKit
import EMKitPresence

let presencePlugin = EMKitPresencePlugin(
    config: EMKitPresenceConfig(
        defaultExpirySeconds: 7 * 24 * 3600, // 订阅有效期 7 天
        autoPublishOnLogin: true,            // 登录后自动发布初始在线状态
        initialStatusDescription: "在线"
    )
)

let config = KitConfig(
    tokenProvider: { userId in try await MyAppServer.fetchToken(userId: userId) },
    plugins: [presencePlugin]
)
try Kit.shared.setupStrict(config: config)

// 宿主随时可以发布自定义状态（自动映射到在线绿 / 忙碌橙 / 离开黄 / 离线灰圆点与副标题）：
Task { @MainActor in
    try? await presencePlugin.publishStatus("忙碌")
    // 也可主动批量订阅或取消订阅指定用户
    _ = try? await presencePlugin.subscribe(userIds: ["user_a", "user_b"])
}
```


## 最新内置能力与 P0 插件效果实拍（v0.5.0）

### 1. 内置系统灰条（`EMKitNoticePlugin`）与极端文案卡片约束
> 居中无头像灰底胶囊、点击高亮人名直跳 `UserProfilePageViewController`；超长/短文件卡片强制固定高 `64pt` 且保留 `.pdf` 中间省略；语音 `1"`/`60"` 弹性宽度与未听红点消除。

![内置系统灰条与极端卡片约束](./images/custom/custom_05_notice_and_extreme_cards.png)

### 2. 动态 5×2 分页 Popover、键盘避让与 `KitAction` 原生 `UIView`/`UIImage` 图标
> 14 项菜单自动分 2 页、底部 `UIPageControl` 与 Reaction 快捷条（最多 6 + `+`），支持列表滚动自动关闭与键盘高度避让。

![动态分页 Popover 与原生视图图标](./images/custom/custom_06_popover_and_view_icons.png)

### 3. 零修改 Kit 源码极速品牌换皮 + P0 插件组合效果（Presence + ReadReceipt + Banner/Watermark）
> 聊天标题栏在线绿点与副标题、气泡左侧已读人数圈与单双勾、气泡内译文、气泡下引用、反诈横幅与斜向防伪水印。

![零改源码换皮与 P0 插件效果](./images/custom/custom_07_p0_plugins_showcase.png)
