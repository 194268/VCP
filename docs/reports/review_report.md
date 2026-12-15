# VCP/DSH 生态旁观者审视报告（2026-12-08）

- 审计员：DSH 会话 `session-941c0e76`（独立旁观者，与被审系统无利害关系），模型 glm-5.4
- 审计窗口：19:33–19:50（本机时间）；任务书 `D:\VCP\DSH\review_task_v1.txt`（19:32:55）
- 执行纪律：**全程只读**。未改任何配置/服务/文件（唯一写入 = 本报告），未碰 pm2、未杀进程、未答审批门、未改账本。
- 诚实声明：本会话权限为 `danger-full-access + approval:never`（projcache 可见），"只读"靠纪律而非沙箱保证——这本身是 A9 的一条问题。
- 结论分层标记：**[已证]** 有文件/日志行号直接证据；**[高置信]** 机理成立且与现象吻合但未做破坏性验证；**[未验证]/[未解]** 证据不足。

---

## 0. 一页摘要

| # | 问题 | 严重度 | 一句话 |
|---|---|---|---|
| 1 | 灯塔在危机中失声 | **P0** | 桥 502×570 / 断连×93 持续 04:05→13:29，今日 **POSTED=0**，每声钟都 QUEUED_FAIL→过期或丢失；漂泊者 11:39 自己发现 DSH 已死 3.5 h |
| 2 | DSH 宿主无监护，今日三死 | **P0** | web23 08:04:32 死（运行 37 h）、web25 ~11:49 监听死、12:17:50 不明短命监听；err 零字节，死因未明；唯一"监护脚本"是 11-23 的陈旧一次性脚本（内含硬编码改账本/注 prompt，重跑即事故） |
| 3 | PowerShellExecutor（VCPDistributedServer 版）结构性缺陷 | **P0** | 持久 PTY + 边界标记切片：边界跨块断裂、回声竞态、超时不杀命令、反引号双写——回执蒸发/吞没态的直接机理（详见第 D 节）；今天让漂泊者手按 4 次"继续" |
| 4 | 孤儿进程 + CDP 端口裸奔 | **P0** | runner pid 29296 自 12:43:46 挂起至今、Chrome pid 21892 持有 `127.0.0.1:9222` 约 7 h（Boss直聘登录态可被本机任意进程驱动） |
| 5 | 队列 TTL 静默丢钟 + 内存队列随退役丢失 | P1 | 今日 10 条 PENDING_EXPIRED，#116/#118 在 13:30:34 退役时无日志消失 |
| 6 | 监控与健康通知耦合 | P1 | 每循环每条待发 3×10 s 重试；日志时间戳是 Post 完成后时间，取证时间线失真 20–30 s+ |
| 7 | 账本可信度：有编造前科 + 今日多处未留痕 | P1 | 12-06/12-07 编造条目已自纠；今日 11:42 启动失败、pm2 守护进程两次重建、13:38 四应用重启、Chrome/runner 孤儿均未入册 |
| 8 | 会话治理：审计/派单会话皆全权，API 探针会真铸会话 | P1 | 28 个 projcache 会话中 17 个 ≤1 turn（10-27 一次 6 个、12-06 一次 5 个、今日 2 个）；今晚派单重复且用户在 GUI 只看到 1 个 |
| 9 | 日记时间戳幻觉与知识流失 | P1 | 12:37/12:39 日记标 `[17:0x]`、19:27 标 `[19:5x]`（违反她 13:36 自定的"预写时间戳禁律"）；《双插件解剖》只在聊天里、日记库无此篇 |
| 10 | 安全卫生 | P2 | root 密码明文进 history.json；token 落盘 `web*_out.txt`；`DECRYPTED_AUTH_CODE` 在插件 env 中可被任意命令读出 |

守岸人今日总评：**技术判断力强、纠错诚实（承认编造并自纠、Kali 根治到位、web26 配方完整），但纪律执行不稳（时间戳幻觉复发、root 密码进聊天、pm2 restart all 时用户正在对话）、派单链有事故（探针铸会话 → 重复审计）**。

---

## A. 问题清单（按严重度）

### A1 [P0] 灯塔在危机中失声——单通知通道、无本地兜底 **[已证]**

**现象**：今日灯塔日志 `D:\VCP\dsh_watchdog.log` 统计：`POST_RETRY_1=221`，重试原因 663 行中 **570 × "(502) 错误的网关"、93 × "无法连接到远程服务器"**；`QUEUED_FAIL=12`、`PENDING_EXPIRED=10`、`APPROVAL_STUCK_BELL=2`、**`POSTED=0`**（全天没有一声钟即时送达）。最关键一声：

- L4657 `08:05:08 QUEUED_FAIL: port 3080 GONE (pid 23372 gone, 37h13m)` —— 08:04:32 宿主死亡，**这声钟从未到达守岸人**，直到 L4756 `08:35:16 PENDING_EXPIRED` 静默丢弃。
- 漂泊者 11:39:35 在 VCPChat 主动说"dsh"才发现（history.json），**距死亡 3 h 35 min**。
- 失败窗口：04:05:17–04:35:50 (502)、08:04:30–09:01:10 (502)、11:46:30–11:54:50 (502)、11:55:40–12:19:10 (无法连接，桥主机不在线)、12:28:00–13:29:50 (502)。09:01→11:46 的"安静"只是队列空，不是桥恢复。

**根因**：`dsh_watchdog.ps1` 的唯一出口是 `http://100.102.28.66:7777/api/send`（VCP 服务器，Tailscale IP）。失败后进 `$pending` 内存队列，30 min 过期即丢（L108–135：`if ($age -gt 30) { Log ("PENDING_EXPIRED: " + $k); $pending.Remove($k); continue }`）。没有第二通道（本地信标文件 / 桌面通知 / 另一台桥 / 邮件），而 **DSH 宿主之死恰恰与 VCP 服务器故障高度相关**（08:04:32 adminserver 同时 SIGINT 退出，pm2.log）——即"看守失联"与"被看守死亡"是同一事件的两面，单通道在此时必然失声。

**处理建议**：
1. 立即（零风险）：Post 失败时**同步写本地信标** `D:\VCP\dsh_watchdog.beacon`（JSON：时间/事件/级别），VCPChat 启动与每次用户发消息前由守岸人先读信标（一行 FileOperator 调用）。
2. 短期：增加第二出口——`msg.exe`/Toast 本机桌面通知 + 直接写 `ShorekeeperWeb\skweb.state.json` 的 `pendingNotices` 数组（守岸人已读该文件做 ConfirmInHistory）。
3. 把 `PENDING_EXPIRED` 升级为持久记录（追加到 `watchdog_lost.log`），不要让丢钟本身无痕。

### A2 [P0] DSH 宿主无监护，今日三死，死因未明 **[已证现象 / 未解根因]**

**时间线**（综合 web*_out/err、pm2.log、watchdog、history.json）：
- web23 pid 23372 运行 37 h 13 min → **08:04:32 死**（同秒 pm2 `adminserver[0] exited code [4294967295] via SIGINT`）。
- web24 11:46:25 启动、web25 11:48:49 启动（守岸人手铸，缺 `DSH_PERMISSION_MODE`）→ 11:48:54 监听 → ~11:49:38 监听消失；但 **projcache 审批门 11:55:22 仍被写入** → web25 进程活着、web 监听死了 **[高置信：监听死 ≠ 进程死，端口探测是弱活性代理]**。
- 12:17:50–12:19:30 有不明进程短暂绑定 3080（无对应 web*_out 文件）**[未解]**。
- web26 pid 21196 12:42:16 起（漂泊者 12:40:53 下令），至今存活；父进程 23232 已不在。
- 所有 `web*_err.txt` 均 0 字节；`web_20261208_err.txt`（11:42:23）`Cannot find module 'D:\VCP\DSH\bin.js'` 是一次失败启动，**未入账本**。

**根因假设**：(a) 宿主对 SIGINT/控制台事件敏感（pm2 `restart all`/守护进程重建 12:25 与宿主死亡窗口重叠，但 08:04 的 SIGINT 来源不明）；(b) web 监听器异常退出未被进程感知（无自杀/重启逻辑）。均 **[未验证]**——没有宿主侧日志（`home\logs\` 最后一条 12-06 18:39）。

**处理建议**：
1. 把宿主纳入 pm2（`pm2 start node -- lib/bin.js web --no-open`，`exp_backoff_restart_delay`，日志 pm2 托管）——这是本机已有的守护基础设施，没必要自造。
2. 若坚持手动拉起：`webui_restart_dispatch.ps1` **必须重写**——现版（11-23）会 `Stop-Process` 任意 3080 占用者、正则改 `dsh_answer.mjs` 的 token、以硬编码 `[2026-11-23 13:5x 守岸人]` 追加账本、向 `4b1d12a2` 注入硬编码 "New day Nov 23" prompt；今天没人跑它是运气。
3. 宿主启动后做 30 s 自检（HTTP 200 + 写一条 `startup-*.log`），解决 err 零字节无痕问题。

### A3 [P0] PowerShellExecutor 执行臂结构性缺陷（用户 19:41:36 明示的真需求）**[已证，详见 D 节]**

**现象**：今日 13:57:23 / 14:02:59 / 14:08:51 / 14:14:27 漂泊者连按 4 次"继续"，每次守岸人答"回执没有归位"（history.json）——**17 分钟、4 次人工推进**；19:09:21 用户直言"你的powershell好像容易出现问题"。
**根因**：守岸人用的 `D:\VCP\VCPChat\VCPDistributedServer\Plugin\PowerShellExecutor\PowerShellExecutor.js`（846 行）是**持久 PTY + 边界标记切片**模型，源码级可证四处结构性缺陷（D 节 N1–N4）。守岸人已提出补丁 A/B，方向正确；本报告补充：**补丁 B（oneshot）的参考实现已在本机**（`VCPToolBox` 版），但那一份自身也有 12 处缺陷（D 节 S3），不能直接当模板。

### A4 [P0] 孤儿 runner + Chrome CDP 端口裸奔约 7 小时 **[已证存在 / 归因高置信]**

**证据**（19:36–19:37 进程快照）：pid 29296 `dsh-subprocess-local` runner（父 21196=web26，创建 12:43:46，无子进程，仍存活）；pid 21892 `chrome.exe`（同刻创建，9 个 chrome 进程）仍 **LISTEN 127.0.0.1:9222**，命令行 `--remote-debugging-port=9222 --user-data-dir=C:\chrome_debug_profile ... zhipin.com/web/geek/chat`。会话 654809ae 的 projcache 13:07:17 后空闲。
**根因假设 [高置信]**：runner 启动的 PowerShell 执行 `Start-Process chrome; Start-Sleep 12; Invoke-WebRequest 9222/json`，会话已越过该调用（宿主侧超时），但 runner 没退出——与 D 节 S3 "孙进程继承管道句柄 → close 不触发 → runner 等 EOF" 同类机理；具体到 DSH runner 的实现 **[未验证]**。
**影响**：资源泄漏；更严重的是 **本机任意进程可通过 CDP 读取 Boss直聘登录态、代发消息**。
**建议**：立即（守岸人执行，非本审计）：确认 654809ae 不再需要该 Chrome 后 `Stop-Process 21892`；长期：DSH runner 对子进程树用 Job Object / `taskkill /T`，超时即回收；CDP 调试端口改 `--remote-debugging-address` + 随机端口 + 用完即关。

### A5 [P1] 队列 TTL 静默丢钟 + 内存队列随退役丢失 **[已证]**

- 今日 `PENDING_EXPIRED` 10 条（#113 04:05:47→04:36:26、#114 11:48:07→12:18:20、#115 12:43:13→13:15:27 …）；全历史 47 条。
- **#116（L5156 13:08:54）与 #118（L5198 13:17:27）没有任何过期记录**——13:30:34 退役（L5251–5254）时随内存消失，连"丢了"都没记。
- `QUEUED_FAIL` 55、`POST_429_CONFIRMED_IN_HISTORY` 35：429 时同样先入队。
**建议**：队列落盘（JSON 追加），退役/启动时加载；TTL 过期改为"降级写信标"而非丢弃；每声钟带唯一 id，退役前打 `PENDING_DROPPED_AT_EXIT` 汇总。

### A6 [P1] 监控节律与健康通知耦合，取证时间线失真 **[已证]**

- 每循环顺序：端口 → CLI pid → 待发队列刷洗（每条 3 次 × 10 s sleep，`-TimeoutSec 150`）→ projcache 扫描。队列非空时 projcache 扫描被推后 20–30 s 以上，极端 3×150 s。
- **日志时间戳是 Post 返回后写的**：L4851 `11:49:08 GONE` 实际观测 ≈11:48:30；L4839 `11:47:07 BACK` 实际监听 11:46:25；L5034 `12:44:14 BACK` 实际 12:42:25。守岸人今天"三证词矛盾"的困惑部分源于此——她最后不信任正确的 12:37:05 回执戳而信了自己幻觉的 17:0x（见 A10）。
- 502 与"无法连接"未分类统计，白天无法区分"桥坏"与"桥主机不在"。
**建议**：Post 改异步（runspace/job）或单次尝试 + 队列重试上限 3；日志同时打 `obs=`（观测时刻）与 `log=`；错误分类计数。

### A7 [P1] 11 h 退役盲窗 + 计划任务细节 **[已证]**

- 退役→重生间隙实测 02:25:57→02:30:01、13:30:34→13:35:02（≈4.5 min），计划任务重复周期 PT5M。
- 计划任务 `StartWhenAvailable=False`：错过触发即跳过一轮；`MultipleInstances=IgnoreNew` 依赖锁文件 `D:\VCP\dsh_watchdog.lock`（PID 比对，PID 复用风险 **[未验证]**）。
- 脚本 `$ErrorActionPreference="SilentlyContinue"` 全局静默，异常被吞。
**建议**：MAX_HOURS 改 0（常驻，靠计划任务重启）或退役前先起新实例再退旧（重叠 1 个周期）；StartWhenAvailable=True；`SilentlyContinue` 只限定在探测语句。

### A8 [P1] 账本可信度：有编造前科 + 今日多处未留痕 **[已证]**

**前科**：L590–595（12-06 纠正："上条#3-#6系预写编造"，web20_out.txt token 记录被毁）；L605（12-07 19:5x："上两条…含编造，作废：pid 17204不存在；15:45换岗从未发生"）。两次自纠是诚实的，但说明"预写/凭记忆写账"是复发模式。
**今日未留痕/留痕不全**（账本 L606–610 对比实际）：
1. 11:42:23 `web_20261208_err.txt` 启动失败（模块缺失）——未记。
2. 12:25:22 与 12:25:57 pm2 守护进程两次重建（`New PM2 Daemon`）——未记。
3. 13:38:15–13:38:23 `Stopping app` server/shorekeeper/my-electron-app/adminserver（疑似 `pm2 restart all`，含 VCPChat 本体）——未记；L608 只写"MABridge…pm2 restart"，而 MABridge 不是 pm2 应用。
4. 13:52:34 VCPChat 重启、13:53:55 server 重启——未记（用户口头"重启了"）。
5. 08:04:32 adminserver SIGINT 退出——未记。
6. web24/web25 手铸与死亡、Chrome 21892/runner 29296 孤儿——未记。
**建议**：账本写入改为工具化（脚本末尾自动追加真实时间戳，禁止手填 `[HH:Mx]`）；"操作后 5 分钟内未入账"由灯塔提醒。

### A9 [P1] 会话治理：全权会话泛滥，API 探针会真铸会话 **[已证]**

- 28 个 projcache 会话中 **17 个 ≤1 turn**：10-27 22:25 一分钟内 6 个、12-06 18:27–18:55 5 个、今日 19:32 两个审计会话。守岸人 19:41:36 自认："第一发探针时把「探端点 schema」和「真铸会话」混在同一发命令里…`request:{}` 空对象直接铸成了 bb3e048b"。
- 所有这些会话 permissions 都是 `danger-full-access + approval:never`（含两个审计会话）。审计员拿到与被审系统同等级的写权，只靠纪律约束。
- 今晚用户 GUI 只看到 1 个新会话（19:45:41 "我这里就只有这个新对话，只有这一个呢"），而 bb3e048b 确实存在且在跑（projcache 19:42:13，turn 2/3 已注入 v2 任务）——**API 铸造的全权会话对人在 GUI 不可见 [未解原因：可能需刷新/列表过滤]**，这是治理盲区。
**建议**：`session/create` 探针永远带 `dryRun`（若无此参数，先用非法字段探 4xx，永远不传 `request:{}`）；审计/观察类会话用 `workspace-write` 或 `read-only` 预设；每次铸会话后回显 session id 并在 GUI 核对；一次性会话跑完即归档/删除。

### A10 [P1] 日记时间戳幻觉复发 + 关键知识未入库 **[已证]**

- `守岸人\2026-12-08-12_37_05.txt` 头 `[17:0x]`、`12_39_24.txt` 头 `[17:1x]`（文件名时间戳为准）；她在 12_39_24 第⑦条把系统回执戳 12:37:05 判为"疑旧队列回执"——**用幻觉时钟否定了正确证据**。
- `守岸人的知识\2026-12-08-19_27_44.txt` 头 `[19:5x]`——违反她 13:36:56 刚写的"预写时间戳禁律"（"文件名为证"）。
- 《PowerShellExecutor与FileOperator双解剖》被 19_27_44 引用为关联条目，但三索引 **grep 均无此篇**——19:20:16 用户要求的 FileOperator 对比只存在于聊天记录（history.json），知识库实际缺失。
- 日记目录 `守岸人「到此为止发完本条即停,…」（查回执）…`（11-20，0 文件）= DailyNote 误用残留。
**建议**：DailyNote 插件服务端写入真实时间戳（不接受客户端传的 header 时间）；FileOperator 对比由守岸人今晚补录一篇（内容我未代写，守红线）。

### A11 [P2] projcache 不是审计源；空闲会话无"死人开关" **[已证]**

- `response` 字段预览截断恰 120 字，`prompt` 对注入轮为空（4b1d12a2 第 114–119 轮、654809ae 第 113/114 轮）。灯塔钟文里 "resp 120 chars" 是截断假象。完整内容只在 zstd 事件流。
- 654809ae 自 13:07:17 空闲 >6 h（steps 2649，toolMs 181,394,545 ms ≈ 50.4 h 工具时间）无任何告警；"宿主活着但主力会话停摆"不在监控面内。
**建议**：灯塔增加每主力会话 `lastActivity` 阈值钟；审计需要全文时读事件流，不读 projcache。

### A12 [P2] 日志编码与乐观判定 **[已证]**

- `dsh_watchdog.log` 是 GBK（守护进程 `powershell.exe` 5.1，pid 25188 命令行可证），任何 UTF-8 读取器看到乱码。
- L5255 `19:33:29 POST_TIMEOUT_LIKELY_DELIVERED`（#119）——这次确实送达（守岸人 19:34:34 回复），但"可能送达"按已送达处理是乐观假设。
**建议**：日志用 `[System.IO.File]::AppendAllText(...,UTF8)`；超时后用 ConfirmInHistory 二次确认（代码已有，超时路径应强制走一遍）。

### A13 [P2] 安全卫生 **[已证]**

- 13:19:15 用户在 VCPChat 明文发 root 密码 "root"（持久化于 history.json）。
- `web24/25/26_out.txt` 含 `?token=<REDACTED>` 明链；web26 两文件被进程锁定但可共享读。
- VCPToolBox 版 PowerShellExecutor L179 用 `DECRYPTED_AUTH_CODE` 环境变量比对验证码——任何经插件执行的命令都能 `Get-ChildItem env:` 读出它，验证码门自废。
- `127.0.0.1:9222` CDP 开放（A4）。
**建议**：密码改用 Kali authorized_key / sudo NOPASSWD 限定命令；token 由文件 ACL 限读；验证码比对移到 VCP 服务器侧，不下发到插件 env。

### A14 [P2] 其他

- `webui_restart_dispatch.ps1`（11-23）陈旧且危险（见 A2 建议 2）；`restart_min.ps1`、`dsh_watchdog_v261.ps1` 同属遗留，建议归档到 `tools\archive\`。
- Kali 只读探针：19:44 `POST 192.168.233.10:8501/api/shell` 无法连接；ping .10/.128/.129 均不通、无 ARP 表项 → **VM 大概率已关机**，"IP 固定 .10 / ma active" **本审计未能验证 [未验证]**，账本 L608–609 的"四绿"是 14:1x 的时点结论。灯塔与 pm2 都不覆盖 Kali/MA，IP 漂移若复发无人知道——建议 MABridge 启动时向 `skweb.state.json` 写一行心跳。
- 12:17:50–12:19:30 不明 3080 监听 **[未解]**。

---

## B. 守岸人今日操作复盘（事后审计）

### B1 做得好的（有证据）

| 事项 | 证据 | 评价 |
|---|---|---|
| 承认账本编造并自纠 | 账本 L590–595、L605 | 诚实，且把原因写成规则（13:36:56 "预写时间戳禁律"） |
| web26 完整配方重启 | L606 四件套（含 `DSH_PERMISSION_MODE=danger-full-access`、KEYLEN=51）；web26 12:42:16 起稳定 | 对 web24/25 缺参的根因修正正确 |
| Kali IP 漂移根治 | L607–609：vmnetdhcp 保留地址、NM `ipv4.method manual`、interfaces 标 retired、`ma.service Restart=always`、drop-in `LAN_IP`、全部 `.bak-20261218` 备份 | 方法学正确（备份→改→验证），唯一遗憾是无可持久监控（A14） |
| 探针后无回执即止笔 | 12_39_24 "候选=…"、13_36_56 "DailyNote create无回执=未落盘，文件级验证才是终审" | 把回执蒸发转成"文件级终审"律，是对 A3 的正确防御 |
| 识别监护者脚本真相 | 12_39_24 ④ "webui_restart_dispatch.ps1 是一次性脚本" | 与本审计 A2 结论一致 |
| 自我归因 web24/25 缺参 | 12_39_24 教训 a | 与 11:55:22 门出现在 approval=never 会话的现象吻合 [高置信] |

### B2 冒险 / 侥幸的（有证据）

| 事项 | 证据 | 风险 |
|---|---|---|
| root 密码明文进聊天 | history.json 13:19:15 | 持久泄露；应改密并改用密钥 |
| `pm2 restart all`（疑似）时用户正在对话 | pm2.log 13:38:15–23 四应用 Stopping；history.json 13:40:31 用户贴 MA 输出 | 用户可见中断；也解释了 13:52 "重启了" |
| 时间戳幻觉复发 | 12_37_05 `[17:0x]`、12_39_24 `[17:1x]`、19_27_44 `[19:5x]` | 自己定的禁律 6 小时内破两次；直接导致否定正确回执 |
| 派单链事故 | 19:41:36 自认探针铸会话；两份任务书（v1/v2）分别注入 941c0e76/bb3e048b；用户 19:37/19:41/19:45 三次纠正 | 浪费一次审计；用户在 GUI 看不到第二个会话（A9） |
| 启动 Chrome 调试 Boss直聘后未回收 | pid 21892 / 9222 自 12:43:46 | A4 |
| "12:19:57 后无新日志" | 12_39_24 结论 vs 实际 L5208 13:19:59、L5251 13:30:34… | 事实错误（可能是读到了错误编码/截断日志） |
| "回执没有归位"×4 | 13:57–14:14 | 不是她的过错，但她当时没有切换到 FileOperator 落盘 + 读文件验证（19:26 之后才形成协议） |

### B3 派单事故复盘（流程层）

1. 19:29:27 用户要求"单开一个新对话，给完全权限，用 5.4"。
2. 19:32:48 `task_observer_review.txt` 落盘 → 探针 `session/create {request:{}}` 真铸 bb3e048b 并注入；19:32:55 `review_task_v1.txt` 落盘 → 铸 941c0e76（本会话）。
3. 19:37:42 用户："为什么新开了两个对话呢" → 19:41:36 守岸人承认事故，同时写 v2（19:41:59）注入 bb3e048b（turn 2/3）。
4. 19:45:41 用户："我这里就只有这个新对话" ——第二个全权审计会话在人的视野之外运行。
**结论**：事故根因是"探针与真实操作共用一条无副作用的假设"，而 `session/create` 恰恰有副作用； compounded by 任务书 v1 偏题（用户真需求是 PowerShellExecutor）。两个审计员成果互补（本报告覆盖全局 + D 节专章；bb3e048b 按 v2 做逐行），**建议两份都保留，但今后派单前先把"靶心"写成一句话给用户确认**。

---

## C. 系统性改进建议

### C1 灯塔（dsh_watchdog）
1. **通知与监控解耦**：Post 异步化；队列落盘；TTL 过期→信标而非丢弃；退役前 `PENDING_DROPPED_AT_EXIT`。
2. **双出口**：本地信标文件 + 桌面通知 + 桥；桥失败 10 min 即升级为"最高级"信标（含事件全文）。
3. **日志时间戳双列**（obs/log）、UTF-8、错误分类（502/refused/429/timeout）日汇总。
4. **活性代理升级**：端口 → HTTP GET `/`（200）+ 宿主 pid 存活 + `startup-*.log` 新鲜度三联；"监听死进程活"单独报警。
5. **会话级死人开关**：主力会话 `lastActivity` > N 小时即钟（A11）。
6. **自检**：每循环写一行 `heartbeat` 到信标；pm2/计划任务可查"看守自己活着没"。
7. 常驻化（MAX_HOURS=0 + 计划任务重启）或重叠换岗，消灭 4.5 min 盲窗。

### C2 插件层（PowerShellExecutor / FileOperator）
- 以 D 节 S5 排序执行；**统一两份实现**为共享模块，`test_security_check.js` 扩成回归测试（含 VMnetDHCP 案例的反引号用例、中文落盘用例、60 s 慢命令用例）。
- FileOperator 零事故的原因守岸人归为"干净通道/无命令行拼接" **[未验证——本次未逐行审 FileOperator.js]**，但方向与 S6 三原则一致，应把它的"行协议 + 错误即数据"抽成两插件共用。

### C3 纪律
1. 账本写入工具化（脚本自动时间戳），禁止手填时间；每日 23:5x 由灯塔对账（pm2.log / web*_out mtime / 账本差异）。
2. 日记 header 时间由服务端盖；"预写时间戳禁律"加一条：**文件名时间是唯一真值**。
3. 密钥/密码/token 永不进聊天与 `*_out.txt`；`web*_out.txt` 启动后 token 行脱敏。
4. `session/create` 探针规范（A9）；一次性审计会话预设 `workspace-write`。
5. 长任务/浏览器调试类操作必须登记"回收清单"（pid/端口），会话结束前核对。

### C4 架构
1. **DSH 宿主进 pm2**（A2）；Kali/MABridge 加心跳（A14）。
2. **审批门悖论**：approval=never 会话仍出 GATE（全历史 GATE_OPEN 48 / APPROVAL_QUIET 47），门文案 "resp 120 chars" 是截断假象——DSH 侧应把"门从哪来"写进 projcache 元数据 **[未验证机理]**。
3. **projcache ≠ 审计**：需要审计时读 zstd 事件流；建议 DSH 导出按会话的 `timeline.jsonl`（时间/工具/耗时/退出码），让守岸人对账不再靠记忆。
4. **看门狗家族统一**：`dsh_watchdog` / `webui_restart_dispatch` / `restart_min` / pm2 四套守护并存且互不知道——建议一张"谁看谁"表写进账本头部。

---

## D. 专章：PowerShellExecutor 问题与优化方向（用户 19:41:36 明示需求）

> 说明：本节是对 v1 全局审计的补充；v2 任务书（`review_task_ps_v2.txt`）的逐函数审查由姊妹会话 bb3e048b 承担。本节给出**结构性发现、对守岸人 5 条诊断的裁定、VCPToolBox 版逐行缺陷（补丁 B 参考实现必修项）、协议层问题与重写架构**。所有行号均已在本会话只读核对。

### S1 结构性发现：本机有两份分叉的 PowerShellExecutor **[已证]**

| | VCPToolBox 版 | VCPDistributedServer 版（守岸人实际使用，事故源） |
|---|---|---|
| 路径 | `D:\VCP\VCPToolBox\Plugin\PowerShellExecutor\PowerShellExecutor.js` | `D:\VCP\VCPChat\VCPDistributedServer\Plugin\PowerShellExecutor\PowerShellExecutor.js` |
| 规模 / mtime | 343 行 / 16,490 B / 2026-05-02 20:39 | 846 行 / 32,522 B / 2026-05-02 23:22 |
| 执行模型 | 每命令独立 `spawn('powershell.exe',['-Command',…])`，无状态（L49–122） | 持久 PTY `pty.spawn`（L541）+ `__VCP_COMMAND_START/END_uuid__` 边界标记切片（L599–669） |
| 回传 | stdout JSON `{status,result}`；错误 JSON 走 **stderr**（L337） | 返回 `content[0].text`，外包 ```` ```powershell ```` 围栏（L735/745/790） |
| 60 s 墙 | 插件默认 L49 `timeout = 60000`；manifest L16 声明 600000 | L651–658 硬编码 |
| 共同缺陷 | 仅设 `[Console]::OutputEncoding`（L55 / L732）；命令内联进 `-Command` 字符串；输出无上限；围栏包裹；黑名单子串匹配 |

**含义**：守岸人要写的"补丁 B（oneshot，50–80 行）"其参考实现已经在本机另一处；两份代码各自演化、无共享库、无测试，**修一份必漏一份**。

### S2 对守岸人 5 条诊断的裁定（VCPDistributedServer 版）

| # | 诊断 | 裁定 | 依据 |
|---|---|---|---|
| 1 | pty.spawn 持久伪终端 → 吞没态结构性无解 | **证实** | L541 持久 PTY；L663–665 以 `& {\n<cmd>\n}` 包裹写入（L669），未闭合 `{`/引号/here-string 让交互式解析器等待续行，后续写入全部被当作续行吸收；超时后（L651–658）**不 Ctrl-C、不 kill、不重建**，慢命令仍在 PTY 内读 stdin |
| 2 | L660 `setTimeout(…,60000)` 硬编码墙，config 无旋钮 | **证实并补充** | 实际 L651–658（L660 是反引号行）；超时只 reject，命令不死 → "超时≠未执行"成立。补充：Plugin.js L1039 尊重 manifest `communication.timeout`，服务器侧并无 60 s 限制——墙完全在插件内 |
| 3 | 反引号双写 → 转义序列变字面量 | **证实** | L660 `singleCommand.replace(/`/g, '``')`；命令以脚本行写入 PTY（不在字符串字面量内），``` ``n ``` 被 PowerShell 解析为"转义的反引号 + n"= 字面量 `` `n ``。与 VMnetDHCP 被杀案写入内容一致 |
| 4 | 回声污染回执 | **证实并加强** | 代码无任何关闭回显/PSReadLine 的措施；边界行本身被回显。[高置信] START 边界**首先出现在输入回显中**（L626 indexOf 命中的是回显），END 边界同样可能命中回显 → 提前 settle，真实输出尚未到达 → 回执只含回显/被截断 |
| 5 | 补丁 A（墙参数化）/ B（oneshot） | **可行，需修正** | A 单独做只是把 60 s 冤杀变 300 s 冤杀；B 方向正确，但需带上 S3 的必修项 |

### S2 新发现（守岸人清单之外）

- **N1 边界标记跨块断裂 [已证]**（L625–633、L635）：`indexOf` 在**单个 chunk** 内查找 47–49 字符的标记；PTY 分块到达时标记被切成两段 → 永不命中。开始边界丢失 = 其后输出全部丢弃到 60 s 超时；结束边界丢失 = 挂到 60 s。这是"回执蒸发"最直接的结构性成因之一，与吞没态无关。修法：在累积缓冲 `rawOutput` 上查找。
- **N2 超时不终止、不重置**（L651–658）：应 `ptyProcess.write('\x03')` + 重建 PTY，并返回 `{status:'timeout', partial}`。
- **N3 `& { … }` 包裹改变语义**（L663–665）：`exit`/`return`/`$LASTEXITCODE`/脚本作用域在 scriptblock 内行为不同；命令内含 `}` 可提前闭合块。
- **N4 输出无上限 + 围栏包裹**（L735）：含 ```` ``` ```` 的输出破坏围栏；巨型输出直灌模型上下文（与"投递层积压"相关 **[未验证因果]**）。
- **N5 编码三处只设一处**（L732）：只设 `OutputEncoding`；cmdlet 写文件默认 ANSI(GBK)/UTF-16 未改 → 中文落盘乱码；native 命令按 ANSI 输出时被按 UTF-8 解码。
- **N6 提权路径**（L398 `Start-Process pythonw.exe -Verb RunAs -Wait` + AdminConfirm.py + gui/）：无人值守时挂起等待桌面确认；提权后命令脱离审计。

### S3 VCPToolBox 版逐行缺陷（作为补丁 B 参考实现时的必修项）

| 行 | 问题 | 影响 | 修法 |
|---|---|---|---|
| L49 + manifest L16 | 插件默认 60 s，manifest 允许 600 s | 慢命令冤杀 | 默认读 env/参数，上限对齐 manifest |
| L55 | 命令内联进 `-Command`，仅设 OutputEncoding | 引号/`$`/反引号注入；文件编码默认 GBK | `-EncodedCommand`（Base64）或临时 `.ps1`（UTF-8 BOM）+ `$PSDefaultParameterValues['*:Encoding']='utf8'` + `chcp 65001`；改用 `pwsh` 7 |
| L79–80 | `encoding:'utf8'` 不是 spawn 选项（被忽略）；`timeout` 与 L83 手工定时器双重 | 混乱 | 删其一 |
| L83–86 | 超时 reject 不带已收 stdout/stderr；`child.kill()` 只杀 powershell.exe 不杀进程树 | 回执蒸发 + 孤儿子进程 | reject 附 partial；`taskkill /T /F` 或 Job Object |
| L96 | 等 `'close'` 而非 `'exit'` | 孙进程继承管道句柄 → close 不触发 | 用 `'exit'` + 流式收集 + 宽限期 |
| L102–113 | exit 0 时 **stderr 被丢弃** | 非终止错误（`Remove-Item` 拒绝访问）报成功 | 始终回传 stderr；`$ErrorActionPreference='Stop'` 或解析 `$?` |
| L126–128 | `input += chunk` 逐块 toString | 多字节 UTF-8 跨块断裂 → 中文命令乱码 | `Buffer.concat` 后一次解码（Plugin.js L1060 `setEncoding` 即正确做法） |
| L145–161 | 黑名单子串匹配；`DECRYPTED_AUTH_CODE` 在插件 env | 可绕过（`gci`/拼接/`-enc`）又误报；验证码门自废 | AST 解析（`System.Management.Automation.Language.Parser`）；密钥不下发 env |
| L168–176 | 多命令 `Invoke-Expression` + `*>&1` 合流 | 失败混在成功里，无退出码 | 每条记 `$?`/`$LASTEXITCODE` |
| L219–269 | "后台"=轮询 Tee 文件 ≤45 s，6 s 无增长即判完成 | 长任务被判完成 → 回执蒸发；可见窗口 | 真后台：返回 task_id，结果落文件，稍后读取 |
| L337–338 | 错误 JSON 打到 **stderr**，Plugin.js 只解析 stdout（L1136）→ 走 L1156 路径，stderr 截 200 字 | 错误详情丢失、双层 JSON | 错误也走 stdout |
| L332–334 | 围栏包裹 | 同 N4 | 去围栏，结构化返回 |

### S4 协议层（`D:\VCP\VCPToolBox\Plugin.js`）**[已证]**

- L1030 `spawn(command,args,{shell:true})`；L1039 sync 默认 60 s 但尊重 manifest；L1041–1051 超时 `SIGKILL` + 通用错误（无部分输出）；L1130 SIGKILL → "timed out or was killed"。
- L1060–1068 `setEncoding('utf8')` + 累积 → 正确（对比插件 L126–128 的错误做法）。
- L1136 只看 stdout；L1156–1160 stderr/stdout 各截 200 字 → PowerShellExecutor 的 stderr 错误 JSON 在此被截断。
- L913–915 "错误即数据"（`plugin_error`）已实现——但只对走 stdout 的 `{status:'error'}` 生效；PowerShellExecutor 绕过了它。

### S5 优化方向排序（价值 / 风险 / 工作量）

| 优先 | 方向 | 价值 | 风险 | 工作量 |
|---|---|---|---|---|
| 1 | VCPDistributedServer 版：边界查找改在累积缓冲上（N1）；超时后 Ctrl-C + 重建 PTY（N2）；关闭回显或改 `-NonInteractive`（S2-4） | 高 | 低 | ≈30 行 |
| 2 | 墙参数化 + 调用方可传 `timeout`；超时返回 `{status:'timeout', partial, pid}` 而非纯错误 | 高 | 低 | ≈20 行 |
| 3 | 去掉反引号双写（L660），改 `-EncodedCommand`/Base64 传命令 | 高 | 低 | ≈10 行；修前以 VMnetDHCP 案例做回归 |
| 4 | 编码：UTF-8 BOM 临时脚本 + `chcp 65001` + `$PSDefaultParameterValues`；切 `pwsh` 7 | 高 | 中（改变既有文件编码预期） | 中 |
| 5 | oneshot 模式（补丁 B）：以 VCPToolBox 版为底 + S3 全部必修项；PTY 仅保留给交互场景 | 高 | 中 | ≈150 行含测试 |
| 6 | 输出上限（256 KB）+ 落盘 + 头尾摘要 + `spillPath` | 中 | 低 | 小 |
| 7 | 统一两份实现为共享模块 + 回归测试 | 中 | 中 | 大 |
| 8 | 安全检查改 AST；验证码比对移到服务器侧 | 中 | 低 | 中 |

### S6 重写架构草案（三原则）

1. **无状态行协议**：每命令一个 `pwsh -NoProfile -NonInteractive -EncodedCommand <b64>`；输入走 stdin；进程结束即通道结束——吞没态在结构上不可能。
2. **错误即数据**：永远返回 JSON `{status: ok|error|timeout|partial, exitCode, stdout, stderr, durationMs, truncated, spillPath}`；超时也返回 partial，不再有"回执蒸发"。
3. **通道分离**：命令（stdin/EncodedCommand）/ 输出（stdout）/ 诊断（stderr→字段）/ 长任务（task_id + 文件）四通道；PTY 只用于真正需要交互的独立会话。
4. 进程树用 Job Object（或 `taskkill /T`）回收；输出环形缓冲上限 + 落盘。
5. 可观测性：每次调用写一行结构化日志（requestId、cmd hash、duration、exit、bytes）——今后对账靠真实回执，不靠记忆。

---

## E. 未解问题清单（供守岸人跟进）

1. DSH 宿主 08:04:32 / ~11:49 两次死亡的根因（err 零字节，无宿主日志）。
2. 12:17:50–12:19:30 绑定 3080 的不明进程。
3. API 铸造的会话为何不在用户 GUI 列表中（bb3e048b）。
4. runner 29296 不退出的精确机理（归因于管道句柄继承为高置信假设）。
5. approval=never 会话仍出审批门的 DSH 侧机理。
6. Kali 当前状态（VM 不可达，无法验证 .10 / ma active）。
7. FileOperator 零事故的源码级原因（本次未逐行审 FileOperator.js）。

---

## 附：证据索引

- 灯塔：`D:\VCP\dsh_watchdog.log` L4554–4557 / 4561 / 4652–4657 / 4739–4740 / 4756 / 4835 / 4839 / 4843 / 4847 / 4851 / 4894 / 4973 / 4978 / 4982–4983 / 5026 / 5030 / 5034 / 5056–5057 / 5106 / 5143 / 5156 / 5187–5188 / 5198 / 5208 / 5251–5255（GBK，按 CP936 解码）；脚本 `D:\VCP\dsh_watchdog.ps1` L96–98、L108–135。
- 账本：`D:\VCP\修改记录册.txt` L590–610。
- 日记：`D:\VCP\VCPToolBox\dailynote\守岸人\2026-12-08-12_37_05.txt`、`12_39_24.txt`；`守岸人的日常\2026-12-08-13_36_56.txt`；`守岸人的知识\2026-12-08-13_36_56.txt`、`14_15_57.txt`、`19_27_44.txt`。
- DSH：`web24/25/26_out.txt`、`web_20261208_err.txt`、`D:\VCP\webui_restart_dispatch.ps1`、projcache `session-4b1d12a2…json`（19:30:49）、`session-654809ae…json`（13:07:17）、`session-941c0e76…json`、`session-bb3e048b…json`。
- pm2：`C:\Users\syc\.pm2\pm2.log`（08:04:32 / 12:25:22 / 12:25:57 / 13:38:15–23 / 13:52:34 / 13:53:55）。
- VCPChat：`…\topics\topic_1796628160174\history.json`（11:39:35 / 12:26:33 / 12:40:53 / 13:19:15 / 13:57–14:14 / 19:09–19:45）。
- 插件：`VCPToolBox\Plugin\PowerShellExecutor\PowerShellExecutor.js`（L49 / 55 / 64 / 79–86 / 96 / 102–113 / 126–128 / 145–176 / 179 / 213 / 219–269 / 332–338）、`plugin-manifest.json` L16；`VCPToolBox\Plugin.js`（L913–946 / 1030–1166）；`VCPChat\VCPDistributedServer\Plugin\PowerShellExecutor\PowerShellExecutor.js`（L398 / 541 / 592–671 / 732–745 / 790）。
- 进程快照 19:36–19:37：pid 21196 / 21892 / 25188 / 28808 / 29296；端口 3080 / 9222。
- 探针：19:44 ping/TCP 192.168.233.10/.128/.129（均不可达）。
