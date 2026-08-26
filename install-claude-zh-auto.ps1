[CmdletBinding()]
param(
  [switch]$Uninstall,
  [switch]$StartNow
)

$ErrorActionPreference = 'Stop'
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunName = 'Claude'
$Monitor = Join-Path $PSScriptRoot 'claude-zh-monitor.ps1'
$StateDir = Join-Path $env:LOCALAPPDATA 'claude-zh-update'
$BackupFile = Join-Path $StateDir 'startup-backup.json'

if (-not (Test-Path -LiteralPath $Monitor)) {
  throw "找不到监视器：$Monitor"
}

New-Item -ItemType Directory -Path $StateDir -Force | Out-Null

if ($Uninstall) {
  if (Test-Path -LiteralPath $BackupFile) {
    $backup = Get-Content -LiteralPath $BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($backup.Exists) {
      Set-ItemProperty -Path $RunKey -Name $RunName -Value ([string]$backup.Value)
      Write-Host "已恢复原 Claude 启动项：$($backup.Value)" -ForegroundColor Green
    } else {
      Remove-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
      Write-Host '已移除汉化自动启动项。' -ForegroundColor Green
    }
    Remove-Item -LiteralPath $BackupFile -Force
  } else {
    Remove-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
    Write-Host '已移除 Claude 启动项（未找到备份）。' -ForegroundColor Yellow
  }
  exit 0
}

$current = Get-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
if (-not (Test-Path -LiteralPath $BackupFile)) {
  $backup = [ordered]@{
    Exists = $null -ne $current
    Value = if ($null -ne $current) { [string]$current.$RunName } else { '' }
  }
  $backup | ConvertTo-Json | Set-Content -LiteralPath $BackupFile -Encoding UTF8
}

$monitorCommand = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Monitor + '" -LaunchAtLogin'
Set-ItemProperty -Path $RunKey -Name $RunName -Value $monitorCommand
Write-Host '已安装 Claude 更新后自动汉化。' -ForegroundColor Green
Write-Host "启动项：$monitorCommand" -ForegroundColor DarkGray
Write-Host '更新后会弹出命令行，完成汉化并校验后才启动 Claude。' -ForegroundColor Cyan

if ($StartNow) {
  Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @(
    '-NoProfile',
    '-ExecutionPolicy', 'Bypass',
    '-File', $Monitor,
    '-LaunchAtLogin'
  )
  Write-Host '监视器已启动。' -ForegroundColor Green
}
