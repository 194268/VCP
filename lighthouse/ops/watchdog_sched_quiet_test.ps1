#requires -Version 5.1
<#
.SYNOPSIS
    v2.7.4 checks for D:\VCP\dsh_watchdog.ps1 (Q1: scheduled-task landings that must not ring Shorekeeper).

.DESCRIPTION
    ASCII only on purpose (Windows PowerShell 5.1 reads a BOM-less script with the ANSI code page). Run it with powershell.exe 5.1,
    i.e. the engine of the scheduled task SK-DSH-Watchdog:

        powershell -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\watchdog_sched_quiet_test.ps1 [-Candidate <path>]

    Sections
      T01-T03  file shape (UTF-8 BOM, CRLF only), parse errors, version stamps
      T04      Test-SchedQuiet / Get-Fp / Get-LastActivity and the $SCHED_* / $IDLE_HOURS settings are lifted out of the candidate (AST) and run here
      T05-T06  real projcache file of the lottery session, real schedule store: quiet / ring classification of every task title
      T07      replay: every delivery on record -> landing 2 min later; expectation from an independent re-implementation of the rule
      T07b     retro-audit: every TURN_LANDED beacon line since 12-08 -> would the new rule have rung?
      T08      guard cases on synthetic stores (window edges incl. the long reach of the morning sweep, human prompt, sibling task, other session, broken store ...)
      T09      the real main loop on a harness copy (own WATCH_DIR + schedule store, -SelfTest): one quiet landing, one ringing landing
      T10      the unmodified candidate with -SelfTest (real WATCH_DIR; SelfTest never sends anything to the bridge)
      T11      Q2: a copy without BOM must be reported (WARNING_NO_BOM) or must fail to parse
      T12      line diff candidate vs live script

    Reads (never writes): candidate, live script, D:\VCP\DSH\home\storages\schedule.json, projcache files, D:\VCP\dsh_watchdog.beacon.
    Writes: -Evidence, and the fixed -SelfTest locations of the script itself (D:\VCP\dsh_watchdog.selftest.log, D:\VCP\selftest\).
    Never: a request to the bridge, a restart of the running watchdog, D:\VCP\kali_task.flag, any change to a file it reads.
    Exit code 0 = every check passed.
#>
[CmdletBinding()]
param(
  [string]$Candidate         = 'D:\VCP\ops\sandbox\wd274\dsh_watchdog.ps1',
  [string]$Live              = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Evidence          = 'D:\VCP\ops\evidence_20261212\wd274',
  [string]$Schedule          = 'D:\VCP\DSH\home\storages\schedule.json',
  [string]$ProjcacheDir      = 'D:\VCP\DSH\home\storages\session_projcache\sessions',
  [string]$Beacon            = 'D:\VCP\dsh_watchdog.beacon',
  [string]$SelfTestLog       = 'D:\VCP\dsh_watchdog.selftest.log',
  [string]$SelfTestDir       = 'D:\VCP\selftest',
  [string]$ExpectedLiveSha   = 'B4777037DF389166DFF3FBF1BAE5181C2111B05B2BE77AFB72CA3968C3C7EE23',
  [int]$TimeoutSec           = 180
)
$ErrorActionPreference = 'Continue'      # same value as inside the watchdog: the functions under test must run with it
$script:pass = 0; $script:fail = 0
$script:out  = New-Object System.Collections.ArrayList
$Inv  = [Globalization.CultureInfo]::InvariantCulture
$E0   = New-Object DateTime(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Utf8Bom = New-Object System.Text.UTF8Encoding($true)

function Esc($s) { return [regex]::Replace([string]$s, '[^\x20-\x7E]', { param($m) ('\u{0:x4}' -f [int][char]$m.Value) }) }
function Out-Line($s) { $null = $script:out.Add([string]$s); [Console]::Out.WriteLine((Esc $s)) }
function Check($id, $ok, $detail) {
  if ($ok) { $script:pass++; Out-Line ('PASS ' + $id + ' ' + $detail) }
  else { $script:fail++; Out-Line ('FAIL ' + $id + ' ' + $detail) }
}
function Local($iso) { return ([datetime]::Parse([string]$iso, $Inv, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime() }
function Iso($d) { return ([datetime]$d).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", $Inv) }
function Ms-Local($ms) { return $E0.AddMilliseconds([int64]$ms).ToLocalTime() }
function Ms-Of($d) { return [int64](([datetime]$d).ToUniversalTime() - $E0).TotalMilliseconds }

function Find-Proj($pfx) {
  $f = @(Get-ChildItem -LiteralPath $ProjcacheDir -Filter ($pfx + '*.json') -File -ErrorAction SilentlyContinue) | Select-Object -First 1
  return $f
}
function Stamps-Of($t) {
  $stamps = New-Object System.Collections.ArrayList
  if ($t.lastDelivery -and $t.lastDelivery.deliveredAt) { $null = $stamps.Add([string]$t.lastDelivery.deliveredAt) }
  if ($t.deliveryHistory -and $t.deliveryHistory.records) { foreach ($r in @($t.deliveryHistory.records)) { if ($r -and $r.deliveredAt) { $null = $stamps.Add([string]$r.deliveredAt) } } }
  return ,$stamps
}
# Independent re-implementation of the v2.7.4 rule, written from the header comment (NOT from Test-SchedQuiet). $store = parsed schedule store.
function Decide-Quiet($sid, $lpaMs, $at, $store) {
  $r = @{ quiet = $false; title = $null; why = 'no task delivery inside the window'; lastAt = $null; lastTitle = $null }
  if ($null -eq $at) { $at = Get-Date }
  if ($null -eq $store) { $r.why = 'store unreadable'; return $r }
  $baseCut = $at.AddMinutes(-1 * $script:Min)
  $all = New-Object System.Collections.ArrayList
  foreach ($p in $store.tables.tasks.PSObject.Properties) {
    $t = $p.Value
    if (([string]$t.sessionId) -ne $sid) { continue }
    $reach = $script:Min
    if (([string]$t.record.title -imatch $script:Re) -and ([string]$t.record.title -imatch $script:LongRe) -and ($script:LongMin -gt $reach)) { $reach = $script:LongMin }
    $title = [string]$t.record.title
    foreach ($s in (Stamps-Of $t)) {
      $dl = Local $s
      $null = $all.Add(@{ at = $dl; title = $title; quiet = (($title -imatch $script:Re)); reach = $reach })
    }
  }
  $inWin = @($all | Where-Object { $_.quiet -and ($_.at -ge $at.AddMinutes(-1 * $_.reach)) -and ($_.at -le $at.AddMinutes(5)) })
  if ($inWin.Count -eq 0) { return $r }
  foreach ($d in $inWin) {
    if ($null -eq $r.lastAt -or $d.at -gt $r.lastAt) { $r.lastAt = $d.at; $r.lastTitle = $d.title }
  }
  $oldest = ($inWin | Sort-Object { $_.at } | Select-Object -First 1).at
  $since = $oldest
  if ($baseCut -lt $since) { $since = $baseCut }
  foreach ($d in $all) {
    if ($d.quiet -or ($d.at -lt $since) -or ($d.at -gt $at.AddMinutes(5))) { continue }
    $r.why = 'non-quiet task delivered inside the window: ' + $d.title
    return $r
  }
  if ($lpaMs -and ((Ms-Local $lpaMs) -gt $r.lastAt)) { $r.why = 'human prompt newer than the delivery'; return $r }
  $r.quiet = $true; $r.title = $r.lastTitle; $r.why = 'scheduled task output'
  return $r
}

function Run-SelfTest([string]$script, [string]$tag) {
  if (Test-Path -LiteralPath $SelfTestLog) { Remove-Item -LiteralPath $SelfTestLog -Force }
  $hb = Join-Path $SelfTestDir 'dsh_watchdog.heartbeat'
  if (Test-Path -LiteralPath $hb) { Remove-Item -LiteralPath $hb -Force }
  $so = Join-Path $Evidence ($tag + '.stdout.txt'); $se = Join-Path $Evidence ($tag + '.stderr.txt')
  $pr = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-SelfTest') -WindowStyle Hidden -RedirectStandardOutput $so -RedirectStandardError $se -PassThru
  $null = $pr.Handle
  $done = $pr.WaitForExit($TimeoutSec * 1000)
  if (-not $done) { try { $pr.Kill() } catch { } }
  Start-Sleep -Milliseconds 300
  $out = ''; if (Test-Path -LiteralPath $so) { $out = [System.IO.File]::ReadAllText($so, $Utf8) }
  $err = ''; if (Test-Path -LiteralPath $se) { $err = [System.IO.File]::ReadAllText($se, $Utf8) }
  $lt = ''; if (Test-Path -LiteralPath $SelfTestLog) { $lt = [System.IO.File]::ReadAllText($SelfTestLog, $Utf8); Copy-Item -LiteralPath $SelfTestLog -Destination (Join-Path $Evidence ($tag + '.log')) -Force }
  $ht = ''; if (Test-Path -LiteralPath $hb) { $ht = [System.IO.File]::ReadAllText($hb, $Utf8); Copy-Item -LiteralPath $hb -Destination (Join-Path $Evidence ($tag + '.heartbeat.json')) -Force }
  $code = -1; if ($done) { $code = $pr.ExitCode }
  return @{ ok = ($done -and ($code -eq 0)); timedOut = (-not $done); code = $code; out = $out; err = $err; log = $lt; hb = $ht }
}

# ======================================================================================================================
Out-Line ('== watchdog v2.7.4 test  engine=' + $PSVersionTable.PSVersion.ToString() + '  start=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Out-Line ('candidate=' + $Candidate)
if (-not (Test-Path -LiteralPath $Candidate)) { Check 'T00-candidate-exists' $false $Candidate; exit 1 }
if (-not (Test-Path -LiteralPath $Evidence)) { $null = New-Item -ItemType Directory -Path $Evidence -Force }
$sh = (Get-FileHash -LiteralPath $Candidate -Algorithm SHA256).Hash
Out-Line ('candidate sha256=' + $sh)

# ---------- T01 file shape ----------
$bytes = [System.IO.File]::ReadAllBytes($Candidate)
$hasBom = ($bytes.Length -gt 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
Check 'T01a-BOM' $hasBom ('first bytes ' + (($bytes[0..2] | ForEach-Object { $_.ToString('X2') }) -join ' ') + ' size=' + $bytes.Length)
$strict = New-Object System.Text.UTF8Encoding($false, $true)
$text = ''; $utf8ok = $true
try { $text = $strict.GetString($bytes) } catch { $utf8ok = $false }
Check 'T01b-UTF8' $utf8ok 'file is valid UTF-8'
$bareLf = ([regex]::Matches($text, "(?<!`r)`n")).Count
$crlf = ([regex]::Matches($text, "`r`n")).Count
Check 'T01c-CRLF' ($bareLf -eq 0 -and $crlf -gt 0) ('CRLF=' + $crlf + ' bareLF=' + $bareLf)
$text = $text.TrimStart([char]0xFEFF)

# ---------- T02 parse (PS 5.1 engine) ----------
$tk = $null; $pe = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Candidate, [ref]$tk, [ref]$pe)
$peA = @($pe)
Check 'T02-parse' ($peA.Count -eq 0) ('parse errors=' + $peA.Count + (($peA | ForEach-Object { ' | line ' + $_.Extent.StartLineNumber + ': ' + $_.Message }) -join ''))
if ($peA.Count -gt 0) { Out-Line ('RESULT pass=' + $script:pass + ' fail=' + $script:fail); [System.IO.File]::WriteAllLines((Join-Path $Evidence 'test_out.txt'), [string[]]$script:out.ToArray(), $Utf8Bom); exit 1 }

# ---------- T03 version stamps ----------
$tLines = $text -split "`r`n"
$code = (($tLines | ForEach-Object { ($_ -replace '#.*$', '') }) -join "`n")
Check 'T03a-version-var' ($code -match '\$VERSION\s*=\s*"v2\.7\.4"') '$VERSION = "v2.7.4"'
Check 'T03b-header' ($tLines[0] -match '^# DSH watchdog v2\.7\.4 ') ('line 1 = ' + $tLines[0])
Check 'T03c-unclean-bell' ($code -match 'watchdog v2\.7\.4 UNCLEAN restart') 'unclean-restart bell names v2.7.4'
$old = @($tLines | Where-Object { (($_ -replace '#.*$', '')) -match 'v2\.7\.[0-3]' })
Check 'T03d-no-old-version' ($old.Count -eq 0) ('code lines still naming v2.7.0-v2.7.3: ' + $old.Count)

# ---------- T04 lift functions + settings out of the candidate ----------
$want = @('Test-SchedQuiet', 'Get-Fp', 'Get-LastActivity')
$fns = $ast.FindAll({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($want -contains $n.Name) }, $false)
$cfgWanted = @('SCHEDULE_F', 'SCHED_QUIET_RE', 'SCHED_QUIET_MIN', 'SCHED_QUIET_LONG_RE', 'SCHED_QUIET_LONG_MIN', 'IDLE_HOURS')
$asg = @($ast.EndBlock.Statements | Where-Object { ($_ -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($_.Left -is [System.Management.Automation.Language.VariableExpressionAst]) -and ($cfgWanted -contains $_.Left.VariablePath.UserPath) })
foreach ($f in $fns) { Invoke-Expression $f.Extent.Text }
foreach ($a in $asg) { Invoke-Expression $a.Extent.Text }
$lifted = (@($fns | ForEach-Object { $_.Name }) -join ',')
Check 'T04a-lift' ((@($fns).Count -eq 3) -and (@($asg).Count -eq 6) -and ($null -ne (Get-Command Test-SchedQuiet -ErrorAction SilentlyContinue))) ('functions=' + $lifted + ' settings=' + @($asg).Count)
$script:Re = [string]$SCHED_QUIET_RE
$script:Min = [double]$SCHED_QUIET_MIN
$script:LongRe = [string]$SCHED_QUIET_LONG_RE
$script:LongMin = [double]$SCHED_QUIET_LONG_MIN
$realSchedF = [string]$SCHEDULE_F
Check 'T04b-settings' (($script:Re.Length -gt 0) -and ($script:Min -eq 60) -and ($script:LongRe.Length -gt 0) -and ($script:LongMin -eq 300) -and ($realSchedF -eq $Schedule)) ('SCHED_QUIET_RE=' + (Esc $script:Re) + ' SCHED_QUIET_MIN=' + $script:Min + ' SCHED_QUIET_LONG_RE=' + (Esc $script:LongRe) + ' SCHED_QUIET_LONG_MIN=' + $script:LongMin + ' SCHEDULE_F=' + $realSchedF)
Check 'T04c-wired' (($code -match 'Test-SchedQuiet \$sid \$fp\.lpa') -and ($code -match 'TURN_LANDED_QUIET') -and ($code -match 'quiet = 0') -and ($code -match '" quiet="') -and ($code -match 'WARNING_NO_BOM')) 'landing block, stats.quiet, DAY_SUMMARY quiet=, WARNING_NO_BOM present'
$utcFix = ($code -match "SpecifyKind\(\[datetime\]'1970-01-01', \[DateTimeKind\]::Utc\)")
Check 'T04d-epoch-conversion' $utcFix 'Test-SchedQuiet converts the epoch-ms prompt clock as UTC'

# ---------- T05 real lottery projcache ----------
$lot = Find-Proj 'session-4b1d12a2'
$fpLot = $null
if ($lot) { $fpLot = Get-Fp $lot }
Check 'T05a-lottery-fp' ($null -ne $fpLot -and $fpLot.turns -ge 151) $(if ($fpLot) { 'file=' + $lot.Name + ' turns=' + $fpLot.turns + ' resp=' + $fpLot.resp + ' lpa=' + $fpLot.lpa } else { 'session-4b1d12a2 projcache not found' })
$lpaLot = $null
if ($null -ne $fpLot) { $lpaLot = $fpLot.lpa }
if ($lpaLot) {
  Out-Line ('  info lastPromptAt=' + $lpaLot + ' -> local ' + (Ms-Local $lpaLot).ToString('yyyy-MM-dd HH:mm:ss') + ' | the v2.7.0 expression ([datetime]''1970-01-01'').AddMilliseconds().ToLocalTime() gives ' + (([datetime]'1970-01-01').AddMilliseconds([int64]$lpaLot).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss') + ' (Kind of [datetime]''1970-01-01'' = ' + ([datetime]'1970-01-01').Kind + ')')
}
$laLot = $null
if ($lot) { $laLot = Get-LastActivity $lot }
if ($laLot) { Out-Line ('  info Get-LastActivity(lottery)=' + $laLot.ToString('yyyy-MM-dd HH:mm:ss') + ' IDLE_HOURS=' + $IDLE_HOURS) }
if ($lot) {
  $jl = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($lot.FullName, $Utf8))
  $rowL = @($jl.record.rows)[0]
  if ($rowL.timeContext.val.lastMessageTime) { Out-Line ('  info lastMessageTime=' + $rowL.timeContext.val.lastMessageTime + ' -> local ' + (Ms-Local $rowL.timeContext.val.lastMessageTime).ToString('yyyy-MM-dd HH:mm:ss')) }
}

# ---------- T06 title classification of the real store ----------
$real = $null
try { $real = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($Schedule, $Utf8)) } catch { $real = $null }
Check 'T06a-store' ($null -ne $real -and $null -ne $real.tables.tasks) 'schedule store parsed'
$tasks = $null; if ($null -ne $real) { $tasks = $real.tables.tasks }
$bySess = @{}
if ($null -ne $tasks) {
  foreach ($p in $tasks.PSObject.Properties) {
    $t = $p.Value
    $sid = [string]$t.sessionId
    $title = [string]$t.record.title
    $quiet = ($title -imatch $script:Re)
    if (-not $bySess.ContainsKey($sid)) { $bySess[$sid] = @{ quiet = (New-Object System.Collections.ArrayList); ring = (New-Object System.Collections.ArrayList) } }
    $bucket = 'ring'; if ($quiet) { $bucket = 'quiet' }
    $null = $bySess[$sid][$bucket].Add($title)
  }
}
$lotQ = 0; $lotAll = 0; $bossRing = 0; $bossAll = 0
foreach ($k in (@($bySess.Keys) | Sort-Object)) {
  $q = $bySess[$k].quiet.Count; $r = $bySess[$k].ring.Count
  Out-Line ('  session ' + $k + ' : tasks=' + ($q + $r) + ' quiet=' + $q + ' ring=' + $r)
  foreach ($x in $bySess[$k].quiet) { Out-Line ('     QUIET ' + (Esc $x)) }
  foreach ($x in $bySess[$k].ring) { Out-Line ('     RING  ' + (Esc $x)) }
  if ($k -like 'session-4b1d12a2*') { $lotQ += $q; $lotAll += ($q + $r) }
  if ($k -like 'session-654809ae*') { $bossRing += $r; $bossAll += ($q + $r) }
}
Check 'T06b-lottery-covered' ($lotQ -ge 1) ('lottery session 4b1d12a2: quiet tasks=' + $lotQ + ' of ' + $lotAll + ' (the others keep ringing, see list)')
Check 'T06c-boss-unchanged' ($bossAll -gt 0 -and $bossRing -eq $bossAll) ('Boss session 654809ae: ringing tasks=' + $bossRing + ' of ' + $bossAll)

# ---------- T07 replay of every delivery on record ----------
$lpaCache = @{}
function Get-Lpa($sid) {
  if ($lpaCache.ContainsKey($sid)) { return $lpaCache[$sid] }
  $v = $null
  $f = Find-Proj $sid
  if ($f) { $x = Get-Fp $f; if ($null -ne $x) { $v = $x.lpa } }
  $lpaCache[$sid] = $v
  return $v
}
$tot = 0; $expQ = 0; $bad = 0; $expQLot = 0
if ($null -ne $tasks) {
  foreach ($p in $tasks.PSObject.Properties) {
    $t = $p.Value
    $sid = [string]$t.sessionId
    foreach ($s in (Stamps-Of $t)) {
      $dl = Local $s
      $landing = $dl.AddMinutes(2)
      $lpa = Get-Lpa $sid
      $exp = (Decide-Quiet $sid $lpa $landing $real).quiet
      $got = Test-SchedQuiet $sid $lpa $landing
      $gotQ = (-not [string]::IsNullOrEmpty([string]$got))
      $tot++
      if ($exp) { $expQ++ }
      if ($sid -like 'session-4b1d12a2*' -and $exp) { $expQLot++ }
      if ($exp -ne $gotQ) { $bad++; Out-Line ('  MISMATCH sid=' + $sid + ' title=' + (Esc ([string]$t.record.title)) + ' delivered=' + $dl.ToString('MM-dd HH:mm') + ' expectedQuiet=' + $exp + ' got=' + (Esc $got)) }
    }
  }
}
Check 'T07-replay' ($bad -eq 0 -and $tot -gt 0 -and $expQ -gt 0) ('deliveries=' + $tot + ' expectedQuiet=' + $expQ + ' (lottery session ' + $expQLot + ') mismatches=' + $bad)

# ---------- T07b retro-audit of the landing bells that really rang ----------
$bellTot = 0; $bellQ = 0; $bellNoFile = 0
$byDay = @{}
$audit = New-Object System.Collections.ArrayList
if (Test-Path -LiteralPath $Beacon) {
  foreach ($line in [System.IO.File]::ReadAllLines($Beacon, $Utf8)) {
    if ([string]::IsNullOrWhiteSpace($line) -or ($line -notmatch '"kind":"TURN_LANDED"')) { continue }
    try { $o = ConvertFrom-Json -InputObject $line } catch { continue }
    $m = [regex]::Match([string]$o.msg, 'session (?:session-)?(\w{8})')
    $mt = [regex]::Match([string]$o.msg, 'turn #(\d+)')
    if (-not $m.Success) { continue }
    $bt = [datetime]::ParseExact([string]$o.obs, 'yyyy-MM-dd HH:mm:ss', $Inv)
    $f = Find-Proj ('session-' + $m.Groups[1].Value)
    if (-not $f) { $bellNoFile++; $null = $audit.Add(($bt.ToString('MM-dd HH:mm') + ' ' + $m.Groups[1].Value + ' turn#' + $mt.Groups[1].Value + ' : projcache file gone, not auditable')); continue }
    $sid = $f.BaseName
    $lpa = Get-Lpa $sid
    $d = Decide-Quiet $sid $lpa $bt $real
    $got = Test-SchedQuiet $sid $lpa $bt
    $gotQ = (-not [string]::IsNullOrEmpty([string]$got))
    $bellTot++
    if ($gotQ) { $bellQ++ }
    $dayKey = $bt.ToString('yyyy-MM-dd')
    if (-not $byDay.ContainsKey($dayKey)) { $byDay[$dayKey] = @{ q = 0; r = 0 } }
    if ($gotQ) { $byDay[$dayKey].q++ } else { $byDay[$dayKey].r++ }
    $verdict = 'RING'
    if ($gotQ) { $verdict = 'QUIET' }
    $extra = ''
    if ($null -ne $d.lastAt) { $extra = ' | last delivery ' + [int]($bt - $d.lastAt).TotalMinutes + ' min before: ' + (Esc $d.lastTitle) }
    $null = $audit.Add(($bt.ToString('MM-dd HH:mm') + ' ' + $m.Groups[1].Value + ' turn#' + $mt.Groups[1].Value + ' -> would be ' + $verdict + ' (' + $d.why + ')' + $extra + ' | code agrees=' + ($gotQ -eq $d.quiet)))
  }
}
foreach ($a in $audit) { Out-Line ('  ' + $a) }
$dayStr = ''
foreach ($k in (@($byDay.Keys) | Sort-Object)) { $dayStr += $k + ' bells=' + ($byDay[$k].q + $byDay[$k].r) + ' quiet=' + $byDay[$k].q + ' ring=' + $byDay[$k].r + '; ' }
$disagree = @($audit | Where-Object { $_ -match 'code agrees=False' }).Count
Check 'T07b-retro-audit' ($bellTot -gt 0 -and $disagree -eq 0) ('landing bells audited=' + $bellTot + ' (not auditable=' + $bellNoFile + ') would-be-quiet=' + $bellQ + ' would-still-ring=' + ($bellTot - $bellQ) + ' | ' + $dayStr + '| code vs independent rule disagreements=' + $disagree)

# ---------- T08 guard cases on synthetic stores ----------
$SynthDir = Join-Path $Evidence 'synth'
if (-not (Test-Path -LiteralPath $SynthDir)) { $null = New-Item -ItemType Directory -Path $SynthDir -Force }
function Write-Synth($defs, [string]$name) {
  $obj = [ordered]@{ tables = [ordered]@{ tasks = [ordered]@{} } }
  $i = 0
  foreach ($d in @($defs)) {
    $i++
    $st = @(); if ($d.ContainsKey('stamps')) { $st = @($d['stamps']) }
    $recs = @()
    foreach ($s in $st) { $recs += ,([ordered]@{ deliveredAt = [string]$s }) }
    $last = $null
    if ($st.Count -gt 0 -and (-not $d.ContainsKey('noLast'))) { $last = [ordered]@{ deliveredAt = [string]$st[$st.Count - 1] } }
    $hist = [ordered]@{ records = $recs }
    if ($d.ContainsKey('noHist')) { $hist = [ordered]@{ records = @() } }
    $id = 'schedule-' + $name + '-' + $i
    $obj.tables.tasks[$id] = [ordered]@{ sessionId = [string]$d['sid']; record = [ordered]@{ id = $id; title = [string]$d['title'] }; lastDelivery = $last; deliveryHistory = $hist }
  }
  $path = Join-Path $SynthDir ($name + '.json')
  [System.IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $obj -Depth 8), $Utf8)
  return $path
}
$T0 = (Get-Date).AddMinutes(-30)
$SQ = 'session-QQQQ'
$DEF_Q  = @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $T0)) } )
$cases = New-Object System.Collections.ArrayList
function Add-Case($name, $path, $sid, $lpaMs, $at, $exp) { $null = $script:cases.Add(@{ name = $name; path = $path; sid = $sid; lpa = $lpaMs; at = $at; exp = $exp }) }
$pA = Write-Synth $DEF_Q 'c01'
Add-Case 'C01 landing 2 min after the quiet delivery' $pA $SQ $null ($T0.AddMinutes(2)) $true
Add-Case 'C02 landing 59 min after the delivery (inside window)' $pA $SQ $null ($T0.AddMinutes(59)) $true
Add-Case 'C03 landing 61 min after the delivery (outside window)' $pA $SQ $null ($T0.AddMinutes(61)) $false
Add-Case 'C04 human prompt 5 min AFTER the delivery' $pA $SQ (Ms-Of ($T0.AddMinutes(5))) ($T0.AddMinutes(10)) $false
Add-Case 'C05 human prompt 5 min BEFORE the delivery' $pA $SQ (Ms-Of ($T0.AddMinutes(-5))) ($T0.AddMinutes(10)) $true
Add-Case 'C06 landing time omitted (now), delivery 30 min ago' $pA $SQ $null $null $true
Add-Case 'C08 another session lands' $pA 'session-ZZZZ' $null ($T0.AddMinutes(2)) $false
Add-Case 'C23 session id does not match exactly' $pA ($SQ + '-extra') $null ($T0.AddMinutes(2)) $false
Add-Case 'C24 landing at the very minute of the delivery' $pA $SQ $null $T0 $true
$pB = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $T0)) }, @{ sid = $SQ; title = 'ring boss apply'; stamps = @((Iso ($T0.AddMinutes(1)))) } ) 'c06'
Add-Case 'C06b non-quiet sibling task delivered inside the window' $pB $SQ $null ($T0.AddMinutes(10)) $false
$pC = Write-Synth @( @{ sid = $SQ; title = 'ring boss apply'; stamps = @((Iso ($T0.AddMinutes(-90)))) }, @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $T0)) } ) 'c07'
Add-Case 'C07 non-quiet task delivered 90 min earlier (outside window)' $pC $SQ $null ($T0.AddMinutes(2)) $true
$pD = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso ((Get-Date).AddMinutes(30)))) } ) 'c09'
Add-Case 'C09 delivery stamp lies in the future (clock problem)' $pD $SQ $null (Get-Date) $false
$pE = Write-Synth @( @{ sid = $SQ; title = 'ORACLE upper case'; stamps = @((Iso $T0)) } ) 'c11'
Add-Case 'C11 title match is case-insensitive' $pE $SQ $null ($T0.AddMinutes(2)) $true
$pF = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle a'; stamps = @((Iso $T0)) }, @{ sid = $SQ; title = 'quiet draw oracle b'; stamps = @((Iso $T0)) } ) 'c12'
Add-Case 'C12 two quiet tasks with the same stamp' $pF $SQ $null ($T0.AddMinutes(2)) $true
$pG = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle a'; stamps = @((Iso $T0)) }, @{ sid = $SQ; title = 'ring boss b'; stamps = @((Iso $T0)) } ) 'c13'
Add-Case 'C13 quiet + non-quiet task with the same stamp' $pG $SQ $null ($T0.AddMinutes(2)) $false
# C26-C31 long reach of a title that also matches $SCHED_QUIET_LONG_RE (title built from code points: this file is ASCII)
$CS = ([string][char]0x6668 + [string][char]0x626B)
$TL = (Get-Date).AddMinutes(-256)
$pL = Write-Synth @( @{ sid = $SQ; title = ('daily ' + $CS + ' sweep'); stamps = @((Iso $TL)) } ) 'c26'
Add-Case 'C26 long-running quiet title, landing 256 min after the delivery (12-11 morning sweep)' $pL $SQ $null ($TL.AddMinutes(256)) $true
Add-Case 'C27 long-running quiet title, landing 301 min after the delivery' $pL $SQ $null ($TL.AddMinutes(301)) $false
Add-Case 'C28 long-running quiet title, human prompt 100 min after the delivery' $pL $SQ (Ms-Of ($TL.AddMinutes(100))) ($TL.AddMinutes(256)) $false
$pM = Write-Synth @( @{ sid = $SQ; title = ('daily ' + $CS + ' sweep'); stamps = @((Iso $TL)) }, @{ sid = $SQ; title = 'ring boss apply'; stamps = @((Iso ($TL.AddMinutes(100)))) } ) 'c30'
Add-Case 'C30 long-running quiet title, non-quiet task delivered 100 min after it' $pM $SQ $null ($TL.AddMinutes(200)) $false
$pN = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $TL)) } ) 'c31'
Add-Case 'C31 ordinary quiet title, landing 200 min after the delivery (base reach only)' $pN $SQ $null ($TL.AddMinutes(200)) $false
$pH = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $T0)); noLast = $true } ) 'c14'
Add-Case 'C14 stamp only in deliveryHistory (no lastDelivery)' $pH $SQ $null ($T0.AddMinutes(2)) $true
$pI = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @((Iso $T0)); noHist = $true } ) 'c15'
Add-Case 'C15 stamp only in lastDelivery (no history)' $pI $SQ $null ($T0.AddMinutes(2)) $true
$pJ = Write-Synth @( @{ sid = $SQ; title = 'quiet oracle x'; stamps = @() } ) 'c25'
Add-Case 'C25 quiet task that was never delivered' $pJ $SQ $null ($T0.AddMinutes(2)) $false
$pEmpty = Join-Path $SynthDir 'empty.json'; [System.IO.File]::WriteAllText($pEmpty, '', $Utf8)
$pCorrupt = Join-Path $SynthDir 'corrupt.json'; [System.IO.File]::WriteAllText($pCorrupt, '{ "tables": { "tasks": { "x": ', $Utf8)
$pNoTables = Write-Synth @() 'c19'
Add-Case 'C16 store file missing' (Join-Path $SynthDir 'does-not-exist.json') $SQ $null ($T0.AddMinutes(2)) $false
Add-Case 'C17 store file empty' $pEmpty $SQ $null ($T0.AddMinutes(2)) $false
Add-Case 'C18 store file corrupt JSON' $pCorrupt $SQ $null ($T0.AddMinutes(2)) $false
Add-Case 'C19 store without tasks' $pNoTables $SQ $null ($T0.AddMinutes(2)) $false
$caseBad = 0; $caseN = 0; $indBad = 0
foreach ($c in $cases) {
  $caseN++
  $SCHEDULE_F = [string]$c.path
  $got = Test-SchedQuiet $c.sid $c.lpa $c.at
  $gotQ = (-not [string]::IsNullOrEmpty([string]$got))
  $st = 'PASS'
  if ($gotQ -ne $c.exp) { $st = 'FAIL'; $caseBad++ }
  $ind = 'n/a'
  $parsed = $null
  try { $raw = [System.IO.File]::ReadAllText([string]$c.path, [System.Text.Encoding]::UTF8); if (-not [string]::IsNullOrWhiteSpace($raw)) { $parsed = ConvertFrom-Json -InputObject $raw } } catch { $parsed = $null }
  if ($null -ne $parsed -and $null -ne $parsed.tables.tasks) {
    $d = Decide-Quiet $c.sid $c.lpa $c.at $parsed
    $ind = 'independent rule agrees=' + ($d.quiet -eq $c.exp)
    if ($d.quiet -ne $c.exp) { $indBad++ }
  }
  Out-Line ('  ' + $st + ' ' + $c.name + ' -> ' + $(if ($gotQ) { 'QUIET' } else { 'RING' }) + ' (expected ' + $(if ($c.exp) { 'QUIET' } else { 'RING' }) + ') ' + $ind)
}
Check 'T08-guards' ($caseBad -eq 0 -and $caseN -eq 27) ('cases=' + $caseN + ' failed=' + $caseBad)
Check 'T08b-independent-rule' ($indBad -eq 0) ('independent re-implementation disagrees with the hand-written expectation in ' + $indBad + ' cases')
# C20 / C21: settings emptied (fail-open)
$SCHEDULE_F = $pA
$reSave = $SCHED_QUIET_RE; $SCHED_QUIET_RE = ''
$r20 = Test-SchedQuiet $SQ $null ($T0.AddMinutes(2)); $SCHED_QUIET_RE = $reSave
Check 'T08-C20-empty-regex-rings' ([string]::IsNullOrEmpty([string]$r20)) 'empty $SCHED_QUIET_RE -> ring'
$minSave = $SCHED_QUIET_MIN; $SCHED_QUIET_MIN = 0
$r21 = Test-SchedQuiet $SQ $null ($T0.AddMinutes(2)); $SCHED_QUIET_MIN = $minSave
Check 'T08-C21-zero-window-rings' ([string]::IsNullOrEmpty([string]$r21)) '$SCHED_QUIET_MIN = 0 -> ring'
$SCHEDULE_F = $realSchedF

# ---------- T09 the real main loop on a harness copy ----------
function Replace-Once([string]$s, [string]$pattern, [string]$to) {   # literal splice; '$1' inside $to = text of capture group 1
  $ms = [regex]::Matches($s, $pattern)
  if ($ms.Count -ne 1) { throw ('harness anchor found ' + $ms.Count + ' times: ' + $pattern) }
  $m = $ms[0]
  $rep = $to.Replace('$1', $m.Groups[1].Value)
  return ($s.Substring(0, $m.Index) + $rep + $s.Substring($m.Index + $m.Length))
}
function New-Proj($n, $resp) {
  $turns = New-Object System.Collections.ArrayList
  for ($i = 1; $i -le $n; $i++) { $null = $turns.Add([ordered]@{ turn = $i; seq = $i; prompt = ''; response = ($resp + '-' + $i) }) }
  $row = [ordered]@{}
  $row['turnOutline'] = [ordered]@{ val = [ordered]@{ turns = $turns } }
  $row['sessionListMetadata'] = [ordered]@{ val = [ordered]@{ lastPromptAt = $null } }
  $row['timeContext'] = [ordered]@{ val = [ordered]@{ lastMessageTime = $null } }
  $row['sessionStats'] = [ordered]@{ val = [ordered]@{ pendingCalls = [ordered]@{} } }
  $row['permissions'] = [ordered]@{ val = [ordered]@{ approval = 'never' } }
  $row['userQuestions'] = [ordered]@{ val = [ordered]@{ active = $null } }
  return [ordered]@{ version = 1; record = [ordered]@{ rows = @($row) } }
}
function New-HarnessText([string]$src, [string]$proj, [string]$sched) {
  $s = $src
  $s = Replace-Once $s '(?m)^(\$WATCH_DIR[ \t]*=[ \t]*)"[^"\r\n]*"' ('$1"' + $proj + '"')
  $s = Replace-Once $s '(?m)^(\$SCHEDULE_F[ \t]*=[ \t]*)"[^"\r\n]*"' ('$1"' + $sched + '"')
  $s = Replace-Once $s '(?m)^(\$INTERVAL[ \t]*=[ \t]*)30(?=[ \t\r]*$)' '$13'
  $s = Replace-Once $s '(?m)^  if \(\$SelfTest\) \{ break \}[ \t\r]*$' '  if ($SelfTest -and ($script:loopN -ge 3)) { break }'
  # the touch matters: stage1/stage2 are written within one filesystem clock tick, so the copied file can keep the old stamp and be skipped as unchanged
  $inject = '  if ($SelfTest -and ($script:loopN -eq 1)) { Copy-Item -Path "' + (Join-Path (Split-Path $proj -Parent) 'stage2') + '\*" -Destination "' + $proj + '" -Force; Get-ChildItem -LiteralPath "' + $proj + '" -Filter *.json | ForEach-Object { $_.LastWriteTimeUtc = [datetime]::UtcNow }; Log "HARNESS_STAGE2: projcache files replaced" }'
  $s = Replace-Once $s '(?m)^  Start-Sleep -Seconds \$INTERVAL[ \t\r]*$' ($inject + "`r`n" + '  Start-Sleep -Seconds $INTERVAL')
  return $s
}
$hd = Join-Path $Evidence 'harness'
$hp = Join-Path $hd 'projcache'; $hst = Join-Path $hd 'stage2'
foreach ($d in @($hd, $hp, $hst)) { if (-not (Test-Path -LiteralPath $d)) { $null = New-Item -ItemType Directory -Path $d -Force } }
$nowS = Get-Date
$hsPath = Write-Synth @( @{ sid = 'session-QQQQ'; title = 'harness oracle task'; stamps = @((Iso ($nowS.AddMinutes(-1)))) }, @{ sid = 'session-RRRR'; title = 'harness other task'; stamps = @((Iso ($nowS.AddMinutes(-1)))) } ) 'harness'
foreach ($n in @('QQQQ', 'RRRR')) {
  [System.IO.File]::WriteAllText((Join-Path $hp ('session-' + $n + '.json')), (ConvertTo-Json -InputObject (New-Proj 1 'r1') -Depth 10), $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $hst ('session-' + $n + '.json')), (ConvertTo-Json -InputObject (New-Proj 2 'r2-longer') -Depth 10), $Utf8)
}
$harnessScript = Join-Path $hd 'wd_harness.ps1'
[System.IO.File]::WriteAllText($harnessScript, (New-HarnessText $text $hp $hsPath), $Utf8Bom)
$r9 = Run-SelfTest $harnessScript 't09_harness'
$l9 = [string]$r9.log
$q9 = ($l9 -match 'TURN_LANDED_QUIET: session-QQQQ turn #2 \(resp [0-9]+ chars\) scheduled task output, no bell: harness oracle task')
$r9r = ($l9 -match 'SELFTEST_POST_SKIPPED: \[DSH-WATCH\] session session-RRRR turn #2 output landed')
$n9 = ($l9 -notmatch 'SELFTEST_POST_SKIPPED: \[DSH-WATCH\] session session-QQQQ')
$x9 = ($l9 -notmatch 'EXCEPTION ')
$o9 = ([string]$r9.out -match 'SELFTEST_OK sections=')
Check 'T09a-harness-ran' ($r9.ok -and $o9 -and $x9) ('exit=' + $r9.code + ' timedOut=' + $r9.timedOut + ' selftest_ok=' + $o9 + ' no_exception=' + $x9)
Check 'T09b-quiet-landing' ($q9 -and $n9) ('quiet session logged TURN_LANDED_QUIET=' + $q9 + ' and no bell for it=' + $n9)
Check 'T09c-ringing-landing' $r9r ('non-quiet session still reaches Post (SELFTEST_POST_SKIPPED)=' + $r9r)
$hbq = ([string]$r9.hb -match '"quiet":1')
$hbv = ([string]$r9.hb -match '"version":"v2\.7\.4"')
Check 'T09d-heartbeat' ($hbq -and $hbv) ('heartbeat stats.quiet=1: ' + $hbq + ' version v2.7.4: ' + $hbv)
foreach ($ln in ($l9 -split "`r`n")) { if ($ln -match 'QQQQ|RRRR|HARNESS|EXCEPTION|SELFTEST') { Out-Line ('  log: ' + $ln) } }
if (-not $r9.ok) { Out-Line ('  stderr: ' + (Esc ([string]$r9.err).Substring(0, [Math]::Min(600, ([string]$r9.err).Length)))) }

# ---------- T10 the unmodified candidate, -SelfTest ----------
$r10 = Run-SelfTest $Candidate 't10_candidate'
$l10 = [string]$r10.log
Check 'T10a-selftest-ok' ($r10.ok -and ([string]$r10.out -match 'SELFTEST_OK sections=') -and ($l10 -notmatch 'EXCEPTION ')) ('exit=' + $r10.code + ' timedOut=' + $r10.timedOut + ' stdout=' + (Esc ([string]$r10.out).Trim()))
Check 'T10b-born' ($l10 -match 'watchdog v2\.7\.4 born pid=') 'born line names v2.7.4'
Check 'T10c-no-bom-warning' ($l10 -notmatch 'WARNING_NO_BOM') 'no WARNING_NO_BOM for the candidate'
Check 'T10d-no-landing' ($l10 -notmatch 'TURN_LANDED_QUIET') 'first loop only registers fingerprints (no landing line)'
$hb10 = ([string]$r10.hb -match '"version":"v2\.7\.4"') -and ([string]$r10.hb -match '"quiet":0')
Check 'T10e-heartbeat' $hb10 ('heartbeat version v2.7.4 and quiet=0: ' + $hb10)
foreach ($ln in ($l10 -split "`r`n")) { if ($ln -match 'SELFTEST_POST_SKIPPED') { Out-Line ('  would-ring-now: ' + (Esc $ln)) } }
foreach ($ln in ($l10 -split "`r`n")) { if ($ln -match 'SELFTEST_OK|SELFTEST_DONE|born pid=|selftest mode') { Out-Line ('  log: ' + (Esc $ln)) } }

# ---------- T11 Q2: copy without BOM ----------
$nobom = Join-Path $hd 'wd_nobom.ps1'
[System.IO.File]::WriteAllText($nobom, (New-HarnessText $text $hp $hsPath), $Utf8)
$r11 = Run-SelfTest $nobom 't11_nobom'
$l11 = [string]$r11.log
$warned = ($l11 -match 'WARNING_NO_BOM')
$parseDead = (($l11 -notmatch 'watchdog v2\.7\.4 born') -and (-not $r11.ok))
Check 'T11-no-bom' ($warned -or $parseDead) ('WARNING_NO_BOM logged=' + $warned + ' | or refused to run=' + $parseDead + ' exit=' + $r11.code)
Out-Line ('  info BOM-less copy under PS 5.1: warned=' + $warned + ' ran=' + ($l11 -match 'born pid=') + ' stderr head=' + (Esc (([string]$r11.err -split "`n")[0])))

# ---------- T12 diff against the live script ----------
$liveSha = ''
$removed = @(); $added = @()
if (Test-Path -LiteralPath $Live) {
  $liveSha = (Get-FileHash -LiteralPath $Live -Algorithm SHA256).Hash
  Check 'T12a-live-unchanged-since-patch-base' ($liveSha -eq $ExpectedLiveSha) ('live sha256=' + $liveSha)
  $liveTxt = [System.IO.File]::ReadAllText($Live, $Utf8).TrimStart([char]0xFEFF)
  $liveLines = $liveTxt -split "`r`n"
  $candLines = $text -split "`r`n"
  $dd = @(Compare-Object -ReferenceObject $liveLines -DifferenceObject $candLines -SyncWindow 5000)
  $removed = @($dd | Where-Object { $_.SideIndicator -eq '<=' })
  $added = @($dd | Where-Object { $_.SideIndicator -eq '=>' })
  $dl = New-Object System.Collections.ArrayList
  foreach ($x in $removed) { $null = $dl.Add('- ' + $x.InputObject) }
  foreach ($x in $added) { $null = $dl.Add('+ ' + $x.InputObject) }
  [System.IO.File]::WriteAllLines((Join-Path $Evidence 'diff_vs_live.txt'), [string[]]$dl.ToArray(), $Utf8Bom)
  $touch = @($removed | Where-Object { ([string]($_.InputObject)) -match 'function (Post|Start-PostAttempt|ConfirmInHistory|Beacon|Heartbeat|Poll-Inflight|Service-Retries|Test-KaliNeeded|Get-Gate|Get-LastActivity|Test-Kali)\b|\$BRIDGE|\$WATCH_SESSIONS|\$MAX_HOURS|\$IDLE_HOURS|\$PENDING_TTL_MIN|\$MAX_ATTEMPTS|\$KALI_' })
  Out-Line ('  diff vs live: lines removed=' + $removed.Count + ' added=' + $added.Count + ' (full diff: diff_vs_live.txt)')
  foreach ($x in $removed) { Out-Line ('  - ' + (Esc ([string]$x.InputObject))) }
  Check 'T12b-diff-scope' ($removed.Count -le 14 -and $touch.Count -eq 0) ('removed lines=' + $removed.Count + ' (<= 14 expected); delivery path / bridge / thresholds / dead-man switch untouched=' + ($touch.Count -eq 0))
}
else { Check 'T12-live-exists' $false $Live }

# ---------- summary ----------
Out-Line ('RESULT pass=' + $script:pass + ' fail=' + $script:fail + ' end=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' live sha256=' + $liveSha + ' candidate sha256=' + $sh)
[System.IO.File]::WriteAllLines((Join-Path $Evidence 'test_out.txt'), [string[]]$script:out.ToArray(), $Utf8Bom)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }
