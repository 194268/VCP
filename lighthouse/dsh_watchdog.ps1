# DSH watchdog v2.7.5  (Windows PowerShell 5.1; scheduled task SK-DSH-Watchdog, PT5M repeat, MultipleInstances=IgnoreNew)
#
# v2.7.5 changes (2026-12-14):
#   I1 SESSION_IDLE tells "finished for the day" apart from "really stuck / really waiting for input" instead of ringing on lastMessageTime alone.
#      New helper Get-IdleBlock reads the three block signals of record.rows[0] in the projcache (version 7 layout; existence is tested through
#      PSObject.Properties[...] and an empty pendingCalls {} is NOT a pending call):
#        a) sessionStats.val.pendingCalls has >= 1 entry (value = plain ms timestamp -> call in flight; value = object with a reason -> parked at an approval gate)
#        b) sessionStats.val.openStep (legacy row.openStep) is non-null -> a step is open, the turn never finished (shape seen live: object{turn,step,startTime,firstTokenTime})
#        c) userQuestions.val.questions.active (v7) or legacy userQuestions.val.active is non-empty -> a human question is waiting
#      A block signal counts only when the projcache file itself has been still for >= $IDLE_LIVE_MIN minutes (a file being written = work in progress).
#      Decision per idle period (the period is identified by lastMessageTime; resume is checked first, a moved clock starts a new period only while still idle):
#        idle >= $IDLE_HOURS and blocked -> SESSION_IDLE bell, text carries BLOCKED(<signals>), once per period (a late clean -> blocked transition still rings)
#        idle >= $IDLE_HOURS and clean   -> log line SESSION_IDLE_QUIET only, no bell; after $IDLE_CLEAN_HOURS one info-level SESSION_IDLE_CLEAN notice (0 = never)
#        activity resumed                -> SESSION_ACTIVE bell only if an idle bell was really sent for that period, otherwise a log line only
#        first loop after a clean rotation -> an already idle session was judged by the predecessor seconds ago: SESSION_IDLE_INHERIT, no birth re-ring
#                                            (v2.7.0-2.7.4 re-rang at every 11h rotation: 12-13 07:06 idle=22.9h and 12-14 05:06 idle=17.1h were such re-rings)
#      Fail-open kept: an unreadable projcache counts as blocked (legacy ring); an unclean restart judges fresh (legacy behaviour).
#      Why: 654809ae works 08:00-08:20 daily; since 12-10 it rang SESSION_IDLE at the 12h threshold, again at the next rotation and SESSION_ACTIVE next
#      morning, every day (2 bells + 1 bell; six investigations, all benign).
#      Not touched: output landed bell (Test-SchedQuiet), APPROVAL_STUCK / TOOL_STUCK / UQ / quietSeen logic, rotation + birth bell mechanics.
#   I2 Found while surveying, NOT changed here: Get-Gate reads userQuestions.val.active, but the v7 layout is userQuestions.val.questions.active,
#      so the UQ bell has had nothing to read since v2.7.0 (0 UQ_OPEN lines in the log). Get-IdleBlock reads both paths.
#
# v2.7.4 changes (2026-12-12):
#   Q1 A turn that was started by a scheduled task of the "output lands on disk, nobody has to be woken" kind no longer rings Shorekeeper.
#      Evidence is read-only: the DSH schedule store ($SCHEDULE_F: deliveries per session with their deliveredAt) and the human-prompt
#      clock of the session (sessionListMetadata.val.lastPromptAt). A landing is quiet only when all three hold:
#        a) the session received a task whose TITLE matches $SCHED_QUIET_RE at most $SCHED_QUIET_MIN minutes before the landing
#           (titles that also match $SCHED_QUIET_LONG_RE get the longer reach $SCHED_QUIET_LONG_MIN: the morning sweep ran
#           38-44 min on a normal day and 4 h 16 min on 12-11, behind a stuck tool);
#        b) no other (non-quiet) task was delivered to the same session inside that window or after the quiet
#           delivery  -> otherwise ring;
#        c) no human prompt arrived after that delivery (a prompt newer than the delivery means this is not the task's turn) -> ring.
#      A quiet landing is a log line only: TURN_LANDED_QUIET + stats.quiet (heartbeat, DAY_SUMMARY). No beacon line, no bell id.
#      Any error inside Test-SchedQuiet returns "ring" (fail-open = v2.7.3 behaviour): a missing or broken store never swallows a bell.
#      Every other bell is unchanged (TOOL_STUCK / HUMAN QUESTION / SESSION_IDLE / KALI ... still ring for these sessions).
#      Why: 12-11 raised 14 landing bells; 12 were scheduled-task output of the lottery session (4b1d12a2: 10 oracle, 1 EOD, 1 morning sweep), each costing
#      Shorekeeper a turn; that day the queue logged 38 QUEUED_429 for landing bells against 5 POSTED (the rest confirmed via 429 / timeout lookups).
#   Q2 Birth check WARNING_NO_BOM: this file must keep its UTF-8 BOM (lost once on 12-09: every Chinese literal misdecoded). Now logged.
#
# v2.7.3 changes (2026-12-11):
#   S1 approval=never sessions have no approval gate (the answer weapon is useless there). The 30-min stuck bell now reads
#      permissions.val.approval from projcache: approval=never -> TOOL_STUCK bell (kind=TOOL_STUCK) asking Shorekeeper to
#      audit the in-flight call instead of answering a gate; other approval modes keep the legacy APPROVAL_STUCK text.
#      Misdiagnosis cases: 941c0e76 x2 (12-10/12-11), 4b1d12a2 x2 (12-11 08:36/09:11).
#   S2 quietSeen now records the pending call-id set (fp). A changed set means the call chain advanced (healthy long jobs
#      chain calls), so the 30-min window restarts instead of accumulating across call generations. Log keyword: APPROVAL_RESET.
#
# v2.7.2 changes (2026-12-11):
#   K1 ConfirmInHistory compares the WHOLE bell text. v2.7.1 and earlier compared its first 30 characters only, which are
#      identical for sibling bells ("turn #139 output landed" vs "turn #138 ..."): after a 429 or a 60 s timeout the sibling
#      was logged as POST_429_CONFIRMED_IN_HISTORY / POST_TIMEOUT_CONFIRMED_IN_HISTORY, counted as posted and dropped.
#   K2 a failed POST logs up to 160 characters of the response body after the status code (HTTP 502 | {"ok":false,...}).
#
# v2.7.1 changes (2026-12-10):
#   J2 Kali bell is gated on a Kali task being on record (Test-KaliNeeded: flag file $KALI_FLAG fresh within $KALI_FLAG_HOURS; optional mention
#      heuristic $KALI_NEED_HOURS, default off). KALI_DOWN only while task=yes AND ping + port 8501 both fail; KALI_BACK only after such an alarm;
#      every other Kali flip is a log line only. First probe after birth stays silent.
#
# v2.7.0 changes (2026-12-08):
#   A  Local beacon  D:\VCP\dsh_watchdog.beacon (UTF-8 JSON Lines, one line per bell, written at bell time regardless of Post result)
#                    + heartbeat D:\VCP\dsh_watchdog.heartbeat (overwritten every loop: ts, loop, queue, version, pid, errors, stats)
#                    + PENDING_EXPIRED is level=lost and also appended to D:\VCP\watchdog_lost.log
#                    + at retirement, everything undelivered gets a lost record: queued + scheduled retries -> PENDING_DROPPED_AT_EXIT,
#                      in-flight attempts still unresolved after a 5s drain -> INFLIGHT_ABANDONED_AT_EXIT (log + beacon + lost file)
#   B  Second egress: level=critical bells that failed Post also try msg.exe * /TIME:3600 (non-blocking, silent on failure). $ENABLE_TOAST
#   C  Queue persisted to D:\VCP\dsh_watchdog_pending.json (id, kind, msg, createdObs, attempts, level); reloaded at start
#   D  Post is non-blocking: static HttpClient (Timeout 60s), PostAsync -> Task table polled every loop. No sleep-on-network in main loop.
#      Body/headers identical to v2.6.3: {"text":<t>} UTF-8, Content-Type application/json; charset=utf-8. >=10s between attempts, max 3 then queue/expire as before.
#   E  Log line keeps v2.6 prefix "[yyyy-MM-dd HH:mm:ss] MSG" and appends " obs=HH:mm:ss" (true observation time)
#   F  Log file is UTF-8 (BOM once); appended with UTF8Encoding($false)
#   G  Post failure classes (502 / refused / 429 / timeout / other) in heartbeat.errors + DAY_SUMMARY log line at 23:5x
#   H  Liveness triad: 3080 listener / HTTP GET http://127.0.0.1:3080/ any status (<=5s) / listener pid alive
#      -> GONE (no listener, legacy semantics) | LISTENER_DEAD pid=N (pid alive, no listener) | HTTP_DEAD (listener, no HTTP) | BACK
#   I  Session dead-man switch: $WATCH_SESSIONS, $IDLE_HOURS; last activity = timeContext.val.lastMessageTime (epoch ms) from projcache
#      -> SESSION_IDLE <id> idle=<h>h / SESSION_ACTIVE (only on state flip)
#   J  Kali probe every 10 loops: Ping x2 to 192.168.233.10 + TcpClient 8501 (3s). KALI_DOWN / KALI_BACK on flip only (start-down = log only)
#   K  Handover instead of blind window: at MAX_HOURS -> HANDOVER retiring -> delete lock -> Start-Process successor -> exit
#      Lock is atomic: File.Open(lockPath, CreateNew, Write, None); on failure read existing pid (alive -> exit 0)
#   L  $ErrorActionPreference='Continue'; each section wrapped in try/catch -> "EXCEPTION <section>: msg"; non-critical cmdlets -ErrorAction SilentlyContinue
#   M  -SelfTest: one loop, no request to bridge (SELFTEST_POST_SKIPPED), no msg.exe, log -> D:\VCP\dsh_watchdog.selftest.log,
#      beacon/heartbeat/lock under D:\VCP\selftest\, prints SELFTEST_OK sections=...
#   N  Version in header + heartbeat
#
# Legacy grep keywords preserved verbatim (checked against v2.6.3): GONE, BACK, QUEUED_FAIL, POST_RETRY_1/2/3, PENDING_EXPIRED, POSTED, APPROVAL_STUCK_BELL,
#   POST_TIMEOUT_LIKELY_DELIVERED, QUEUED_429, PENDING_FLUSHED, UQ_OPEN, UQ_CLEAR, UQ_CORPSE_SKIP, UQ_RERING,
#   APPROVAL_QUIET, APPROVAL_CLEAR, APPROVAL_CORPSE_SKIP, HUMAN QUESTION, headless CLI pid, born pid, lifetime reached, watchdog retired
# New in v2.7.0: LISTENER_DEAD, HTTP_DEAD, HTTP_BACK, SESSION_IDLE/ACTIVE/UNWATCHED, KALI_DOWN/KALI_BACK, HANDOVER retiring/successor, QUEUE_RELOADED,
#   POST_TIMEOUT_CONFIRMED_IN_HISTORY, POST_429_CONFIRMED_IN_HISTORY, PENDING_DROPPED_AT_EXIT, INFLIGHT_ABANDONED_AT_EXIT, DAY_SUMMARY, TOAST_SENT/FAIL/UNAVAILABLE,
#   SELFTEST_*, EXCEPTION <section>, POST_SKIP
# New in v2.7.3: TOOL_STUCK_BELL, APPROVAL_RESET.  New in v2.7.4: TURN_LANDED_QUIET, WARNING_NO_BOM
# New in v2.7.5: SESSION_IDLE_QUIET, SESSION_IDLE_CLEAN, SESSION_IDLE_INHERIT, SESSION_IDLE ... BLOCKED(<signals>), SESSION_ACTIVE (log only after a quiet idle)
# Sections run inline try/catch at loop scope (NOT inside a wrapper function): PowerShell scriptblocks invoked via & run in a child scope, which would
#   silently discard every state reassignment ($portSeen, $hlSeen, $kaliState, ...) made inside the section.

param([switch]$SelfTest)

$ErrorActionPreference = "Continue"
$VERSION   = "v2.7.5"
$WATCH_DIR = "D:\VCP\DSH\home\storages\session_projcache\sessions"
$LOCK_FILE = "D:\VCP\dsh_watchdog.lock"
$LOG_FILE  = "D:\VCP\dsh_watchdog.log"
$BRIDGE    = "http://100.102.28.66:7777/api/send"
$STATE_F   = "D:\VCP\ShorekeeperWeb\skweb.state.json"
$TOPIC_DIR = "D:\VCP\VCPChat\AppData\UserData\_Agent_1781936629292_1781936629293\topics"
$INTERVAL  = 30
$MAX_HOURS = 11
# ---- v2.7.0 config ----
$BEACON_F       = "D:\VCP\dsh_watchdog.beacon"
$HEARTBEAT_F    = "D:\VCP\dsh_watchdog.heartbeat"
$PENDING_F      = "D:\VCP\dsh_watchdog_pending.json"
$LOST_F         = "D:\VCP\watchdog_lost.log"
$ENABLE_TOAST   = $true
$WATCH_SESSIONS = @('4b1d12a2','654809ae')
$IDLE_HOURS     = 12
$IDLE_CLEAN_HOURS = 48       # v2.7.5: a CLEAN idle session (no openStep / pendingCalls / user question in its projcache) gets one info notice
                             #        after this many idle hours (daily-report level, "no action needed"); 0 = never
$IDLE_LIVE_MIN    = 15       # v2.7.5: a block signal counts only when the projcache file itself has been still this long (being written = at work)
$KALI_HOST = "192.168.233.10"
$KALI_PORT = 8501
$KALI_EVERY = 10
$KALI_FLAG      = "D:\VCP\kali_task.flag"   # v2.7.1: flag present and fresh = a Kali task is on record -> unreachable Kali rings KALI_DOWN; without it Kali flips are log-only
$KALI_FLAG_HOURS = 24                        # a flag not rewritten for this many hours counts as stale (= no task)
$KALI_NEED_HOURS = 0                         # >0 = also count "kali" / Kali-IP mentions in session projcache files changed within N hours (talk about Kali -> false alarms); 0 = flag only
$DSH_PORT = 3080
$DSH_URL  = "http://127.0.0.1:3080/"
$PENDING_TTL_MIN = 30
$MAX_ATTEMPTS    = 3
$RETRY_GAP_SEC   = 10
# ---- v2.7.4 config: scheduled-task landings that must NOT ring Shorekeeper ----
$SCHEDULE_F      = "D:\VCP\DSH\home\storages\schedule.json"   # DSH schedule store: READ ONLY, parsed only when a landing is about to ring
$SCHED_QUIET_RE   = 'oracle|开奖|抽奖|晨扫|EOD'                  # scheduled task TITLE (case-insensitive regex) whose landed output is log-only
$SCHED_QUIET_MIN  = 60                                         # a landing at most this many minutes after such a delivery counts as that task's output
$SCHED_QUIET_LONG_RE  = '晨扫'   # quiet titles that are known to run long (multi-step morning sweep) -> longer reach below
$SCHED_QUIET_LONG_MIN = 300   # minutes; a landing this late after such a delivery still counts as that task's output

if ($SelfTest) {
  $sd = "D:\VCP\selftest"
  if (-not (Test-Path $sd)) { $null = New-Item -Path $sd -ItemType Directory -Force -ErrorAction SilentlyContinue }
  $LOCK_FILE    = Join-Path $sd "selftest.lock"
  $LOG_FILE     = "D:\VCP\dsh_watchdog.selftest.log"
  $BEACON_F     = Join-Path $sd "dsh_watchdog.beacon"
  $HEARTBEAT_F  = Join-Path $sd "dsh_watchdog.heartbeat"
  $PENDING_F    = Join-Path $sd "dsh_watchdog_pending.json"
  $LOST_F       = Join-Path $sd "watchdog_lost.log"
}

# ---------- UTF-8 log: file carries the BOM once (legacy file transcoded 2026-12-08); appended without BOM ----------
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Utf8Bom   = New-Object System.Text.UTF8Encoding($true)
function Init-Log {
  try {
    if (-not [System.IO.File]::Exists($LOG_FILE)) { [System.IO.File]::WriteAllText($LOG_FILE, "", $Utf8Bom); return }
    $b = [System.IO.File]::ReadAllBytes($LOG_FILE)
    if ($b.Length -eq 0) { [System.IO.File]::WriteAllText($LOG_FILE, "", $Utf8Bom); return }
    if ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return }
    # no BOM -> treat as legacy GBK and re-encode to UTF-8 with BOM
    $gbk = [System.Text.Encoding]::GetEncoding(936)
    [System.IO.File]::WriteAllText($LOG_FILE, $gbk.GetString($b), $Utf8Bom)
  } catch { }
}
function Log($m, $obs) {
  # v2.6 prefix "[yyyy-MM-dd HH:mm:ss] MSG" unchanged; v2.7.0 appends " obs=HH:mm:ss"
  try {
    if ($null -eq $obs) { $obs = Get-Date }
    $line = "[{0}] {1} obs={2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $m, ($obs.ToString("HH:mm:ss"))
    [System.IO.File]::AppendAllText($LOG_FILE, $line + "`r`n", $Utf8NoBom)
  } catch { }
}
function Get-PriorLogLine {
  try {
    if (-not (Test-Path $LOG_FILE)) { return "" }
    $nl = @(Get-Content $LOG_FILE -Tail 8 -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match "\S" })
    if ($nl.Count -gt 0) { return [string]$nl[-1] }
  } catch { }
  return ""
}

# ---------- Atomic lock (K) ----------
function Enter-Lock {
  try {
    $fs = [System.IO.File]::Open($LOCK_FILE, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    $bytes = [System.Text.Encoding]::ASCII.GetBytes([string]$PID)
    $fs.Write($bytes, 0, $bytes.Length)
    $fs.Close()
    return $true
  } catch {
    try {
      $opid = $null
      if (Test-Path $LOCK_FILE) { $opid = (Get-Content $LOCK_FILE -Raw -ErrorAction SilentlyContinue) }
      if ($null -ne $opid) { $opid = $opid.Trim() }
      if ($opid -match "^[0-9]+$") {
        if (Get-Process -Id ([int]$opid) -ErrorAction SilentlyContinue) { return $false }
      }
      # stale lock (dead pid / unreadable): remove and retry once
      Remove-Item -Path $LOCK_FILE -Force -ErrorAction SilentlyContinue
      $fs = [System.IO.File]::Open($LOCK_FILE, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
      $bytes = [System.Text.Encoding]::ASCII.GetBytes([string]$PID)
      $fs.Write($bytes, 0, $bytes.Length)
      $fs.Close()
      return $true
    } catch { return $false }
  }
}
function Exit-Lock { try { if (Test-Path $LOCK_FILE) { Remove-Item -Path $LOCK_FILE -Force -ErrorAction SilentlyContinue } } catch { } }

# ---------- Beacon / heartbeat (A, G, N) ----------
$script:bellSeq = 0
$script:loopN   = 0
$script:errs    = [ordered]@{ refused = 0; e429 = 0; timeout = 0; e502 = 0; other = 0 }   # stable key order in heartbeat JSON
$script:stats   = @{ posted = 0; expired = 0; gone = 0; back = 0; bells = 0; dropped = 0; quiet = 0 }
$script:selftestSections = New-Object System.Collections.ArrayList
function Mark-Section($n) { if ($SelfTest) { $null = $script:selftestSections.Add($n) } }
function New-BellId { $script:bellSeq++; return ("#" + $script:bellSeq) }
function Beacon($obs, $kind, $level, $bellId, $msg) {
  try {
    $o = [ordered]@{ ts = (Get-Date -Format "yyyy-MM-dd HH:mm:ss"); obs = $obs.ToString("yyyy-MM-dd HH:mm:ss"); kind = $kind; level = $level; bell_id = $bellId; msg = $msg }
    if (-not [System.IO.File]::Exists($BEACON_F)) { [System.IO.File]::WriteAllText($BEACON_F, "", $Utf8Bom) }
    [System.IO.File]::AppendAllText($BEACON_F, (($o | ConvertTo-Json -Compress) + "`r`n"), $Utf8NoBom)
  } catch { Log ("EXCEPTION beacon: " + $_.Exception.Message) }
}
function Lost($obs, $kind, $bellId, $msg) {
  try {
    if (-not [System.IO.File]::Exists($LOST_F)) { [System.IO.File]::WriteAllText($LOST_F, "", $Utf8Bom) }
    [System.IO.File]::AppendAllText($LOST_F, ("[{0}] {1} {2} {3} obs={4}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $kind, $bellId, $msg, $obs.ToString("HH:mm:ss")) + "`r`n", $Utf8NoBom)
  } catch { Log ("EXCEPTION lost: " + $_.Exception.Message) }
}
function Heartbeat($qLen, $extra) {
  try {
    $o = [ordered]@{ ts = (Get-Date -Format "yyyy-MM-dd HH:mm:ss"); loop = $script:loopN; queue = $qLen; version = $VERSION; pid = $PID; errors = $script:errs; stats = $script:stats; inflight = $inflight.Count }
    if ($extra) { foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] } }
    [System.IO.File]::WriteAllText($HEARTBEAT_F, (($o | ConvertTo-Json -Compress -Depth 4) + "`r`n"), $Utf8NoBom)
  } catch { Log ("EXCEPTION heartbeat: " + $_.Exception.Message) }
}

# ---------- ConfirmInHistory (v2.7.2: whole-text match) ----------
function ConfirmInHistory($t) {
  try {
    $st = Get-Content $STATE_F -Raw -Encoding UTF8 | ConvertFrom-Json
    $hp = Join-Path $TOPIC_DIR ($st.topicId + "\history.json")
    if (-not (Test-Path $hp)) { return $false }
    $hj = Get-Content $hp -Raw -Encoding UTF8 | ConvertFrom-Json
    $probe = $t               # v2.7.2: whole text. v2.7.1 and earlier used the first 30 characters, which are identical for sibling bells ("turn #139" vs "turn #138" already in history)
    $hit = @($hj) | Where-Object { $_.role -eq "user" -and ([string]$_.content).Contains($probe) }
    return (@($hit).Count -gt 0)
  } catch { return $false }
}

# ---------- Queue (C) ----------
$pending  = New-Object System.Collections.Specialized.OrderedDictionary
$inflight = @{}
$retryAt  = @{}            # bell text -> earliest next attempt (DateTime)
$pendingRetries = @{}      # bell text -> @{ attempt; obs; kind; level; bellId }
$dropped  = @{}            # bell text -> $true once expired/dropped: a late in-flight result must never re-queue it
function Save-Queue {
  try {
    $arr = @()
    foreach ($k in @($pending.Keys)) {
      $e = $pending[$k]
      $arr += [ordered]@{ id = $e.id; kind = $e.kind; msg = $k; createdObs = $e.createdObs.ToString("yyyy-MM-dd HH:mm:ss"); attempts = $e.attempts; level = $e.level }
    }
    $json = ConvertTo-Json -InputObject $arr -Compress
    if ($arr.Count -eq 0) { $json = "[]" }
    $tmp = $PENDING_F + ".tmp"
    [System.IO.File]::WriteAllText($tmp, $json, $Utf8NoBom)
    if ([System.IO.File]::Exists($PENDING_F)) { Remove-Item $PENDING_F -Force -ErrorAction SilentlyContinue }
    Move-Item $tmp $PENDING_F -Force -ErrorAction SilentlyContinue
  } catch { Log ("EXCEPTION save-queue: " + $_.Exception.Message) }
}
function Load-Queue {
  try {
    if (-not (Test-Path $PENDING_F)) { return }
    $raw = Get-Content $PENDING_F -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    # PS 5.1: ConvertFrom-Json -InputObject emits a JSON array as ONE Object[] (it does not unroll), so never wrap it
    # in @(...) and index it - iterate the parsed value directly (array -> its elements; single object -> once; [] -> never)
    $parsed = ConvertFrom-Json -InputObject $raw
    foreach ($e in $parsed) {
      if ($null -eq $e) { continue }
      $m = [string]$e.msg
      if ([string]::IsNullOrEmpty($m) -or $pending.Contains($m)) { continue }
      $co = Get-Date
      try { $co = ([datetime]$e.createdObs) } catch { }
      $at = 0; try { $at = [int]$e.attempts } catch { }
      $pending[$m] = @{ id = [string]$e.id; kind = [string]$e.kind; createdObs = $co; attempts = $at; level = [string]$e.level }
    }
    if ($pending.Count -gt 0) {
      # bell ids stay unique across the restart: new bells continue numbering after the reloaded ones
      foreach ($m in @($pending.Keys)) { if ([string]$pending[$m].id -match '^#(\d+)$') { $n = [int]$Matches[1]; if ($n -gt $script:bellSeq) { $script:bellSeq = $n } } }
      Log ("QUEUE_RELOADED: n=" + $pending.Count)
    }
  } catch {
    Log ("EXCEPTION load-queue: " + $_.Exception.Message)
    # keep the unreadable file aside so a later Save-Queue cannot silently overwrite bells we failed to reload
    $bak = $PENDING_F + ".corrupt-" + (Get-Date).ToString("yyyyMMdd-HHmmss")
    try { Copy-Item $PENDING_F $bak -ErrorAction Stop; Log ("QUEUE_FILE_PRESERVED: " + $bak) } catch { }
  }
}
function Enqueue($t, $kind, $level, $reason, $bellId) {
  if ($dropped.ContainsKey($t)) { return }
  if ($pending.Contains($t)) {
    # legacy v2.6.3: a 429 on an already-queued bell re-stamps pending[$t] = now (bridge alive but rate-limiting -> keep trying)
    if ($reason -eq "429") { $pending[$t].createdObs = Get-Date; Log ("QUEUED_429: " + $t); Save-Queue }
    return
  }
  if ($null -eq $bellId -or [string]::IsNullOrEmpty([string]$bellId)) { $bellId = New-BellId }
  $pending[$t] = @{ id = [string]$bellId; kind = [string]$kind; createdObs = (Get-Date); attempts = 0; level = [string]$level }
  Log ("QUEUED_" + $reason + ": " + $t)
  Save-Queue
}
function Remove-Queued($t) {
  if ($pending.Contains($t)) { Log ("PENDING_FLUSHED: " + $t); $pending.Remove($t); Save-Queue }
}

# ---------- Toast (B) ----------
function Send-Toast($msg) {
  if (-not $ENABLE_TOAST) { return }
  if ($SelfTest) { Log "SELFTEST_TOAST_SKIPPED"; return }
  try {
    $exe = "C:\Windows\System32\msg.exe"
    if (-not [System.IO.File]::Exists($exe)) { Log "TOAST_UNAVAILABLE: msg.exe not found"; return }
    $argMsg = $msg
    if ($argMsg.Length -gt 200) { $argMsg = $argMsg.Substring(0, 200) }
    $p = Start-Process -FilePath $exe -ArgumentList @("*", "/TIME:3600", ('"' + $argMsg + '"')) -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue
    if ($null -eq $p) { Log "TOAST_FAIL: msg.exe did not start"; return }
    if ($p.WaitForExit(2000)) {
      if ($p.ExitCode -eq 0) { Log ("TOAST_SENT: " + $argMsg) } else { Log ("TOAST_FAIL code=" + $p.ExitCode + ": " + $argMsg) }
    } else { Log ("TOAST_SENT: " + $argMsg) }
  } catch { Log ("EXCEPTION toast: " + $_.Exception.Message) }
}

# ---------- HttpClient (D) ----------
$script:http = $null
try {
  Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
  $script:http = New-Object System.Net.Http.HttpClient
  $script:http.Timeout = [TimeSpan]::FromSeconds(60)
} catch { Log ("EXCEPTION http-init: " + $_.Exception.Message); $script:http = $null }

function Get-PostErrorClass($ex) {
  $txt = ""
  $e = $ex; $depth = 0
  while ($null -ne $e -and $depth -lt 8) { $txt += " " + $e.Message + " " + $e.GetType().Name; $e = $e.InnerException; $depth++ }
  if ($txt -match "(^|\D)429(\D|$)") { return "e429" }
  if ($txt -match "(^|\D)502(\D|$)|BadGateway|Bad Gateway") { return "e502" }
  if ($txt -match "refused|rejected|无法连接|积极拒绝|远程服务器|No connection|SocketException") { return "refused" }
  if ($txt -match "timed out|Timeout|超时|TaskCanceledException|取消|aborted|aborting") { return "timeout" }
  return "other"
}
function Get-InnerMessage($ex) {
  # innermost exception message + its type (e.g. "SocketException: 由于目标计算机积极拒绝…"); falls back to outer message
  try {
    $e = $ex; $depth = 0
    while ($null -ne $e.InnerException -and $depth -lt 8) { $e = $e.InnerException; $depth++ }
    return ($e.GetType().Name + ": " + $e.Message)
  } catch { return [string]$ex.Message }
}
function Start-PostAttempt($t, $attemptNo, $obs, $kind, $level, $bellId) {
  # Fire-and-forget; body/headers identical to v2.6.3 (Invoke-RestMethod -Body UTF8 bytes -ContentType "application/json; charset=utf-8")
  if ($SelfTest) { Log ("SELFTEST_POST_SKIPPED: " + $t, $obs); Mark-Section "post"; return $true }
  if ($null -eq $script:http) { Log "POST_SKIP: HttpClient unavailable", $obs; return $false }
  try {
    $b = @{ text = $t } | ConvertTo-Json -Compress
    $content = New-Object System.Net.Http.StringContent($b, [System.Text.Encoding]::UTF8, "application/json")
    $content.Headers.ContentType.CharSet = "utf-8"
    $task = $script:http.PostAsync($BRIDGE, $content)
    $inflight[[string]$task.Id] = @{ task = $task; text = $t; attempt = [int]$attemptNo; started = (Get-Date); obs = $obs; kind = [string]$kind; level = [string]$level; bellId = [string]$bellId }
    Mark-Section "post"
    return $true
  } catch {
    # synchronous failure (bad URI / client disposed): same retry/queue path as an async failure
    Handle-PostFailure $t $attemptNo (Get-PostErrorClass $_.Exception) (Get-InnerMessage $_.Exception) $obs $kind $level $bellId
    return $false
  }
}
function Handle-PostFailure($t, $attemptNo, $cls, $exMsg, $obs, $kind, $level, $bellId) {
  $script:errs[$cls] = [int]$script:errs[$cls] + 1
  Log ("POST_RETRY_" + $attemptNo + ": " + $exMsg, $obs)
  if ($cls -eq "timeout") {
    # legacy: a timeout is treated as likely delivered, confirmed against VCPChat history when possible
    if (ConfirmInHistory $t) { Log ("POST_TIMEOUT_CONFIRMED_IN_HISTORY: " + $t, $obs) }
    else { Log ("POST_TIMEOUT_LIKELY_DELIVERED: " + $t, $obs) }
    $script:stats.posted++
    Remove-Queued $t
    return
  }
  if ($cls -eq "e429") {
    if (ConfirmInHistory $t) { Log ("POST_429_CONFIRMED_IN_HISTORY: " + $t, $obs); $script:stats.posted++; Remove-Queued $t; return }
    Enqueue $t $kind $level "429" $bellId
    return
  }
  if ($attemptNo -ge $MAX_ATTEMPTS) {
    $wasQueued = $pending.Contains($t)
    Enqueue $t $kind $level "FAIL" $bellId
    # second egress (B): critical bell that could not be posted -> local toast, once per queue transition
    if ($level -eq "critical" -and -not $wasQueued) { Send-Toast $t }
    return
  }
  # schedule the next attempt (>= RETRY_GAP_SEC); the main loop services it
  $retryAt[$t] = (Get-Date).AddSeconds($RETRY_GAP_SEC)
  $pendingRetries[$t] = @{ attempt = ($attemptNo + 1); obs = $obs; kind = $kind; level = $level; bellId = $bellId }
}
function Poll-Inflight {
  foreach ($id in @($inflight.Keys)) {
    $it = $inflight[$id]
    if (-not $it.task.IsCompleted) {
      if (((Get-Date) - $it.started).TotalSeconds -gt 90) {
        # HttpClient.Timeout=60s should have completed it; abandon defensively
        $null = $inflight.Remove($id)
        Handle-PostFailure $it.text $it.attempt "timeout" "task exceeded 90s, abandoned" $it.obs $it.kind $it.level $it.bellId
      }
      continue
    }
    $null = $inflight.Remove($id)
    $resp = $null
    try {
      $resp = $it.task.GetAwaiter().GetResult()
      $code = [int]$resp.StatusCode
      if ($resp.IsSuccessStatusCode) {
        $script:stats.posted++
        Log ("POSTED: " + $it.text, $it.obs)
        Remove-Queued $it.text
      } elseif ($it.expired) {
        Log ("POST_RETRY_" + $it.attempt + ": HTTP " + $code + " (bell already expired; not re-queued)", $it.obs)
      } elseif ($code -eq 429) {
        Handle-PostFailure $it.text $it.attempt "e429" ("HTTP " + $code) $it.obs $it.kind $it.level $it.bellId
      } else {
        $cls = "other"; if ($code -eq 502) { $cls = "e502" }
        $bodyHint = ""; try { $bt = [string]$resp.Content.ReadAsStringAsync().GetAwaiter().GetResult(); $bt = ($bt -replace "\s+", " "); if ($bt.Length -gt 0) { $bodyHint = " | " + $bt.Substring(0, [Math]::Min(160, $bt.Length)) } } catch { }   # v2.7.2
        Handle-PostFailure $it.text $it.attempt $cls ("HTTP " + $code + $bodyHint) $it.obs $it.kind $it.level $it.bellId
      }
    } catch {
      $cls = Get-PostErrorClass $_.Exception
      $msg = Get-InnerMessage $_.Exception
      if ($it.expired) { Log ("POST_RETRY_" + $it.attempt + ": " + $msg + " (bell already expired; not re-queued)", $it.obs) }
      else { Handle-PostFailure $it.text $it.attempt $cls $msg $it.obs $it.kind $it.level $it.bellId }
    } finally {
      if ($null -ne $resp) { try { $resp.Dispose() } catch { } }
    }
  }
}
function Service-Retries {
  foreach ($t in @($pendingRetries.Keys)) {
    $r = $pendingRetries[$t]
    if ([int]$r.attempt -gt $MAX_ATTEMPTS) { $null = $pendingRetries.Remove($t); $null = $retryAt.Remove($t); continue }
    $due = $null
    if ($retryAt.ContainsKey($t)) { $due = $retryAt[$t] }
    if ($null -ne $due -and (Get-Date) -lt $due) { continue }
    $null = $pendingRetries.Remove($t)
    $null = $retryAt.Remove($t)
    $null = Start-PostAttempt $t $r.attempt $r.obs $r.kind $r.level $r.bellId
  }
}
function Is-Inflight($t) { foreach ($id in @($inflight.Keys)) { if ($inflight[$id].text -eq $t) { return $true } }; return $false }

# ---------- Bell entry point (A, B, D) ----------
function Get-BellMeta($t) {
  $kind = "bell"; $level = "warn"
  if ($t -match "listener GONE") { $kind = "GONE"; $level = "critical" }
  elseif ($t -match "LISTENER_DEAD") { $kind = "LISTENER_DEAD"; $level = "critical" }
  elseif ($t -match "HTTP_DEAD") { $kind = "HTTP_DEAD"; $level = "critical" }
  elseif ($t -match "listener BACK") { $kind = "BACK"; $level = "info" }
  elseif ($t -match "HTTP_BACK") { $kind = "HTTP_BACK"; $level = "info" }
  elseif ($t -match "UNCLEAN restart") { $kind = "UNCLEAN_RESTART"; $level = "critical" }
  elseif ($t -match "headless CLI pid") { $kind = "HEADLESS_EXIT"; $level = "warn" }
  elseif ($t -match "HUMAN QUESTION") { $kind = "UQ"; $level = "warn" }
  elseif ($t -match "TOOL call STUCK") { $kind = "TOOL_STUCK"; $level = "critical" }
  elseif ($t -match "STUCK 30min") { $kind = "APPROVAL_STUCK"; $level = "critical" }
  elseif ($t -match "output landed") { $kind = "TURN_LANDED"; $level = "info" }
  elseif ($t -match "SESSION_IDLE_CLEAN") { $kind = "SESSION_IDLE_CLEAN"; $level = "info" }
  elseif ($t -match "SESSION_IDLE") { $kind = "SESSION_IDLE"; $level = "warn" }
  elseif ($t -match "SESSION_ACTIVE") { $kind = "SESSION_ACTIVE"; $level = "info" }
  elseif ($t -match "KALI_DOWN") { $kind = "KALI_DOWN"; $level = "warn" }
  elseif ($t -match "KALI_BACK") { $kind = "KALI_BACK"; $level = "info" }
  return @{ kind = $kind; level = $level }
}
function Post($t) {
  # Bell raised at $obs. Beacon immediately; start one non-blocking attempt (or defer if one is already in flight).
  $obs = Get-Date
  $script:stats.bells++
  $meta = Get-BellMeta $t
  $bid = New-BellId
  Beacon $obs $meta.kind $meta.level $bid $t
  Mark-Section "beacon"
  if ($SelfTest) { Log ("SELFTEST_POST_SKIPPED: " + $t, $obs); Mark-Section "post"; return }
  if ($pending.Contains($t)) { return }
  if ((Is-Inflight $t) -or $pendingRetries.ContainsKey($t)) { return }
  $null = Start-PostAttempt $t 1 $obs $meta.kind $meta.level $bid
  return
}

# ---------- projcache helpers (unchanged) ----------
function Get-Fp($f) {
  try {
    $j = Get-Content -Path $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $row = @($j.record.rows)[0]
    if (-not $row) { return $null }
    $to = $row.turnOutline
    if (-not $to -or -not $to.val -or -not $to.val.turns) { return $null }
    $turns = @($to.val.turns)
    if ($turns.Count -eq 0) { return $null }
    $last = $turns[$turns.Count - 1]
    $rl = ([string]$last.response).Length
    $lpa = $null
    if ($row.sessionListMetadata -and $row.sessionListMetadata.val) { $lpa = $row.sessionListMetadata.val.lastPromptAt }   # v2.7.4: human-prompt clock (epoch ms), input of Test-SchedQuiet
    return @{ turns = $turns.Count; seq = [string]$last.seq; resp = $rl; lpa = $lpa }
  } catch { return $null }
}
function Test-SchedQuiet($sid, $lpaMs, $at) {
  # v2.7.4 (Q1): was the turn that just landed in session $sid started by a scheduled task that must not ring Shorekeeper?
  # Returns the task title when the landing is quiet, $null when it must ring. NEVER throws: any problem -> $null (fail-open = ring).
  # $at = landing time (default now; test hook). Sources: $SCHEDULE_F (read only) and $lpaMs = human-prompt clock (epoch ms, may be $null).
  try {
    if ([string]::IsNullOrEmpty($SCHED_QUIET_RE) -or [string]::IsNullOrEmpty($sid) -or ($SCHED_QUIET_MIN -le 0)) { return $null }
    $baseMin = [double]$SCHED_QUIET_MIN
    $longMin = 0.0
    if (-not [string]::IsNullOrEmpty($SCHED_QUIET_LONG_RE)) { $longMin = [double]$SCHED_QUIET_LONG_MIN }   # (a') longer reach for quiet titles that are known to run long; 0 = none
    $now = Get-Date
    if ($at) { $now = [datetime]$at }
    $raw = [System.IO.File]::ReadAllText($SCHEDULE_F, [System.Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    $tasks = (ConvertFrom-Json -InputObject $raw).tables.tasks
    if ($null -eq $tasks) { return $null }
    $future = $now.AddMinutes(5)                               # a stamp from the future is a clock problem, not evidence
    $ev = New-Object System.Collections.ArrayList              # every delivery to this session: at / title / quiet / reach (minutes)
    foreach ($p in $tasks.PSObject.Properties) {
      $t = $p.Value
      if (($null -eq $t) -or (([string]$t.sessionId) -ne $sid)) { continue }
      $title = [string]$t.record.title
      $quiet = ($title -imatch $SCHED_QUIET_RE)
      $reach = $baseMin
      if ($quiet -and ($longMin -gt $reach) -and ($title -imatch $SCHED_QUIET_LONG_RE)) { $reach = $longMin }
      $stamps = New-Object System.Collections.ArrayList
      if ($t.lastDelivery -and $t.lastDelivery.deliveredAt) { $null = $stamps.Add([string]$t.lastDelivery.deliveredAt) }
      if ($t.deliveryHistory -and $t.deliveryHistory.records) { foreach ($r in @($t.deliveryHistory.records)) { if ($r -and $r.deliveredAt) { $null = $stamps.Add([string]$r.deliveredAt) } } }
      foreach ($s in $stamps) {
        $d = [datetime]::Parse($s, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
        $null = $ev.Add(@{ at = $d; title = $title; quiet = $quiet; reach = $reach })
      }
    }
    $latestAt = [datetime]::MinValue; $latestTitle = $null; $oldestAt = [datetime]::MaxValue
    foreach ($e in $ev) {                                      # (a) a quiet delivery inside the reach of its title; an older one cannot be the turn that just landed
      if (-not $e.quiet) { continue }
      if (($e.at -lt $now.AddMinutes(-1 * [double]$e.reach)) -or ($e.at -gt $future)) { continue }
      if ($e.at -lt $oldestAt) { $oldestAt = $e.at }
      if ($e.at -gt $latestAt) { $latestAt = $e.at; $latestTitle = [string]$e.title }
    }
    if ($null -eq $latestTitle) { return $null }
    $since = $oldestAt                                         # (b) another (non-quiet) task delivered inside the base window or after the quiet delivery: its landing may be this one
    $baseCut = $now.AddMinutes(-1 * $baseMin)
    if ($baseCut -lt $since) { $since = $baseCut }
    foreach ($e in $ev) {
      if ($e.quiet) { continue }
      if (($e.at -ge $since) -and ($e.at -le $future)) { return $null }
    }
    if ($lpaMs) {                                               # (c) a human prompt newer than the delivery -> this is not the task's turn
      $lp = ([datetime]::SpecifyKind([datetime]'1970-01-01', [DateTimeKind]::Utc)).AddMilliseconds([int64]$lpaMs).ToLocalTime()   # epoch ms (UTC) -> local wall clock
      if ($lp -gt $latestAt) { return $null }
    }
    return $latestTitle
  } catch { return $null }
}
function Get-Gate($f) {
  try {
    $j = Get-Content -Path $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $row = @($j.record.rows)[0]
    if (-not $row) { return $null }
    $gate = @{ pc = 0; uq = $false; apv = ""; fp = "" }
    if ($row.sessionStats -and $row.sessionStats.val -and $row.sessionStats.val.pendingCalls) {
      $gate.pc = @($row.sessionStats.val.pendingCalls.PSObject.Properties).Count
      if ($gate.pc -gt 0) { $gate.fp = ((@($row.sessionStats.val.pendingCalls.PSObject.Properties) | ForEach-Object { $_.Name } | Sort-Object) -join ",") }
    }
    if ($row.permissions -and $row.permissions.val -and $row.permissions.val.approval) { $gate.apv = [string]$row.permissions.val.approval }
    if ($row.userQuestions -and $row.userQuestions.val -and $row.userQuestions.val.active) { $gate.uq = $true }
    return $gate
  } catch { return $null }
}
function Get-LastActivity($f) {
  # last activity = timeContext.val.lastMessageTime (epoch ms); fallback sessionListMetadata.val.lastPromptAt
  try {
    $j = Get-Content -Path $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $row = @($j.record.rows)[0]
    if (-not $row) { return $null }
    $ms = $null
    if ($row.timeContext -and $row.timeContext.val -and $row.timeContext.val.lastMessageTime) { $ms = [int64]$row.timeContext.val.lastMessageTime }
    if ($null -eq $ms -and $row.sessionListMetadata -and $row.sessionListMetadata.val -and $row.sessionListMetadata.val.lastPromptAt) { $ms = [int64]$row.sessionListMetadata.val.lastPromptAt }
    if ($null -eq $ms) { return $null }
    return ([datetime]'1970-01-01').AddMilliseconds($ms).ToLocalTime()
  } catch { return $null }
}

function Get-IdleBlock($f) {
  # v2.7.5 (I1): WHY is this session idle?  Reads record.rows[0] of the projcache and reports the three block signals.
  #   pc  sessionStats.val.pendingCalls, an object keyed by call id.  Existence is tested through PSObject.Properties[...] and the ENTRIES are
  #       counted: an empty pendingCalls {} (the normal finished-for-the-day shape) is not a pending call.  Entry value = number -> call in
  #       flight (inflight); entry value = object with a reason property -> parked at an approval gate (gate, APPROVAL_STUCK_BELL's business).
  #   os  sessionStats.val.openStep (legacy row.openStep) non-null = a step is open, the turn never finished.
  #   uq  userQuestions.val.questions.active (v7 layout) or legacy userQuestions.val.active non-empty = a human question is waiting.
  #   blocked = (pc > 0) -or $os -or (uq > 0).  Never throws; returns $null when the file cannot be read or has no row (caller fails open).
  try {
    $j = Get-Content -Path $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $row = @($j.record.rows)[0]
    if (-not $row) { return $null }
    $ssv = $null
    if ($row.sessionStats -and $row.sessionStats.val) { $ssv = $row.sessionStats.val }
    $pc = 0; $inflight = 0; $gate = 0
    if ($null -ne $ssv) {
      $pp = $ssv.PSObject.Properties['pendingCalls']
      if (($null -ne $pp) -and ($null -ne $pp.Value)) {
        foreach ($cp in @($pp.Value.PSObject.Properties)) {
          if ($null -eq $cp) { continue }
          $cv = $cp.Value
          $pc++
          $isGate = $false
          if (($null -ne $cv) -and ($cv -isnot [string]) -and ($cv -isnot [ValueType])) { $isGate = ($null -ne $cv.PSObject.Properties['reason']) }
          if ($isGate) { $gate++ } else { $inflight++ }
        }
      }
    }
    $os = $false
    foreach ($holder in @($row, $ssv)) {
      if ($null -eq $holder) { continue }
      $op = $holder.PSObject.Properties['openStep']
      if (($null -ne $op) -and ($null -ne $op.Value)) { $os = $true }
    }
    $uq = 0
    if ($row.userQuestions -and $row.userQuestions.val) {
      $uv = $row.userQuestions.val
      $ap = $uv.PSObject.Properties['active']
      if (($null -ne $ap) -and ($null -ne $ap.Value)) { $uq = @($ap.Value).Count }
      if ($uq -eq 0) {
        $qp = $uv.PSObject.Properties['questions']
        if (($null -ne $qp) -and ($null -ne $qp.Value)) {
          $ap = $qp.Value.PSObject.Properties['active']
          if (($null -ne $ap) -and ($null -ne $ap.Value)) { $uq = @($ap.Value).Count }
        }
      }
    }
    $parts = @()
    if ($pc -gt 0) { $parts += ("pendingCalls=" + $pc + "(inflight=" + $inflight + ",gate=" + $gate + ")") }
    if ($os) { $parts += "openStep" }
    if ($uq -gt 0) { $parts += ("question=" + $uq) }
    $why = "clean"
    if ($parts.Count -gt 0) { $why = ($parts -join "+") }
    return @{ blocked = ($parts.Count -gt 0); why = $why; pc = $pc; os = $os; uq = $uq; inflight = $inflight; gate = $gate }
  } catch { return $null }
}

# ---------- liveness helpers (H, J) ----------
function Get-ListenerPid {
  try {
    $c = Get-NetTCPConnection -LocalPort $DSH_PORT -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return [int]$c.OwningProcess }
  } catch { }
  return $null
}
function Test-HttpAlive {
  if ($null -eq $script:http) { return $false }
  $cts = $null
  try {
    $cts = New-Object System.Threading.CancellationTokenSource
    $cts.CancelAfter(5000)
    $task = $script:http.GetAsync($DSH_URL, $cts.Token)
    $null = $task.Wait(6000)
    if (-not $task.IsCompleted) { return $false }
    $resp = $task.GetAwaiter().GetResult()
    try { $resp.Dispose() } catch { }
    return $true
  } catch { return $false } finally { if ($null -ne $cts) { try { $cts.Dispose() } catch { } } }
}
function Test-Kali {
  $pingOk = $false
  try {
    $p = New-Object System.Net.NetworkInformation.Ping
    $got = 0
    for ($i = 0; $i -lt 2; $i++) {
      try { $r = $p.Send($KALI_HOST, 1500); if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $got++ } } catch { }
    }
    if ($got -gt 0) { $pingOk = $true }
  } catch { }
  $tcpOk = $false
  $tc = $null
  try {
    $tc = New-Object System.Net.Sockets.TcpClient
    $ok = $tc.ConnectAsync($KALI_HOST, $KALI_PORT).Wait(3000)
    if ($ok -and $tc.Connected) { $tcpOk = $true }
  } catch { } finally { if ($null -ne $tc) { try { $tc.Close() } catch { } } }
  return @{ ping = $pingOk; tcp = $tcpOk }
}

# ---------- Kali task gate (v2.7.1) ----------
# Is a Kali task on record?  1) the flag file $KALI_FLAG exists and was (re)written within $KALI_FLAG_HOURS -- Shorekeeper / a DSH agent /
#   the user creates or touches it when taking a task that needs the VM and deletes it when done;  2) optional, off by default: with
#   $KALI_NEED_HOURS > 0 a session projcache file changed within that many hours that mentions "kali" or the Kali IP also counts.
#   Returns @{ need = <bool>; why = <short reason> }. Never throws.
function Test-KaliNeeded {
  $why0 = "none"
  try {
    if ([System.IO.File]::Exists($KALI_FLAG)) {
      $fi = New-Object System.IO.FileInfo($KALI_FLAG)
      if (((Get-Date) - $fi.LastWriteTime).TotalHours -le $KALI_FLAG_HOURS) { return @{ need = $true; why = "flag" } }
      $why0 = "flag-stale"
    }
  } catch { }
  if ($KALI_NEED_HOURS -le 0) { return @{ need = $false; why = $why0 } }
  try {
    $cut = (Get-Date).AddHours(-$KALI_NEED_HOURS)
    foreach ($f in $files) {
      if ($f.LastWriteTime -lt $cut) { continue }
      try {
        $t = [System.IO.File]::ReadAllText($f.FullName)
        if (($t -match "kali") -or ($t.Contains($KALI_HOST))) { return @{ need = $true; why = ("mention " + $f.BaseName.Substring(0, [Math]::Min(8, $f.BaseName.Length))) } }
      } catch { }
    }
  } catch { }
  return @{ need = $false; why = $why0 }
}

# ---------- section wrapper (L) ----------

# ---------- startup ----------
Init-Log
$priorLog = Get-PriorLogLine
if (-not (Enter-Lock)) { exit 0 }
Log ("watchdog " + $VERSION + " born pid=" + $PID + " interval=" + $INTERVAL + "s bells=resp+uq+stuck30m+listener+http+session-idle+kali(task-gated) (approval gates silent; birth bell only on unclean restart) prior=[" + $priorLog.Substring(0, [Math]::Min(70, $priorLog.Length)) + "]")
try { $bomB = [System.IO.File]::ReadAllBytes($PSCommandPath); if (($bomB.Length -lt 3) -or ($bomB[0] -ne 0xEF) -or ($bomB[1] -ne 0xBB) -or ($bomB[2] -ne 0xBF)) { Log "WARNING_NO_BOM: this file lost its UTF-8 BOM (re-saved by another tool?) - Chinese literals (bell texts, SCHED_QUIET_RE) are misdecoded; re-save it as UTF-8 with BOM" } } catch { }
$cleanBirth = ($priorLog -match "lifetime reached, retiring|watchdog retired|HANDOVER retiring")
if ($SelfTest) { Log "selftest mode: no network to bridge, no toast, isolated state dir" }
elseif ($cleanBirth) { Log "birth bell silent (clean rotation)" }
else { Post "[DSH-WATCH] watchdog v2.7.5 UNCLEAN restart - prior instance died without retiring. [zh]守岸人: 灯塔非正常重启——前一实例未写退役签名即消失(被杀/崩溃/断链)。请审计 D:\VCP\dsh_watchdog.log 尾部定位死因,向漂泊者简报。[/zh]" }

try {  Load-Queue  } catch { Log ("EXCEPTION load-queue: " + $_.Exception.Message) }

$born = Get-Date
$fps = @{}; $mts = @{}; $uqSeen = @{}; $quietSeen = @{}
$portSeen = $null            # @{ port=bool; pid=int }
$hlSeen = @{}
$httpSeen = $null
$sessIdle = @{}
$kaliState = $null
$kaliAlarm = $false       # v2.7.1: true from a KALI_DOWN bell until Kali is reachable again (KALI_BACK bell)
$daySummarized = ""
$files = @()                   # last successful projcache listing (kept across loops so a transient listing failure never looks like "all sessions gone")

while ($true) {
  $obs = Get-Date
  $script:loopN++
  if (((Get-Date) - $born).TotalHours -ge $MAX_HOURS) { break }

  # ---- 1. liveness triad (H) ----
  try {
    $lp = Get-ListenerPid
    $portNow = ($null -ne $lp)
    $httpNow = $false
    if ($portNow) { $httpNow = Test-HttpAlive }
    $prevPort = $null; $prevPid = $null
    if ($null -ne $portSeen) { $prevPort = $portSeen.port; $prevPid = $portSeen.pid }
    $pidAlive = $false
    if ($null -ne $lp) { $pidAlive = [bool](Get-Process -Id $lp -ErrorAction SilentlyContinue) }
    elseif ($null -ne $prevPid) { $pidAlive = [bool](Get-Process -Id $prevPid -ErrorAction SilentlyContinue) }

    if ($null -ne $prevPort) {
      if ($prevPort -and (-not $portNow)) {
        if ($pidAlive -and $null -ne $prevPid) {
          Post ("[DSH-WATCH] WebUI LISTENER_DEAD pid=" + $prevPid + " - process alive but port 3080 listener is gone (dsh web half-dead). [zh]守岸人: DSH进程存活但3080监听已死(半死态)。请核对pid与端口,按修改记录册配方处理,并告知漂泊者。[/zh]")
          Log ("LISTENER_DEAD: pid=" + $prevPid)
        } else {
          Post "[DSH-WATCH] WebUI port 3080 listener GONE - agent server exited or crashed. [zh]守岸人: 请检查DSH WebUI进程,必要时按修改记录册配方重启,并告知漂泊者。[/zh]"
          Log "GONE: port 3080"
          $script:stats.gone++
        }
      }
      if ((-not $prevPort) -and $portNow) {
        Post "[DSH-WATCH] WebUI port 3080 listener BACK."
        Log "BACK: port 3080"
        $script:stats.back++
      }
    }
    if ($portNow -and (-not $httpNow)) {
      if ($httpSeen -ne $false) {
        Post "[DSH-WATCH] WebUI HTTP_DEAD - port 3080 listening but http://127.0.0.1:3080/ gives no HTTP response (5s). [zh]守岸人: DSH端口在监听但HTTP无响应(假活)。请检查DSH进程负载/挂死,必要时按修改记录册配方处理。[/zh]"
        Log "HTTP_DEAD: no HTTP response on 3080"
      }
    } elseif ($portNow -and $httpNow -and ($httpSeen -eq $false)) {
      Post "[DSH-WATCH] WebUI HTTP_BACK - 3080 answers HTTP again."
      Log "HTTP_BACK: 3080 answers HTTP"
    }
    $httpSeen = $httpNow
    if ($portNow) { $portSeen = @{ port = $true; pid = $lp } }
    elseif ($null -ne $portSeen) { $portSeen = @{ port = $false; pid = $portSeen.pid } }
    else { $portSeen = @{ port = $false; pid = $null } }
    Mark-Section "liveness"
  } catch { Log ("EXCEPTION liveness: " + $_.Exception.Message) }

  # ---- 2. headless CLI pids (unchanged) ----
  try {
    $hlNow = @{}
    Get-CimInstance Win32_Process -Filter "Name='node.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match "headless" } | ForEach-Object { $hlNow[[string]$_.ProcessId] = $true }
    if ($hlSeen.Count -gt 0) {
      foreach ($hp in @($hlSeen.Keys)) {
        if (-not $hlNow.ContainsKey($hp)) {
          Post ("[DSH-WATCH] headless CLI pid " + $hp + " exited - DSH task finished or crashed. [zh]守岸人: DSH命令行任务进程已退出。请用共享读(FileShare ReadWrite)收割最新输出,向漂泊者汇报任务最终结果。[/zh]")
        }
      }
    }
    $hlSeen = $hlNow
    Mark-Section "headless"
  } catch { Log ("EXCEPTION headless: " + $_.Exception.Message) }

  # ---- 3. pending queue: expire / flush (C, D) ----
  try {
    if ($pending.Count -gt 0) {
      foreach ($k in @($pending.Keys)) {
        $e = $pending[$k]
        $age = ((Get-Date) - $e.createdObs).TotalMinutes
        if ($age -gt $PENDING_TTL_MIN) {
          $o2 = Get-Date
          Log ("PENDING_EXPIRED: " + $k, $o2)
          Beacon $o2 "PENDING_EXPIRED" "lost" $e.id $k
          Lost $o2 "PENDING_EXPIRED" $e.id $k
          $script:stats.expired++
          $pending.Remove($k)
          $dropped[$k] = $true
          # a flush attempt of this bell may still be in flight: its late result is logged but must not re-queue the bell
          foreach ($id in @($inflight.Keys)) { if ($inflight[$id].text -eq $k) { $inflight[$id].expired = $true } }
          if ([string]$e.level -eq "critical") { Send-Toast ("[EXPIRED after " + $PENDING_TTL_MIN + "min] " + $k) }
          Save-Queue
          continue
        }
        if (Is-Inflight $k) { continue }
        if ($pendingRetries.ContainsKey($k)) { continue }
        $due = $null
        if ($retryAt.ContainsKey($k)) { $due = $retryAt[$k] }
        if ($null -ne $due -and (Get-Date) -lt $due) { continue }
        if ($null -ne $due) { $null = $retryAt.Remove($k) }
        $e.attempts = [int]$e.attempts + 1
        # queued bells keep retrying once per loop until TTL (legacy). Each flush is a post-exhaustion attempt: logged as POST_RETRY_3,
        # handled by this loop only (never re-enters the fresh-bell retry path). $retryAt enforces the >= RETRY_GAP_SEC spacing.
        $null = Start-PostAttempt $k $MAX_ATTEMPTS $e.createdObs $e.kind $e.level $e.id
        $retryAt[$k] = (Get-Date).AddSeconds($RETRY_GAP_SEC)
      }
    }
    Mark-Section "pending"
  } catch { Log ("EXCEPTION pending: " + $_.Exception.Message) }

  # ---- 4. poll in-flight posts + scheduled retries (D, G) ----
  try {  Poll-Inflight; Service-Retries; Mark-Section "inflight"  } catch { Log ("EXCEPTION inflight: " + $_.Exception.Message) }

  # ---- 5. projcache scan (unchanged logic) ----
  try {
    $files = @(Get-ChildItem -Path $WATCH_DIR -Filter "*.json" -File -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
      $sid = $f.BaseName
      $mt = $f.LastWriteTimeUtc.Ticks
      if ($mts.ContainsKey($sid) -and ($mts[$sid] -eq $mt) -and (-not $uqSeen.ContainsKey($sid)) -and (-not $quietSeen.ContainsKey($sid))) { continue }
      $g = Get-Gate $f
      if ($null -ne $g -and $g.uq) {
        $s20 = $sid.Substring(0,[Math]::Min(20,$sid.Length))
        $bell = "[DSH-WATCH] session " + $s20 + " HUMAN QUESTION waiting. [zh]守岸人: DSH在等人工回答(登录/选择题类,非审批门)。请读 D:\VCP\DSH\home\storages\session_projcache\sessions\" + $sid + ".json 的 userQuestions.val.active 题干并处置:任务内询问用 node D:\VCP\DSH\tools\dsh_answer.mjs 答案文本,价值判断升级漂泊者。[/zh]"
        $prevU = $uqSeen[$sid]
        if ($null -eq $prevU) {
          if (((Get-Date) - $f.LastWriteTime).TotalMinutes -le 15) {
            Post $bell
            $uqSeen[$sid] = @{ at = Get-Date; rr = $false }
            Log ("UQ_OPEN: " + $sid)
          } else {
            $uqSeen[$sid] = @{ at = Get-Date; rr = $true }
            Log ("UQ_CORPSE_SKIP: " + $sid)
          }
        } elseif ((-not $prevU.rr) -and (((Get-Date) - $prevU.at).TotalMinutes -ge 20)) {
          Post $bell
          $uqSeen[$sid] = @{ at = $prevU.at; rr = $true }
          Log ("UQ_RERING: " + $sid)
        }
      } else {
        if ($uqSeen.ContainsKey($sid)) { $uqSeen.Remove($sid); Log ("UQ_CLEAR: " + $sid) }
      }
      if ($null -ne $g -and $g.pc -gt 0) {
        $prevQ = $quietSeen[$sid]
        if ($null -eq $prevQ) {
          if (((Get-Date) - $f.LastWriteTime).TotalMinutes -le 15) {
            $quietSeen[$sid] = @{ at = Get-Date; rang = $false; fp = $g.fp; apv = $g.apv }
            Log ("APPROVAL_QUIET: " + $sid + " n=" + $g.pc + " apv=" + $g.apv)
          } else {
            $quietSeen[$sid] = @{ at = Get-Date; rang = $true; fp = $g.fp; apv = $g.apv }
            Log ("APPROVAL_CORPSE_SKIP: " + $sid)
          }
        } elseif ($g.fp -ne $prevQ.fp) {
          $quietSeen[$sid] = @{ at = Get-Date; rang = $false; fp = $g.fp; apv = $g.apv }
          Log ("APPROVAL_RESET: " + $sid + " call-set changed, window restarted n=" + $g.pc)
        } elseif ((-not $prevQ.rang) -and (((Get-Date) - $prevQ.at).TotalMinutes -ge 30)) {
          if ($prevQ.apv -eq "never") {
            Post ("[DSH-WATCH] session " + $sid.Substring(0,[Math]::Min(20,$sid.Length)) + " TOOL call STUCK 30min (approval=never, not a gate). [zh]守岸人: 会话工具调用卡死30分钟(approval=never,非审批门,answer武器无用)。请读该会话projcache审计pendingCalls(值=纯ms数字=在途调用);确认卡死则提醒漂泊者在WebUI手动打断,勿自行开门。[/zh]")
            Log ("TOOL_STUCK_BELL: " + $sid)
          } else {
          Post ("[DSH-WATCH] session " + $sid.Substring(0,[Math]::Min(20,$sid.Length)) + " approval gate STUCK 30min (full permission maybe not applied). [zh]守岸人: 审批门静默期卡死30分钟——完全权限可能未生效。请读该会话projcache审计reason,属运维提权则 answer 放行一次,并提醒漂泊者检查DSH权限设置。[/zh]")
          Log ("APPROVAL_STUCK_BELL: " + $sid)
          }
          $quietSeen[$sid] = @{ at = $prevQ.at; rang = $true; fp = $prevQ.fp; apv = $prevQ.apv }
        }
      } else {
        if ($quietSeen.ContainsKey($sid)) { $quietSeen.Remove($sid); Log ("APPROVAL_CLEAR: " + $sid) }
      }
      $fp = Get-Fp $f
      if ($null -eq $fp) { continue }
      $mts[$sid] = $mt
      $key = ("{0}:{1}:{2}" -f $fp.turns, $fp.seq, $fp.resp)
      if ($fps.ContainsKey($sid)) {
        if ($key -ne $fps[$sid]) {
          $qt = $null
          if ($fp.resp -gt 0) { $qt = Test-SchedQuiet $sid $fp.lpa }   # v2.7.4: output of a quiet scheduled task -> log line instead of a bell
          if ($qt) {
            $script:stats.quiet++
            Log ("TURN_LANDED_QUIET: " + $sid + " turn #" + $fp.turns + " (resp " + $fp.resp + " chars) scheduled task output, no bell: " + $qt)
          } elseif ($fp.resp -gt 0) {
            Post ("[DSH-WATCH] session " + $sid.Substring(0,[Math]::Min(20,$sid.Length)) + " turn #" + $fp.turns + " output landed (resp " + $fp.resp + " chars). [zh]守岸人: DSH任务产出落定,请读取该会话projcache的turnOutline末轮,向漂泊者摘要汇报最新输出。[/zh]")
          }
          $fps[$sid] = $key
        }
      } else { $fps[$sid] = $key }
    }
    Mark-Section "projcache"
  } catch { Log ("EXCEPTION projcache: " + $_.Exception.Message) }

  # ---- 6. session dead-man switch (I; v2.7.5: three-signal discrimination, see Get-IdleBlock) ----
  try {
    foreach ($pfx in $WATCH_SESSIONS) {
      $sf = $null
      foreach ($f in $files) { if ($f.BaseName -like ("*" + $pfx + "*")) { $sf = $f; break } }
      if ($null -eq $sf) {
        # only annotate "unwatched" when the listing actually worked (a transient empty listing must not look like a vanished session)
        if ($files.Count -gt 0 -and $sessIdle.ContainsKey($pfx)) { Log ("SESSION_UNWATCHED: " + $pfx + " (projcache not found)"); $sessIdle.Remove($pfx) }
        continue
      }
      $la = Get-LastActivity $sf
      if ($null -eq $la) { continue }
      $idleH = ((Get-Date) - $la).TotalHours
      $idleNow = ($idleH -ge $IDLE_HOURS)
      $st = $sessIdle[$pfx]
      if (-not $idleNow) {
        if ($null -ne $st) {
          # v2.7.5: "activity resumed" is a bell only when an idle bell was really sent for that period (nobody was woken by a quiet idle)
          if ([bool]$st.bell) {
            Post ("[DSH-WATCH] SESSION_ACTIVE " + $pfx + " - activity resumed (last " + $la.ToString("MM-dd HH:mm") + ").")
            Log ("SESSION_ACTIVE: " + $pfx)
          } else {
            Log ("SESSION_ACTIVE: " + $pfx + " (idle was quiet, log only)")
          }
          $sessIdle.Remove($pfx)
        }
        continue
      }
      # the state belongs to one idle period, identified by the activity clock (lastMessageTime). Resume is handled above,
      # so this only fires when the clock moved while the session is STILL idle: treat it as a new period and judge afresh (fail-open)
      if (($null -ne $st) -and ([int64]$st.la -ne $la.Ticks)) { $sessIdle.Remove($pfx); $st = $null }
      if ($null -eq $st) {
        $st = @{ la = $la.Ticks; bell = $false; quiet = $false; notice = $false }
        $sessIdle[$pfx] = $st
        if ($cleanBirth -and ($script:loopN -eq 1)) {
          # v2.7.5 clean rotation: the predecessor judged this session seconds before we were born (bell or quiet) -> its verdict stands, no birth re-ring
          $ib0 = Get-IdleBlock $sf
          if (($null -eq $ib0) -or [bool]$ib0.blocked) { $st.bell = $true } else { $st.quiet = $true }
          if (($IDLE_CLEAN_HOURS -gt 0) -and ($idleH -ge $IDLE_CLEAN_HOURS)) { $st.notice = $true }
          Log ("SESSION_IDLE_INHERIT: " + $pfx + " idle=" + ("{0:N1}" -f $idleH) + "h (judged by the predecessor, no re-ring) bell=" + $st.bell + " quiet=" + $st.quiet)
          continue
        }
      }
      $ib = Get-IdleBlock $sf
      $blocked = $true; $why = "unreadable"        # fail-open: a projcache we cannot read is treated as blocked (legacy ring)
      if ($null -ne $ib) { $blocked = [bool]$ib.blocked; $why = [string]$ib.why }
      if ($blocked) {
        # v2.7.5: a projcache written within $IDLE_LIVE_MIN minutes = the session is at work (task just delivered, step just opened) -> judge it next loop
        if (((Get-Date) - $sf.LastWriteTime).TotalMinutes -lt $IDLE_LIVE_MIN) { continue }
        if (-not [bool]$st.bell) {
          Post ("[DSH-WATCH] SESSION_IDLE " + $pfx + " idle=" + [Math]::Floor($idleH) + "h BLOCKED(" + $why + ") - no activity for >= " + $IDLE_HOURS + "h and the projcache still shows " + $why + " (last " + $la.ToString("MM-dd HH:mm") + "). [zh]守岸人: 主力会话 " + $pfx + " 已静默 " + [Math]::Floor($idleH) + " 小时,且带阻塞信号(" + $why + "):在途调用/打开步骤/待答提问尚未清空,疑似真卡死或在等输入。请核对该会话状态并向漂泊者汇报;需要处置时由漂泊者在 WebUI 操作,勿自行开门放行。[/zh]")
          $st.bell = $true
          Log ("SESSION_IDLE: " + $pfx + " idle=" + ("{0:N1}" -f $idleH) + "h blocked(" + $why + ")")
        }
      } else {
        if (-not [bool]$st.quiet) {
          # v2.7.5: clean idle (no openStep / pendingCalls / user question in the projcache) = finished or no task -> log only, no bell
          $st.quiet = $true
          Log ("SESSION_IDLE_QUIET: " + $pfx + " idle=" + ("{0:N1}" -f $idleH) + "h clean(" + $why + ") - no bell")
        }
        if (($IDLE_CLEAN_HOURS -gt 0) -and ($idleH -ge $IDLE_CLEAN_HOURS) -and (-not [bool]$st.notice)) {
          # daily-report level notice (one per idle period): nothing to investigate; only for the case that a task SHOULD have run by now
          $st.notice = $true
          Post ("[DSH-WATCH] SESSION_IDLE_CLEAN " + $pfx + " idle=" + [Math]::Floor($idleH) + "h - clean idle since " + $la.ToString("MM-dd HH:mm") + " (projcache shows no openStep / pendingCalls / user question). Notice only, no action needed. [zh]守岸人: 主力会话 " + $pfx + " 已干净静默 " + [Math]::Floor($idleH) + " 小时(无在途调用、无打开步骤、无待答提问),判定为收工或无任务。日报级提示,非告警,无需排查;若漂泊者认为该会话此刻应有任务,再提醒他看一眼。[/zh]")
          Log ("SESSION_IDLE_CLEAN: " + $pfx + " idle=" + ("{0:N1}" -f $idleH) + "h")
        }
      }
    }
    Mark-Section "session-idle"
  } catch { Log ("EXCEPTION session-idle: " + $_.Exception.Message) }

  # ---- 7. Kali probe (J) ----
  try {
    if (($script:loopN % $KALI_EVERY) -eq 1) {
      $k = Test-Kali
      $up = ($k.ping -or $k.tcp)
      # Kali bell is gated: KALI_DOWN only while a Kali task is on record (Test-KaliNeeded) AND Kali is unreachable;
      # KALI_BACK only after such an alarm. Reachability flips without a task are log-only. First probe after birth stays silent.
      $kaliNeed = Test-KaliNeeded
      $kaliAlarmNew = ([bool]$kaliNeed.need -and (-not $up))
      $kaliWhy = (" ping=" + $k.ping + " tcp8501=" + $k.tcp + " kaliTask=" + $kaliNeed.need + " (" + $kaliNeed.why + ")")
      if ($null -eq $kaliState) {
        if (-not $up) { Log ("KALI_DOWN (startup, no bell):" + $kaliWhy) } else { Log ("KALI_UP:" + $kaliWhy) }
      } elseif ($kaliAlarmNew -and (-not $kaliAlarm)) {
          Post "[DSH-WATCH] KALI_DOWN 192.168.233.10 - no ping reply and port 8501 closed (VM off / network). [zh]守岸人: Kali虚拟机失联(关机或网络断)。若漂泊者有依赖该机器的任务请提醒。[/zh]"
        Log ("KALI_DOWN:" + $kaliWhy)
      } elseif ($kaliAlarm -and $up) {
          Post ("[DSH-WATCH] KALI_BACK 192.168.233.10 reachable again (ping=" + $k.ping + " tcp8501=" + $k.tcp + ").")
        Log ("KALI_BACK:" + $kaliWhy)
      } elseif ($up -ne $kaliState) { Log ("KALI state change without a Kali task (no bell): up=" + $up + $kaliWhy) }
      $kaliState = $up; $kaliAlarm = $kaliAlarmNew
    }
    Mark-Section "kali"
  } catch { Log ("EXCEPTION kali: " + $_.Exception.Message) }

  # ---- 8. day summary (G) ----
  try {
    $now = Get-Date
    $dayKey = $now.ToString("yyyy-MM-dd")
    if ($now.Hour -eq 23 -and $now.Minute -ge 50 -and $daySummarized -ne $dayKey) {
      $daySummarized = $dayKey
      $e = $script:errs
      Log ("DAY_SUMMARY " + $dayKey + " posted=" + $script:stats.posted + " expired=" + $script:stats.expired + " bells=" + $script:stats.bells + " quiet=" + $script:stats.quiet + " gone=" + $script:stats.gone + " back=" + $script:stats.back + " err502=" + $e.e502 + " errRefused=" + $e.refused + " err429=" + $e.e429 + " errTimeout=" + $e.timeout + " errOther=" + $e.other + " queue=" + $pending.Count)
    }
    Mark-Section "daysummary"
  } catch { Log ("EXCEPTION daysummary: " + $_.Exception.Message) }

  # ---- 9. heartbeat (A, N) ----
  Heartbeat $pending.Count @{ port = [bool]($portSeen -and $portSeen.port); pid3080 = $(if ($portSeen) { $portSeen.pid } else { $null }); http = $httpSeen; retries = $pendingRetries.Count; queueFile = $PENDING_F }
  Mark-Section "heartbeat"

  if ($SelfTest) { break }
  Start-Sleep -Seconds $INTERVAL
}

# ---------- retirement (C: nothing undelivered leaves without a record) ----------
try {
  # graceful drain: give in-flight posts up to 5 s to settle so their real outcome (POSTED / failure) is logged
  $drainUntil = (Get-Date).AddSeconds(5)
  while ($inflight.Count -gt 0 -and (Get-Date) -lt $drainUntil) { Poll-Inflight; if ($inflight.Count -gt 0) { Start-Sleep -Milliseconds 250 } }
  foreach ($id in @($inflight.Keys)) {
    $it = $inflight[$id]
    $o3 = Get-Date
    Log ("INFLIGHT_ABANDONED_AT_EXIT: " + $it.text, $o3)
    Beacon $o3 "INFLIGHT_ABANDONED_AT_EXIT" "lost" ([string]$it.bellId) $it.text
    Lost $o3 "INFLIGHT_ABANDONED_AT_EXIT" ([string]$it.bellId) $it.text
    $script:stats.dropped++
    $null = $inflight.Remove($id)
  }
  # scheduled retries (fresh bells between attempts) are undelivered too: record them like queued ones
  foreach ($k in @($pendingRetries.Keys)) {
    $r = $pendingRetries[$k]
    $o3 = Get-Date
    Log ("PENDING_DROPPED_AT_EXIT: " + $k, $o3)
    Beacon $o3 "PENDING_DROPPED_AT_EXIT" "lost" ([string]$r.bellId) $k
    Lost $o3 "PENDING_DROPPED_AT_EXIT" ([string]$r.bellId) $k
    $script:stats.dropped++
  }
  $pendingRetries.Clear(); $retryAt.Clear()
  if ($pending.Count -gt 0) {
    foreach ($k in @($pending.Keys)) {
      $e = $pending[$k]
      $o3 = Get-Date
      Log ("PENDING_DROPPED_AT_EXIT: " + $k, $o3)
      Beacon $o3 "PENDING_DROPPED_AT_EXIT" "lost" $e.id $k
      Lost $o3 "PENDING_DROPPED_AT_EXIT" $e.id $k
      $script:stats.dropped++
    }
    $pending.Clear()
    Save-Queue
  }
} catch { Log ("EXCEPTION exit: " + $_.Exception.Message) }
if ($SelfTest) {
  Exit-Lock
  $secs = (@($script:selftestSections | Select-Object -Unique) -join ",")
  Log ("SELFTEST_DONE loops=" + $script:loopN + " bells=" + $script:stats.bells + " sections=" + $secs)
  Heartbeat $pending.Count @{ selftest = $true }
  Write-Output ("SELFTEST_OK sections=" + $secs)
  exit 0
}
Log "lifetime reached, retiring"
Log "HANDOVER retiring - starting successor"
Exit-Lock
try {
  $succ = Start-Process -FilePath "powershell.exe" -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','D:\VCP\dsh_watchdog.ps1') -PassThru -ErrorAction SilentlyContinue
  if ($succ) { Log ("HANDOVER successor pid=" + $succ.Id) } else { Log "HANDOVER successor: Start-Process returned null" }
} catch { Log ("EXCEPTION handover: " + $_.Exception.Message) }
Log "watchdog retired"

