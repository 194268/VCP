param(
  [Parameter(Mandatory = $true)][string]$LocalFile,
  [Parameter(Mandatory = $true)][string]$RemotePath
)
$ErrorActionPreference = 'Stop'
$content = Get-Content -Raw -Encoding UTF8 -LiteralPath $LocalFile
if ($null -eq $content) { $content = '' }
$b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($content))
$cmd = "printf '%s' '$b64' | base64 -d > '$RemotePath' && echo PUSH_OK && wc -c '$RemotePath' && md5sum '$RemotePath'"
& (Join-Path $PSScriptRoot 'kali_run.ps1') -Command $cmd -Timeout 60
