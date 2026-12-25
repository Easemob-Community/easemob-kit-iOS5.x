# 变更日志 (CHANGELOG)

所有 `EMKit`（环信 UIKit 5.x iOS 端）的重要变更均记录在本文件中。

## [0.5.0] - 2026-12-25

- **修改人**：dujiepeng
- **修改时间**：2026-12-25
- **修改版本**：`0.5.0`
- **修改内容**：
  1. **同步 `spec/catalog.json v0.5.0` 最新生成契约（`Sources/EMKit/Catalog.swift`）**：
     - 同步 `Conversation.hasMentionMe`、`Message.isNeedGroupAck` / `groupAckCount` / `isReadAcked`、`GroupReadAckItem`、`PresenceStatus`、`PageIds.messageReadAckDetail`、`Intents.messageReadAckDetailTap` 及 6 个新公开操作（`Ops.messageSendGroupReadAck`、`Ops.messageFetchGroupReadAcks`、`Ops.presenceSubscribe`、`Ops.presenceUnsubscribe`、`Ops.presenceFetchStatus`、`Ops.presencePublish`）。
  2. **DataLayer 与 SdkBridge 四期能力落地（`Sources/EMKit/DataLayerOps.swift`、`Sources/EMKit/SdkBridge.swift`、`Sources/EMKit/SdkBridgePhase4.swift`）**：
     - 注册上述 6 个新 Op 默认实现，对接 HyphenateChat 5.2.0 `sendMessageReadReceipts`、`asyncFetchGroupMessageReadUsersFromServer`、`onMessageReadReceipts` 与 `presenceManager` 全套接口，并兼容离线/内存数据层回退；
     - 进入会话（`clearConversationUnreadLocally` / `openMessageWindow`）时自动清除 `conversation.hasMentionMe = false`；
     - 严格保证未安装 `EMKitPresence` 时核心 Kit 零 Presence 请求、零代理注册。
  3. **新增内置默认插件 `EMKitMentionPlugin`（`builtin.mention`，`Sources/EMKit/BuiltinMentionPlugin.swift`、`Sources/EMKit/UI/ChatViewController.swift`、`Sources/EMKit/UI/ConversationListViewController.swift`）**：
     - 监听 `Intents.messageAvatarLongPress` 与群聊输入栏键入 `@` 弹出群成员选择浮层 `EMMentionPickerView`（支持关键词搜索、`@所有人`、最大高度 240pt、长昵称单行省略、列表滚动自动关闭与 `@昵称 ` 整块退格删除）；
     - `beforeSend` 自动写入环信标准扩展字段 `ext["em_at_list"]`（`"ALL"` 或 JSON 数组）；`afterReceive` 识别 `@我` / `@所有人` 置 `hasMentionMe = true`，会话列表预览前高亮红色 `[有人@我]`。
  4. **新增独立 SPM 产品 `EMKitReadReceipt`（`Sources/EMKitReadReceipt/EMKitReadReceiptPlugin.swift`、`Package.swift`）**：
     - 挂载 `SlotIds.messageBubbleLeadingStatus`：单聊展示已送达单勾 `✓` / 已读主题色双勾 `✓✓`，群聊展示蓝色已读人数圆圈（如 `12`）或未读空心圆环；
     - 点击群聊已读圆圈触发 `Intents.messageReadAckDetailTap`，推入 `EMMessageReadAckDetailViewController` 分页展示已读群成员列表。
  5. **新增独立 SPM 产品 `EMKitPresence`（`Sources/EMKitPresence/EMKitPresencePlugin.swift`、`Package.swift`）**：
     - 安装后按需注册 `EMPresenceManagerDelegate` 并自动订阅/发布在线状态，挂载 `SlotIds.chatHeaderTitle` 展示对端头像 + 在线圆点（在线绿 / 忙碌橙 / 离开黄 / 离线灰）+ 状态副标题并实时刷新。
  6. **文档、单元测试与版本号迭代（`Sources/EMKit/Models.swift`、`docs/customization.md`、`Tests/EMKitTests/Phase4P0PluginsTests.swift`）**：
     - 迭代 `EMKitVersion.current` 至 `0.5.0`，在 `docs/customization.md` 补齐 `EMKitMentionPlugin`、`EMKitReadReceipt`、`EMKitPresence`、`EMKitNoticePlugin` 及 `KitAction` 自定义图标的完整 Swift 示例；新增 3 大插件全套离线单元测试并通过全量测试与 `EasemobDemo` 模拟器编译。

## [0.4.2] - 2026-12-25

- **修改人**：dujiepeng
- **修改时间**：2026-12-25
- **修改版本**：`0.4.2`
- **修改内容**：
  1. **升级 `KitAction` 图标能力（`Sources/EMKit/Models.swift`）**：
     - 新增 `iconImage: UIImage?`（支持宿主传入真实本地/网络 `UIImage`）与 `iconViewBuilder: (@MainActor () -> UIView)?`（支持宿主传入任意自定义 `UIView`，如带角标视图或 SwiftUI `UIHostingController` 视图），保留 `icon: String?`（SF Symbol 名称）100% 向后兼容。
  2. **统一动作图标渲染器与四档优先级（`Sources/EMKit/UI/EMMessagePopoverMenuView.swift`、`Sources/EMKit/UI/ChatViewController.swift`）**：
     - 新增公共工具 `EMActionIconRenderer`，统一按 `iconViewBuilder > iconImage > UIImage(systemName: action.icon) > 内置默认 SF Symbol 映射 > ellipsis.circle` 优先级生成固定尺寸图标容器；
     - 内置默认映射覆盖 `copy/reply/forward/recall/delete/pin/edit/translate/report/favorite/remind/todo` 等消息与加号面板常用动作，未知动作兜底 `ellipsis.circle`；
     - `EMMessagePopoverMenuView`（5 列网格长按菜单）与 `ComposerPlusGridView`（聊天页加号面板）均接入该统一图标渲染能力。
  3. **版本号迭代与单元测试（`Tests/EMKitTests/ActionIconViewUpgradeTests.swift`）**：
     - 迭代 `EMKitVersion.current` 至 `0.4.2`，新增 4 组单元测试全面验证 `iconViewBuilder`、`iconImage`、SF Symbol 与内置默认映射优先级在 Popover 网格和加号面板中的渲染表现。

## [0.4.1] - 2026-12-25

- **修改人**：dujiepeng
- **修改时间**：2026-12-25
- **修改版本**：`0.4.1`
- **修改内容**：
  1. **同步 `spec/catalog.json v0.4.0` 最新生成契约（`Sources/EMKit/Catalog.swift`、`Sources/EMKit/Models.swift`）**：
     - 同步 `MessageType.notice`、`MessageTypeIds.notice`、`NoticeSegmentKind`、`NoticeSegment`、`NoticeBody`、`Message.notice`、`Message.isListened`、`Ops.messageInsertNotice`、`Intents.messageNoticeEntityTap` 与 `SlotIds.messageItem`；
     - 新增 `Message.makeNotice(...)`、`NoticeBody.plainText`、`NoticeCodec`（JSON 双向编解码）以及保留扩展名的文件名中间省略工具 `EMTextTruncator.middleTruncateFileName(_:maxLength:)`，并升级 `Message.previewText` 支持拼接 `notice.segments` 纯文本。
  2. **内置默认插件 `builtin.notice` 与居中无头像灰条渲染（`Sources/EMKit/BuiltinNoticePlugin.swift`、`Sources/EMKit/DataLayerOps.swift`、`Sources/EMKit/SdkBridge.swift`、`Sources/EMKit/UI/ChatViewController.swift`）**：
     - 注册 `Ops.messageInsertNotice` 并在 `SdkBridge` 实现 `insertNoticeMessage`（幂等写入内存消息窗口、更新会话预览且不增未读、SDK 已登录时尝试本地插入 `EMCustomMessageBody(event: "notice")`）；
     - 新增默认加载的 `EMKitNoticePlugin`（`id = "builtin.notice"`，支持 `EMKitNoticeConfig` 开关与自定义模板），在 `contact.acceptRequest`、`group.create`、`group.addMembers`、`group.removeMembers`、`message.recall` 及对应 SDK 回调事件时自动写入系统灰条并防本端双写去重，默认绑定 `Intents.messageNoticeEntityTap` 点击高亮人名跳转 `userProfile`；
     - `MessageCollectionViewCell` 接入 `SlotIds.messageItem` 整行插槽，并对 `MessageType.notice` 渲染居中无头像灰底圆角胶囊（`EMNoticeMessageView`：圆角 `8pt`、灰底、`12pt` 字号、`kind == .user` 实时解析最新昵称主色高亮，基于 `NSLayoutManager` 字形边界精准命中检测，仅高亮片段响应点击）。
  3. **Popover 菜单动态避让/分页、滚动联动与面板自适应高度（`Sources/EMKit/UI/EMMessagePopoverMenuView.swift`、`Sources/EMKit/UI/ChatViewController.swift`）**：
     - 抽离可单测的 `EMPopoverLayoutCalculator` 与 `EMPanelLayoutCalculator`：支持上方空间不足自动翻转下方、水平钳制、三角箭头对齐锚点中心、键盘高度避让、短屏行数压减、超 10 项（`5 × 2`）横向分页 `UIScrollView` + `UIPageControl` 且受 `maxPages(3)` 约束；
     - Reaction 快捷条单行最多展示 6 个表情 + 最右侧 `+` 按钮；长按弹出 Popover 默认收起键盘并监听 `UIResponder.keyboardWillChangeFrameNotification` 动态重算避让；消息列表 `scrollViewWillBeginDragging` 开始滚动时立即平滑关闭已打开的 Popover；
     - 表情面板（新增 `ComposerEmojiPanelView`）与加号面板（`ComposerPlusGridView`，`4 × 2 = 8` 项/页受 `maxPages` 约束）高度按屏幕高度自适应 `clamp(200, H * 0.36, 300)`。
  4. **未读数点击即消、语音未听红点与录音浮层、文件/卡片强制尺寸省略约束（`Sources/EMKit/UI/ConversationListViewController.swift`、`Sources/EMKit/UI/ChatViewController.swift`、`Sources/EMKit/Plugin.swift`、`Sources/EMKit/Phase2BuiltinPlugins.swift`）**：
     - 会话列表点击进入会话时立即清零 `conversation.unreadCount = 0` 并异步同步 SDK 标已读；
     - 对方语音消息未听时显示 `8 × 8pt` 红点，点击播放后立即置 `isListened = true` 消除小红点并触发声波动画；新增 `EMVoiceRecordingHUD` 按住说话录音浮层（实时计时 + 上滑取消态）；语音气泡宽度按 `1"~60"` 线性钳制在 `[86pt, 206pt]`；
     - `EMFileBubbleView` 强制固定高度 `64pt`、宽度 `236pt`，文件名单行中间省略（保留扩展名），副标题单行尾部省略；名片卡片（`BuiltinCardPlugin`）与默认位置卡片（`EMLocationBubbleView`）固定 `232 × 68pt` 单行尾部省略；合并转发摘要最多 3 行尾部省略、引用块最多 2 行尾部省略。
  5. **版本号迭代与单元测试（`Tests/EMKitTests/CatalogV040UpgradeTests.swift`）**：
     - 迭代 `EMKitVersion.current` 至 `0.4.1`，新增 6 组单元测试覆盖全部新能力，`EMKit` 离线单测（43/43）、`EMCallKit` 单测（8/8）与 `EasemobDemo` 模拟器编译全部通过。

## [0.4.0] - 2026-12-25

- **修改人**：dujiepeng
- **修改时间**：2026-12-25
- **修改版本**：`0.4.0`
- **修改内容**：
  1. **同步 `spec/catalog.json v0.3.0` 最新生成契约（`Sources/EMKit/Catalog.swift`）**：
     - 新增 5 个插槽常量：`SlotIds.chatBackground`、`SlotIds.chatHeaderTitle`、`SlotIds.messageBubbleLeadingStatus`、`SlotIds.groupDetailSections`、`SlotIds.listEmptyState`；
     - 新增长按消息头像意图 `Intents.messageAvatarLongPress` 及载荷 `MessageAvatarLongPressPayload`。
  2. **Theme Token 升级与去硬编码（`Sources/EMKit/Models.swift`、`Sources/EMKit/UI/EMKitUIHelpers.swift`、`Sources/EMKit/UI/ChatViewController.swift`、`Sources/EMKit/UI/ConversationListViewController.swift`、`Sources/EMKit/UI/ContactViews.swift`、`Sources/EMKit/UI/GroupViews.swift`）**：
     - `EMKitTheme` 新增 6 项向后兼容令牌：`avatarCornerRadius`（默认 `10`，传入 `>= 18` 或 `999` 自动按 `min(w, h) / 2` 裁成正圆）、`composerCornerRadius`（默认 `18`）、`showSingleChatSenderName`（默认 `false`）、`showOutgoingSenderName`（默认 `false`）、`bubbleUniformCorners`（默认 `false`）、`unreadBadgeOnAvatar`（默认 `false`）；
     - 聊天页、会话列表、通讯录、好友申请、用户资料页与群详情页的 `EMAvatarView` 统一读取 `kit.theme.avatarCornerRadius`；
     - 清理 `EMFileBubbleView` 与 `EMVoiceBubbleView` 的硬编码白底与固定绿，改为按 `isOutgoing` 读取主题收发气泡与文字配色；
     - 聊天页展开加号面板时右侧 `+` 按钮自动切换为 `xmark.circle`（`×`），收起或弹出键盘时自动还原。
  3. **挂载全部 5 个新插槽与 `messageAvatarLongPress` 意图**：
     - `ChatViewController`：底层铺满挂载 `SlotIds.chatBackground`（`isUserInteractionEnabled = false`，有背景时列表透明透出），顶部导航栏支持 `SlotIds.chatHeaderTitle`（直接设为 `navigationItem.titleView`）；
     - `MessageCollectionViewCell`：气泡外侧挂载 `SlotIds.messageBubbleLeadingStatus`（支撑单双勾/群已读人数圆圈），并为头像绑定 `UILongPressGestureRecognizer` 派发 `Intents.messageAvatarLongPress`；
     - `ConversationListViewController`：支持 `theme.unreadBadgeOnAvatar` 与 `SlotIds.listEmptyState` 自定义空态；
     - `GroupInfoDetailViewController`：在基础信息卡片与底部危险操作之间挂载 `SlotIds.groupDetailSections`。
  4. **开放第 4 档 `MessageMenuPresenter` 与内置 5 列网格 Popover 气泡菜单（`Sources/EMKit/UI/EMMessagePopoverMenuView.swift`、`Sources/EMKit/Kit.swift`、`Sources/EMKit/SdkBridge.swift`、`Sources/EMKit/DataLayerOps.swift`）**：
     - 在 `KitConfig` 与 `Kit.shared` 开放 `messageMenuStyle: EMMessageMenuStyle = .actionSheet`（`.actionSheet` | `.popover`）与可选自定义 `messageMenuPresenter: EMMessageMenuPresenter?`；
     - 实现内置 `EMMessagePopoverMenuView`（带指向气泡的三角箭头、5 列网格图标文字、自动过滤不可用动作、底部分割线与快捷 Reaction 表情条 `👍❤️😄🤨😭`）。
  5. **升级 `MessageBubbleRenderer` 上下文与插件布局配置（`Sources/EMKit/Models.swift`、`Sources/EMKit/Kit.swift`、`Sources/EMKit/Plugin.swift`、`Sources/EMKit/Phase2BuiltinPlugins.swift`、`Sources/EMKitTranslate/EMKitTranslatePlugin.swift`）**：
     - 新增 `EMMessageRenderContext` 与 `registerMessageRendererWithContext(for:renderer:)`（100% 兼容既有 `registerMessageRenderer(for:renderer:)`）；
     - `BuiltinQuotePlugin` 支持 `placement: EMQuotePlacement = .top`（`.top` | `.bottom`）；
     - `EMKitTranslatePlugin` 支持 `style: EMTranslateDisplayStyle = .belowBubble`（`.belowBubble` | `.insideBubble`，`.insideBubble` 时通过上下文渲染器在同一气泡内包装原文、分割线、译文与 `Translated` 标注）。
  6. **版本号与单元测试（`Tests/EMKitTests/CatalogV030UpgradeTests.swift`）**：
     - 迭代 `EMKitVersion.current` 至 `0.4.0`，新增 6 组覆盖全部新特性的单元测试，`EMKit` 核心单测、`EMCallKit` 单测与 `EasemobDemo` 编译全绿。

## [0.3.3] - 2026-12-21

- **修改人**：dujiepeng
- **修改时间**：2026-12-21
- **修改版本**：`0.3.3`
- **修改内容**：
  1. **补齐消息气泡/会话列表/通讯录真实头像与昵称实时渲染（`Sources/EMKit/SdkBridge.swift`、`Sources/EMKit/UI/ChatViewController.swift`、`Sources/EMKit/UI/ConversationListViewController.swift`、`Sources/EMKit/UI/ContactViews.swift`、`Sources/EMKit/UI/EMKitUIHelpers.swift`）**：
     - `SdkBridge` 新增 `subscribeUsers(_:)` / `removeUserListener(_:)`、`user(for:)`、`displayName(for:)` 与 `ensureUserProfiles(for:force:)`，自动收集缺失资料的 `userId`（含当前登录用户）并按「SDK 本地缓存 → 宿主 `userInfoProvider` → 环信 SDK `userInfoManager.fetchUserInfo(byId:)`」链路批量回填数据层；
     - 升级 `upsertUsers(_:)` 实现按 `userId` 字段幂等合并写入，并联动刷新 `contacts`、单聊 `conversations`、`contactRequests` 与所有用户资料订阅页面；
     - `ChatViewController` / `MessageCollectionViewCell` 改为按发送者 `userId` 从数据层实时查询 `avatarUrl` 与非空 `nickname`（回退 `userId`，头像加载失败回退首字），进入聊天页与消息列表更新时自动补齐资料，并在资料更新时实时刷新单聊标题与气泡头像/昵称；
     - 修复 `ChatViewController` 与 `MessageCollectionViewCell` 中空插槽 `UIStackView`（`chatBannerStack`、`composerTopStack`、`bubbleTopStack`、`bubbleBottomStack`、`statusStack`）未归零高度导致列表塌陷或气泡垂直间距异常的问题，同时为 `scrollToBottom` 增加 `bounds.height > 0` 防护；
     - `EMImageCache` 兼容本地文件路径头像与图片加载。
  2. **Demo 个人资料与用户资料提供器同步接入（`demo/EasemobDemo/AppDelegate.swift`）**：
     - `KitConfig` 注入 `userInfoProvider` 兜底补全对端昵称与头像；
     - 登录成功、自动登录恢复以及「我的」页面拉取/保存个人昵称与头像时，同步调用 `SdkBridge.shared.upsertUsers` 写回 Kit 数据层，确保聊天页、会话列表与通讯录即时更新。
  3. **补充定制化实拍效果图与文档对比展示（`docs/images/custom/`、`docs/customization.md`）**：
     - 新增 4 张 iOS 模拟器实拍定制效果图：`custom_01_theme_brand.png`（品牌深海蓝 `#2563EB` + 圆角 14）、`custom_02_plus_actions.png`（加号面板隐藏音视频并追加「发送订单」）、`custom_03_slots.png`（顶部业务横幅 + 气泡底部业务标签插槽）、`custom_04_custom_renderer.png`（位置静态地图卡片收发双方向全局渲染）；
     - 更新 `docs/customization.md` 在对应章节嵌入默认与定制效果并排对比表格。
  4. **版本号迭代与单元测试补齐（`Sources/EMKit/Models.swift`、`Tests/EMKitTests/`）**：
     - 迭代 `EMKitVersion.current` 至 `0.3.3`，新增 `testUserProfileUpsertSubscriptionAndBatchFetch` 覆盖资料订阅、幂等合并与批量回填，全部单元测试与 Demo 编译验证通过。

## [0.3.2] - 2026-12-21

- **修改人**：dujiepeng
- **修改时间**：2026-12-21
- **修改版本**：`0.3.2`
- **修改内容**：
  1. **Kit 层清理消息举报 SDK 探测并明确分层边界（`Sources/EMKit/SdkBridgePhase2.swift`、`Sources/EMKit/DataLayerOps.swift`）**：
     - 环信 5.x 客户端 SDK 已明确不再支持消息举报，移除 `SdkBridge.reportMessage` 中动态 selector 探测 `HyphenateChat` `reportMessageWithId` 的代码；
     - `Ops.messageReport` 默认实现调整为通过 `EventNames.feedback`（`messageKey: "message.report.requiresAppServerOverride"`）提示宿主使用 `override(Ops.messageReport)` 对接业务 AppServer。
  2. **Demo 层接管消息举报对接业务 AppServer（`demo/EasemobDemo/ChatService.swift`、`demo/EasemobDemo/AppDelegate.swift`）**：
     - `ChatService` 新增 `reportMessage(messageId:conversationId:conversationType:tag:reason:)`，携带 `Bearer <sessionToken>` 真实请求 `POST /api/messages/report`；
     - `AppDelegate` 初始化 Kit 时通过 `Kit.shared.override(Ops.messageReport)` 接管举报操作并调用 `ChatService.shared.reportMessage`。
  3. **版本号迭代与单元测试补齐（`Sources/EMKit/Models.swift`、`Tests/EMKitTests/`）**：
     - 迭代 `EMKitVersion.current` 至 `0.3.2` 并同步更新单测断言，新增 `testMessageReportDefaultFeedbackAndHostOverride` 覆盖默认提示与宿主接管行为。

## [0.3.1] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.3.1`
- **修改内容**：
  1. **修复环信 5.2.0 登录后默认仅同步会话导致群组与联系人为空的问题（`Sources/EMKit/SdkBridge.swift`、`demo/EasemobDemo/AppDelegate.swift`）**：
     - 在初始化 `EMOptions` 时显式设置 `options.dataSyncType = [.conversations, .contacts, .joinedGroups]`，确保新设备首次登录后自动从服务端同步已加入群组与好友列表，解决 `getJoinedGroups()` 返回空数组的问题。
  2. **新增二期真实联网 E2E 全量验收测试套件（`Tests/EMKitTests/Phase2RealE2ETests.swift`）**：
     - 覆盖引用回复（`builtin.quote`）、消息编辑（`builtin.edit`）、消息置顶（`builtin.pin`）、多选与合并转发（`builtin.forward`）、消息举报（`builtin.report`）、表情回应（`EMKitReaction`）、消息翻译（`EMKitTranslate`）、群话题（`EMKitThread`）共 8 项二期真实联网端到端验收；
     - 通过环境变量 `EMKIT_RUN_PHASE2_REAL_E2E=1` 显式开关控制，离线 CI 默认优雅 `XCTSkip` 不影响常规单测执行。

## [0.3.0] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.3.0`
- **修改内容**：
  1. **核心层与 `HyphenateChat` 5.2.0 二期适配（`Catalog.swift`、`Models.swift`、`SdkBridge.swift`、`SdkBridgePhase2.swift`、`DataLayerOps.swift`）**：
     - 同步最新 `v0.2.0` Catalog 契约，支持 `MessageType.combine`、`CombineBody`、`QuoteRef`、`ReactionItem`、`PinnedMessageInfo`、`ChatThreadInfo`、`TranslationResult` 与 `QuoteCodec`（兼容 `msgId` / `msgID` 跨端 JSON 编解码）；
     - 扩展 `SdkBridge` 支持 `EMCombineMessageBody` / `downloadAndParseCombineMessage`（摘要 `[聊天记录]`）、`ext["msgQuote"]` 解析、编辑态（`isEdited`/`editedAt`）、置顶消息表、Reaction 列表、Thread 概览与译文缓存；
     - 注册全部 19 个二期默认 Op（`message.edit` / `pin` / `unpin` / `loadPinned` / `forward` / `forwardCombine` / `downloadCombine` / `report` / `reactionAdd` / `reactionRemove` / `reactionList` / `reactionDetail` / `translate` 与 `thread.create` / `loadList` / `fetchDetail` / `updateName` / `leave` / `destroy`）；
     - 监听 `EMChatManagerDelegate`（消息编辑、置顶变更、Reaction 变更）与 `EMThreadManagerDelegate`（话题创建/更新/解散/移出），幂等更新内存数据层并派发 `EventNames.messageEdited`、`messagePinnedChanged`、`messageReactionChanged`、`threadChanged`。
  2. **多渲染器有序叠加插槽系统（`Kit.swift`、`Plugin.swift`、`ChatViewController.swift`）**：
     - 新增 `registerSlotRenderer(for:ownerId:priority:renderer:)` 与 `renderSlotViews(for:context:)`，确保同一 `SlotIds.*` 多个插件渲染器按优先级有序叠加、互不覆盖；
     - 完善插件 `replaces` 清理机制，替换旧插件或内置插件时自动清理其插槽渲染器、动作定制器与中间件；
     - `ChatViewController` 接入 `chat.banner`、`composer.top`、`message.bubbleTop`、`message.bubbleBottom`、`message.status` 五大插槽、多选模式底部批量操作栏与回跳定位高亮。
  3. **5 个二期内置插件（默认加载，支持宿主 `replaces`）**：
     - `builtin.quote`（引用回复）、`builtin.edit`（消息编辑）、`builtin.pin`（消息置顶与 `PinnedMessagesViewController`）、`builtin.forward`（单条转发、多选逐条/合并转发、合并转发卡片与 `CombineDetailViewController` / `ForwardTargetViewController`）、`builtin.report`（消息举报与 `ReportMessageViewController`）。
  4. **3 个独立 SPM Product 外部插件包（`Package.swift`）**：
     - `EMKitReaction`（`Sources/EMKitReaction/`，`id: "plugin.reaction"`）：快捷表情栏 + 气泡下方回应胶囊 + 回应成员详情弹窗；
     - `EMKitThread`（`Sources/EMKitThread/`，`id: "plugin.thread"`）：群消息话题入口条 + 群详情「群话题」入口 + `ThreadListViewController` + `ThreadChatViewController`；
     - `EMKitTranslate`（`Sources/EMKitTranslate/`，`id: "plugin.translate"`）：支持 `translateProvider` 自定义接管与环信 SDK 默认翻译 + 气泡下方译文卡片（含收起按钮）。
  5. **Demo 工程接入与单元测试**：
     - `demo/EasemobDemo.xcodeproj` 关联并显式注入 `EMKitReaction`、`EMKitThread`、`EMKitTranslate` 三插件产品（`translateProvider` 优先走环信 SDK，未开通时回退示例译文）；
     - 新增 `Tests/EMKitTests/Phase2Tests.swift`，补齐 `.swiftpm/xcode/xcshareddata/xcschemes/EMKit.xcscheme`，全量单元测试与 Demo 编译全部通过。

## [0.2.5] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.5`
- **修改内容**：
  1. **内置 iOS Demo 工程（`demo/`）**：将 `ios-demo` 源码、资源与 `EasemobDemo.xcodeproj` 迁移合并至 `demo/` 目录（已排除 `.git`、`.build`、`DerivedData`、`xcuserdata`、`.DS_Store` 等临时产物），并将工程本地 Swift Package 依赖路径由 `../easemob-uikit-iOS5.x` 调整为 `..`，保证根目录 `Package.swift` 仅暴露 `Sources/EMKit` 与 `Tests/EMKitTests`。
  2. **补充 `.gitignore` 规则**：新增 `DerivedData/`、`demo/.build/`、`demo/DerivedData/`、`xcuserdata/`、`*.xcuserstate` 忽略规则，避免 Xcode 临时文件污染工作区。
  3. **更新 `README.md` 文档**：新增「运行本仓库 Demo 与配套 AppServer」章节，说明直接打开 `demo/EasemobDemo.xcodeproj` 运行方式，关联配套服务端仓库 `https://github.com/Easemob-Community/server-demo` 及其核心能力与 3 步本地启动指南。
  4. **编译验证**：在 iOS 模拟器上通过 `xcodebuild build` 全量编译验证（`BUILD SUCCEEDED`）。

## [0.2.4] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.4`
- **修改内容**：
  1. **通讯录中文拼音 A–Z / `#` 分组排序（`ContactIndexHelper`）**：基于系统 `CFStringTransform(.toLatin)` + `stripDiacritics` 零依赖提取中文拼音首字母，支持英文首字母归一化、数字/符号归入 `#` 及按昵称（无则回退 `userId`）组内稳定排序，并补齐单元测试 `ContactIndexHelperTests`。
  2. **通讯录右侧滑动字母索引栏与居中放大气泡（`ContactListViewController`）**：保留顶部搜索栏及「新的朋友」「我的群聊」固定入口区；下方好友按 `A`–`Z` / `#` 分区渲染浅灰标题头；右侧叠加自定义竖排 `A–Z #` 索引条（支持点击与 `UIPanGestureRecognizer` 连续上下滑动定位、当前命中字母翡翠绿 `#0E8A78` 圆底白字高亮），滑动或点击时屏幕中央弹出半透明圆形大号字母气泡并在松手后平滑隐藏。
  3. **群详情页对齐 Flutter（`GroupInfoDetailViewController`）**：重构为浅灰白底色 `#F2F5F4` + 三段圆角卡片布局——顶部展示群头像、群名称、群 ID；中间卡片包含「群成员（含人数与右箭头）」和「群话题（点击触发后续期 `featureUnavailable` 事件）」；底部独立圆角白卡片放置按群主身份自动切换的红色「退出群聊 / 解散群聊」按钮。
  4. **补全自包含中文开发者文档**：新增完整 `README.md`（含架构分层、一期能力清单、9 张实拍界面截图展示、SPM 集成步骤、5 分钟快速上手、UIKit/SwiftUI 嵌入、事件与上传下载双进度监听、常见问题排障）与 `docs/customization.md`（覆盖五档 UI 定制、四档行为介入、位置静态地图卡片收发双方向端到端案例、流程编排、数据层 `upsertUsers` 与 `EmPlugin` 插件开发及冲突治理）。

## [0.2.3] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.3`
- **修改内容**：
  1. **底部输入栏统一与多行底对齐**：统一语音、emoji、加号三个按钮为 22pt 视觉尺寸；将单行输入框升级为可自动增高至 4 行的 `UITextView`，多行输入时所有按钮锚定底部对齐。
  2. **文件卡片文案区分收发方**：发送方显示「上传中 xx% / 已上传」，接收方显示「点击下载 / 下载中 xx% / 已下载」。
  3. **全附件消息上传与下载双进度**：在 `SdkBridge.sendSdkMessage` 接入环信 SDK 实时上传进度回调并通过 `subscribeUploadProgress` 透传到图片、视频、文件、语音气泡。

## [0.2.2] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.2`
- **修改内容**：
  1. **微信风格文件卡片（`EMFileBubbleView`）**：纯白圆角卡片，左侧 2 行文件名 + 格式化大小与实时下载进度条，右侧按扩展名着色的文档图标，点击支持下载进度与系统文档预览。
  2. **微信风格语音气泡（`EMVoiceBubbleView` + `EMVoiceWaveView`）**：宽度随秒数弹性伸展，左右方向分别展示三道声波弧线与秒数；点击自动下载并播放，播放期间展示三道声波逐级律动动画，播完自动复位。
  3. **纯净圆角图片气泡**：去除外层多余绿/白边框，呈现干净无边圆角图片卡片。
  4. **居中时间分组条补齐「星期X HH:mm」** 格式。

## [0.2.1] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.1`
- **修改内容**：
  1. **微信风格视频三态气泡（`EMVideoBubbleView`）**：
     - 发送视频自动抽取首帧封面（`AVAssetImageGenerator`）与真实时长（`AVURLAsset`）写入 `EMVideoMessageBody.thumbnailLocalPath` / `duration`；
     - 气泡改为圆角封面缩略图 + 底部渐变 + 右下角格式化时长（`M:SS`）；
     - 发送方显示中央播放按钮（点击拉起 `AVPlayerViewController` 全屏播放）；接收方未下载时显示中央下载按钮，点击后调用 `SdkBridge.downloadAttachment(messageId:onProgress:)` 实时展示环形下载进度条与百分比，下载完成后自动切换为播放按钮。
  2. **居中时间分组条**：移除每条气泡底部重复时间戳，改为间隔超过 5 分钟显示一条居中时间标签（`HH:mm` / `昨天 HH:mm` / `M月d日 HH:mm`）。

## [0.2.0] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.0`
- **修改内容**：
  1. **设计稿视觉体系全量对齐**：升级 `EMKitTheme` 默认色板至设计稿翡翠绿（`#0E8A78`）+ 浅灰绿背景（`#F2F5F4`）+ 纯白卡片（`#FFFFFF`），新增 `EMAvatarView`、`EMSearchBarView`、`EMToast` 与统一导航/TabBar 外观。
  2. **聊天页交互与气泡全面重构（`ChatViewController`）**：
     - 完整支持键盘高度动态跟随、进入聊天隐藏底部 TabBar、拖拽/点击空白收起键盘与加号面板；
     - 气泡补齐左右头像、己方翡翠绿微直角气泡与对方白底细边框气泡，修复自定义名片气泡外框露边；
     - 改为**长按**弹出消息操作菜单，单击支持图片全屏预览、语音播放、位置查看、名片跳转；
     - 底部栏补齐语音按住说话录制、表情快捷输入、动态「`+` / 发送」按钮，重绘 4×2 加号面板并接通系统 `PHPickerViewController`（图片/视频）、相机、`UIDocumentPickerViewController` 真实发送。
  3. **会话列表、通讯录、真搜索加好友与多选建群重构**：
     - 会话列表新增搜索栏、下拉刷新、红底未读角标、置顶高亮与删除二次确认；
     - 新增 `AddContactViewController`（调用 `Ops.contactSearchUser` 真模糊搜索加好友）、`CreateGroupViewController`（勾选好友发起群聊）、`StartSingleChatViewController`；
     - 好友申请页直接展示「同意 / 拒绝」按钮与完整申请理由，用户资料与群详情页危险操作补齐二次确认弹窗。
  4. **主 Tab 容器扩展**：`EMKitTabBarController` 支持传入可选「我的」Tab 视图控制器并实时同步未读角标。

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
