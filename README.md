# Claude Desktop 中文补丁（zh-CN，Windows）

一个面向 Windows 版 Claude Desktop 的中文资源与界面补丁项目。

支持两种官方安装渠道：

- **Microsoft Store / Appx 商店版**（安装目录 `C:\Program Files\WindowsApps\Claude_*`）
- **网页登录版**（安装目录 `%LOCALAPPDATA%\AnthropicClaude\app-*`）

主线只 patch 官方包中的 JSON 语言资源与 JS chunk 界面标签，不再以 `Configure Third-Party Inference` 的汉化或兼容为目标。

---

## 功能特点

- 一键写入中文桌面层 / 前端 / statsig 翻译资源
- 自动给前端语言白名单加入 `zh-CN`
- 自动合并当前 Claude 版本的英文前端语言文件与随包中文翻译；新版本新增但暂未翻译的字段保留英文回退，避免界面缺字
- chunk 级界面标签汉化（菜单、对话框、设置项等硬编码文案）
- 中文字体定制器（设置 / 外观区域，多套预设）
- 会话列表增强：悬停显示移动 / 导出 / 删除按钮，右侧对话 Timeline，底部居中宽度切换
- 安装前自动备份官方文件，可一键还原
- 同时支持商店版（WindowsApps，需接管 TrustedInstaller 权限）与网页登录版（用户目录可直接写）

## 适用环境

- Windows 10 / 11
- 已安装 Claude Desktop（商店版或网页登录版均可）
- 已安装 Python 3（脚本会自动探测，也可手动指定路径）

## 快速开始

### 商店版（Microsoft Store / Appx）

商店版安装目录受 `NT SERVICE\TrustedInstaller` 保护，光管理员也写不进去（`Errno 13`）。仓库自带脚本只做 UAC 提权，不含接管所有权这一步，因此商店版必须用本仓库提供的引导脚本：

```powershell
# 管理员 PowerShell，在仓库根目录执行
.\deploy-zh-cn.ps1
```

`deploy-zh-cn.ps1` 会自动完成全部流程：

1. UAC 提权到管理员
2. 探测 Python 与 Claude 安装目录
3. 关闭所有 `claude.exe` 进程
4. `takeown` + `icacls` 接管 `resources` 目录所有权（已可写则跳过）
5. 运行 `patch_windowsapps_json_only.py` 写入 JSON 资源
6. 运行 `patch_chunks_zh_cn.py` 汉化 chunk 界面标签
7. 装后校验（JSON 合法性、零字节 JS、locale）

> **注意**：第 3 步会强制结束所有 `claude.exe` 进程。如果你正在 Claude Desktop 内部的 Claude Code 会话里运行本脚本，**该会话会立即中断**。请确保脚本启动后不再依赖当前会话。

可选参数：

```powershell
.\deploy-zh-cn.ps1 -SkipTakeown     # 已接管过所有权时跳过 takeown/icacls
.\deploy-zh-cn.ps1 -NoKillClaude   # 不主动结束 claude 进程（不推荐，文件占用会写坏）
.\deploy-zh-cn.ps1 -AppDir "..."   # 手动指定 Claude app 目录
.\deploy-zh-cn.ps1 -Python "..."    # 手动指定 python.exe 路径
```

### 网页登录版（AppData\Local\AnthropicClaude）

网页登录版装在用户目录，可直接写，不需要接管所有权，也不需要管理员（但建议用管理员运行以避免文件占用问题）。直接用仓库自带入口：

```powershell
# 管理员 PowerShell
.\claude-zh-cn.ps1
```

会出现交互式菜单，包含：安装、卸载、状态检查、管理 / 诊断面板。按提示选择即可。脚本会自动检测 Claude 安装路径，不需要手动填版本号。

更新后一键重装也可用：

```powershell
.\claude-zh-update.ps1            # 装完自动重启 Claude
.\claude-zh-update.ps1 -NoRestart # 装完不重启
.\claude-zh-update.ps1 -Force      # 即使版本没变也重装
```

> `claude-zh-update.ps1` 只支持网页登录版（`%LOCALAPPDATA%\AnthropicClaude`），**不适用商店版**。商店版请用 `deploy-zh-cn.ps1`。

### 单独运行 patch 脚本

如果你更喜欢直接运行底层脚本：

```powershell
# 商店版：必须先手动 takeown/icacls 接管 resources 目录，再运行
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-windowsapps-json-only.ps1

# 网页登录版：直接运行
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-windowsapps-json-only.ps1
```

## 仓库结构

```
.
├── deploy-zh-cn.ps1                   # 商店版一键部署引导（takeown+icacls+patch+校验）
├── claude-zh-cn.ps1                   # 交互式安装/卸载/状态菜单（网页登录版入口）
├── claude-zh-cn.bat                   # claude-zh-cn.ps1 的 cmd 启动器（自动提权）
├── claude-zh-update.ps1               # 网页登录版更新后一键重装
├── install-windowsapps-json-only.ps1  # 仅 JSON 资源 patch 入口（需已接管权限）
├── install-claude-zh-auto.ps1         # 自动安装入口
├── restore-windowsapps-zh-cn.ps1      # 恢复入口
├── patch_windowsapps_json_only.py     # JSON 资源 patch 脚本（备份→写入→白名单→locale）
├── patch_chunks_zh_cn.py              # chunk 界面标签 / 字体 / 会话增强 patch
├── restore_claude_zh_cn_windowsapps.py # 从备份还原官方资源
├── best_effort_io.py                  # 权限/IO 辅助库（UAC 提权、降级写入）
├── claude-cdp-session-delete.ps1      # CDP 会话删除按钮注入器
├── claude-zh-monitor.ps1              # 补丁状态监控
├── resources/
│   ├── desktop-zh-CN.json             # 桌面壳层翻译（菜单、对话框、托盘、Cowork 等）
│   ├── frontend-zh-CN.json            # 前端界面翻译（聊天、设置、计费、项目、Artifacts 等）
│   └── statsig-zh-CN.json             # Statsig 功能描述翻译
├── tools/
│   ├── validate_resources.py          # 资源 JSON 合法性校验
│   ├── check_i18n_coverage.py         # 疑似未翻译条目检测
│   ├── check_i18n_placeholders.py     # ICU 占位符一致性检查
│   ├── sync_i18n_from_installed.py    # 从已安装包同步英文 key 到资源文件
│   ├── fix_translations.py            # 翻译修正重放脚本
│   ├── translate_synced_placeholders.py
│   ├── translate_marked_with_google.py
│   ├── translate_marked_icu_with_google.py
│   ├── cdp_session_delete_launcher.py # CDP 注入器 Python 实现
│   ├── launcher_bridge.py             # 本地删除桥
│   ├── session_runtime_dom_test.mjs   # 会话运行时 DOM 测试
│   └── test_patch_behaviors.py        # patch 行为 E2E 测试
├── src-tauri/                         # Tauri 包装器源码（可选，用于打包成独立 exe）
├── ui/                                # 包装器前端（可选）
├── README.md
├── README.old.md                     # 旧版 README（历史记录）
├── I18N-COVERAGE-REPORT.md           # 翻译覆盖率报告
├── I18N-INSTALLED-DELTA-REPORT.md    # 已安装版本差异报告
├── LICENSE.md
└── package.json
```

## 翻译覆盖率

| 资源文件            | 英文 keys | 中文 keys | 覆盖率 |
| ------------------- | --------- | --------- | ------ |
| desktop-zh-CN.json  | 355       | 355       | 100%   |
| frontend-zh-CN.json | 12325     | 12326     | 100%   |
| statsig-zh-CN.json  | 46        | 46        | 100%   |

所有可翻译条目均已汉化。品牌名（Claude、Anthropic、Google 等）和格式占位符按惯例保留英文。

## 脚本会做什么

### JSON 资源 patch（`patch_windowsapps_json_only.py`）

1. 识别本机已安装的 Claude 包（商店版优先 `Get-AppxPackage`，其次扫 `WindowsApps` 目录，最后网页登录版）
2. 备份官方原始文件到 `%LOCALAPPDATA%\Claude-zh-CN-official-backup\json-only`
3. 写入中文桌面层资源 `resources\zh-CN.json`
4. 合并前端 `resources\ion-dist\i18n\zh-CN.json`
5. 写入 `resources\ion-dist\i18n\statsig\zh-CN.json`
6. 修补前端语言白名单（在 `index-*.js` 的 locale 数组里加入 `zh-CN`）
7. 在用户配置 `%APPDATA%\Claude-3p\config.json` 中设置 `locale = zh-CN`

### chunk patch（`patch_chunks_zh_cn.py`）

1. 备份原始 chunk 文件到 `%LOCALAPPDATA%\Claude-zh-CN-official-backup\chunks`
2. 对 JS bundle 中的硬编码 UI 标签做安全字符串替换（仅替换精确匹配的模式）
3. 注入中文字体定制器（设置 / 外观区域，运行时标记 `__CLAUDE_ZH_CN_FONT_PATCH__`）
4. 注入会话列表增强（运行时标记 `__CLAUDE_ZH_CN_SESSION_DELETE_PATCH__`）：悬停移动 / 导出 / 删除按钮、右侧 Timeline、底部居中宽度切换

## 不会做什么

- 不会重新签名或替换官方 Appx / MSIX 包
- 不会修改官方安装包的签名或包校验
- 不会改动 `Configure Third-Party Inference` 相关配置
- 默认不会主动改除 `locale` 以外的用户业务配置

## 商店版权限说明（重要）

`C:\Program Files\WindowsApps\Claude_*` 目录的 ACL 默认只给 `Administrators` `(CI)(RX)` 只读，完全控制权在 `NT SERVICE\TrustedInstaller` 手里——即使管理员也写不进去（`PermissionError [Errno 13]`）。

`deploy-zh-cn.ps1` 会在运行 patch 前自动执行：

```powershell
takeown /F <resources目录> /R /A
icacls <resources目录> /grant 'Administrators:(OI)(CI)M' /T /C /Q
```

接管后即可写入。已接管的目录会在后续运行时自动跳过这步。

> 仓库自带的 `patch_windowsapps_json_only.py` / `install-windowsapps-json-only.ps1` 只做 UAC 提权，**不含 takeown/icacls**，对商店版会直接失败。商店版必须用 `deploy-zh-cn.ps1`，或自己先手动接管所有权再用 `-SkipTakeown` 调用底层脚本。

## 卸载 / 恢复

### 用交互式菜单（网页登录版）

```powershell
.\claude-zh-cn.ps1   # 选 [2] 卸载
```

### 用恢复脚本

```powershell
# 管理员 PowerShell
.\restore-windowsapps-zh-cn.ps1
```

会从 `%LOCALAPPDATA%\Claude-zh-CN-official-backup` 还原官方资源，并移除 `locale` 设置。

恢复后界面回到英文。

## 更新方式

Claude Desktop 官方更新版本后，WindowsApps 目录会被重置，汉化会丢失。需要重新运行部署脚本：

```powershell
# 商店版
.\deploy-zh-cn.ps1

# 网页登录版
.\claude-zh-update.ps1
```

`claude-zh-update.ps1` 会按版本号比对，仅在版本变化或 `-Force` 时重装，避免无谓覆盖。

## 已知限制

- 面向 Windows 商店 / Appx 版与网页登录版；不支持 macOS。
- 由于 WindowsApps 目录受保护，无法像 macOS `.app` 那样原地替换资源；商店版必须先接管 TrustedInstaller 所有权。
- 控制台在某些 Windows 编码环境下可能把中文输出显示为乱码，但这不一定表示文件内容损坏（脚本强制以 UTF-8 写入）。
- 如果上游资源命名或白名单写法发生变化，语言白名单 patch 逻辑可能需要调整。
- chunk 级界面标签基于精确字符串匹配，Claude 更新后若 bundle 文本变化，部分标签可能回退英文，需要更新替换表后重跑。
- 第三方推理配置页面部分文案来自 JS chunk，已尽量汉化，仍可能有少量英文残留。

## 开发与维护

如果你要继续维护这个项目，建议关注：

- 官方 Windows 包版本号变化（`Get-AppxPackage -Name Claude` 或 `%LOCALAPPDATA%\AnthropicClaude\app-*`）
- `resources\ion-dist\assets\v1\index-*.js` 中语言白名单写法是否变化
- `resources\ion-dist\i18n\en-US.json` 的 key 增减
- 桌面层 `resources\en-US.json` 的 key 增减

推荐维护流程：

1. 从已安装的官方包中导出新的英文资源（可用 `tools/sync_i18n_from_installed.py`）
2. 与现有中文资源按 key 合并（保留未知新 key 的英文回退）
3. 运行 `tools/validate_resources.py` 与 `tools/check_i18n_coverage.py` 校验
4. 重新运行部署脚本验证补丁是否可启动

## 参考来源

本项目的中文资源与思路参考自：

- https://github.com/javaht/claude-desktop-zh-cn

但本仓库实现的是适配 Windows 的版本，不是对原仓库的原样搬运。

## 许可与风险提示

- 本项目不是 Anthropic 官方发布内容。
- 请仅在你自己的设备和你能接受的风险范围内使用。
- 使用前请自行评估与本地环境、公司策略和软件更新机制的兼容性。

## 免责声明

本项目为非官方中文补丁，仅修改本机 Claude Desktop 的本地资源文件与 JS chunk。

Claude Desktop 更新后资源结构可能变化，若补丁失败，请先更新本项目中的脚本或资源，再重新运行安装脚本。
