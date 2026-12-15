# VCP — 个人 AI 助手全栈（私有）

> 这台机器上 `D:\VCP` 的"源码层"快照。运行数据、凭据、会话、日志一律**不在**这里。
> 建仓 2026-12-15。上游来源与 SHA 见文末「来源与致谢」。

## 这是什么

`D:\VCP` 是一套跑在 Windows 上的常驻 AI 助手栈，由几个互相独立、通过 HTTP/WebSocket 串起来的进程组成：

```
守岸人 (VCPChat, Electron 前端)
   │  WebSocket :6005
   ▼
VCPToolBox (Node, 插件服务器 :6005)  ◄──┐
   │                                    │
   │ OpenAI-compatible API :3000        │ MCP (stdio/HTTP)
   ▼                                    ▼
local-aggregator (LLM 路由)       mcp_gateway (智谱 MCP 聚合)
   ▲
   │
DeepSeek Harness (DSH, 本 Web GUI :3080)  ◄── lighthouse/dsh_watchdog.ps1 (每 5 分钟巡检)
```

外加一个 `shorekeeper-web`：给手机/浏览器用的轻量聊天页（:7777），把消息转给 VCPChat 的 Agent。

## 仓库布局

| 目录 | 内容 | 来源性质 |
|---|---|---|
| `lighthouse/` | 灯塔巡检脚本 `dsh_watchdog.ps1`（v2.7.5）+ 静默启动器 + `ops/` 运维脚本集与台账工具 | **原创** |
| `dsh-deploy/` | DSH 部署层：`dsh.cmd` 启动器、`package.json`/lock、两份 profile 配置（web / headless）、三个 mira 插件源码、`tools/dsh_answer.mjs` | 原创部署 + vendored 插件 |
| `mcp_gateway/` | 智谱 MCP 聚合网关（预算/缓存/账本） | **原创** |
| `shorekeeper-web/` | 守岸人网页端服务 + 前端 | **原创** |
| `patches/VCPToolBox/` | 对上游 VCPToolBox 的本地改动（diff 补丁 + 自写插件/Agent 文件） | 原创补丁 |
| `patches/VCPChat/` | 对上游 VCPChat 的本地改动（diff 补丁 + 自写模块） | 原创补丁 |
| `docs/` | 历次手术报告、SOP、插件名录、能力地图 | 文档 |

### 为什么 VCPToolBox / VCPChat 是补丁而不是整个文件夹

这两个上游各有 250–340 MB 的**上游资源**（壁纸、表情包、二进制），而本地真正改动的内容不到 5 MB。把上游整体塞进来等于重新托管别人的发布物，而且每次拉取都要拖 1 GB。所以：

- GitHub 上各有独立仓库（见下表），本地 `D:\VCP\VCPToolBox`、`D:\VCP\VCPChat` 是它们的 checkout，**不**在本仓库内；
- 本仓库只保存"你改了什么"：`patches/<name>/0001-*.patch` 是相对上游 HEAD 的完整 diff（`--binary`），`patches/<name>/custom-files/` 是上游没有、完全自写的文件。

**在另一台机器上复现**：

```powershell
git clone https://github.com/194268/VCPToolBox.git ; cd VCPToolBox ; git checkout syc
git clone https://github.com/194268/VCPChat.git     ; cd VCPChat     ; git checkout syc
# 或者：克隆上游后手工套补丁
git apply ..\VCP\patches\VCPToolBox\0001-tracked-changes-vs-upstream-ea0c1b8.patch
robocopy ..\VCP\patches\VCPToolBox\custom-files . /E
```

### 为什么 DSH 是"部署层"而不是 fork

`@deepseek-ai/dsh` 装在 `node_modules` 里，**一个字节都没改**（已核实 2026-11 后无改动）。所有定制都在部署层：`dsh.cmd`（读 `config.env` 里的 key、注入 `NODE_OPTIONS`）、profile 的 `cordis.patch.yml`（模型路由、插件启用）、以及三个 mira 插件。所以只保存这些文件，`node_modules` 用 `npm ci` 还原。

## 本地布局 ↔ 仓库布局

| 仓库路径 | 真实位置（本机） |
|---|---|
| `lighthouse/dsh_watchdog.ps1` | `D:\VCP\dsh_watchdog.ps1`（计划任务 `SK-DSH-Watchdog` 每 5 分钟跑） |
| `lighthouse/ops/` | `D:\VCP\ops\`（只收脚本；`evidence_*`/`sandbox`/`reconcile` 不收） |
| `dsh-deploy/*` | `D:\VCP\DSH\`（`home\` 下的 sessions/storages/logs/credentials **不收**） |
| `dsh-deploy/home/profiles/*/package.json` | 同名，但 `file:` 路径已改相对（`../../mira_plugins/…`）；本机实际是 `file:D:/VCP/DSH/mira_plugins/…` |
| `mcp_gateway/*` | `D:\VCP\mcp_gateway\`（`.env`、`ledger.jsonl`、`cache\` 不收） |
| `shorekeeper-web/*` | `D:\VCP\ShorekeeperWeb\`（`skweb.config.json` 不收，给 `.example`） |
| `patches/VCPToolBox` | `D:\VCP\VCPToolBox`（上游 + 本地改动） |
| `patches/VCPChat` | `D:\VCP\VCPChat`（上游 + 本地改动） |

## 凭据（永远不在仓库里）

仓库里只有**变量名**，没有值。本机需要手填的位置：

| 文件（本机，均被 .gitignore 拦截） | 用途 | 参考模板 |
|---|---|---|
| `VCPToolBox\config.env` | VCP 服务器总配置：`API_Key`（LLM）、`VCP_Key`（面板/分布式鉴权）、`BILIBILI_COOKIE`、`VOLCENGINE_API_KEY` … 119 个键 | `patches/VCPToolBox/custom-files/config.env.example` |
| `VCPToolBox\Plugin\BigModelUsage\config.env` | `BIGMODEL_TOKEN`（智谱 Coding Plan 用量） | 同目录 manifest 注释 |
| `VCPToolBox\Plugin\PowerShellExecutor\config.env` | 命令黑白名单（本机已清空 = 不限制） | 补丁里有完整注释 |
| `mcp_gateway\.env` | `ZHIPU_MCP_API_KEY` | `mcp_gateway/.env.example` |
| `DSH\home\.credentials.yaml` | DSH 自身授权记录（含 grant secret） | 无模板，DSH 自己生成 |
| `DSH\home\mira_config\**` | mira 插件的账号池、B 站凭据、预算 | `mira_*` 各自 README |
| `VCPChat\AppData\settings.json` | `vcpApiKey`、`vcpKey`、`fileKey`、`vcpLogKey` … | VCPChat 首次启动生成 |
| `ShorekeeperWeb\skweb.config.json` | `agentId`、`token`、`host` | `shorekeeper-web/skweb.config.example.json` |
| `glm_usage\token.txt` | 智谱 quota 页 JWT（shorekeeper-web 读） | 无模板，从浏览器手抄 |

**`.gitignore` 策略是白名单**：先 `/*` 全忽略，再 `!/` 放行 7 个目录。这样即便以后往 `D:\VCP` 丢任何新东西，默认都进不来。

## 已知"非机密但敏感"的内容（刻意保留）

- `lighthouse/dsh_watchdog.ps1` 内有 `192.168.233.10`（Kali 虚机，仅主机网络）和 `100.102.28.66`（Tailscale CGNAT 段）。两者都不可公网路由。保留是因为这个文件被 SHA-256 锁定（`062B7C5D…CBD59`，与线上逐字节一致），改一个字符灯塔台账就对不上。若将来转公开，先参数化这两处再重算哈希。
- `docs/reports/*.md` 里引用了同样的内网 IP。它们是历史手术记录，保持原样。

## 运行时拓扑（供排障）

| 进程 | pm2 id | 端口 | 由谁拉起 |
|---|---|---|---|
| `adminserver` | 0 | 24308 | pm2 |
| `server`（VCPToolBox + bridge） | 1 | 6005 / 7777 | pm2 |
| `shorekeeper` | 2 | — | pm2 |
| `my-electron-app`（VCPChat） | 3 | — | pm2 |
| `dsh-web`（本 GUI） | 4 | 3080 | pm2，`ops/ecosystem.config.js` 定义 |
| 灯塔 | — | — | 计划任务 `SK-DSH-Watchdog` → `wscript dsh_watchdog_silent.vbs` |

`PM2_HOME=C:\Users\syc\.pm2`。运维规则、台账格式、各脚本用途见 `lighthouse/ops/README.md`。

## 来源与致谢

| 组件 | 上游 | 本地基线 | 许可 |
|---|---|---|---|
| DeepSeek Harness (DSH) | [deepseek-ai/deepseek-harness](https://github.com/deepseek-ai/deepseek-harness) → npm `@deepseek-ai/dsh` | `0.2.1-rc.2` | MIT |
| VCPToolBox | [lioensky/VCPToolBox](https://github.com/lioensky/VCPToolBox) | `ea0c1b8` (2026-04-30) | 见上游 LICENSE |
| VCPChat | [lioensky/VCPChat](https://github.com/lioensky/VCPChat) | `d942472` (2026-04-27) | 见上游 LICENSE |
| `mira_account` | [Stella-Mira/mira_account](https://github.com/Stella-Mira/mira_account) | `b9bd94a` (v0.1.0) | 见插件目录 |
| `mira_bilibili` | [Stella-Mira/mira_bilibili](https://github.com/Stella-Mira/mira_bilibili) | `e069bb3` (2026-11-09) | 见插件目录 |
| `mira_zhipu_mcp` | 自写（对接 `mcp_gateway`） | — | — |

GitHub：
- 本仓库 <https://github.com/194268/VCP>（私有）
- VCPToolBox fork <https://github.com/194268/VCPToolBox>，本地改动在 `syc` 分支（`ec85f69`，37 个文件）
- VCPChat fork <https://github.com/194268/VCPChat>，本地改动在 `syc` 分支（`0af605f`，34 个文件）

> `patches/` 是 2026-12-15 用 `git diff HEAD --binary` 从上游 `main` 直接生成的，与两个 `syc` 分支内容等价；以后改了东西，两条路任选其一更新即可，不必两边都维护。
- ShorekeeperApp（独立仓库，与本仓库无嵌套关系）<https://github.com/194268/ShorekeeperApp>

环境：Windows 11，Node v24.13.0，git 2.47.1，pm2。`.gitattributes`：仓库内一律 LF，`*.ps1/*.cmd/*.vbs` 检出为 CRLF；**两个灯塔脚本标 `-text`**，按字节存取，保证哈希可对账。
