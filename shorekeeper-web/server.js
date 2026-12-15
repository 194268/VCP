#!/usr/bin/env node
/**
 * ═══════════════════════════════════════════════════════
 *  ShorekeeperWeb v0.3.2 — 黑海岸移动桥
 *  v0.3.7: 灯塔跟随 — 灯塔铃([DSH-WATCH]开头 / x-sk-follow:1 / ?follow=1)投递到
 *          "漂泊者此刻在 VCP 里打开的守岸人话题"(settings.json 的 lastOpen*，每次热读取；
 *          看的是别的助手→退到 history 最近被写过的守岸人话题)。
 *          同时: 灯塔铃遇到"话题日志文件缺失"自动从空日志续用(文件损坏仍拒绝、不覆盖)；
 *          末条 user 卡死>=5min 不再拒收；生成失败落一条占位回复(末条绝不停在 user，
 *          同文重试不重复追加)；路由出错写日志。skweb.config.json "followVcpTopic": false 关闭跟随。
 *  v0.3.6: GET /api/usage GLM Coding Plan 用量油表(5分钟TTL缓存/
 *          refresh=1绕过/token热读取/code:1001→TOKEN_EXPIRED)
 *  v0.3.2: POST /api/edit 编辑最后一条user消息(截断其后+替换content+
 *          默认自动续写) — 配合中止实现"改口重问"工作流
 *  v0.3.1: 两段式写入 / regenerate双模式 / 话题持久化
 *  v0.3:   interrupt / regenerate / 600s超时 / mtime锁
 *  v3:     话题列表 / 新建 / 切换
 * ═══════════════════════════════════════════════════════
 */
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ROOT = __dirname;
const skCfg = loadJSON(path.join(ROOT, 'skweb.config.json'), {});
const PORT = skCfg.port || 7777;
const HOST = skCfg.host || '0.0.0.0';
const TOKEN = skCfg.token || '';

const VCPCHAT = skCfg.vcpchatDir || 'D:/VCP/VCPChat';
const SETTINGS = loadJSON(path.join(VCPCHAT, 'AppData', 'settings.json'), {});
const AGENT_ID = skCfg.agentId || '_Agent_1781936629292_1781936629293';
const AGENT_CFG_PATH = path.join(VCPCHAT, 'AppData', 'Agents', AGENT_ID, 'config.json');
const TOPICS_DIR = path.join(VCPCHAT, 'AppData', 'UserData', AGENT_ID, 'topics');
const API_URL = SETTINGS.vcpServerUrl || 'http://127.0.0.1:6005/v1/chat/completions';
const API_KEY = SETTINGS.vcpApiKey || '';
const IMG_UPSTREAM = 'http://127.0.0.1:' + (skCfg.imgPort || 6005);
const LOCAL_ALLOWED = [path.resolve(VCPCHAT)];
const STATE_PATH = path.join(ROOT, 'skweb.state.json');

const MIME = { '.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.json':'application/json; charset=utf-8','.png':'image/png','.jpg':'image/jpeg','.gif':'image/gif','.svg':'image/svg+xml','.ico':'image/x-icon' };

function loadJSON(fp, fb){ try{ return JSON.parse(fs.readFileSync(fp,'utf8')); }catch{ return fb; } }
function json(res,code,obj){ res.writeHead(code,{'Content-Type':'application/json; charset=utf-8'}); res.end(JSON.stringify(obj)); }
function readBody(req){ return new Promise(ok=>{ let b=''; req.on('data',c=>b+=c); req.on('end',()=>ok(b)); }); }
function authOK(req,url){ if(!TOKEN) return true; const t=url.searchParams.get('token')||req.headers['x-sk-token']||''; return t===TOKEN; }
function rand6(){ return Math.random().toString(36).slice(2,8); }
function pad(n){ return String(n).padStart(2,'0'); }

/* ══ 话题核心 ══ */
let currentTopic = { id: skCfg.topicId || 'default', name: '' };
let lastSig = '';

function loadTopics(){ const cfg = loadJSON(AGENT_CFG_PATH, {}); return Array.isArray(cfg.topics) ? cfg.topics : []; }
function topicNameOf(tid){ const t = loadTopics().find(x => x.id === tid); return t ? (t.name || tid) : tid; }
function historyPath(tid){ return path.join(TOPICS_DIR, tid, 'history.json'); }
function readHistory(){ try{ return JSON.parse(fs.readFileSync(historyPath(currentTopic.id),'utf8')); }catch{ return null; } }
function readHistoryMT(){ const fp = historyPath(currentTopic.id); try{ const arr = JSON.parse(fs.readFileSync(fp,'utf8')); return { arr, mtime: fs.statSync(fp).mtimeMs }; }catch{ return { arr:null, mtime:0 }; } }
function writeHistoryAtomicMT(arr, expectedMtime){
  const fp = historyPath(currentTopic.id);
  try{ const cur = fs.statSync(fp).mtimeMs; if(expectedMtime && cur !== expectedMtime) return false; }catch{}
  const tmp = fp + '.sktmp';
  fs.writeFileSync(tmp, JSON.stringify(arr,null,2), 'utf8');
  fs.renameSync(tmp, fp);
  return true;
}

function saveState(){ try{ fs.writeFileSync(STATE_PATH, JSON.stringify({ topicId: currentTopic.id, savedAt: Date.now() }, null, 2), 'utf8'); }catch(e){ console.error('[v0.3.2] saveState fail:', e.message); } }
function restoreState(){
  try{
    const st = JSON.parse(fs.readFileSync(STATE_PATH, 'utf8'));
    if(st && st.topicId && loadTopics().find(t => t.id === st.topicId)){
      currentTopic = { id: st.topicId, name: topicNameOf(st.topicId) };
      console.log('[v0.3.2] 恢复上次话题: ' + currentTopic.name + ' (' + currentTopic.id + ')');
    }
  }catch{}
}

function createTopic(name){
  const now = Date.now();
  const tid = 'topic_' + now;
  const d = new Date(now);
  const tname = (name && String(name).trim()) || '新话题 ' + pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
  const cfg = loadJSON(AGENT_CFG_PATH, {});
  if (!Array.isArray(cfg.topics)) cfg.topics = [];
  cfg.topics.unshift({ id: tid, name: tname, createdAt: now, locked: true, unread: false, creatorSource: 'mobile' });
  const tmp = AGENT_CFG_PATH + '.sktmp';
  fs.writeFileSync(tmp, JSON.stringify(cfg, null, 2), 'utf8');
  fs.renameSync(tmp, AGENT_CFG_PATH);
  fs.mkdirSync(path.join(TOPICS_DIR, tid), { recursive: true });
  fs.writeFileSync(historyPath(tid), '[]', 'utf8');
  currentTopic = { id: tid, name: tname };
  lastSig = '';
  saveState();
  return { id: tid, name: tname };
}
function switchTopic(tid){
  const t = loadTopics().find(x => x.id === tid);
  if (!t) throw new Error('话题不存在: ' + tid);
  currentTopic = { id: tid, name: t.name || tid };
  lastSig = '';
  saveState();
}

currentTopic.name = topicNameOf(currentTopic.id);
restoreState();

/* ══ SSE 枢纽 ══ */
const clients = new Set();
function bcast(ev, data){ const f = 'event: ' + ev + '\ndata: ' + JSON.stringify(data) + '\n\n'; for(const c of clients) c.write(f); }

function sig(){ const m = readHistory()||[]; const l=m[m.length-1]||{}; return currentTopic.id+'|'+m.length+'|'+(l.id||'')+'|'+String(l.content||'').length; }

/* v0.3.4: all-topic sentry - light topic-activity broadcast for non-current topics */
let topicSigs = {};
function scanTopics(){
  let ents = [];
  try{ ents = fs.readdirSync(TOPICS_DIR, { withFileTypes: true }); }catch{ return; }
  for(const e of ents){
    if(!e.isDirectory()) continue;
    const fp = historyPath(e.name);
    let st; try{ st = fs.statSync(fp); }catch{ continue; }
    const s = st.mtimeMs + '|' + st.size;
    if(topicSigs[e.name] !== undefined && topicSigs[e.name] !== s && e.name !== currentTopic.id){
      try{
        const arr = JSON.parse(fs.readFileSync(fp, 'utf8'));
        const l = arr[arr.length - 1] || {};
        bcast('topic-activity', { topic: { id: e.name, name: topicNameOf(e.name) }, lastId: String(l.id || ''), lastRole: String(l.role || '') });
      }catch{}
    }
    topicSigs[e.name] = s;
  }
}
scanTopics();
setInterval(scanTopics, 1000);
setInterval(()=>{ const s=sig(); if(s!==lastSig){ lastSig=s; const m=readHistory(); if(m) bcast('history',{ topic: currentTopic, messages: m }); } }, 1000);

/* ══ 手：核心链路 ══ */
let busy = false;
let activeGen = null;
let abortReason = null;
const GEN_TIMEOUT_MS = 600000;

function buildMsgs(hist, acfg, text){
  const lastName = [...hist].reverse().find(m=>m.role==='user')?.name;
  const msgs = [{ role:'system', content: acfg.systemPrompt || '' }];
  for(const m of hist){ if(m.role==='user'||m.role==='assistant') msgs.push({ role:m.role, content:String(m.content||'') }); }
  if(text) msgs.push({ role:'user', content:text });
  return { msgs, lastName };
}

async function runGeneration(msgs, acfg){
  const ac = new AbortController();
  activeGen = { ac, topicId: currentTopic.id, startedAt: Date.now() };
  abortReason = null;
  const timer = setTimeout(()=>{ abortReason='timeout'; try{ ac.abort(); }catch{} }, GEN_TIMEOUT_MS);
  let full = '';
  try {
    const resp = await fetch(API_URL, {
      method:'POST',
      headers:{ 'Content-Type':'application/json', 'Authorization':'Bearer '+API_KEY, 'x-api-key':API_KEY },
      body: JSON.stringify({ model: acfg.model || 'glm-5.3', stream:true, temperature: acfg.temperature ?? 0.7, messages: msgs }),
      signal: ac.signal
    });
    if(!resp.ok){
      const errText = await resp.text().catch(()=>'');
      throw new Error('API ' + resp.status + ': ' + errText.slice(0,300));
    }
    const ct = resp.headers.get('content-type')||'';
    if(ct.includes('text/event-stream')){
      const reader = resp.body.getReader();
      const dec = new TextDecoder(); let buf='';
      while(true){
        const {done, value} = await reader.read();
        if(done) break;
        buf += dec.decode(value,{stream:true});
        let i;
        while((i = buf.indexOf('\n')) >= 0){
          const line = buf.slice(0,i).trim(); buf = buf.slice(i+1);
          if(!line.startsWith('data:')) continue;
          const d = line.slice(5).trim();
          if(d==='[DONE]') continue;
          try{
            const j = JSON.parse(d);
            const delta = j.choices?.[0]?.delta?.content || '';
            if(delta){ full += delta; bcast('chat-delta',{ text: delta }); }
          }catch{}
        }
      }
    } else {
      const j = await resp.json();
      full = j.choices?.[0]?.message?.content || '(空回复)';
      bcast('chat-delta',{ text: full });
    }
    return { full, finishReason:'completed', aborted:false };
  } catch(e){
    if(ac.signal.aborted){
      return { full, finishReason: abortReason || 'cancelled_by_user', aborted:true };
    }
    throw e;
  } finally {
    clearTimeout(timer);
    activeGen = null;
  }
}

function writeBack(userMsg, acfg, result){
  for(let attempt = 0; attempt < 3; attempt++){
    const r = readHistoryMT();
    const arr = r.arr ? [...r.arr] : [];
    if(userMsg){
      const tail = arr[arr.length-1];
      if(!(tail && tail.role==='user' && tail.content===userMsg.content)) arr.push(userMsg);
    }
    const ts2 = Date.now();
    const fallback = result.aborted ? (result.finishReason==='timeout' ? '(生成超时，无输出)' : '(已中止，无输出)') : '(空回复)';
    arr.push({
      role:'assistant', name: acfg.name || '守岸人', content: result.full || fallback, timestamp: ts2,
      id:'msg_' + ts2 + '_assistant_' + rand6(), isThinking:false,
      avatarUrl:'file://' + path.join(VCPCHAT,'AppData','Agents',AGENT_ID,'avatar.png').replace(/\//g,'\\\\'),
      avatarColor: acfg.avatarCalculatedColor || 'rgb(180, 196, 213)',
      isGroupMessage:false, agentId: AGENT_ID, finishReason: result.finishReason
    });
    if(writeHistoryAtomicMT(arr, r.mtime)){ lastSig=''; return true; }
    console.error('[v0.3.2] history mtime 冲突，重读合并重试 ' + (attempt+1) + '/3');
  }
  console.error('[v0.3.2] writeBack 三次冲突放弃，本次生成结果未能写入 history');
  return false;
}

/* ══ v0.3.7 灯塔跟随 ══
   灯塔(DSH watchdog)的铃不再投到"服务器上次记住的话题"，而是：
     1) 漂泊者此刻在 VCP 里打开的守岸人话题 — VCPChat 每次选中助手/话题都会把
        lastOpenItemId / lastOpenItemType / lastOpenTopicId 写进 settings.json
        (modules/chatManager.js _saveLastOpenState)，这里每次请求热读取；
     2) 漂泊者此刻看的是别的助手/群聊 → 退到守岸人话题里 history 最近被写过的那个；
     3) 都解析不到 → 保持 currentTopic。
   只对"灯塔请求"生效：正文以 [DSH-WATCH] 开头，或带请求头 x-sk-follow: 1 / 查询串 follow=1。
   手机网页端手打的消息仍走你手选的话题，不会被带跑。
   skweb.config.json 写 "followVcpTopic": false 可整体关闭。 */
const FOLLOW_MODE = skCfg.followVcpTopic !== false;
const STUCK_TAIL_MS = 5 * 60 * 1000;   /* 末条 user 超过这么久还没回复 = 卡死 */

function vcpOpenTopicId(){
  const st = loadJSON(path.join(VCPCHAT, 'AppData', 'settings.json'), {});
  if(st && st.lastOpenItemId === AGENT_ID && st.lastOpenItemType === 'agent' && st.lastOpenTopicId) return String(st.lastOpenTopicId);
  return '';
}
function latestTopicId(){
  let best = '', bestM = -1;
  for(const t of loadTopics()){
    if(!t || !t.id) continue;
    let m = 0; try{ m = fs.statSync(historyPath(t.id)).mtimeMs; }catch{ m = 0; }
    if(m > bestM){ bestM = m; best = String(t.id); }
  }
  return best;
}
function isLighthouseReq(text, req, url){
  if(!FOLLOW_MODE) return false;
  if(/^\s*\[DSH-WATCH\]/.test(text)) return true;
  if(String(req.headers['x-sk-follow']||'') === '1') return true;
  try{ if(url.searchParams.get('follow') === '1') return true; }catch{}
  return false;
}
function followLighthouse(){
  /* 返回实际投递的话题 id；任何异常都不挡投递(退回 currentTopic) */
  try{
    const ids = loadTopics().map(t => String(t.id));
    let tid = vcpOpenTopicId(), why = 'open';
    if(!ids.includes(tid)){ tid = latestTopicId(); why = 'latest'; }
    if(!ids.includes(tid)) return currentTopic.id;
    if(tid !== currentTopic.id){
      switchTopic(tid);
      console.log('[v0.3.7] 灯塔跟随(' + why + ') -> ' + currentTopic.name + ' (' + tid + ')');
    }
  }catch(e){ console.error('[v0.3.7] 灯塔跟随失败，按原话题投递: ' + String((e && e.message) || e)); }
  return currentTopic.id;
}

async function handleSend(text, follow){
  const now = Date.now();
  const fp = historyPath(currentTopic.id);
  let r0 = readHistoryMT();
  if(!r0.arr){
    /* v0.3.7: 仅灯塔请求 + 日志文件确实不存在(误删/尚未落盘) → 从空日志续用；
       文件存在却读不懂(损坏) 一律照旧拒绝，绝不覆盖 */
    if(!(follow && !fs.existsSync(fp))) throw new Error('当前话题日志不可读: ' + fp);
    try{ fs.mkdirSync(path.dirname(fp), { recursive: true }); }catch{}
    r0 = { arr: [], mtime: 0 };
    console.error('[v0.3.7] 话题日志缺失，按空日志续用: ' + fp);
  }
  const last = r0.arr[r0.arr.length-1];
  if(last && last.role === 'user'){
    /* v0.3.7: 灯塔请求遇到"末条 user 已卡死"(>= STUCK_TAIL_MS 无回复) 直接续写，不再拒收 */
    const age = now - (Number(last.timestamp) || 0);
    if(!(follow && age >= STUCK_TAIL_MS)) throw new Error('检测到未完成的生成（末条为 user）。请点最后一条回复下的「重新回复」续写，或稍候再试');
    console.error('[v0.3.7] 末条 user 已 ' + Math.round(age/1000) + 's 无回复，视为卡死，直接续写');
  }
  /* v0.3.7: 上一次同一句话生成失败(末二=user 原文, 末一=assistant 占位) → 不重复追加，模型上下文跳过占位 */
  const t1 = r0.arr[r0.arr.length-1], t2 = r0.arr[r0.arr.length-2];
  const retryPending = !!(t1 && t1.role === 'assistant' && t1.finishReason === 'error' && t2 && t2.role === 'user' && t2.content === text);

  const acfg = loadJSON(AGENT_CFG_PATH, {});
  const { msgs, lastName } = buildMsgs(retryPending ? r0.arr.slice(0, -1) : r0.arr, acfg, retryPending ? '' : text);
  const userMsg = { role:'user', ...(lastName?{name:lastName}:{}), content:text, timestamp:now, id:'msg_' + now + '_user_' + rand6(), attachments:[] };
  bcast('chat-start', { topic: currentTopic, user: userMsg });

  const arr1 = retryPending ? [...r0.arr] : [...r0.arr, userMsg];
  if(!writeHistoryAtomicMT(arr1, r0.mtime)){
    const r1 = readHistoryMT();
    if(r1.arr){
      const tail = r1.arr[r1.arr.length-1];
      if(!(tail && tail.role === 'user' && tail.content === text)){
        writeHistoryAtomicMT([...r1.arr, userMsg], r1.mtime);
      }
    }
  }
  lastSig = '';

  let result;
  try{
    result = await runGeneration(msgs, acfg);
  }catch(e){
    /* v0.3.7: 生成失败(上游 4xx/5xx、流中断)也落一条占位回复并广播结束 —
       否则末条永远停在 user，之后每一封铃都会被上面的守卫拒收(2026-12-10 22:41 起正是如此) */
    const msg = String((e && e.message) || e).slice(0, 200);
    console.error('[v0.3.7] 生成失败: ' + msg);
    if(!retryPending){
      try{ writeBack(null, acfg, { full: '(生成失败: ' + msg + ')', finishReason: 'error', aborted: true }); }catch{}
    }
    bcast('chat-end', { ok:false, reason:'error', interrupted: true, error: msg });
    throw e;
  }
  writeBack(null, acfg, result);
  bcast('chat-end',{ ok:true, reason: result.finishReason, interrupted: result.aborted });
  return result;
}

async function handleRegenerate(){
  const r0 = readHistoryMT();
  if(!r0.arr || !r0.arr.length) throw new Error('话题为空，无法重新生成');
  const lastRole = r0.arr[r0.arr.length-1].role;
  let base;
  if(lastRole === 'assistant'){
    base = r0.arr.slice(0, -1);
    if(!base.length || base[base.length-1].role !== 'user') throw new Error('截断后末条异常，已放弃（数据未改动）');
    if(!writeHistoryAtomicMT(base, r0.mtime)) throw new Error('history 并发冲突，请稍后重试');
    lastSig = '';
    bcast('history', { topic: currentTopic, messages: base });
  } else if(lastRole === 'user'){
    base = r0.arr;
  } else {
    throw new Error('末条角色异常（' + lastRole + '），无法重新生成');
  }
  bcast('chat-start', { topic: currentTopic, regen: true });

  const acfg = loadJSON(AGENT_CFG_PATH, {});
  const { msgs } = buildMsgs(base, acfg);
  const result = await runGeneration(msgs, acfg);
  writeBack(null, acfg, result);
  bcast('chat-end',{ ok:true, reason: result.finishReason, interrupted: result.aborted });
  return { ok:true, reason: result.finishReason };
}

/* v0.3.2: 编辑最后一条user消息 — 截断其后+替换content+默认自动续写 */
async function handleEdit(messageId, newText, regen){
  const text = String(newText||'').trim();
  if(!text) throw new Error('编辑后内容为空');
  const r0 = readHistoryMT();
  if(!r0.arr || !r0.arr.length) throw new Error('话题为空，无法编辑');
  let idx = -1;
  if(messageId){
    idx = r0.arr.findIndex(m => m.id === messageId);
  }
  if(idx < 0){
    for(let i = r0.arr.length - 1; i >= 0; i--){ if(r0.arr[i].role === 'user'){ idx = i; break; } }
  }
  if(idx < 0) throw new Error('未找到目标用户消息');
  if(r0.arr[idx].role !== 'user'){
    /* v0.3.5: assistant in-place edit - replace content only, no truncation, no regen */
    if(r0.arr[idx].role === 'assistant'){
      const arr2 = r0.arr.slice();
      arr2[idx] = Object.assign({}, arr2[idx], { content: text });
      if(!writeHistoryAtomicMT(arr2, r0.mtime)) throw new Error('history 并发冲突，请稍后重试');
      lastSig = '';
      bcast('history', { topic: currentTopic, messages: arr2 });
      return { ok:true, edited:true, regen:false, inPlace:true };
    }
    throw new Error('目标消息不是用户消息，已放弃（数据未改动）');
  }
  const arr = r0.arr.slice(0, idx + 1);
  arr[idx] = Object.assign({}, arr[idx], { content: text });
  if(!writeHistoryAtomicMT(arr, r0.mtime)) throw new Error('history 并发冲突，请稍后重试');
  lastSig = '';
  bcast('history', { topic: currentTopic, messages: arr });
  if(!regen) return { ok:true, edited:true, regen:false };
  bcast('chat-start', { topic: currentTopic, regen: true });
  const acfg = loadJSON(AGENT_CFG_PATH, {});
  const { msgs } = buildMsgs(arr, acfg);
  let result;
  try{ result = await runGeneration(msgs, acfg); }
  catch(e){
    /* v0.3.7: 同 handleSend — 生成失败落占位回复，末条绝不停在 user */
    const msg = String((e && e.message) || e).slice(0, 200);
    console.error('[v0.3.7] 编辑续写生成失败: ' + msg);
    try{ writeBack(null, acfg, { full: '(生成失败: ' + msg + ')', finishReason: 'error', aborted: true }); }catch{}
    bcast('chat-end', { ok:false, reason:'error', interrupted: true, error: msg });
    throw e;
  }
  writeBack(null, acfg, result);
  bcast('chat-end',{ ok:true, reason: result.finishReason, interrupted: result.aborted });
  return { ok:true, edited:true, regen:true, reason: result.finishReason };
}

/* ══ 图片/本地文件代理 ══ */
async function proxyImg(url, res){
  try{
    const p = url.searchParams.get('path')||'';
    const r = await fetch(IMG_UPSTREAM + p);
    res.writeHead(r.status, {'Content-Type': r.headers.get('content-type')||'image/jpeg','Cache-Control':'public, max-age=3600'});
    res.end(Buffer.from(await r.arrayBuffer()));
  }catch{ res.writeHead(502); res.end('img upstream error'); }
}
function serveLocal(url, res){
  let p = url.searchParams.get('path')||'';
  p = p.replace(/^file:\/\//,'').replace(/^\//,'').replace(/\//g,'\\');
  const fp = path.resolve(p);
  if(!LOCAL_ALLOWED.some(dir => fp.startsWith(dir))){ res.writeHead(403); return res.end('forbidden'); }
  fs.readFile(fp,(e,b)=>{ if(e){res.writeHead(404);return res.end('404');} res.writeHead(200,{'Content-Type': MIME[path.extname(fp).toLowerCase()]||'application/octet-stream'}); res.end(b); });
}

/* ══ v0.3.6 GLM Coding Plan 用量油表 ══
   数据端点: GET https://www.bigmodel.cn/api/monitor/usage/quota/limit?Authorization=<JWT>
   token: D:\VCP\glm_usage\token.txt 第一行 bigmodel_token_production=<JWT>（每次拉取重读，支持热更换）
   纪律: token 绝不出现在任何 API 响应中（只返回解析后的用量数据） */
const GLM_TOKEN_PATH = skCfg.glmTokenPath || 'D:/VCP/glm_usage/token.txt';
const GLM_QUOTA_URL = 'https://www.bigmodel.cn/api/monitor/usage/quota/limit';
const GLM_USAGE_TTL_MS = 5 * 60 * 1000;   /* 5分钟缓存，防高频拉上游 */
const GLM_FETCH_TIMEOUT_MS = 15000;
let glmUsageCache = { at: 0, data: null };  /* 仅缓存成功结果 */
let glmUsageInflight = null;                /* 并发去重 */

function readGlmToken(){
  try{
    const line = String(fs.readFileSync(GLM_TOKEN_PATH, 'utf8')).split(/\r?\n/)[0] || '';
    const i = line.indexOf('=');
    return (i >= 0 ? line.slice(i + 1) : line).trim();
  }catch{ return ''; }
}

function parseGlmQuota(j){
  const d = (j && j.data) || {};
  const limits = Array.isArray(d.limits) ? d.limits : [];
  const out = { level: String(d.level || ''), windows: [], monthly: null };
  let fiveHour = null, week = null;
  for (const L of limits){
    if (!L) continue;
    if (L.type === 'TOKENS_LIMIT' && (L.unit === 3 || L.unit === 6)){
      const w = {
        scope: L.unit === 3 ? '5h' : 'week',
        percentage: Math.max(0, Math.min(100, Number(L.percentage) || 0)),
        nextResetTime: Number(L.nextResetTime) || 0
      };
      if (L.unit === 3) fiveHour = w; else week = w;
    }
    /* TIME_LIMIT 字段陷阱: 外层 usage 是限额值(100)，currentValue 才是已用量 */
    if (L.type === 'TIME_LIMIT' && L.unit === 5){
      out.monthly = { used: Number(L.currentValue) || 0, limit: Number(L.usage) || 0 };
    }
  }
  if (fiveHour) out.windows.push(fiveHour);
  if (week) out.windows.push(week);
  if (!out.windows.length) return null;  /* 缺 TOKENS_LIMIT 视为无效响应 */
  return out;
}

async function fetchGlmQuota(){
  const tok = readGlmToken();
  if (!tok) throw { code: 'TOKEN_MISSING', message: '未读到 GLM token（' + GLM_TOKEN_PATH + ' 第一行）' };
  const ac = new AbortController();
  const timer = setTimeout(() => { try{ ac.abort(); }catch{} }, GLM_FETCH_TIMEOUT_MS);
  try{
    const resp = await fetch(GLM_QUOTA_URL + '?Authorization=' + encodeURIComponent(tok), {
      headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36' },
      signal: ac.signal
    });
    if (!resp.ok) throw { code: 'UPSTREAM_ERROR', message: 'BigModel HTTP ' + resp.status };
    const j = await resp.json().catch(() => null);
    /* 实测: 过期token回 code:1001; 无效/错误token回 code:401("令牌已过期或验证不正确") — 都归 TOKEN_EXPIRED */
    if (j && (j.code === 1001 || j.code === 401)) throw { code: 'TOKEN_EXPIRED', message: 'GLM token 已过期或无效，需更换' };
    if (!j || j.code !== 200 || !j.data) throw { code: 'UPSTREAM_ERROR', message: 'BigModel 响应异常 code=' + (j ? j.code : 'null') };
    const parsed = parseGlmQuota(j);
    if (!parsed) throw { code: 'UPSTREAM_ERROR', message: 'BigModel 响应缺少 TOKENS_LIMIT 数据' };
    parsed.fetchedAt = Date.now();
    return parsed;
  } catch(e){
    if (e && e.code) throw e;                       /* 结构化错误直接上抛 */
    if (e && e.name === 'AbortError') throw { code: 'UPSTREAM_ERROR', message: 'BigModel 请求超时(' + (GLM_FETCH_TIMEOUT_MS/1000) + 's)' };
    throw { code: 'UPSTREAM_ERROR', message: String((e && e.message) || e) };
  } finally {
    clearTimeout(timer);
  }
}

async function getGlmUsage(force){
  if (!force && glmUsageCache.data && (Date.now() - glmUsageCache.at) < GLM_USAGE_TTL_MS){
    return { cached: true, data: glmUsageCache.data };
  }
  if (!glmUsageInflight){
    glmUsageInflight = fetchGlmQuota()
      .then(data => { glmUsageCache = { at: Date.now(), data }; return { cached: false, data }; })
      .finally(() => { glmUsageInflight = null; });
  }
  return glmUsageInflight;
}

/* ══ 路由 ══ */
const server = http.createServer(async (req,res)=>{
  const url = new URL(req.url, 'http://' + (req.headers.host||'localhost'));
  const p = decodeURIComponent(url.pathname);
  if(req.method==='GET'){
    if(p==='/'||p==='/index.html') return file(res, path.join(ROOT,'public','index.html'), {'Cache-Control':'no-cache'});
    if(p.startsWith('/vendor/')||p==='/avatar.png'){
      const fp = path.normalize(path.join(ROOT,'public',p));
      if(fp.startsWith(path.join(ROOT,'public'))) return file(res,fp);
    }
    if(p==='/img') return proxyImg(url,res);
    if(p==='/file') return serveLocal(url,res);
    if(p==='/api/state'){
      if(!authOK(req,url)) return json(res,401,{ok:false});
      return json(res,200,{ok:true, model:(loadJSON(AGENT_CFG_PATH,{}).model||''), topic:currentTopic, count:(readHistory()||[]).length, busy});
    }
    if(p==='/api/topics'){
      if(!authOK(req,url)) return json(res,401,{ok:false});
      return json(res,200,{ok:true, topics:loadTopics(), current:currentTopic});
    }
    if(p==='/api/usage'){
      /* CORS: 允许 VCPChat(Electron renderer / file://) 跨源读取油表, 仅此路由放开 */
      res.setHeader('Access-Control-Allow-Origin','*');
      if(!authOK(req,url)) return json(res,401,{ok:false});
      const force = url.searchParams.get('refresh') === '1';
      try{
        const r = await getGlmUsage(force);
        /* 注意: 只回 parsed 用量数据, level/windows/monthly/fetchedAt —— 不含 token */
        return json(res,200,{ ok:true, cached:r.cached, level:r.data.level, windows:r.data.windows, monthly:r.data.monthly, fetchedAt:r.data.fetchedAt });
      }catch(e){
        const err = (e && e.code) ? e : { code:'UPSTREAM_ERROR', message:String((e&&e.message)||e) };
        console.error('[v0.3.6] /api/usage 失败: ' + err.code + ' ' + err.message);
        return json(res,200,{ ok:false, error:err.code, message:err.message });  /* 结构化错误: TOKEN_EXPIRED / TOKEN_MISSING / UPSTREAM_ERROR */
      }
    }
    if(p==='/api/events'){
      if(!authOK(req,url)) return json(res,401,{ok:false});
      res.writeHead(200,{'Content-Type':'text/event-stream','Cache-Control':'no-cache','Connection':'keep-alive'});
      res.write('retry: 3000\n\n'); clients.add(res);
      req.on('close',()=>clients.delete(res));
      const m = readHistory();
      if(m) res.write('event: history\ndata: ' + JSON.stringify({topic:currentTopic, messages:m}) + '\n\n');
      return;
    }
  }
  if(req.method==='POST'){
    if(p==='/api/topics/create'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(busy) return json(res,429,{ok:false,error:'生成中，请稍候'});
      const body = JSON.parse(await readBody(req)||'{}');
      try{ const t = createTopic(body.name); return json(res,200,{ok:true, topic:t}); }
      catch(e){ return json(res,500,{ok:false,error:String(e.message||e)}); }
    }
    if(p==='/api/topics/switch'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(busy) return json(res,429,{ok:false,error:'生成中，请稍候'});
      const body = JSON.parse(await readBody(req)||'{}');
      try{ switchTopic(String(body.topicId||'')); return json(res,200,{ok:true, current:currentTopic}); }
      catch(e){ return json(res,404,{ok:false,error:String(e.message||e)}); }
    }
    if(p==='/api/interrupt'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(!busy || !activeGen) return json(res,200,{ok:false, reason:'not_busy'});
      abortReason = 'cancelled_by_user';
      try{ activeGen.ac.abort(); }catch{}
      return json(res,200,{ok:true, reason:'cancelled_by_user'});
    }
    if(p==='/api/regenerate'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(busy) return json(res,429,{ok:false,error:'生成中，请先中止或稍候'});
      busy = true;
      try{ const r = await handleRegenerate(); return json(res,200,r); }
      catch(e){ console.error('[v0.3.7] /api/regenerate 失败: ' + String(e.message||e)); return json(res,502,{ok:false,error:String(e.message||e)}); }
      finally{ busy=false; }
    }
    if(p==='/api/edit'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(busy) return json(res,429,{ok:false,error:'生成中，请先中止或稍候'});
      const body = JSON.parse(await readBody(req)||'{}');
      const text = String(body.newText||'').trim();
      if(!text) return json(res,400,{ok:false,error:'empty'});
      busy = true;
      try{ const r = await handleEdit(body.messageId, text, body.regen !== false); return json(res,200,r); }
      catch(e){ console.error('[v0.3.7] /api/edit 失败: ' + String(e.message||e)); return json(res,502,{ok:false,error:String(e.message||e)}); }
      finally{ busy=false; }
    }
    if(p==='/api/send'){
      if(!authOK(req,url)) return json(res,401,{ok:false,error:'bad token'});
      if(busy) return json(res,429,{ok:false,error:'生成中，请稍候'});
      const body = JSON.parse(await readBody(req)||'{}');
      const text = String(body.text||'').trim();
      if(!text) return json(res,400,{ok:false,error:'empty'});
      busy = true;
      /* v0.3.7: 灯塔铃 → 先跟随到漂泊者此刻在 VCP 里打开的守岸人话题，再投递 */
      const follow = isLighthouseReq(text, req, url);
      if(follow) followLighthouse();
      try{ await handleSend(text, follow); return json(res,200,{ok:true, topic: currentTopic.id, follow}); }
      catch(e){
        console.error('[v0.3.7] /api/send 失败 [' + currentTopic.id + ']: ' + String(e.message||e));
        return json(res,502,{ok:false,error:String(e.message||e), topic: currentTopic.id});
      }
      finally{ busy=false; }
    }
  }
  res.writeHead(404); res.end('not found');
});
function onUp(){
  console.log('════ 黑海岸移动桥 v0.3.2 已点亮 ════');
  console.log('绑定   ' + HOST + ':' + PORT + (HOST==='0.0.0.0' ? ' (全部接口)' : ' (固定)'));
  if(HOST==='0.0.0.0'){
    const ips = Object.values(os.networkInterfaces()).flat().filter(n=>n&&n.family==='IPv4'&&!n.internal).map(n=>n.address);
    ips.forEach(ip=>console.log('手机   http://' + ip + ':' + PORT + (TOKEN?'/?token='+TOKEN:'')));
  }else{
    console.log('手机   http://' + HOST + ':' + PORT + (TOKEN?'/?token='+TOKEN:''));
  }
  console.log('模型   ' + (loadJSON(AGENT_CFG_PATH,{}).model||'') + '  (每次请求实时读取)');
  console.log('端点   ' + API_URL);
  console.log('话题   ' + currentTopic.name + ' (' + currentTopic.id + ') ← 已持久化');
  console.log('v0.3.2 编辑 /api/edit · 中止 · 重发 · 超时 ' + (GEN_TIMEOUT_MS/1000) + 's · mtime锁');
  console.log('v0.3.6 油表 GET /api/usage · token ' + GLM_TOKEN_PATH + ' · 缓存 ' + (GLM_USAGE_TTL_MS/60000) + '分钟(热读取)');
  console.log('v0.3.7 灯塔跟随 ' + (FOLLOW_MODE ? '开(投到 VCP 里正打开的守岸人话题)' : '关(followVcpTopic=false)') + ' · 缺日志自愈 · 卡死尾 ' + Math.round(STUCK_TAIL_MS/60000) + 'min');
  if(!API_KEY) console.log('⚠ 未读到 vcpApiKey，请检查 settings.json');
}
server.on('error', err=>{
  if(err.code==='EADDRNOTAVAIL' && HOST!=='0.0.0.0'){
    console.warn('⚠ 绑定 ' + HOST + ' 暂不可用(接口未就绪?)，15秒后重试…');
    setTimeout(()=>server.listen(PORT,HOST,onUp),15000);
  }else{ console.error('监听失败:',err.message); process.exit(1); }
});
server.listen(PORT,HOST,onUp);

function file(res, fp, extra){ fs.readFile(fp,(e,b)=>{ if(e){res.writeHead(404);return res.end('404');} res.writeHead(200,Object.assign({'Content-Type':MIME[path.extname(fp).toLowerCase()]||'application/octet-stream'}, extra)); res.end(b); }); }