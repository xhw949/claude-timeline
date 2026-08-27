<#
.SYNOPSIS
  Claude Desktop 官方 Windows 版中文补丁一键部署引导
.DESCRIPTION
  支持 Microsoft Store / Appx 商店版和官网安装版 Claude Desktop。
  商店版位于 C:\Program Files\WindowsApps\Claude_*_x64__*，目录默认由
  TrustedInstaller 管理，需要 takeown/icacls；官网安装版位于
  %LOCALAPPDATA%\AnthropicClaude，使用用户目录权限，不需要目录接管。
  脚本会自动判断安装渠道，并调用仓库自带的 JSON 资源与 chunk 补丁。
  必须以管理员身份运行的仅是 WindowsApps 商店版；官网安装版不要求管理员权限。

  用法:
    .\deploy-zh-cn.ps1
    .\deploy-zh-cn.ps1 -SkipTakeown    # WindowsApps 已接管过所有权时跳过
    .\deploy-zh-cn.ps1 -NoKillClaude   # 不主动结束 claude 进程（不推荐）
#>
[CmdletBinding()]
param(
  [switch]$SkipTakeown,
  [switch]$NoKillClaude,
  [string]$AppDir,
  [string]$Python
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$RepoDir = $PSScriptRoot
if (-not $RepoDir) { $RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Definition }

$LogFile = Join-Path $env:LOCALAPPDATA 'claude-zh-cn-deploy.log'
function Log([string]$m) {
    $line = '[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $m
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    Write-Host $line
}
function Say([string]$m, [string]$c = 'Gray') { Write-Host $m -ForegroundColor $c }
function OK([string]$m)   { Say "[OK] $m" 'Green' }
function Warn([string]$m) { Say "[!]  $m" 'Yellow' }
function Fail([string]$m) { Say "[X]  $m" 'Red' }

# ── 2. Python 定位 ─────────────────────────────────────────
$pyExe = $null
if ($Python -and (Test-Path $Python)) {
    $pyExe = $Python
} else {
    foreach ($candidate in @(
        'D:\sofeware\miniconda\python.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python311\python.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\python.exe')
    )) {
        if (Test-Path $candidate) { $pyExe = $candidate; break }
    }
    if (-not $pyExe) {
        $g = Get-Command python -ErrorAction SilentlyContinue
        if ($g) { $pyExe = $g.Source }
        if (-not $pyExe) {
            $g = Get-Command py -ErrorAction SilentlyContinue
            if ($g) { $pyExe = $g.Source }
        }
    }
}
if (-not $pyExe -or -not (Test-Path $pyExe)) {
    Fail "找不到 Python。请通过 -Python 参数显式指定 python.exe 路径。"
    Log "abort: python not found"
    exit 1
}
$pyVer = & $pyExe --version 2>&1
OK "Python: $pyExe ($pyVer)"
Log "python: $pyExe ($pyVer)"

# ── 3. 定位 Claude 安装目录 ────────────────────────────────
function Resolve-ClaudeAppDir {
    param([string]$Root)
    if ([string]::IsNullOrWhiteSpace($Root)) { return $null }
    try { $resolved = [System.IO.Path]::GetFullPath($Root.Trim()) } catch { return $null }

    $candidates = @(
        $resolved,
        (Join-Path $resolved 'app')
    )
    if (Test-Path -LiteralPath $resolved -PathType Container) {
        $candidates += @(
            Get-ChildItem -LiteralPath $resolved -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending |
                ForEach-Object { $_.FullName }
        )
    }

    foreach ($candidate in $candidates) {
        if (Test-Path (Join-Path $candidate 'resources\en-US.json')) {
            return $candidate
        }
    }
    return $null
}

$ExplicitAppDir = -not [string]::IsNullOrWhiteSpace($AppDir)
if ($ExplicitAppDir) {
    $AppDir = Resolve-ClaudeAppDir $AppDir
} else {
    $appx = Get-AppxPackage -Name Claude -ErrorAction SilentlyContinue |
        Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $AppDir = Resolve-ClaudeAppDir (Join-Path $appx.InstallLocation 'app')
        if ($AppDir) {
            OK "检测到商店版 Claude: $($appx.PackageFullName)"
        }
    }

    if (-not $AppDir) {
        $base = 'C:\Program Files\WindowsApps'
        $dirs = Get-ChildItem $base -Directory -Filter 'Claude_*_x64__*' -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending
        foreach ($d in $dirs) {
            $candidate = Resolve-ClaudeAppDir $d.FullName
            if ($candidate) { $AppDir = $candidate; break }
        }
    }

    if (-not $AppDir) {
        $webRoot = Join-Path $env:LOCALAPPDATA 'AnthropicClaude'
        $AppDir = Resolve-ClaudeAppDir $webRoot
    }
}

if (-not $AppDir) {
    Fail '未检测到 Claude Desktop 安装目录。'
    Say '支持 WindowsApps 商店版和官网安装版（%LOCALAPPDATA%\AnthropicClaude）。'
    Say '也可以通过 -AppDir 参数显式指定 Claude app 目录或安装根目录。'
    Log 'abort: claude app dir not found'
    exit 1
}
Say "安装路径: $AppDir"
Log "app-dir: $AppDir"

function Test-WindowsAppsAppDir {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    try {
        $candidate = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        $programFiles = if ($env:ProgramFiles) { $env:ProgramFiles } else { 'C:\Program Files' }
        $windowsApps = [System.IO.Path]::GetFullPath((Join-Path $programFiles 'WindowsApps')).TrimEnd('\')
        return $candidate.Equals($windowsApps, [System.StringComparison]::OrdinalIgnoreCase) -or
            $candidate.StartsWith($windowsApps + '\', [System.StringComparison]::OrdinalIgnoreCase)
    } catch {
        return $false
    }
}
$NeedsTakeown = Test-WindowsAppsAppDir $AppDir

$InstallKindLabel = if ($NeedsTakeown) { 'WindowsApps 商店版' } else { '官网安装版' }
# ── 2. 管理员检查（仅 WindowsApps 商店版需要）──────────────
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if ($NeedsTakeown -and -not $isAdmin) {
    Say ''
    Warn '检测到 WindowsApps 商店版需要管理员权限，正在请求管理员权限...'
    try {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
        if ($SkipTakeown) { $argList += '-SkipTakeown' }
        if ($NoKillClaude) { $argList += '-NoKillClaude' }
        if ($AppDir) { $argList += @('-AppDir', ('"' + $AppDir + '"')) }
        if ($Python) { $argList += @('-Python', ('"' + $Python + '"')) }
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -WorkingDirectory $RepoDir | Out-Null
        exit 0
    } catch {
        Say ''
        Fail '未获得管理员权限，补丁未执行。'
        Say '请右键 PowerShell 或 Windows Terminal，选择"以管理员身份运行"，然后重新执行。'
        Read-Host '按 Enter 退出'
        exit 1
    }
}

Say ''
Say ("  Claude Desktop 中文补丁 - " + $InstallKindLabel) 'White'
Say '  ====================================================' 'DarkGray'
Log '=== run start ==='
Log ("install-kind: " + $InstallKindLabel)
Log "app-dir: $AppDir"

$ResourcesDir = Join-Path $AppDir 'resources'

# ── 4. 关闭 Claude ──────────────────────────────────────────
if (-not $NoKillClaude) {
    Say ''
    Say '正在关闭 Claude 进程...'
    Get-Process -Name claude -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    $left = @(Get-Process -Name claude -ErrorAction SilentlyContinue)
    if ($left.Count -gt 0) {
        Warn "仍有 $($left.Count) 个 claude 进程未退出，文件可能被占用。"
    } else {
        OK 'Claude 进程已退出'
    }
    Log "claude processes killed"
}

# ── 5. 接管 WindowsApps 目录所有权（takeown + icacls）──────
if ($NeedsTakeown -and -not $SkipTakeown) {
    Say ''
    Say '接管 resources 目录所有权（takeown + icacls）...'
    Log 'takeown+icacls start'
    $takeownTargets = @(
        $ResourcesDir,
        (Join-Path $ResourcesDir 'ion-dist')
    )
    foreach ($t in $takeownTargets) {
        if (-not (Test-Path $t)) { continue }
        $writ = $false
        try {
            $probe = Join-Path $t ([guid]::NewGuid().ToString('N') + '.wtmp')
            [IO.File]::WriteAllText($probe, 'x')
            Remove-Item $probe -Force
            $writ = $true
        } catch {}
        if ($writ) {
            Say "  跳过（已可写）: $t" 'DarkGray'
            continue
        }
        Say "  takeown: $t" 'DarkGray'
        & takeown /F $t /R /A *>$null
        & icacls $t /grant 'Administrators:(OI)(CI)M' /T /C /Q *>$null
        # 再探一次
        try {
            $probe = Join-Path $t ([guid]::NewGuid().ToString('N') + '.wtmp2')
            [IO.File]::WriteAllText($probe, 'x')
            Remove-Item $probe -Force
            OK "已接管可写: $t"
            Log "took ownership: $t"
        } catch {
            Fail "仍无法写入 $t — 请手动在管理员终端执行 takeown/icacls 后用 -SkipTakeown 重试"
            Log "abort: cannot write $t"
            exit 1
        }
    }
} else {
    Say ''
    if ($NeedsTakeown) {
        Say '跳过 takeown/icacls（-SkipTakeown）' 'DarkGray'
    } else {
        Say '官网安装版位于用户目录，跳过 takeown/icacls' 'DarkGray'
        Log 'takeown skipped: user installation'
    }
}

# ── 6. 运行 JSON 资源 patch ─────────────────────────────────
Say ''
Say 'Step 1: JSON 资源 patch...'
Push-Location $RepoDir
try {
    & $pyExe "$RepoDir\patch_windowsapps_json_only.py" --app-dir "$AppDir"
    $rc = $LASTEXITCODE
} finally {
    if ((Get-Location).Path -eq $RepoDir) { Pop-Location }
}
if ($rc -ne 0) {
    Fail "JSON 资源 patch 失败 (exit $rc)。请检查上方输出。"
    Log "abort: json patch failed $rc"
    Read-Host '按 Enter 退出'
    exit 1
}
OK 'JSON 资源 patch 完成'
Log 'json patch ok'

# ── 7. 运行 chunk 补丁 ──────────────────────────────────────
Say ''
Say 'Step 2: chunk 界面标签 / 字体 / 会话增强 patch...'
Push-Location $RepoDir
try {
    & $pyExe "$RepoDir\patch_chunks_zh_cn.py" --app-dir "$AppDir"
    $rc = $LASTEXITCODE
} finally {
    if ((Get-Location).Path -eq $RepoDir) { Pop-Location }
}
if ($rc -ne 0) {
    Warn "chunk 补丁失败 (exit $rc)。JSON 中文已写入，但部分界面标签可能仍是英文。"
    Log "chunk patch failed $rc (non-fatal)"
} else {
    OK 'chunk 补丁完成'
    Log 'chunk patch ok'
}

# ── 8. 装后校验 ────────────────────────────────────────────
Say ''
Say '校验安装结果...'
$issues = @()
$zhDesktop = Join-Path $ResourcesDir 'zh-CN.json'
$zhFrontend = Join-Path $ResourcesDir 'ion-dist\i18n\zh-CN.json'
$zhStatsig = Join-Path $ResourcesDir 'ion-dist\i18n\statsig\zh-CN.json'
foreach ($f in @($zhDesktop, $zhFrontend, $zhStatsig)) {
    if (Test-Path $f) {
        try {
            $null = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
            $kb = [math]::Round((Get-Item $f).Length / 1KB)
            Say "  [OK] $(Split-Path $f -Leaf) ($kb KB)" 'Green'
        } catch {
            $issues += "$(Split-Path $f -Leaf) 不是合法 JSON"
        }
    } else {
        $issues += "缺少 $(Split-Path $f -Leaf)"
    }
}

$assets = Join-Path $ResourcesDir 'ion-dist\assets'
if (Test-Path $assets) {
    $zeroJs = @(Get-ChildItem $assets -Recurse -File -Filter '*.js' -ErrorAction SilentlyContinue |
                Where-Object { $_.Length -eq 0 })
    if ($zeroJs.Count -gt 0) {
        $issues += "发现 $($zeroJs.Count) 个零字节 JS（文件损坏，白屏风险）"
    } else {
        Say '  [OK] 无零字节 JS' 'Green'
    }
}

$configPath = Join-Path $env:APPDATA 'Claude-3p\config.json'
if (Test-Path $configPath) {
    $raw = Get-Content $configPath -Raw
    if ($raw -match '"locale"\s*:\s*"zh-CN"') {
        Say '  [OK] locale = zh-CN' 'Green'
    } else {
        Warn '  locale 不是 zh-CN（界面可能不切换到中文）'
    }
}

if ($issues.Count -gt 0) {
    Say ''
    Fail '校验未通过:'
    $issues | ForEach-Object { Say "      - $_" 'Red' }
    Log ('verify failed: ' + ($issues -join '; '))
    exit 1
}

Say ''
OK '中文补丁部署完成！'
Say ''
Say '下一步：' 'Cyan'
Say '  1. 从开始菜单重新打开 Claude Desktop'
Say '  2. 界面应为中文'
Say '  3. 左侧会话列表悬停时应显示移动 / 导出 / 删除按钮'
Say '  4. 右侧显示对话 Timeline，底部可切换居中宽度'
Say '  5. 设置 / 外观区域可使用中文字体设置'
Say ''
Warn '注意: Claude 官方更新版本后需要重新运行本脚本（版本号会变）'
Say ''
Say "日志: $LogFile" 'DarkGray'
Log '=== run end (success) ==='
Say ''
Say '窗口 10 秒后自动关闭，或按任意键立即关闭...' 'DarkGray'
$null = [System.Console]::ReadKey($true)
Start-Sleep -Seconds 10
