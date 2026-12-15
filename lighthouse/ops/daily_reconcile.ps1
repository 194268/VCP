<#
.SYNOPSIS
  SK-Ops-DailyReconcile - DSH/VCP 每日对账（运维事件 vs 修改记录册）
.DESCRIPTION
  数据源（全部按 -Date 过滤，默认今天）：
    A. pm2.log              当日匹配 New PM2 Daemon|Stopping app|exited|SIGINT| errored  的行
    B. DSH web*_out.txt / web*_err.txt + DSH\home\logs\*   当日 mtime 的文件（名称/大小/mtime；>0 字节的 err 标红）
    C. dsh_watchdog.log     当日各关键字行数 GONE|LISTENER_DEAD|HTTP_DEAD|BACK|PENDING_EXPIRED|QUEUED_FAIL|HANDOVER
    D. 修改记录册            以 "[<date>" 开头的行
  未记录判定：
    A. pm2 事件：当日台账正文（去掉 "[时间 Who]" 头）不含 pm2|重启|restart|Daemon|Stopping|adminserver|shorekeeper|server
    B. web 日志：当日台账未提及文件名词干（如 web26）或 web\d+
  输出：<OutDir>\<date>.md、<OutDir>\latest.md（覆盖）、<OutDir>\latest.flag（仅当存在未记录事件，1 行；否则删除）、
        <OutDir>\runs.log（每次运行 1 行）、<OutDir>\task_registration.txt（-RegisterTask 时）。
  计划任务 SK-Ops-DailyReconcile：每天 23:50
        powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File D:\VCP\ops\daily_reconcile.ps1
  注册 / 重新注册：powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\daily_reconcile.ps1 -RegisterTask
.NOTES
  本文件必须保持 UTF-8 **with BOM**：PS 5.1 把无 BOM 脚本按 ANSI(CP936) 解码，中文字面量会损坏（启动自检会拦截）。
  Keep this file UTF-8 WITH BOM (PowerShell 5.1 mis-decodes BOM-less scripts as CP936).
  对所有数据源只读；绝不写 D:\VCP\修改记录册.txt；报告中的 token=/Bearer 等机密一律脱敏。
#>
[CmdletBinding()]
param(
    [string]$Date = (Get-Date -Format 'yyyy-MM-dd'),
    [string]$OutDir = 'D:\VCP\ops\reconcile',
    [string]$Pm2Log = (Join-Path $env:USERPROFILE '.pm2\pm2.log'),
    [string]$DshDir = 'D:\VCP\DSH',
    [string]$WatchdogLog = 'D:\VCP\dsh_watchdog.log',
    [string]$Ledger = ('D:\VCP\' + (-join ([char[]](0x4FEE, 0x6539, 0x8BB0, 0x5F55, 0x518C))) + '.txt'),
    [switch]$RegisterTask,
    [switch]$Quiet
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# --- 编码自检：BOM 被去掉时 PS 5.1 会把中文字面量解码错，宁可明确失败也不产出乱码报告 ---
if ([int][char]'日' -ne 0x65E5) { throw 'daily_reconcile.ps1: encoding broken - save this file as UTF-8 WITH BOM (PS 5.1 read it as ANSI/CP936).' }

$TaskName = 'SK-Ops-DailyReconcile'
$TaskArgs = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File D:\VCP\ops\daily_reconcile.ps1'
$ManualRegister = "schtasks /create /tn $TaskName /sc daily /st 23:50 /tr `"powershell.exe $TaskArgs`" /f"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$redOpen = '<span style="color:red">'; $redClose = '</span>'

# ---------------------------------------------------------------- helpers
function Protect-Secrets([string]$s) {
    if ($null -eq $s) { return '' }
    $s = $s -replace '(?i)token=[^&\s"''<>]+', 'token=<REDACTED>'
    $s = $s -replace '(?i)Bearer\s+[A-Za-z0-9._~+/=-]{8,}', 'Bearer <REDACTED>'
    $s = $s -replace '\bsk-[A-Za-z0-9_-]{8,}', 'sk-<REDACTED>'
    $s = $s -replace '(?i)((?:password|passwd|secret|api[_-]?key|authorization)\s*["'']?\s*[:=]\s*["'']?)[^\s"'',;]+', '$1<REDACTED>'
    return $s
}
function Read-TextLines([string]$path) {
    # FileShare.ReadWrite|Delete：pm2 / dsh web 正在写的日志（pm2.log、web*_out.txt）用 ReadAllBytes 会共享冲突
    $fs = [System.IO.FileStream]::new($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
    try {
        $bytes = [byte[]]::new([int]$fs.Length); $off = 0
        while ($off -lt $bytes.Length) { $n = $fs.Read($bytes, $off, $bytes.Length - $off); if ($n -le 0) { break }; $off += $n }
    } finally { $fs.Close() }
    try { $text = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes) }
    catch { $text = [System.Text.Encoding]::GetEncoding(936).GetString($bytes) }   # CP936 fallback（旧版 GBK 日志）
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    return [regex]::Split($text, '\r?\n')
}
function Trunc([string]$s, [int]$n) {
    if ($null -eq $s) { return '' }
    if ($s.Length -le $n) { return $s }
    return $s.Substring(0, $n) + '...'
}
function Md-Cell([string]$s) {
    if ($null -eq $s) { return '' }
    return ((Protect-Secrets $s) -replace '[\r\n]+', ' ' -replace '\|', '\|')
}
function Read-Preview([string]$path, [int]$maxLines) {
    try {
        $ls = @(Read-TextLines $path | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -First $maxLines | ForEach-Object { Trunc (Md-Cell $_) 120 })
        return ($ls -join '<br>')
    } catch { return '(preview failed: ' + $_.Exception.Message + ')' }
}

# ---------------------------------------------------------------- date
$Date = ($Date -replace '[./]', '-').Trim()
$parsed = [datetime]::MinValue
if (-not [datetime]::TryParseExact($Date, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
    throw "Invalid -Date '$Date' (expected yyyy-MM-dd)."
}
$generatedAt = Get-Date
$generatedText = $generatedAt.ToString('yyyy-MM-dd HH:mm:ss')
$issues = [System.Collections.Generic.List[string]]::new()

# ---------------------------------------------------------------- register scheduled task (optional)
$taskInfo = $null
if ($RegisterTask) {
    try {
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $TaskArgs
        $trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::ParseExact('23:50', 'HH:mm', [System.Globalization.CultureInfo]::InvariantCulture))
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        $principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'SK-Ops: daily reconcile report (D:\VCP\ops\daily_reconcile.ps1) at 23:50' -Force | Out-Null
        $taskInfo = "OK   $TaskName registered for $me (LogonType Interactive, RunLevel Limited), daily 23:50, action: powershell.exe $TaskArgs"
    } catch {
        $taskInfo = "FAIL could not register $TaskName : $($_.Exception.Message) | manual command: $ManualRegister"
        $issues.Add("task registration failed: $($_.Exception.Message) (manual: $ManualRegister)")
    }
}

# ---------------------------------------------------------------- D. ledger (read-only)
$ledgerLines = @(); $ledgerBodies = @()
if (Test-Path -LiteralPath $Ledger) {
    try {
        $all = @(Read-TextLines $Ledger)
        $ledgerLines = @($all | Where-Object { $_.StartsWith('[' + $Date) })
        $ledgerBodies = @($ledgerLines | ForEach-Object { $_ -replace '^\[[^\]]*\]\s*', '' })   # 去掉 "[时间 Who]" 头：作者名不算关键词命中
    } catch { $issues.Add("ledger read failed: $Ledger : $($_.Exception.Message)") }
} else { $issues.Add("ledger missing: $Ledger") }
function Find-LedgerMatches([string]$pattern) {
    $found = @()
    for ($i = 0; $i -lt $ledgerBodies.Count; $i++) {
        $m = [regex]::Match($ledgerBodies[$i], $pattern)
        if ($m.Success) { $found += [pscustomobject]@{ Index = ($i + 1); Keyword = $m.Value; Line = $ledgerLines[$i] } }
    }
    return ,$found
}
function Format-Matches($mts) {   # "L#2「重启」，L#4「restart」"
    return ((@($mts) | Select-Object -First 3 | ForEach-Object { "L#$($_.Index)「$($_.Keyword)」" }) -join '，')
}

# ---------------------------------------------------------------- A. pm2 events
$Pm2EventRx = 'New PM2 Daemon|Stopping app|exited|SIGINT| errored '
$LedgerKwRx = '(?i)pm2|重启|restart|Daemon|Stopping|adminserver|shorekeeper|server'
$pm2Events = @()
if (Test-Path -LiteralPath $Pm2Log) {
    try {
        $pm2Events = @(Read-TextLines $Pm2Log | Where-Object { $_.StartsWith($Date + 'T') -and $_ -match $Pm2EventRx } | ForEach-Object {
            $t = ''
            if ($_ -match ('^' + $Date + 'T(\d{2}:\d{2}:\d{2})')) { $t = $matches[1] }
            $txt = $_ -replace '^\S+\s*:\s*', '' -replace '^PM2 log:\s*', ''
            $app = ''
            if ($txt -match 'Stopping app:([^\s]+)') { $app = $matches[1] }
            elseif ($txt -match 'App \[([^\]:]+)') { $app = $matches[1] }
            elseif ($txt -match 'New PM2 Daemon') { $app = '(daemon)' }
            $mt = Find-LedgerMatches $LedgerKwRx
            [pscustomobject]@{ Time = $t; App = $app; Text = $txt; Recorded = ($mt.Count -gt 0); Match = $mt }
        })
    } catch { $issues.Add("pm2.log read failed: $Pm2Log : $($_.Exception.Message)") }
} else { $issues.Add("pm2.log missing: $Pm2Log") }

# ---------------------------------------------------------------- B. DSH web logs + home\logs (by mtime)
$WebRefRx = '(?i)web\d+'
$webFiles = @()
if (Test-Path -LiteralPath $DshDir) {
    try {
        $d0 = [datetime]::ParseExact($Date, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture); $d1 = $d0.AddDays(1)
        $cands = @(Get-ChildItem -LiteralPath $DshDir -File | Where-Object { $_.Name -match '^web.*_(out|err)\.txt$' })
        $hl = Join-Path $DshDir 'home\logs'
        if (Test-Path -LiteralPath $hl) { $cands += @(Get-ChildItem -LiteralPath $hl -File -Recurse) }
        $webFiles = @($cands | Where-Object { $_.LastWriteTime -ge $d0 -and $_.LastWriteTime -lt $d1 } | Sort-Object LastWriteTime | ForEach-Object {
            $isWeb = ($_.Name -match '^web.*_(out|err)\.txt$')
            $stem = $_.Name -replace '_(out|err)\.txt$', ''
            $exact = @(); $recorded = @()
            if ($isWeb) {
                $exact = Find-LedgerMatches ('(?i)' + [regex]::Escape($stem))
                if ($exact.Count -gt 0) { $recorded = $exact } else { $recorded = Find-LedgerMatches ($WebRefRx + '|' + [regex]::Escape($_.Name)) }
            }
            [pscustomobject]@{
                Name = $_.Name; Rel = $_.FullName.Substring($DshDir.Length + 1); Path = $_.FullName; Size = $_.Length
                MTime = $_.LastWriteTime.ToString('HH:mm:ss'); IsWeb = $isWeb; IsErr = ($_.Name -match '_err\.txt$')
                Recorded = ($recorded.Count -gt 0); Match = $recorded; Exact = ($exact.Count -gt 0)
                Preview = $(if ($_.Length -gt 0) { Read-Preview $_.FullName 2 } else { '' })
            }
        })
    } catch { $issues.Add("DSH log scan failed: $($_.Exception.Message)") }
} else { $issues.Add("DSH dir missing: $DshDir") }

# ---------------------------------------------------------------- C. watchdog log keyword counts
$WdKeywords = @('GONE', 'LISTENER_DEAD', 'HTTP_DEAD', 'BACK', 'PENDING_EXPIRED', 'QUEUED_FAIL', 'HANDOVER')
$WdDetailRx = '(?<![A-Z_])(GONE|LISTENER_DEAD|HTTP_DEAD|BACK|HANDOVER)(?![A-Z_])'
$wdCounts = [ordered]@{}; $wdTypes = [ordered]@{}; $wdLines = @()
if (Test-Path -LiteralPath $WatchdogLog) {
    try {
        $wdLines = @(Read-TextLines $WatchdogLog | Where-Object { $_.StartsWith('[' + $Date + ' ') })
        foreach ($k in $WdKeywords) { $wdCounts[$k] = @($wdLines | Where-Object { $_ -match ('(?<![A-Z_])' + $k + '(?![A-Z_])') }).Count }
        foreach ($l in $wdLines) {
            if ($l -match '^\[[^\]]*\]\s*([A-Z][A-Z_]+):') {
                $k = $matches[1]
                if (-not $wdTypes.Contains($k)) { $wdTypes[$k] = 0 }
                $wdTypes[$k] = $wdTypes[$k] + 1
            }
        }
    } catch { $issues.Add("watchdog log read failed: $WatchdogLog : $($_.Exception.Message)") }
} else { $issues.Add("watchdog log missing: $WatchdogLog") }

# ---------------------------------------------------------------- verdict
$nPm2 = @($pm2Events).Count
$nPm2U = @($pm2Events | Where-Object { -not $_.Recorded }).Count
$nWeb = @($webFiles | Where-Object { $_.IsWeb }).Count
$nWebU = @($webFiles | Where-Object { $_.IsWeb -and -not $_.Recorded }).Count
$nHome = @($webFiles | Where-Object { -not $_.IsWeb }).Count
$nUnrec = $nPm2U + $nWebU
$flagText = "UNRECORDED date=$Date total=$nUnrec pm2=$nPm2U web=$nWebU generated=$generatedText"

# ---------------------------------------------------------------- build report
$L = [System.Collections.Generic.List[string]]::new()
$L.Add("# DSH/VCP 每日对账 $Date")
$L.Add('')
$L.Add("- 生成时间：$generatedText（UTC$($generatedAt.ToString('zzz'))）  主机：$env:COMPUTERNAME  用户：$env:USERNAME  脚本：PS $($PSVersionTable.PSVersion)")
if ($nUnrec -gt 0) { $L.Add("- **结论：未记录事件 $nUnrec 条（pm2 $nPm2U / web $nWebU）→ 已写 latest.flag**") }
else { $L.Add("- 结论：未记录事件 0 条（pm2 0 / web 0）→ latest.flag 不保留（已删除）") }
$L.Add('')
$L.Add('## 摘要')
$L.Add('')
$L.Add('| 来源 | 当日条目 | 未记录 |')
$L.Add('|---|---|---|')
$L.Add("| A. pm2.log 事件（`"$Pm2EventRx`"） | $nPm2 | $nPm2U |")
$L.Add("| B. DSH web*_out/err.txt（当日 mtime） | $nWeb | $nWebU |")
$L.Add("| B'. DSH\home\logs\*（当日 mtime，仅列出） | $nHome | - |")
$L.Add("| C. dsh_watchdog.log（当日行） | $($wdLines.Count) | - |")
$L.Add("| D. 修改记录册（`"[$Date`" 开头的行） | $($ledgerLines.Count) | - |")
$L.Add('')

$L.Add("## A. pm2 事件（``$Pm2Log``）")
$L.Add('')
$L.Add('判定：当日台账**正文**（去掉 `[时间 Who]` 头）含 `pm2|重启|restart|Daemon|Stopping|adminserver|shorekeeper|server` 即视为已记录；匹配行号 L# 指向 D 节。')
$L.Add('')
$L.Add('| 时间 | 应用 | 事件 | 台账匹配 |')
$L.Add('|---|---|---|---|')
if ($nPm2 -eq 0) { $L.Add('| - | - | （当日无匹配事件） | - |') }
foreach ($e in $pm2Events) {
    if ($e.Recorded) { $hit = '✓ 已记录 ' + (Format-Matches $e.Match) + '：' + (Trunc (Md-Cell $e.Match[0].Line) 90) } else { $hit = "$redOpen**✗ 未记录**$redClose" }
    $L.Add('| ' + $e.Time + ' | ' + (Md-Cell $e.App) + ' | ' + (Md-Cell $e.Text) + ' | ' + $hit + ' |')
}
$L.Add('')

$L.Add("## B. DSH 日志文件（``$DshDir``，按当日 mtime；err>0 字节标红）")
$L.Add('')
$L.Add('判定：台账提及文件名词干（如 `web26`，"精确"）或 `web\d+`（"弱匹配"）即视为已记录；home\logs 只列出不判定。')
$L.Add('')
$L.Add('| 文件 | 大小(B) | mtime | 台账匹配 | 预览（脱敏） |')
$L.Add('|---|---|---|---|---|')
if (@($webFiles).Count -eq 0) { $L.Add('| - | - | - | - | （当日无文件） |')
}
foreach ($f in $webFiles) {
    $name = Md-Cell $f.Rel
    if ($f.IsErr -and $f.Size -gt 0) { $name = "$redOpen**$name 🔴**$redClose" }
    $hit = '-'
    if ($f.IsWeb) {
        if ($f.Recorded) { $kind = $(if ($f.Exact) { '精确' } else { '弱匹配' }); $hit = '✓ ' + $kind + ' ' + (Format-Matches $f.Match) }
        else { $hit = "$redOpen**✗ 未记录**$redClose" }
    }
    $L.Add('| ' + $name + ' | ' + $f.Size + ' | ' + $f.MTime + ' | ' + $hit + ' | ' + (Md-Cell $f.Preview) + ' |')
}
$L.Add('')

$L.Add("## C. dsh_watchdog.log 当日关键字计数（``$WatchdogLog``，UTF-8/CP936 回退）")
$L.Add('')
$L.Add('| 关键字 | 行数 |')
$L.Add('|---|---|')
foreach ($k in $WdKeywords) { $L.Add('| ' + $k + ' | ' + $wdCounts[$k] + ' |') }
$types = @($wdTypes.Keys | ForEach-Object { "$_=$($wdTypes[$_])" })
$L.Add('')
$L.Add('行类型分布（时间戳后的第一个大写词）：' + $(if ($types.Count -gt 0) { $types -join '，' } else { '（无）' }))
$L.Add('')
$L.Add('状态变化明细（GONE/LISTENER_DEAD/HTTP_DEAD/BACK/HANDOVER，最多 30 行，截断 200 字，脱敏）：')
$L.Add('')
$detail = @($wdLines | Where-Object { $_ -match $WdDetailRx } | Select-Object -First 30)
if ($detail.Count -eq 0) { $L.Add('（当日无）') } else { foreach ($d in $detail) { $L.Add('- `' + (Trunc (Md-Cell $d) 200) + '`') } }
$L.Add('')
$L.Add('PENDING_EXPIRED / QUEUED_FAIL 样例（各最多 3 行，截断 120 字）：')
$L.Add('')
foreach ($k in @('PENDING_EXPIRED', 'QUEUED_FAIL')) {
    $sm = @($wdLines | Where-Object { $_ -match ('^\[[^\]]*\]\s*' + $k + ':') } | Select-Object -First 3)
    if ($sm.Count -eq 0) { $L.Add("- $k：（无）") } else { foreach ($d in $sm) { $L.Add("- $k：``$(Trunc (Md-Cell $d) 120)``") } }
}
$L.Add('')

$L.Add("## D. 修改记录册 当日条目（``$Ledger``，``[$Date`` 开头）")
$L.Add('')
if ($ledgerLines.Count -eq 0) { $L.Add('（当日无条目）') }
else { $L.Add("共 $($ledgerLines.Count) 条（截断 300 字，脱敏）："); $L.Add(''); $i = 0; foreach ($ln in $ledgerLines) { $i++; $L.Add('- L#' + $i + ' ' + (Trunc (Md-Cell $ln) 300)) } }
$L.Add('')

$L.Add("## 未记录事件清单（$nUnrec 条）")
$L.Add('')
if ($nUnrec -eq 0) { $L.Add('（无）') }
else {
    foreach ($e in @($pm2Events | Where-Object { -not $_.Recorded })) { $L.Add('- pm2 ' + $e.Time + ' ' + (Md-Cell $e.Text)) }
    foreach ($f in @($webFiles | Where-Object { $_.IsWeb -and -not $_.Recorded })) { $L.Add('- web ' + $f.Rel + ' (' + $f.Size + ' B, ' + $f.MTime + ')') }
    $L.Add('')
    $L.Add("→ 补记命令（DryRun 预览，去掉 -DryRun 才真正写入）：powershell -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\ledger_append.ps1 -Who <Who> -Message `"<事件摘要>`" -Tag reconcile -DryRun")
}
$L.Add('')
$L.Add('## 运行状态 / 异常')
$L.Add('')
if ($null -ne $taskInfo) { $L.Add('- 计划任务：' + $taskInfo); $L.Add('') }
if ($issues.Count -eq 0) { $L.Add('- 全部数据源读取正常。') } else { foreach ($i in $issues) { $L.Add('- ' + (Md-Cell $i)) } }
$L.Add('- latest.flag：' + $(if ($nUnrec -gt 0) { '已写入 → `' + $flagText + '`' } else { '未写（已删除）' }))
$L.Add('')

# ---------------------------------------------------------------- write outputs
try {
    if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $dayPath = Join-Path $OutDir ($Date + '.md'); $latestPath = Join-Path $OutDir 'latest.md'; $flagPath = Join-Path $OutDir 'latest.flag'
    [System.IO.File]::WriteAllLines($dayPath, $L, $utf8NoBom)
    [System.IO.File]::WriteAllLines($latestPath, $L, $utf8NoBom)
    if ($nUnrec -gt 0) { [System.IO.File]::WriteAllText($flagPath, $flagText + [Environment]::NewLine, $utf8NoBom) }
    elseif (Test-Path -LiteralPath $flagPath) { Remove-Item -LiteralPath $flagPath -Force }
    if ($null -ne $taskInfo) { [System.IO.File]::WriteAllText((Join-Path $OutDir 'task_registration.txt'), $taskInfo + [Environment]::NewLine + 'manual: ' + $ManualRegister + [Environment]::NewLine, $utf8NoBom) }
    [System.IO.File]::AppendAllText((Join-Path $OutDir 'runs.log'), "$generatedText date=$Date unrecorded=$nUnrec (pm2=$nPm2U web=$nWebU) lines=$($L.Count)" + [Environment]::NewLine, $utf8NoBom)
} catch {
    Write-Host "daily_reconcile.ps1: FAILED to write report: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------- console
if (-not $Quiet) {
    foreach ($ln in $L) {
        if ($ln.Contains($redOpen)) { Write-Host ($ln -replace '</?span[^>]*>', '') -ForegroundColor Red } else { Write-Host $ln }
    }
    Write-Host ''
    Write-Host "report : $dayPath"
    Write-Host "latest : $latestPath"
    if ($nUnrec -gt 0) { Write-Host "flag   : $flagPath  [$flagText]" } else { Write-Host 'flag   : (none, no unrecorded events)' }
    if ($issues.Count -gt 0) { Write-Host "issues : $($issues.Count) (see report)" -ForegroundColor Yellow }
}
if ($issues.Count -gt 0) { exit 2 }
exit 0
