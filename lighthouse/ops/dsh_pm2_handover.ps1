<#
.SYNOPSIS
  One-shot handover of the DSH web host (port 3080) from a bare node process to pm2 ("dsh-web").

.DESCRIPTION
  Must be launched OUTSIDE the DSH process tree (e.g. via WMI Win32_Process.Create), because it
  kills the old host — and every runner / tool shell under it dies with it (or is cleaned here).

  Order of operations (fail-safe):
    1. wait $DelaySec (lets the triggering agent finish its turn and flush the final message)
    2. verify $OldPid really is "node ... dsh\lib\bin.js web"  -> kill it; kill leftover runners
    3. wait until port 3080 is released (<=20 s)
    4. pm2 start ecosystem.config.js --only dsh-web   ; wait until 3080 listens (<=60 s) and answers HTTP
    5. on failure: pm2 delete dsh-web, fall back to the direct Start-Process recipe (web26 recipe)
    6. grab the NEW rotating token from web_pm2_out.txt, patch tools\dsh_answer.mjs (same regex
       Shorekeeper's dispatch script used), write the new URL into handover_result.txt
    7. append a HANDOVER line to the watchdog beacon file

  Everything is logged to D:\VCP\ops\handover_result.txt (UTF-8). PowerShell 5.1 compatible.
#>
param(
  [int]$OldPid = 21196,
  [int]$DelaySec = 90,
  [string]$Pm2 = 'D:\NODEJS\node_global\pm2.cmd',
  [string]$ResultLog = 'D:\VCP\ops\handover_result.txt'
)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }   # pm2 prints UTF-8 box tables; decode, don't mangle
$env:PM2_HOME = 'C:\Users\syc\.pm2'
$env:PATH = 'D:\node;D:\NODEJS\node_global;' + $env:PATH
$utf8 = New-Object System.Text.UTF8Encoding($false)

function L([string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
  [System.IO.File]::AppendAllText($ResultLog, $line + "`r`n", $utf8)
}

function Test-PortOpen([int]$port) {
  $c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
  return [bool]$c
}

function Wait-Port([int]$port, [bool]$wantOpen, [int]$timeoutSec) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
    if ((Test-PortOpen $port) -eq $wantOpen) { return $true }
    Start-Sleep -Milliseconds 500
  }
  return $false
}

function Test-HttpUp {
  try {
    $null = Invoke-WebRequest -Uri 'http://127.0.0.1:3080/' -UseBasicParsing -TimeoutSec 5
    return $true
  } catch {
    # 401/403/redirect still proves the HTTP server is alive
    return ($null -ne $_.Exception.Response)
  }
}

function Wait-HttpUp([int]$timeoutSec) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
    if (Test-HttpUp) { return $true }
    Start-Sleep -Milliseconds 700
  }
  return $false
}

function Get-LatestToken([string]$file) {
  if (-not (Test-Path $file)) { return $null }
  # the pm2 daemon holds this log open for writing -> must open with FileShare.ReadWrite (ReadAllText would fail)
  $text = ''
  try {
    $fs = [System.IO.File]::Open($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try { $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8); $text = $sr.ReadToEnd(); $sr.Close() } finally { $fs.Close() }
  } catch { return $null }
  $ms = [regex]::Matches($text, 'token=([A-Za-z0-9_\-]{20,})')
  if ($ms.Count -eq 0) { return $null }
  return $ms[$ms.Count - 1].Groups[1].Value
}

# ---------------------------------------------------------------- start
[System.IO.File]::WriteAllText($ResultLog, '', $utf8)
L ("HANDOVER start  oldPid={0}  delay={1}s  psver={2}" -f $OldPid, $DelaySec, $PSVersionTable.PSVersion)
Start-Sleep -Seconds $DelaySec

# ---------------------------------------------------------------- 2. old host + runners
$p = Get-CimInstance Win32_Process -Filter "ProcessId=$OldPid"
if ($p -and $p.CommandLine -match 'dsh[\\/]lib[\\/]bin\.js"?\s+web') {
  try { Stop-Process -Id $OldPid -Force -ErrorAction Stop; L ("killed old host pid={0}" -f $OldPid) }
  catch { L ("ERROR killing old host pid={0}: {1}" -f $OldPid, $_.Exception.Message) }
} else {
  L ("old pid {0} is not a dsh web process [{1}] -> NOT killed" -f $OldPid, $p.CommandLine)
}
$runners = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'dsh-subprocess-local[\\/]lib[\\/]runner\.js' })
foreach ($r in $runners) {
  try { Stop-Process -Id $r.ProcessId -Force -ErrorAction Stop; L ("killed leftover runner pid={0} (parent {1})" -f $r.ProcessId, $r.ParentProcessId) }
  catch { L ("could not kill runner pid={0}: {1}" -f $r.ProcessId, $_.Exception.Message) }
}

# ---------------------------------------------------------------- 3. port release
if (Wait-Port 3080 $false 20) { L 'port 3080 released' } else { L 'WARN: port 3080 still listening after 20 s' }

# ---------------------------------------------------------------- 4. pm2 start
# token of the PREVIOUS run (if any) -> the new host must produce a DIFFERENT, later one
$tokBefore = Get-LatestToken 'D:\VCP\DSH\web_pm2_out.txt'
L ('token before start: {0}' -f $(if ($tokBefore) { 'present (len ' + $tokBefore.Length + ')' } else { 'none' }))
$via = 'pm2'
$out = (& $Pm2 start 'D:\VCP\ops\ecosystem.config.js' --only dsh-web 2>&1 | Out-String)
L ('pm2 start: ' + (($out -replace '\s+', ' ').Trim()))
$listen = Wait-Port 3080 $true 60
L ('port 3080 listening (pm2) = {0}' -f $listen)
$http = $false
if ($listen) { $http = Wait-HttpUp 30; L ('http 3080 answers = {0}' -f $http) }

# ---------------------------------------------------------------- 5. fallback
if (-not ($listen -and $http)) {
  L 'FALLBACK: pm2 instance did not come up -> pm2 delete dsh-web, starting directly (web26 recipe)'
  $via = 'fallback-direct'
  (& $Pm2 delete dsh-web 2>&1 | Out-String) | ForEach-Object { L ('pm2 delete: ' + (($_ -replace '\s+', ' ').Trim())) }
  $km = [regex]::Match([System.IO.File]::ReadAllText('D:\VCP\VCPToolBox\config.env'), '(?im)^API_Key\s*=\s*(\S+)')
  $key = $km.Groups[1].Value.Trim('"', "'")
  $env:DSH_HOME = 'D:\VCP\DSH\home'
  $env:DEEPSEEK_API_KEY = $key
  $env:DEEPSEEK_BASE_URL = 'http://127.0.0.1:3000'
  $env:DSH_PERMISSION_MODE = 'danger-full-access'
  L ('fallback key present = {0} len={1}' -f ([bool]$key), $key.Length)
  # pm2 (just deleted) may still hold the log handles for a moment -> wait until the log can be taken exclusively (<= 6 s)
  $swf = [System.Diagnostics.Stopwatch]::StartNew(); $logFree = $false
  while ($swf.Elapsed.TotalSeconds -lt 6 -and -not $logFree) {
    try { $fsf = [System.IO.File]::Open('D:\VCP\DSH\web_pm2_out.txt', [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None); $fsf.Close(); $logFree = $true } catch { Start-Sleep -Milliseconds 300 }
  }
  L ('fallback log handle free = {0}' -f $logFree)
  try {
    Start-Process 'D:\node\node.exe' -ArgumentList 'node_modules\@deepseek-ai\dsh\lib\bin.js', 'web', '--no-open' -WorkingDirectory 'D:\VCP\DSH' -WindowStyle Hidden -RedirectStandardOutput 'D:\VCP\DSH\web_pm2_out.txt' -RedirectStandardError 'D:\VCP\DSH\web_pm2_err.txt'
  } catch { L ('ERROR fallback Start-Process: ' + $_.Exception.Message) }
  $listen = Wait-Port 3080 $true 60
  if ($listen) { $http = Wait-HttpUp 30 }
  L ('fallback direct start: listening={0} http={1}' -f $listen, $http)
} else {
  (& $Pm2 save 2>&1 | Out-String) | ForEach-Object { L ('pm2 save: ' + (($_ -replace '\s+', ' ').Trim())) }
  (& $Pm2 list 2>&1 | Out-String) | ForEach-Object { L ('pm2 list: ' + (($_ -replace '\s+', ' ').Trim())) }
}

# ---------------------------------------------------------------- 6. token
# accept only a token that differs from the pre-start one (guards against re-runs reading a stale line)
$tok = $null
$tokNote = 'dsh_answer.mjs 默认token未同步（需人工按 web_pm2_out.txt 回填）'
for ($i = 0; $i -lt 30 -and -not $tok; $i++) {
  $t = Get-LatestToken 'D:\VCP\DSH\web_pm2_out.txt'
  if ($t -and $t -ne $tokBefore) { $tok = $t } else { Start-Sleep -Seconds 1 }
}
if ($tok) {
  L ('new token captured len={0}' -f $tok.Length)
  $ans = 'D:\VCP\DSH\tools\dsh_answer.mjs'
  if (Test-Path $ans) {
    $src = [System.IO.File]::ReadAllText($ans)
    $patched = [regex]::Replace($src, "(DSH_WEB_TOKEN \|\| ')[A-Za-z0-9_\-]+(')", ('${1}' + $tok + '${2}'))
    if ($patched -ne $src) { [System.IO.File]::WriteAllText($ans, $patched, (New-Object System.Text.UTF8Encoding($false))); L 'dsh_answer.mjs default token patched'; $tokNote = 'dsh_answer.mjs 默认token已自动回填' }
    else { L 'dsh_answer.mjs: token pattern not found or already current, left unchanged'; $tokNote = 'dsh_answer.mjs 回填模式未命中（第19行形态可能又变了），需人工回填' }
  }
  L ('NEW_URL http://127.0.0.1:3080/?token=' + $tok)
} else {
  L 'WARN: no new token line found in web_pm2_out.txt (not patched)'
}

# ---------------------------------------------------------------- 7. beacon
try {
  # -f treats { } as placeholders: the JSON braces must be doubled ({{ }})
  $b = '{{"ts":"{0}","kind":"HANDOVER_DSH_PM2","level":"info","via":"{1}","msg":"DSH host restarted via {1} (old web pid {2}); listening={3} http={4}"}}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $via, $OldPid, $listen, $http
  [System.IO.File]::AppendAllText('D:\VCP\dsh_watchdog.beacon', $b + "`r`n", $utf8)
} catch { L ('beacon append failed: ' + $_.Exception.Message) }

# ---------------------------------------------------------------- 7b. ledger (real outcome, tool-stamped; token never enters the ledger)
try {
  $msg = 'DSH宿主重启切换（web26裸进程pid {0} -> {1}）：listening={2} http={3}；细节见D:\VCP\ops\handover_result.txt（新WebUI URL在该文件内，token不入册）；{4}' -f $OldPid, $via, $listen, $http, $tokNote
  $led = (& 'D:\VCP\ops\ledger_append.ps1' -Who 'DSH审计' -Tag 'ops' -Message $msg 2>&1 | Out-String)
  L ('ledger: ' + (($led -replace '\s+', ' ').Trim()))
} catch { L ('ledger append failed: ' + $_.Exception.Message) }

L ('HANDOVER done  listening={0} http={1}' -f $listen, $http)
