# T3 Companion · 鸿蒙原生 ArkUI

应用包名 `com.lcw.t3companion`，版本见 [app.json5](AppScope/app.json5)。目标设备为华为 Mate 70 Pro（PLR-AL50，HarmonyOS 7.0.0.130）。使用 HarmonyOS SDK `26.0.1`，最低兼容版本 `5.0.3(15)`。应用使用原生 ArkUI，无 ArkWeb 依赖。

[架构说明](docs/ARCHITECTURE.md) 涵盖 ArkUI 组件与状态、凭据边界、通知跳转和上游协议基线。

## 醒来后 3 分钟联调清单

1. **第 1 分钟，主机直连。** 在手机填写受信任的 T3 主机 HTTPS 地址和会话令牌。打开测试会话，发送一条消息，在电脑端确认只收到一次。检查「运行中」「待处理」计数和聊天页的「实时」标签。
2. **第 2 分钟，通知。** 回到收件箱，进入「设置」→「授权通知并获取令牌」→「复制推送令牌」。用安全渠道在电脑上配置 `HUAWEI_DEVICE_TOKEN`、`HUAWEI_PROJECT_ID` 和 `HUAWEI_JWT`，不要粘贴到聊天或命令行。先运行 `python relay.py --test-push` 检查脱敏预览，再运行 `python relay.py --test-push --send`，确认手机收到「T3 Code 测试提醒」。使用轮换文件时加 `--jwt-file` 和受限文件路径。
3. **第 3 分钟，T3 Connect。** 断开直连，切到「T3 Connect」，填写受信任的 Relay 地址和工作邮箱，点「发送验证码」，输入邮箱验证码后点「登录并同步环境」，选择环境。需要密码登录时可在第二步切换；OAuth 浏览器登录和手动会话令牌保留在「高级选项」。若提示设备待批准，在电脑上批准后重试。打开同一会话，检查电脑端的新消息能否同步，短暂断网后确认恢复更新。

## 连接和会话

登录页提供「主机直连」和「T3 Connect」两个模式。选择「主机直连」，输入可从手机访问的 T3 主机 HTTPS 地址和会话令牌。系统需信任主机的 TLS 证书。

- 成功直连后，[本机偏好设置](entry/src/main/ets/Storage.ets) 按最近使用时间保留最多 8 台主机。每条记录仅包含规范化的 HTTPS 源地址、由主机名和端口生成的标签、上次连接时间。旧版 `host_origin` 可自动回填，增删时同步更新。仅保存上次直连的源地址用于自动重连，令牌由系统安全存储加密保存。
- 横向滑动「最近主机」可查看其他主机。点标签填入地址，切换地址时清空已填令牌。点「×」移除记录。选择主机不会自动登录。
- [网络监听](entry/src/main/ets/NetworkMonitor.ets) 使用 NetworkKit 的 [NetConnection.register](https://github.com/openharmony/docs/blob/master/en/application-dev/reference/apis-network-kit/js-apis-net-connection.md#register) 和 `ohos.permission.GET_NETWORK_INFO`。默认网络不可用时显示「离线」，暂停订阅和轮询。网络恢复 300 毫秒后，仍在前台的当前会话会从上次快照序号重新订阅并刷新。离开页面后注销监听。网络可用仅表示设备有默认网络，主机仍可能不可达。
- 点收件箱搜索框旁的「最近更新」可切换为「待处理优先」。快照更新时，需要审批或回答问题（`user_input`）的会话会自动移到前面。各组均按更新时间从新到旧排列，时间相同时保留主机返回的顺序，无效时间排在组尾。切换排序会保留搜索词和筛选条件。
- 聊天页右上角「•••」可刷新当前会话、复制会话 ID 到本机剪贴板，或在舒适和紧凑间距间切换。[本机偏好设置](entry/src/main/ets/Storage.ets) 通过 ArkData Preferences 保存 `chatDensity`（默认 `comfortable`，可选 `compact`）和 `inboxSort`（默认 `recent`，可选 `pending_first`）。重新启动后自动恢复，各主机共用。
- 点「•••」→「搜索消息」，在当前会话已取得的完整快照中[查找关键词](entry/src/main/ets/MessageSearch.ets)。匹配忽略大小写和关键词两端的空白，同一条消息只计一次。结果从最新到最早排列，显示「1 / N」，点「‹」「›」可循环切换。跳到较早的结果时，[消息窗口](entry/src/main/ets/MessageWindow.ets) 按每页 80 条自动展开，气泡显示「当前匹配」。实时刷新尽量保留选中的消息。点「×」、按返回键或再次使用菜单可关闭搜索，点「回到最新」会关闭搜索并恢复跟随。关键词不保存、不发送到主机。
- 登录页和收件箱均可打开「设置」→「诊断与版本」。只读卡片从系统读取本应用包名和版本，用 `canIUse` 检查 HUKS、CryptoFramework 摘要、NetworkKit 网络连接和 Push Kit 接口。接口可用不代表推送已配置。「在线」表示设备有默认网络。登录前 WebSocket 显示「未连接」，登录后显示「实时」「重连中」或「轮询」。重连次数仅统计本次连接中实际执行的 WebSocket 退避重试，切换会话、取消计时器和首次订阅不计入，断开主机连接后清零。诊断卡不读取或记录凭据及消息内容。

- [T3.ets](entry/src/main/ets/T3.ets) 使用协议 v2，读取 `GET /api/orchestration/shell` 和 `GET /api/orchestration/threads/:id`。通过 WSS 的 `orchestration.dispatchCommand` 发送消息和回复请求。
- [LiveUpdates.ets](entry/src/main/ets/LiveUpdates.ets) 按页面订阅 `orchestration.subscribeShell` 或 `orchestration.subscribeThread`。收到事件后合并 300 毫秒内的变化，重新读取 HTTP 快照。重连从最近应用的快照序号继续，退避时间为 1 至 30 秒。心跳间隔 15 秒，等待响应 10 秒。前台列表和聊天页保留 7 秒轮询与下拉刷新，退到后台或断开连接后停止订阅和轮询。
- 发送结果不明时，同一会话重试最近一条未修改的消息会沿用原 `commandId`、`messageId` 和发送模式。收到确认或在快照中匹配到该消息后结束重试。不会自动重发，重试记录不跨登录或进程保存。
- [Index.ets](entry/src/main/ets/pages/Index.ets) 使用 Navigation、NavPathStack、Search、List 和 Refresh。使用系统浅色和深色资源。登录页独立显示，连接后以会话列表为导航首页，使用 `NavigationMode.Auto` 在手机竖屏显示单栈，在符合系统宽度条件的平板和折叠屏显示列表与详情。用户消息靠右，助手消息靠左，显示本地时间。任务运行时在输入框上方显示进度和「运行中…」。每条消息头部和代码块头部各有独立的「复制」按钮（真实 Button 并提供无障碍标签）：消息按钮复制去除内部包装后的正文并提示「消息已复制」，代码按钮复制整块代码并提示「代码已复制」。长按正文或代码仍可选择复制。
- 支持审批确认和拒绝。对 `user_input` 请求显示具体问题，支持通过 `runtime-request.respond` 一次提交多道实时单选或文本题。选项优先发送原始 `value`。多选、依赖预览、非实时或缺少题目详情的请求请在电脑端处理。
- 「全部」「待处理」「运行中」按当前搜索结果统计会话数。含待处理请求的运行中会话会同时出现在后两项中。聊天页在 WebSocket 打开后显示「实时」，断线后显示「重连中」，无有效订阅序号或退避超过 7 秒时显示「轮询」。后台暂停更新。
- 搜索或筛选没有结果时，点「清除筛选」即可清空搜索并回到「全部」。收件箱为空时可直接点「刷新列表」。
- 聊天按设备本地日期分组，显示「今天」「昨天」、月日或跨年的完整日期。气泡只显示时分。默认加载最新 80 条，「回到顶部」到达已加载记录开头，可点「加载更早消息」每次再加载最多 80 条。跟随最新消息时增量更新平滑滚动。手动上滑会暂停跟随，发送、刷新或键盘变化不会强制跳到底部。滚到底部或点「回到最新」即可恢复，待处理时按钮会显示问题或审批数量。
- [MessageText.ets](entry/src/main/ets/MessageText.ets) 用原生 Text 和 Span 展示行内代码、粗体、斜体、删除线、多行粗体、一级至六级标题、有序和无序列表及水平分隔线。连续相同样式合并为一个 Span；嵌套列表按缩进对齐。围栏代码保留缩进和原文，在横向滚动区域中显示并支持点击复制。Markdown 表格移除分隔线并按「单元格 · 单元格」展示；链接和图片解析平衡括号目标，只显示标签或替代文字，隐藏 `file://` / `t3-thread://` 等原始地址。内部 `<t3_code_instructions>` 块会被移除，`<user_request>` 包装即使伴随额外上下文也会解开。
- 带 `delegatedCompletion` 或 `Delegated task ...` 头的委托子任务消息在 [MarkdownView.ets](entry/src/main/ets/components/MarkdownView.ets) 中显示为紧凑卡片（「子任务已完成 / 已取消 / 超时 / 失败 · 标题」），默认收起，仅卡片头部行可点按展开/收起并播报「已展开 / 已收起」；代码区和正文区不会误触折叠。委托头通过整个首行元数据解析，支持转义引号和嵌套括号，且不显示原始或 URL 编码的子会话 ID；`delegatedCompletion.status` 优先决定完成状态。聊天行使用稳定的 `消息 ID + 日期分组` 键和 `@Observed` / `@ObjectLink` 就地更新文本，流式刷新时保留委托卡片的展开状态。代码正文不再被容器的无障碍文本遮蔽，读屏可直接读取代码与正文。
- 登录页的邮箱、密码、验证码、两步验证码及主机地址/令牌输入框均绑定 `enterKeyType` 与 `onSubmit`：`Next` 跳到下一个输入框，末项 `Done` 直接提交。聊天输入框回车或点「发送」提交后释放输入焦点并收起软键盘。

## T3 Connect 登录和选择环境

1. 输入受信任的 Relay HTTPS 源地址，不含路径、查询参数或用户信息；输入框下方实时提示格式并可将裸主机自动补全为 `https://`。只向可信的 Relay 提交 Clerk 凭据，成功登录后仅保存公开 Relay 地址。
2. 「邮箱登录」可预先选择「验证码登录」或「密码登录」。[ClerkFrontendAuth.ets](entry/src/main/ets/ClerkFrontendAuth.ets) 直接调用 Clerk Frontend API v1（默认 `https://clerk.t3.codes`，JWT 模板 `t3-relay`），无需配置 OAuth 回调白名单：验证码模式填写工作邮箱并点「发送验证码」，再输入 6 位验证码并点「登录并同步环境」，支持 60 秒重发倒计时；密码模式直接校验密码，不发送验证码。成功第一步后若 Clerk 返回 `needs_second_factor`，会解析 `supported_second_factors`：优先使用 `totp`（输入身份验证器 6 位动态码），其次 `email_code` / `phone_code`（通过 `prepare_second_factor` 发送验证码后输入），再调用 `attempt_second_factor` 完成两步验证；不支持的因子会保留提示并给出「改用浏览器登录 Clerk」入口。成功后换取 `t3-relay` JWT，交给现有 `RelayClient` 和 `ConnectAuth` 完成环境列表同步与 DPoP 交换。内存中的来源隔离 Cookie 容器会捕获并回传 Clerk 的 `Set-Cookie`（如 `__client`、`__client_uat`）和轮换的 `Authorization` 头；取消、断开、切换模式或更换邮箱/地址时清除，绝不持久化或记录 Cookie。验证码错误、两步验证码错误、密码错误、频率限制、账号未启用所选登录方式、暂不支持的两步验证方式、Relay 401 且 Clerk 会话已过期时显示中文提示；Relay 401 且内存 Clerk 会话仍有效时会按需刷新 JWT 后重试一次。邮箱、验证码、两步验证码、密码和 JWT 仅驻留内存，不写入日志或设备存储。
3. 浏览器登录和手动会话令牌收在「高级选项」中。浏览器登录需要 Clerk 发行方 HTTPS 源地址和公开 OAuth Client ID。管理员需要在 [Clerk 公开应用设置](https://clerk.com/docs/guides/configure/auth-strategies/oauth/how-clerk-implements-oauth) 中启用 Public、PKCE S256、openid 和 JWT 格式访问令牌，并登记精确回调 `t3companion://oauth/callback`。不要填写客户端密钥或 SDK 发布密钥。应用从发行方的 `/.well-known/oauth-authorization-server` 获取端点，要求换证端点同源。点击「用系统浏览器登录 Clerk」后，[ClerkAuth.ets](entry/src/main/ets/ClerkAuth.ets) 用系统随机源生成独立的校验码和 state。[EntryAbility.ets](entry/src/main/ets/EntryAbility.ets) 接收回调后，页面立即清除 AppStorage 中的 URI，检查路径、重复参数、state 和 10 分钟有效期。
4. 上游移动端通过 Clerk SDK 的 JWT 模板取得 Relay 凭据。邮箱验证码或公开 OAuth 应用签发的 JWT 必须满足部署方的签发者、受众和声明要求。缺少公开客户端配置或 Relay 不接受 OAuth JWT 时，可在「高级选项」直接输入已有的 Relay 专用 Clerk JWT，点击「验证令牌并同步环境」。仅当环境列表请求和 DPoP 交换都成功后才显示可选择的环境。
5. 点击环境名称。应用按 [T3 Connect 协议](https://github.com/pingdotgg/t3code/blob/42c1d0ab70afe91798bec3dcad610bc96b0a216e/docs/internals/06_t3-connect.md) 获取临时凭据。[EnvironmentSession.ets](entry/src/main/ets/EnvironmentSession.ets) 匿名请求 `/.well-known/t3/environment` 核对环境标识，使用同一把 HUKS 密钥向环境的 `/oauth/token` 换取 DPoP 会话。若提示设备待批准，请在电脑端批准后重试。首份会话列表验证通过后打开收件箱，并清除 Clerk 和 Relay 凭据。环境会话过期需断开重连。

Connect 的每次 HTTP 读取都使用独立证明。订阅、重连和发送命令都会重新申请 `/api/auth/websocket-ticket/rpc` 票据，仅在 404 时为旧路径重新生成证明再申请。升级证明使用 GET、对应的 HTTPS 路径和票据的摘要，签名前后均检查票据有效期。直连模式通过 WSS 请求头携带 Bearer。请勿记录 WebSocket URL、回调 URI、授权头或网络响应正文。

偏好设置只保存公开配置及环境名称和标识。缓存列表用于展示，必须重新验证才能连接。直连和 Connect 的 HTTP 请求均禁止自动重定向。API 23 起使用 NetworkKit，API 15 至 22 使用 RemoteCommunicationKit。

- [Dpop.ets](entry/src/main/ets/Dpop.ets) 使用 HUKS 和 CryptoArchitectureKit 生成 ES256 DPoP 证明。签名私钥不导出。通过 `canIUse` 检查 HUKS Core 和 MessageDigest 能力，缺失时停止操作。SDK 26.0.1 的能力检查器将版本后缀一并比较，因此仅在运行时检查覆盖的语句上使用 `@SuppressWarnings syscap`。
- [ConnectAuth.ets](entry/src/main/ets/ConnectAuth.ets) 在内存中按 Relay 地址、Clerk 会话、密钥指纹和权限范围缓存令牌。提前 5 秒失效，合并并发交换，重置后丢弃仍在进行的交换结果。
- [Relay.ets](entry/src/main/ets/Relay.ets) 使用表单编码请求 `POST /v1/client/dpop-token`，使用 Clerk Bearer 请求 `GET /v1/environments`，使用 DPoP 和密钥指纹请求 `POST /v1/environments/:id/connect`。通过 `connectWithSession` 获取托管端点和短期凭据，遇到 `invalid_bearer` 时重新交换并重试一次。退出时调用 `resetTokenCache()`。
- [SecureStore.ets](entry/src/main/ets/SecureStore.ets) 提供仅在设备解锁后可访问的 Asset Store 加密存储，区分记录不存在和存储失败。冷启动时使用加密保存的直连令牌重连。断开连接或重连收到 HTTP 401/403 时清除凭据，网络故障时保留以供重试。

## 桌面服务卡片与实况窗

在 Mate 70 Pro 上安装应用后，长按桌面的 T3 Companion 图标，选择「服务卡片」，左右滑动选择「T3 Code · 概览」或「T3 Code · 收件箱」，点「添加到桌面」。不同系统版本也可从桌面编辑模式的「服务卡片」中搜索应用。打开应用并连接主机后，卡片随收件箱刷新。

- 2×2 概览显示待处理、运行中、失败数量和更新时间。点按打开应用。
- 2×4 收件箱按待处理、运行中、失败的顺序显示最多三行。点按会话可跳转，未连接时请先连接原主机。只有 UUID 格式的会话 ID 用于跳转，其他行打开应用。等待审批的运行可同时计入两个数量，只显示一行。
- 卡片读取本机上次同步的摘要，不会独立联网。应用在后台时数据可能滞后。主动断开、检测到离线或会话过期时清空摘要。标题最多 48 个字符，疑似敏感内容替换为「会话」，不读取消息正文。桌面或锁屏可能显示标题，请避免在标题中填写隐私信息。

实况窗（灵动岛）优先显示「待处理 N」，其次显示「运行中 N」和标题。仅剩失败、空闲或断开时结束。点按可打开对应会话。实际展示位置和样式由系统决定。

「诊断与版本」中的「实况窗 · 支持」仅表示系统提供接口。开发者还需在华为开发者中心 / AppGallery Connect 为该应用申请 Live View Kit 对应场景（PROGRESS）并通过审核，用户需在系统设置中允许应用使用实况窗。未获批、未授权或模拟器不支持时可能没有胶囊，收件箱与桌面卡片仍可使用。

## Push Kit 与 Windows 通知转发

手机设置页可申请通知权限并获取 Push Kit 设备令牌。通过安全渠道配置到电脑端，勿提交令牌、JWT、私钥或签名目录。通知携带的 `threadId` 可在冷启动或运行中打开对应会话，未连接时等待登录。

[relay.py](relay.py) 只读访问 `~/.t3/userdata/statev2.sqlite`，可用 `--db` 指定路径。

- `python relay.py --check` 检查事件表。
- `python relay.py --status` 只读显示事件表是否可读、最新序号、保存的游标和积压事件数。仅以 YES / NO 显示 `HUAWEI_PROJECT_ID`、`HUAWEI_DEVICE_TOKEN`、`HUAWEI_JWT` 和 `HUAWEI_PUSH_CATEGORY` 是否已设置。提供 `--jwt-file` 时优先检查文件是否存在且非空。若 JWT 存在，则仅在本地按 base64url 解码载荷读取 `exp`，以 `valid`、`expiring_soon`（24 小时内到期）、`expired` 或 `unknown` 报告 `JWT expiry`，绝不打印令牌内容。即使带有 `--send`，诊断也不会发送请求或写入状态文件。
- 指定 `--state-file` 可检查观察或发送模式的已有游标。积压量按游标之后的实际事件行数计算，包含不会触发通知的事件。未指定文件或文件不存在时，游标和积压量显示 `N/A`。数据库不可读、状态无效或游标超过最新序号时退出码为 1，无法计算的积压量显示 `N/A`。
- `python relay.py` 在本机观察新事件。
- `python relay.py --test-push` 不需要凭据，只打印脱敏 JSON。加 `--send` 后仅请求一次，不重试，不带会话 ID，不读数据库也不更新转发游标。服务端接受请求后，请在设备上确认实际送达。
- 仅在华为自分类权益获批后，设置 `HUAWEI_PUSH_CATEGORY` 或传入 `--category` 和获批的分类标识。命令行优先，普通通知与测试通知均写入 `payload.notification.category`，未设置或为空白时省略此字段。
- 配置环境变量 `HUAWEI_PROJECT_ID`、`HUAWEI_DEVICE_TOKEN` 和 `HUAWEI_JWT`（不含 Bearer 前缀），再运行 `python relay.py --send`。仅转发固定状态提示和可选的会话 ID，不包含对话或命令内容。临时错误最多尝试三次，间隔 2 秒和 4 秒。仍未确认送达时保留该事件，等待 30 秒后重试，避免后续事件越过失败项。HTTP 401/403 会立即判定为认证失败并给出检查项目 ID、设备令牌和 JWT（必要时刷新）的可操作提示，不再按临时错误重试或显示「Delivery unconfirmed」。事件缺少 `id` 时去重键回退到事件序号。控制台只显示固定提示和进度。

可选参数示例（PowerShell）：

```powershell
python relay.py --state-file "$HOME/.t3/relay-monitor.json"
python relay.py --status --state-file "$HOME/.t3/relay-send.json" --jwt-file "$HOME/.t3/push.jwt"
python relay.py --send --state-file "$HOME/.t3/relay-send.json" --jwt-file "$HOME/.t3/push.jwt"
```

- `--jwt-file` 指向受限访问的 UTF-8 纯文本文件，内容为单个 JWT，优先于 `HUAWEI_JWT`。由外部签发程序在到期前原子替换文件。转发器每次请求前重新读取，文件无效时不会回退到环境变量。没有内置 OAuth 换证流程。
- `--state-file` 首次从当前最新序号开始，后续重启从上次确认的位置继续。每个数据库、运行模式和进程使用独立文件。文件包含数据库路径、模式、游标和最近 2048 个去重键的摘要，不包含令牌、消息或命令。文件损坏、模式不符或序号回退时停止并报错。省略此参数则每次启动只观察新事件。
- 转发成功后原子替换状态文件。如果服务端已接收、但响应丢失或进程在写入前中断，重试仍可能重复送达。需要服务端支持幂等才能彻底消除此窗口。

### Windows 任务计划程序

[启动脚本](start-relay.ps1) 使用当前账户的 Python 和环境变量。按 [华为 Push Kit v3 鉴权说明](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/push-scenariozed-api-request-struct/)，HarmonyOS 5 及以上使用服务账号 JWT，OAuth 2.0 凭据不可用。

单次预演用 `.\start-relay.ps1 -TestPush`，单次实发用 `.\start-relay.ps1 -TestPush -Send`。可用 `-Category` 覆盖环境变量。省略 `-TestPush` 和 `-Check` 时沿用常驻发送模式。

1. 在运行任务的普通用户账户中配置 `HUAWEI_PROJECT_ID` 和 `HUAWEI_DEVICE_TOKEN`。推荐将 `HUAWEI_JWT_FILE` 指向仅该账户可读且由签发程序轮换的文件，也可指定 `-JwtFile` 覆盖路径。未指定文件时读取 `HUAWEI_JWT`。不要把凭据值写进任务参数、脚本或日志。
2. 先执行 `.\start-relay.ps1 -Check`，仅检查数据库。正常启动用 `.\start-relay.ps1`，默认启用发送并写入 `$HOME/.t3/relay-send.json`，可用 `-StateFile` 覆盖。用 `-Python` 指定解释器绝对路径。
3. 在项目目录用当前用户运行[注册脚本](scripts/register-relay-task.ps1)。不带参数即可注册或更新，下一次登录时自动启动。修改账户环境变量后重新登录。不要同时手动运行使用同一状态文件的第二个进程。

```powershell
.\scripts\register-relay-task.ps1 -WhatIf
.\scripts\register-relay-task.ps1
.\scripts\register-relay-task.ps1 -Unregister -WhatIf
.\scripts\register-relay-task.ps1 -Unregister
```

任务名称包含当前账户的 SID。任务以当前登录用户的普通权限运行，只向启动脚本传入 Python 路径。脚本或 Python 移动后需重新注册。任务忽略重复启动，不限运行时长，允许电池供电，失败后每隔一分钟重启一次，最多三次。`-WhatIf` 只预演，`-Unregister` 删除计划。若转发器仍在运行，另行结束该实例。

## 构建与验证

### v2 原生单色界面

收件箱和会话页用 ArkUI 原生毛玻璃叠加在可回弹的列表上。列表按顶栏和输入区的实际高度预留空间。点收件箱的搜索图标可展开搜索和排序。助手回复直接排在页面上，状态色仅用于小圆点。

以下截图来自鸿蒙模拟器上的隔离示例数据，聊天页截取了列表滚动后的状态。

| 页面 | 浅色 | 深色 |
| --- | --- | --- |
| 收件箱 | [浅色](docs/shots/v2-inbox-light.jpeg) | [深色](docs/shots/v2-inbox-dark.jpeg) |
| 聊天 | [浅色](docs/shots/v2-chat-light.jpeg) | [深色](docs/shots/v2-chat-dark.jpeg) |
| 审批与问题 | [浅色](docs/shots/v2-cards-light.jpeg) | [深色](docs/shots/v2-cards-dark.jpeg) |
| 登录 | [浅色](docs/shots/v2-login-light.jpeg) | [深色](docs/shots/v2-login-dark.jpeg) |
| 设置 | [浅色](docs/shots/v2-settings-light.jpeg) | [深色](docs/shots/v2-settings-dark.jpeg) |

### 2026-12-28 Pi 原生界面打磨验证

- 在模拟器浅色与深色下重新核对聊天页右上角「…」菜单与状态胶囊、停止运行方形图标、待处理条/圆点、`outline` 卡片边框和输入栏标签。输入栏第二行改用 `Flex` 自适应换行，窄屏（360 vp）同时显示停止按钮时「交互：…」「权限：…」完整分行显示、不再截断，宽屏仍保持左右分列；模式文案提取到 [ComposerLabels.ets](entry/src/main/ets/ComposerLabels.ets)，末尾箭头改为更清晰的 `▾`。
- 收件箱和聊天页的「同步失败」错误改为带 `outline` 边框的提示条，并为同步错误提供带无障碍标签的「重试」按钮，其它操作错误不误用重试；只见于 `同步失败` 前缀，非同步错误仅展示文案。
- 长按选择正文或表格并复制时统一提示「已复制」，代码块保持提示「代码已复制」；聊天与收件箱原有无障碍标签、键盘提交、浅深色资源及 HTTPS/WSS 校验保持不变。未引入 ArkWeb 或第三方依赖，未读取或打印任何密钥、令牌或消息内容。
- Node.js 通过 184 项（新增 4 项：模式/强度文案映射、同步错误重试判定、同步失败重试清除、长按复制反馈），Python 通过 34 项。`hvigorw clean` 后 `assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告（仅保留未配置自动签名的 Hvigor 提示）。`scripts/build-install.ps1 -Sign` 独立签名并验签，生产源码包仅安装、启动并验证于模拟器 `127.0.0.1:5555`，未触碰实体 Mate 70 Pro。HiLog 记录 `LoadPage Success` 与首帧绘制，未发现 FATAL、崩溃、AppFreeze、JSERROR 或页面加载失败；模拟器已恢复浅色模式。

| 模拟器页面 | 浅色 | 深色 |
| --- | --- | --- |
| 收件箱（待处理条与状态点） | [浅色](docs/shots/pi-polish-inbox-light.jpeg) | [深色](docs/shots/pi-polish-inbox-dark.jpeg) |
| 聊天（顶部菜单、停止按钮、输入栏） | [浅色](docs/shots/pi-polish-chat-light.jpeg) | [深色](docs/shots/pi-polish-chat-dark.jpeg) |
| 审批与问答卡片（outline 边框） | [浅色](docs/shots/pi-polish-cards-light.jpeg) | [深色](docs/shots/pi-polish-cards-dark.jpeg) |
| 同步失败提示条与重试 | [浅色](docs/shots/pi-polish-sync-error-light.jpeg) | — |

截图来自隔离的临时原生示例构建（虚构数据），验证后已删除示例入口并重新安装基于正式源码的干净调试包。

### 2026-12-28 Pi QA Round 4 微调

浅色 / 深色下，待处理标记与警告背景的对比度为 3.83:1 / 8.35:1，卡片边框与表面的对比度为 3.14:1 / 3.34:1。输入栏分列标明交互模式与权限，聊天菜单和停止按钮使用原生图形。已更正 shell 请求路径。

Node 180/180、Python 31/31 通过。Hvigor 清理构建为 0 错误、0 ArkTS 警告，签名和验签通过。仅在 HarmonyOS 模拟器 `127.0.0.1:5555` 安装启动，进程 HiLog 未发现 FATAL、崩溃、AppFreeze、JSERROR 或页面加载失败。未在运行中的真实会话里目测按钮。

### 2026-12-28 Round 3 修复与原生界面更新

修复含 `%3A` 的子任务链接。先提取末段 ID，优先匹配原文，再尝试解码一次。发送中或消息未确认时禁止跳转。按设计稿更新原生 ArkUI 登录页、会话列表、聊天输入区、请求卡片和设置页。会话摘要未提供最近消息，因此列表只显示项目和状态。

Node 180 项、Python 31 项全部通过。Hvigor 清理构建成功，0 错误、0 ArkTS 警告，另行签名和验签通过。仅在 HarmonyOS 模拟器 `127.0.0.1:5555` 验证。截图使用隔离构建和虚构数据，随后已重装正式源码构建的调试签名包并确认浅色模式。启动 HiLog 记录页面加载成功和首帧，未见 FATAL、崩溃、AppFreeze、JSERROR 或页面加载失败。仍有资源查找和窗口权限相关日志。

| 页面 | 浅色 | 深色 |
| --- | --- | --- |
| 主机直连 | [浅色](docs/shots/redesign-login-light.jpeg) | [深色](docs/shots/redesign-login-dark.jpeg) |
| T3 Connect | [浅色](docs/shots/redesign-connect-light.jpeg) | [深色](docs/shots/redesign-connect-dark.jpeg) |
| 会话列表 | [浅色](docs/shots/redesign-inbox-light.jpeg) | [深色](docs/shots/redesign-inbox-dark.jpeg) |
| 聊天与子任务 | [浅色](docs/shots/redesign-chat-light.jpeg) | [深色](docs/shots/redesign-chat-dark.jpeg) |
| 审批与问题 | [浅色](docs/shots/redesign-requests-light.jpeg) | [深色](docs/shots/redesign-requests-dark.jpeg) |
| 设备设置 | [浅色](docs/shots/redesign-settings-light.jpeg) | [深色](docs/shots/redesign-settings-dark.jpeg) |

在 DevEco Studio 打开此目录，或配置好 HarmonyOS 命令行工具、SDK 和 JDK 21 后运行以下命令。

```powershell
node --test tests/*.test.mjs
python -m unittest discover -s tests
python relay.py --check
python relay.py --status
hvigorw clean --no-daemon
hvigorw assembleHap -p product=default -p buildMode=release --no-daemon
hvigorw clean --no-daemon
hvigorw assembleHap --no-daemon
```

本地测试使用 Node.js 26，直接加载 ArkTS 模块，以模拟网络、临时 P-256 密钥和模拟系统服务验证逻辑。默认输出为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。使用本地调试签名和 SDK 的 `hap-sign-tool.jar` 签名后，通过 HDC 安装到已授权设备。调试签名材料不随项目分发。

### 在外使用 AppTest 更新

适用于华为中国大陆分发范围内、已开通 [AppTest 邀请测试](https://developer.huawei.com/consumer/cn/doc/App/agc-help-apptest-invite-test-guide-0000002258174270/) 的应用。未开通时可先查看开发者中心是否提供 AppGallery 邀请测试。分发仅限本人，不需要公开上架或开放无线调试端口。

1. 电脑运行 `python scripts/build_apptest.py`。脚本校验输出目录 `build/outputs/default` 下的 Release APP 和内层 HAP 的包名、版本、手机支持及调试标志。产物供 IDE 上传时签名，不能在手机上直接打开安装。上传前不要执行 clean。
2. 在 DevEco Studio 26.0.0 或以上打开工程，使用 [Build → Upload Product](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-publish-app/)，登录拥有该应用权限的华为开发者账号。核对团队和包名，选本次构建、Distribute App、Testing Only 和云管理证书。脚本不会上传文件，也不读取调试私钥。
3. 在开发者中心进入「分发 → 应用测试 → 测试用户」，创建[内部测试用户群组](https://developer.huawei.com/consumer/cn/doc/App/agc-help-apptest-create-internalgroup-0000002486254204/)，只加自己有应用权限的华为账号。创建邀请测试，选择上传的软件包和这个组，发布测试版本。
4. 测试生效后在手机用对应账号按邀请加入 AppTest，之后可在 AppTest 更新或开启自动更新。首次从 HDC 调试版切换可能遇到签名不一致。先确认能重新登录并另存重要草稿，切勿直接卸载。卸载可能清除本机凭据和草稿。

上一个版本已上传后，下一次用 `python scripts/build_apptest.py --next` 同时递增补丁号和 versionCode，再重复上传及分发步骤。同版本重试时不加 `--next`。脚本只按本地版本递增，上传前和开发者中心核对。若构建失败会回滚本次版本变更。

### 一键构建、签名与安装

在 PowerShell 中配置 `DEVECO_SDK_HOME`，确保 PATH 可找到 `hvigorw`、完整 JDK 的 `java` 和 `hdc`。构建优先使用 SDK 配套的 Java 运行时。签名需要本地 `signing/` 下的 `t3debug.p12`（单个密钥）、`keystore.pwd`、`t3-debug.cer` 和 `t3-debug-profile.p7b`。Java 辅助程序只在进程内读取密码并调用 SDK 签名工具，密码不会出现在命令行或日志中。

```powershell
.\scripts\build-install.ps1 -Build -Sign -Install -Target 192.168.0.100:32811
.\scripts\build-install.ps1 -Install -Target 127.0.0.1:5555
```

`-Build` 先清理再构建，`-Sign` 对现有未签名包签名并验签，`-Install` 通过 `hdc install -r` 覆盖安装已签名包。三个步骤可单独运行。省略 `-Target` 时只会选取 HDC 已发现的 `192.168.0.100:32811`，找不到就停止。

### 2026-12-28 Pi QA Round 2

- 文件和图片链接直接显示标签，点按后仅预览截短的文件名。点「复制路径」可复制完整目标。当前环境收件箱中已有的会话可通过 `t3-thread://` 链接在应用内打开，找不到时提示在电脑端打开并提供「复制链接」。
- 会话设置识别 Codex 的 `reasoningEffort`、Antigravity 的 `thought_level` 和 Pi 的 `thinking`。修改强度时沿用原字段，按完整选项集去重，保留其他配置。
- 「执行活动」标题的触控高度至少为 44 vp，读屏会播报展开或收起状态。切换环境时明确提示当前草稿仅保存在原环境。邮箱和两步验证码输入框最多允许 10 位，身份验证器仍要求 6 位。
- 修改设置、审批、回答或归档期间可以返回收件箱，操作结束后刷新列表。消息正在发送或尚未确认时保留返回保护。
- 表格末行与横向滚动条之间留出 8 vp。每个消息视图缓存子任务摘要、Markdown 块、正文及表格单元格的行内样式，轮询内容不变时复用解析结果。

`node --test tests/*.test.mjs` 通过 179/179，`python -m unittest discover -s tests` 通过 31/31，共 210/210。新增 8 项测试覆盖链接脱敏、会话跳转、模型选项、验证码边界、返回时的命令状态和解析缓存。

`hvigorw clean --no-daemon` 和 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告。Hvigor 提示未配置自动签名，随后用 `scripts/build-install.ps1 -Sign` 完成签名和验签。仅在 HarmonyOS 模拟器 `127.0.0.1:5555` 覆盖安装并启动。进程 HiLog 有页面加载成功和首帧记录，未发现 FATAL、AppFreeze、JSERROR、崩溃或页面加载失败。启动采样仍有窗口权限提示和资源未找到记录。未登录真实账号，已连接状态下的交互由本地测试覆盖。

### 2026-12-28 Batch C 原生界面与验证

登录页切换模式时保持标题和按钮位置不变，输入框上方保留字段名。密码和会话令牌可通过系统控件显示或隐藏。主操作禁用时使用灰色背景和清晰的文字。收件箱显示相对时间，用琥珀色圆点和左侧标记突出待处理会话。聊天标题下方显示状态、子任务与模型。表格和代码支持横向滚动，超过 10 行数据的表格可展开。加载状态、空列表和空会话各自有对应提示。

- `node --test tests/*.test.mjs` 通过 171/171，`python -m unittest discover -s tests` 通过 31/31，共 202/202。新增的 [6 项测试](tests/polish.test.mjs) 覆盖本地时间与跨年、表格解析与预览边界、空会话加载状态。同步更新了[客户端测试](tests/client.test.mjs)和[页面测试](tests/page.test.mjs)。
- `hvigorw clean --no-daemon` 和 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告。Hvigor 提示未配置自动签名。`scripts/build-install.ps1 -Sign` 完成调试签名和验签。
- 本次只在 HarmonyOS 模拟器 `127.0.0.1:5555` 安装和启动。最终包的 HiLog 记录了 `LoadPage Success` 和首帧，未见 FATAL、AppFreeze、JSERROR 或页面加载失败。启动采样仍有 1 条窗口类型权限提示和 4 条 ResourceManager 资源未找到记录，未定位具体资源。
- 浅色与深色下，直连与 Connect 切换前后的标题和模式按钮边界一致。竖屏 1316 × 2832，左右各留 48 像素（16 vp），聊天输入区和底部手势条之间留有空隙。搜索、复制、审批及问答操作的触控高度至少 44 vp。
- 登录与设备设置截图来自最终签名包。收件箱、聊天和请求卡片来自单独的临时原生构建，使用内存示例点验了长表格展开、空会话提示和审批确认弹窗。本次未登录真实账号。已恢复最终包与浅色模式，最终包不含示例入口。

| 页面 | 浅色 | 深色 |
| --- | --- | --- |
| 主机直连 | [浅色](docs/shots/batch-c-login-light.jpeg) | [深色](docs/shots/batch-c-login-dark.jpeg) |
| Connect 验证码登录 | [浅色](docs/shots/batch-c-connect-light.jpeg) | [深色](docs/shots/batch-c-connect-dark.jpeg) |
| Connect 密码登录 | [浅色](docs/shots/batch-c-password-light.jpeg) | [深色](docs/shots/batch-c-password-dark.jpeg) |
| 设备设置 | [浅色](docs/shots/batch-c-settings-light.jpeg) | [深色](docs/shots/batch-c-settings-dark.jpeg) |
| 收件箱（示例） | [浅色](docs/shots/batch-c-inbox-light.jpeg) | [深色](docs/shots/batch-c-inbox-dark.jpeg) |
| 聊天、表格和代码（示例） | [浅色](docs/shots/batch-c-chat-light.jpeg) | [深色](docs/shots/batch-c-chat-dark.jpeg) |
| 审批与问题（示例） | [浅色](docs/shots/batch-c-requests-light.jpeg) | [深色](docs/shots/batch-c-requests-dark.jpeg) |

<details>
<summary>Batch C 实现文件</summary>

- 登录与设置见[LoginView.ets](entry/src/main/ets/components/LoginView.ets)、[SettingsView.ets](entry/src/main/ets/components/SettingsView.ets)、[DiagnosticsCard.ets](entry/src/main/ets/components/DiagnosticsCard.ets)。
- 收件箱与聊天见[InboxView.ets](entry/src/main/ets/components/InboxView.ets)、[ChatView.ets](entry/src/main/ets/components/ChatView.ets)、[ComposerSettings.ets](entry/src/main/ets/components/ComposerSettings.ets)、[OfflinePill.ets](entry/src/main/ets/components/OfflinePill.ets)。
- 消息与请求卡片见[MarkdownView.ets](entry/src/main/ets/components/MarkdownView.ets)、[QuestionCard.ets](entry/src/main/ets/components/QuestionCard.ets)、[ApprovalCard.ets](entry/src/main/ets/components/ApprovalCard.ets)。
- 通用控件与配色见[PrimaryButton.ets](entry/src/main/ets/components/PrimaryButton.ets)、[LoadingRows.ets](entry/src/main/ets/components/LoadingRows.ets)、[Theme.ets](entry/src/main/ets/components/Theme.ets)。
- 页面状态与文本处理见[Index.ets](entry/src/main/ets/pages/Index.ets)、[ChatTimeline.ets](entry/src/main/ets/ChatTimeline.ets)、[ChatLabels.ets](entry/src/main/ets/ChatLabels.ets)、[MessageText.ets](entry/src/main/ets/MessageText.ets)。
- 颜色资源见[浅色](entry/src/main/resources/base/element/color.json)和[深色](entry/src/main/resources/dark/element/color.json)。

</details>

### 2026-12-28 Sprint 3 验证

- Node.js 26.15.1 通过 129 项（客户端 62、页面 51、压力 15、集成 1），Python 3.13.17 通过 28 项，共 157/157。新增覆盖：Clerk `supported_second_factors` 解析与去重、TOTP 两步验证、邮箱两步验证的 `prepare_second_factor` / `attempt_second_factor`、错误验证码中文提示、不支持因子的浏览器登录回退、第二步验证前的输入校验与状态清理；`relay.py` 的 `exp` 本地解码状态（`valid` / `expiring_soon` / `expired` / `unknown`）、令牌脱敏、401/403 不重试的独立认证错误、监控循环的认证提示，以及缺少 `id` 时的序号去重回退。未读取、打印或记录任何密钥、令牌、验证码或签名材料，未使用真实账号登录。`python relay.py --check` 与 `python relay.py --status` 均以 0 退出，未发送推送。
- 原生 ArkUI 干净构建 `hvigorw clean --no-daemon` 后执行 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告，仅保留未配置自动签名的 Hvigor 提示。`scripts/build-install.ps1 -Sign` 独立签名并验签成功；随后仅安装、启动并验证于本机模拟器 `127.0.0.1:5555`，按约束未触碰、安装、启动或截图实体 Mate 70 Pro。启动后进程保持前台，`LoadPage Success` 并完成首帧绘制，采样 HiLog 未发现 FATAL、AppFreeze、JSERROR 或页面加载失败。

### 2026-12-28 Sprint 2 验证

- Node.js 26.15.1 通过 124 项（客户端 60、页面 48、压力 15、集成 1），Python 3.13.17 通过 24 项，共 148/148。新增覆盖 `delegatedSummary` 的整行委托元数据解析、`t3-thread://` 与 URL 编码引用清除、转义引号与嵌套括号、`delegatedCompletion.status` 优先与失败/取消/超时状态映射；`<t3_code_instructions>` 块和带上下文的 `<user_request>` 解包；水平分隔线、有序列表、嵌套列表缩进、斜体、删除线、多行粗体、平衡括号链接、图片替代文字；以及稳定行键和就地流式更新保留委托卡片展开状态、`ChatTimeline` 检测就地文本变化以继续跟随。未读取、打印或记录任何密钥、令牌或签名材料。
- 清理后执行 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告，仅保留未配置自动签名的 Hvigor 提示。使用 PowerShell 7 运行 `scripts/build-install.ps1 -Sign` 独立签名并验签，随后只安装、启动并验证于本机模拟器 `127.0.0.1:5555`；按约束未触碰、安装、启动或截图实体 Mate 70 Pro。模拟器进程保持前台运行，`LoadPage Success` 后完成首帧绘制，HiLog 未发现 FATAL、AppFreeze、JSERROR 或页面加载失败。

### 2026-12-28 Sprint 1 验证

- Node.js 26.15.1 通过 119 项（客户端 56、页面 46、压力 16、集成 1），Python 3.13.17 通过 24 项，共 143/143。新增覆盖 `ConnectHttp` 在 NetworkKit 与旧版 RCP 路径的响应头规范化、来源隔离 Cookie 容器与真实 `Set-Cookie` / 轮换 `Authorization` 回传、密码模式不发送验证码、登录方式支持校验、60 秒重发倒计时与计时器清理、Clerk 频率限制等中文错误、Relay 401 按需刷新 JWT 或提示登录过期、模式切换清理会话、Relay 地址持久化。未执行真实账号登录，未读取、打印或记录任何密钥、令牌、Cookie、邮箱、验证码或密码。
- 清理后执行 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告，仅保留未配置自动签名的 Hvigor 提示。使用 PowerShell 7 运行 `scripts/build-install.ps1 -Sign` 独立签名并验签，随后只安装、启动并验证于本机模拟器 `127.0.0.1:5555`；按约束未触碰、安装、启动或截图实体 Mate 70 Pro。
- 模拟器上验证 [T3 Connect 验证码模式与 Relay 地址提示](docs/shots/sprint1-connect.jpeg) 和 [密码模式](docs/shots/sprint1-password.jpeg)。切换登录方式后进程保持前台运行，HiLog 未发现 FATAL、AppFreeze、JSERROR 或页面加载失败。

### 2026-12-28 第十三阶段验证

- Node.js 26.15.1 通过 108 项，Python 3.13.17 通过 24 项，共 132/132。新增 9 项测试覆盖 `delegatedSummary`（有无 `delegatedCompletion`、失败与完成、隐藏 URL 编码子会话 ID）、`stripMarkdownLinks`、`stripMessageWrappers`、Markdown 表格清理，以及 `ClerkFrontendAuth` 的邮箱验证码流程、密码流程、错误中文提示、两步验证状态与自定义 JWT 模板换取；页面控制器测试覆盖验证码登录状态清理和 JWT 换取后同步环境。未变更或执行真实账号登录，未读取、打印或记录任何密钥、令牌、邮箱、验证码或密码。
- 清理后执行 `hvigorw assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告，仅保留未配置自动签名的 Hvigor 提示。使用 PowerShell 7 运行 `scripts/build-install.ps1 -Sign` 独立签名并验签，随后只安装、启动并验证于本机模拟器 `127.0.0.1:5555`；按约束未触碰、安装、启动或截图实体 Mate 70 Pro。
- 模拟器上验证[主机直连登录页](docs/shots/phase13-login.jpeg)、[T3 Connect 邮箱验证码登录](docs/shots/phase13-connect.jpeg) 和[高级选项中的 OAuth / 手动令牌](docs/shots/phase13-advanced.jpeg)。切换连接模式、展开高级选项后进程保持前台运行，HiLog 未发现 FATAL、崩溃、AppFreeze、JSERROR 或页面加载失败。真实 Clerk、Relay 和生产环境联调仍需在授权测试部署上进行。

### 2026-12-28 第十二阶段验证

- Node.js 26.15.1 通过 99 项，Python 3.13.17 通过 24 项，共 123/123。[压力与故障注入测试](tests/stress.test.mjs) 新增 15 项，[页面测试](tests/page.test.mjs) 新增 1 项分栏返回回归测试。`python relay.py --check` 和 `python relay.py --status` 均以 0 退出，未发送推送。
- Markdown 覆盖未闭合围栏、100 KiB 单行代码、中日韩文字、表情与空白输入。修复多重反引号被拆分的问题，行内代码只匹配等长的反引号，保留未闭合的标记。使用 10,000 条消息验证搜索、追加、删除匹配项和连续展开 125 页。历史缩短后尽量补满一页，到达开头后重复展开不再重建全部行。
- 模拟 Relay 连续两次返回 `401 invalid_bearer`，确认只刷新重试一次，失败后清除被拒的缓存。覆盖并发交换遇到损坏的 JSON、空环境列表和非 TLS 地址。修复空记录、字段类型异常触发运行时错误的问题，连接响应中的明文 HTTP 或 WS 地址在 Relay 层即被拒绝。
- 清理后执行 `hvigorw assembleHap -p product=default -p buildMode=release --no-daemon`，生成的 BuildProfile 确认为 `release`、`DEBUG=false`。再次清理后恢复默认 `debug`、`DEBUG=true`。两次构建均为 0 错误、0 ArkTS 警告，Hvigor 仅提示未配置自动签名。未签发发布包。脚本独立签名、验签后，将同一调试包覆盖安装到 Mate 70 Pro 和模拟器，真机仅验证安装。
- 在 API 26 模拟器上用独立临时原生包和内存示例验证 944 vp 宽的横屏布局。登录和设置内容居中，宽度上限分别为 540 vp 和 640 vp。分栏列表宽度范围为 320–432 vp，详情至少 360 vp。切换会话时高亮随选择更新。修复首个详情返回后留下空白输入框的问题，从会话或设置返回均可恢复空详情。API 20 起使用原生 `splitPlaceholder` 显示「选择会话」，API 15–19 保留系统默认空栏。未使用真实账号或实体平板联调。
- 模拟器恢复正式源码构建的调试包后，4/4 次冷启动均确认新进程、首帧和 6 秒后的登录页。进程 HiLog 未发现 FATAL、崩溃、AppFreeze 或页面加载失败。每次仍有 1 条 `WMS: SetWindowType: permission denied`。最后一次还观察到 4 条 ResourceManager 资源引用未找到的记录，系统隐藏了资源 ID，尚未定位来源。

### 2026-12-28 第十一阶段验证

- [Index.ets](entry/src/main/ets/pages/Index.ets) 从 2,156 行缩至 1,000 行。拆出 [9 个 ArkUI 组件和共享主题](entry/src/main/ets/components/) 与 [ChatTimeline](entry/src/main/ets/ChatTimeline.ets)。对照拆分前源码，52 处无障碍属性和 16 个颜色资源引用均保留，浅色与深色资源名称均可解析。
- Node.js 26.15.1 通过 83 项，Python 3.13.17 通过 24 项，共 107/107。新增测试覆盖加载历史、窗口尺寸变化、待处理卡片和延迟搜索定位。`python relay.py --check` 与 `--status` 均以 0 退出，未发送推送。
- Hvigor 清理后执行 `assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告。仅提示未配置自动签名。脚本独立签名和验签后，同一份调试包已覆盖安装到 Mate 70 Pro 和模拟器。真机只验证安装。
- 模拟器 4/4 次冷启动均确认旧进程退出、新进程完成首帧并在 6 秒后仍显示登录页。暖启动复用原进程。进程 HiLog 未发现 FATAL、崩溃、AppFreeze 或页面加载失败。每次冷启动仍有 1 条 `WMS: SetWindowType: permission denied`。
- [主机直连](docs/shots/phase11-login.jpeg) 和 [T3 Connect](docs/shots/phase11-connect.jpeg) 的浅色冷启动截图与拆分前逐像素一致，比较时排除顶部 160 像素的系统状态栏。模拟器暖启动后首次切至 Connect 偶见两个禁用按钮未绘制，切回直连再切换即可恢复。拆分前版本也能复现。
- 独立临时原生包使用内存示例验证收件箱筛选、Markdown、问答和审批确认。修复搜索箭头未随匹配数启用的问题，已点验 `1 / 2 → 2 / 2 → 1 / 2`。模拟器已恢复最终签名包，未使用真实账户联调。

### 2026-12-28 第十阶段验证

- Node.js 26.15.1 通过 81 项，Python 3.13.17 通过 24 项，共 105/105。`python relay.py --check` 和 `python relay.py --status` 均以 0 退出。未发送真实推送。
- [Index.ets](entry/src/main/ets/pages/Index.ets) 从 2,059 行增至 2,156 行。搜索匹配、分页定位和[聊天操作文案](entry/src/main/ets/ChatLabels.ets) 分别在独立模块中处理，页面保留 ArkUI 状态绑定与滚动控制。Node 测试覆盖 321 条消息的跨页定位、首尾循环、实时刷新和切换会话时取消跳转。
- Hvigor 清理后执行 `assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告。Hvigor 提示未配置自动签名。脚本使用 SDK 完成独立签名和验签，同一份调试包已覆盖安装到 Mate 70 Pro 和 HarmonyOS 模拟器。
- 模拟器 4/4 次冷启动均确认旧进程已退出、新进程完成首帧并在 6 秒后保持前台焦点，暖启动复用原进程。按进程采样的 HiLog 未发现 FATAL、崩溃、AppFreeze 或页面加载失败。每次冷启动仍出现 1 条 `WMS: SetWindowType: permission denied`，与第九阶段一致。
- 真机仅验证安装。聊天搜索已通过逻辑和页面控制器测试，未使用真实账户在设备上联调。

### 2026-12-28 第九阶段验证

- Node.js 26.15.1 通过 74 项，Python 3.13.17 通过 18 项，共 92/92。`python relay.py --check` 只读检查退出码为 0。新增 6 项测试覆盖相同时间戳下的稳定排序、待处理分组、搜索和快照联动、偏好校验与连续写入、重连计数。
- Hvigor 清理后执行 `assembleHap --no-daemon` 成功，0 错误、0 ArkTS 警告。Hvigor 仍提示未配置自动签名。构建脚本使用 SDK 单独签名及验签，同一份调试包已覆盖安装到 Mate 70 Pro 和 HarmonyOS 模拟器。
- 模拟器 4/4 次冷启动均进入前台并完成首帧，其中连续 3 次各观察 6 秒并核对登录页。暖启动复用原进程。从登录页进入[设备设置](docs/shots/phase9-settings.jpeg)，核对包名、版本、四项能力、网络和未连接状态，返回登录页成功。进程 HiLog 采样未发现 FATAL、崩溃、AppFreeze 或页面加载失败。
- 4 次冷启动各出现 1 条 `WMS: SetWindowType: permission denied`，均早于 `onWindowStageCreate` 69 至 109 毫秒。[EntryAbility](entry/src/main/ets/EntryAbility.ets) 只调用 `stage.loadContent`，项目未设置窗口类型。时序和首帧结果表明这是模拟器系统窗口初始化日志，无需修改应用窗口权限。
- 真机仅验证安装。排序、间距恢复和已连接状态下的重连计数通过 Node 测试验证，未使用真实账户在设备上联调。

### 2026-12-28 第八阶段验证

- Node.js 26.15.1 通过 68 项，Python 3.13.17 通过 18 项，共 86/86。`python relay.py --check` 只读检查通过。新增测试覆盖主机地址规范化、去重与 8 条上限、旧地址迁移、快速删除、网络初始状态和抖动、迟到的注册回调、过期刷新、订阅游标恢复与本机复制反馈。
- 原生 ArkUI 干净构建通过，0 错误、0 ArkTS 警告。Hvigor 提示未配置自动签名。SDK 单独签名及验签成功，同一份调试包已覆盖安装到 Mate 70 Pro 和 HarmonyOS 模拟器。真机仅验证安装。
- 模拟器 5 次冷启动均进入前台、完成首帧并显示[直连登录页](docs/shots/phase8-login.jpeg)，每次观察至少 6 秒。暖启动复用原进程。进程 HiLog 采样未发现 FATAL、崩溃、AppFreeze 或页面加载失败。最后 3 次冷启动各有 1 条 `WMS: SetWindowType: permission denied`，未影响登录页显示，未发现网络监听注册失败。已核对模拟器安装包声明了网络信息权限。
- 最近主机、复制会话 ID 与网络恢复逻辑使用 Node 测试验证。模拟器使用空白登录页，尚未在已登录设备上点验主机切换、聊天菜单、间距或真实网络切换后的远程 WSS 恢复。

### 2026-12-28 第七阶段验证

- 对照 T3 Code 主分支快照 `0a80af2b16242e776d7be9e2def17f7eb995e632` 的 [v2 命令](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/contracts/src/orchestrationV2.ts)、[WebSocket 鉴权](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/client-runtime/src/authorization/remote.ts)、[DPoP](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/client-runtime/src/relay/dpopProof.ts) 和 [OAuth scope](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/shared/src/oauthScope.ts)。消息、审批和问答的命令结构符合上游。修正自定义 WSS 路径末尾斜杠被移除的问题。交换表单保留请求范围顺序并拒绝重复值，缓存仍按集合匹配。
- [Relay 客户端](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/client-runtime/src/relay/managedRelay.ts) 仍发送 `clientKeyThumbprint`。本应用沿用此兼容字段，[契约](https://github.com/pingdotgg/t3code/blob/0a80af2b16242e776d7be9e2def17f7eb995e632/packages/contracts/src/relay.ts) 已将其标记为弃用，正式字段为 `clientProofKeyThumbprint`。上游移动端使用 Clerk SDK 的 JWT 模板，本应用使用系统浏览器 PKCE 或已有的 Relay 专用 JWT。真实部署的凭据兼容性仍需联调。
- Node.js 26.15.1 通过 56 项，Python 3.13.17 通过 18 项，共 74/74。`python relay.py --check` 只读检查通过。三个 PowerShell 脚本解析通过，在 Windows PowerShell 5.1 和 PowerShell 7 中均通过注册和注销预演，未实际注册任务或发送推送。
- 原生 ArkUI 干净构建通过，0 错误、0 ArkTS 警告。Hvigor 仍有未配置自动签名的提示。SDK 独立签名、验签后，Mate 70 Pro 和 HarmonyOS 模拟器均成功覆盖安装同一份调试包。真机仅验证安装。
- 最终包在模拟器上连续 5 次冷启动均进入前台并完成首帧，每次观察 6 秒，暖启动复用原进程。进程 HiLog 采样未发现 FATAL、崩溃、AppFreeze 或页面加载失败。日期分组、滚动跟随及筛选恢复通过 Node 测试，尚未在已登录的真机上点验。下一阶段建议优先验证真实 Clerk、Relay、断线重连和推送送达，并测量长会话滚动体验。

### 2026-12-28 第六阶段验证

- Node.js 通过 43 项测试，Python 通过 18 项测试，转发服务只读检查通过。原生 ArkUI 干净构建为 0 错误、0 ArkTS 警告，Hvigor 仍提示未配置自动签名。SDK 独立签名、验签后，同一调试包在 Mate 70 Pro 和模拟器覆盖安装成功。
- 模拟器曾在覆盖安装后立即启动时记录系统 `PROCESS_KILL`，进程退出码为 0。脚本在 HDC 报告安装成功后等 3 秒再返回，给系统留出清理时间。这是实测规避措施，其他设备的清理时间可能不同。
- 调整后模拟器连续 3 次冷启动及另外 2 次覆盖安装后的启动均进入前台并完成首帧。每次观察约 5.8 秒，进程 HiLog 未发现 FATAL、崩溃、AppFreeze 或页面加载失败。暖启动复用了原进程。真机仅验证安装，长会话窗口逻辑以最多 10,000 条测试消息验证，尚未测量真机帧率。

### 2026-12-28 第五阶段验证

- Node.js 26.15.1 通过 32 项测试，含 [模拟主机](tests/mock_t3_host.mjs) 的完整联调及重连状态检查。Python 3.13.17 通过 18 项测试。数据库只读检查、PowerShell 检查与脱敏预演通过。未向华为发送真实推送。
- JDK 21 干净构建通过，0 错误、0 ArkTS 警告。Hvigor 另提示未配置自动签名。SDK 工具独立签名并验签后，Mate 70 Pro 和 HarmonyOS 模拟器均成功覆盖安装同一份调试包。真机仅验证安装。
- 最终包在模拟器上验证了主机直连和 T3 Connect 的两种外观，冷启动和运行中都能[拒绝无待处理登录的回调](docs/shots/phase5-callback.jpeg)。进程 HiLog 采样未发现应用加载失败、FATAL、崩溃或 AppFreeze。模拟器已恢复浅色模式。
- 收件箱和聊天截图来自独立的临时原生构建，使用内存示例，最终包不含示例入口。已点验筛选、搜索计数、三种连接标签、正文排版和[代码复制提示](docs/shots/phase5-copy.jpeg)。临时包一次覆盖安装后立即启动时进程退出，重新启动后复测通过。真实主机、Clerk、远程 WSS、推送送达和真机读屏仍需联调。

| 模拟器页面 | 浅色 | 深色 |
| --- | --- | --- |
| 主机直连 | [登录](docs/shots/phase5-login-light.jpeg) | [登录](docs/shots/phase5-login-dark.jpeg) |
| T3 Connect | [环境登录](docs/shots/phase5-connect-light.jpeg) | [环境登录](docs/shots/phase5-connect-dark.jpeg) |
| 示例收件箱 | [全部](docs/shots/phase5-inbox-light.jpeg) · [待处理](docs/shots/phase5-pending.jpeg) | [全部](docs/shots/phase5-inbox-dark.jpeg) |
| 示例聊天 | [消息与代码](docs/shots/phase5-chat-light.jpeg) | [消息与代码](docs/shots/phase5-chat-dark.jpeg) |

### 2026-12-28 第四阶段验证

- Node.js 26.15.1 通过 28 项测试，Python 3.13.17 通过 13 项测试。数据库只读检查通过。Node 的类型擦除 API 会显示实验性提示。
- 单独运行本地联调可执行 `node --test tests/integration.test.mjs`。[模拟主机](tests/mock_t3_host.mjs) 仅监听 `127.0.0.1:0`，由系统分配临时端口，测试结束后关闭。[联调测试](tests/integration.test.mjs) 通过 [ArkTS 加载器](tests/arkts.mjs) 运行实际 Client 和 LiveUpdates。只有测试适配器将保留域名映射到回环 HTTP 和 WebSocket。应用仍要求 HTTPS 和 WSS。无需外部依赖或真实凭据。
- 联调覆盖列表、详情、消息确认丢失、同一 commandId 重试去重、审批、用户问答、实时通知和断线恢复。恢复订阅从最后应用的快照序号补收离线更新。测试使用真实本机套接字，未覆盖设备上的 TLS 握手和远程认证。
- 审计了 13 个 ArkTS 文件和转发器。移除了 HiLog 中的异常原文，转发器拒绝异常序号并避免回显命令行参数。页面隐藏、销毁及断开时取消未完成的网络请求、票据申请和发送，移除 WebSocket 监听，清理轮询、心跳、重连、刷新及滚动定时器。浏览器登录期间保留单次 PKCE 尝试。已为主要按钮、输入框、选项及会话行补充读屏标签。
- JDK 21 干净构建成功，0 错误、0 ArkTS 警告。另有 1 条未配置自动签名的 Hvigor 提示。SDK 单独签名和验签通过。Mate 70 Pro 与 HarmonyOS 模拟器均成功覆盖安装同一调试包。真机仅验证安装。
- 模拟器最终安装包已检查主机直连的浅色和深色、T3 Connect 的浅色和深色。冷启动和运行中均拒绝无待处理登录的回调。采样的进程 HiLog 未发现 FATAL、应用加载错误、崩溃或 AppFreeze。模拟器已恢复浅色模式。
- 浅色聊天、深色聊天、点击代码正文后的提示和空收件箱来自单独的临时原生构建，使用内存示例数据。最终安装包不含示例入口。还需在授权测试部署上验证真实 Clerk、Relay、设备批准、远程 WSS 和通知送达，并在真机检查读屏及宽屏分栏。

### 2026-12-28 第三阶段验证

- Node 26 通过 23 项测试，Python 3.13 通过 12 项测试。新增 RFC 7636 向量、回调状态/过期/重放、公开配置白名单、环境身份与授权、票据及退避测试。网络和系统服务使用测试替身。
- 数据库只读检查及启动脚本 `-Check` 通过。离线验证了 JWT 文件、环境变量和未配置时的行为。未发送真实推送。
- JDK 21 干净构建成功，0 错误、0 ArkTS 警告，另有 1 条未配置自动签名的 Hvigor 提示。SDK 单独签名、验签和两台设备的覆盖安装均成功。
- 模拟器覆盖安装后立即启动时出现一次进程退出，重新启动后保持运行。检查了主机直连、T3 Connect、无待处理登录时拒绝回调，冷启动和运行中均能处理回调。检查期间未发现应用 FATAL、崩溃或 AppFreeze 记录。
- 真机仅验证安装。真实 Clerk 应用、Relay 受众、设备审批、环境收件箱和 WebSocket 仍需在授权的测试部署上联合验证。

### 2026-12-28 第二阶段验证

- Node.js 26 通过 13 项测试，包括 ES256 验签、SHA-256、设备能力缺失、Relay 会话重置、环境数据白名单和两套配色的关键文字对比度。测试使用的 Node 类型擦除 API 会给出实验性提示。
- Python 3.13 标准库通过 12 项测试，覆盖四类通知、隐私、退避重试、JWT 文件轮换、游标恢复和原子写入。只读数据库检查通过，测试未发送真实通知。
- JDK 21 干净构建成功，0 个错误，0 条 ArkTS 警告。Hvigor 另有 1 条未配置自动签名的提示。已使用 SDK 工具单独签名并验签。
- `hdc install -r` 已在 Mate 70 Pro 和本地 HarmonyOS 模拟器成功。手机仍处于锁屏状态。模拟器启动成功，已切换并检查主机直连和 T3 Connect 两个界面，启动及切换期间未发现该应用的 FATAL、崩溃或 AppFreeze 日志。
- 尚未在真机检查深色外观、宽屏分栏或真实登录、订阅、发送、审批、Clerk、Relay 与 Push Kit 端到端流程。
