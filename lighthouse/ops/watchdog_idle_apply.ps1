# watchdog_idle_apply.ps1 -- install the tested v2.7.5 candidate over the live D:\VCP\dsh_watchdog.ps1 (v2.7.4)
# (v2.7.5: SESSION_IDLE rings only when the idle session is really stuck / really waiting for input -- pendingCalls, openStep or a
#  user question in its projcache record; a clean "finished for the day" idle is a SESSION_IDLE_QUIET log line, after $IDLE_CLEAN_HOURS
#  one info-level SESSION_IDLE_CLEAN notice, and a clean rotation no longer re-rings (SESSION_IDLE_INHERIT). Nothing else rings differently.)
# ASCII only. Run under Windows PowerShell 5.1 (the engine of the live watchdog), see the bottom of this file.
# Default = dry run: validate the candidate and the live file, print hashes and the diff size, change nothing.
# -Apply = same validation, then back up the live file and swap the candidate in (atomic replace).
# Never touches the running watchdog instance: the new script is picked up at the next rotation (HANDOVER).
param(
  [string]$Live = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Candidate = 'D:\VCP\ops\sandbox\wd275\dsh_watchdog.ps1',
  [string]$Backup = 'D:\VCP\dsh_watchdog.ps1.bak-20261214-pre-v2.7.5',
  [string]$ExpectedLiveSha = 'B0CE4A233CE3E5B97ED60FAB401FA988454B2189223AE3598BC74AB0543BA0E6',
  [string]$ExpectedNewSha = '062B7C5D24A5D8798D7F66DE6D2F817BA7879C47D4C3151F2DC04CBC0F0CBD59',
  [int]$ExpectRemoved = -1,
  [int]$ExpectAdded = -1,
  [switch]$Apply
)
$ErrorActionPreference = 'Stop'
'engine=' + $PSVersionTable.PSVersion.ToString() + ' mode=' + $(if ($Apply) { 'APPLY' } else { 'dry-run' })
if ($PSVersionTable.PSVersion.Major -ne 5) { throw 'run this under Windows PowerShell 5.1 (powershell.exe), the engine of the live watchdog' }

function Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Count-Line([string[]]$lines, [string]$pattern) { $n = 0; foreach ($l in $lines) { if ($l -match $pattern) { $n++ } }; return $n }
function Line-Of([string[]]$lines, [string]$pattern) { foreach ($l in $lines) { if ($l -match $pattern) { return $l } }; return $null }
function Inspect([string]$p) {
  # BOM / strict UTF-8 / line endings / parse errors of a watchdog script
  $b = [System.IO.File]::ReadAllBytes($p)
  $first4 = (($b | Select-Object -First 4 | ForEach-Object { $_.ToString('X2') }) -join ' ')
  $bom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
  $utf8ok = $true; $t = $null; $off = 0
  if ($bom) { $off = 3 }
  try { $strict = New-Object System.Text.UTF8Encoding($false, $true); $t = $strict.GetString($b, $off, ($b.Length - $off)) } catch { $utf8ok = $false }
  $cr = 0; $lf = 0; $bareLf = 0
  if ($null -ne $t) { $cr = ([regex]::Matches($t, "`r")).Count; $lf = ([regex]::Matches($t, "`n")).Count; $bareLf = ([regex]::Matches($t, "(?<!`r)`n")).Count }
  $pe = $null; $tk = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$tk, [ref]$pe)
  return @{ bytes = $b.Length; first4 = $first4; bom = $bom; utf8 = $utf8ok; cr = $cr; lf = $lf; bareLf = $bareLf; parseErrors = @($pe).Count; text = $t; ast = $ast }
}
function Functions-Of($ast) {
  $h = @{}
  foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $h[$f.Name] = $f.Extent.Text }
  return $h
}

# ---------- live file ----------
if (-not (Test-Path -LiteralPath $Live -PathType Leaf)) { throw ('live file not found: ' + $Live) }
$liveSha = Sha $Live
'live     : bytes=' + (Get-Item -LiteralPath $Live).Length + ' sha256=' + $liveSha
if ($liveSha -eq $ExpectedNewSha -and $ExpectedNewSha -ne '') { 'live file already IS the new version; nothing to do'; exit 0 }
if ($liveSha -ne $ExpectedLiveSha) { throw ('live file is not the patch base v2.7.4 (sha256 ' + $ExpectedLiveSha + '). Somebody changed it since; re-diff before installing. Abort, nothing changed.') }
$il = Inspect $Live
if ((-not $il.bom) -or (-not $il.utf8) -or $il.parseErrors -ne 0) { throw ('live file failed the sanity check: bom=' + $il.bom + ' utf8=' + $il.utf8 + ' parseErrors=' + $il.parseErrors) }
$liveLines = $il.text.Replace("`r`n", "`n").Split("`n")

# ---------- candidate ----------
if (-not (Test-Path -LiteralPath $Candidate -PathType Leaf)) { throw ('candidate not found: ' + $Candidate) }
$candSha = Sha $Candidate
'candidate: bytes=' + (Get-Item -LiteralPath $Candidate).Length + ' sha256=' + $candSha + ' first4=' + (Inspect $Candidate).first4
if ($ExpectedNewSha -ne '' -and $candSha -ne $ExpectedNewSha) { throw ('candidate is not the tested build (sha256 ' + $ExpectedNewSha + '). Abort, nothing changed.') }
$ic = Inspect $Candidate
if (-not $ic.bom) { throw 'candidate has no UTF-8 BOM (PS 5.1 would misdecode every Chinese literal). Abort.' }
if (-not $ic.utf8) { throw 'candidate is not valid UTF-8. Abort.' }
if ($ic.cr -ne $ic.lf -or $ic.lf -eq 0 -or $ic.bareLf -ne 0) { throw ('candidate has mixed line endings: CR=' + $ic.cr + ' LF=' + $ic.lf + ' bareLF=' + $ic.bareLf + '. Abort.') }
if ($ic.parseErrors -ne 0) { throw ('candidate parse errors=' + $ic.parseErrors + '. Abort.') }
$candLines = $ic.text.Replace("`r`n", "`n").Split("`n")
$codeLines = @($candLines | Where-Object { $_ -notmatch '^\s*#' } | ForEach-Object { $_ -replace '#.*$', '' })
$checks = @(
  @('version line', (Count-Line $candLines '^\$VERSION\s*=\s*"v2\.7\.5"\s*$'), 1),
  @('header line', (Count-Line $candLines '^# DSH watchdog v2\.7\.5 '), 1),
  @('new function Get-IdleBlock', (Count-Line $candLines '^function Get-IdleBlock\('), 1),
  @('setting $IDLE_CLEAN_HOURS', (Count-Line $candLines '^\$IDLE_CLEAN_HOURS\s*='), 1),
  @('setting $IDLE_LIVE_MIN', (Count-Line $candLines '^\$IDLE_LIVE_MIN\s*='), 1),
  @('log keyword SESSION_IDLE_QUIET (code line)', (Count-Line $candLines '^\s*Log \("SESSION_IDLE_QUIET: "'), 1),
  @('log keyword SESSION_IDLE_INHERIT (code line)', (Count-Line $candLines '^\s*Log \("SESSION_IDLE_INHERIT: "'), 1),
  @('bell meta branch SESSION_IDLE_CLEAN (info)', (Count-Line $candLines '^\s*elseif \(\$t -match "SESSION_IDLE_CLEAN"\) \{ \$kind = "SESSION_IDLE_CLEAN"; \$level = "info" \}\s*$'), 1),
  @('notice Post SESSION_IDLE_CLEAN', (Count-Line $candLines 'Post \("\[DSH-WATCH\] SESSION_IDLE_CLEAN '), 1),
  @('idle bell carries blocked(<why>)', (Count-Line $candLines 'blocked\(" \+ \$why \+ "\)"'), 1),
  @('old version left in CODE lines (comments stripped)', (Count-Line $codeLines 'v2\.7\.[0-4]'), 0),
  @('v2.7.4 kept: function Test-SchedQuiet', (Count-Line $candLines '^function Test-SchedQuiet\('), 1),
  @('v2.7.4 kept: call in the landing block', (Count-Line $candLines '\$qt = Test-SchedQuiet \$sid \$fp\.lpa'), 1),
  @('v2.7.4 kept: log keyword TURN_LANDED_QUIET (code line)', (Count-Line $candLines '^\s*Log \("TURN_LANDED_QUIET: "'), 1),
  @('v2.7.4 kept: $SCHED_QUIET_RE / _MIN / _LONG_RE / _LONG_MIN / $SCHEDULE_F', (Count-Line $candLines '^\$(SCHED_(QUIET_RE|QUIET_MIN|QUIET_LONG_RE|QUIET_LONG_MIN)|SCHEDULE_F)\s*='), 5)
)
$bad = 0
foreach ($c in $checks) {
  $ok = ([int]$c[1] -eq [int]$c[2]); if (-not $ok) { $bad++ }
  '  [' + $(if ($ok) { 'ok' } else { 'BAD' }) + '] ' + $c[0] + ': ' + $c[1] + ' (expected ' + $c[2] + ')'
}
if ($bad -ne 0) { throw ('candidate failed ' + $bad + ' content check(s). Abort, nothing changed.') }
'  parse errors=0, BOM present, CRLF=' + $ic.cr + ', bareLF=' + $ic.bareLf + ', lines=' + $candLines.Count

# ---------- settings that must be byte-identical to the live file ----------
foreach ($s in @('^\$IDLE_HOURS\s*=', '^\$MAX_HOURS\s*=', '^\$INTERVAL\s*=', '^\$WATCH_SESSIONS\s*=', '^\$WATCH_DIR\s*=', '^\$PENDING_TTL_MIN\s*=', '^\$MAX_ATTEMPTS\s*=', '^\$RETRY_GAP_SEC\s*=', '^\$KALI_FLAG_HOURS\s*=', '^\$KALI_NEED_HOURS\s*=', '^\$DSH_URL\s*=')) {
  $a = Line-Of $liveLines $s; $b = Line-Of $candLines $s
  if ($null -eq $a -or $null -eq $b -or $a -cne $b) { throw ('setting line differs from the live file: ' + $s + ' live=[' + $a + '] candidate=[' + $b + ']. Abort, nothing changed.') }
}
'  settings identical to live: IDLE_HOURS, MAX_HOURS, INTERVAL, WATCH_SESSIONS, WATCH_DIR, PENDING_TTL_MIN, MAX_ATTEMPTS, RETRY_GAP_SEC, KALI_FLAG_HOURS, KALI_NEED_HOURS, DSH_URL'

# ---------- functions: every live function byte-identical except Get-BellMeta (+1 branch); Get-IdleBlock is new ----------
$fL = Functions-Of $il.ast; $fC = Functions-Of $ic.ast
$fnDiff = @($fL.Keys | Where-Object { (-not $fC.ContainsKey($_)) -or ($fC[$_] -cne $fL[$_]) })
$fnNew = @($fC.Keys | Where-Object { -not $fL.ContainsKey($_) })
if ($fnDiff.Count -ne 1 -or $fnDiff[0] -ne 'Get-BellMeta' -or $fnNew.Count -ne 1 -or $fnNew[0] -ne 'Get-IdleBlock') { throw ('unexpected function changes: changed=[' + ($fnDiff -join ',') + '] new=[' + ($fnNew -join ',') + ']. Abort, nothing changed.') }
$bmExpected = $fL['Get-BellMeta'].Replace('  elseif ($t -match "SESSION_IDLE") { $kind = "SESSION_IDLE"; $level = "warn" }', '  elseif ($t -match "SESSION_IDLE_CLEAN") { $kind = "SESSION_IDLE_CLEAN"; $level = "info" }' + "`r`n" + '  elseif ($t -match "SESSION_IDLE") { $kind = "SESSION_IDLE"; $level = "warn" }')
if ($fC['Get-BellMeta'] -cne $bmExpected) { throw 'Get-BellMeta differs by more than the one SESSION_IDLE_CLEAN branch. Abort, nothing changed.' }
'  functions: changed=Get-BellMeta (+SESSION_IDLE_CLEAN branch only) new=Get-IdleBlock; all other ' + ($fL.Count - 1) + ' functions byte-identical'

# ---------- diff size against the live file ----------
$liveSet = New-Object 'System.Collections.Generic.Dictionary[string,int]'
foreach ($l in $liveLines) { if ($liveSet.ContainsKey($l)) { $liveSet[$l]++ } else { $liveSet.Add($l, 1) } }
$candSet = New-Object 'System.Collections.Generic.Dictionary[string,int]'
foreach ($l in $candLines) { if ($candSet.ContainsKey($l)) { $candSet[$l]++ } else { $candSet.Add($l, 1) } }
$removed = 0
foreach ($k in $liveSet.Keys) { $c = 0; if ($candSet.TryGetValue($k, [ref]$c)) { $c = $liveSet[$k] - $c } else { $c = $liveSet[$k] }; if ($c -gt 0) { $removed += $c } }
$added = 0
foreach ($k in $candSet.Keys) { $c = 0; if ($liveSet.TryGetValue($k, [ref]$c)) { $c = $candSet[$k] - $c } else { $c = $candSet[$k] }; if ($c -gt 0) { $added += $c } }
'diff     : lines removed=' + $removed + ' added=' + $added + ' (live ' + $liveLines.Count + ' lines -> candidate ' + $candLines.Count + ' lines)'
if ($ExpectRemoved -ge 0 -and $removed -ne $ExpectRemoved) { throw ('removed line count ' + $removed + ' is not the reviewed ' + $ExpectRemoved + '. Abort, nothing changed.') }
if ($ExpectAdded -ge 0 -and $added -ne $ExpectAdded) { throw ('added line count ' + $added + ' is not the reviewed ' + $ExpectAdded + '. Abort, nothing changed.') }
if ($removed -ne 14) { throw 'exactly 14 live lines must disappear in the candidate (header, $VERSION, UNCLEAN literal, 11 section-6 lines); that is not the reviewed patch. Abort, nothing changed.' }

# ---------- act ----------
if (-not $Apply) {
  'DRY RUN: validation passed, nothing changed. Re-run with -Apply to install.'
  exit 0
}
if (Test-Path -LiteralPath $Backup) {
  if ((Sha $Backup) -ne $ExpectedLiveSha) { throw ('backup path already holds a different file: ' + $Backup + '. Abort, nothing changed.') }
  'backup   : already present and verified: ' + $Backup
} else {
  Copy-Item -LiteralPath $Live -Destination $Backup
  if ((Sha $Backup) -ne $ExpectedLiveSha) { throw 'backup verification failed; live file untouched' }
  'backup   : ' + $Backup + ' sha256=' + (Sha $Backup)
}
if ((Sha $Live) -ne $ExpectedLiveSha) { throw 'live file changed during the run; backup kept, live file untouched' }
$tmp = $Live + '.tmp'
Copy-Item -LiteralPath $Candidate -Destination $tmp -Force
if ((Sha $tmp) -ne $candSha) { throw 'staged copy does not match the candidate; live file untouched' }
[System.IO.File]::Replace($tmp, $Live, [NullString]::Value)
$if = Inspect $Live
'APPLIED  : backup=' + $Backup
'live now : bytes=' + $if.bytes + ' first4=' + $if.first4 + ' bom=' + $if.bom + ' utf8=' + $if.utf8 + ' CRLF=' + $if.cr + ' bareLF=' + $if.bareLf + ' parseErrors=' + $if.parseErrors + ' sha256=' + (Sha $Live) + ' identicalToCandidate=' + ((Sha $Live) -eq $candSha)
'note     : the running instance keeps v2.7.4 until its next rotation (HANDOVER, 11 h lifetime); the heartbeat "version" shows v2.7.5 afterwards.'
