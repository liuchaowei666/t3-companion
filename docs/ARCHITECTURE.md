# T3 Companion 架构

`com.lcw.t3companion` 使用 HarmonyOS Stage 模型和原生 ArkUI。界面、导航、消息排版和交互均由 ArkTS 实现，无 ArkWeb 依赖。下表中的模块均位于 [entry/src/main/ets](../entry/src/main/ets/)。

## 模块与状态

| 模块 | 职责 |
| --- | --- |
| [EntryAbility](../entry/src/main/ets/EntryAbility.ets) | 加载页面，在窗口就绪后发布通知目标和 OAuth 回调。 |
| [pages/Index](../entry/src/main/ets/pages/Index.ets) | 持有导航栈、连接、草稿和待处理请求。管理前后台、网络变化、刷新和提交。切换会话时取消旧读取，并按请求版本丢弃迟到结果。 |
| [components](../entry/src/main/ets/components/) | `LoginView`、`InboxView`、`ChatView`、`SettingsView` 组成页面。`MarkdownView`、`ApprovalCard`、`QuestionCard`、`DiagnosticsCard` 和 `OfflinePill` 负责局部交互。`Theme` 引用浅色和深色资源共用的颜色名称。 |
| [ChatTimeline](../entry/src/main/ets/ChatTimeline.ets) | 协调搜索、分页、滚动与跟随最新消息。`MessageWindow` 保留完整快照并按 80 条展开，`MessageSearch` 定位匹配，`MessageText` 拆分文字与代码，`ChatLabels` 提供可见及读屏文案。 |
| [T3](../entry/src/main/ets/T3.ets) · [LiveUpdates](../entry/src/main/ets/LiveUpdates.ets) | 读取快照、派发命令、订阅收件箱或会话。事件触发合并刷新，前台每 7 秒轮询兜底。`NetworkMonitor` 通知页面暂停和恢复。 |

组件通过 `@Prop` 接收显示状态，通过 `@Link` 共享表单、刷新状态和时间线，通过类型化回调请求操作。消息行使用 `@Observed` 类并通过 `@ObjectLink` 在 `MarkdownView` 中就地更新，稳定行键保留委托卡片展开状态。问题卡本地维护未提交的回答。审批和问答按会话 ID 与请求内容生成列表键，提交时 `Index` 再次检查所属会话和请求是否仍然有效。

## 连接与安全边界

- 主机直连使用 HTTPS 和 WSS。T3 Connect 由 `ClerkAuth` 处理系统浏览器 PKCE 登录或使用已有 Clerk 会话，`ConnectAuth`、`Relay` 和 `EnvironmentSession` 负责令牌交换、环境选择与连接。`ConnectHttp` 校验 HTTPS 目标并禁用重定向，环境会话另行校验 WSS 地址。
- [Dpop](../entry/src/main/ets/Dpop.ets) 使用 HUKS 生成不可导出的 P-256 私钥并在系统内完成 ES256 签名。只导出公钥，设置页仅显示公钥指纹。
- [Storage](../entry/src/main/ets/Storage.ets) 只保存公开配置、最近主机、环境摘要和显示偏好。当前登录流程仅在内存中使用会话和访问令牌。[SecureStore](../entry/src/main/ets/SecureStore.ets) 提供 AssetStoreKit 令牌存取接口，访问级别为 `DEVICE_UNLOCKED`，当前流程未启用令牌持久化。
- 日志不得写入令牌、JWT、签名材料、回调 URI、含票据的连接地址或消息正文。复制推送令牌需要用户主动操作，剪贴板限定本机。[.gitignore](../.gitignore) 排除 `signing/`，构建脚本调用独立签名程序并验签。

## 通知点击路径

1. 电脑端 [relay.py](../relay.py) 只读轮询 SQLite 的 `orchestration_events`，按序号推进游标。启用发送后通过华为 Push Kit v3 发送固定状态提示，可选的合法会话 ID 放入 `clickAction.data.threadId`。通知不包含对话或命令正文。
2. 用户点击通知后，系统将 Want 交给 `EntryAbility.onCreate`（冷启动）或 `onNewWant`（运行中）。入口检查 ID 的类型、长度和空白，待当前窗口加载成功后写入 `AppStorage.pendingThreadId`。
3. `Index` 通过 `@StorageLink` 监听目标，在页面可见、已连接、导航就绪且无提交进行时消费一次。若收件箱中没有目标，先创建占位会话再向已认证主机请求详情。通知本身不授予访问权限。

## 上游协议基线

兼容性以 T3 Code 快照 [0a80af2b](https://github.com/pingdotgg/t3code/tree/0a80af2b16242e776d7be9e2def17f7eb995e632) 为准。HTTP 使用 `x-t3-orchestration-protocol: 2`，WSS 使用 `orchestrationProtocol=2`。订阅使用 `orchestration.subscribeShell` 和 `orchestration.subscribeThread`，消息与请求回复通过 `orchestration.dispatchCommand` 传递 `message.dispatch` 和 `runtime-request.respond`。

Relay 沿用上游客户端接受的 `clientKeyThumbprint` 兼容字段，契约首选 `clientProofKeyThumbprint`。浏览器登录能否获得符合 Relay 模板的凭据取决于 Clerk 部署。[协议与本地模拟主机测试](../tests/integration.test.mjs) 覆盖客户端行为，真实登录和通知送达需单独联调。
