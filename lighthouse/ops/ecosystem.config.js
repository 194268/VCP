'use strict';
/**
 * pm2 ecosystem for the DSH web host (DeepSeek Harness GUI, port 3080).
 *
 * Recipe = the "四件套" that Shorekeeper used for web26 (ledger 2026-12-08 12:4x):
 *   DSH_HOME / DEEPSEEK_API_KEY (API_Key from VCPToolBox config.env) /
 *   DEEPSEEK_BASE_URL=http://127.0.0.1:3000 / DSH_PERMISSION_MODE=danger-full-access
 *
 * Usage:  pm2 start D:\VCP\ops\ecosystem.config.js --only dsh-web
 * Logs:   D:\VCP\DSH\web_pm2_out.txt (startup banner incl. the rotating ?token= line)
 *         D:\VCP\DSH\web_pm2_err.txt
 * NOTE:   the WebUI token rotates on every restart; the LAST "token=" line in
 *         web_pm2_out.txt is the current one.
 */
const fs = require('fs');

function readDotEnv(file) {
  const out = {};
  if (!fs.existsSync(file)) return out;
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const m = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/);
    if (!m) continue;
    let v = m[2].trim();
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) v = v.slice(1, -1);
    out[m[1]] = v;
  }
  return out;
}

const vcpEnv = readDotEnv('D:/VCP/VCPToolBox/config.env');
const apiKey = vcpEnv.API_Key || process.env.DEEPSEEK_API_KEY || '';
if (!apiKey) {
  // Do not print secrets; just flag the missing key.
  console.error('[ecosystem.config.js] WARN: API_Key not found in D:/VCP/VCPToolBox/config.env');
}

module.exports = {
  apps: [
    {
      name: 'dsh-web',
      script: 'D:\\VCP\\DSH\\node_modules\\@deepseek-ai\\dsh\\lib\\bin.js',
      args: 'web --no-open',
      cwd: 'D:\\VCP\\DSH',
      interpreter: 'D:\\node\\node.exe',
      node_args: [],
      exec_mode: 'fork',
      instances: 1,
      autorestart: true,
      watch: false,
      windowsHide: true,
      restart_delay: 3000,
      min_uptime: '30s',
      max_restarts: 30,
      kill_timeout: 8000,
      out_file: 'D:\\VCP\\DSH\\web_pm2_out.txt',
      error_file: 'D:\\VCP\\DSH\\web_pm2_err.txt',
      merge_logs: true,
      time: false,
      env: {
        DSH_HOME: 'D:\\VCP\\DSH\\home',
        DEEPSEEK_API_KEY: apiKey,
        DEEPSEEK_BASE_URL: 'http://127.0.0.1:3000',
        DSH_PERMISSION_MODE: 'danger-full-access',
      },
    },
  ],
};
