[CmdletBinding()]
param(
  [switch]$LaunchAtLogin,
  [ValidateRange(2, 30)]
  [int]$PollSeconds = 3
)

$ErrorActionPreference = 'Continue'
$ClaudeRoot = Join-Path $env:LOCALAPPDATA 'AnthropicClaude'
$Updater = Join-Path $PSScriptRoot 'claude-zh-update.ps1'
$LogFile = Join-Path $env:LOCALAPPDATA 'claude-zh-update\monitor.log'
$MutexName = 'Local\ClaudeZhCnAutoMonitor'

function Write-MonitorLog([string]$Message) {
  try {
    New-Item -ItemType Directory -Path (Split-Path $LogFile) -Force | Out-Null
    Add-Content -LiteralPath $LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
  } catch {}
}

function Get-AppDirectories {
  @(Get-ChildItem -LiteralPath $ClaudeRoot -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
    Where-Object {
      try { [void][version]($_.Name -replace '^app-', ''); $true } catch { $false }
    } |
    Sort-Object -Property @{ Expression = {
      try { [version]($_.Name -replace '^app-', '') } catch { [version]'0.0.0' }
    } } -Descending)
}

function Get-LatestApp {
  $dirs = @(Get-AppDirectories)
  if ($dirs.Count -eq 0) { return $null }
  $dirs[0]
}

function Test-LocaleWhitelist([string]$Text) {
  $arrayPattern = '\[(?:"(?:\\.|[^"\\])*"(?:\s*,\s*)?)+\]'
  foreach ($match in [regex]::Matches($Text, $arrayPattern)) {
    try {
      $locales = @($match.Value | ConvertFrom-Json)
      if ($locales -contains 'en-US' -and $locales -contains 'zh-CN') { return $true }
    } catch {}
  }
  $false
}

function Test-Patched($AppDir) {
  $zh = Join-Path $AppDir 'resources\ion-dist\i18n\zh-CN.json'
  if (-not (Test-Path -LiteralPath $zh)) { return $false }

  $assets = Join-Path $AppDir 'resources\ion-dist\assets'
  $candidates = @(Get-ChildItem -LiteralPath $assets -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'index-*.js' -or $_.Name -like 'shared-*.js' })
  foreach ($file in $candidates) {
    try {
      if (Test-LocaleWhitelist ([IO.File]::ReadAllText($file.FullName))) { return $true }
    } catch {}
  }
  $false
}

function Get-DesktopClaudeProcesses {
  $rootPrefix = ([IO.Path]::GetFullPath($ClaudeRoot)).TrimEnd('\') + '\'
  @(Get-Process -Name claude -ErrorAction SilentlyContinue | Where-Object {
    try {
      $path = $_.Path
      $path -and $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)
    } catch { $false }
  })
}

function Start-ClaudeDesktop {
  $exe = Join-Path $ClaudeRoot 'claude.exe'
  if (-not (Test-Path -LiteralPath $exe)) {
    Write-MonitorLog "cannot start Claude: $exe not found"
    return $false
  }
  try {
    Start-Process -FilePath $exe -ArgumentList '--startup'
    Write-MonitorLog 'Claude Desktop started after localization'
    return $true
  } catch {
    Write-MonitorLog "cannot start Claude: $($_.Exception.Message)"
    return $false
  }
}

function Show-PatchFailure([string]$Version, [int]$ExitCode) {
  $command = "Write-Host '[X] Claude 汉化未完成：版本 $Version，退出码 $ExitCode' -ForegroundColor Red; Write-Host '请查看：$LogFile' -ForegroundColor Yellow; Write-Host ''; Read-Host '按 Enter 关闭此窗口'"
  try {
    Start-Process -FilePath 'powershell.exe' -WindowStyle Normal -ArgumentList @('-NoProfile', '-NoExit', '-Command', $command) | Out-Null
  } catch {
    Write-MonitorLog "cannot show failure window: $($_.Exception.Message)"
  }
}

function Invoke-VisiblePatch([string]$Version) {
  Write-MonitorLog "unpatched version detected: $Version"
  try {
    $process = Start-Process -FilePath 'powershell.exe' -WindowStyle Normal -Wait -PassThru -ArgumentList @(
      '-NoProfile',
      '-ExecutionPolicy', 'Bypass',
      '-File', $Updater,
      '-NoRestart',
      '-KeepOpenSeconds', '5'
    )
    $code = [int]$process.ExitCode
  } catch {
    Write-MonitorLog "patch process could not start: $($_.Exception.Message)"
    Show-PatchFailure $Version -1
    return $false
  }

  if ($code -eq 0) {
    Write-MonitorLog "localization succeeded: $Version"
    return $true
  }

  Write-MonitorLog "localization failed: $Version (exit $code)"
  Show-PatchFailure $Version $code
  $false
}

$mutex = New-Object System.Threading.Mutex($false, $MutexName)
try {
  if (-not $mutex.WaitOne(0)) { exit 0 }
} catch [Threading.AbandonedMutexException] {}

try {
  if (-not (Test-Path -LiteralPath $Updater)) {
    Write-MonitorLog "updater not found: $Updater"
    exit 1
  }

  $launchPending = $LaunchAtLogin.IsPresent
  $retryAfter = [datetime]::MinValue
  Write-MonitorLog "monitor started (launchAtLogin=$launchPending)"

  while ($true) {
    $app = Get-LatestApp
    if ($null -ne $app) {
      $version = $app.Name -replace '^app-', ''
      $patched = Test-Patched $app.FullName
      $processes = @(Get-DesktopClaudeProcesses)

      if (-not $patched -and (Get-Date) -ge $retryAfter) {
        $success = Invoke-VisiblePatch $version
        if ($success) {
          $retryAfter = [datetime]::MinValue
          Start-ClaudeDesktop | Out-Null
          $launchPending = $false
        } else {
          $retryAfter = (Get-Date).AddSeconds(60)
        }
      } elseif ($patched -and $launchPending -and $processes.Count -eq 0) {
        if (Start-ClaudeDesktop) { $launchPending = $false }
      }
    }

    Start-Sleep -Seconds $PollSeconds
  }
} finally {
  try { $mutex.ReleaseMutex() } catch {}
  $mutex.Dispose()
}
