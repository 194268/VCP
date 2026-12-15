# DSH 派单标准流程 SOP v2（2026-11-24 实战定稿 / 2026-11-26 双层规则升级）
> 取代 10-31 六步手册与 11-20 七步链路。每次派单前必读本文件。全部步骤有回执佐证。

## 十一步链路
1. 任务书落盘：FileOperator WriteFile → D:\VCP\DSH\（DSH 文件后端可读区）。长文本禁入命令通道
2. switch 桥话题（可选）：POST http://100.102.28.66:7777/api/topics/switch，body '{"topicId":"topic_1795491311125"}'
   ⚠ topicId 必须带 topic_ 前缀！纯数字=404（11-24 实证）。单引号 JSON 防转义
   ⚠ 生成轮内 switch 必 429 自锁（11-25 实证）；漂泊者消息落点=state 隐含证明，可跳过
3. WebUI 活检测：Get-NetTCPConnection -LocalPort 3080 -State Listen → 有 pid 则活
   死则重启（四件套铁律，11-26 三坑实证）：
   ① bin 真身路径 D:\VCP\DSH\node_modules\@deepseek-ai\dsh\lib\bin.js（DSH 根目录无 bin.js，旧简写两度踩坑）
   ② 环境四件套缺一不可：DSH_HOME=D:\VCP\DSH\home / DEEPSEEK_API_KEY（从 D:\VCP\VCPToolBox\config.env 正则提取，勿落盘勿回显）/ DEEPSEEK_BASE_URL=http://127.0.0.1:3000 / DSH_PERMISSION_MODE=danger-full-access
   ——裸启动缺 DSH_HOME 时 storages 空、list 返回 items:[]、注入无处落（11-26 09:24-09:27 实证）
   ③ Start-Process -FilePath D:\node\node.exe -ArgumentList '<bin真身>','web','--no-open' -WorkingDirectory D:\VCP\DSH -RedirectStandardOutput web<N+1>_out.txt 异步启动；token 从 banner 行（token=xxx）提取
   ⚠ 坠机窗口 AUTH 会拒连（11-26 实证），等 30-60s 再试
4. token：当前 3080 pid 的 StartTime 对照 → 最新落盘的 web*_out.txt（进程换代 token 必换代；内容格式 token=xxx）
   ⚠ WebUI 崩溃重启后旧 token 立即 401（11-26 实证），按 pid 出生时间配对最新 web 日志
5. AUTH：GET http://127.0.0.1:3080/?token=X -SessionVariable sess → 200 换 cookie
6. list：POST /api/session/list，信封内层键 _request（带下划线！）
   响应读取：RawContentStream.Position=0 + UTF8.GetString 防 mojibake
7. 选会话：session-<完整uuid> 格式；同任务续用历史会话（保作战记忆）；避开无关主力会话
8. 注入：POST /api/session/prompt，内层键 request（无下划线，与 list 相反！）
   信封：{type:client-request, rpcId:uuid, method:session/prompt, payload:{args:{request:{requestId:uuid自铸, sessionId, mode:"queue", content:[{type:"text", text:"read the task file at D:/VCP/DSH/xxx.txt and execute it"}]}}}}
   Body 必须用 [Text.Encoding]::UTF8.GetBytes() 字节发送防中文乱码；注入内容=英文短指针
9. 三阶验证：①accepted 回执（HTTP200+ok:true，stdout+落盘双通道）②20s 后 projcache mtime 推进+turns 数 ③list 复查 running=True
   ⚠ accepted ≠ consumed；projcache 投影最长 16min 延迟属正常
10. 复查产物：先 ListDirectory 看目录实貌再下路径（产物常在 exec\ 子目录，勿猜根目录！）
    projcache 读法：顶层{version,record} → record.rows[0].turnOutline.val.turns[]，末轮 .prompt/.response；先打顶层结构再下路径
11. 等待收工：灯塔钟声自动唤醒。⚠ timely_contact 在本环境=立即执行不等待（两发实证），延迟复查只能靠灯塔钟或漂泊者消息
    ⚠ 钟声尽力而为（11-26 实证）：POSTED≠必达，idle 时段 bell 可能整声丢失（T27/28/29/birth 四声实证）；兜底=产物持久化，任何下次唤醒以文件为准收割

## projcache 关键字段（rows[0] 共24项，常用的5项）
turnOutline.val.turns / sessionStats.val.pendingCalls / inbox / todos / plan / permissions

## 打扫战场规则（2026-11-26 双层版·漂泊者钦定）
0a. DSH 自清层（v14 起每个任务书必含自毁条款，含任务文件本身）：DSH 收尾自删任务文件+批次脚本+进度日志+exec 内历史残留；台账 repost_log.jsonl / 配方 v8_exec.js / scan 客户端与持久区永保；历史报告移 archive\，最新报告留待守岸人收割；清理清单写入报告末节，守岸人按文件点名验收
0b. 关注解禁（同日钦定）：关注门抽奖取消每日关注帽，该关注就关注；保留关注间隔纪律（≥30min）+ 绝不取关（取关=黑名单证据链）
1. 守岸人验收层：读报告→验证 DSH 清理是否属实（文件点名）→补漏→战役回执自清
2. 活跃战役的战场绝不打扫（任务跑着，其依赖的脚本/桶/日志全留）
3. 清理对象：历史任务书 txt（DSH 自毁后守岸人侧零保留）、web*_out/err 日志（留最近2对）、%TEMP%\dsh-* 桶（删昨日及以前，今天的全留）、远古残件
4. 永不清：repost_log.jsonl 台账 / watchdog 与 dsh_answer 工具 / exec 配方最新版 / dsh.cmd+package.json 基建
5. 知识价值报告移 archive\ 归档而非删除
6. 删除前三验：验内容（抽验）· 验引用（今日 mtime/活跃进程）· 验留痕（修改记录册）
7. 递归删除等不可逆操作：漂泊者明示授权或主动告知后执行

## 派单外快速参考
- 审批门处理：读 projcache pendingCalls 审计 reason → 运维提权直放（node D:\VCP\DSH\tools\dsh_answer.mjs "allowed-once"，异步+文件收割）→ 价值判断升级漂泊者 → 20s 后复验 pending 归零
- 残迹 pending 定性法：pendingCalls 现值空 + 会话 mtime 停更 = 保险钟误报，忽略留痕即可（11-24 实证）
- 回执未归 ≠ 命令失败：先假设投递层延迟清偿，重发只读验证命令核对现场，勿重复执行写操作（11-24 重启案实证：命令成功，回执延迟）
- DSH 自主日程：T27/T28 实证 DSH 的 schedule 机制能自己醒（schedule-xxx）；WebUI 重启可能丢日程——任务书内写"重挂日程"条款兜底（11-26）