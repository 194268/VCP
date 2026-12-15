$ErrorActionPreference = 'Stop'
$f = 'D:\VCP\ops\dsh_pm2_handover.ps1'
$bytes = [System.IO.File]::ReadAllBytes($f)
'has BOM=' + ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
$e = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e)
'parse errors=' + $e.Count
foreach ($x in $e) { '  ' + $x.Message + ' @L' + $x.Extent.StartLineNumber }
# exercise the two message formats exactly as written (taken from the file text)
$src = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
$via = 'fallback-direct'; $OldPid = 21196; $listen = $true; $http = $false; $tokNote = 'NOTE'
$pats = @('(?m)^\s*\$b = .*$', '(?m)^\s*\$msg = .*$')
foreach ($pat in $pats) {
  $m = [regex]::Match($src, $pat)
  if (-not $m.Success) { 'format stmt NOT FOUND: ' + $pat; continue }
  $null = Invoke-Expression $m.Value.Trim()
  $v = [string](Get-Variable -Name b -ValueOnly -ErrorAction SilentlyContinue)
  if (-not $v) { $v = [string](Get-Variable -Name msg -ValueOnly -ErrorAction SilentlyContinue) }
  if ($v.TrimStart().StartsWith('{')) { $j = $v | ConvertFrom-Json; 'beacon json ok: kind=' + $j.kind + ' via=' + $j.via + ' msg=' + $j.msg }
  else { 'ledger msg ok -> ' + $v }
}
# the dsh_answer patch expression, applied in memory only
$ans = 'D:\VCP\DSH\tools\dsh_answer.mjs'
$srcA = [System.IO.File]::ReadAllText($ans)
$rx = "(DSH_WEB_TOKEN \|\| ')[A-Za-z0-9_\-]+(')"          # same pattern as the handover script: group1 = literal prefix, group2 = closing quote
$rxTok = "DSH_WEB_TOKEN \|\| '([A-Za-z0-9_\-]+)'"          # single group = the token itself
$real = [regex]::Match($srcA, $rxTok).Groups[1].Value
$fake = 'FAKE_token_0123456789_abcdefghijklmnopq'
$patched = [regex]::Replace($srcA, $rx, ('${1}' + $fake + '${2}'))
$now = [regex]::Match($patched, $rxTok).Groups[1].Value
$allTok = @([regex]::Matches($patched, $rxTok) | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
'patch: old.len=' + $real.Length + ' changes=' + ($patched -ne $srcA) + ' now==' + ($now -ceq $fake) + ' oldGone=' + (-not $patched.Contains($real)) + ' distinctTokensAfter=' + $allTok.Count + ' lenDelta=' + ($patched.Length - $srcA.Length)
