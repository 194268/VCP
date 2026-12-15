param(
  [Parameter(Mandatory = $true)][string]$Command,
  [int]$Timeout = 110
)
$ErrorActionPreference = 'Stop'
$body = @{ command = $Command; timeout = $Timeout } | ConvertTo-Json -Depth 3
$bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
try {
  $r = Invoke-RestMethod -Uri 'http://192.168.233.129:8501/api/shell' -Method Post -Body $bytes -ContentType 'application/json; charset=utf-8' -TimeoutSec ($Timeout + 30)
} catch {
  Write-Output ("### API-ERROR: " + $_.Exception.Message)
  exit 2
}
if ($null -eq $r) { Write-Output '### API-ERROR: empty response'; exit 2 }
$so = ''
if ($null -ne $r.stdout) { $so = [string]$r.stdout }
$se = ''
if ($null -ne $r.stderr) { $se = [string]$r.stderr }
$ec = if ($null -ne $r.exit_code) { $r.exit_code } else { 'null' }
Write-Output ("### exit_code=" + $ec)
Write-Output '### stdout<<<'
Write-Output $so
Write-Output '### stdout>>>'
Write-Output '### stderr<<<'
Write-Output $se
Write-Output '### stderr>>>'
