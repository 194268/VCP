# dsh_answer_token_sync.ps1 - re-sync the default web token inside tools\dsh_answer.mjs
#
# The DSH web host prints a fresh ?token=... on every start, so after any manual restart
# (pm2 restart dsh-web, or a bare node start) the default token baked into dsh_answer.mjs L19 is stale.
# This script takes the LAST token= line from the newest DSH web log and rewrites
#     const TOK = process.env.DSH_WEB_TOKEN || '<token>';
# The token itself is never printed (length only) and never enters the ledger.
#
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\dsh_answer_token_sync.ps1 [-DryRun] [-LogPath <file>]
# exit codes: 0 = current (or synced in DryRun would change)  2 = node --check failed after write (rolled back)
#             3 = no token found / TOK pattern not found   1 = unexpected error
# NOTE: this file contains Chinese literals (ledger text) and MUST keep its UTF-8 BOM - Windows PowerShell 5.1
#       reads a BOM-less file as GBK and the script no longer parses. After editing it, re-add the BOM.
param(
  [string]$LogPath = '',
  [string]$AnswerFile = 'D:\VCP\DSH\tools\dsh_answer.mjs',
  [string]$NodeExe = 'D:\node\node.exe',
  [switch]$DryRun,
  [switch]$NoLedger
)
$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Read-SharedText([string]$file) {
  $fs = [System.IO.File]::Open($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
  try { $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8); try { return $sr.ReadToEnd() } finally { $sr.Close() } } finally { $fs.Close() }
}

# 1. locate the newest log that contains a token
if (-not $LogPath) {
  $best = $null
  foreach ($cand in @('D:\VCP\DSH\web_pm2_out.txt', 'D:\VCP\DSH\web26_out.txt')) {
    if (-not (Test-Path -LiteralPath $cand)) { continue }
    $text = ''
    try { $text = Read-SharedText $cand } catch { Write-Verbose ("cannot read " + $cand + ": " + $_.Exception.Message); continue }
    if ([regex]::IsMatch($text, 'token=([A-Za-z0-9_\-]{20,})')) {
      $item = Get-Item -LiteralPath $cand
      if (-not $best -or $item.LastWriteTime -gt $best.Time) { $best = [pscustomobject]@{ Path = $cand; Time = $item.LastWriteTime } }
    }
  }
  if (-not $best) { Write-Output 'RESULT: no DSH web log with a token= line was found'; exit 3 }
  $LogPath = $best.Path
}
$logText = Read-SharedText $LogPath
$ms = [regex]::Matches($logText, 'token=([A-Za-z0-9_\-]{20,})')
if ($ms.Count -eq 0) { Write-Output ('RESULT: no token= line in ' + $LogPath); exit 3 }
$tok = $ms[$ms.Count - 1].Groups[1].Value
Write-Output ('source log   : ' + $LogPath + '  (token lines=' + $ms.Count + ')')

# 2. current state of the answer file
$src = [System.IO.File]::ReadAllText($AnswerFile)
$rx = [regex]"(DSH_WEB_TOKEN \|\| ')[A-Za-z0-9_\-]+(')"
$cur = [regex]::Match($src, "DSH_WEB_TOKEN \|\| '([A-Za-z0-9_\-]+)'")
if (-not $cur.Success) { Write-Output 'RESULT: TOK pattern not found (L19 shape changed) - nothing written'; exit 3 }
Write-Output ('answer file  : ' + $AnswerFile + '  (current default token length=' + $cur.Groups[1].Value.Length + ')')
if ($cur.Groups[1].Value -ceq $tok) { Write-Output 'RESULT: already current - nothing to do'; exit 0 }

$patched = [regex]::Replace($src, $rx, ('${1}' + $tok + '${2}'))
$now = [regex]::Match($patched, "DSH_WEB_TOKEN \|\| '([A-Za-z0-9_\-]+)'").Groups[1].Value
if ($now -cne $tok -or @([regex]::Matches($patched, "DSH_WEB_TOKEN \|\| '[A-Za-z0-9_\-]+'")).Count -ne 1) { Write-Output 'RESULT: rewrite check failed - nothing written'; exit 3 }
Write-Output ('planned      : default token length ' + $cur.Groups[1].Value.Length + ' -> ' + $tok.Length)
if ($DryRun) { Write-Output 'RESULT: DRY RUN - would rewrite the default token'; exit 0 }

# 3. backup, write, verify (rollback on failure)
$bak = $AnswerFile + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
Copy-Item -LiteralPath $AnswerFile -Destination $bak
[System.IO.File]::WriteAllText($AnswerFile, $patched, $utf8NoBom)
$p = Start-Process -FilePath $NodeExe -ArgumentList '--check', $AnswerFile -NoNewWindow -Wait -PassThru
if ($p.ExitCode -ne 0) {
  Copy-Item -LiteralPath $bak -Destination $AnswerFile -Force
  Write-Output ('RESULT: node --check FAILED (exit ' + $p.ExitCode + ') - rolled back from ' + $bak); exit 2
}
Write-Output ('written      : node --check ok, backup ' + $bak)
if (-not $NoLedger) {
  try {
    $msg = 'tools\dsh_answer.mjs 默认token已同步到 ' + (Split-Path $LogPath -Leaf) + ' 最后一行 token=（长度 ' + $tok.Length + '，token不入册）；备份 ' + (Split-Path $bak -Leaf) + '；node --check 通过。由 ops\dsh_answer_token_sync.ps1 写入。'
    $out = (& 'D:\VCP\ops\ledger_append.ps1' -Who 'DSH审计' -Tag 'ops' -Message $msg 2>&1 | Out-String)
    Write-Output ('ledger       : ' + (($out -replace '\s+', ' ').Trim()))
  } catch { Write-Output ('ledger       : append failed: ' + $_.Exception.Message) }
}
Write-Output 'RESULT: synced'
exit 0
