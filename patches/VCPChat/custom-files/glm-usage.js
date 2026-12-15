/* ══ GLM Coding Plan 用量油表 · VCPChat 侧栏卡片 (v1.0 2026-11-27) ══
 * 数据源: 守岸人桥 http://100.102.28.66:7777/api/usage
 *   GET, 服务端 5min TTL 缓存, ?refresh=1 强制刷新
 *   字段: ok / cached / level / windows[].{scope,percentage,nextResetTime}
 *         / monthly.{used,limit} / fetchedAt / error / message
 * UI: #glmUsageCard (助手Tab · 创建Agent/Group 按钮上方), 样式见 styles/glm-usage.css
 * 自包含, 不依赖 VCPChat 其它模块; 每 5 分钟页面可见时静默更新一次 */
(function () {
    'use strict';
    var API = 'http://100.102.28.66:7777/api/usage';
    var st = { data: null, err: null, busy: false, fetchedAt: 0, cached: false };

    function el(id) { return document.getElementById(id); }
    function esc(s) {
        return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) {
            return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
        });
    }
    function pad2(n) { return (n < 10 ? '0' : '') + n; }
    /* 重置时间: 距今时长 + 当日时刻 */
    function fmtReset(ts) {
        if (!ts) return '--';
        var d = new Date(ts), diff = d - Date.now();
        if (diff <= 0) return '已重置';
        var h = Math.floor(diff / 3600000), m = Math.floor((diff % 3600000) / 60000);
        if (h >= 24) return Math.floor(h / 24) + ' 天 ' + (h % 24) + ' 小时后重置';
        var t = pad2(d.getHours()) + ':' + pad2(d.getMinutes());
        return t + ' 重置 (约 ' + h + 'h' + (m > 0 ? m + 'm' : '') + '后)';
    }

    function rowHTML(w) {
        var pct = Math.round(w.percentage || 0), warn = pct > 80;
        var scope = (w.scope === 'week') ? '本周' : '5 小时';
        return '<div class="gu-row"><div class="gu-row-head"><span class="gu-label">'
            + esc(scope) + '</span><span class="gu-val' + (warn ? ' warn' : '') + '">'
            + pct + '%</span></div>'
            + '<div class="gu-bar"><div class="gu-fill' + (warn ? ' warn' : '') + '" style="width:'
            + Math.min(100, pct) + '%"></div></div>'
            + '<div class="gu-reset">' + esc(fmtReset(w.nextResetTime)) + '</div></div>';
    }

    function render() {
        var box = el('glmUsageCard');
        if (!box) return;
        var body = box.querySelector('.gu-body');
        if (!body) return;
        var lvl = el('glmUsageLevel');
        if (st.err) {
            var msg = st.err.error === 'TOKEN_EXPIRED' ? 'GLM token 已过期'
                : st.err.error === 'TOKEN_MISSING' ? 'GLM token 未配置'
                : st.err.error === 'NETWORK' ? '守岸人桥不可达'
                : '油表暂不可用';
            if (lvl) lvl.textContent = '—';
            body.innerHTML = '<div class="gu-err">' + esc(msg)
                + '<div class="gu-tip">' + esc(st.err.message || st.err.error || '') + '</div></div>';
            return;
        }
        var d = st.data;
        if (!d) { body.innerHTML = '<div class="gu-loading">油表读取中…</div>'; return; }
        if (lvl) lvl.textContent = d.level || '—';
        var html = (d.windows || []).map(rowHTML).join('');
        if (d.monthly && d.monthly.limit > 0) {
            html += '<div class="gu-monthly">MCP 月额度 '
                + Math.round(d.monthly.used) + ' / ' + Math.round(d.monthly.limit) + ' 次</div>';
        }
        var t = st.fetchedAt ? new Date(st.fetchedAt) : null;
        html += '<div class="gu-foot">'
            + (t ? '更新于 ' + pad2(t.getHours()) + ':' + pad2(t.getMinutes()) + (st.cached ? ' · 缓存' : '') : '')
            + '</div>';
        body.innerHTML = html;
    }

    function fetchUsage(force) {
        if (st.busy) return;
        st.busy = true;
        var btn = el('glmUsageRefresh');
        if (btn) btn.classList.add('busy');
        if (!st.data && !st.err) render(); /* 首次加载占位 */
        fetch(API + (force ? '?refresh=1' : ''), { cache: 'no-store' })
            .then(function (r) { return r.json(); })
            .then(function (j) {
                if (j && j.ok) {
                    st.data = j; st.err = null;
                    st.cached = !!j.cached;
                    st.fetchedAt = j.fetchedAt || Date.now();
                } else {
                    st.err = (j && (j.error || j.message)) ? j : { error: 'UPSTREAM_ERROR' };
                }
            })
            .catch(function (e) {
                st.err = { error: 'NETWORK', message: String((e && e.message) || e) };
            })
            .finally(function () {
                st.busy = false;
                var b = el('glmUsageRefresh');
                if (b) b.classList.remove('busy');
                render();
            });
    }

    function boot() {
        var btn = el('glmUsageRefresh');
        if (btn) btn.addEventListener('click', function () { fetchUsage(true); });
        fetchUsage(false);
        /* 每 5 分钟、页面可见时静默刷新 (命中服务端 TTL 缓存则零成本) */
        setInterval(function () {
            if (document.visibilityState === 'visible') fetchUsage(false);
        }, 300000);
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', boot);
    } else {
        boot();
    }
    /* 供控制台/其它模块手动刷新: window.__glmUsage.refresh(true) */
    window.__glmUsage = { refresh: fetchUsage, state: st };
})();
