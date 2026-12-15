#requires -Version 5.1
<#
.SYNOPSIS
  Acceptance harness for the v2.7.5 candidate of D:\VCP\dsh_watchdog.ps1 (SESSION_IDLE three-signal discrimination).
.DESCRIPTION
  T01 file shape (BOM, strict UTF-8, CRLF only)          T07 section 6 behaviour on synthetic projcaches (lifted try block, mocked Post/Log/Get-Date)
  T02 Parser::ParseFile zero errors                        T08 the real main loop on a harness copy (-SelfTest on a synthetic WATCH_DIR, 3 loops)
  T03 version stamps / keywords / no stale version         T09 the unmodified candidate -SelfTest (real WATCH_DIR; SelfTest never posts)
  T04 AST lift of Get-IdleBlock / Get-LastActivity /       T10 BOM-less copy -> WARNING_NO_BOM or refuses
      Get-BellMeta / Get-Gate                              T11 structural diff vs live (LCS line alignment): removed lines = the reviewed set only,
  T05 Get-IdleBlock on synthetic version-7 rows                every untouched function / top-level statement / loop statement byte-identical
  T06 Get-BellMeta kind/level mapping                      T12 the same daily pattern replayed through the LIVE (v2.7.4) section 6 -> shows the old bells
  Reads (never writes): candidate, live script, the real projcache files.
  Writes: -Evidence, and the fixed -SelfTest locations of the script itself (D:\VCP\dsh_watchdog.selftest.log, D:\VCP\selftest\).
  Never: a request to the bridge, a restart of the running watchdog, D:\VCP\kali_task.flag, any change to a file it reads.
  ASCII only. Exit code 0 = every check passed.
#>
[CmdletBinding()]
param(
  [string]$Candidate         = 'D:\VCP\ops\sandbox\wd275\dsh_watchdog.ps1',
  [string]$Live              = 'D:\VCP\dsh_watchdog.ps1',
  [string]$Evidence          = 'D:\VCP\ops\evidence_20261214\wd275',
  [string]$ProjcacheDir      = 'D:\VCP\DSH\home\storages\session_projcache\sessions',
  [string]$SelfTestLog       = 'D:\VCP\dsh_watchdog.selftest.log',
  [string]$SelfTestDir       = 'D:\VCP\selftest',
  [string]$ExpectedLiveSha   = 'B0CE4A233CE3E5B97ED60FAB401FA988454B2189223AE3598BC74AB0543BA0E6',
  [string]$ExpectVersion     = 'v2.7.5',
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
function Ms-Of($d) { return [int64](([datetime]$d).ToUniversalTime() - $E0).TotalMilliseconds }
function At([string]$s) { return [datetime]::ParseExact($s, 'yyyy-MM-dd HH:mm:ss', $Inv) }
function Find-Proj($pfx) {
  $f = @(Get-ChildItem -LiteralPath $ProjcacheDir -Filter ($pfx + '*.json') -File -ErrorAction SilentlyContinue) | Select-Object -First 1
  return $f
}
function Count-Match($items, [string]$re) { return @($items | Where-Object { [string]$_ -cmatch $re }).Count }
function Strip-LogLine([string]$s) { return ([string]$s -replace '^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] ', '' -replace ' obs=\d{2}:\d{2}:\d{2}$', '') }
function Replace-Once([string]$s, [string]$pattern, [string]$to) {
  $opt = [Text.RegularExpressions.RegexOptions]::Multiline
  $ms = [regex]::Matches($s, $pattern, $opt)
  if ($ms.Count -ne 1) { throw ('replace-once: pattern matched ' + $ms.Count + ' times: ' + $pattern) }
  return [regex]::Replace($s, $pattern, $to.Replace('$', '$$'), $opt)
}
function Idx-Once([string[]]$lines, [string]$re, [string]$what) {
  $hits = @()
  for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $re) { $hits += $i } }
  if ($hits.Count -ne 1) { throw ('line anchor "' + $what + '" matched ' + $hits.Count + ' times: ' + $re) }
  return $hits[0]
}
# Longest-common-subsequence alignment of two line arrays: marks every line that is unchanged in both.
function Lcs-Marks([string[]]$a, [string[]]$b) {
  $n = $a.Count; $m = $b.Count
  $d = New-Object 'int[,]' -ArgumentList ($n + 1), ($m + 1)
  for ($i = $n - 1; $i -ge 0; $i--) {
    $ai = $a[$i]
    for ($j = $m - 1; $j -ge 0; $j--) {
      if ($ai -ceq $b[$j]) { $d[$i, $j] = $d[($i + 1), ($j + 1)] + 1 }
      else { $x = $d[($i + 1), $j]; $y = $d[$i, ($j + 1)]; if ($x -ge $y) { $d[$i, $j] = $x } else { $d[$i, $j] = $y } }
    }
  }
  $ma = New-Object 'bool[]' $n; $mb = New-Object 'bool[]' $m
  $i = 0; $j = 0
  while (($i -lt $n) -and ($j -lt $m)) {
    if ($a[$i] -ceq $b[$j]) { $ma[$i] = $true; $mb[$j] = $true; $i++; $j++ }
    elseif ($d[($i + 1), $j] -ge $d[$i, ($j + 1)]) { $i++ }
    else { $j++ }
  }
  return @{ a = $ma; b = $mb; len = $d[0, 0] }
}
function In-Regions([int]$line, $regions) { foreach ($r in $regions) { if ($line -ge $r.f -and $line -le $r.t) { return $r.n } }; return $null }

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

# ---------- synthetic projcache writers (version 7 layout; existence of a property is what matters, never its value) ----------
function Synth-Row([datetime]$lastMsg, [string]$kind) {
  $ms = Ms-Of $lastMsg
  $row = [ordered]@{
    timeContext = [ordered]@{ ver = 3; seq = 12; val = [ordered]@{ lastMessageTime = $ms; lastInjectionTime = $ms; lastTurnInjectionTime = $ms } }
    sessionStats = [ordered]@{ ver = 2; seq = 40; val = [ordered]@{ pendingCalls = @{}; openStep = $null } }
    userQuestions = [ordered]@{ ver = 1; seq = 3; val = [ordered]@{ inheritedEventCount = 0; timed = 0; questions = [ordered]@{ active = @(); settled = @() } } }
    sessionListMetadata = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ blank = $false; lastPromptAt = $ms } }
    permissions = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ approval = 'never' } }
    plan = [ordered]@{ ver = 1; seq = 0; val = $null }
    todos = [ordered]@{ ver = 1; seq = 0; val = @() }
  }
  switch ($kind) {
    'clean'        { }
    'inflight'     { $row.sessionStats.val.pendingCalls = [ordered]@{ 'call-1797000000000-1' = 1797200000000 } }
    'strval'       { $row.sessionStats.val.pendingCalls = [ordered]@{ a = 'pending' } }
    'gate'         { $row.sessionStats.val.pendingCalls = [ordered]@{ 'call-1797000000000-2' = [ordered]@{ reason = [ordered]@{ kind = 'approval'; tool = 'pwsh' }; createdAt = 1797200000000 } } }
    'mixed'        { $row.sessionStats.val.pendingCalls = [ordered]@{ a = 1797200000000; b = [ordered]@{ reason = [ordered]@{ kind = 'approval' } } } }
    'openstep'     { $row.sessionStats.val.openStep = [ordered]@{ turn = 7; step = 3; startTime = 1797200000000; firstTokenTime = $null } }
    'legacyrowopen'{ $row.sessionStats.val.Remove('openStep'); $row['openStep'] = [ordered]@{ turn = 1; step = 1 } }
    'question'     { $row.userQuestions.val.questions.active = @([ordered]@{ id = 'q1'; text = 'continue?' }) }
    'question2'    { $row.userQuestions.val.questions.active = @([ordered]@{ id = 'q1' }, [ordered]@{ id = 'q2' }) }
    'legacyactive' { $row.userQuestions.val.active = @([ordered]@{ id = 'q1' }) }
    'nopc'         { $row.sessionStats.val.Remove('pendingCalls') }
    'pcnull'       { $row.sessionStats.val.pendingCalls = $null }
    'noss'         { $row.Remove('sessionStats') }
    'blank'        { $row.timeContext.val.lastMessageTime = $null; $row.sessionListMetadata.val.lastPromptAt = $null }
    'combo'        { $row.sessionStats.val.pendingCalls = [ordered]@{ a = 1797200000000; b = [ordered]@{ reason = [ordered]@{ kind = 'approval' } } }; $row.sessionStats.val.openStep = [ordered]@{ turn = 2; step = 1 }; $row.userQuestions.val.questions.active = @([ordered]@{ id = 'q1' }) }
    default        { throw ('unknown synth kind ' + $kind) }
  }
  return $row
}
function Write-Synth([string]$dir, [string]$pfx, [string]$kind, [datetime]$lastMsg, [datetime]$mtime) {
  if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
  $p = Join-Path $dir ('session-' + $pfx + '-1700000000000.json')
  if ($kind -eq 'corrupt') { $txt = '{"version":7,"record":{"rows":[{' }
  elseif ($kind -eq 'empty') { $txt = '' }
  elseif ($kind -eq 'norow') { $txt = '{"version":7,"record":{"rows":[]}}' }
  elseif ($kind -eq 'v1legacy') {
    $ms = Ms-Of $lastMsg
    $doc = [ordered]@{ version = 1; record = [ordered]@{ rows = @([ordered]@{
      turnOutline = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ turns = @() } }
      sessionListMetadata = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ blank = $false; lastPromptAt = $ms } }
      timeContext = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ lastMessageTime = $ms } }
      sessionStats = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ pendingCalls = @{}; openStep = $null } }
      permissions = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ approval = 'never' } }
      userQuestions = [ordered]@{ ver = 1; seq = 1; val = [ordered]@{ active = $null } }
    }) } }
    $txt = ($doc | ConvertTo-Json -Depth 12)
  }
  else {
    $doc = [ordered]@{ version = 7; record = [ordered]@{ rows = @(Synth-Row $lastMsg $kind) } }
    $txt = ($doc | ConvertTo-Json -Depth 12)
  }
  [System.IO.File]::WriteAllText($p, $txt, $Utf8)
  [System.IO.File]::SetLastWriteTime($p, $mtime)
  return $p
}
function Listing([string]$dir, [string]$pfx) { return ,@(Get-ChildItem -LiteralPath $dir -Filter ('session-' + $pfx + '*.json') -File) }

# ======================================================================================================================
Out-Line ('== watchdog ' + $ExpectVersion + ' test  engine=' + $PSVersionTable.PSVersion.ToString() + '  start=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Out-Line ('candidate=' + $Candidate)
Out-Line ('live     =' + $Live)
if (-not (Test-Path -LiteralPath $Candidate)) { Check 'T00-candidate-exists' $false $Candidate; exit 1 }
if (-not (Test-Path -LiteralPath $Live)) { Check 'T00-live-exists' $false $Live; exit 1 }
if (-not (Test-Path -LiteralPath $Evidence)) { $null = New-Item -ItemType Directory -Path $Evidence -Force }
$candSha = (Get-FileHash -LiteralPath $Candidate -Algorithm SHA256).Hash
$liveSha = (Get-FileHash -LiteralPath $Live -Algorithm SHA256).Hash
Out-Line ('candidate sha256=' + $candSha)
Out-Line ('live      sha256=' + $liveSha)
Check 'T00-live-is-v2.7.4-base' ($liveSha -eq $ExpectedLiveSha) ('expected ' + $ExpectedLiveSha)

# ---------- T01 file shape ----------
$bytes = [System.IO.File]::ReadAllBytes($Candidate)
$hasBom = ($bytes.Length -gt 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
Check 'T01a-BOM' $hasBom ('first bytes ' + (($bytes[0..3] | ForEach-Object { $_.ToString('X2') }) -join ' ') + ' size=' + $bytes.Length)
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
$tkL = $null; $peL = $null
$astL = [System.Management.Automation.Language.Parser]::ParseFile($Live, [ref]$tkL, [ref]$peL)
Check 'T02b-live-parse' (@($peL).Count -eq 0) ('live parse errors=' + @($peL).Count)

# ---------- T03 version stamps / keywords ----------
$tLines = $text -split "`r`n"
$code = (($tLines | ForEach-Object { ($_ -replace '#.*$', '') }) -join "`n")
$vv = [regex]::Escape($ExpectVersion)
Check 'T03a-version-var' ($code -match ('\$VERSION\s*=\s*"' + $vv + '"')) ('$VERSION = "' + $ExpectVersion + '"')
Check 'T03b-header' ($tLines[0] -match ('^# DSH watchdog ' + $vv + ' ')) ('line 1 = ' + $tLines[0].Substring(0, [Math]::Min(70, $tLines[0].Length)) + '...')
Check 'T03c-unclean-bell' ($code -match ('watchdog ' + $vv + ' UNCLEAN restart')) ('unclean-restart bell names ' + $ExpectVersion)
$old = @($tLines | Where-Object { (($_ -replace '#.*$', '')) -match 'v2\.7\.[0-4]' })
Check 'T03d-no-old-version' ($old.Count -eq 0) ('code lines still naming v2.7.0-v2.7.4: ' + $old.Count)
Check 'T03e-keyword-line' (@($tLines | Where-Object { $_ -match '^# New in v2\.7\.5: SESSION_IDLE_QUIET, SESSION_IDLE_CLEAN, SESSION_IDLE_INHERIT' }).Count -eq 1) 'keyword line for grep'
Check 'T03f-knobs' (($code -match '\$IDLE_HOURS\s*=\s*12') -and ($code -match '\$IDLE_CLEAN_HOURS\s*=\s*48') -and ($code -match '\$IDLE_LIVE_MIN\s*=\s*15')) '$IDLE_HOURS=12 (unchanged) $IDLE_CLEAN_HOURS=48 $IDLE_LIVE_MIN=15'
Check 'T03g-changelog' (@($tLines | Where-Object { $_ -match '^# v2\.7\.5 changes \(2026-12-14\):' }).Count -eq 1) 'changelog block present'
$dead = @($tLines | Where-Object { $_ -match '[ \t]+$' })
$liveDead = @(([System.IO.File]::ReadAllText($Live, $strict)).TrimStart([char]0xFEFF) -split "`r`n" | Where-Object { $_ -match '[ \t]+$' })
Check 'T03i-no-new-trailing-ws' ($dead.Count -le $liveDead.Count) ('lines with trailing whitespace: candidate=' + $dead.Count + ' live=' + $liveDead.Count)

# ---------- T04 AST lift ----------
$want = @('Get-IdleBlock', 'Get-LastActivity', 'Get-BellMeta', 'Get-Gate')
$fns = @($ast.FindAll({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($want -contains $n.Name) }, $false))
$lifted = @($fns | ForEach-Object { $_.Name })
Check 'T04a-lift' (($lifted -contains 'Get-IdleBlock') -and ($lifted -contains 'Get-LastActivity') -and ($lifted -contains 'Get-BellMeta') -and ($lifted -contains 'Get-Gate') -and ($fns.Count -eq 4)) ('lifted: ' + ($lifted -join ','))
foreach ($f in $fns) { Invoke-Expression $f.Extent.Text }
$cfgWanted = @('IDLE_HOURS', 'IDLE_CLEAN_HOURS', 'IDLE_LIVE_MIN')
$cfgDone = @()
foreach ($s in $ast.EndBlock.Statements) {
  if (($s -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($s.Left -is [System.Management.Automation.Language.VariableExpressionAst]) -and ($cfgWanted -contains $s.Left.VariablePath.UserPath)) { Invoke-Expression $s.Extent.Text; $cfgDone += $s.Left.VariablePath.UserPath }
}
Check 'T04b-config' ($cfgDone.Count -eq 3) ('lifted assignments: ' + ($cfgDone -join ',') + ' -> IDLE_HOURS=' + $IDLE_HOURS + ' IDLE_CLEAN_HOURS=' + $IDLE_CLEAN_HOURS + ' IDLE_LIVE_MIN=' + $IDLE_LIVE_MIN)
$script:S6Src = $null
$s6c = @($ast.FindAll({ param($n) ($n -is [System.Management.Automation.Language.TryStatementAst]) -and ($n.Extent.Text -match 'SESSION_UNWATCHED') -and ($n.Extent.Text -match 'foreach \(\$pfx in \$WATCH_SESSIONS\)') }, $true))
Check 'T04c-section6-lift' ($s6c.Count -eq 1) ('section 6 try statements found: ' + $s6c.Count)
$s6l = @($astL.FindAll({ param($n) ($n -is [System.Management.Automation.Language.TryStatementAst]) -and ($n.Extent.Text -match 'SESSION_UNWATCHED') -and ($n.Extent.Text -match 'foreach \(\$pfx in \$WATCH_SESSIONS\)') }, $true))
Check 'T04d-live-section6' ($s6l.Count -eq 1) ('live section 6 try statements found: ' + $s6l.Count)

# ---------- T05 Get-IdleBlock on synthetic rows ----------
$Synth = Join-Path $Evidence 'synth'
$Now = At '2026-12-14 05:30:00'
$T13 = $Now.AddHours(-13)
$script:pass5 = 0; $script:fail5 = 0
function Case($kind, $expBlocked, $expWhy) {
  $p = Write-Synth $Synth 'ZZZZ' $kind $T13 $Now
  $fi = Get-Item -LiteralPath $p
  $ib = $null; $threw = $false
  try { $ib = Get-IdleBlock $fi } catch { $threw = $true }
  if ($expBlocked -is [string]) {
    $ok = ((-not $threw) -and ($null -eq $ib))
    $det = $kind + ' -> null (unreadable / no row)'
  } else {
    $ok = ((-not $threw) -and ($null -ne $ib) -and ([bool]$ib.blocked -eq [bool]$expBlocked) -and ([string]$ib.why -eq $expWhy))
    $det = $kind + ' -> blocked=' + $(if ($null -ne $ib) { $ib.blocked } else { 'null' }) + ' why=' + $(if ($null -ne $ib) { $ib.why } else { 'null' }) + ' (expected ' + $expBlocked + '/' + $expWhy + ')'
  }
  if ($ok) { $script:pass5++ } else { $script:fail5++; Out-Line ('  FAIL ' + $det) }
  return $ib
}
Case 'clean' $false 'clean' | Out-Null
Case 'nopc' $false 'clean' | Out-Null
Case 'pcnull' $false 'clean' | Out-Null
Case 'noss' $false 'clean' | Out-Null
Case 'blank' $false 'clean' | Out-Null
Case 'inflight' $true 'pendingCalls=1(inflight=1,gate=0)' | Out-Null
Case 'strval' $true 'pendingCalls=1(inflight=1,gate=0)' | Out-Null
Case 'gate' $true 'pendingCalls=1(inflight=0,gate=1)' | Out-Null
Case 'mixed' $true 'pendingCalls=2(inflight=1,gate=1)' | Out-Null
Case 'openstep' $true 'openStep' | Out-Null
Case 'legacyrowopen' $true 'openStep' | Out-Null
Case 'question' $true 'question=1' | Out-Null
Case 'question2' $true 'question=2' | Out-Null
Case 'legacyactive' $true 'question=1' | Out-Null
Case 'combo' $true 'pendingCalls=2(inflight=1,gate=1)+openStep+question=1' | Out-Null
Case 'norow' 'null' '' | Out-Null
Case 'corrupt' 'null' '' | Out-Null
Case 'empty' 'null' '' | Out-Null
$threw = $false; $ibn = 'x'; try { $ibn = Get-IdleBlock $null } catch { $threw = $true }
if ((-not $threw) -and ($null -eq $ibn)) { $script:pass5++ } else { $script:fail5++; Out-Line '  FAIL Get-IdleBlock $null must return null without throwing' }
Check 'T05-Get-IdleBlock' ($script:fail5 -eq 0) ('synthetic cases pass=' + $script:pass5 + ' fail=' + $script:fail5)
foreach ($pfx in @('654809ae', '4b1d12a2')) {
  $rp = Find-Proj ('session-' + $pfx)
  if ($rp) {
    $ib = $null; $threw = $false; try { $ib = Get-IdleBlock $rp } catch { $threw = $true }
    Check ('T05-real-' + $pfx) ((-not $threw) -and ($null -ne $ib)) ('real projcache: blocked=' + $(if ($null -ne $ib) { $ib.blocked } else { 'null' }) + ' why=' + $(if ($null -ne $ib) { $ib.why } else { 'null' }) + ' size=' + $rp.Length + ' mtime=' + $rp.LastWriteTime.ToString('MM-dd HH:mm:ss'))
  } else { Out-Line ('INFO T05-real-' + $pfx + ': projcache not found') }
}

# ---------- T06 Get-BellMeta ----------
$m1 = Get-BellMeta '[DSH-WATCH] SESSION_IDLE_CLEAN 654809ae idle=48h - clean idle since 12-12 05:30 (projcache shows no openStep / pendingCalls / user question). Notice only, no action needed. [zh]...'
Check 'T06a-CLEAN-is-info' (($m1.kind -eq 'SESSION_IDLE_CLEAN') -and ($m1.level -eq 'info')) ('kind=' + $m1.kind + ' level=' + $m1.level)
$m2 = Get-BellMeta '[DSH-WATCH] SESSION_IDLE 654809ae idle=13h BLOCKED(openStep) - no activity for >= 12h and the projcache still shows openStep (last 12-13 16:30). [zh]...'
Check 'T06b-IDLE-is-warn' (($m2.kind -eq 'SESSION_IDLE') -and ($m2.level -eq 'warn')) ('kind=' + $m2.kind + ' level=' + $m2.level)
$m3 = Get-BellMeta '[DSH-WATCH] SESSION_ACTIVE 654809ae - activity resumed (last 12-14 04:30).'
Check 'T06c-ACTIVE-is-info' (($m3.kind -eq 'SESSION_ACTIVE') -and ($m3.level -eq 'info')) ('kind=' + $m3.kind + ' level=' + $m3.level)
$m4 = Get-BellMeta ('[DSH-WATCH] watchdog ' + $ExpectVersion + ' UNCLEAN restart - prior instance died without retiring.')
Check 'T06d-UNCLEAN-is-critical' (($m4.kind -eq 'UNCLEAN_RESTART') -and ($m4.level -eq 'critical')) ('kind=' + $m4.kind + ' level=' + $m4.level)
$m5 = Get-BellMeta '[DSH-WATCH] output landed: session 4b1d12a2 task X'
Check 'T06e-TURN_LANDED-is-info' (($m5.kind -eq 'TURN_LANDED') -and ($m5.level -eq 'info')) ('kind=' + $m5.kind + ' level=' + $m5.level)
$m6 = Get-BellMeta '[DSH-WATCH] TOOL call STUCK ...'
Check 'T06f-TOOL_STUCK-is-critical' (($m6.kind -eq 'TOOL_STUCK') -and ($m6.level -eq 'critical')) ('kind=' + $m6.kind + ' level=' + $m6.level)
$m7 = Get-BellMeta '[DSH-WATCH] APPROVAL_STUCK ... STUCK 30min ...'
Check 'T06g-APPROVAL_STUCK-is-critical' (($m7.kind -eq 'APPROVAL_STUCK') -and ($m7.level -eq 'critical')) ('kind=' + $m7.kind + ' level=' + $m7.level)

# ---------- T07 section 6 behaviour (lifted try block, mocked Post / Log / Mark-Section / Get-Date) ----------
$script:S6Src = $s6c[0].Extent.Text
$WATCH_SESSIONS = @('ZZZZ')
$script:Posts = New-Object System.Collections.ArrayList
$script:Logs = New-Object System.Collections.ArrayList
function Reset-Capture { $script:Posts = New-Object System.Collections.ArrayList; $script:Logs = New-Object System.Collections.ArrayList; $script:Marked = $null }
function Invoke-S6([string]$src, $files, [hashtable]$sessIdle, [bool]$cleanBirth, [int]$loopN, [datetime]$now, [switch]$unreadable) {
  $script:FakeNow = $now; $script:loopN = $loopN
  function Get-Date { return $script:FakeNow }
  function Post($t) { $null = $script:Posts.Add([string]$t) }
  function Log($m) { $null = $script:Logs.Add([string]$m) }
  function Mark-Section($n) { $script:Marked = [string]$n }
  if ($unreadable) { function Get-IdleBlock($f) { return $null } }   # simulates a transient read failure inside Get-IdleBlock (the real one never throws; it returns $null)
  Invoke-Expression $src
}
function Run([string]$kind, [datetime]$lastMsg, [datetime]$mtime, [hashtable]$st, [bool]$cleanBirth, [int]$loopN, [datetime]$now, [switch]$unreadable) {
  $p = Write-Synth $Synth 'ZZZZ' $kind $lastMsg $mtime
  $fl = Listing $Synth 'ZZZZ'
  Invoke-S6 -src $script:S6Src -files $fl -sessIdle $st -cleanBirth $cleanBirth -loopN $loopN -now $now -unreadable:$unreadable
}
$Old = $Now.AddHours(-20); $Fresh = $Now.AddMinutes(-1)
$reIdleInflight = '^\[DSH-WATCH\] SESSION_IDLE ZZZZ idle=13h BLOCKED\(pendingCalls=1\(inflight=1,gate=0\)\) - no activity for >= 12h and the projcache still shows pendingCalls=1\(inflight=1,gate=0\) \(last 12-13 16:30\)\. \[zh\]'
$reClean48 = '^\[DSH-WATCH\] SESSION_IDLE_CLEAN ZZZZ idle=48h - clean idle since 12-12 05:30 \(projcache shows no openStep / pendingCalls / user question\)\. Notice only, no action needed\. \[zh\]'
$reActive = '^\[DSH-WATCH\] SESSION_ACTIVE ZZZZ - activity resumed \(last 12-14 04:30\)\.$'

# S01/S02 clean idle 13h -> log only, once
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now
Check 'S01-clean-quiet' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_IDLE_QUIET: ZZZZ idle=13[.,]0h clean\(clean\) - no bell$') -eq 1 -and $st.ContainsKey('ZZZZ') -and ($st['ZZZZ'].quiet -eq $true) -and ($st['ZZZZ'].bell -eq $false) -and ($script:Marked -eq 'session-idle')) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Run 'clean' $T13 $Old $st $false 3 $Now.AddSeconds(30)
Check 'S02-clean-quiet-once' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' quiet lines=' + (Count-Match $script:Logs 'SESSION_IDLE_QUIET'))

# S03/S04 blocked -> bell once with the signals in the text
Reset-Capture; $st = @{}
Run 'inflight' $T13 $Old $st $false 2 $Now
Check 'S03-inflight-bell' ((Count-Match $script:Posts $reIdleInflight) -eq 1 -and (Count-Match $script:Posts '.') -eq 1 -and (Count-Match $script:Logs '^SESSION_IDLE: ZZZZ idle=13[.,]0h blocked\(pendingCalls=1\(inflight=1,gate=0\)\)$') -eq 1 -and ($st['ZZZZ'].bell -eq $true)) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Run 'inflight' $T13 $Old $st $false 3 $Now.AddSeconds(30)
Check 'S04-inflight-bell-once' ((Count-Match $script:Posts '.') -eq 1) ('posts=' + (Count-Match $script:Posts '.'))

# S05 mtime grace: a projcache written a minute ago = at work -> no bell yet, bell once the file is still
Reset-Capture; $st = @{}
Run 'inflight' $T13 $Fresh $st $false 2 $Now
Check 'S05a-grace-no-bell' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '.') -eq 0 -and $st.ContainsKey('ZZZZ') -and ($st['ZZZZ'].bell -eq $false)) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + (Count-Match $script:Logs '.'))
Run 'inflight' $T13 $Old $st $false 3 $Now.AddSeconds(30)
Check 'S05b-grace-then-bell' ((Count-Match $script:Posts $reIdleInflight) -eq 1) ('posts=' + (Count-Match $script:Posts '.'))

# S06/S07 the other signals
foreach ($k in @(@('gate', 'BLOCKED\(pendingCalls=1\(inflight=0,gate=1\)\)'), @('mixed', 'BLOCKED\(pendingCalls=2\(inflight=1,gate=1\)\)'), @('openstep', 'BLOCKED\(openStep\)'), @('legacyrowopen', 'BLOCKED\(openStep\)'), @('question', 'BLOCKED\(question=1\)'), @('combo', 'BLOCKED\(pendingCalls=2\(inflight=1,gate=1\)\+openStep\+question=1\)'))) {
  Reset-Capture; $st = @{}
  Run $k[0] $T13 $Old $st $false 2 $Now
  Check ('S07-signal-' + $k[0]) ((Count-Match $script:Posts ('SESSION_IDLE ZZZZ idle=13h ' + $k[1])) -eq 1 -and (Count-Match $script:Posts '.') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' first=' + $(if ($script:Posts.Count -gt 0) { $script:Posts[0].Substring(0, [Math]::Min(90, $script:Posts[0].Length)) } else { '' }))
}

# S08 clean -> blocked late in the same period still rings
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now
Run 'openstep' $T13 $Old $st $false 3 $Now.AddSeconds(30)
Check 'S08-clean-then-blocked-rings' ((Count-Match $script:Posts 'SESSION_IDLE ZZZZ idle=13h BLOCKED\(openStep\)') -eq 1 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S09/S10 resume
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now
Run 'clean' ($Now.AddHours(-1)) $Old $st $false 3 $Now
Check 'S09-resume-after-quiet-log-only' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_ACTIVE: ZZZZ \(idle was quiet, log only\)$') -eq 1 -and $st.Count -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Reset-Capture; $st = @{}
Run 'openstep' $T13 $Old $st $false 2 $Now
Run 'clean' ($Now.AddHours(-1)) $Old $st $false 3 $Now
Check 'S10-resume-after-bell' ((Count-Match $script:Posts $reActive) -eq 1 -and (Count-Match $script:Posts '.') -eq 2 -and (Count-Match $script:Logs '^SESSION_ACTIVE: ZZZZ$') -eq 1 -and $st.Count -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S11 clean birth, blocked inherited -> no re-ring, but resume is a bell
Reset-Capture; $st = @{}
Run 'inflight' ($Now.AddHours(-22)) $Old $st $true 1 $Now
Check 'S11a-inherit-blocked' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_IDLE_INHERIT: ZZZZ idle=22[.,]0h \(judged by the predecessor, no re-ring\) bell=True quiet=False$') -eq 1 -and ($st['ZZZZ'].bell -eq $true)) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Run 'inflight' ($Now.AddHours(-22)) $Old $st $false 2 $Now.AddSeconds(30)
Check 'S11b-inherit-no-dup' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE_INHERIT') -eq 1) ('posts=' + (Count-Match $script:Posts '.'))
Run 'clean' ($Now.AddMinutes(-30)) $Old $st $false 3 $Now.AddSeconds(60)
Check 'S11c-inherit-resume-is-bell' ((Count-Match $script:Posts 'SESSION_ACTIVE ZZZZ - activity resumed') -eq 1 -and (Count-Match $script:Posts '.') -eq 1) ('posts=' + (Count-Match $script:Posts '.'))

# S12 clean birth, clean inherited -> quiet, no ACTIVE bell later
Reset-Capture; $st = @{}
Run 'clean' ($Now.AddHours(-17.1)) $Old $st $true 1 $Now
Run 'clean' ($Now.AddHours(-17.1)) $Old $st $false 2 $Now.AddSeconds(30)
Check 'S12a-inherit-clean' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_IDLE_INHERIT: ZZZZ idle=17[.,]1h \(judged by the predecessor, no re-ring\) bell=False quiet=True$') -eq 1 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Run 'clean' ($Now.AddHours(-1)) $Old $st $false 3 $Now.AddSeconds(60)
Check 'S12b-inherit-clean-resume-log-only' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_ACTIVE: ZZZZ \(idle was quiet, log only\)$') -eq 1 -and $st.Count -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S13 inherited clean, later blocked in the same period -> rings
Reset-Capture; $st = @{}
Run 'clean' ($Now.AddHours(-17)) $Old $st $true 1 $Now
Run 'openstep' ($Now.AddHours(-17)) $Old $st $false 2 $Now.AddSeconds(30)
Run 'openstep' ($Now.AddHours(-17)) $Old $st $false 3 $Now.AddSeconds(60)
Check 'S13-inherit-clean-then-blocked' ((Count-Match $script:Posts 'SESSION_IDLE ZZZZ idle=17h BLOCKED\(openStep\)') -eq 1 -and (Count-Match $script:Posts '.') -eq 1) ('posts=' + (Count-Match $script:Posts '.'))

# S14 unclean birth -> fresh judgement (legacy ring)
Reset-Capture; $st = @{}
Run 'inflight' $T13 $Old $st $false 1 $Now
Check 'S14-unclean-birth-fresh' ((Count-Match $script:Posts $reIdleInflight) -eq 1 -and (Count-Match $script:Logs 'SESSION_IDLE_INHERIT') -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S15 48h clean notice, once; knob 0 -> never; 47.9h -> nothing
Reset-Capture; $st = @{}
Run 'clean' ($Now.AddHours(-48)) $Old $st $false 2 $Now
Run 'clean' ($Now.AddHours(-48)) $Old $st $false 3 $Now.AddSeconds(30)
Check 'S15a-clean-48h-notice-once' ((Count-Match $script:Posts $reClean48) -eq 1 -and (Count-Match $script:Posts '.') -eq 1 -and (Count-Match $script:Logs '^SESSION_IDLE_CLEAN: ZZZZ idle=48[.,]0h$') -eq 1 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
$saveClean = $IDLE_CLEAN_HOURS; $IDLE_CLEAN_HOURS = 0
Reset-Capture; $st = @{}
Run 'clean' ($Now.AddHours(-48)) $Old $st $false 2 $Now
Check 'S15b-clean-notice-disabled' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
$IDLE_CLEAN_HOURS = $saveClean
Reset-Capture; $st = @{}
Run 'clean' ($Now.AddHours(-47.9)) $Old $st $false 2 $Now
Check 'S15c-clean-47h-no-notice' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S16 unreadable -> fail-open ring; unreadable + fresh mtime -> grace; a file without an activity clock is skipped (legacy behaviour)
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now -unreadable
Check 'S16a-unreadable-fail-open' ((Count-Match $script:Posts 'SESSION_IDLE ZZZZ idle=13h BLOCKED\(unreadable\)') -eq 1 -and (Count-Match $script:Posts '.') -eq 1 -and (Count-Match $script:Logs '^SESSION_IDLE: ZZZZ idle=13[.,]0h blocked\(unreadable\)$') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
Run 'clean' $T13 $Old $st $false 3 $Now.AddSeconds(30) -unreadable
Check 'S16a2-unreadable-once' ((Count-Match $script:Posts '.') -eq 1) ('posts=' + (Count-Match $script:Posts '.'))
Reset-Capture; $st = @{}
Run 'clean' $T13 $Fresh $st $false 2 $Now -unreadable
Check 'S16b-unreadable-fresh-grace' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '.') -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + (Count-Match $script:Logs '.'))
foreach ($k in @('corrupt', 'norow', 'empty')) {
  Reset-Capture; $st = @{}
  Run $k $T13 $Old $st $false 2 $Now
  Check ('S16c-no-clock-skipped-' + $k) ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '.') -eq 0 -and $st.Count -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + (Count-Match $script:Logs '.') + ' state=' + $st.Count)
}

# S17 below the threshold: nothing at all
Reset-Capture; $st = @{}
Run 'openstep' ($Now.AddHours(-11.9)) $Old $st $false 2 $Now
Check 'S17-below-threshold' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '.') -eq 0 -and $st.Count -eq 0) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + (Count-Match $script:Logs '.') + ' state=' + $st.Count)

# S18 a moved activity clock starts a new idle period
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now
Run 'clean' ($T13.AddMinutes(2)) $Old $st $false 3 $Now
Check 'S18-new-period' ((Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 2 -and (Count-Match $script:Posts '.') -eq 0) ('quiet lines=' + (Count-Match $script:Logs 'SESSION_IDLE_QUIET') + ' posts=' + (Count-Match $script:Posts '.'))

# S19 unwatched: only when the listing worked
Reset-Capture; $st = @{}
Run 'clean' $T13 $Old $st $false 2 $Now
$empty = @()
Invoke-S6 -src $script:S6Src -files $empty -sessIdle $st -cleanBirth $false -loopN 3 -now $Now
Check 'S19a-empty-listing-keeps-state' ((Count-Match $script:Logs 'SESSION_UNWATCHED') -eq 0 -and $st.Count -eq 1) ('unwatched lines=' + (Count-Match $script:Logs 'SESSION_UNWATCHED') + ' state=' + $st.Count)
$p = Write-Synth $Synth 'YYYY' 'clean' $T13 $Old
$fl = Listing $Synth 'YYYY'
Reset-Capture
Invoke-S6 -src $script:S6Src -files $fl -sessIdle $st -cleanBirth $false -loopN 4 -now $Now
Check 'S19b-vanished-session' ((Count-Match $script:Logs '^SESSION_UNWATCHED: ZZZZ') -eq 1 -and $st.Count -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE') -eq 0) ('logs=' + ($script:Logs -join ' | ') + ' state=' + $st.Count)
# (the synthetic session-YYYY file stays in the evidence directory; nothing is deleted here)

# S20 the 654809ae daily pattern (clean projcache): 12-13 23:59:58 crossing, 12-14 05:06:57 clean rotation, 08:00 task -> zero bells
$lm = At '2026-12-13 11:59:44'; $mt = At '2026-12-13 12:30:00'
Reset-Capture; $st = @{}
Run 'clean' $lm $mt $st $false 5 (At '2026-12-13 23:59:58')
$st2 = @{}
Run 'clean' $lm $mt $st2 $true 1 (At '2026-12-14 05:06:57')
Run 'clean' $lm $mt $st2 $false 2 (At '2026-12-14 05:07:30')
Run 'clean' (At '2026-12-14 08:00:05') (At '2026-12-14 08:00:05') $st2 $false 3 (At '2026-12-14 08:00:12')
Check 'S20-daily-pattern-zero-bells' ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs '^SESSION_IDLE_QUIET: ZZZZ idle=12[.,]0h') -eq 1 -and (Count-Match $script:Logs '^SESSION_IDLE_INHERIT: ZZZZ idle=17[.,]1h') -eq 1 -and (Count-Match $script:Logs '^SESSION_ACTIVE: ZZZZ \(idle was quiet, log only\)$') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))

# S21/S22 older layouts: version-1 shaped row (v2.7.4 harness shape) and a row without sessionStats are clean
foreach ($k in @('v1legacy', 'noss')) {
  Reset-Capture; $st = @{}
  Run $k $T13 $Old $st $false 2 $Now
  Check ('S21-old-layout-' + $k) ((Count-Match $script:Posts '.') -eq 0 -and (Count-Match $script:Logs 'SESSION_IDLE_QUIET') -eq 1) ('posts=' + (Count-Match $script:Posts '.') + ' logs=' + ($script:Logs -join ' | '))
}

# ---------- T08 the real main loop on a harness copy (synthetic WATCH_DIR, 3 loops, SelfTest = no bridge request) ----------
$dirH = Join-Path $Evidence 'synth_h'
if (Test-Path -LiteralPath $dirH) { Get-ChildItem -LiteralPath $dirH -File | Remove-Item -Force }
$null = Write-Synth $dirH 'AAAA' 'clean' ($Now.AddHours(-20)) ($Now.AddHours(-20))
$null = Write-Synth $dirH 'BBBB' 'openstep' ($Now.AddHours(-20)) ($Now.AddHours(-20))
$null = Write-Synth $dirH 'CCCC' 'inflight' ($Now.AddHours(-1)) ($Now.AddHours(-20))
$ht = $text
$hBuildErr = ''
try {
  # the candidate text is CRLF: every line pattern must stop before the CR so the replacement keeps the line ending
  $ht = Replace-Once $ht '^\$WATCH_DIR\s*=[^\r\n]*' ('$WATCH_DIR = "' + $dirH + '"')
  $ht = Replace-Once $ht '^\$WATCH_SESSIONS\s*=[^\r\n]*' ("`$WATCH_SESSIONS = @('AAAA','BBBB','CCCC')")
  $ht = Replace-Once $ht '^\$INTERVAL\s*=\s*30[^\r\n]*' '$INTERVAL  = 3'
  $ht = Replace-Once $ht '^  if \(\$SelfTest\) \{ break \}[^\r\n]*' '  if ($SelfTest -and ($script:loopN -ge 3)) { break }'
} catch { $hBuildErr = $_.Exception.Message }
$hbBare = ([regex]::Matches($ht, "(?<!`r)`n")).Count
Check 'T08-build' (($hBuildErr -eq '') -and ($hbBare -eq 0) -and ($ht.Contains('$WATCH_SESSIONS = @(''AAAA'',''BBBB'',''CCCC'')')) -and ($ht.Contains('$INTERVAL  = 3')) -and ($ht.Contains('$script:loopN -ge 3'))) ('error=' + $hBuildErr + ' bareLF=' + $hbBare)
if ($hBuildErr -eq '') {
  $harnessPath = Join-Path $Evidence 'harness_copy.ps1'
  [System.IO.File]::WriteAllText($harnessPath, $ht, $Utf8Bom)
  $h = Run-SelfTest $harnessPath 'T08-harness'
} else { $h = @{ ok = $false; timedOut = $false; code = -1; out = ''; err = $hBuildErr; log = ''; hb = '' } }
$hlog = @($h.log -split "`r?`n" | Where-Object { $_ -ne '' } | ForEach-Object { Strip-LogLine $_ })
Check 'T08a-run' ($h.ok -and ($h.out -match 'SELFTEST_OK sections=') -and ($h.log -notmatch 'EXCEPTION')) ('ok=' + $h.ok + ' code=' + $h.code + ' timedOut=' + $h.timedOut + ' stdout=' + (Esc $h.out.Trim()) + ' stderr=' + (Esc ($h.err -split "`r?`n" | Select-Object -First 3)))
Check 'T08b-BBBB-bell-once' ((Count-Match $hlog 'SELFTEST_POST_SKIPPED: \[DSH-WATCH\] SESSION_IDLE BBBB idle=20h BLOCKED\(openStep\)') -eq 1 -and (Count-Match $hlog '^SESSION_IDLE: BBBB idle=20[.,]\dh blocked\(openStep\)$') -eq 1) ('post-skipped lines=' + (Count-Match $hlog 'SELFTEST_POST_SKIPPED') + ' SESSION_IDLE lines=' + (Count-Match $hlog 'SESSION_IDLE:'))
Check 'T08c-AAAA-quiet' ((Count-Match $hlog '^SESSION_IDLE_QUIET: AAAA idle=20[.,]\dh clean\(clean\) - no bell$') -eq 1 -and (Count-Match $hlog 'SESSION_IDLE AAAA') -eq 0) ('quiet lines=' + (Count-Match $hlog 'SESSION_IDLE_QUIET: AAAA'))
Check 'T08d-CCCC-silent' ((Count-Match $hlog 'SESSION_(IDLE|ACTIVE)[^ ]*: CCCC') -eq 0 -and (Count-Match $hlog 'SESSION_IDLE CCCC') -eq 0) ('CCCC session lines=' + (Count-Match $hlog 'CCCC'))
Check 'T08e-no-birth-bell' ((Count-Match $hlog 'UNCLEAN') -eq 0 -and (Count-Match $hlog 'SESSION_IDLE_INHERIT') -eq 0) ('UNCLEAN lines=' + (Count-Match $hlog 'UNCLEAN') + ' inherit lines=' + (Count-Match $hlog 'SESSION_IDLE_INHERIT'))
$nb = 0; if ($h.hb -match '"bells":(\d+)') { $nb = [int]$Matches[1] }
Check 'T08f-heartbeat' (($h.hb -match ('"version":"' + $vv + '"')) -and ($nb -ge 1)) ('heartbeat version=' + $vv + ' bells=' + $nb + ' head: ' + (Esc $h.hb.Substring(0, [Math]::Min(160, $h.hb.Length))))
Out-Line ('INFO T08 session lines: ' + (($hlog | Where-Object { $_ -match 'SESSION_' } | ForEach-Object { $_.Substring(0, [Math]::Min(100, $_.Length)) }) -join ' | '))
Out-Line ('INFO T08 loop count (log lines with loop markers / SELFTEST_OK): ' + (Esc (($hlog | Select-Object -Last 2) -join ' | ')))

# ---------- T09 the unmodified candidate, -SelfTest on the real WATCH_DIR (never posts) ----------
$c = Run-SelfTest $Candidate 'T09-candidate'
$clog = @($c.log -split "`r?`n" | Where-Object { $_ -ne '' } | ForEach-Object { Strip-LogLine $_ })
Check 'T09a-run' ($c.ok -and ($c.out -match 'SELFTEST_OK sections=')) ('ok=' + $c.ok + ' code=' + $c.code + ' timedOut=' + $c.timedOut + ' stdout=' + (Esc $c.out.Trim()))
Check 'T09b-born-version' ((Count-Match $clog ('watchdog ' + $vv + ' born pid=')) -eq 1) ('born line: ' + (($clog | Where-Object { $_ -match ' born pid=' } | Select-Object -First 1)))
Check 'T09c-no-bom-warning' ((Count-Match $clog 'WARNING_NO_BOM') -eq 0) ('WARNING_NO_BOM lines=' + (Count-Match $clog 'WARNING_NO_BOM'))
Check 'T09d-no-exception' ((Count-Match $clog 'EXCEPTION') -eq 0 -and ([string]::IsNullOrEmpty($c.err))) ('EXCEPTION lines=' + (Count-Match $clog 'EXCEPTION') + ' stderr=' + (Esc $c.err.Trim()))
Check 'T09e-heartbeat' ($c.hb -match ('"version":"' + $vv + '"')) ('heartbeat head: ' + (Esc $c.hb.Substring(0, [Math]::Min(160, $c.hb.Length))))
$q = @($clog | Where-Object { $_ -match '^SESSION_IDLE_QUIET: ([0-9a-f]+)' } | ForEach-Object { $null = $_ -match '^SESSION_IDLE_QUIET: ([0-9a-f]+)'; $Matches[1] })
$b = @($clog | Where-Object { $_ -match 'SELFTEST_POST_SKIPPED: \[DSH-WATCH\] SESSION_IDLE ([0-9a-f]+) idle=' } | ForEach-Object { if ($_ -match 'SESSION_IDLE ([0-9a-f]+) ') { $Matches[1] } })
$leak = @($q | Where-Object { $b -contains $_ })
Check 'T09f-quiet-means-no-post' ($leak.Count -eq 0) ('quiet sessions=' + ($q -join ',') + ' idle-bell sessions=' + ($b -join ','))
Out-Line ('INFO T09 SESSION lines: ' + (($clog | Where-Object { $_ -match 'SESSION_' } | ForEach-Object { $_.Substring(0, [Math]::Min(110, $_.Length)) }) -join ' | '))

# ---------- T10 BOM-less copy ----------
$nobom = Join-Path $Evidence 'candidate_nobom.ps1'
[System.IO.File]::WriteAllText($nobom, $text, $Utf8)
$n = Run-SelfTest $nobom 'T10-nobom'
Check 'T10-nobom-detected' ((-not $n.ok) -or ($n.log -match 'WARNING_NO_BOM')) ('ok=' + $n.ok + ' WARNING_NO_BOM lines=' + (Count-Match @($n.log -split "`r?`n") 'WARNING_NO_BOM') + ' stdout=' + (Esc $n.out.Trim()))

# ---------- T11 structural diff vs live (LCS line alignment) ----------
$lb = [System.IO.File]::ReadAllBytes($Live)
$ltxt = $strict.GetString($lb).TrimStart([char]0xFEFF)
$llines = [string[]]($ltxt -split "`r`n")
$clines = [string[]]($text -split "`r`n")
$marks = Lcs-Marks $llines $clines
$removed = New-Object System.Collections.ArrayList; $added = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt $llines.Count; $i++) { if (-not $marks.a[$i]) { $null = $removed.Add(($i + 1)) } }
for ($j = 0; $j -lt $clines.Count; $j++) { if (-not $marks.b[$j]) { $null = $added.Add(($j + 1)) } }
Check 'T11a-alignment' (($marks.len + $removed.Count) -eq $llines.Count -and ($marks.len + $added.Count) -eq $clines.Count) ('live=' + $llines.Count + ' candidate=' + $clines.Count + ' unchanged=' + $marks.len + ' removed=' + $removed.Count + ' added=' + $added.Count)
Check 'T11b-removed-count' ($removed.Count -eq 14) ('removed lines=' + $removed.Count + ' (expected 14: header, $VERSION, UNCLEAN literal, 11 section-6 lines)')
$cRegions = @(
  @{ n = 'header';    f = 1; t = 1 },
  @{ n = 'version';   f = (Idx-Once $clines '^\$VERSION\s*=' 'candidate VERSION') + 1; t = (Idx-Once $clines '^\$VERSION\s*=' 'candidate VERSION') + 1 },
  @{ n = 'changelog'; f = (Idx-Once $clines '^# v2\.7\.5 changes \(2026-12-14\):' 'changelog') + 1; t = (Idx-Once $clines '^# v2\.7\.4 changes \(2026-12-12\):' 'v2.7.4 changelog') },
  @{ n = 'keywords';  f = (Idx-Once $clines '^# New in v2\.7\.5:' 'keywords') + 1; t = (Idx-Once $clines '^# New in v2\.7\.5:' 'keywords') + 1 },
  @{ n = 'knobs';     f = (Idx-Once $clines '^\$IDLE_HOURS\s*=' 'IDLE_HOURS') + 2; t = (Idx-Once $clines '^\$IDLE_LIVE_MIN\s*=' 'IDLE_LIVE_MIN') + 1 },
  @{ n = 'idleblock'; f = ((@($ast.FindAll({ param($x) ($x -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($x.Name -eq 'Get-LastActivity') }, $true)))[0].Extent.EndLineNumber) + 1; t = (Idx-Once $clines '^# ---------- liveness helpers \(H, J\) ----------' 'liveness') },
  @{ n = 'bellmeta';  f = (Idx-Once $clines '^  elseif \(\$t -match "SESSION_IDLE_CLEAN"\) \{ \$kind = "SESSION_IDLE_CLEAN"; \$level = "info" \}$' 'bellmeta clean') + 1; t = (Idx-Once $clines '^  elseif \(\$t -match "SESSION_IDLE_CLEAN"\) \{ \$kind = "SESSION_IDLE_CLEAN"; \$level = "info" \}$' 'bellmeta clean') + 1 },
  @{ n = 'section6';  f = $s6c[0].Extent.StartLineNumber - 1; t = $s6c[0].Extent.EndLineNumber },
  @{ n = 'unclean';   f = (Idx-Once $clines ('watchdog ' + $vv + ' UNCLEAN restart') 'unclean') + 1; t = (Idx-Once $clines ('watchdog ' + $vv + ' UNCLEAN restart') 'unclean') + 1 }
)
$lRegions = @(
  @{ n = 'header';   f = 1; t = 1 },
  @{ n = 'version';  f = (Idx-Once $llines '^\$VERSION\s*=' 'VERSION') + 1; t = (Idx-Once $llines '^\$VERSION\s*=' 'VERSION') + 1 },
  @{ n = 'unclean';  f = (Idx-Once $llines 'watchdog v2\.7\.4 UNCLEAN restart' 'unclean live') + 1; t = (Idx-Once $llines 'watchdog v2\.7\.4 UNCLEAN restart' 'unclean live') + 1 },
  @{ n = 'section6'; f = $s6l[0].Extent.StartLineNumber - 1; t = $s6l[0].Extent.EndLineNumber }
)
$badAdd = @($added | Where-Object { $null -eq (In-Regions $_ $cRegions) })
$badRem = @($removed | Where-Object { $null -eq (In-Regions $_ $lRegions) })
Check 'T11c-added-in-scope' ($badAdd.Count -eq 0) ('added lines outside the planned regions: ' + $badAdd.Count + ' ' + ($badAdd -join ','))
Check 'T11d-removed-in-scope' ($badRem.Count -eq 0) ('removed live lines outside the planned regions: ' + $badRem.Count + ' ' + ($badRem -join ','))
$forbid = 'function (Post|Start-PostAttempt|ConfirmInHistory|Beacon|Heartbeat|Poll-Inflight|Service-Retries|Test-KaliNeeded|Get-Gate|Get-LastActivity|Test-SchedQuiet|Get-Fp)\b|\$BRIDGE|\$WATCH_SESSIONS|\$MAX_HOURS|\$INTERVAL|Test-SchedQuiet|APPROVAL|quietSeen|TURN_LANDED|\bUQ\b'
$hitRem = @($removed | Where-Object { ((($llines[$_ - 1] -replace '#.*$', '')) -cmatch $forbid) })
$hitAdd = @($added | Where-Object { ((($clines[$_ - 1] -replace '#.*$', '')) -cmatch $forbid) })
$hitDesc = (@($hitAdd | ForEach-Object { '+L' + $_ + ':' + $clines[$_ - 1].Trim() }) + @($hitRem | ForEach-Object { '-L' + $_ + ':' + $llines[$_ - 1].Trim() })) -join ' | '
Check 'T11e-no-forbidden-lines' ($hitRem.Count -eq 0 -and $hitAdd.Count -eq 0) ('removed/added lines touching Post/bridge/schedule/approval/UQ/rotation code: ' + $hitRem.Count + '/' + $hitAdd.Count + ' ' + $hitDesc)
# functions: every live function byte-identical except Get-BellMeta (one line added); Get-IdleBlock is new
$fL = @{}; foreach ($f in $astL.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $fL[$f.Name] = $f.Extent.Text }
$fC = @{}; foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $fC[$f.Name] = $f.Extent.Text }
$fnDiff = @($fL.Keys | Where-Object { (-not $fC.ContainsKey($_)) -or ($fC[$_] -cne $fL[$_]) })
$fnNew = @($fC.Keys | Where-Object { -not $fL.ContainsKey($_) })
Check 'T11f-functions' (($fnDiff.Count -eq 1) -and ($fnDiff[0] -eq 'Get-BellMeta') -and ($fnNew.Count -eq 1) -and ($fnNew[0] -eq 'Get-IdleBlock')) ('changed functions=' + ($fnDiff -join ',') + ' new functions=' + ($fnNew -join ',') + ' live functions=' + $fL.Count + ' candidate functions=' + $fC.Count)
$bmExpected = $fL['Get-BellMeta'].Replace('  elseif ($t -match "SESSION_IDLE") { $kind = "SESSION_IDLE"; $level = "warn" }', '  elseif ($t -match "SESSION_IDLE_CLEAN") { $kind = "SESSION_IDLE_CLEAN"; $level = "info" }' + "`r`n" + '  elseif ($t -match "SESSION_IDLE") { $kind = "SESSION_IDLE"; $level = "warn" }')
Check 'T11g-bellmeta-one-line' ($fC['Get-BellMeta'] -ceq $bmExpected) 'Get-BellMeta = live text + the single SESSION_IDLE_CLEAN branch before the SESSION_IDLE branch'
# top-level statements: identical except $VERSION and the main while loop; inside the loop identical except the section-6 try
$stL = @($astL.EndBlock.Statements); $stC = @($ast.EndBlock.Statements)
$txL = [string[]]@($stL | ForEach-Object { $_.Extent.Text }); $txC = [string[]]@($stC | ForEach-Object { $_.Extent.Text })
$m2 = Lcs-Marks $txL $txC
$remIdx = @(for ($i = 0; $i -lt $stL.Count; $i++) { if (-not $m2.a[$i]) { $i } })
$addIdx = @(for ($j = 0; $j -lt $stC.Count; $j++) { if (-not $m2.b[$j]) { $j } })
$topDesc = @(); $okTop = $true
# live-only statements: the $VERSION assignment, the birth-bell if/elseif/else (version literal inside the UNCLEAN text), Get-BellMeta and the main while loop
$verL = @($remIdx | Where-Object { $txL[$_] -match '^\$VERSION\s*=' }); $whileL = @($remIdx | Where-Object { $stL[$_] -is [System.Management.Automation.Language.WhileStatementAst] })
$uncL = @($remIdx | Where-Object { ($txL[$_] -cmatch 'UNCLEAN restart') -and ($stL[$_] -isnot [System.Management.Automation.Language.WhileStatementAst]) -and ($stL[$_] -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) }); $bmL = @($remIdx | Where-Object { $txL[$_] -match '^function Get-BellMeta\(' })
$okTop = $okTop -and ($remIdx.Count -eq 4) -and ($verL.Count -eq 1) -and ($whileL.Count -eq 1) -and ($uncL.Count -eq 1) -and ($bmL.Count -eq 1)
$topDesc += ('live-only statements=' + $remIdx.Count + ' (VERSION=' + $verL.Count + ' unclean-if=' + $uncL.Count + ' Get-BellMeta=' + $bmL.Count + ' while=' + $whileL.Count + ')')
# candidate-only statements: $VERSION, the same if/elseif/else (v2.7.5 literal), Get-BellMeta (one added line, verified by T11g), new Get-IdleBlock (verified by T05), the two new knobs, the main while loop
$verC = @($addIdx | Where-Object { $txC[$_] -match '^\$VERSION\s*=' }); $knobC = @($addIdx | Where-Object { $txC[$_] -match '^\$IDLE_(CLEAN_HOURS|LIVE_MIN)\s*=' }); $whileC = @($addIdx | Where-Object { $stC[$_] -is [System.Management.Automation.Language.WhileStatementAst] })
$uncC = @($addIdx | Where-Object { ($txC[$_] -cmatch 'UNCLEAN restart') -and ($stC[$_] -isnot [System.Management.Automation.Language.WhileStatementAst]) -and ($stC[$_] -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) }); $bmC = @($addIdx | Where-Object { $txC[$_] -match '^function Get-BellMeta\(' }); $ibC = @($addIdx | Where-Object { $txC[$_] -match '^function Get-IdleBlock\(' })
$otherC = @($addIdx | Where-Object { ($verC -notcontains $_) -and ($knobC -notcontains $_) -and ($whileC -notcontains $_) -and ($uncC -notcontains $_) -and ($bmC -notcontains $_) -and ($ibC -notcontains $_) })
$okTop = $okTop -and ($addIdx.Count -eq 7) -and ($verC.Count -eq 1) -and ($knobC.Count -eq 2) -and ($whileC.Count -eq 1) -and ($uncC.Count -eq 1) -and ($bmC.Count -eq 1) -and ($ibC.Count -eq 1) -and ($otherC.Count -eq 0)
if (($verL.Count -eq 1) -and ($verC.Count -eq 1)) { $okTop = $okTop -and ($txL[$verL[0]].Replace('v2.7.4', 'v2.7.5') -ceq $txC[$verC[0]]) }
$uncSame = $false
if (($uncL.Count -eq 1) -and ($uncC.Count -eq 1)) { $uncSame = ($txL[$uncL[0]].Replace('v2.7.4', 'v2.7.5') -ceq $txC[$uncC[0]]); $okTop = $okTop -and $uncSame }
$topDesc += ('candidate-only statements=' + $addIdx.Count + ' (VERSION=' + $verC.Count + ' unclean-if=' + $uncC.Count + ' unclean-if-differs-only-in-version-literal=' + $uncSame + ' Get-BellMeta=' + $bmC.Count + ' Get-IdleBlock=' + $ibC.Count + ' knobs=' + $knobC.Count + ' while=' + $whileC.Count + ' other=' + $otherC.Count + ')')
foreach ($o in $otherC) { $topDesc += ('UNEXPECTED candidate statement: ' + $txC[$o].Substring(0, [Math]::Min(70, $txC[$o].Length))) }
# inside the while loop: identical except the section-6 try (catch clause and Mark-Section kept)
if (($whileL.Count -eq 1) -and ($whileC.Count -eq 1)) {
  $bL = @($stL[$whileL[0]].Body.Statements); $bC = @($stC[$whileC[0]].Body.Statements)
  $btL = [string[]]@($bL | ForEach-Object { $_.Extent.Text }); $btC = [string[]]@($bC | ForEach-Object { $_.Extent.Text })
  $m3 = Lcs-Marks $btL $btC
  $rIn = @(for ($i = 0; $i -lt $bL.Count; $i++) { if (-not $m3.a[$i]) { $i } }); $aIn = @(for ($j = 0; $j -lt $bC.Count; $j++) { if (-not $m3.b[$j]) { $j } })
  $okLoop = ($rIn.Count -eq 1) -and ($aIn.Count -eq 1) -and ($bL.Count -eq $bC.Count)
  $topDesc += ('loop body statements ' + $bL.Count + '/' + $bC.Count + ' live-only=' + ($rIn -join ',') + ' candidate-only=' + ($aIn -join ','))
  if ($okLoop) {
    $tl = $bL[$rIn[0]]; $tc = $bC[$aIn[0]]
    $okLoop = ($tl -is [System.Management.Automation.Language.TryStatementAst]) -and ($tc -is [System.Management.Automation.Language.TryStatementAst]) -and ($tl.Extent.Text -ceq $s6l[0].Extent.Text) -and ($tc.Extent.Text -ceq $s6c[0].Extent.Text) -and (($rIn[0] + 1) -eq ($aIn[0] + 1))
    $okLoop = $okLoop -and ($tc.CatchClauses.Count -eq 1) -and ($tl.CatchClauses.Count -eq 1) -and ($tc.CatchClauses[0].Body.Extent.Text -ceq $tl.CatchClauses[0].Body.Extent.Text) -and ($tc.Body.Statements.Count -eq 2) -and ($tc.Body.Statements[1].Extent.Text -ceq 'Mark-Section "session-idle"')
    $topDesc += ('only-section6-try=' + $okLoop + ' catch-identical=' + ($tc.CatchClauses[0].Body.Extent.Text -ceq $tl.CatchClauses[0].Body.Extent.Text) + ' Mark-Section-kept=' + ($tc.Body.Statements.Count -eq 2 -and $tc.Body.Statements[1].Extent.Text -ceq 'Mark-Section "session-idle"'))
  }
  $okTop = $okTop -and $okLoop
} else { $topDesc += 'while loop pairing failed' }
Check 'T11h-top-level-statements' $okTop ('top-level statements live/candidate=' + $stL.Count + '/' + $stC.Count + ' -> ' + ($topDesc -join ' ; '))

# ---------- T12 the same daily pattern through the LIVE (v2.7.4) section 6: the old bells ----------
$script:S6Src = $s6l[0].Extent.Text
Reset-Capture; $st = @{}
Run 'clean' $lm $mt $st $false 5 (At '2026-12-13 23:59:58')
$st2 = @{}
Run 'clean' $lm $mt $st2 $false 1 (At '2026-12-14 05:06:57')
Run 'clean' $lm $mt $st2 $false 2 (At '2026-12-14 05:07:30')
Run 'clean' (At '2026-12-14 08:00:05') (At '2026-12-14 08:00:05') $st2 $false 3 (At '2026-12-14 08:00:12')
Check 'T12-live-rings' ((Count-Match $script:Posts 'SESSION_IDLE ZZZZ') -eq 2 -and (Count-Match $script:Posts 'SESSION_ACTIVE ZZZZ') -eq 1) ('v2.7.4 on the same pattern: SESSION_IDLE posts=' + (Count-Match $script:Posts 'SESSION_IDLE ZZZZ') + ' SESSION_ACTIVE posts=' + (Count-Match $script:Posts 'SESSION_ACTIVE ZZZZ') + ' (v2.7.5: 0 / 0)')
$script:S6Src = $s6c[0].Extent.Text

# ---------- evidence + result ----------
$sb = New-Object System.Text.StringBuilder
$null = $sb.AppendLine('# diff live (v2.7.4, sha256 ' + $liveSha + ') -> candidate (' + $ExpectVersion + ', sha256 ' + $candSha + ')')
$null = $sb.AppendLine('# removed lines (live line numbers):')
foreach ($r in $removed) { $null = $sb.AppendLine(('- L{0}: {1}' -f $r, $llines[$r - 1])) }
$null = $sb.AppendLine('# added lines (candidate line numbers):')
foreach ($a in $added) { $null = $sb.AppendLine(('+ L{0}: {1}' -f $a, $clines[$a - 1])) }
[System.IO.File]::WriteAllText((Join-Path $Evidence 'diff_vs_live.txt'), $sb.ToString(), $Utf8Bom)
Out-Line ('diff_vs_live.txt written: removed=' + $removed.Count + ' added=' + $added.Count)
Out-Line ('RESULT pass=' + $script:pass + ' fail=' + $script:fail + ' end=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' live sha256=' + $liveSha + ' candidate sha256=' + $candSha)
[System.IO.File]::WriteAllLines((Join-Path $Evidence 'test_out.txt'), [string[]]$script:out.ToArray(), $Utf8Bom)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }
