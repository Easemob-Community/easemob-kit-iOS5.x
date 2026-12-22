# EMCallKit 变更日志

本文件记录独立音视频通话套件 `EMCallKit`（与 `EMKit` 完全平级、零 `EMKit` 依赖）的每一次版本迭代与功能变更。

---

## [0.1.1] - 2026-12-22

- **修改人**：Antigravity AI
- **修改版本**：`0.1.1`
- **修改内容**：
  - **真实头像异步渲染与缓存（`EMCallViewController`、`EMCallManager`）**：新增零外部依赖的 `EMCallImageCache` 与 `EMCallAvatarView`，优先加载用户真实头像 `avatarUrl`，未配置或加载失败时优雅回退四色首字占位；`EMCallManager` 新增 `avatarUrl(for:)` 与 `updateProfiles(_:)` 公开方法。
  - **1v1 视频与群组多人宫格视觉打磨**：
    - 1v1 视频通话页新增深青渐变氛围底、顶部实时计时器胶囊、左上角对方真实头像/昵称信息胶囊与安全区自适应画中画小窗。
    - 群组多人宫格优化为带真实头像、底部暗底中文昵称胶囊、右上角状态指示点角标（细化 `.ringing` 为「振铃中」、`.joined` 为「通话中」）与右上角「+ 拉人」胶囊按钮。
    - 优化未链接 `AgoraRtcKit` 时的占位渲染，消除与 Home Indicator 或宫格昵称条的重叠。
  - **实拍验收与文档补全**：在 `docs/images/callkit/` 补充 3 张 iOS Simulator 真实运行高清截图，并在根 `README.md` 新增「三期独立 EMCallKit 实拍展示」并排表格。

---

## [0.1.0] - 2026-12-21

- **修改人**：Antigravity AI
- **修改版本**：`0.1.0`（三期初始版本）
- **修改内容**：
  - **独立包结构**：在 `Package.swift` 中新增平级 library product `EMCallKit`（源码 `Sources/EMCallKit/`，测试 `Tests/EMCallKitTests/`），零 `EMKit` 依赖。
  - **核心状态机客户端（`EMCallManager`、`EMCallModels`、`EMCallServerClient`）**：
    - 完整对接 `server-demo v1.1.0` CallKit REST 接口（`invite`、`ring`、`accept`、`reject`、`cancel`、`hangup`、`joinGroupCall`、`inviteMore`、`heartbeat`、`renewToken`、`getCallSnapshot`、`getActiveCalls`、`registerPushDevice`、`unregisterPushDevice`），全控制接口自动携带 `requestId` 幂等键。
    - 完整处理环信 `emkit.call.*` CMD 穿透信令，严格按 `stateVersion` 单调递增过滤乱序与过期包；支持同账号多端停铃（`emkit.call.handled_on_other_device`）。
    - 自动每 5 秒发送心跳保活，支持 `UIApplication.willEnterForegroundNotification` 切前台与 IM 重连后自动调用 `syncActiveCalls()` 恢复宽限期内通话或清理幽灵状态。
  - **声网 RTC 适配层（`EMCallRtcEngine`）**：
    - 定义统一媒体协议 `EMCallRtcEngine`，提供支持 `#if canImport(AgoraRtcKit)` 条件编译的 `EMAgoraRtcAdapter`（未引入 `AgoraRtcKit` 时自动进入可编译占位提示模式）以及供单测与模拟器使用的 `EMMockCallRtcEngine`。
  - **iOS 原生 CallKit + PushKit 桥接（`EMCallSystemBridge`）**：
    - 严格遵守 iOS 13+ 红线：收到 VoIP Push 时同步调用 `provider.reportNewIncomingCall`，并并发调用 `GET /api/calls/{callId}` 校验权威状态，若已取消/超时则毫秒级关闭来电页防幽灵来电；自动上报 `apnsVoipToken`。
  - **纯 UIKit 独立通话界面（`Sources/EMCallKit/UI/`）**：
    - `EMCallViewController`：覆盖呼出等待、来电振铃、1v1 语音/视频（画中画可拖拽小窗 + 弱网重连提示 + 静音/免提/摄像头/翻转/最小化）与群组多人自适应宫格（支持拉人与独立离开）。
    - `EMCallFloatingWindow`：可拖拽自动吸边的最小化悬浮小窗。
    - `EMCallRecordBubbleView` 与 `EMGroupCallBannerView`：标准话单气泡视图（解析 `emkit_call_record`）与群聊顶部进行中通话横幅视图。
