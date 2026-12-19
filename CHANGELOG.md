# 变更日志 (CHANGELOG)

所有 `EMKit`（环信 UIKit 5.x iOS 端）的重要变更均记录在本文件中。

## [0.1.0] - 2026-12-20

- **修改人**：iOS 端主程
- **修改版本**：`0.1.0`（一期正式版，基于 `HyphenateChat 5.2.0`，最低支持 iOS 15，纯 Swift + SPM）
- **修改内容**：
  1. **Catalog 对齐**：同步最新定稿 `spec/generated/swift/Catalog.swift` 至 `Sources/EMKit/Catalog.swift`，完整对齐 `Ops`、`Intents`、`FlowNames`、`FlowStepSpecs`、`PageIds`、`EventNames`、`ActionListIds`、`BuiltinPluginIds` 与全部实体模型。
  2. **一期全量数据层与 SDK 桥接**：
     - 补齐 `auth.login` / `auth.logout`、会话列表/删除/清空/标已读/置顶/免打扰、7 种消息（文本/图片/语音/视频/文件/位置/名片）收发/重发/历史/撤回/删除/已读回执/下载附件、联系人与好友申请、群组创建/详情/更新/成员/拉人/踢人/设管理/退群/解散/转让全部 Op；
     - 接入 `EMClientDelegate`、`EMChatManagerDelegate`、`EMConversationDelegate`、`EMContactManagerDelegate`、`EMGroupManagerDelegate` 实时同步数据层，支持 token 续期与断线重连对账。
  3. **插件机制与一期内置插件**：
     - 实现 `EmPlugin` 协议、`EmPluginAPI`、依赖检查、冲突检测与 `replaces` 机制、登录/登出生命周期回调；
     - 内置 5 个一期功能插件（`builtin.location`、`builtin.card`、`builtin.file`、`builtin.media`、`builtin.voice`）及核心 UI 占位插件（`dialog.confirm`、`members.select`、`contact.pick`）；
     - 支持全局消息渲染器注册、动作列表定制扩展点、消息收发中间件（`beforeSend` / `afterReceive`）与通用事件总线。
  4. **核心 UIKit 页面与 SwiftUI 封装**：
     - 实现会话列表（`ConversationListViewController`）、基于 `UICollectionView` 的聊天页（`ChatViewController`）及分页加号网格（`ComposerPlusGridView`）、通讯录（`ContactListViewController`）、好友申请列表（`ContactRequestListViewController`）、用户资料页（`UserProfilePageViewController`）、群列表/群详情/群成员页、开箱即用主 Tab（`EMKitTabBarController`）及 SwiftUI 封装入口（`EMKitHostView` + `makeSlotView`）。
  5. **测试验证**：在 `iPhone 13 mini` 模拟器上通过全部 31 项测试（T1–T10 核心流程测试 14 项 + 一期插件/UI 单测 5 项 + 真实 `HyphenateChat 5.2.0` SDK 端到端测试 E1–E12 共 12 项，0 失败）。
