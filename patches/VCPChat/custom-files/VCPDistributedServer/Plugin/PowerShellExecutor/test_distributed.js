#!/usr/bin/env node
'use strict';
/**
 * test_distributed.js — VCPDistributedServer 版 PowerShellExecutor.js（v3.0.0）无服务器冒烟/契约测试
 *
 * 直接 require 插件模块（不起 VCPDistributedServer、不起 Electron），用 _setBridge() 注入假的
 * send / confirm / adminRun：全程不会弹真实 UAC、不会弹真实确认框、不会打开 GUI 窗口。
 * 运行：node test_distributed.js   （退出码 0 = 全部通过）
 * D17–D19：ERR 标记不完整时计数为显式 null（绝不报 success）、被压掉错误的 suppressed 字段、旧写法 requireAdmin:"授权码"。
 * D20（内核 1.4.1）：授权失败时结果里的说明要如实（有授权码只是密码不对 → “不一致”，不说“没有可用的”；不该解释授权时不解释）、
 *      被拒绝的命令 stdoutBytes=0（内部标记行不计入）。
 * 收尾会清掉本测试在 tmp/bg/tasks.json 里登记的 dist-bg-* 条目及其日志。
 * 也应以 VCPChat 自带的 Electron 按 node 行为跑一遍（与 VCPChat 主进程相同的运行时，不碰正在运行的 VCPChat）：
 *   $env:ELECTRON_RUN_AS_NODE='1'; D:\VCP\VCPChat\node_modules\electron\dist\electron.exe test_distributed.js
 */

const path = require('path');
const assert = require('assert');

const PLUGIN = require('./PowerShellExecutor.js');
const core = require('./psExecutorCore.js');
const { processToolCall } = PLUGIN;

process.env.DECRYPTED_AUTH_CODE = `dist-test-code-${process.pid}`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const textOf = (r) => (r.content || []).filter((c) => c.type === 'text').map((c) => c.text).join('\n');
const stdoutSection = (t) => { const m = /--- stdout ---\r?\n([\s\S]*?)(?=\r?\n--- [a-z]+ ---\r?\n|$)/.exec(t); return m ? m[1] : ''; };
const pidAlive = (pid) => { try { process.kill(pid, 0); return true; } catch (_) { return false; } };

const results = [];
async function test(name, fn) {
  const t0 = Date.now();
  try { const note = await fn(); results.push({ name, ok: true, ms: Date.now() - t0, note: note || '' }); console.log(`PASS  ${name}  (${Date.now() - t0} ms)${note ? `  — ${note}` : ''}`); }
  catch (e) { results.push({ name, ok: false, ms: Date.now() - t0, note: e.message }); console.log(`FAIL  ${name}  (${Date.now() - t0} ms)\n      ${String(e.message).split('\n').join('\n      ')}`); }
}

const bgIds = [];
async function killIfRunning(taskId) {
  try { await processToolCall({ action: 'kill', taskId }); } catch (_) { /* ignore */ }
}

(async () => {
  await test('D1 processToolCall shape: {content:[{type:text}]} + meta, success shown as data', async () => {
    const r = await processToolCall({ command: "'D1-OK'" });
    assert(Array.isArray(r.content) && r.content.length === 1 && r.content[0].type === 'text' && typeof r.content[0].text === 'string', 'content 形状不对');
    assert(r.meta && r.meta.status === 'success' && r.meta.exitCode === 0, `meta 不符: ${JSON.stringify(r.meta)}`);
    assert(JSON.stringify(r.meta.exitCodes) === '[0]', `meta.exitCodes（逐命令退出码）不符: ${JSON.stringify(r.meta)}`);
    assert(/status=success/.test(textOf(r)) && /D1-OK/.test(stdoutSection(textOf(r))), `文本不符: ${textOf(r)}`);
    return `time=${r.meta.durationMs}ms`;
  });

  await test('D2 {} → usage text (no throw)', async () => {
    const r = await processToolCall({});
    const t = textOf(r);
    assert(/未提供任何有效的 command 参数/.test(t) && /v3\.0\.0/.test(t), `不是 usage: ${t.slice(0, 120)}`);
    assert(r.meta === undefined, 'usage 不应带 meta');
  });

  await test('D3 streaming: hooks.onChunk + bridge.send(powershell-data) get string chunks with PS> header', async () => {
    const sent = []; const hook = [];
    const restore = PLUGIN._setBridge({ send: (ch, payload) => sent.push([ch, payload]) });
    try {
      const r = await processToolCall({ command: "'STREAM-1'; Start-Sleep -Milliseconds 300; 'STREAM-2'" }, { onChunk: (evt) => hook.push(evt) });
      const t = textOf(r);
      assert(/status=success/.test(t), `status 不符: ${t.slice(0, 200)}`);
      assert(sent.length >= 2 && sent.every(([ch, p]) => ch === 'powershell-data' && typeof p === 'string'), `send 形状不对: ${JSON.stringify(sent).slice(0, 200)}`);
      assert(/^\r\nPS> 'STREAM-1'; Start-Sleep -Milliseconds 300; 'STREAM-2'\r\n$/.test(sent[0][1]), `首个 send 应为 "\r\nPS> <命令>\r\n" 头: ${JSON.stringify(sent[0])}`);
      assert(hook.length >= 1 && hook.every((e) => e && typeof e.chunk === 'string'), `onChunk 事件形状不对: ${JSON.stringify(hook[0])}`);
      assert(/STREAM-2/.test(sent.map((s) => s[1]).join('')), 'GUI 流里没有命令输出');
    } finally { restore(); }
    return `${sent.length} sends, ${hook.length} onChunk events`;
  });

  await test('D4 headless (no Electron → no confirm channel): iex → rejected, NOT executed, hint to use tool_password', async () => {
    const r = await processToolCall({ command: "iex '1+1'" });
    const t = textOf(r);
    assert(r.meta.status === 'rejected', `status=${r.meta.status}`);
    assert(/reason=auth/.test(t) && /--- security ---/.test(t), `缺少 security 段: ${t.slice(0, 300)}`);
    assert(!/^\s*2\s*$/m.test(stdoutSection(t)), '命令被执行了');
    assert(/没有可用的交互确认通道/.test(t) && /tool_password/.test(t), `缺少无桌面提示: ${t.slice(-300)}`);
  });

  await test('D5 mock confirm → synthetic success with 授权原因 / AdminConfirm notes (never executes here)', async () => {
    const seen = [];
    const restore = PLUGIN._setBridge({ confirm: async (cmd) => { seen.push(cmd); return { cancelled: false, output: 'CONFIRMED-OUT' }; } });
    try {
      const r = await processToolCall({ command: "iex '1+1'" });
      const t = textOf(r);
      assert(seen.length === 1 && seen[0] === "iex '1+1'", `confirm 参数不对: ${JSON.stringify(seen)}`);
      assert(r.meta.status === 'success' && r.meta.exitCode === null, `meta: ${JSON.stringify(r.meta)}`);
      assert(/已由用户本机确认授权/.test(t) && /CONFIRMED-OUT/.test(stdoutSection(t)), `文本不符: ${t}`);
      assert(/授权原因: .*auth-required: iex '1\+1'/.test(t) || /授权原因:/.test(t), `缺少授权原因: ${t}`);
      assert(/AdminConfirm\.py 在用户确认后执行/.test(t), '缺少 AdminConfirm 说明');
    } finally { restore(); }
  });

  await test('D6 mock confirm cancelled → rejected, 用户取消 note, not executed', async () => {
    const restore = PLUGIN._setBridge({ confirm: async () => ({ cancelled: true, output: '用户取消了操作。' }) });
    try {
      const r = await processToolCall({ command: "iex '1+1'" });
      const t = textOf(r);
      assert(r.meta.status === 'rejected', `status=${r.meta.status}`);
      assert(/用户取消了授权，命令未执行/.test(t), `缺少取消说明: ${t.slice(-200)}`);
      assert(!/用户取消了操作/.test(t), '取消时不应把确认脚本的输出当作命令输出');
    } finally { restore(); }
  });

  await test('D7 tool_password: correct → iex executed by core; wrong → rejected', async () => {
    const okR = await processToolCall({ command: "iex '1+1'", tool_password: process.env.DECRYPTED_AUTH_CODE });
    assert(okR.meta.status === 'success' && /^2\s*$/m.test(stdoutSection(textOf(okR))), `正确口令应执行: ${textOf(okR)}`);
    const badR = await processToolCall({ command: "iex '2+2'", tool_password: 'wrong-password' });
    assert(badR.meta.status === 'rejected', `错误口令应拒绝: ${JSON.stringify(badR.meta)}`);
    assert(!/\b4\b/.test(stdoutSection(textOf(badR))), '错误口令下命令被执行了');
  });

  await test('D8 invalid executionType → usage + error text (no throw, nothing executed)', async () => {
    const r = await processToolCall({ command: "'NOPE'", executionType: 'sideways' });
    const t = textOf(r);
    assert(/无效的参数 executionType="sideways"/.test(t) && /未提供任何有效的 command 参数/.test(t), `文本不符: ${t.slice(0, 200)}`);
    assert(!/NOPE\s*$/m.test(stdoutSection(t)), '不应执行');
  });

  await test('D9 requireAdmin → mock adminRun (no real UAC): success text, meta.admin, adminRun called once', async () => {
    const calls = [];
    const restore = PLUGIN._setBridge({ adminRun: async (cmd) => { calls.push(cmd); return { cancelled: false, output: 'ADMIN-OUT' }; }, open: () => true });
    try {
      const r = await processToolCall({ command: "'whoami'", requireAdmin: true });
      const t = textOf(r);
      assert(calls.length === 1 && calls[0] === "'whoami'", `adminRun 调用不对: ${JSON.stringify(calls)}`);
      assert(r.meta && r.meta.admin === true && r.meta.status === 'success', `meta: ${JSON.stringify(r.meta)}`);
      assert(/PowerShell 管理员执行结果/.test(t) && /status=success exit=n\/a/.test(t) && /ADMIN-OUT/.test(t), `文本不符: ${t}`);
    } finally { restore(); }
  });

  await test('D10 requireAdmin + multi-command → error (unsupported), adminRun NOT called', async () => {
    let called = 0;
    const restore = PLUGIN._setBridge({ adminRun: async () => { called++; return { cancelled: false, output: 'x' }; } });
    try {
      const r = await processToolCall({ command1: "'a'", command2: "'b'", requireAdmin: true });
      const t = textOf(r);
      assert(/不支持执行多个命令链/.test(t) && /--- error ---/.test(t), `文本不符: ${t.slice(0, 200)}`);
      assert(called === 0, 'adminRun 不应被调用');
    } finally { restore(); }
  });

  await test('D11 background (in-process parent stays alive) → status=background, then status/read/kill', async () => {
    const id = `dist-bg-kill-${process.pid}`; bgIds.push(id);
    const r = await processToolCall({ command: "'DIST-BG'; Start-Sleep 60", background: true, taskId: id });
    assert(r.meta.status === 'background' && Number.isInteger(r.meta.pid), `meta: ${JSON.stringify(r.meta)}`);
    assert(pidAlive(r.meta.pid), `后台 pid ${r.meta.pid} 不在运行`);
    const st = await processToolCall({ action: 'status', taskId: id });
    assert(st.meta.taskStatus === 'running' && st.meta.running === true, `status: ${JSON.stringify(st.meta)}`);
    const rd = await processToolCall({ action: 'read', taskId: id });
    assert(rd.meta && rd.meta.taskStatus === 'running', `read: ${JSON.stringify(rd.meta)}`);
    // PowerShell 5.1 冷启动有时超过 600 ms（Electron 作 node 时更慢），原来的“固定等 600 ms 再读”是测试自己的时序缺陷
    // （2026-12-09 21:53 在 Electron 下偶发：任务在跑、子进程在，只是还没来得及输出）。改成有界轮询；断言不变：
    // 任务还在跑，输出就必须出现；轮询到结束仍没有 → 照样失败。
    let rd2 = rd; let polls = 0;
    for (let i = 0; i < 30; i++) {
      await sleep(300); polls++;
      rd2 = await processToolCall({ action: 'read', taskId: id, readBytes: 4096 });
      if (/DIST-BG/.test(rd2.meta ? textOf(rd2) : '')) break;
      if (rd2.meta && rd2.meta.taskStatus !== 'running') break;
    }
    assert(/DIST-BG/.test(rd2.meta ? textOf(rd2) : ''), `read 未读到输出（轮询 ${polls} 次）: ${textOf(rd2)}`);
    const kl = await processToolCall({ action: 'kill', taskId: id });
    assert(kl.meta.taskStatus === 'stopped' && kl.meta.running === false, `kill: ${JSON.stringify(kl.meta)}`);
    await sleep(300);
    assert(!pidAlive(r.meta.pid), 'kill 后进程仍在运行');
    const st2 = await processToolCall({ action: 'status', taskId: id });
    assert(st2.meta.taskStatus === 'stopped', `kill 后 status: ${JSON.stringify(st2.meta)}`);
    return `output visible after ${polls} poll(s) of 300 ms`;
  });

  await test('D12 background natural exit → status shows taskStatus=exited exit=0', async () => {
    const id = `dist-bg-exit-${process.pid}`; bgIds.push(id);
    await processToolCall({ command: "'DIST-BG2'", background: true, taskId: id });
    let st;
    for (let i = 0; i < 20; i++) { await sleep(300); st = await processToolCall({ action: 'status', taskId: id }); if (st.meta.taskStatus !== 'running') break; }
    const t = textOf(st);
    assert(/taskStatus=exited/.test(t) && /running=false/.test(t), `status 不符: ${t}`);
    assert(/exit=0\b/.test(t), `退出码应为 0: ${t}`);
    const rd = await processToolCall({ action: 'read', taskId: id });
    assert(/DIST-BG2/.test(textOf(rd)), `read 未读到输出: ${textOf(rd)}`);
  });

  await test('D13 action with unknown taskId → status=error errorType=unknownTask (no throw)', async () => {
    const r = await processToolCall({ action: 'status', taskId: 'no-such-task-xyz' });
    assert(r.meta.status === 'error' && r.meta.taskStatus === null, `meta: ${JSON.stringify(r.meta)}`);
    assert(/未找到后台任务/.test(textOf(r)), `文本不符: ${textOf(r)}`);
  });

  await test('D14 collectCommands order + _setBridge restore', async () => {
    assert.deepStrictEqual(PLUGIN.collectCommands({ commands: ['c'], command: 'a', command1: 'b1', command3: 'b3', command2: 'b2' }), ['c', 'a', 'b1', 'b2', 'b3']);
    const before = PLUGIN._bridge.confirm;
    const restore = PLUGIN._setBridge({ confirm: async () => ({ cancelled: true }) });
    assert(typeof PLUGIN._bridge.confirm === 'function', '注入后 confirm 应为函数');
    restore();
    assert(PLUGIN._bridge.confirm === before, 'restore 未还原');
    assert(PLUGIN.PLUGIN_VERSION === '3.0.0' && core.CORE_VERSION === '1.4.1', '版本号不符');
    let e = null; try { e = require('electron'); } catch (_) { e = null; }
    assert(e === null || e === undefined || typeof e === 'string', '纯 node 下不得得到 Electron GUI 对象（测试不得打开窗口）');
  });

  await test('D15 duplicate taskId while running → status=error errorType=taskIdBusy, original task untouched; kill after stop → killed=false', async () => {
    const id = `dist-bg-dup-${process.pid}`; bgIds.push(id);
    const r = await processToolCall({ command: "'DIST-DUP-1'; Start-Sleep 60", background: true, taskId: id });
    assert(r.meta.status === 'background', `start: ${JSON.stringify(r.meta)}`);
    try {
      const d = await processToolCall({ command: "'DIST-DUP-2'", background: true, taskId: id });
      assert(d.meta && d.meta.status === 'error' && d.meta.errorType === 'taskIdBusy' && d.meta.taskId === id, `dup meta: ${JSON.stringify(d.meta)}`);
      assert(/--- error ---[\s\S]*taskId 已被运行中的任务占用/.test(textOf(d)), `dup text: ${textOf(d).slice(-300)}`);
      const st = await processToolCall({ action: 'status', taskId: id });
      assert(st.meta.taskStatus === 'running' && st.meta.running === true && st.meta.pid === r.meta.pid, `original task changed: ${JSON.stringify(st.meta)}`);
    } finally { await killIfRunning(id); }
    const kl = await processToolCall({ action: 'kill', taskId: id });
    assert(kl.meta.killed === false && kl.meta.taskStatus === 'stopped', `kill on stopped task: ${JSON.stringify(kl.meta)}`);
    assert(kl.meta.childPid === null || Number.isInteger(kl.meta.childPid), `childPid meta: ${JSON.stringify(kl.meta)}`);
  });

  await test('D16 runtime (node or Electron run-as-node): background sitter really lives, PS output visible, kill removes sitter + powershell', async () => {
    const id = `dist-bg-rt-${process.pid}`; bgIds.push(id);
    const runtime = process.versions.electron ? `electron ${process.versions.electron} as node ${process.version}` : `node ${process.version}`;
    const r = await processToolCall({ command: "'DIST-RT-' + $PSVersionTable.PSVersion.ToString(); Start-Sleep 60", background: true, taskId: id });
    assert(r.meta.status === 'background' && Number.isInteger(r.meta.pid), `start meta: ${JSON.stringify(r.meta)}`);
    // 保姆进程若拿不到 node 行为（Electron 宿主下未设 ELECTRON_RUN_AS_NODE=1）会立刻退出：1.5 s 后必须仍在运行
    await sleep(1500);
    const st = await processToolCall({ action: 'status', taskId: id });
    assert(st.meta.taskStatus === 'running' && st.meta.running === true, `sitter not running under ${runtime}: ${textOf(st)}`);
    assert(Number.isInteger(st.meta.childPid) && st.meta.childPid > 0, `childPid 未上报: ${JSON.stringify(st.meta)}`);
    const rd = await processToolCall({ action: 'read', taskId: id, readBytes: 4096 });
    assert(/DIST-RT-5\.1/.test(textOf(rd)), `no powershell output under ${runtime}: ${textOf(rd).slice(0, 400)}`);
    const kl = await processToolCall({ action: 'kill', taskId: id });
    assert(kl.meta.killed === true && kl.meta.taskStatus === 'stopped', `kill: ${JSON.stringify(kl.meta)}`);
    await sleep(400);
    assert(!pidAlive(r.meta.pid), `保姆进程 ${r.meta.pid} 仍存活`);
    assert(!pidAlive(st.meta.childPid), `powershell 子进程 ${st.meta.childPid} 仍存活`);
    return runtime;
  });

  await test('D17 ERR marker present but unparsable → status=error errorType=errorRecords, counts = explicit null (never success, no marker leak)', async () => {
    // 利用脚本内变量伪造一枚“出现了但解析不出”的 ERR 标记，模拟标记行被截断的情形
    const r = await processToolCall({ command: "Write-Output ('__VCP_ERR__' + $__uuid + '{broken'); 'after-fake'" });
    const t = textOf(r);
    assert(/^status=error exit=0 time=\d+ms/m.test(t), `标记解析不出时不得报 success: ${t.slice(0, 300)}`);
    assert(/标记行不完整.*错误数量未知，按出错处理/.test(t), '应说明“标记行不完整，错误数量未知，按出错处理”');
    const shown = t.replace(/--- commands ---\r?\n(?:\[\d+\] [^\n]*(?:\n|$))+/, ''); // --- commands --- 段回显命令原文，不在检查范围
    assert(!/__VCP_|after-fake/.test(shown), `标记不得泄漏到正文: ${shown.slice(0, 400)}`);
    assert(r.meta.status === 'error' && r.meta.errorType === 'errorRecords', `meta: ${JSON.stringify(r.meta)}`);
    // 数量未知 = 显式 null（字段存在），和“没有错误记录”（0）区分开
    assert(Object.prototype.hasOwnProperty.call(r.meta, 'errorCount') && r.meta.errorCount === null, `errorCount 应为显式 null: ${JSON.stringify(r.meta)}`);
    assert(Object.prototype.hasOwnProperty.call(r.meta, 'errorCounts') && r.meta.errorCounts === null, `errorCounts 应为显式 null: ${JSON.stringify(r.meta)}`);
    assert(r.meta.suppressedErrorCount === undefined && r.meta.suppressedErrorCounts === undefined, `数量未知时不应带 suppressed 字段: ${JSON.stringify(r.meta)}`);
  });

  await test('D18 shown + suppressed errors → suppressedErrorCount / suppressedErrorCounts in meta; absent when nothing was suppressed', async () => {
    const r = await processToolCall({ command: "Get-ChildItem -LiteralPath 'C:\\__vcp_no_such_dir_xyz__' -ErrorAction SilentlyContinue | Out-Null; 'D18-OK'" });
    assert(r.meta.status === 'success' && r.meta.exitCode === 0 && r.meta.errorCount === 0 && JSON.stringify(r.meta.errorCounts) === '[0]', `meta: ${JSON.stringify(r.meta)}`);
    assert(r.meta.suppressedErrorCount === 1 && JSON.stringify(r.meta.suppressedErrorCounts) === '[1]', `suppressed meta: ${JSON.stringify(r.meta)}`);
    assert(/另有 1 条错误被命令显式压掉/.test(textOf(r)) && /D18-OK/.test(textOf(r)), `文本不符: ${textOf(r).slice(0, 400)}`);
    const clean = await processToolCall({ command: "'D18-CLEAN'" });
    assert(clean.meta.status === 'success' && clean.meta.suppressedErrorCount === undefined && clean.meta.suppressedErrorCounts === undefined, `无压掉错误时不应带 suppressed 字段: ${JSON.stringify(clean.meta)}`);
  });

  await test('D19 legacy requireAdmin:"<code>" (string) counts as the authorization code; wrong code still rejected; requireAdmin:true still takes the UAC path', async () => {
    const code = process.env.DECRYPTED_AUTH_CODE;
    const good = await processToolCall({ command: 'cmd /c echo DIST-D19', requireAdmin: code });
    assert(good.meta.status === 'success' && /DIST-D19/.test(textOf(good)), `正确授权码应执行: ${JSON.stringify(good.meta)} ${textOf(good).slice(0, 300)}`);
    const bad = await processToolCall({ command: 'cmd /c echo DIST-D19', requireAdmin: 'wrong-code' });
    assert(bad.meta.status === 'rejected' && !/DIST-D19/.test(stdoutSection(textOf(bad))), `错误授权码必须拒绝执行: ${JSON.stringify(bad.meta)}`);
    let calls = 0;
    const restore = PLUGIN._setBridge({ adminRun: async () => { calls++; return { cancelled: false, output: 'ADMIN' }; } });
    try {
      const r = await processToolCall({ command: "'whoami'", requireAdmin: true });
      assert(calls === 1 && r.meta && r.meta.admin === true, `requireAdmin:true 仍应走 UAC 通道: ${JSON.stringify(r.meta)}`);
    } finally { restore(); }
  });

  await test('D20 honest auth-failure text (core 1.4.1): wrong code while DECRYPTED_AUTH_CODE exists → "不一致" (never "没有可用的"); rejected → stdoutBytes=0; no auth note when not warranted', async () => {
    const bad = await processToolCall({ command: 'cmd /c echo DIST-D20', requireAdmin: 'wrong-code' });
    const t = textOf(bad);
    assert(bad.meta.status === 'rejected' && bad.meta.errorType === 'auth', `meta: ${JSON.stringify(bad.meta)}`);
    assert(/与 DECRYPTED_AUTH_CODE 不一致，授权未通过/.test(t), `应说明“密码与授权码不一致”: ${t.slice(-320)}`);
    assert(!/没有可用的 DECRYPTED_AUTH_CODE/.test(t), `进程里明明有授权码，不能说“没有可用的”: ${t.slice(-320)}`);
    assert(bad.meta.stdoutBytes === 0, `被拒绝的命令没有任何输出，stdoutBytes 应为 0: ${JSON.stringify(bad.meta)}`);
    const bad2 = await processToolCall({ command: "iex 'DIST-D20'", tool_password: 'wrong-password' });
    assert(bad2.meta.status === 'rejected' && bad2.meta.stdoutBytes === 0 && /与 DECRYPTED_AUTH_CODE 不一致，授权未通过/.test(textOf(bad2)), `tool_password 路径同样要如实说明: ${JSON.stringify(bad2.meta)} ${textOf(bad2).slice(-320)}`);
    // 命令不需要授权 + 错误的授权码：照常执行，成功的结果上不再挂一句“无法完成授权”（1.4.0 及之前会挂）
    const ok = await processToolCall({ command: "'DIST-D20-OK'", requireAdmin: 'wrong-code' });
    assert(ok.meta.status === 'success' && /DIST-D20-OK/.test(stdoutSection(textOf(ok))), `不需要授权的命令应照常执行: ${textOf(ok).slice(0, 300)}`);
    assert(!/提供了 tool_password/.test(textOf(ok)), `成功的结果上不该有授权失败说明: ${textOf(ok).slice(-320)}`);
    return `stdoutBytes(rejected)=${bad.meta.stdoutBytes}`;
  });

  // ---- 收尾：结束本测试启动的后台任务、清掉它们在登记表里的条目和日志（只动 dist-bg-* 前缀）、清理桥接 ----
  for (const id of bgIds) await killIfRunning(id);
  try {
    const fs = require('fs');
    const bgDir = path.join(__dirname, 'tmp', 'bg');
    const regFile = path.join(bgDir, 'tasks.json');
    if (fs.existsSync(regFile)) {
      const table = JSON.parse(fs.readFileSync(regFile, 'utf8'));
      for (const id of Object.keys(table.tasks || {})) {
        const t = table.tasks[id] || {};
        if (!/^dist-bg-/.test(id) || (t.state === 'running' && Number.isInteger(t.pid) && pidAlive(t.pid))) continue; // 仍在运行的不动
        delete table.tasks[id];
        try { fs.unlinkSync(path.join(bgDir, `${id}.log`)); } catch (_) { /* ignore */ }
      }
      const tmpFile = `${regFile}.${process.pid}.tmp`;
      fs.writeFileSync(tmpFile, JSON.stringify({ version: 1, tasks: table.tasks || {} }, null, 2), 'utf8');
      fs.renameSync(tmpFile, regFile);
    }
  } catch (_) { /* ignore */ }
  try { PLUGIN.cleanup(); } catch (_) { /* ignore */ }

  const pad = (s, n) => String(s).slice(0, n).padEnd(n);
  console.log('');
  console.log(`${pad('case', 96)}${pad('result', 10)}ms`);
  for (const r of results) console.log(`${pad(r.name, 96)}${pad(r.ok ? 'PASS' : 'FAIL', 10)}${r.ms}`);
  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length}/${results.length} passed${failed.length ? `, FAILED: ${failed.map((f) => f.name).join(' | ')}` : ''}`);
  process.exit(failed.length ? 1 : 0);
})().catch((e) => { console.error('FATAL', e); process.exit(2); });
