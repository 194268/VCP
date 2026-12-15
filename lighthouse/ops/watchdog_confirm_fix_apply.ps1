# watchdog_confirm_fix_apply.ps1 -- patch D:\VCP\dsh_watchdog.ps1 v2.7.1 -> v2.7.2
# K1 ConfirmInHistory compares the WHOLE bell text. v2.7.1 and earlier compared only its first 30 characters, which are
#    identical for sibling bells ("turn #139 output landed" vs "turn #138 ..."), so after a 429 or a 60 s timeout a sibling
#    was logged as POST_429_CONFIRMED_IN_HISTORY / POST_TIMEOUT_CONFIRMED_IN_HISTORY, counted as posted and dropped.
# K2 a failed POST logs up to 160 characters of the response body after the status code (HTTP 502 | {"ok":false,...}).
# ASCII only. Default = dry run: build <target>.new, parse-check it under the running PowerShell engine, print the diff, delete it.
# -Keep = dry run and keep <target>.new (for -SelfTest on a copy). -Apply = same validation, then back up the live file and
# swap the validated copy in (atomic replace). Never touches the running watchdog instance: the patched script is picked up
# at the next rotation (HANDOVER).
param(
  [string]$Target = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Backup = 'D:\VCP\dsh_watchdog.ps1.bak-20261211-v271',
  [switch]$Keep,
  [switch]$Apply
)
$ErrorActionPreference = 'Stop'
'engine=' + $PSVersionTable.PSVersion.ToString() + ' mode=' + $(if ($Apply) { 'APPLY' } else { 'dry-run' })

function Find-Line($lines, [string]$pattern, [int]$from) {
  for ($i = $from; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $pattern) { return $i } }
  return -1
}
function Count-Match($lines, [string]$pattern) {
  $n = 0
  foreach ($l in $lines) { if ($l -match $pattern) { $n++ } }
  return $n
}
function Cut([string]$s) { if ($s.Length -gt 150) { return $s.Substring(0, 150) + '...' }; return $s }
function Edit-One($lines, [string]$pattern, [string]$from, [string]$to) {
  if ((Count-Match $lines $pattern) -ne 1) { throw ('anchor not found exactly once: ' + $pattern) }
  $i = Find-Line $lines $pattern 0
  if (-not $lines[$i].Contains($from)) { throw ('anchor line does not contain the expected text: ' + $from) }
  $lines[$i] = $lines[$i].Replace($from, $to)
}

# ---------- load ----------
$origHash = (Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash
$bytes = [System.IO.File]::ReadAllBytes($Target)
if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) { throw 'target has no UTF-8 BOM (unexpected, refusing)' }
$enc = New-Object System.Text.UTF8Encoding($false)
$text = $enc.GetString($bytes, 3, $bytes.Length - 3)
$cr = ([regex]::Matches($text, "`r")).Count
$lf = ([regex]::Matches($text, "`n")).Count
if ($cr -ne $lf) { throw ('mixed line endings: CR=' + $cr + ' LF=' + $lf) }
$eol = "`n"
if ($cr -gt 0) { $eol = "`r`n" }
$origArr = $text.Replace("`r`n", "`n").Split("`n")
$lines = New-Object 'System.Collections.Generic.List[string]'
foreach ($x in $origArr) { $lines.Add($x) }
'original: lines=' + $origArr.Count + ' eol=' + $(if ($cr -gt 0) { 'CRLF' } else { 'LF' }) + ' sha256=' + $origHash.Substring(0, 16)

$pe0 = $null; $tk0 = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($Target, [ref]$tk0, [ref]$pe0)
'original parse errors=' + @($pe0).Count

# ---------- version lines ----------
Edit-One $lines '^\$VERSION\s*=\s*"v2\.7\.1"\s*$' 'v2.7.1' 'v2.7.2'
Edit-One $lines '^# DSH watchdog v2\.7\.1 ' '# DSH watchdog v2.7.1 ' '# DSH watchdog v2.7.2 '
Edit-One $lines 'watchdog v2\.7\.1 UNCLEAN restart' 'watchdog v2.7.1 UNCLEAN restart' 'watchdog v2.7.2 UNCLEAN restart'

# ---------- header note (inserted right under the title line, above the v2.7.1 note) ----------
$h = Find-Line $lines '^# DSH watchdog v2\.7\.2 ' 0
$hdrNew = @(
  '#',
  '# v2.7.2 changes (2026-12-11):',
  '#   K1 ConfirmInHistory compares the WHOLE bell text. v2.7.1 and earlier compared its first 30 characters only, which are',
  '#      identical for sibling bells ("turn #139 output landed" vs "turn #138 ..."): after a 429 or a 60 s timeout the sibling',
  '#      was logged as POST_429_CONFIRMED_IN_HISTORY / POST_TIMEOUT_CONFIRMED_IN_HISTORY, counted as posted and dropped.',
  '#   K2 a failed POST logs up to 160 characters of the response body after the status code (HTTP 502 | {"ok":false,...}).'
)
for ($x = $hdrNew.Count - 1; $x -ge 0; $x--) { $lines.Insert($h + 1, $hdrNew[$x]) }

# ---------- K1: ConfirmInHistory ----------
Edit-One $lines '^# ---------- ConfirmInHistory \(unchanged\) ----------\s*$' '# ---------- ConfirmInHistory (unchanged) ----------' '# ---------- ConfirmInHistory (v2.7.2: whole-text match) ----------'
$pProbe = '^\s*\$probe = \$t\.Substring\(0, \[Math\]::Min\(30, \$t\.Length\)\)\s*$'
if ((Count-Match $lines $pProbe) -ne 1) { throw 'probe line not found exactly once' }
$pr = Find-Line $lines $pProbe 0
$lines[$pr] = '    $probe = $t               # v2.7.2: whole text. v2.7.1 and earlier used the first 30 characters, which are identical for sibling bells ("turn #139" vs "turn #138" already in history)'

# ---------- K2: response-body excerpt in the failure log line ----------
$pHpf = '^\s*Handle-PostFailure \$it\.text \$it\.attempt \$cls \("HTTP " \+ \$code\) \$it\.obs \$it\.kind \$it\.level \$it\.bellId\s*$'
if ((Count-Match $lines $pHpf) -ne 1) { throw 'Handle-PostFailure line not found exactly once' }
$q = Find-Line $lines $pHpf 0
if ($lines[$q - 1] -notmatch '^\s*\$cls = "other"; if \(\$code -eq 502\) \{ \$cls = "e502" \}\s*$') { throw 'line before Handle-PostFailure is not the $cls assignment' }
$lines[$q] = '        Handle-PostFailure $it.text $it.attempt $cls ("HTTP " + $code + $bodyHint) $it.obs $it.kind $it.level $it.bellId'
$lines.Insert($q, '        $bodyHint = ""; try { $bt = [string]$resp.Content.ReadAsStringAsync().GetAwaiter().GetResult(); $bt = ($bt -replace "\s+", " "); if ($bt.Length -gt 0) { $bodyHint = " | " + $bt.Substring(0, [Math]::Min(160, $bt.Length)) } } catch { }   # v2.7.2')

# ---------- assemble + validate ----------
$newText = ($lines -join $eol)
$tmp = $Target + '.new'
$encBom = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText($tmp, $newText, $encBom)

$nb = [System.IO.File]::ReadAllBytes($tmp)
$newBom = ($nb.Length -ge 3 -and $nb[0] -eq 0xEF -and $nb[1] -eq 0xBB -and $nb[2] -eq 0xBF)
$ntxt = $enc.GetString($nb, 3, $nb.Length - 3)
$newCr = ([regex]::Matches($ntxt, "`r")).Count
$newLf = ([regex]::Matches($ntxt, "`n")).Count
$pe = $null; $tk = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$tk, [ref]$pe)
$errCount = @($pe).Count
'patched : lines=' + ($newLf + 1) + ' bytes=' + $nb.Length + ' bom=' + $newBom + ' CR=' + $newCr + ' LF=' + $newLf + ' parseErrors=' + $errCount + ' sha256=' + (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.Substring(0, 16)
foreach ($p in @($pe)) { '  PARSE ERROR: ' + $p.Extent.StartLineNumber + ':' + $p.Extent.StartColumnNumber + ' ' + $p.Message }

$newArr = $ntxt.Replace("`r`n", "`n").Split("`n")
$diff = Compare-Object -ReferenceObject $origArr -DifferenceObject $newArr
$added = @($diff | Where-Object { $_.SideIndicator -eq '=>' })
$removed = @($diff | Where-Object { $_.SideIndicator -eq '<=' })
'--- removed (' + $removed.Count + ')'
foreach ($r in $removed) { '  - ' + (Cut $r.InputObject) }
'--- added (' + $added.Count + ')'
foreach ($a in $added) { '  + ' + (Cut $a.InputObject) }

$ok = ($errCount -eq 0 -and $newBom -and ($newCr -eq $newLf) -and (($cr -gt 0) -eq ($newCr -gt 0)) -and $ntxt.EndsWith("`n") -and ($ntxt.Length -gt $text.Length))
'validation=' + $(if ($ok) { 'OK' } else { 'FAILED' })

if (-not $Apply) {
  if (-not $Keep -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp }
  'dry-run done (' + $(if ($Keep) { 'temp copy kept at ' + $tmp } else { 'temp copy deleted' }) + '; live file untouched)'
  return
}
if (-not $ok) { throw 'refusing to apply: validation failed' }
if (Test-Path -LiteralPath $Backup) { throw ('backup already exists: ' + $Backup) }
if ((Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash -ne $origHash) { throw 'target changed while patching; abort' }
Copy-Item -LiteralPath $Target -Destination $Backup
if ((Get-FileHash -LiteralPath $Backup -Algorithm SHA256).Hash -ne $origHash) { throw 'backup verification failed; live file untouched' }
[System.IO.File]::Replace($tmp, $Target, [NullString]::Value)
$fb = [System.IO.File]::ReadAllBytes($Target)
$fBom = ($fb.Length -ge 3 -and $fb[0] -eq 0xEF -and $fb[1] -eq 0xBB -and $fb[2] -eq 0xBF)
$ftxt = $enc.GetString($fb, 3, $fb.Length - 3)
$pe2 = $null; $tk2 = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($Target, [ref]$tk2, [ref]$pe2)
'APPLIED: backup=' + $Backup + ' sha256=' + (Get-FileHash -LiteralPath $Backup -Algorithm SHA256).Hash.Substring(0, 16)
'live   : bytes=' + $fb.Length + ' bom=' + $fBom + ' identicalToValidated=' + ($ftxt -ceq $ntxt) + ' parseErrors=' + @($pe2).Count + ' sha256=' + (Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash.Substring(0, 16)
