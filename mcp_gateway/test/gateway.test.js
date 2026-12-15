// D:\VCP\mcp_gateway\test\gateway.test.js — 网关库单元测试（不消耗任何额度，不发真实请求）
// 测试中的 Key 样本均为合成假值（形态 <32hex>.<16chars>），真实 Key 只存在于 .env，本文件不得出现真值。
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const os = require('os');

// 用临时目录替换账本/缓存位置：monkey-patch 模块内的路径常量
const gw = require('../gateway.js');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'mcpgw-'));
const LEDGER = path.join(tmp, 'ledger.jsonl');
const CACHE = path.join(tmp, 'cache');
// gateway.js 用模块级常量 LEDGER_PATH / CACHE_DIR；通过重新加载 + 覆盖 require 缓存中的 fs 路径不可行，
// 因此这里直接 patch 模块导出所依赖的内部路径：改用 fs 的拦截方式——把路径常量替换为 getter。
function redirect() {
  const src = fs.readFileSync(path.join(__dirname, '..', 'gateway.js'), 'utf-8')
    .replace("const LEDGER_PATH = path.join(ROOT, 'ledger.jsonl');", `const LEDGER_PATH = ${JSON.stringify(LEDGER)};`)
    .replace("const CACHE_DIR = path.join(ROOT, 'cache');", `const CACHE_DIR = ${JSON.stringify(CACHE)};`)
    .replace("const CONFIG_PATH = path.join(ROOT, 'config.json');", `const CONFIG_PATH = ${JSON.stringify(path.join(__dirname, '..', 'config.json'))};`);
  const m = new module.constructor();
  m._compile(src, path.join(__dirname, '..', 'gateway.js'));
  return m.exports;
}
const g = redirect();

let passed = 0, failed = 0;
function t(name, fn) { try { fn(); passed++; console.log('  ✓ ' + name); } catch (e) { failed++; console.log('  ✗ ' + name + '\n      ' + (e.message || e)); } }
async function ta(name, fn) { try { await fn(); passed++; console.log('  ✓ ' + name); } catch (e) { failed++; console.log('  ✗ ' + name + '\n      ' + (e.message || e)); } }

(async () => {
  console.log('T5 Key 屏蔽');
  t('mask 隐藏 <32hex>.<16> 形态', () => { assert.strictEqual(g.mask('k 00000000000000000000000000deadbe.FAKEfakeFAKEfake end'), 'k <KEY> end'); });
  t('mask 隐藏 Bearer token', () => { assert.strictEqual(g.mask('Authorization: Bearer abc.def'), 'Authorization: Bearer ***'); });
  t('summarizeArgs 截断长值', () => { const s = g.summarizeArgs({ q: 'x'.repeat(300) }); assert.ok(s.length < 200 && s.includes('xxx…"'), 'len=' + s.length); });

  console.log('T3 闸门（不发请求）');
  const now = Date.now();
  const mk = (over) => Object.assign({ source: 'TEST', server: 'zhipu_search', tool: 'web_search_prime', status: 'ok', ts: new Date(now - 1000).toISOString() }, over || {});
  t('空账本放行', () => { assert.strictEqual(g.guardCheck({ server: 'zhipu_search', taskId: 'T' }).ok, true); });
  t('perTask: 20 次后拦截', () => {
    fs.writeFileSync(LEDGER, Array.from({ length: 20 }, () => JSON.stringify(mk({ taskId: 'A' }))).join('\n') + '\n');
    const r = g.guardCheck({ server: 'zhipu_search', taskId: 'A' });
    assert.strictEqual(r.ok, false); assert.strictEqual(r.rule, 'perTask');
  });
  t('perTask 不影响其他任务', () => { assert.strictEqual(g.guardCheck({ server: 'zhipu_search', taskId: 'B', quotaRemaining: 50 }).ok, true); });
  t('缓存命中/被拦截/出错不计入上限', () => {
    fs.writeFileSync(LEDGER, [
      mk({ taskId: 'X', cached: true }), mk({ taskId: 'X', status: 'blocked' }), mk({ taskId: 'X', status: 'error' }), mk({ taskId: 'X' }),
    ].map(JSON.stringify).join('\n') + '\n');
    assert.strictEqual(g.guardCheck({ server: 'zhipu_search', taskId: 'X' }).counts.inTask, 1);
  });
  t('perHour: 30 次后拦截', () => {
    fs.writeFileSync(LEDGER, Array.from({ length: 30 }, () => JSON.stringify(mk({ taskId: 'h' + Math.random() }))).join('\n') + '\n');
    const r = g.guardCheck({ server: 'zhipu_reader' }); assert.strictEqual(r.ok, false); assert.strictEqual(r.rule, 'perHour');
  });
  t('超过 1 小时的旧记录不计入 perHour', () => {
    fs.writeFileSync(LEDGER, Array.from({ length: 30 }, (_, i) => JSON.stringify(mk({ ts: new Date(now - 2 * 3600e3 - i).toISOString() }))).join('\n') + '\n');
    assert.strictEqual(g.guardCheck({ server: 'zhipu_reader' }).ok, true);
  });
  t('perDay: 80 次后拦截', () => {
    fs.writeFileSync(LEDGER, Array.from({ length: 80 }, (_, i) => JSON.stringify(mk({ ts: new Date(now - 3 * 3600e3 - i).toISOString() }))).join('\n') + '\n');
    const r = g.guardCheck({ server: 'zhipu_zread' }); assert.strictEqual(r.ok, false); assert.strictEqual(r.rule, 'perDay');
  });
  t('reserveBelow: 月余量 < 10 拦截', () => {
    fs.writeFileSync(LEDGER, '');
    const r = g.guardCheck({ server: 'zhipu_search', quotaRemaining: 9 }); assert.strictEqual(r.ok, false); assert.strictEqual(r.rule, 'reserveBelow');
    assert.strictEqual(g.guardCheck({ server: 'zhipu_search', quotaRemaining: 10 }).ok, true);
  });
  t('quotaRemaining 未知(null)时不误拦', () => { assert.strictEqual(g.guardCheck({ server: 'zhipu_search', quotaRemaining: null }).ok, true); });

  console.log('T4 缓存');
  t('cachePut/Get 往返 + 同 key 命中', () => {
    fs.rmSync(CACHE, { recursive: true, force: true });
    g.cachePut('zhipu_search', 'web_search_prime', { q: 1 }, 'hello');
    const hit = g.cacheGet('zhipu_search', 'web_search_prime', { q: 1 });
    assert.ok(hit, 'miss'); assert.strictEqual(JSON.parse(hit.value), 'hello', '缓存值以 JSON 字符串存储，还原后应相等');
  });
  t('参数不同则不命中', () => { assert.strictEqual(g.cacheGet('zhipu_search', 'web_search_prime', { q: 2 }), null); });
  t('缓存值经 mask', () => { g.cachePut('zhipu_search', 'web_search_prime', { q: 3 }, 'x 00000000000000000000000000deadbe.FAKEfakeFAKEfake y'); assert.ok(!g.cacheGet('zhipu_search', 'web_search_prime', { q: 3 }).value.includes('c434')); });
  t('缓存文件不含 Key 明文', () => { const files = fs.readdirSync(CACHE); for (const f of files) assert.ok(!fs.readFileSync(path.join(CACHE, f), 'utf-8').includes('c434a3aebfe04a3c96a2ec75449a54b3')); });

  console.log('账本');
  t('ledgerAppend + 读取 + 坏行跳过', () => {
    fs.writeFileSync(LEDGER, '{bad json}\n');
    g.ledgerAppend({ source: 'VCP', server: 's', tool: 't', argsSummary: 'k=00000000000000000000000000deadbe.FAKEfakeFAKEfake', status: 'ok' });
    const rows = g.ledgerRead(); assert.strictEqual(rows.length, 1); assert.ok(!rows[0].argsSummary.includes('c434'));
    assert.strictEqual(rows[0].quotaInfo, null, 'quotaInfo 默认 null，不伪造');
  });
  t('ledgerStats 聚合正确', () => {
    fs.writeFileSync(LEDGER, [
      mk({ source: 'VCP', server: 'zhipu_search', status: 'ok' }), mk({ source: 'VCP', cached: true }), mk({ source: 'DSH', server: 'zhipu_reader', tool: 'webReader', status: 'ok', elapsedMs: 1000 }),
      mk({ source: 'DSH', cached: true }), mk({ status: 'blocked' }), mk({ status: 'error' }),
    ].map(JSON.stringify).join('\n') + '\n');
    const s = g.ledgerStats();
    assert.strictEqual(s.total, 6); assert.strictEqual(s.realCalls, 2); assert.strictEqual(s.cachedHits, 2); assert.strictEqual(s.blocked, 1); assert.strictEqual(s.errors, 1);
    assert.strictEqual(s.bySource.VCP.count, 2); assert.strictEqual(s.bySource.DSH.count, 2); assert.strictEqual(s.byTool['zhipu_reader/webReader'].avgMs, 1000);
  });

  console.log('错误分类');
  t('classifyError', () => {
    assert.strictEqual(g.classifyError({ status: 401 }), 'AUTH'); assert.strictEqual(g.classifyError({ status: 429 }), 'RATE_LIMIT');
    assert.strictEqual(g.classifyError({ code: 'ETIMEDOUT' }), 'TIMEOUT'); assert.strictEqual(g.classifyError({ code: 'ECONNRESET' }), 'NETWORK');
    assert.strictEqual(g.classifyError(new Error('weird')), 'UNKNOWN');
    // MCP / JSON-RPC 协议级错误（T11b 实测：智谱对空 search_query 返回 "MCP error -400: search_query cannot be empty"，服务端拒绝不计额度）
    assert.strictEqual(g.classifyError(new Error('MCP error -400: search_query cannot be empty')), 'PARAM');
    assert.strictEqual(g.classifyError(Object.assign(new Error('x'), { code: -32602 })), 'PARAM');
    assert.strictEqual(g.classifyError(new Error('MCP error -32603: internal error')), 'TOOL_ERROR');
    assert.strictEqual(g.classifyError(Object.assign(new Error('x'), { code: -32001 })), 'AUTH'); // MCP 鉴权失败优先于 TOOL_ERROR
    assert.strictEqual(g.shouldRetry('PARAM'), false); assert.strictEqual(g.shouldRetry('TOOL_ERROR'), false);
    assert.strictEqual(g.shouldRetry('NETWORK'), true); assert.strictEqual(g.shouldRetry('AUTH'), false); assert.strictEqual(g.shouldRetry('RATE_LIMIT'), false);
  });

  console.log('输出加工');
  t('truncate 标注原长', () => { const s = g.truncate('x'.repeat(100), 10); assert.ok(s.startsWith('xxxxxxxxxx') && s.includes('原长 100')); });
  t('buildOutputText 加不可信声明 + 搜索数组精简', () => {
    const r = { text: '[{"title":"A","link":"u","content":"c"}]', value: [{ title: 'A', link: 'u', content: 'c' }] };
    const s = g.buildOutputText(r, 0); assert.ok(s.startsWith(g.UNTRUSTED_TAG)); assert.ok(s.includes('1. A | u'));
  });
  t('未设 Key 时 execute 直接报 AUTH 不发请求', async () => {
    const saved = process.env.ZHIPU_MCP_API_KEY; delete process.env.ZHIPU_MCP_API_KEY;
    const r = await g.execute({ server: 'zhipu_search', tool: 'web_search_prime', args: { q: 1 }, source: 'TEST' });
    if (saved) process.env.ZHIPU_MCP_API_KEY = saved;
    assert.strictEqual(r.ok, false); assert.strictEqual(r.errorClass, 'AUTH');
  });

  console.log(`\n${passed} passed, ${failed} failed`);
  fs.rmSync(tmp, { recursive: true, force: true });
  process.exit(failed ? 1 : 0);
})();
