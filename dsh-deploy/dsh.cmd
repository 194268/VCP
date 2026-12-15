@echo off
REM DSH launcher (mcp edition). All lines MUST be CRLF; bare LF makes cmd.exe execute REM/@echo lines.
REM 1) API_Key from VCPToolBox/config.env -> DEEPSEEK_API_KEY (local aggregator 3000 needs it).
REM 2) Zhipu MCP key: injected into process.env by preload-env.js BEFORE any cordis !!js config eval,
REM    so both the --profile headless CLI and "dsh web" GUI paths get mcp__zhipu_* working. Single key store: D:\VCP\mcp_gateway\.env.
set DSH_HOME=D:\VCP\DSH\home
for /f "tokens=1,* delims==" %%a in ('findstr /b "API_Key=" D:\VCP\VCPToolBox\config.env') do set DEEPSEEK_API_KEY=%%b
set DEEPSEEK_BASE_URL=http://127.0.0.1:3000
set NODE_OPTIONS=--require D:\VCP\mcp_gateway\tools\preload-env.js
node D:\VCP\DSH\node_modules\@deepseek-ai\dsh\lib\bin.js %*
