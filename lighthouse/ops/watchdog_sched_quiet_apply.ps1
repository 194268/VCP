# watchdog_sched_quiet_apply.ps1 -- install the tested v2.7.4 candidate over the live D:\VCP\dsh_watchdog.ps1 (v2.7.3)
# (v2.7.4: a turn started by a scheduled task whose TITLE matches $SCHED_QUIET_RE no longer rings Shorekeeper when its
#  output lands; it is a log line TURN_LANDED_QUIET instead. Every other bell is unchanged.)
# Builds of 2026-12-12: 01:56 first build (flat 60 min reach) installed over v2.7.3 with the default parameters;
# 02:3x second build (per-title reach: $SCHED_QUIET_LONG_RE / $SCHED_QUIET_LONG_MIN for the long morning sweep) installed
# over the first build with -ExpectedLiveSha 1F62396A...DBC0 and a -Backup path inside the sandbox directory, so
# D:\VCP\dsh_watchdog.ps1.bak-20261212-v273 keeps being the untouched v2.7.3 rollback copy.
# ASCII only. Run under Windows PowerShell 5.1 (the engine of the live watchdog), see the bottom of this file.
# Default = dry run: validate the candidate and the live file, print hashes and the diff size, change nothing.
# -Apply = same validation, then back up the live file and swap the candidate in (atomic replace).
# Never touches the running watchdog instance: the new script is picked up at the next rotation (HANDOVER).
param(
  [string]$Live = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Candidate = 'D:\VCP\ops\sandbox\wd274\dsh_watchdog.ps1',
  [string]$Backup = 'D:\VCP\dsh_watchdog.ps1.bak-20261212-v273',
  [string]$ExpectedLiveSha = 'B4777037DF389166DFF3FBF1BAE5181C2111B05B2BE77AFB72CA3968C3C7EE23',
  [string]$ExpectedNewSha = '',
  [switch]$Apply
)
$ErrorActionPreference = 'Stop'
'engine=' + $PSVersionTable.PSVersion.ToString() + ' mode=' + $(if ($Apply) { 'APPLY' } else { 'dry-run' })
if ($PSVersionTable.PSVersion.Major -ne 5) { throw 'run this under Windows PowerShell 5.1 (powershell.exe), the engine of the live watchdog' }

function Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Count-Line([string[]]$lines, [string]$pattern) { $n = 0; foreach ($l in $lines) { if ($l -match $pattern) { $n++ } }; return $n }
function Inspect([string]$p) {
  # BOM / strict UTF-8 / line endings / parse errors of a watchdog script
  $b = [System.IO.File]::ReadAllBytes($p)
  $bom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
  $utf8ok = $true; $t = $null; $off = 0
  if ($bom) { $off = 3 }
  try { $strict = New-Object System.Text.UTF8Encoding($false, $true); $t = $strict.GetString($b, $off, ($b.Length - $off)) } catch { $utf8ok = $false }
  $cr = 0; $lf = 0
  if ($null -ne $t) { $cr = ([regex]::Matches($t, "`r")).Count; $lf = ([regex]::Matches($t, "`n")).Count }
  $pe = $null; $tk = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$tk, [ref]$pe)
  return @{ bytes = $b.Length; bom = $bom; utf8 = $utf8ok; cr = $cr; lf = $lf; parseErrors = @($pe).Count; text = $t }
}

# ---------- live file ----------
if (-not (Test-Path -LiteralPath $Live -PathType Leaf)) { throw ('live file not found: ' + $Live) }
$liveSha = Sha $Live
'live     : bytes=' + (Get-Item -LiteralPath $Live).Length + ' sha256=' + $liveSha
if ($liveSha -eq $ExpectedNewSha -and $ExpectedNewSha -ne '') { 'live file already IS the new version; nothing to do'; exit 0 }
if ($liveSha -ne $ExpectedLiveSha) { throw ('live file is not the patch base v2.7.3 (sha256 ' + $ExpectedLiveSha + '). Somebody changed it since; re-diff before installing. Abort, nothing changed.') }
$il = Inspect $Live
if ((-not $il.bom) -or (-not $il.utf8) -or $il.parseErrors -ne 0) { throw ('live file failed the sanity check: bom=' + $il.bom + ' utf8=' + $il.utf8 + ' parseErrors=' + $il.parseErrors) }
$liveLines = $il.text.Replace("`r`n", "`n").Split("`n")

# ---------- candidate ----------
if (-not (Test-Path -LiteralPath $Candidate -PathType Leaf)) { throw ('candidate not found: ' + $Candidate) }
$candSha = Sha $Candidate
'candidate: bytes=' + (Get-Item -LiteralPath $Candidate).Length + ' sha256=' + $candSha
if ($ExpectedNewSha -ne '' -and $candSha -ne $ExpectedNewSha) { throw ('candidate is not the tested build (sha256 ' + $ExpectedNewSha + '). Abort, nothing changed.') }
$ic = Inspect $Candidate
if (-not $ic.bom) { throw 'candidate has no UTF-8 BOM (PS 5.1 would misdecode every Chinese literal). Abort.' }
if (-not $ic.utf8) { throw 'candidate is not valid UTF-8. Abort.' }
if ($ic.cr -ne $ic.lf -or $ic.lf -eq 0) { throw ('candidate has mixed line endings: CR=' + $ic.cr + ' LF=' + $ic.lf + '. Abort.') }
if ($ic.parseErrors -ne 0) { throw ('candidate parse errors=' + $ic.parseErrors + '. Abort.') }
$candLines = $ic.text.Replace("`r`n", "`n").Split("`n")
$candSha2 = $candSha
$checks = @(
  @('version line', (Count-Line $candLines '^\$VERSION\s*=\s*"v2\.7\.4"\s*$'), 1),
  @('header line', (Count-Line $candLines '^# DSH watchdog v2\.7\.4 '), 1),
  @('new function Test-SchedQuiet', (Count-Line $candLines '^function Test-SchedQuiet\('), 1),
  @('new log keyword TURN_LANDED_QUIET (code line)', (Count-Line $candLines '^\s*Log \("TURN_LANDED_QUIET: "'), 1),
  @('setting $SCHED_QUIET_RE', (Count-Line $candLines '^\$SCHED_QUIET_RE\s*='), 1),
  @('setting $SCHED_QUIET_MIN', (Count-Line $candLines '^\$SCHED_QUIET_MIN\s*='), 1),
  @('setting $SCHED_QUIET_LONG_RE', (Count-Line $candLines '^\$SCHED_QUIET_LONG_RE\s*='), 1),
  @('setting $SCHED_QUIET_LONG_MIN', (Count-Line $candLines '^\$SCHED_QUIET_LONG_MIN\s*='), 1),
  @('setting $SCHEDULE_F', (Count-Line $candLines '^\$SCHEDULE_F\s*='), 1),
  @('call in the landing block', (Count-Line $candLines '\$qt = Test-SchedQuiet \$sid \$fp\.lpa'), 1),
  @('old version left in CODE lines (comments stripped)', (Count-Line ($candLines | Where-Object { $_ -notmatch '^\s*#' } | ForEach-Object { $_ -replace '#.*$', '' }) 'v2\.7\.[0-3]'), 0)
)
$bad = 0
foreach ($c in $checks) {
  $ok = ([int]$c[1] -eq [int]$c[2]); if (-not $ok) { $bad++ }
  '  [' + $(if ($ok) { 'ok' } else { 'BAD' }) + '] ' + $c[0] + ': ' + $c[1] + ' (expected ' + $c[2] + ')'
}
if ($bad -ne 0) { throw ('candidate failed ' + $bad + ' content check(s). Abort, nothing changed.') }
'  parse errors=0, BOM present, CRLF=' + $ic.cr + ', lines=' + $candLines.Count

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
if ($removed -gt 14) { throw 'more than 14 live lines disappear in the candidate; that is not the reviewed patch. Abort, nothing changed.' }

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
'live now : bytes=' + $if.bytes + ' bom=' + $if.bom + ' utf8=' + $if.utf8 + ' parseErrors=' + $if.parseErrors + ' sha256=' + (Sha $Live) + ' identicalToCandidate=' + ((Sha $Live) -eq $candSha)
'note     : the running instance keeps v2.7.3 until its next rotation; the heartbeat "version" shows v2.7.4 afterwards.'
