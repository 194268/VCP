// DSH 预加载：在任何 cordis 配置（!!js）求值前，把 mcp_gateway/.env 注入 process.env。
// 用法：set NODE_OPTIONS=--require D:\VCP\mcp_gateway\tools\preload-env.js  （或 dsh.cmd 内置）
try {
  const path = require('node:path');
  const dir = process.env.ZHIPU_MCP_GATEWAY_DIR || 'D:\\VCP\\mcp_gateway';
  const gw = require(path.join(dir, 'gateway.js'));
  gw.injectEnvFromFiles(path.join(dir, '.env'), path.join(dir, 'config.env'));
} catch (e) { /* 预加载失败不阻断启动；插件 apply 时还会再注入一次 */ }
