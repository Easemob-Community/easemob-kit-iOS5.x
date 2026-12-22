# EMKit — 环信 UIKit 5.x (iOS)

**EMKit** 是面向第三方开发者的 **环信 IM 5.x 原生 iOS UIKit 组件库**（当前版本 `0.3.0`），基于纯 Swift 与 UIKit（消息列表采用 `UICollectionView`）从头自研，同时对外提供 SwiftUI 封装入口与多渲染器插槽桥接。只需少量配置，即可在 iOS 应用中快速落地完整的单聊、群聊、会话列表、通讯录与好友申请，以及引用、编辑、置顶、多选转发/合并转发、举报、表情回应、群话题与消息翻译等二期进阶能力。

---

## 目录

- [架构定位与分层边界](#架构定位与分层边界)
- [一期能力清单](#一期能力清单)
- [界面样式实拍展示](#界面样式实拍展示)
- [环境与依赖要求](#环境与依赖要求)
- [安装与集成方式](#安装与集成方式)
- [5 分钟快速上手](#5-分钟快速上手)
- [运行本仓库 Demo 与配套 AppServer](#运行本仓库-demo-与配套-appserver)
- [导航与页面嵌入说明](#导航与页面嵌入说明)
- [事件监听与宿主反馈](#事件监听与宿主反馈)
- [常见问题排障](#常见问题排障)
- [文档导航](#文档导航)

---

## 架构定位与分层边界

EMKit 遵循严格的单向依赖与分层边界：**`HyphenateChat 5.x SDK` → `EMKit` → `宿主 App`**。

- **EMKit 只与环信 SDK 交互**：所有 IM SDK 调用以及会话、消息、群组、成员、联系人、用户资料缓存均由 `SdkBridge.shared`（`@MainActor` 内存数据层）按主键幂等维护；EMKit 不包含任何业务逻辑，也不会直接请求你的业务服务端（AppServer）。
- **业务与鉴权由宿主 App 负责**：获取/续期环信登录 Token、业务账号体系、模糊搜索用户、用户资料拉取等能力，均由宿主通过 `tokenProvider`、`userInfoProvider` 或 `override` / `intercept` 回调提供。
- **初始化分工明确**：
  - 宿主在启动时直接使用 AppKey 初始化 `EMClient.shared().initializeSDK(with:)`，推送、日志、私有化配置等均由宿主直接传给 SDK；
  - 宿主通过 `Kit.shared.setup(config:)` 注入配置、主题、Provider 与插件；
  - 登录统一调用 `Kit.shared.login(userId:)`，由 Kit 通过 `tokenProvider` 拉取 Token 完成登录，并在切换账号时自动清空上一个用户的数据层缓存。

---

## 一期能力清单

| 模块 | 已实现能力 |
| --- | --- |
| **底层架构** | 纯 Swift 实现、核心页面基于 UIKit（`UICollectionView` / `UITableView`），同步提供 `EMKitHostView` SwiftUI 封装与 `makeSlotView(_:)` 桥接；全量操作抽象为带类型 `Op<I, O>`，支持 `on` / `intercept` / `override` 四档介入与 `EmPlugin` 插件机制 |
| **会话列表** | `ConversationListViewController`：置顶优先排序与置顶图钉标识、红底未读角标（同步 TabBar 总未读数）、免打扰标识、7 类消息摘要预览、本地搜索、下拉刷新、左滑快捷操作（置顶/免打扰/删除二次确认） |
| **单聊 / 群聊** | `ChatViewController`：键盘高度动态跟随、多行自增高输入框（最多 4 行，语音/表情/加号按钮底对齐）、居中 5 分钟时间分组条、4×2 分页加号面板（`ComposerPlusGridView`）、消息长按菜单（撤回/复制/删除及后续期入口）、按住说话录音 |
| **7 类常用消息与富媒体双进度** | 文字、纯净圆角图片、微信风三态视频气泡（自动抽帧封面 + 时长 + 环形下载进度 + 全屏 `AVPlayerViewController` 播放）、微信风声波律动语音气泡（弹性宽度 + 播放声波动画）、微信风文件卡片（发方「上传中/已上传」与收方「点击下载/下载中/已下载」双态 + 系统文档预览）、位置消息（支持自定义静态地图卡片渲染）、个人名片；全附件接入环信 SDK 实时上传/下载双进度 |
| **通讯录与好友申请** | `ContactListViewController`：顶部搜索栏 +「新的朋友 / 我的群聊」固定入口；基于系统 `CFStringTransform(.toLatin)` + `stripDiacritics` 零依赖实现中文拼音 `A–Z / #` 分组与组内稳定排序（`ContactIndexHelper`）；右侧自定义竖排滑动索引条（支持点击与连续拖滑、翡翠绿 `#0E8A78` 圆底高亮与居中放大字母气泡）；真模糊搜索加好友（`AddContactViewController`）与好友申请审批（`ContactRequestListViewController`） |
| **群组管理** | 多选好友建群（`CreateGroupViewController`）、我的群聊列表（`GroupListViewController`）、三段圆角卡片群详情页（`GroupInfoDetailViewController`，群主/成员自动切换解散/退群）、群成员列表（`GroupMemberListViewController`） |
| **二期内置插件（5 个，默认加载且支持 `replaces`）** | `builtin.quote`（引用回复、输入栏引用预览条、气泡引用块与点击回跳高亮）、`builtin.edit`（己方文本编辑与「已编辑」标注）、`builtin.pin`（消息置顶/取消置顶、聊天页顶部 `chat.banner` 横幅与 `PinnedMessagesViewController`）、`builtin.forward`（单条转发、多选工具栏批量删除/逐条转发/合并转发、合并转发卡片与 `CombineDetailViewController` / `ForwardTargetViewController`）、`builtin.report`（消息举报与 `ReportMessageViewController`） |
| **二期独立 SPM 外部插件（3 个，按需引入）** | `EMKitReaction`（`id: "plugin.reaction"`，快捷表情栏、气泡下方回应胶囊与成员详情弹窗）、`EMKitThread`（`id: "plugin.thread"`，群消息话题入口条、群详情「群话题」入口、`ThreadListViewController` 与 `ThreadChatViewController`）、`EMKitTranslate`（`id: "plugin.translate"`，支持 `translateProvider` 自定义接管与环信 SDK 默认翻译、气泡下方译文卡片与收起按钮） |
| **后续期扩展预留** | 快捷回复、音视频通话、语音转文字等入口已按设计稿保留；点击时统一发出 `EventNames.featureUnavailable` 事件，由宿主提示（例如弹窗提示“下期见”） |

---

## 界面样式实拍展示

> 以下截图均来自真实接入 `EMKit 0.2.4` 与 `HyphenateChat 5.2.0` 的 iOS 模拟器实机运行效果（翡翠绿 `#0E8A78` + 浅灰绿 `#F2F5F4` 设计体系）。

<table>
  <tr>
    <td align="center" valign="top">
      <img src="./docs/images/01_login.png" width="220" alt="登录与注册页" /><br />
      <b>01. 登录 / 注册页（宿主 Demo）</b><br />
      <sub>居中品牌卡片、登录/注册切换、记住登录态与 AppServer 认证接入</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/02_add_contact.png" width="220" alt="添加好友页" /><br />
      <b>02. 添加好友</b><br />
      <sub><code>AddContactViewController</code>，支持覆盖 <code>Ops.contactSearchUser</code> 实现真模糊搜索</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/03_contacts.png" width="220" alt="通讯录页" /><br />
      <b>03. 通讯录（A–Z 拼音索引）</b><br />
      <sub><code>ContactListViewController</code>，<code>CFStringTransform</code> 中文拼音分组与右侧滑动索引条</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="./docs/images/04_groups.png" width="220" alt="我的群聊页" /><br />
      <b>04. 我的群聊</b><br />
      <sub><code>GroupListViewController</code>，展示已加入群组、群 ID、人数与右上角建群入口</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/05_conversations.png" width="220" alt="会话列表页" /><br />
      <b>05. 会话列表</b><br />
      <sub><code>ConversationListViewController</code>，置顶高亮、未读红点角标、7 类消息摘要预览</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/06_chat.png" width="220" alt="单聊聊天页" /><br />
      <b>06. 聊天页（富媒体气泡）</b><br />
      <sub><code>ChatViewController</code>，图片、视频三态、文件卡片、自定义位置地图卡片与统一底栏</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="./docs/images/07_group_detail.png" width="220" alt="群详情页" /><br />
      <b>07. 群详情页</b><br />
      <sub><code>GroupInfoDetailViewController</code>，三段圆角卡片布局、群成员人数与群主解散/退群</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/08_chat_plus.png" width="220" alt="聊天加号面板" /><br />
      <b>08. 4×2 分页加号面板</b><br />
      <sub><code>ComposerPlusGridView</code>，内置相册、拍摄、视频、文件、位置、名片与后续期扩展入口</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/09_rich_messages.png" width="220" alt="全量富媒体消息长图" /><br />
      <b>09. 收发双方向全量富媒体</b><br />
      <sub>名片、文本、图片、3″ 声波语音、视频、文件双态、位置静态地图卡片与居中时间条</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="./docs/images/10_phase2_chat.png" width="220" alt="二期高阶消息综合态" /><br />
      <b>10. [二期] 高阶消息综合态</b><br />
      <sub>置顶横幅、引用回复、已编辑标注、表情回应胶囊、译文卡片与合并转发卡片</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/11_phase2_multiselect.png" width="220" alt="二期多选与批量操作" /><br />
      <b>11. [二期] 多选与批量转发</b><br />
      <sub>左侧复选框勾选态与底部逐条转发 / 合并转发 / 批量删除工具栏</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/12_phase2_combine_detail.png" width="220" alt="二期合并转发详情页" /><br />
      <b>12. [二期] 合并转发详情页</b><br />
      <sub><code>CombineDetailViewController</code> 完整呈现合并聊天记录子消息</sub>
    </td>
  </tr>
</table>

### 三期独立 EMCallKit 实拍展示

> 以下截图均来自真实运行 `EasemobDemo`（集成独立平级包 `EMCallKit 0.1.1`，零 `EMKit` 依赖）的 iOS 模拟器实拍效果。

<table>
  <tr>
    <td align="center" valign="top">
      <img src="./docs/images/callkit/call_01_single_video.png" width="220" alt="三期 1v1 视频通话页" /><br />
      <b>01. [三期] 1v1 视频通话页</b><br />
      <sub><code>EMCallViewController</code>：对方真实头像与中文昵称、实时计时器、远端画面 + 可拖拽画中画小窗、静音/免提/摄像头/翻转/挂断/最小化工具栏</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/callkit/call_02_group_grid.png" width="220" alt="三期群组多人宫格通话页" /><br />
      <b>02. [三期] 群组多人宫格通话</b><br />
      <sub><code>EMCallViewController</code>：4 人自适应宫格、真实头像与中文昵称、通话中/振铃中状态角标、右上角「+ 拉人」与独立「离开」按钮</sub>
    </td>
    <td align="center" valign="top">
      <img src="./docs/images/callkit/call_03_chat_banner_record.png" width="220" alt="三期群聊横幅与话单气泡联动" /><br />
      <b>03. [三期] 群聊横幅与话单联动</b><br />
      <sub>顶部 <code>EMGroupCallBannerView</code> 群通话一键加入横幅 + 消息流 <code>EMCallRecordBubbleView</code> 收发双方向话单气泡与导航栏快捷入口</sub>
    </td>
  </tr>
</table>

---

## 环境与依赖要求

| 项目 | 要求 |
| --- | --- |
| **最低系统版本** | iOS 15.0+（`platforms: [.iOS(.v15)]`） |
| **Swift 工具链** | Swift 5.9+（Xcode 15+） |
| **包管理器** | **仅支持 Swift Package Manager（SPM）**，不提供 CocoaPods |
| **底层 IM SDK** | `HyphenateChat_iOS` `5.2.0`（产品名 `HyphenateChat`，通过 SPM 自动拉取） |
| **平台限制** | 由于 `HyphenateChat 5.2.0` 的 xcframework 仅包含 iOS 真机与模拟器切片，**暂不支持 macOS / Mac Catalyst** |
| **系统权限** | 若使用相册、相机、麦克风，请在宿主 App 的 `Info.plist` 中声明 `NSPhotoLibraryUsageDescription`、`NSCameraUsageDescription`、`NSMicrophoneUsageDescription` |

---

## 安装与集成方式

EMKit 不发布到公共包仓库，支持 **本地路径** 与 **GitHub URL** 两种 SPM 集成方式。

### 方式一：Xcode 图形界面添加

1. 打开你的 Xcode 工程，选择 **File → Add Package Dependencies...**。
2. 选择以下任一来源：
   - **GitHub 集成**：输入仓库地址 `https://github.com/Easemob-Community/easemob-kit-iOS5.x.git`，版本规则选择 **Exact Version**（如 `0.2.4`，不带 `v` 前缀）或指定分支。
   - **本地集成**：点击左下角 **Add Local...**，选择本地的 `easemob-kit-iOS5.x` 目录。
3. 将产品 **`EMKit`** 勾选添加到你的 App Target。
4. 如宿主代码需要直接初始化 `EMClient`，同时导入 `HyphenateChat`（已随 `EMKit` 作为 SPM 依赖自动引入）。

### 方式二：在 `Package.swift` 中声明依赖

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [.iOS(.v15)],
    dependencies: [
        // GitHub 集成（tag 不带 v 前缀）
        .package(url: "https://github.com/Easemob-Community/easemob-kit-iOS5.x.git", exact: "0.2.4"),
        // 或本地集成：
        // .package(path: "../easemob-kit-iOS5.x"),
    ],
    targets: [
        .target(
            name: "MyApp",
            dependencies: [
                .product(name: "EMKit", package: "easemob-kit-iOS5.x"),
            ]
        )
    ]
)
```

---

## 5 分钟快速上手

下面以完整可运行的 Swift 代码演示如何在 5 分钟内完成 SDK 初始化、EMKit 装配、登录与界面挂载。

### 1. 初始化 SDK 并配置 `Kit.shared`

在 `AppDelegate.application(_:didFinishLaunchingWithOptions:)` 中完成初始化：

```swift
import UIKit
import HyphenateChat
import EMKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // 1. 宿主直接使用 AppKey 初始化环信 5.x SDK
        let options = EMOptions(appkey: "your-org#your-app")
        options.enableConsoleLog = true
        options.autoLoadConversations = true
        EMClient.shared().initializeSDK(with: options)

        // 2. 构造 KitConfig：注入 tokenProvider、userInfoProvider 与主题
        let kitConfig = KitConfig(
            tokenProvider: { userId in
                // 由宿主请求自己的 AppServer 换取环信登录 Token
                let token = try await MyAppServer.fetchEasemobToken(userId: userId)
                return (token: token, appKey: "your-org#your-app")
            },
            theme: .default,
            userInfoProvider: { userIds in
                // 按需向业务服务端批量拉取用户昵称与头像
                await MyAppServer.fetchUserProfiles(userIds: userIds)
            }
        )

        // 3. 完成 Kit 初始化（注册数据层 Op、安装内置插件与宿主插件）
        // 若需要在插件冲突或缺少依赖时抛出 KitError，可改用 try Kit.shared.setupStrict(config: kitConfig)
        Kit.shared.setup(config: kitConfig)

        // 4. 监听后续期占位功能事件，由宿主统一给出提示
        Kit.shared.onEvent(EventNames.featureUnavailable) { (payload: FeatureUnavailablePayload) in
            print("功能 \(payload.feature) 暂未开放，下期见")
        }

        return true
    }
}
```

> **提示**：别忘了在 `SceneDelegate` 中将前后台切换透传给环信 SDK，以保障连接保活与离线推送正常：
> ```swift
> func sceneDidEnterBackground(_ scene: UIScene) {
>     EMClient.shared().applicationDidEnterBackground(UIApplication.shared)
> }
> func sceneWillEnterForeground(_ scene: UIScene) {
>     EMClient.shared().applicationWillEnterForeground(UIApplication.shared)
> }
> ```

### 2. 登录并展示 EMKit 主界面

```swift
import UIKit
import EMKit

@MainActor
func loginAndEnterIM(userId: String, in window: UIWindow) async {
    do {
        // 通过 auth.login Op 完成登录（内部调用 tokenProvider 获取 Token）
        try await Kit.shared.login(userId: userId)

        // 可选：登录后主动向内存数据层写入好友中文昵称与头像，驱动通讯录拼音分组
        let profiles = await MyAppServer.fetchMyContactsProfiles()
        SdkBridge.shared.upsertUsers(profiles)

        // 展示开箱即用的主 Tab 容器（「消息」「通讯录」，可选附加宿主的「我的」Tab）
        let myProfileVC = MyProfileViewController()
        window.rootViewController = EMKitTabBarController(
            kit: .shared,
            profileViewController: myProfileVC
        )
    } catch {
        print("登录失败: \(error.localizedDescription)")
    }
}
```

---

## 运行本仓库 Demo 与配套 AppServer

本仓库已内置完整的 iOS 演示工程 [`demo/EasemobDemo.xcodeproj`](./demo/EasemobDemo.xcodeproj)，通过本地相对路径（`..`）直接引用仓库根目录的 `EMKit` SPM 包，开箱即可编译体验完整的一期能力（单聊、群聊、会话列表、中文拼音通讯录、富媒体双进度与位置静态地图卡片）。

Demo 配套使用的示例业务服务端仓库为：**[`https://github.com/Easemob-Community/server-demo`](https://github.com/Easemob-Community/server-demo)**，负责演示客户端与自有 AppServer 的标准分层对接，提供以下能力：

- **账号注册登录**：提供业务侧账号注册与用户名/密码登录，签发 App 会话态（JWT）；
- **环信 5.x Token 下发与续期**：由服务端安全持有环信 REST Client ID / Secret，通过 `grant_type=inherit` 签发并续期环信 IM Token（客户端代码不出现任何密钥）；
- **用户资料与搜索**：提供用户昵称/头像批量查询与关键词模糊搜索，供 Demo 接入 `userInfoProvider` 与覆写 `Ops.contactSearchUser`；
- **模拟静态地图 `/api/mock-map`**：按经纬度返回静态地图预览图，供 Demo 演示通过 `registerMessageRenderer` 自定义位置消息卡片。

### 3 步本地启动运行

1. **克隆并配置配套 AppServer**：
   ```bash
   git clone https://github.com/Easemob-Community/server-demo.git
   cd server-demo
   cp .env.example .env
   ```
   在 `.env` 中填入你的环信 `EASEMOB_APP_KEY`、`EASEMOB_ORG_NAME`、`EASEMOB_APP_NAME`、`EASEMOB_CLIENT_ID`、`EASEMOB_CLIENT_SECRET` 等凭据。

2. **启动本地 AppServer**：
   ```bash
   npm install
   npm run dev
   ```
   服务默认监听 **`http://127.0.0.1:3000`**（可通过 `GET http://127.0.0.1:3000/health` 验证健康状态）。

3. **在 Xcode 中打开并运行 Demo**：
   ```bash
   open demo/EasemobDemo.xcodeproj
   ```
   选择任意 iOS 15+ 模拟器（Simulator）并运行 `EasemobDemo` Scheme。模拟器默认访问本机 `http://127.0.0.1:3000`（`localhost:3000`）；如使用真机或自定义地址，可在 Scheme 环境变量中配置 `SERVER_DEMO_URL` 或修改 [`demo/EasemobDemo/EasemobConfig.swift`](./demo/EasemobDemo/EasemobConfig.swift)。

---

## 导航与页面嵌入说明

### UIKit 集成方式

EMKit 所有页面均为标准 `UIViewController`，直接推入宿主的 `UINavigationController` 即可，Kit 不会接管或替换宿主导航栈：

1. **整套主 Tab 开箱即用**：使用 `EMKitTabBarController(kit: .shared, profileViewController: myProfileVC)`，内置「消息」「通讯录」两个 Tab（自动配置导航栏外观与总未读角标），并支持附加宿主自定义「我的」Tab。
2. **单页嵌入或直接跳转**：
   - 会话列表：`ConversationListViewController(kit: .shared)`
   - 通讯录：`ContactListViewController(kit: .shared)`
   - 直接打开单聊/群聊页：
     ```swift
     let chatVC = ChatViewController(
         conversationId: "target_user_id",
         conversationType: .single, // 或 .group
         displayName: "林知夏",
         kit: .shared
     )
     chatVC.hidesBottomBarWhenPushed = true
     navigationController?.pushViewController(chatVC, animated: true)
     ```
   - 独立群详情页：`GroupInfoDetailViewController(groupId: groupId, kit: .shared)`
   - 独立添加好友页：`AddContactViewController(kit: .shared)`

### SwiftUI 封装集成

EMKit 内置 `EMKitHostView`（基于 `UIViewControllerRepresentable`），可在 SwiftUI 视图树中直接挂载：

```swift
import SwiftUI
import EMKit

struct IMMainView: View {
    var body: some View {
        EMKitHostView(kit: .shared)
            .ignoresSafeArea()
    }
}
```

此外，EMKit 提供 `makeSlotView(_:)` 工具函数，可将任意 SwiftUI `View` 零样板转换为 `UIView`，直接用于自定义消息气泡渲染器等 `UIView` 扩展点：

```swift
try Kit.shared.registerMessageRenderer(for: MessageTypeIds.userCard) { message in
    guard let card = message.card else { return nil }
    return makeSlotView(
        HStack(spacing: 10) {
            Image(systemName: "person.crop.rectangle.fill")
                .foregroundColor(Color(Kit.shared.theme.primaryColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(card.nickname ?? card.userId).font(.subheadline.bold())
                Text("个人名片 · \(card.userId)").font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(12)
        .background(Color.white)
        .cornerRadius(12)
    )
}
```

---

## 事件监听与宿主反馈

EMKit 遵循**“反馈交给宿主”**原则：不直接弹出全局 Toast，所有关键生命周期、后续期功能点击与异常反馈均通过事件总线抛出，监听器的生命周期由宿主自行管理（登出时不会清空宿主监听）。

### 1. 后续期功能与通用事件总线（`Kit.shared.onEvent`）

```swift
// 1. 后续期功能入口点击（如群话题、快捷回复、语音通话、消息翻译/转发/举报等）
Kit.shared.onEvent(EventNames.featureUnavailable) { (payload: FeatureUnavailablePayload) in
    showAlert(title: "下期见", message: "功能 \(payload.feature) 暂未开放")
}

// 2. 内置占位能力触发（如未覆写 location.view 时点击位置气泡）
Kit.shared.onEvent(EventNames.featureCustom) { (payload: FeatureCustomPayload) in
    print("触发占位扩展能力: \(payload.actionId)")
}

// 3. 流程结束事件（flow.completed / flow.cancelled / flow.failed）
Kit.shared.onEvent(EventNames.flowCompleted) { (payload: FlowCompletedPayload) in
    print("流程完成: \(payload.flow), sessionId: \(payload.sessionId)")
}
Kit.shared.onEvent(EventNames.flowCancelled) { (payload: FlowCancelledPayload) in
    print("流程取消: \(payload.flow)")
}
Kit.shared.onEvent(EventNames.flowFailed) { (payload: FlowFailedPayload) in
    print("流程失败: \(payload.flow), error: \(payload.errorMessage ?? "")")
}

// 4. 操作耗时/观测事件（op.started / op.finished）
Kit.shared.onEvent(EventNames.opFinished) { (payload: OpFinishedPayload) in
    if let err = payload.errorCode {
        print("Op \(payload.op) 失败: \(err)")
    }
}
```

也可以通过快捷方法 `Kit.shared.onFlowEvent(_:)` 一次性订阅所有 `FlowEvent`（`.completed` / `.cancelled` / `.failed`），或通过 `SdkBridge.shared.connectionChangedListeners` 监听连接状态（`ConnectionState`）。

### 2. 全附件上传 / 下载双进度通知

`ChatViewController` 已自动订阅并渲染图片、视频、文件、语音气泡的上传与下载进度。若宿主需要在自定义 UI 中监听进度：

```swift
// 1. 订阅发送中附件的实时上传进度（字典 key 为消息 localId / trackingId，value 为 0...100）
SdkBridge.shared.subscribeUploadProgress { progressMap in
    for (localId, percent) in progressMap {
        print("消息 \(localId) 上传进度: \(percent)%")
    }
}

// 2. 手动触发附件下载并接收 0...100 实时进度回调
Task {
    let localPath = try await SdkBridge.shared.downloadAttachment(messageId: message.messageId) { percent in
        print("下载进度: \(percent)%")
    }
    print("附件已下载至: \(localPath)")
}
```

---

## 常见问题排障

### 1. 通讯录好友只显示 `userId`，未按中文昵称归入 `A–Z` 拼音分组？

环信联系人接口默认仅返回好友的 `userId`，不包含业务昵称与头像。`ContactIndexHelper.displayName(for:)` 优先读取 `user.nickname`，为空时回退至 `user.userId`。

**解决方法**：
- 在 `KitConfig` 中配置 `userInfoProvider`，按 `userIds` 批量返回包含 `nickname` 和 `avatarUrl` 的 `[User]`；
- 或者在登录成功 / 拉取业务好友资料后，主动调用 `SdkBridge.shared.upsertUsers(users)` 幂等写入内存缓存。写入后 `SdkBridge` 会自动刷新联系人列表并通知 `ContactListViewController` 按中文拼音重新分组排序。

### 2. 添加好友搜索不到用户，或只精确返回输入的关键字？

`Ops.contactSearchUser` 的默认实现仅尝试用 `userInfoProvider([keyword])` 精确查询，因为环信客户端 SDK 本身不提供全局用户模糊搜索。

**解决方法**：在宿主中调用 `Kit.shared.override(Ops.contactSearchUser)` 对接你的业务服务端搜索接口（具体代码见 [自定义与扩展指南](./docs/customization.md)）。

### 3. 在 Mac（Designed for iPad / Mac Catalyst）上编译报错？

当前依赖的 `HyphenateChat 5.2.0` xcframework 仅提供 `ios-arm64`（真机）与 `ios-arm64_x86_64-simulator`（模拟器）切片，不支持 macOS / Mac Catalyst。请在 Xcode Target 的 **Supported Destinations** 中仅勾选 iPhone / iPad，并选择 iOS 真机或 iOS Simulator 编译运行。

### 4. 点击相册、拍摄或语音录制时闪退或无响应？

请检查宿主 App 的 `Info.plist` 是否已声明对应的系统隐私描述键：`NSPhotoLibraryUsageDescription`、`NSCameraUsageDescription`、`NSMicrophoneUsageDescription`。

---

## 文档导航

- [自定义与扩展指南（docs/customization.md）](./docs/customization.md) — 深入讲解五档 UI 定制、四档行为介入、位置静态地图卡片端到端案例、流程编排与插件开发。
- [变更日志（CHANGELOG.md）](./CHANGELOG.md) — 查看 `0.1.0` 至 `0.2.5` 各版本功能迭代与变更记录。
