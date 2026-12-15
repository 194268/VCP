# watchdog_kali_gate_apply.ps1 -- patch D:\VCP\dsh_watchdog.ps1 v2.7.0 -> v2.7.1
# (Kali bell gated on "a Kali task is on record": KALI_DOWN only while a task is on record AND ping + port 8501 both fail;
#  KALI_BACK only after such an alarm; every other Kali flip is log-only.)
# ASCII only. Default = dry run: build <target>.new, parse-check it under the running PowerShell engine, print the diff, delete it.
# -Apply = same validation, then back up the live file and swap the validated copy in (atomic replace).
# Never touches the running watchdog instance: the patched script is picked up at the next rotation (HANDOVER).
param(
  [string]$Target = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Backup = 'D:\VCP\dsh_watchdog.ps1.bak-20261210-v270',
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
function Cut([string]$s) { if ($s.Length -gt 110) { return $s.Substring(0, 110) + '...' }; return $s }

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

# ---------- single-line edits (no index shift) ----------
$pVer = '^\$VERSION\s*=\s*"v2\.7\.0"\s*$'
if ((Count-Match $lines $pVer) -ne 1) { throw 'VERSION line not found exactly once' }
$v = Find-Line $lines $pVer 0
$lines[$v] = $lines[$v].Replace('v2.7.0', 'v2.7.1')

$pHdr = '^# DSH watchdog v2\.7\.0 '
if ((Count-Match $lines $pHdr) -ne 1) { throw 'header line not found exactly once' }
$h = Find-Line $lines $pHdr 0
$lines[$h] = $lines[$h].Replace('# DSH watchdog v2.7.0 ', '# DSH watchdog v2.7.1 ')
$hdrNew = @(
  '#',
  '# v2.7.1 changes (2026-12-10):',
  '#   J2 Kali bell is gated on a Kali task being on record (Test-KaliNeeded: flag file $KALI_FLAG fresh within $KALI_FLAG_HOURS; optional mention',
  '#      heuristic $KALI_NEED_HOURS, default off). KALI_DOWN only while task=yes AND ping + port 8501 both fail; KALI_BACK only after such an alarm;',
  '#      every other Kali flip is a log line only. First probe after birth stays silent.'
)
for ($x = $hdrNew.Count - 1; $x -ge 0; $x--) { $lines.Insert($h + 1, $hdrNew[$x]) }

$pUnc = 'watchdog v2\.7\.0 UNCLEAN restart'
if ((Count-Match $lines $pUnc) -ne 1) { throw 'UNCLEAN bell line not found exactly once' }
$u = Find-Line $lines $pUnc 0
$lines[$u] = $lines[$u].Replace('watchdog v2.7.0 UNCLEAN restart', 'watchdog v2.7.1 UNCLEAN restart')

$pBorn = 'session-idle\+kali \(approval gates silent'
if ((Count-Match $lines $pBorn) -ne 1) { throw 'born line not found exactly once' }
$g = Find-Line $lines $pBorn 0
$lines[$g] = $lines[$g].Replace('session-idle+kali (approval gates silent', 'session-idle+kali(task-gated) (approval gates silent')

# ---------- mod 3: section 7 block (bottom-up so earlier indexes stay valid) ----------
$s = Find-Line $lines '^\s*if \(\$null -eq \$kaliState\) \{' 0
$e = Find-Line $lines '^\s*Mark-Section "kali"' 0
if ($s -lt 0 -or $e -lt 0 -or ($e - $s) -ne 14) { throw ('section 7 anchors not where expected: s=' + $s + ' e=' + $e) }
if ($lines[$s - 1] -notmatch '^\s*\$up = \(\$k\.ping -or \$k\.tcp\)\s*$') { throw 'line before the block is not the $up assignment' }
if ($lines[$e - 1] -notmatch '^\s*\}\s*$' -or $lines[$e - 2] -notmatch '^\s*\}\s*$') { throw 'block closing braces unexpected' }
$d = Find-Line $lines 'Post "\[DSH-WATCH\] KALI_DOWN 192' $s
$b = Find-Line $lines 'Post \("\[DSH-WATCH\] KALI_BACK 192' $s
if ($d -le $s -or $d -ge $e -or $b -le $s -or $b -ge $e) { throw 'bell lines not inside the block' }
$downLine = $lines[$d]
$backLine = $lines[$b]
$blk = @(
  '      # Kali bell is gated: KALI_DOWN only while a Kali task is on record (Test-KaliNeeded) AND Kali is unreachable;',
  '      # KALI_BACK only after such an alarm. Reachability flips without a task are log-only. First probe after birth stays silent.'
  '      $kaliNeed = Test-KaliNeeded'
  '      $kaliAlarmNew = ([bool]$kaliNeed.need -and (-not $up))'
  '      $kaliWhy = (" ping=" + $k.ping + " tcp8501=" + $k.tcp + " kaliTask=" + $kaliNeed.need + " (" + $kaliNeed.why + ")")'
  '      if ($null -eq $kaliState) {'
  '        if (-not $up) { Log ("KALI_DOWN (startup, no bell):" + $kaliWhy) } else { Log ("KALI_UP:" + $kaliWhy) }'
  '      } elseif ($kaliAlarmNew -and (-not $kaliAlarm)) {'
  $downLine
  '        Log ("KALI_DOWN:" + $kaliWhy)'
  '      } elseif ($kaliAlarm -and $up) {'
  $backLine
  '        Log ("KALI_BACK:" + $kaliWhy)'
  '      } elseif ($up -ne $kaliState) { Log ("KALI state change without a Kali task (no bell): up=" + $up + $kaliWhy) }'
  '      $kaliState = $up; $kaliAlarm = $kaliAlarmNew'
)
$lines.RemoveRange($s, 13)
$lines.InsertRange($s, [string[]]$blk)

# ---------- mod 4: alarm state init ----------
$pInit = '^\$kaliState = \$null\s*$'
if ((Count-Match $lines $pInit) -ne 1) { throw 'kaliState init line not found exactly once' }
$c = Find-Line $lines $pInit 0
$lines.Insert($c + 1, '$kaliAlarm = $false       # v2.7.1: true from a KALI_DOWN bell until Kali is reachable again (KALI_BACK bell)')

# ---------- mod 2: Test-KaliNeeded (before the section wrapper) ----------
$w = Find-Line $lines '^# ---------- section wrapper \(L\) ----------' 0
if ($w -lt 0) { throw 'section wrapper anchor not found' }
# expected shape: "}" (end of Test-Kali), one blank line, then the wrapper comment
if ($lines[$w - 2] -notmatch '^\}\s*$' -or $lines[$w - 1] -notmatch '^\s*$') { throw 'lines before the wrapper anchor are not "<blank> / }" as expected' }
$fn = @(
  '# ---------- Kali task gate (v2.7.1) ----------',
  '# Is a Kali task on record?  1) the flag file $KALI_FLAG exists and was (re)written within $KALI_FLAG_HOURS -- Shorekeeper / a DSH agent /',
  '#   the user creates or touches it when taking a task that needs the VM and deletes it when done;  2) optional, off by default: with',
  '#   $KALI_NEED_HOURS > 0 a session projcache file changed within that many hours that mentions "kali" or the Kali IP also counts.',
  '#   Returns @{ need = <bool>; why = <short reason> }. Never throws.',
  'function Test-KaliNeeded {',
  '  $why0 = "none"',
  '  try {',
  '    if ([System.IO.File]::Exists($KALI_FLAG)) {',
  '      $fi = New-Object System.IO.FileInfo($KALI_FLAG)',
  '      if (((Get-Date) - $fi.LastWriteTime).TotalHours -le $KALI_FLAG_HOURS) { return @{ need = $true; why = "flag" } }',
  '      $why0 = "flag-stale"',
  '    }',
  '  } catch { }',
  '  if ($KALI_NEED_HOURS -le 0) { return @{ need = $false; why = $why0 } }',
  '  try {',
  '    $cut = (Get-Date).AddHours(-$KALI_NEED_HOURS)',
  '    foreach ($f in $files) {',
  '      if ($f.LastWriteTime -lt $cut) { continue }',
  '      try {',
  '        $t = [System.IO.File]::ReadAllText($f.FullName)',
  '        if (($t -match "kali") -or ($t.Contains($KALI_HOST))) { return @{ need = $true; why = ("mention " + $f.BaseName.Substring(0, [Math]::Min(8, $f.BaseName.Length))) } }',
  '      } catch { }',
  '    }',
  '  } catch { }',
  '  return @{ need = $false; why = $why0 }',
  '}',
  ''
)
$lines.InsertRange($w, [string[]]$fn)

# ---------- mod 1: config ----------
$pCfg = '^\$KALI_EVERY\s*=\s*10\s*$'
if ((Count-Match $lines $pCfg) -ne 1) { throw 'KALI_EVERY config line not found exactly once' }
$k = Find-Line $lines $pCfg 0
$cfgNew = @(
  '$KALI_FLAG      = "D:\VCP\kali_task.flag"   # v2.7.1: flag present and fresh = a Kali task is on record -> unreachable Kali rings KALI_DOWN; without it Kali flips are log-only',
  '$KALI_FLAG_HOURS = 24                        # a flag not rewritten for this many hours counts as stale (= no task)',
  '$KALI_NEED_HOURS = 0                         # >0 = also count "kali" / Kali-IP mentions in session projcache files changed within N hours (talk about Kali -> false alarms); 0 = flag only'
)
for ($x = $cfgNew.Count - 1; $x -ge 0; $x--) { $lines.Insert($k + 1, $cfgNew[$x]) }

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
'patched : lines=' + ($newLf + 1) + ' bom=' + $newBom + ' CR=' + $newCr + ' LF=' + $newLf + ' parseErrors=' + $errCount + ' sha256=' + (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.Substring(0, 16)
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
