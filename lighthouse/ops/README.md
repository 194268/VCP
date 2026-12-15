# D:\VCP\ops — 运维工具集说明

> 建立于 2026-12-08（执行：S94 会话；留痕见 `D:\VCP\修改记录册.txt` 12-08 条目）。
> 本目录只放「可重复执行的运维脚本 + 对账产物」，**不放任何密钥**（密钥一律运行时从 `D:\VCP\VCPToolBox\config.env` 读取，不落盘、不打印）。

## 1. 文件清单

| 路径 | 作用 | 性质 |
|---|---|---|
| `ledger_append.ps1` | 向《修改记录册》追加一行 —— **唯一合规的落笔方式** | 脚本 |
| `daily_reconcile.ps1` | 每日对账：pm2 / DSH web 日志 / watchdog 日志 vs 记录册 | 脚本 |
| `reconcile\<日期>.md` | 当日对账报告 | 自动产物 |
| `reconcile\latest.md` | 最新一份报告（每次覆盖） | 自动产物 |
| `reconcile\latest.flag` | **仅当存在「未记录事件」时才有**，1 行文本 | 自动产物 |
| `reconcile\runs.log` | 每次运行追加一行 | 自动产物 |
| `reconcile\task_registration.txt` | 计划任务登记结果 + 手工登记命令 | 自动产物（仅 `-RegisterTask` 时写） |
| `ledger_tail.bak` | 记录册末尾 64 KB 备份（仅真实写入时产生） | 自动产物 |
| `ecosystem.config.js` | pm2 应用 `dsh-web` 定义（DSH WebUI 宿主，端口 3080） | S94 产出 |
| `dsh_pm2_handover.ps1` | 一次性切换：裸 node 宿主 → pm2 `dsh-web`（**会杀旧宿主及其下全部 runner**，须在 DSH 进程树之外启动） | S94 产出 |
| `dsh_pm2_handover.selftest.ps1` | 交接脚本自检：BOM / PS 5.1 解析 / 信标与账本行格式 / token 回填表达式（内存演练，不改任何文件，不需要停机） | S94 产出 |
| `dsh_answer_token_sync.ps1` | 宿主手动重启后，把 web 日志最后一行 `token=` 回填到 `DSH\tools\dsh_answer.mjs`（改前备份、改后 `node --check` 失败即回滚、自动落账） | S94 产出 |
| `watchdog_kali_gate_apply.ps1` | 灯塔 v2.7.0 → v2.7.1 的改刀脚本（给 Kali 铃加「任务在册」闸门）：默认演练——生成 `dsh_watchdog.ps1.new`、校验 BOM / CRLF / PS 5.1 解析、打印逐行差异后删掉临时件（`-Keep` 可留下）；`-Apply` 才先备份再原子替换。不碰运行中的实例（轮换时才加载新版） | 审计会话产出（12-10） |
| `evidence_20261210\` | 12-10 留档：PowerShellExecutor 最终回归的测试输出（`final_test_core.out` 等）、灯塔自检日志（`dsh_watchdog.selftest.log` = v2.7.0，`dsh_watchdog.selftest-v271.log` = v2.7.1）、`sktest\`（ShorekeeperWeb v0.3.7 的 31 项回归 + 对真实日志的只读核对）、`wd272\`（灯塔 v2.7.2：改刀演练、18 项单元检查、自检输出）；已做密钥扫描，不含任何 token / 密钥 | 留档证据 |
| `watchdog_sched_quiet_test.ps1` | 灯塔 v2.7.4「定时任务产出的落地铃静音」回归台（纯 ASCII、LF，须保持；用 `powershell.exe` 5.1 跑）：T01–T03 文件形态与版本戳、T04 从候选文件里按 AST 取出 `Test-SchedQuiet` 等函数实跑、T05–T06 真实 schedule / projcache 的标题分类、T07 199 条真实投递逐条回放、T07b 12-09 起落地铃回溯审计、T08 27 个边界 / 故障用例、T09 沙箱里跑主循环（一静音一响铃）、T10 候选文件自带 `-SelfTest`、T11 去 BOM 的副本要报 `WARNING_NO_BOM`、T12 与基线的逐行差异。34 项断言，退出码 0 = 全过；不发任何请求、不碰运行中的实例。默认拿线上文件当 v2.7.3 基线——线上已是 v2.7.4 时要显式 `-Live D:\VCP\dsh_watchdog.ps1.bak-20261212-v273` | 审计会话产出（12-12） |
| `watchdog_sched_quiet_apply.ps1` | 灯塔 v2.7.3 → v2.7.4 的改刀脚本（同 v2.7.1 改刀脚本的路数）：默认演练——核对线上文件 SHA-256 是否为 v2.7.3 基线、候选文件的 BOM / 严格 UTF-8 / CRLF / PS 5.1 解析与内容检查、打印差异规模；`-Apply` 才先备份再原子替换。不碰运行中的实例（轮换时才加载新版） | 审计会话产出（12-12） |
| `evidence_20261212\` | 12-12 留档：`wd274\`（v2.7.4 回归输出 `test_out.txt` / `run_final_console.txt`、对 v2.7.3 的逐行差异 `diff_vs_live.txt`、199 条真实投递的只读转储 `schedule_dump.txt`、T09–T11 跑过的副本与输出 `harness\` / `synth\` / `projcache\` / `stage2\`、落账脚本 `ledger_msg_v274.ps1`）；已做密钥扫描，不含任何 token / 密钥 | 留档证据 |
| `sandbox\wd274\` | v2.7.4 的候选文件 `dsh_watchdog.ps1`（与线上逐字节相同，回归台默认测的就是它）和首版（01:56，统一 60 分钟窗口）副本 `dsh_watchdog.ps1.first-build-0156` | 工作副本 |
| `watchdog_idle_test.ps1` | 灯塔 v2.7.5「SESSION_IDLE 只在真卡死 / 真等输入时响」回归台（纯 ASCII、LF，须保持；用 `powershell.exe` 5.1 跑）：文件形态与版本戳；按 AST 从候选文件里取出 `Get-IdleBlock` 等函数实跑三信号判别（在途 / 审批门 / 打开步骤 / 待答提问 / 读不到记录 / mtime 宽限）；沙箱里用改后文件跑第 6 节主循环（blocked 响铃、clean 只记日志、48 h 日报、干净轮换继承不重报、真响过 idle 铃才有 `SESSION_ACTIVE`）；改后文件自带 `-SelfTest`；与线上 v2.7.4 的逐行（删 14 / 加 139）与逐函数差异范围；真实 projcache 回放；S01–S22 合成边界 / 故障用例。89 项断言，退出码 0 = 全过；不发任何请求、不碰运行中的实例。默认拿线上文件当 v2.7.4 基线——线上已是 v2.7.5 时要显式 `-Live D:\VCP\dsh_watchdog.ps1.bak-20261214-pre-v2.7.5` | 审计会话产出（12-14） |
| `watchdog_idle_apply.ps1` | 灯塔 v2.7.4 → v2.7.5 的改刀脚本（同 v2.7.4 改刀脚本的路数）：默认演练——核对线上文件 SHA-256 是否为 v2.7.4 基线、候选文件的 BOM / 严格 UTF-8 / CRLF / PS 5.1 解析与内容检查、各阈值行与线上一致、AST 逐函数比对（除 `Get-BellMeta` 多一条 info 分支外全部逐字节相同）、差异规模（删 14 / 加 139，`-ExpectRemoved` / `-ExpectAdded` 可钉死）；`-Apply` 才先备份 `.bak-20261214-pre-v2.7.5` 再原子替换。不碰运行中的实例（轮换时才加载新版） | 审计会话产出（12-14） |
| `evidence_20261214\` | 12-14 留档：`wd275\`（v2.7.5 回归输出 `test_out.txt`、对 v2.7.4 的逐行差异 `diff_vs_live.txt`、改刀演练与写盘输出 `apply_out.txt`、术后 `-SelfTest` 输出 `post_selftest_out.txt`、v2.7.4 落地静音回归台对 v2.7.5 候选的输出 `regr274\test_out.txt`、落账脚本 `ledger_msg_v275.ps1` 与其结果 `ledger_append_result.txt`、核对记录册格式用的几份只含标题 / 行号的转储）；已做密钥扫描，不含任何 token / 密钥 | 留档证据 |
| `sandbox\wd275\` | v2.7.5 的候选文件 `dsh_watchdog.ps1`（与线上逐字节相同，回归台默认测的就是它）、拼装它的零件 `parts\`（`idleblock_fn.txt` / `section6.txt` / `changelog.txt`）与拼装脚本 `build_candidate.ps1` | 工作副本 |
| `README.md` | 本文件 | 文档 |
| —— 以下不在本目录，但与本目录强相关 —— | | |
| `D:\VCP\.git` → `github.com/194268/VCP` | 整个 `D:\VCP` 源码层的私有仓库（见 §5 12-15 条）；本目录只有脚本与 README 被收录到 `lighthouse/ops/` | 私有仓库 |

---

## 2. `ledger_append.ps1` —— 记录册追加

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\ledger_append.ps1 `
    -Who 守岸人 -Message "这里写留痕内容" [-Tag 标签] [-DryRun]
```

| 参数 | 必填 | 说明 |
|---|---|---|
| `-Who` | 是 | 作者，写入 `[时间 Who]` 头 |
| `-Message` | 是 | 正文；其中的换行统一变成 ` / `（空行丢弃） |
| `-Tag` | 否 | 标签，写入头的 `#Tag`，如 `[2026-12-08 20:30:00 守岸人 #pm2]` |
| `-DryRun` | 否 | **只打印将要写入的行**（stdout）+ 诊断（stderr），不备份、不写文件 |

行为约定：

- 写入行格式：`[yyyy-MM-dd HH:mm:ss Who] Message`，时间只取本机当前时间。
- 行结束符：复用记录册末行的行结束符（12-12 实测：末行是 LF，全文件 CRLF 631 行 / LF 4 行，见 §6 第 2 条）；文件末尾若没有结束符，先补一个再写。
- 编码：UTF-8 **无 BOM** 追加。脚本头注释里写的「记录册带 BOM」已不属实——12-12 实测文件头没有 BOM（见 §6 第 2 条）；追加只看末尾、不依赖 BOM，行为不受影响（脚本注释未改）。
- 真实写入前把记录册末尾 64 KB 备份到 `D:\VCP\ops\ledger_tail.bak`（`-DryRun` 不备份）。
- `-Who` / `-Tag` 做清洗（只保留字母数字、中文、`_ - . # 空格`），防止把 `]`、换行等带进头部。
- 脚本本身是纯 ASCII（记录册文件名由 Unicode 码点拼出），PS 5.1 直接可用，无编码要求。

建议流程：**先 `-DryRun` 看一眼输出行，确认无误再去掉 `-DryRun` 真写。** 不要用其它方式（编辑器、`echo >>`）直接改记录册。

---

## 3. `daily_reconcile.ps1` —— 每日对账

```powershell
# 手工跑一次（默认今天）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\daily_reconcile.ps1

# 指定日期 / 安静模式（只输出结论与路径）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\daily_reconcile.ps1 -Date 2026-12-08 -Quiet

# （重新）登记计划任务
powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\daily_reconcile.ps1 -RegisterTask
```

可选参数（均有默认值，一般不用改）：`-Date`、`-OutDir`（默认 `D:\VCP\ops\reconcile`）、`-Pm2Log`、`-DshDir`、`-WatchdogLog`、`-Ledger`、`-RegisterTask`、`-Quiet`。

### 3.1 数据源

| 节 | 来源 | 取什么 |
|---|---|---|
| A | `C:\Users\syc\.pm2\pm2.log` | 当日 `New PM2 Daemon` / `Stopping app` / `exited` / `SIGINT` / ` errored ` 行（时间、应用名、事件） |
| B | `D:\VCP\DSH\web*_out.txt`、`web*_err.txt` | 当日有改动的文件：大小、修改时间；**>0 字节的 err 标红**，并给 ≤2 行预览 |
| B' | `D:\VCP\DSH\home\logs\**` | 当日有改动的文件，仅列出，不参与「未记录」判定 |
| C | `D:\VCP\dsh_watchdog.log` | 当日行数、各关键词次数（GONE / LISTENER_DEAD / HTTP_DEAD / BACK / PENDING_EXPIRED / QUEUED_FAIL / HANDOVER，按词边界计数）、行类型分布、状态变化明细 |
| D | `D:\VCP\修改记录册.txt` | 所有以 `[<日期>` 开头的行，编号 L#1、L#2…供 A/B 节引用 |

### 3.2 「未记录」判定

- A 节每条 pm2 事件：当日记录册条目的**正文**（去掉 `[时间 Who]` 头，避免作者名 `Shorekeeper` 自己命中关键词）含
  `pm2 | 重启 | restart | Daemon | Stopping | adminserver | shorekeeper | server` 任一 → 视为已记录，否则未记录。
- B 节每个 `web*_out/err.txt`：记录册提到该文件名主干（如 `web26`，精确）**或**含 `web<数字>`（弱匹配）→ 已记录，否则未记录。
- 报告的「台账匹配」列会列出**所有**命中的行号与关键词（如 `L#2「重启」，L#3「server」`），一眼看出是精确命中还是擦边命中。

### 3.3 产物与标志

- `reconcile\<日期>.md` + `reconcile\latest.md`（内容相同，UTF-8 无 BOM）。
- `reconcile\latest.flag`：**有未记录事件才生成**，内容一行：
  `UNRECORDED date=2026-12-08 total=25 pm2=17 web=8 generated=2026-12-08 20:29:51`
  没有未记录事件时该文件会被删除。任何巡检只需看这个文件是否存在。
- `reconcile\runs.log`：每次运行一行（时间、日期、未记录数、报告行数）。
- 退出码：`0` 正常；`2` 有数据源读取异常 / 任务登记失败（详见报告末节「运行状态 / 异常」）；`1` 报告无法写出。
- 报告里的 `token=…`、Bearer、`sk-…`、password/secret/api_key 一律脱敏为 `<REDACTED>`；日志文件被占用时用共享读方式读取，不会因为 pm2 / DSH 正在写日志而失败。

### 3.4 看到flag之后怎么做

1. 打开 `reconcile\latest.md` 的「未记录事件清单」。
2. 逐条判断是否值得留痕，用 `ledger_append.ps1 -DryRun` 预览要写的行。
3. 确认后去掉 `-DryRun` 真正写入记录册。
4. 重跑一次 `daily_reconcile.ps1`，flag 应自动消失。

### 3.5 计划任务 `SK-Ops-DailyReconcile`

| 项 | 值 |
|---|---|
| 触发 | 每日 **23:50**（本机时间） |
| 运行身份 | 当前用户 `桥洞底下盖小被\syc`，LogonType **Interactive**，RunLevel **Limited** |
| 命令 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File D:\VCP\ops\daily_reconcile.ps1` |
| 其它 | StartWhenAvailable（错过的触发尽快补跑）、时限 15 分钟、已有实例在跑则忽略新触发 |

因为 LogonType 是 Interactive，**用户未登录时任务不会跑**；登录后由 StartWhenAvailable 补跑。
登记失败时原因和手工命令会写到 `reconcile\task_registration.txt`，手工登记等价命令：

```bat
schtasks /create /tn SK-Ops-DailyReconcile /sc daily /st 23:50 /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File D:\VCP\ops\daily_reconcile.ps1" /f
```

### 3.6 编码注意

`daily_reconcile.ps1` 含中文字面量，**必须保持 UTF-8 带 BOM**（PS 5.1 对无 BOM 文件按 ANSI/CP936 解析会把中文读坏）。脚本开头有自检，缺 BOM 会直接报错退出。用会剥掉 BOM 的编辑器/工具改过之后，记得把 BOM 补回去。

---

## 4. 守护关系

| 被守护对象 | 守护者 | 上级守护 | 现状 / 说明 |
|---|---|---|---|
| **DSH WebUI（127.0.0.1:3080 监听 / HTTP / 监听进程）**、会话 dead-man（闲置超时告警）、Kali 探测（192.168.233.10 ping + 8501 端口；**v2.7.1 起 Kali 铃带闸门**，见本行末尾） | `D:\VCP\dsh_watchdog.ps1`（磁盘上 **v2.7.5**；运行中的实例 PID 31164 于 12-14 05:06:56 干净轮换上岗，跑的是启动时解析好的 v2.7.4，约 12-14 16:06 到点轮换后才切到 v2.7.5，看心跳文件的 `version` 字段即可确认） | 计划任务 **`SK-DSH-Watchdog`**：每 5 分钟触发，`wscript.exe //B //Nologo D:\VCP\dsh_watchdog_silent.vbs` → `powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\dsh_watchdog.ps1`；MultipleInstances=IgnoreNew，实例互斥靠 `D:\VCP\dsh_watchdog.lock`（活着的 pid） | watchdog 只做**监测 + 告警**（GONE / LISTENER_DEAD / HTTP_DEAD → BACK、SESSION_IDLE、KALI_DOWN 等，经 VCP 桥向守岸人发铃），**不直接拉起或重启进程**；拉起由守岸人按「修改记录册」里的手动配方执行。**Kali 铃（v2.7.1）**：只有 `D:\VCP\kali_task.flag` 存在且 24 小时内写过（= 有 Kali 任务在册）**并且** ping 不通、8501 端口关闭时才发 `KALI_DOWN`，之后 Kali 恢复可达才发 `KALI_BACK`；没有任务在册时 Kali 的起落只记一行日志（`KALI state change without a Kali task (no bell)`）。接 / 派 Kali 任务时 `New-Item D:\VCP\kali_task.flag -ItemType File -Force`，做完 `Remove-Item -LiteralPath D:\VCP\kali_task.flag`。**落地铃静音（v2.7.4）**：会话一轮产出落地（`TURN_LANDED`）时，若同一会话在回溯窗口内有标题匹配 `$SCHED_QUIET_RE`（`oracle|开奖|抽奖|晨扫|EOD`，不分大小写）的定时任务投递——一般回溯 `$SCHED_QUIET_MIN` = 60 分钟，标题另匹配 `$SCHED_QUIET_LONG_RE`（`晨扫`）的放宽到 `$SCHED_QUIET_LONG_MIN` = 300 分钟——且自这条投递起同一会话没有别的标题不匹配的任务投递、其后没有真人提问，则只记一行日志 `TURN_LANDED_QUIET` + 心跳 `stats.quiet` 计数，**不发铃**。投递后有人提问、同一会话另有不匹配的任务投递、窗口内没有投递、`schedule.json` 缺失或损坏、任何异常 → 照旧发铃（fail-open）。Boss 海投等标题不匹配的任务照旧响，`TOOL_STUCK` / `HUMAN QUESTION` / `SESSION_IDLE` / `KALI_*` 等其它铃未动。**静默铃治理（v2.7.5）**：会话闲置满 `$IDLE_HOURS` = 12 小时后，先看它的 projcache（`record.rows[0]`）有没有「在途调用 `pendingCalls`（按属性存在性判断，不判值）/ 打开步骤 `openStep` / 待答提问 `userQuestions`」——有（且 projcache 文件静止满 `$IDLE_LIVE_MIN` = 15 分钟，正在写入 = 在干活）才发 `SESSION_IDLE`，铃文带 `blocked(原因)`；三项全缺席 = 干净静默（收工 / 没任务），只记一行 `SESSION_IDLE_QUIET`，不响、不占铃号，闲置满 `$IDLE_CLEAN_HOURS` = 48 小时发一条 info 级日报 `SESSION_IDLE_CLEAN`；干净轮换后的新实例不重报（`SESSION_IDLE_INHERIT`）；读不到记录 / 异常照 v2.7.4 旧逻辑响铃（fail-open）。`schedule.json` 与会话 projcache 只读不写。详见 §5 |
| **4 个 VCP 应用**（pm2：`adminserver`、`server`、`shorekeeper`、`my-electron-app`） | pm2 守护进程（各应用 autorestart） | **无** | 没有任何计划任务或 Windows 服务托管 pm2 自身：pm2 死了没人拉起，机器重启后 pm2 不会自动回来 |
| **DSH 宿主进程**（`dsh web`，3080） | pm2 应用 **`dsh-web`**（`autorestart`、`restart_delay 3000`、`max_restarts 30`；定义在 `ecosystem.config.js`，四件套 env 在加载时从 `VCPToolBox\config.env` 解析）；watchdog 仍只监测不拉起 | pm2 守护进程（**无**上级） | 2026-12-09 由 `dsh_pm2_handover.ps1` 从裸 node 宿主（web26，pid 21196）切换，**结果以 `handover_result.txt` 为准**：成功行为 `pm2`（`pm2 list` 能看到 `dsh-web`）；若日志出现 `FALLBACK` / `via=fallback-direct`，说明 pm2 起不来、脚本已按 web26 配方直启兜底，此时宿主仍是裸 node 进程，本行的 pm2 说明不适用。日志 `D:\VCP\DSH\web_pm2_out.txt` / `web_pm2_err.txt`（追加写，**最后一行** `token=` 才是当前 token；回退时仍看 `web26_out.txt`）。常用：`pm2 list` / `pm2 logs dsh-web --lines 50` / `pm2 restart dsh-web`（token 会轮换，`tools\dsh_answer.mjs` 的默认 token 需同步回填）。切换后 DSH 宿主同样受「pm2 自身无上级守护」的限制 |
| **事件 ↔ 记录册 的完整性** | `daily_reconcile.ps1` | 计划任务 `SK-Ops-DailyReconcile`（每日 23:50） | 不是守护者，只出报告；有缺口时以 `reconcile\latest.flag` 为信号 |

链条一览：`SK-DSH-Watchdog`（5 分钟一跳）→ `dsh_watchdog_silent.vbs` → `dsh_watchdog.ps1` → 监测 3080 / 会话 / Kali（Kali 铃只在「任务在册」时才发；v2.7.4 起定时任务产出的落地只记日志、不响铃；v2.7.5 起收工后的干净静默不响铃，只有真卡死 / 真等输入才发 `SESSION_IDLE`）→ 经 VCP 桥（shorekeeper `/api/send`，v0.3.7 起铃文按 VCPChat 当前打开的守岸人话题投递）发铃给守岸人；
`pm2` → `adminserver` / `server` / `shorekeeper` / `my-electron-app` / `dsh-web`；pm2 之上没有任何东西。

---

## 5. 2026-12-08 ~ 12-15 变更记录

- **归档**到 `D:\VCP\archive\20261208_stale_scripts\`：`webui_restart_dispatch.ps1`、`restart_min.ps1`、`dsh_watchdog_v261.ps1`。
  依据：`schtasks /query /fo LIST /v | findstr /i "dsh_watchdog webui_restart restart_min"` 只命中 `SK-DSH-Watchdog` → `dsh_watchdog_silent.vbs` → `dsh_watchdog.ps1`；`D:\VCP` 脚本与 `VCPToolBox` 配置中无对这三个文件的路径引用。移动后 SHA-256 一致。需要时原样移回即可。
  **未动**：`dsh_watchdog.ps1`、`dsh_watchdog_v263.ps1.bak-20261208`、所有 `.vbs`。
- **DailyNote 服务端盖章**：`D:\VCP\VCPToolBox\Plugin\DailyNote\dailynote.js` 的 `create` 在正文前插入第 2 行
  `[^ 落盘 <yyyy-MM-dd HH:mm:ss>（服务端盖章，文件名为准）]`（与文件名里的 `HH_mm_ss` 取自同一时刻）；
  改前备份 `dailynote.js.bak-20261208`。插件不写索引文件，`update` 不盖章。`DailyNoteWrite` / `DailyNoteManager` 是独立插件，未改。
- 新增 `ledger_append.ps1`、`daily_reconcile.ps1`，登记计划任务 `SK-Ops-DailyReconcile`。
- **灯塔 v2.7.0 生效**：2026-12-09 00:39:21 起由新实例运行（见 §6 第 4 条）。
- **`D:\VCP\DSH\tools\dsh_answer.mjs` 修复**：该文件自 2026-11-23 18:11 起第 19 行被一次正则回填写坏
  （`const TOK = process.env.$<token>'`，字符串未闭合，`node --check` 报 SyntaxError），期间脚本根本无法加载。
  已恢复为文件自身 L13 注释的形态 `process.env.DSH_WEB_TOKEN || '<当前默认 token>'`，`node --check` 通过；
  改前备份 `dsh_answer.mjs.bak-20261209`。token 每次宿主重启都会轮换：切换到 pm2 时由 `dsh_pm2_handover.ps1` 自动回填；
  **手动 `pm2 restart dsh-web`（或任何手动重启宿主）之后运行 `dsh_answer_token_sync.ps1`**（先 `-DryRun` 看一眼；它自动挑最新的 web 日志、备份、回填、`node --check`，不通过就回滚）：
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\dsh_answer_token_sync.ps1 -DryRun
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\dsh_answer_token_sync.ps1
  ```
  退出码：`0` 已最新或已同步；`2` 写入后 `node --check` 失败（已回滚）；`3` 日志里没找到 token 或 L19 形态变了（没写任何东西）。
- **DSH 宿主切到 pm2 `dsh-web`**：见 §4；过程日志 `handover_result.txt`。`pm2 save` 会把各应用 env（含 API Key）写进 `C:\Users\syc\.pm2\dump.pm2`，
  与 `config.env` 同属本机明文凭据文件，同等对待。切换前用 `dsh_pm2_handover.selftest.ps1` 做了不停车演练，
  借此发现并修掉交接脚本里一个真 bug：信标那行是 JSON 模板，`-f` 会把 `{ }` 当占位符，必须写成 `{{ }}`，否则交接信标永远写不进 `dsh_watchdog.beacon`（被 try/catch 吞掉，无感知）。
  pm2 fork 模式对 DSH 的 ESM 入口已核实可用：pm2 的 `ProcessContainerFork.js` 对 `"type":"module"` 的包走 `import()`，argv 为 `[node, ProcessContainerFork.js, web, --no-open]`，commander 解析不受影响。
- **PowerShellExecutor 重写（两处插件目录；最终态：内核 `psExecutorCore.js` v1.4.1 + 封装 3.0.1 / 3.0.0）**——漂泊者明确指示的一次性变更（2026-12-09 01:15 起迭代到 12-10 00:41，不做过渡版，直接做成最终版）：
  - **现在谁在跑哪份代码**：主 API 6005 是 pm2 的 `server`（`VCPToolBox\server.js`），不是 `adminServer`（它只监听 6006，未命中的 `/admin_api` 才反代到 6005）。
    `Plugin.js` L461 只保留分布式插件 → 线上每次 `PowerShellExecutor` 调用都走 `webSocketServer.executeDistributedTool` → **目录 B**（`VCPChat\VCPDistributedServer\Plugin\PowerShellExecutor\`），
    也就是在 VCPChat（pm2 `my-electron-app`）进程内执行。**目录 A**（`VCPToolBox\Plugin\PowerShellExecutor\`，stdio 子进程封装）目前只在我的测试夹具里跑过，线上没有走到它。
  - 架构：执行逻辑全部在**共享内核 `psExecutorCore.js` v1.4.1（两个目录字节一致，105,525 B，SHA-256 `8A8CA8B3…D952C`）**；
    目录 A 的封装 `PowerShellExecutor.js` 是 **3.0.1**（薄 stdio：收全一行合法 JSON 即执行，空闲 15 s 兜底，60 s 没收到请求报错退出，退出码恒为 0）；
    目录 B 的封装是 **3.0.0**（`hybridservice`：保留 `processToolCall` / `cleanup`、`AdminConfirm.py` 的 UAC 提权、GUI 推送通道；参数不是对象时返回错误结果而不是抛异常）。
  - 执行模型：**无状态一次性进程** `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File <插件>\tmp\script\<uuid>.ps1`
    （命令以 UTF-8 Base64 还原后 `Invoke-Expression`，不经过命令行；**不用 `-EncodedCommand`**——PS 5.1 下 stderr 带 CLIXML，且有 32K 长度上限）。脚本用完即删，残留 1 小时清一次。
    执行前先做 **AST 语法检查**（语法错 → 不执行，`status:'syntax'`，逐条报出行列与片段）；`command1..N` / `commands[]` 在同一进程顺序执行。
    **错误即数据**：`status ∈ success | error | timeout | syntax | rejected | background`，全部作为正常结果返回；
    `status:'error'` 当且仅当「进程退出码非 0」或「有错误记录真的报到 stderr」——被命令自己压掉的（`-ErrorAction SilentlyContinue` / `2>$null` / 自己 try/catch）只计数到 `suppressedErrorCount`，不算失败；
    数量核对不上时明确写「未知」（`errorCount: null`），不靠字段缺失来表达。
  - 输出：stderr 里的脚本内部临时路径洗成中性的 `script.ps1`；`stdoutBytes` 只算命令输出；单流 256 KiB 上限，超出落盘 spill（`tmp\spill\`，保留 24 小时，头尾各 16 KiB 随结果带回）；
    进程退出后再等 2 s 收尾；结构化日志 `tmp\ps_executor.jsonl`（超 5 MB 轮转）。
  - 超时：默认 570 s、上限 600 s，超时 `taskkill /T /F` 结束整棵进程树。
  - 安全：完全由配置驱动（`FORBIDDEN_COMMANDS` / `AUTH_REQUIRED_COMMANDS`，两处目前都为空），命令名按「书写名 + 别名解析名」匹配，禁止优先于授权；
    动态执行形态（`Invoke-Expression` / `Start-Process` / `cmd` 等 12 种）一律要求授权；密码与解密后的授权码**不进入子进程环境变量**（子进程 env 走白名单）；授权失败的原因如实写（「进程里没有授权码」与「有但对不上」分开说）。
  - 后台任务：`background:true` 时另起一个脱离父进程的 node 陪跑进程（PS 5.1 需要控制台，隐藏控制台会随一次性封装进程一起死——这是旧版后台任务「假成功」的根因），
    用 `taskId` + `action=status|read|kill` 管理；活性靠命名管道握手，kill 只在「管道里的 pid == 当时拉起的陪跑进程 pid」时才动手；登记表 `tmp\bg\tasks.json` 写不进去就不启动；最多留 200 条，跑完的任务连日志保留 7 天。
  - 改前备份（都在各自目录，形如 `<文件名>.bak-<标记>`）：`-20261208`（重写前原版）、`-20261209` / `-1225`（v3.0.0 / 内核 1.1.0）、内核 `-1840`（1.3.0）/ `-1935` / `-2040` / `-v140`（1.4.0）、封装 `-v300`、测试 `-final` / `-v140` / `-20261210`。
    两处 `config.env`、`AdminConfirm.py`、`test_security_check.js`、`gui\` 未动。
  - 测试（12-10 00:33–00:41 最终回归，计数从输出里解析）：`test_core.js` 55/55、`test_distributed.js` 20/20、stdin 契约探针 4/4、端到端 start 11/11 + check 6/6（后台任务约 40 s 自然退出码 0、8 个心跳；kill → `killed=true`）。
  - **线上真实路径验证**（直接 `POST http://127.0.0.1:6005/v1/human/tool`，经 `server.js` → 分布式通道 → VCPChat 进程内执行）：
    前台 5 次 HTTP 200（node ×3、PS 5.1 `Invoke-WebRequest` ×2；抓包核对过线上字节，`tool_name:` 后面是 `「始」`），结果 `status=success`；
    后台 `e2e-prod-1/2/3` 的 start / status / read / kill 全部 200，任务真的跑到退出码 0，kill 运行中的任务后 pid 消失；测试条目已从登记表清掉。
    **更正**：12-09 23:5x 我报过「PS 客户端偶发 400 / 服务端异常」，那是我测试夹具把分隔符写错（`「始…末」` 少了两个字符）造成的，服务端没有问题，该说法撤回。
    **注意**：这几次线上验证跑到的是 VCPChat 启动时（12-09 01:10:24）就已加载进内存的**早期内核**（证据：登记表条目没有 `uuid` 字段、后台日志没有 `[VCP bg:<uuid>]` 行），只证明了请求链路和后台任务生命周期；
    最终代码在进程内可用的证据是 `test_distributed.js` 20/20（磁盘上的最终版要等 VCPChat 重启，见 §6 第 6 条）。
  - **测试断言修正说明**（原则：只在「用例本身按旧语义写错」或「语义 / 输出格式被有意改进」时改断言，逐条公开；没有任何一条是为了掩盖内核缺陷。
    对照基线 `test_core.js.bak-20261209-1935` 是现存最接近 1.2.0 时代的测试文本，不是精确的改前文本）：
    - 18a：旧断言要求 stderr 以裸 `BOOM-ERR` 开头；PS 5.1 `-File` 下该行实际带 `script :` 前缀，内核把临时脚本名洗成 `script.ps1` → 改为要求以 `script.ps1 : BOOM-ERR` 开头且不泄露内部路径。判定结论没变，要求更严。
    - 18c：旧断言用「字段不存在」当作「没有错误」（等于没检查）→ 改为显式 `errorCount=0`，并要求报出 `suppressedErrorCount=1`。
    - 18d：**内核语义有意变更**（不是用例写错）：命令自己 try/catch 处理掉、用户根本看不到的错误不再算失败（旧断言要求 `status=error`）→ 现在 `status=success`，但仍在 `suppressedErrorCount` 里如实披露。
    - 18g：旧断言只要求「第 2 条命令的错误出现在前 6 条样本里」→ 现在 301 条错误记录按同类归并列满 60 组、按时间顺序、核对数量，并明说「有 241 条无法逐条核对」。
    - 18h：旧断言用 `errorCount` 字段不存在表达「数量未知」→ 改为显式 `errorCount === null`，并要求说明「数量未知，按出错处理」。
    - 20：旧断言假设 `$PSCommandPath` 等于临时脚本路径——用例本身写错：命令是 `Invoke-Expression` 执行的，`$PSCommandPath` / `$PSScriptRoot` 实测为空 → 改为断言两者都为空。内核行为没变。
    - 21：旧断言要求后台读回结果里有独立的 `--- stderr ---` 段——用例写错了事实：后台日志单文件同时收两个流，读回只有一个 stdout 段 → 按实际输出改。
    - `test_distributed.js` 没有改过任何断言。
- **pm2 全量重启（2026-12-09 01:09:44–01:09:49，不是本会话做的，操作者未查明）**：4 个应用全部重启，`adminserver` / `server` / `shorekeeper` / `my-electron-app` 的进程都是 01:10:24 起的
  （`adminserver` 24308、`server` 23956、`shorekeeper` 21796、VCPChat 6660）。两个后果：① 正在生成的守岸人回复被打断，话题历史尾部停在一条 `role:user` 上 → 之后所有 `/api/send` 都 502（见下一条）；
  ② VCPChat 在 01:10:24 加载的是当时的早期内核，之后的内核修复它都没吃到（见 §6 第 6 条）。
- **守岸人桥全天中断与修复**：现象——`dsh_watchdog.log` 从 12-09 01:23:49 起全是 `QUEUED_FAIL` / 502，到 23:50 累计 484 次失败、`posted=0`（12-08 20:38:51 之后没有一次成功投递），DSH 的通知（含 3990312d 的产出落定、SESSION_IDLE）当天都没送到。
  根因不是凭据：`ShorekeeperWeb\server.js` 的 `handleSend`（L232）在「历史最后一条是 `role:user`」时直接抛错 → 502，而 01:09:46 的 pm2 stop 把历史停在了这个状态。
  处理：12-09 约 23:45:34 调 `POST http://100.102.28.66:7777/api/regenerate`（没有往 `/api/send` 发任何测试文本）→ 200、耗时 432 s，**在漂泊者的守岸人话题里真实生成了一条回复**（历史 #68，23:52:46，`finishReason=completed`），卡住的状态随之解除。
  之后：watchdog 把排队的那条 3990312d 通知补投，4 次 429（regenerate 期间 shorekeeper `busy`）后于 23:53:45 进入话题历史（#69），但 watchdog 客户端 60 s 超时（`POST_TIMEOUT_CONFIRMED_IN_HISTORY`）；回复 #70 于 00:03:45 落地（`finishReason=timeout`，即被截断）。
  12-10 02:04:06 的 SESSION_IDLE 通知同样进了历史（#71），回复 #72 于 02:10:40 落地（`completed`）。
  现状：历史尾部是 `role:assistant`、`GET /` 200、队列为空。**至今没有一次不超时的干净 `POSTED:`**（见 §6 第 8 条）。
- **灯塔脚本丢 BOM → 铃里的中文全是乱码（已修）**：`dsh_watchdog.ps1` 在 12-09 01:22:48 被别的工具 / 会话重新保存过——UTF-8 BOM 被去掉、行尾变成 CRLF（文件头仍是 v2.7.0；不是本会话改的，谁改的未查明）。
  PS 5.1 对无 BOM 文件按 GBK 解析，所以 11:39:32 之后启动的实例里所有中文字面量都是乱码：12-09 12:06:04 到 23:54:46 之间日志里 24 行带 `[zh]` 的铃文全是乱码（守岸人在 00:03 的回复里自己也指出了这一点）。
  12-10 01:58 处理：先把原文件按字节备份成 `dsh_watchdog.ps1.bak-20261210-nobom`，再只在文件头补回 `EF BB BF` 三个字节（其余 43,682 字节逐一比对未变，CRLF 行尾没动），用 PS 5.1 引擎解析器复核铃文字面量恢复正常，`-SelfTest` 通过（`SELFTEST_OK` 11 个区段）。
  02:04:04 做了一次**有计划的干净轮换**：停掉旧实例 21304（队列与在途均为空，无丢失），在日志里写一行 `HANDOVER retiring - manual planned restart`，删锁，用计划任务 `SK-DSH-Watchdog` 拉起新实例 **27276**（`birth bell silent (clean rotation)`，没有误报 UNCLEAN）。
  新实例 02:04:06 发出的 SESSION_IDLE 铃文中文正常（信标与日志可查）。副作用：新实例的状态从零开始，把「654809ae 已闲置 17 小时」这条真话又报了一次（即上面的 #71）。
- **自伤事故（2026-12-10 06:25:53，本会话造成，已如实报告漂泊者）**：清理取证脚本时定义了一个名叫 `Rd` 的辅助函数（想用它读文件），而 `rd` 是 PowerShell 内置别名（= `Remove-Item`），别名的优先级高于函数——于是每一句 `Rd <路径>` 都变成了删除。共误删 5 个文件：
  ① `D:\VCP\dsh_watchdog.ps1` → 06:31:53 按字节恢复（43,685 B，SHA-256 与原件一致）；
  ② `D:\VCP\DSH\tools\dsh_answer.mjs` → 07:38 用 12-09 的改前备份重建（见下一条）；
  ③ `D:\VCP\DSH\web_pm2_out.txt`（含当前宿主 token）→ 无法恢复，下次 `dsh-web` 重启时自动重建；
  ④ `C:\Users\syc\.pm2\pm2.log` → 无法恢复，下次 pm2 守护进程重启时重建（12-10 06:17:33 全量重启的操作者线索随之丢失）；
  ⑤ `D:\VCP\VCPChat\AppData\UserData\_Agent_…\topics\topic_1796628160174\history.json`（守岸人话题，75 条）→ **无法恢复**：D 盘是开了 TRIM 的 NVMe，释放的簇读出来全 0，也没有卷影副本。
  **更正**：记录册 06:59:46 那条写的「watchdog 停了 06:25–06:31」不对——进程 27276（02:04:05 启动）一直在跑，缺的只是磁盘上的脚本文件；风险是那 6 分钟里若发生轮换 / 计划任务重拉会起不来，并没有真的停摆。
- **收尾（2026-12-10 07:33–07:4x，漂泊者指示「打扫战场」）**：
  - 删除 `C:\Users\syc\AppData\Local\Temp\dsh_recover_20261210\`（取证临时目录：全 0 的假「恢复件」、分析脚本与结果）；
  - 删除 `D:\VCP\dsh_watchdog.ps1.bak-20261210-nobom`（删前复核：除少 3 字节 BOM 外与现脚本逐字节相同，是个只会把乱码问题带回来的备份）；
  - `D:\VCP\dsh_watchdog.selftest.log` 移入 `ops\evidence_20261210\`；`D:\VCP\watchdog_lost.log`（丢钟清单，审计报告建议 #3 的落地处）原地保留；
  - 重建 `D:\VCP\DSH\tools\dsh_answer.mjs`：L19 = `const TOK = process.env.DSH_WEB_TOKEN || 'PENDING-RUN-dsh_answer_token_sync';`（占位串，不是 token；文件里没有任何 token），`node --check` 通过，`dsh_answer_token_sync.ps1 -DryRun` 对它演练通过（占位串可被正常回填）。
    **现在直接跑它只会得到 `NO_COOKIE_ABORT`**，要等下次宿主重启后跑一次同步脚本（命令见本节「`dsh_answer.mjs` 修复」一条）。
  - 没动的：两处插件目录的 `*.bak-*`、`README.md.bak-*`、`ops\evidence_20261210\`、DSH 自己的临时目录（`%TEMP%\dsh-acl-skill-*`、`dsh-spill-*`、`dsh-subprocess-*`）、`D:\VCP\DSH\tools\answer_*.txt`（12-05 的旧测试输出，不是本会话的）、Boss 直聘的 Chrome（pid 21892 / CDP 9222）。
- **灯塔 v2.7.1：Kali 铃改为「有 Kali 任务在册 且 Kali 失联」才响（2026-12-10 20:04；漂泊者 13:43 指示「kali 虚拟机 ping 不通且 8501 端口关闭这个仅在有 kali 上要做的任务时也 ping 不通才提醒守岸人」）**：
  - 改法：`watchdog_kali_gate_apply.ps1`（先演练、后 `-Apply`）——按行锚点改，不经命令行手敲中文；两条铃文（`KALI_DOWN`（含中文）/ `KALI_BACK`）原样借用、逐字节未变；版本号 v2.7.0 → v2.7.1（文件头、`$VERSION`、UNCLEAN 铃文、出生日志的 `+kali(task-gated)`）。
  - 新逻辑（第 7 区段，仍内联在循环作用域，见脚本头「section wrapper」处的说明）：新增 `Test-KaliNeeded`，满足其一即算「任务在册」：① 旗标文件 `D:\VCP\kali_task.flag`（`$KALI_FLAG`）存在且最后写入时间在 `$KALI_FLAG_HOURS`（24）小时内；② `$KALI_NEED_HOURS`（默认 0 = 关）> 0 时，N 小时内改过的会话 projcache 里出现 `kali` 或 Kali IP 也算。
    ping 与 8501 **都**不通、且任务在册 → 发 `KALI_DOWN`；此后 Kali 恢复可达 → 发 `KALI_BACK`；其余起落（包括没有任务时的失联 / 恢复）只记日志。出生后第一次探测仍然静默。
    日志行多了 `kaliTask=True/False (flag|flag-stale|mention <会话前 8 位>|none)`，能看出闸门为什么开 / 关。
  - 为什么默认只认旗标、不靠关键词：仅 12-10 当天本审计会话的 projcache 里就有 4 处 `kali`、3 处 Kali IP——全是「讨论 Kali」而不是「要用 Kali」，按关键词判会在 Kali 常年关机的情况下反复误报。所以约定：**谁接下 / 派出需要在 Kali 上做的任务，谁建旗标；做完删**。DSH 会话照此执行（已写入 §7）；守岸人侧要在它的 SOP 里加一行（未改，待漂泊者定）。
  - 验证：改后文件 46,574 B、UTF-8 带 BOM、CRLF ×856（无混用）、PS 5.1 引擎 `Parser::ParseFile` 0 错误；`-SelfTest` 通过（`SELFTEST_OK` 9 个区段，其中 `KALI_DOWN (startup, no bell): ping=False tcp8501=False kaliTask=False (none)`），日志存 `evidence_20261210\dsh_watchdog.selftest-v271.log`。原件备份 `D:\VCP\dsh_watchdog.ps1.bak-20261210-v270`（43,685 B，SHA-256 `9269D1A5…CCD5C4C`）；新件 SHA-256 `60B69894…`。
  - **生效时机**：当时没有重启运行中的实例（PID 26136，13:04:27 干净轮换上岗，跑的是启动时解析好的 v2.7.0）。它已于 **12-11 00:04:52 干净轮换**成 PID 24700，新实例加载 v2.7.1，心跳文件里 `version` = `v2.7.1`（已确认）。
  - 同一时段取证（20:06）：13:04:27 之后 502 ×218、`POSTED` 0 条、过期 6 条（审计会话 turn #13 / #15 / #16，另一会话 `4b1d12a2` turn #130 / #132 / #133），`watchdog_lost.log` 当天累计 15 条。Kali 闸门修的是「什么时候不该响」，修不了「响了送不到」。
  - **更正（12-11 复查日志）**：当时写的「自 12-10 12:05 起每次投递都 502」起止都不准。第一次 502 在 **12-10 07:32:44**；根因是守岸人话题 `topic_1796628160174\history.json` 在 06:25:53 的 DSH 审计事故里被删，`/api/send` 第一道闸「当前话题日志不可读」直接抛错。**07:32–22:05 的铃全部丢失**，是那次误删的连带后果。22 点前后把桥的话题切到漂泊者当时在看的 `topic_1796858701904` 后恢复两次投递，23:08 起因第二个根因又 502——两者的修法见下面两条。
- **ShorekeeperWeb v0.3.7：守岸人桥 502 的两个根因 + 灯塔铃跟随 VCPChat 当前话题（2026-12-11 00:18:33 上线；漂泊者 12-10 21:09「可以看看怎么修502，之前的灯塔都可以发成功」、22:11「我要让灯塔每次都投递到我现在vcp端在看的对话就行」）**：
  - 根因一（07:32–22:05）：话题日志缺失，`/api/send` 直接抛错。v0.3.7：缺日志 → 建目录 + 空日志续用（stderr 记一行 `话题日志缺失，按空日志续用`）。
  - 根因二（23:08 之后）：12-10 22:41:32 的铃写入后回复没有落地（原因未明），历史尾部停在 `user`，第二道闸「检测到未完成的生成」拒绝续写，审计会话 turn #137 的铃 23:41:08 过期。
  - 改法（沙箱副本 `evidence_20261210\sktest\` 先测后换，31 项回归全过）：**灯塔铃**（铃文以 `[DSH-WATCH]` 开头，或带 `x-sk-follow: 1` / `?follow=1`）且开了跟随时，尾部 `user` 已超过 5 分钟就视为卡死、直接续写；生成失败写一条 `finishReason:'error'` 的占位回复（不再把尾部留在 `user`；同文重试不重复写 `user` 消息）。`/api/send` 成功返回 200 `{ok, topic, follow}`，失败返回 502 `{ok:false, error, topic}`。非灯塔请求、或 `user` 尾不满 5 分钟时，行为与原来相同。
  - 跟随：`isLighthouseReq` 命中时读 `VCPChat\AppData\settings.json` 的 `lastOpenItemId / lastOpenTopicId`——当前就在守岸人这个智能体里 = 精确跟到漂泊者选中的话题；当前开的是别的智能体 = 退回「最近有活动的守岸人话题」。这两个标记只在漂泊者于 VCPChat 里点选话题时变化。开关 `skweb.config.json` 的 `followVcpTopic`（改回 `false` 后 `pm2 restart shorekeeper`）。
  - 上线：`pm2 restart shorekeeper`（12-11 00:18:33，新 pid 9912；只闪断约 1 秒，00:18:52 有一条 502 落在交接窗口，不是新版的问题）。线上确认：00:18:52 的 SESSION_IDLE 铃、00:22:30 的审计会话 turn #138 铃都进了话题并各有回复（00:22:03、00:23:55 落地）。旧版备份 `server.js.bak-20261211-v036`，配置备份 `skweb.config.json.bak-20261211`。
  - 没做的：`/api/send` 仍是同步生成（请求要挂到回复落地），见 §6 第 8 条。
- **灯塔 v2.7.2：`ConfirmInHistory` 改为整条铃文比对（2026-12-11 00:41 写盘）**：
  - 缺陷（v2.7.1 及更早一直有）：投递遇到 429 或 60 秒超时后，靠「话题历史里有没有这条铃」判断是否已送达，但只比对铃文**前 30 个字符**。同一会话的兄弟铃前 30 字符完全相同（`[DSH-WATCH] session <id> turn #…`），于是 12-11 00:23 的 #139、#140 被判成「已在历史里」，记 `POST_429_CONFIRMED_IN_HISTORY`、计入 `posted` 后丢掉——话题里实际只有 #138。心跳里的 `posted` 因此会多计。`sktest\confirm_probe.ps1` 对真实日志 + 历史的只读核对：#138 两种规则都命中；#139 / #140 旧规则命中、整条比对 0 命中。
  - 改法：`watchdog_confirm_fix_apply.ps1`（同 v2.7.1 改刀脚本的路数：默认演练，`-Apply` 才备份 + 原子替换，不碰运行中的实例）。K1 `$probe = $t`（整条比对）；K2 投递失败时在 `HTTP <code>` 后面附最多 160 字符的响应体（以后一眼能看出 502 是哪道闸）。版本号 v2.7.1 → v2.7.2（文件头、`$VERSION`、UNCLEAN 铃文）。
  - 验证：`wd272\wd272_selftest.ps1` 18 项全过——从改后文件里原样取出函数和语句来执行：旧规则复现误判、新规则对兄弟铃判「未送达」、缺文件判「未送达」、响应体截断 / 折行 / 空内容；改后文件自带 `-SelfTest` 通过（`SELFTEST_OK` 11 个区段，输出存 `evidence_20261210\wd272\selftest-v272.out.txt`）；47,511 B、UTF-8 带 BOM、CRLF ×863、PS 5.1 解析 0 错误，线上文件与测过的副本 SHA-256 一致（`0A5D016E…`）。原件备份 `D:\VCP\dsh_watchdog.ps1.bak-20261211-v271`（46,574 B，`60B69894…`）。
  - **生效时机**：没有重启运行中的实例（PID 24700，跑 v2.7.1）。约 **12-11 11:04** 到点轮换后新实例加载 v2.7.2，心跳 `version` = `v2.7.2` 即为已切换。在那之前，服务器忙碌时排队里的同批兄弟铃仍可能被误判丢弃。
- **灯塔 v2.7.4：定时任务产出的落地铃静音（2026-12-12 02:36 写盘；漂泊者 12-12 00:25「抽奖这些定时任务落地就不用提醒vcp了吧」）**：
  - 背景：每个会话一轮产出落地都会发 `TURN_LANDED` 铃（12-09 → 12-12 共 48 条落地铃，其中 12-11 一天 14 条有 12 条是抽奖会话里 oracle / 晨扫 / EOD 这些定时任务的产出）。铃发给守岸人只是让它再去「收割 / 验收」一遍报告，而这些报告漂泊者自己会看；它们还跟真正要紧的铃抢同一个投递队列（12-11 落地铃的投递记录：`QUEUED_429` 38 次、`POST_TIMEOUT_CONFIRMED_IN_HISTORY` 7 次，`POSTED` 只有 5 次）。
  - 改法：落地前先过新函数 `Test-SchedQuiet`——**只读** `DSH\home\storages\schedule.json` 与会话 projcache，三个条件全满足才静音。① 同一会话在落地前有标题匹配 `$SCHED_QUIET_RE`（`oracle|开奖|抽奖|晨扫|EOD`，不分大小写）的定时任务投递，一般回溯 `$SCHED_QUIET_MIN`（60）分钟；标题另匹配 `$SCHED_QUIET_LONG_RE`（`晨扫`）的放宽到 `$SCHED_QUIET_LONG_MIN`（300）分钟——晨扫是多步任务，实测落地要 38 / 44 分钟，12-11 那次拖到约 256 分钟，统一窗口盖不住；② 自这条投递起同一会话没有别的标题不匹配的任务投递；③ 最近一次静音投递之后没有真人提问（projcache `lastPromptAt`）。静音 = 只记一行日志 `TURN_LANDED_QUIET` + 心跳 `stats.quiet` 计数，不发铃。
  - 没动的：Boss 直聘每日海投（标题不匹配）照旧响；`TOOL_STUCK` / `HUMAN QUESTION` / `SESSION_IDLE` / `KALI_*` 等其它铃照旧；没改 `schedule.json`、projcache；没有加「立即重载 / 交接」开关。顺带加了一条出生自检：文件丢了 UTF-8 BOM 时记 `WARNING_NO_BOM`。
  - 验证：`watchdog_sched_quiet_test.ps1` **34 项全过**——199 条真实投递逐条回放，与独立重写的同一规则 0 处不一致；27 个边界 / 故障用例（窗口两端、长回溯 256 / 301 分钟、投递后有人提问、窗口内混入不匹配的任务、别的会话、时间戳在未来、大小写、任务从没投递过、schedule 缺失 / 为空 / 损坏、正则为空、窗口为 0 等）；沙箱里用改后文件跑主循环（静音会话只记 `TURN_LANDED_QUIET` 且无铃、非静音会话照常走到投递、心跳 `stats.quiet=1`）；改后文件整文件 `-SelfTest` 通过；与 v2.7.3 的差异只有删 7 行、加 93 行，投递路径 / 桥 / 各阈值 / dead-man 开关未动。回溯审计：48 条落地铃里 42 条可审计，按新规则 **17 条本应静音 / 25 条仍会响**（12-09：8 条全响；12-10：18 条里 3 条静音；12-11：14 条里 12 条静音；12-12：2 条全静音）。文件 57,144 B、UTF-8 带 BOM、CRLF ×968、PS 5.1 解析 0 错误，线上文件与测过的副本 SHA-256 一致（`B0CE4A23…`）。原件备份 `D:\VCP\dsh_watchdog.ps1.bak-20261212-v273`（49,503 B，`B4777037…`）。
  - 过程：01:56 先上了统一 60 分钟窗口的首版（`1F62396A…`，回溯 = 16 静音 / 26 响）；对不上 12-11 那次 256 分钟的晨扫，02:36 换成按标题放宽回溯的终版。两次都经 `watchdog_sched_quiet_apply.ps1`（先演练后 `-Apply`）写盘，首版副本留在 `sandbox\wd274\dsh_watchdog.ps1.first-build-0156`。记录册 12-12 02:42:47 落账。
  - **生效时机**：没有重启运行中的实例（PID 6452，跑 v2.7.3）。约 **12-12 09:05** 到点轮换后新实例加载 v2.7.4，心跳 `version` = `v2.7.4` 即为已切换。在那之前落地的还会照旧响——包括当天 08:00 的晨扫（通常约 08:40 落地）。
  - 调参 / 回滚：只动四个旋钮 `$SCHED_QUIET_RE` / `$SCHED_QUIET_MIN` / `$SCHED_QUIET_LONG_RE` / `$SCHED_QUIET_LONG_MIN`，下一次轮换生效。回滚 = 把 `.bak-20261212-v273` 原样拷回 `dsh_watchdog.ps1`（同样等轮换生效；不要为此重启实例——强杀会触发 UNCLEAN 出生铃）。
  - 副作用 / 边界：守岸人不会再被这些产出自动唤起去收割 / 验收，报告要自己看会话；真人派发的 turn 若恰好在该静音投递之后、回溯窗口内落地，也会被当成任务产出一起静音（晨扫的窗口有 5 小时）——需要守岸人看的，等落地后再 @ 它。回溯审计偏保守（只能用每个会话「现在」的最近一次真人提问时间），实际静音的会比 17 条多。
  - 另：v2.7.3（12-11 09:20:43 写盘）不是本审计会话改的——approval=never 会话的 30 分钟卡死铃改发 `TOOL_STUCK`、调用链推进即重置 30 分钟窗口（`APPROVAL_RESET`）；改刀者未核实，改前的 v2.7.2 原件在 `dsh_watchdog.ps1.bak-20261211-pre-v2.7.3`。

- **灯塔 v2.7.5：SESSION_IDLE 只在真卡死 / 真等输入时响（2026-12-14 06:11 写盘；漂泊者「任务结束或者没任务的会话为什么会触发静默提示，让dsh去处理一下」，守岸人派单 `DSH\sk_task_s95.txt`）**：
  - 背景：`SESSION_IDLE` 只看 projcache 的修改时间，收工后的安静与卡死的安静分不开。日班会话 654809ae（每天 08:00–08:20 干活）每晚 12 小时首阈响一次，之后每次 11 小时轮换的新实例又重报一次（实测 12 h / 17 h / 22 h），次日早上开工再响一次 `SESSION_ACTIVE`——每天 3 次良性铃；12-10 起守岸人六次排查全是夜歇。判别信号现成：真卡死 / 真等输入的会话在 projcache `record.rows[0]` 上会残留 `pendingCalls`（瞬态属性，清空时整个属性被移除——**只能按 `PSObject.Properties` 判存在性，不能判值**）、`openStep`（非 null）或 `userQuestions.active` 非空；收工会话三项全缺席。
  - 改法：新增函数 `Get-IdleBlock`（只读会话 projcache）→ 第 6 节（session dead-man switch）判定重写：闲置满 `$IDLE_HOURS`（12）且 **blocked**（任一信号成立，且 projcache 文件静止满 `$IDLE_LIVE_MIN` = 15 分钟——正在写入 = 在干活）→ 照旧发 `SESSION_IDLE`，日志 / 铃文追加 `blocked(原因)`；`pendingCalls` 带审批原因的仍归 `APPROVAL_STUCK_BELL`，没动。**clean**（三项全缺席）→ 只记一行 `SESSION_IDLE_QUIET`，不响、不占铃号；闲置满 `$IDLE_CLEAN_HOURS` = 48 小时发一条 info 级日报 `SESSION_IDLE_CLEAN`（每个静默期只一次）。干净轮换后的新实例不再重报（`SESSION_IDLE_INHERIT`，继承前任的判定，不做出生重报）；一个静默期内铃 / 静音 / 日报各只一次；`SESSION_ACTIVE` 只在真响过 idle 铃后才发，否则只记日志。读不到记录 / 异常 → 按 v2.7.4 旧逻辑响铃（fail-open）；没有活动时钟的会话照 v2.7.4 跳过。
  - 没动的：v2.7.4 的 `Test-SchedQuiet` 与落地铃路径、`APPROVAL_STUCK_BELL`、UQ、Kali 铃、投递 / 桥、各阈值、轮换 / 出生钟机制——AST 逐函数比对，除 `Get-BellMeta` 新增一条「`SESSION_IDLE_CLEAN` = info」分支外其余 32 个函数逐字节相同；第 6 节之外只动了文件头注释、changelog、`$VERSION`、两个新旋钮、UNCLEAN 出生铃里的版本字样。
  - 验证：`watchdog_idle_test.ps1` **89 项全过**——按 AST 取出候选文件里的函数实跑三信号判别（在途 / 审批门 / 打开步骤 / 待答提问 / 读不到记录 / mtime 宽限）；沙箱里用改后文件跑第 6 节主循环（blocked 响铃、clean 只记日志、48 h 日报、干净轮换继承不重报、真响过 idle 铃才有 `SESSION_ACTIVE`）；与线上 v2.7.4 的逐行差异只有删 14 行 / 加 139 行；真实 projcache 回放：v2.7.4 会发 2 条铃、v2.7.5 发 0 条；改后文件 `-SelfTest` 通过（对真实 654809ae 判 clean、0 铃）。另把 v2.7.4 的落地静音回归台 `watchdog_sched_quiet_test.ps1` 对着 v2.7.5 候选跑了一遍：行为项全过（221 条投递回放 0 处不一致），只有 7 项写死 `v2.7.4` 版本字样 / 要求 dead-man 一节一字不改的断言按预期不过，旧回归台未改。文件 67,150 B、UTF-8 带 BOM（`EF BB BF 23`）、CRLF ×1093、PS 5.1 解析 0 错误，线上文件与测过的副本 SHA-256 一致（`062B7C5D…`）。原件备份 `D:\VCP\dsh_watchdog.ps1.bak-20261214-pre-v2.7.5`（57,144 B，`B0CE4A23…`）。
  - 过程：沙箱 `sandbox\wd275` 拼装候选 → 回归台 → `watchdog_idle_apply.ps1`（先演练后 `-Apply`）写盘 → 术后三项（ParseFile 0 错 / BOM 四字节 / `-SelfTest` 活体）全绿。记录册 12-14 06:14 落账（循 #17 的「#N 文件 版本 改法 验证 影响 回滚 生效」格式，编号 #18）。
  - **生效时机**：没有重启运行中的实例（PID 31164，跑 v2.7.4）。约 **12-14 16:06** 到点轮换后新实例加载 v2.7.5，心跳 `version` = `v2.7.5` 即为已切换。05:06 那次出生重报已经响过，切换前不会再响；切换后 654809ae 当晚不再响，次日 08:00 开工也只记一行 `SESSION_ACTIVE … (idle was quiet, log only)`。
  - 调参 / 回滚：旋钮 `$IDLE_HOURS`（首阈 12 h）/ `$IDLE_LIVE_MIN`（信号静止宽限 15 分钟）/ `$IDLE_CLEAN_HOURS`（日报间隔 48 h，0 = 永不），下一次轮换生效。回滚 = 把 `.bak-20261214-pre-v2.7.5` 原样拷回 `dsh_watchdog.ps1`（同样等轮换生效；不要为此重启实例——强杀会触发 UNCLEAN 出生铃）。
  - 副作用 / 边界：多出三种日志行 `SESSION_IDLE_QUIET` / `SESSION_IDLE_INHERIT` / `SESSION_ACTIVE … (idle was quiet, log only)`，`SESSION_IDLE:` 行在 `idle=N.Nh` 之后多了 ` blocked(原因)` 后缀（前缀格式不变）；48 小时日报只是 info 级，铃文里写明无需排查。真卡死但 projcache 还在被写的会话（例如后台任务持续写记录）最多晚 `$IDLE_LIVE_MIN` 才响。
  - 另发现（未改，待守岸人定夺，见 §6 第 17 条）：`Get-Gate` 读的是 `row.userQuestions.val.active`，而 projcache ver 7 的实际路径是 `row.userQuestions.val.questions.active`——UQ 钟在 ver 7 下实际失效；本次 `Get-IdleBlock` 读的是 ver 7 的实际路径。
- **2026-12-15 20:20 源码层上 GitHub**（台账 #19）。仓库 `194268/VCP`（私有，`main` = `cdfe094`，131 文件 / 2.5 MB），根目录 `D:\VCP\.git`。
  - 布局：`lighthouse/`（灯塔 v2.7.5 + 本目录 `ops/` 的脚本与 README，`evidence_*` / `sandbox` / `reconcile` / `*.bak-*` 不收）、`dsh-deploy/`、`mcp_gateway/`、`shorekeeper-web/`、`patches/`、`docs/`。
  - `.gitignore` 是**白名单**：先 `/*` 全忽略再 `!/` 放行 7 个目录；任何凭据 / 会话 / 日志 / 个人日记 / 运行数据默认进不来，已对暂存区逐条核对（`config.env` / `.env` / `code.bin` / `token.txt` / `node_modules` / `sessions` / `AppData` 全为 0）。
  - `.gitattributes`：`lighthouse/dsh_watchdog.ps1` 与 `dsh_watchdog_silent.vbs` 标 `-text` 按字节存取——否则 `text eol=crlf` 会在入库时把 CRLF 归一成 LF，SHA-256 就对不上。已做克隆回读：与线上 `062B7C5D…CBD59` 逐字节一致。
  - VCPToolBox / VCPChat **没有**塞进本仓库（上游资源 1.2 GB，自写部分 < 5 MB）：改为 fork（`194268/VCPToolBox`、`194268/VCPChat`，继承上游公开可见），本地改动分别推到 `syc` 分支（`ec85f69` / `0af605f`）；本仓库 `patches/` 另存一份等价 diff。`syc` 提交已剔除 `Plugin/UserAuth/code.bin`、`VCPAsyncResults/`、`file/document/AgentTask/`、各 `*_state.json`。
  - 以后灯塔改版落账后，记得 `git -C D:\VCP add lighthouse/dsh_watchdog.ps1 && git commit && git push`（克隆后用 `Get-FileHash` 对台账里的 SHA-256 即可验真）。

---

## 6. 已知问题 / 待人工决策

1. **`dailynote\守岸人「到此为止发完本条即停…`** 目录不是空的：里面有 1 个日记文件 `2026-11-20-20_29_15.txt`（18,751 B，2026-11-20）。目录名其实是当时误把整段话当 `maid` 参数传进去的产物，文件内容未审。按「仅空目录才删」的规则**保留未动**；若要清理，先把该文件移到 `守岸人` 或 `守岸人的知识` 再删目录。
2. **记录册行尾混用，且文件被整份重写过**。12-08 建档时记录为带 BOM、LF 为主（CRLF 约 92 行 / LF 约 519 行）、第 602 行之前有一处字面量 `` `r`n ``；**12-12 02:42 复测**（此前最后一次他人写入在 12-11 13:56 前后，按末条留痕的时间；不是本审计会话）：CRLF 631 行、LF 4 行，文件头**没有** BOM，字面量 `` `r`n `` 已不在，另有 40 行（散在第 61–630 行之间，每行 1–4 个字符）不是合法 UTF-8——推测是从 CP936 控制台写进去的零星汉字或全角标点，按 UTF-8 读是乱码。`ledger_append.ps1` 不受影响（只看末尾 64 KB、追加合法 UTF-8、复用末行行结束符），12-12 02:42:47 的落账正常。谁重写的、要不要把这 40 行转成 UTF-8、行尾是否统一，都留给人工决定；**不要**为此手工重写记录册（评审第 7 项「账本可信度」）。
3. **关键词判定偏宽**：12-08 的 17 条 pm2 事件全部靠 L#2「重启」（Kali 重启语境）等擦边词判为「已记录」；`web_20261208_err.txt`（734 B，真实报错 `Cannot find module 'D:\VCP\DSH\bin.js'`）靠 `web\d+` 弱匹配判为已记录。规则是按约定写的，报告里都如实标出了命中依据，是否收紧由人工决定。
4. **watchdog 版本与运行实例**：旧实例 PID 25188（v2.6.3）于 2026-12-09 00:35:02 正常退役（`lifetime reached, retiring`），00:39:21 起新实例 PID 2084 运行 **v2.7.0**（切换前 `-SelfTest` 通过）。v2.7.0 的到点自交接此后连续验证两次：11:39:32 → PID 13748，22:39:57 → PID 21304。
   12-10 02:04:05 起是 PID **27276**（因 §5 的 BOM 修复做的一次有计划的手动轮换），13:04:27 到点轮换成 PID **26136**（干净交接、无 UNCLEAN 铃，跑的是 v2.7.0）。磁盘上的脚本 12-10 20:04 起是 v2.7.1（Kali 铃闸门，见 §5），12-11 00:04:52 轮换成 PID **24700**（干净交接，心跳 `version` = `v2.7.1`）；12-11 00:41 起磁盘上是 **v2.7.2**（见 §5），约 12-11 11:04 轮换后才生效——在那之前心跳里 `version` 显示 `v2.7.1` 属正常，不是没切换。`dsh_watchdog.ps1` 必须保持 UTF-8 带 BOM——12-09 01:22:48 它曾被别的工具去掉 BOM（见 §5）；
   谁重存了这个文件、除 BOM / 行尾外是否还改了内容**无法比对**（带 BOM 的 v2.7.0 原件没有留副本），CRLF 行尾对 PS 无害，未动。
    12-11 09:20:43 起磁盘上是 **v2.7.3**（见 §5 末条），22:05:35 到点干净轮换成 PID **6452**（心跳 `version` = `v2.7.3`）；12-12 02:36 起磁盘上是 **v2.7.4**（定时任务产出的落地铃静音，见 §5），约 **12-12 09:05** 轮换后才生效——在那之前心跳里 `version` 显示 `v2.7.3`、当天 08:00 晨扫的落地照旧响铃，都属正常，不是没切换。
    12-14 06:11 起磁盘上是 **v2.7.5**（SESSION_IDLE 只在真卡死 / 真等输入时响，见 §5），运行中的 PID **31164**（12-14 05:06:56 干净轮换上岗，心跳 `version` = `v2.7.4`）约 **12-14 16:06** 到点轮换后才切到 v2.7.5——在那之前心跳里 `version` 显示 `v2.7.4` 属正常，不是没切换。
5. `daily_reconcile.ps1` 的 B 节按**文件修改时间**归属日期，23:50 之后到 24:00 之前的改动会落在次日的报告里。
6. **VCPChat 需重启才会加载新版分布式 PowerShellExecutor**：`VCPChat\VCPDistributedServer\Plugin\PowerShellExecutor\` 是在 VCPChat（pm2 `my-electron-app`，pid 6660，2026-12-09 01:10:24 启动）进程内用普通 `require` 加载的，没有任何热重载。
   12-10 00:47 的线上探针（`e2e-prod-3`）证明它内存里跑的是**启动时那一份早期内核**（登记表条目没有 `uuid` 字段、后台日志没有 `[VCP bg:<uuid>]` 行；具体是哪一版没能按字节认出来），此后的内核修复它都没有。
   最终版（内核 v1.4.1）要等 VCPChat 重启才生效；重启后用一次后台任务即可验证：`tmp\bg\<taskId>.log` 里应出现 `[VCP bg:<uuid>] pid=` 行。
   目录 A（stdio 子进程）每次调用都是新进程，磁盘上的最终版即时生效，但线上目前走不到它。
   **没有代为重启 VCPChat**——会打断正在用的桌面客户端，时机由漂泊者定。
7. **pm2 开机自启未配置**：`pm2 save` 只是保存进程表；机器重启后 pm2 守护进程不会自己回来（Windows 下要另配 `pm2-windows-startup` 或计划任务拉起 + `pm2 resurrect`）。
   现在托管的 5 个应用（含切换后的 `dsh-web`）重启机器后都需人工拉起。留给人工决定。
8. **守岸人桥：`/api/send` 是同步生成，而 watchdog 的 HttpClient 超时是 60 s**。卡死修好之后的两次真实投递（12-09 23:53:45、12-10 02:04:06）走的都是「通知进了话题历史 + 客户端 60 s 超时」这条路径，回复分别在约 10 分钟、6 分钟后落地；
   日志里还没有出现过不超时的 `POSTED:`。功能上消息没丢，但每次都要走超时确认 / 重试，心跳统计里的 `errors.timeout` 会一直涨。12-11 v0.3.7 上线后的两次真实投递（00:18:52 → 回复 00:22:03 落地、00:22:30 → 00:23:55）走的仍是这条路径：回复要 1.5–3 分钟，60 秒超时必到；服务器在生成期间对新的铃回 429，灯塔排队重试。
   要么把 shorekeeper 的 `/api/send` 改成先入队再生成，要么放宽 watchdog 超时——属于改灯塔 / 改 shorekeeper，留给人工决定。
9. **卡死（12-11 起由 ShorekeeperWeb v0.3.7 处理，见 §5）**：起因是任何一次 `/api/send` 在生成中途被打断（pm2 restart、崩溃、关机），历史尾部停在 `role:user`，旧版此后每次投递都 502（12-10 22:41:32 的铃卡住后 23:08 起复发，审计会话 turn #137 的铃 23:41:08 过期），直到有人调 `/api/regenerate`（它会在漂泊者的话题里真实生成一条回复）或手工处理历史。
   根治要改 `ShorekeeperWeb\server.js` L232（把「尾部是 user」当作可续写而不是报错）——**v0.3.7 已改**（见 §5）：灯塔铃（铃文以 `[DSH-WATCH]` 开头，或带 `x-sk-follow: 1` / `?follow=1`）且开了跟随（`skweb.config.json` 的 `followVcpTopic`）时，尾部 `user` 已超过 5 分钟就视为卡死、直接续写；生成失败则写一条 `finishReason:'error'` 的占位回复，不再把尾部留在 `user`。非灯塔请求、或 `user` 尾不满 5 分钟时，行为与原来相同（仍拒绝续写）。回滚：把 `server.js.bak-20261211-v036` 改回 `server.js` 后 `pm2 restart shorekeeper`。
10. **2026-12-09 01:09:44 的 pm2 全量重启不是本会话做的**，操作者未查明；它同时造成了第 9 条的中断和第 6 条的旧内核。VCPChat 里的 `PowerShellExecutor` 是守岸人在真实使用的，重启它之前先打招呼。
11. **后台任务的已知限制**：在带 KILL_ON_JOB_CLOSE 的 job 里起的一次性 shell 中，陪跑进程会随 job 一起被收（DSH 工具 shell、目录 A 的 stdio 子进程属于这种情况）；VCPChat 进程内的线上路径不受影响（`e2e-prod-1/2/3` 的任务都活过了请求结束）。
12. 目录 A 的 stdio 封装（3.0.1）只在测试夹具里验证过（stdin 契约探针 4/4、端到端 11/11 + 6/6），没有线上的真实调用；端到端测试里出现过一次未能复现的异常（第 2 轮），之后多轮全绿。
13. **灯塔脚本 01:22:48 的改动来源不明**（见 §5 与第 4 条）：除 BOM 与行尾外是否还改了内容无从比对。以后任何会话改完 `dsh_watchdog.ps1` 都要确认 BOM 还在——用 `Parser::ParseFile` 看一眼铃文字面量即可，不要凭肉眼。
14. **`dsh_answer.mjs` 的默认 token 现在是占位串**（见 §5 事故与收尾）。下次宿主重启后：`web_pm2_out.txt` 重新生成 → 跑 `dsh_answer_token_sync.ps1`（先 `-DryRun`）。
    注意同步脚本的候选日志里还有更早的 `web26_out.txt`：只要 `web_pm2_out.txt` 不存在，它就会拿那份**旧 token** 当「最新」回填并报 `RESULT: synced`——回填前看一眼 `source log` 那一行是不是当天的 `web_pm2_out.txt`。
15. **本次事故里永久丢失的东西**：守岸人话题 `topic_1796628160174` 的 75 条历史（界面端是否还留着内存副本未核实；漂泊者若确认话题还在，先导出，别重启 VCPChat、别切话题）；`pm2.log`（06:17:33 全量重启的线索）；`web_pm2_out.txt`（当前 token，重启即换新，无需找回）。
    那份历史里有 root 密码明文——密码是否已改，需漂泊者确认。
16. **VCPChat 的 FileWatcher 对任何外部变动都广播**：`VCPChat\main.js` L86–87 对包括 `unlink` 在内的所有事件都 `callback(path)`，L1038–1043 随即通知渲染进程 `history-file-updated`（不带事件类型）。所以外部工具**读都不要读**、更不能写 / 删 `AppData` 下的 `history.json`；查代码时排除 `AppData`、`node_modules`，否则会搜进别人的聊天记录。
17. **灯塔的 UQ（待答提问）钟可能一直是哑的**（12-14 做 v2.7.5 时发现，未改）：`Get-Gate` 读 `row.userQuestions.val.active`，而现有 35 个会话 projcache 全是 ver 7 布局，实际路径是 `row.userQuestions.val.questions.active`——按现写法永远读不到待答提问。红线上「只动 SESSION_IDLE 判定链」，所以本次只记录；要不要修、怎么修由守岸人定。
18. **日班会话的节律白名单没做**：v2.7.5 靠三信号判别已经让 654809ae 收工后不再响，没有另加「08:00–08:20 工作时段」一类的白名单——那类规则对别的会话不通用，而且真卡死时反而会压铃。若以后还有别的良性静默铃，先看它 projcache 上残留的是哪一项信号，再决定是加判别还是调 `$IDLE_CLEAN_HOURS`。

---

## 7. 红线（给所有会话）

- 不直接改 `D:\VCP\修改记录册.txt`，一律走 `ledger_append.ps1`（先 `-DryRun`）。
- 不修改 `D:\VCP\dsh_watchdog*.ps1`、`*.vbs`、`PowerShellExecutor*`、`Plugin.js`、pm2 配置、DSH 宿主；不做任何重启 / 杀进程。
  （`PowerShellExecutor` 的重写（封装 3.0.1 / 3.0.0 + 内核 1.4.1）与灯塔 v2.7.0 是 2026-12-08/09 经漂泊者明确指示的一次性变更；灯塔脚本的 BOM 修复与手动轮换是 2026-12-10 按「都执行修复」的指示做的；灯塔 v2.7.1（Kali 铃加「任务在册」闸门）是 2026-12-10 20:04 按「仅在有 Kali 任务时才提醒」的指示做的；灯塔 v2.7.4（定时任务产出的落地铃静音）是 2026-12-12 按「抽奖这些定时任务落地就不用提醒vcp了吧」的指示做的；灯塔 v2.7.5（SESSION_IDLE 只在真卡死 / 真等输入时响，收工静默不响）是 2026-12-14 按「任务结束或者没任务的会话为什么会触发静默提示，让dsh去处理一下」的指示做的——改法与验证均见 §5。见 §5 与记录册；其它会话不要据此自行改动。）
- 不打印任何 token / 密钥：`D:\VCP\VCPToolBox\config.env` 含 API Key；`web*_out.txt` 首行是带 `?token=` 的 WebUI 地址，引用前必须脱敏；备份文件里的旧 token（如 `DSH\tools\dsh_answer.mjs.bak-20261209` 的 L19）同样不打印。
- 不读写 VCPChat `AppData` 下的任何 `history.json`（见 §6 第 16 条）；代码搜索排除 `AppData`、`node_modules`。
- 删除 / 移动前先核对解析后的绝对路径；拿不准就不动，留给人工。
  **删除只用 `Remove-Item -LiteralPath <核对过的绝对路径>`，一次一个目标；不用通配符，`-Recurse` 只用于已逐项列过内容的目录。**
- **PowerShell 里不要定义短名 / 与内置别名同名的函数**——别名优先级高于函数，`Rd` 被 `rd`（= `Remove-Item`）顶掉就是 §5 事故的根因。常见的雷：`rd` `ri` `rm` `rmdir` `del` `erase` `mv` `mi` `cp` `copy` `cat` `gc` `type` `echo` `write` `sc` `sp` `gp` `h` `r` `kill` `sleep` `cl` `clear`。
  定义前先 `Get-Alias <名字> -ErrorAction SilentlyContinue` 查一下；函数名用「动词-名词」。
- `-match` / `-eq` 不区分大小写：比对哈希、版本号、路径时用 `-cmatch` / `-ceq` / `-cne`。
- **Kali 任务旗标（灯塔 v2.7.1 起）**：任何会话接下 / 派出要在 Kali（192.168.233.10）上执行的任务，先建旗标 `New-Item D:\VCP\kali_task.flag -ItemType File -Force`（旗标超过 24 小时没重写算过期，长任务隔天要重做一次这条），任务结束或取消后 `Remove-Item -LiteralPath D:\VCP\kali_task.flag`。**没有旗标 = 没有 Kali 任务，灯塔不报 Kali 失联**；不许为了「以防万一」常驻旗标，也不许在只是讨论 / 排查 Kali 时建旗标。
- 其它踩过的坑：PS 5.1 里 `[sbyte]` 转换 ≥128 的 byte 会抛异常；`FileStream` 读 `\\.\D:` 这类裸卷句柄必须按 512 的整数倍读；在双引号字符串里拼 JS 源码会被 `$` 和转义搞坏，改用单引号格式串 + `-f`；`Select-String` 的正则里出现 `''` 会报「未终止的 [] 集」，能用 `-SimpleMatch` 就用；工具输出过长时中段会被截掉，单次输出控制在 40 行内。
- **不再做已删文件的「恢复尝试」**：D 盘是开 TRIM 的 NVMe，删掉的簇读出来就是全 0，MFT 记录释放后很快被复用——12-10 的取证结论已封存（见记录册），不要再扫盘。
