/**
 * mira_zhipu_mcp — DSH 侧智谱官方 MCP 账本/闸门插件（薄层，不改任何核心代码）
 *
 * 职责：
 *   1. 通过 bundle patch 自动挂载 4 个 @deepseek-ai/dsh-mcp-client 行（3 Remote streamable-http + 1 视觉 stdio）
 *   2. 挂钩 cordis `tools/pre-execute` waterfall：对 mcp__zhipu_* 工具做本地闸门（单任务/小时/天上限、月余量保底）
 *      —— 超限时返回 {kind:'deny'}，请求不会发出（闸门在前，请求在后）
 *   3. 挂钩 `tools/post-execute` waterfall：每次 mcp__zhipu_* 调用（成功/失败/被拒）写入共享账本 D:\VCP\mcp_gateway\ledger.jsonl
 *      —— 与 VCP 侧 Plugin/ZhipuMCP 共用同一份账本与闸门口径（来源标记 source=DSH）
 *   4. 额外注册 3 个本地工具（零额度）：zhipu_quota / zhipu_ledger / zhipu_stats，供 Agent 在会话内自查
 *
 * 不做：不缓存 DSH 侧结果（dsh-mcp-client 的 execute 不可包装；缓存由 VCP 侧承担）；不伪造额度。
 * 依赖契约：inject: ['tools']（tools 服务提供 waterfall 事件与 register）。
 */
import { createRequire } from 'node:module'
import { join } from 'node:path'

const require = createRequire(import.meta.url)
const GATEWAY_DIR = process.env.ZHIPU_MCP_GATEWAY_DIR || 'D:\\VCP\\mcp_gateway'
const gw = require(join(GATEWAY_DIR, 'gateway.js'))

export const name = 'mira_zhipu_mcp'
export const inject = ['tools']

const MCP_PREFIX = 'mcp__zhipu_'
/** 公开工具名 mcp__<server>__<raw> → {server, tool} */
function parseMcpName(name) {
  if (typeof name !== 'string' || !name.startsWith(MCP_PREFIX)) return null
  const rest = name.slice('mcp__'.length)
  const i = rest.indexOf('__')
  if (i <= 0) return null
  return { server: rest.slice(0, i), tool: rest.slice(i + 2) }
}
/** 公开工具名可能有 12 位 SHA 后缀（有损压缩时）；原始 rawName 可能被截断，仅用于账本统计 */
function safeJson(v) { try { return JSON.stringify(v) ?? ''; } catch { return '[unserializable]' } }
/** 工具实参：exec.arguments（实测 dsh-tools 的 exec 字段只有 callId/rootCallId/name/signal/agent/arguments，没有 args/input/startedAt） */
function toolArgs(exec) { return (exec && exec.arguments && typeof exec.arguments === 'object') ? exec.arguments : null }
/** 调试：把 exec 的形状写到文件（MIRA_ZHIPU_MCP_DEBUG=1 时），用于实测字段名，不进日志系统 */
const DEBUG_FILE = join(GATEWAY_DIR, 'test', 'exec_shape.debug.jsonl')
function dumpExec(exec) {
  try {
    const fs = require('node:fs')
    const shape = {}
    for (const k of Object.keys(exec || {})) {
      const v = exec[k]
      shape[k] = typeof v === 'function' ? '[fn]' : (v && typeof v === 'object' ? (Array.isArray(v) ? `[array ${v.length}]` : `[object keys=${Object.keys(v).slice(0, 8).join(',')}]`) : v)
    }
    fs.appendFileSync(DEBUG_FILE, JSON.stringify({ ts: new Date().toISOString(), shape }) + '\n')
  } catch { /* 调试失败静默 */ }
}
function sessionTag(exec) {
  // 任务标识：优先活会话 id（resume/克隆后 agent.id 可能是旧 id，agent.session.id 才是权威），退化为 agent.id，再退化 null
  // （null 时闸门的 perTask 规则不生效，perHour/perDay/reserveBelow 照常）
  const a = exec?.agent
  if (!a) return null
  const live = a.session && typeof a.session.id === 'string' ? a.session.id : ''
  return live || (typeof a.id === 'string' ? a.id : null)
}

export function apply(ctx, config) {
  const logger = ctx.logger || null
  const cfg = config || {}
  const log = (lvl, msg) => {
    try { if (logger && typeof logger[lvl] === 'function') { logger[lvl]('[mira_zhipu_mcp] ' + msg); return } } catch { /* fallthrough */ }
    try { process.stderr.write(`[mira_zhipu_mcp:${lvl}] ${msg}\n`) } catch { /* 日志失败不影响主流程 */ }
  }
  gw.injectEnvFromFiles(join(GATEWAY_DIR, '.env'))
  log('info', `loaded; gateway=${GATEWAY_DIR}; key=${gw.loadApiKey() ? 'present' : 'MISSING'}`)

  // 单实例保护（同一进程挂两遍 = 双重记账）
  const owner = ctx.root
  const flag = Symbol.for('mira_zhipu_mcp.installed')
  if (owner[flag]) { log('warn', 'already installed in this host; skip duplicate'); return }
  owner[flag] = true
  ctx.effect(() => () => { delete owner[flag] })

  /* ── 1. pre-execute：闸门 ─────────────────────────────── */
  // 被本插件 deny 过的调用：post-execute 仍会跑（带 Error 结果），需要识别并跳过，避免「拦截」被记成「工具出错」双重记账。
  // exec 没有时间戳字段，所以在这里记开始时间，post-execute 取出算 elapsedMs。
  const denied = new WeakSet()
  const deniedKeys = new Set()   // callId 集合（防 pre/post 收到的不是同一对象引用）
  const startedAt = new Map()    // callId -> ts
  const execKey = (exec) => (typeof exec?.callId === 'string' ? exec.callId : null)  // 实测 exec 字段：callId/rootCallId/name/signal/agent/arguments
  ctx.on('tools/pre-execute', (exec, next) => {
    const parsed = parseMcpName(exec?.name)
    if (!parsed) return next()
    if (process.env.MIRA_ZHIPU_MCP_DEBUG) dumpExec(exec)
    const taskId = sessionTag(exec)
    const k = execKey(exec)
    if (k) startedAt.set(k, Date.now())
    // 视觉 MCP 走 Token 计费，不在 MCP 次数池：不纳入次数闸门（但仍在 post-execute 记账，防止 Token 池被无感消耗）
    if (parsed.server === 'zhipu_vision') return next()
    let g
    try { g = gw.guardCheck({ server: parsed.server, taskId, quotaRemaining: readQuotaCache() }) }
    catch (e) { log('warn', `guardCheck 自身故障，放行: ${e && e.message}`); return next() } // 闸门自身坏了不能阻断工具
    if (g.ok) return next()
    log('warn', `deny ${exec.name}: ${g.reason}`)
    denied.add(exec)
    if (k) deniedKeys.add(k)
    // errorClass 带上触发的规则（QUOTA:perTask / QUOTA:perHour / QUOTA:perDay / QUOTA:reserveBelow），ledger/stats 可见是哪条拦的
    try { gw.ledgerAppend({ source: 'DSH', taskId, session: taskId, server: parsed.server, tool: parsed.tool, status: 'blocked', errorClass: g.rule ? `QUOTA:${g.rule}` : 'QUOTA', argsSummary: safeJson(toolArgs(exec)), quotaInfo: null }) } catch { /* 账本失败不影响拒绝 */ }
    return { kind: 'deny', reason: `[mira_zhipu_mcp] ${g.reason}` }
  })

  /* ── 2. post-execute：记账 + reader 截断 ───────────────── */
  // webReader 单次结果实测可达 60K+ 字符，会撑爆 DSH 上下文（harness 自行截掉 12K 字节且不可控）。
  // tools/post-execute 的 accept 决策可替换 content（dsh-tools L3623–3627），在这里做确定性截断，口径与 VCP 侧 reader.maxChars 一致。
  const READER_MAX = Math.max(1000, Number(cfg.readerMaxChars) || 8000)
  ctx.on('tools/post-execute', (exec, result, next) => {
    const parsed = parseMcpName(exec?.name)
    if (!parsed) return next()
    if (denied.has(exec)) return next()
    const k = execKey(exec)
    if (k && deniedKeys.has(k)) { deniedKeys.delete(k); startedAt.delete(k); return next() }
    // 钩子抛异常会让工具结果变 isError（dsh-tools L3597），所以记账全程 try/catch，失败只记 warn
    try {
      const isError = !!(result && result.isError)
      const text = (result?.content || []).filter(c => c.type === 'text').map(c => c.text).join('\n')
      const t0 = k ? startedAt.get(k) : undefined
      if (k) startedAt.delete(k)
      const elapsed = t0 ? Date.now() - t0 : null
      const taskId = sessionTag(exec)
      gw.ledgerAppend({
        source: 'DSH', taskId, session: taskId, server: parsed.server, tool: parsed.tool,
        status: isError ? 'tool_error' : 'ok', isError, errorClass: isError ? (gw.classifyError(text) || 'TOOL_ERROR') : null,
        elapsedMs: elapsed, resultLen: text.length, argsSummary: safeJson(toolArgs(exec)),
        quotaInfo: null, // 响应不携带额度信息（阶段2实证）；真实额度只能由后台查询
      })
    } catch (e) { log('warn', `ledgerAppend 失败: ${e && e.message}`) }
    // reader 成功结果截断（账本 resultLen 记的是截断前的真实长度）
    if (parsed.server === 'zhipu_reader' && result && !result.isError && typeof result.content?.[0]?.text === 'string' && result.content[0].text.length > READER_MAX) {
      try {
        const head = result.content[0].text.slice(0, READER_MAX)
        const note = `\n\n[mira_zhipu_mcp] 结果已截断：原文 ${result.content[0].text.length} 字符，显示前 ${READER_MAX} 字符。需要更多请缩小范围（如用 zread_file 读具体文件）。`
        return { kind: 'accept', content: [{ type: 'text', text: head + note }] }
      } catch (e) { log('warn', `reader 截断失败，原样放行: ${e && e.message}`) }
    }
    return next()
  })

  /* ── 3. 本地自查工具（零额度） ─────────────────────────── */
  // DSH 工具契约（与 dsh-tools register 校验一致）：{name, description, parameters, output:{schema, render}, execute(args, exec)}
  // execute 返回字符串；错误以 JSON 信封 {ok:false,error} 返回而不是抛出（让模型能看到原因并自行调整）。
  const textTool = (name, description, parameters, execute) => ({
    name, description, parameters,
    output: { schema: { type: 'string' }, render: (_args, value) => [{ type: 'text', text: String(value ?? '') }] },
    async execute(args) {
      try { const v = await execute(args ?? {}); return typeof v === 'string' ? gw.mask(v) : gw.mask(JSON.stringify(v ?? {}, null, 2)) }
      catch (e) { return gw.mask(JSON.stringify({ ok: false, error: { code: 'internal', message: String(e && e.message || e) } }, null, 2)) }
    },
  })
  const t = (def) => ctx.tools.register(def)
  t(textTool(
    'zhipu_quota',
    '查询智谱 Coding Plan MCP 月额度的真实后台值（委托 BigModelUsage，不自行推算）。返回 已用/总数/剩余 及各服务细分。不消耗额度。',
    { type: 'object', properties: { refresh: { type: 'boolean', description: '强制刷新（跳过5分钟缓存）' } } },
    async (args) => {
      const q = await gw.fetchQuota({ refresh: !!args.refresh })
      if (q.ok) writeQuotaCache(q.remaining)
      return q.ok
        ? `MCP 月额度（真实后台值）：已用 ${q.used}/${q.total}，剩余 ${q.remaining} [${Object.entries(q.details || {}).map(([k, v]) => k + '=' + v).join(' ')}]`
        : `额度查询失败：${q.error}（额度未知时不代表未消耗；请检查 BigModelUsage 的 token）`
    },
  ))
  t(textTool(
    'zhipu_ledger',
    '查看共享 MCP 账本最近 n 条记录（VCP 与 DSH 两侧调用都在内）。不消耗额度。',
    { type: 'object', properties: { n: { type: 'number', description: '条数，默认 10，上限 200' } } },
    async (args) => {
      const n = Math.max(1, Math.min(200, Number(args.n) || 10))
      const rows = gw.ledgerRead(n).slice(-n)
      return rows.length ? rows.map(r => `${r.ts} [${r.source}] ${r.server}/${r.tool} ${r.status}${r.cached ? '(cache)' : ''} ${r.elapsedMs ?? ''}ms ${r.argsSummary || ''}`).join('\n') : '（账本为空）'
    },
  ))
  t(textTool(
    'zhipu_stats',
    '共享 MCP 账本聚合统计（按来源/服务器/工具/状态；真实调用数 vs 缓存命中 vs 被拦截）。不消耗额度。',
    { type: 'object', properties: {} },
    async () => JSON.stringify(gw.ledgerStats(), null, 2),
  ))

  // 月余量缓存：pre-execute 每次都去拉后台会打爆风控，用 5 分钟缓存；拉不到则 null（闸门退化为仅本地计数）
  let quotaCache = { at: 0, remaining: null }
  function readQuotaCache() { return Date.now() - quotaCache.at < 5 * 60e3 ? quotaCache.remaining : null }
  function writeQuotaCache(remaining) { quotaCache = { at: Date.now(), remaining } }
  // 启动后异步预热一次（失败静默）
  gw.fetchQuota().then(q => { if (q.ok) writeQuotaCache(q.remaining) }).catch(() => {})
}
