<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="c-drive-cleaner — Windows C 盘安全体检与清理 Agent Skill">
</p>

## 实测效果：生成的交互式 HTML 体检报告

在 Windows 11 实机测试中，只读扫描快速定位了 `24.47 GB` 的临时文件（221,433 个零碎文件）与 `2.77 GB` 的 `uv`/`pip` 开发缓存；执行 `temp` 类别清理后，C 盘真实可用空间从 **`273.95 GB`** 提升至 **`298.80 GB`**（净释放 **`24.85 GB`**），同时保留 `dev-caches` 与个人文件纹丝不动。

<p align="center">
  <img src="./assets/readme/report-preview.jpg" width="100%" alt="c-drive-cleaner 生成的 C 盘空间体检报告网页截图">
</p>

## 这是什么？

`c-drive-cleaner` 是一个适配 **WorkBuddy、Claude Code、Codex** 等 AI 编程/桌面 Agent 的 Windows 10/11 C 盘空间体检与清理 Skill。

它把 **“AI 的解释与编排能力”** 和 **“PowerShell 的确定性执行”** 严格拆开：AI 绝不现场拼写 `Remove-Item` 递归删文件命令，而是通过两份受限脚本完成只读体检与白名单清理。

## 为什么和普通清理脚本不同？

| 安全机制 | 实现方式 |
| --- | --- |
| **扫描与删除彻底分离** | `scan_c_drive.ps1` 全程只读、不含任何删除语句；`clean_c_drive.ps1` 只认预设类别白名单，**不提供任意 `-Path` 删除参数** |
| **默认 Dry-Run** | 未显式传入 `-Execute` 时仅输出待删文件总数、预计体积与前 10 条示例路径，绝不触碰磁盘 |
| **三灯分级 + 只报不删** | 区分 🟢低风险（`temp`、`browser-cache`）、🟡需确认（`dev-caches`、`ai-tools`）与 🔒只报不删（微信/飞书、`Downloads`/`Desktop`/`Videos` 大文件） |
| **防软链接跨盘 & 防占用崩溃** | 遍历时跳过 `ReparsePoint`（符号链接/目录联接）；遇到运行中的 Chrome/Edge 或被锁定文件自动跳过，不强杀进程 |
| **内置沙盒演练模式** | 支持 `-TestRoot` 参数，可在临时假目录里完整跑通扫描、HTML 报告、Dry-Run 与删除验证 |

## 工作原理

<p align="center">
  <img src="./assets/readme/workflow.svg" width="100%" alt="c-drive-cleaner 四步安全工作流">
</p>

## 快速开始

### 方式 1：让 AI 助手直接安装（推荐）

把本仓库地址发给 **WorkBuddy / Claude Code / Codex**，说一句：

> 帮我安装这个 Skill：`https://github.com/yuxiang1987/c-drive-cleaner`

安装完成后，直接在对话里对它说：

> `@c-drive-cleaner 帮我体检并清理一下 C 盘`

（AI 会先执行只读扫描并生成 HTML 体检报告，等你选定类别并确认 Dry-Run 预览后，才会真正删除。）

### 方式 2：手动安装

将本仓库克隆到你的 Agent 全局或项目 `skills/` 目录（例如 `~/.agents/skills/c-drive-cleaner` 或工作区 `.agents/skills/c-drive-cleaner`）：

```powershell
git clone https://github.com/yuxiang1987/c-drive-cleaner.git
```

### 方式 3：先在本地沙盒安全演练（零风险）

如果你想先在临时假目录里验证脚本逻辑，复制下面命令即可（完全不碰真实 C 盘）：

```powershell
$box = "$env:TEMP\my_clean_test"
New-Item -ItemType Directory -Path "$box\UserTemp","$box\UserProfile\Downloads" -Force | Out-Null
"test" | Out-File "$box\UserTemp\a.tmp"
"video" | Out-File "$box\UserProfile\Downloads\big.mp4"

# 1. 沙盒只读扫描 + 打开 HTML 报告
powershell -ExecutionPolicy Bypass -File ".\scripts\scan_c_drive.ps1" -TestRoot $box -LargeFileMB 0
Start-Process "$box\_report\c-drive-report.html"

# 2. 沙盒 Dry-Run 预览与清理验证（仅删 a.tmp，保留 big.mp4）
powershell -ExecutionPolicy Bypass -File ".\scripts\clean_c_drive.ps1" -TestRoot $box -Categories temp
powershell -ExecutionPolicy Bypass -File ".\scripts\clean_c_drive.ps1" -TestRoot $box -Categories temp -Execute

# 3. 测完清理沙盒
Remove-Item $box -Recurse -Force
```

## 目录结构

```text
c-drive-cleaner/
├── SKILL.md                  # Agent 触发规则与四步安全工作流
├── references/
│   ├── targets.md            # 扫描目标清单与三灯风险分级
│   └── safety-rules.md       # 绝对禁删红线与工程边界
├── scripts/
│   ├── scan_c_drive.ps1      # 只读扫描 + 生成 JSON 与 HTML 报告
│   └── clean_c_drive.ps1     # 白名单分类清理（默认 Dry-Run）
└── assets/readme/            # README 视觉资产与实测截图
```

## 使用边界与注意事项

- **Windows 原生零依赖**：基于 Windows 10/11 自带 PowerShell，无需安装 Python 或 Node.js。
- **关于二次确认**：交互式“先扫描 ➔ 选类别 ➔ Dry-Run ➔ 确认”由 `SKILL.md` 约束，脚本层通过**默认不删 + `-Execute` 开关 + 类别白名单**兜底。
- **关于 `browser-cache`**：若检测到 Chrome 或 Edge 正在运行，执行阶段会自动跳过该类别，关闭浏览器后再清理即可。
- **关于 `social-apps` 与个人大文件**：微信/飞书文件及 `Downloads` 等目录的大文件（默认 `>= 200 MB`）永远只做统计提示，不会进入清理脚本。
