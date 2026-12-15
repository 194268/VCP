#requires -Version 5.1
<#
.SYNOPSIS
    Append one timestamped entry to the VCP change ledger.

.DESCRIPTION
    Ledger        : D:\VCP\<change-record>.txt  (UTF-8 with BOM). The Chinese file name is built from
                    code points below on purpose: this script is kept ASCII-only because Windows
                    PowerShell 5.1 parses BOM-less scripts with the ANSI code page (CP936 here).
    Entry format  : [yyyy-MM-dd HH:mm:ss <Who>] <Message>            (no Tag)
                    [yyyy-MM-dd HH:mm:ss <Who> #<Tag>] <Message>     (with Tag)
    Rules
      - The timestamp is ALWAYS the real local time taken inside this script (Get-Date).
        Callers cannot supply or override it.
      - Newlines inside -Message (CRLF / LF / CR / U+2028 / U+2029) are folded into " / ".
      - Line ending: the kind of the LAST terminator already present in the ledger is reused
        (CRLF or LF; CRLF when the file is empty). If the file does not end with a terminator,
        one is emitted first so the new entry never glues onto the previous one.
      - Before writing, the last 64 KB of the ledger are copied (raw bytes) to
        D:\VCP\ops\ledger_tail.bak.
      - Written with [System.IO.File]::AppendAllText + [System.Text.UTF8Encoding]::new($false),
        so the existing BOM is never duplicated.
      - -DryRun prints the line that WOULD be written and touches nothing (no backup, no append).
      - Stdout carries exactly the appended line; diagnostics go to stderr.
    Sanitising: "]" and line breaks are stripped from -Who / -Tag so they cannot break the
    "[time Who #Tag]" header that other tools (daily_reconcile.ps1) parse.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File D:\VCP\ops\ledger_append.ps1 `
        -Who "DSHaudit" -Message "fixed X" -Tag fix -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Who,

    [Parameter(Position = 1)]
    [string]$Message,

    [Parameter(Position = 2)]
    [string]$Tag,

    [switch]$DryRun
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- paths -------------------------------
# "<change-record>" = U+4FEE U+6539 U+8BB0 U+5F55 U+518C   (ASCII-only script, see .DESCRIPTION)
$LedgerName = (-join ([char[]](0x4FEE, 0x6539, 0x8BB0, 0x5F55, 0x518C))) + '.txt'
$LedgerPath = Join-Path -Path 'D:\VCP' -ChildPath $LedgerName
$BackupPath = 'D:\VCP\ops\ledger_tail.bak'
$TailBytes  = 64KB

function Write-Diag {
    param([string]$Text)
    [Console]::Error.WriteLine($Text)
}

function Get-TailEol {
    # Returns the line ending of the LAST terminator in the file and whether the file ends with one.
    param([string]$Path)
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $len = $fs.Length
        if ($len -eq 0) { return [pscustomobject]@{ Eol = "`r`n"; Terminated = $true } }
        $win = [int][Math]::Min([int64]65536, $len)
        $buf = New-Object byte[] $win
        [void]$fs.Seek($len - $win, [System.IO.SeekOrigin]::Begin)
        $got = 0
        while ($got -lt $win) {
            $r = $fs.Read($buf, $got, $win - $got)
            if ($r -le 0) { break }
            $got += $r
        }
        $terminated = ($buf[$got - 1] -eq 10)
        $eol = "`r`n"   # default: no LF inside the last 64 KB (one huge line) -> Windows convention
        for ($i = $got - 1; $i -ge 0; $i--) {
            if ($buf[$i] -ne 10) { continue }
            if ($i -eq 0) {
                # LF is the first byte of the window; the CR (if any) sits just before it
                if ($len - $win -gt 0) {
                    [void]$fs.Seek($len - $win - 1, [System.IO.SeekOrigin]::Begin)
                    $eol = if ($fs.ReadByte() -eq 13) { "`r`n" } else { "`n" }
                }
            }
            else {
                $eol = if ($buf[$i - 1] -eq 13) { "`r`n" } else { "`n" }
            }
            break
        }
        return [pscustomobject]@{ Eol = $eol; Terminated = $terminated }
    }
    finally { $fs.Dispose() }
}

function Backup-Tail {
    # Raw-byte copy of the last $Bytes bytes of $Path to $Dest (whole file when it is smaller).
    # The start is aligned forward to the next UTF-8 lead byte so the .bak opens cleanly in editors.
    param([string]$Path, [string]$Dest, [int]$Bytes)
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $len   = $fs.Length
        $n     = [int][Math]::Min([int64]$Bytes, $len)
        $start = $len - $n
        [void]$fs.Seek($start, [System.IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] $n
        $got = 0
        while ($got -lt $n) {
            $r = $fs.Read($buf, $got, $n - $got)
            if ($r -le 0) { break }
            $got += $r
        }
        $off = 0
        if ($start -gt 0) {
            while ($off -lt $got -and ($buf[$off] -band 0xC0) -eq 0x80) { $off++ }
        }
        $count = $got - $off
        $out  = New-Object byte[] $count
        if ($count -gt 0) { [Array]::Copy($buf, $off, $out, 0, $count) }
        [System.IO.File]::WriteAllBytes($Dest, $out)
        return $count
    }
    finally { $fs.Dispose() }
}

# ---------------------------------------------------------------- input ---------------------------------
if ([string]::IsNullOrWhiteSpace($Who))    { throw '-Who is required (e.g. "DSHaudit").' }
if ([string]::IsNullOrWhiteSpace($Message)) { throw '-Message is required.' }

# header parts must not carry "]" or line breaks (they would break the "[time Who #Tag]" layout)
$WhoClean = ($Who -replace '[\]\r\n\u2028\u2029]+', '').Trim()
if ($WhoClean.Length -eq 0) { throw '-Who became empty after removing "]" / line breaks.' }

$TagClean = $null
if (-not [string]::IsNullOrWhiteSpace($Tag)) {
    $TagClean = (($Tag -replace '[\]\[\r\n\u2028\u2029]+', '').Trim()).TrimStart('#').Trim()
    if ($TagClean.Length -eq 0) { $TagClean = $null }
}

# fold every kind of line break in the message into " / "
$parts = @($Message -split '[\r\n\u2028\u2029]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
if ($parts.Count -eq 0) { throw '-Message is empty after folding line breaks.' }
$MsgClean = $parts -join ' / '

# the ONLY source of the timestamp: real local time, taken here, right before writing
$Stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

$Header = if ($null -ne $TagClean) { "[$Stamp $WhoClean #$TagClean]" } else { "[$Stamp $WhoClean]" }
$Line   = "$Header $MsgClean"

# ---------------------------------------------------------------- pre-flight ---------------------------
if (-not (Test-Path -LiteralPath $LedgerPath -PathType Leaf)) {
    throw "Ledger not found: $LedgerPath (refusing to create a new one)."
}
$info = Get-TailEol -Path $LedgerPath
$eolName = if ($info.Eol -eq "`r`n") { 'CRLF' } else { 'LF' }
$prefix  = if ($info.Terminated) { '' } else { $info.Eol }   # never glue onto an unterminated last line

if ($DryRun) {
    Write-Output $Line
    Write-Diag "[DryRun] not written. Ledger : $LedgerPath"
    Write-Diag "[DryRun] not written. LineEnd: $eolName (reused from last terminator); file ends with terminator: $($info.Terminated)"
    Write-Diag "[DryRun] not written. Backup : $BackupPath (last $TailBytes bytes, skipped)"
    return
}

# ---------------------------------------------------------------- backup, then write --------------------
$bakDir = Split-Path -Parent $BackupPath
if (-not (Test-Path -LiteralPath $bakDir -PathType Container)) {
    [void](New-Item -ItemType Directory -Path $bakDir -Force)
}
$bakCount = Backup-Tail -Path $LedgerPath -Dest $BackupPath -Bytes $TailBytes

$enc = [System.Text.UTF8Encoding]::new($false)          # no BOM: the ledger already has one
[System.IO.File]::AppendAllText($LedgerPath, ($prefix + $Line + $info.Eol), $enc)

Write-Diag "[ledger_append] appended to $LedgerPath (line ending $eolName); backup $bakCount bytes -> $BackupPath"
Write-Output $Line
