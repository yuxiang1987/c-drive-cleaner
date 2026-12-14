---
name: c-drive-cleaner
description: Windows C 盘空间体检与安全清理助手。先只读扫描并生成交互式 HTML 可视化报告，按风险分级解释占用来源，默认 Dry-Run 预览，经用户明确确认后才执行白名单清理。绝不自动删除个人文件与聊天记录。
---

# C 盘空间体检与安全清理（c-drive-cleaner）

用于 Windows 10/11 环境下的 C 盘空间审计与安全清理。遵循**“先只读扫描、再可视化解释、默认 Dry-Run、明确确认才执行”**原则，严禁 AI 自行拼写删除命令。

使用前先阅读目标清单 [targets.md](references/targets.md) 与安全红线 [safety-rules.md](references/safety-rules.md)。

## 四步工作流

### 第 1 步：只读扫描与生成 HTML 报告
当用户说「看看 C 盘哪里占空间」「帮我清理 C 盘」时，**首先**运行只读扫描脚本：

```powershell
powershell -ExecutionPolicy Bypass -File "<skill_dir>/scripts/scan_c_drive.ps1"
```

- 脚本会生成 JSON 摘要与交互式 HTML 报告（默认位于 `%TEMP%\c-drive-cleaner-report\c-drive-report.html`）。
- 提示用户可在浏览器打开该 HTML 报告查看可视化占用明细，同时在对话中用简明表格汇总：
  - 当前 C 盘总容量、已用、剩余空间
  - 🟢 低风险可清项（`temp`、`browser-cache`）
  - 🟡 中风险待确认项（`dev-caches`、`ai-tools`）
  - 🔒 只报不删项（`social-apps` 及 `Downloads`/`Desktop`/`Videos` 大文件）

### 第 2 步：等待用户选择类别（禁止跳过）
向用户解释每类清理的影响，**询问用户要清理哪些类别**（例如仅清理 `temp`，或加上 `browser-cache`、`dev-caches`）。
- 对 🔵 大文件（如 `.mp4`、压缩包）和 🔒 社交软件目录，**只给建议（手动删或迁到 D 盘），绝不尝试用脚本删除**。

### 第 3 步：默认 Dry-Run 预览
用户选定类别后，先运行**不带 `-Execute`** 的清理脚本做预览：

```powershell
powershell -ExecutionPolicy Bypass -File "<skill_dir>/scripts/clean_c_drive.ps1" -Categories temp,browser-cache
```

将预览结果（待删文件数、预计释放大小、前 10 条示例路径）展示给用户，**再次确认是否执行真实删除**。

### 第 4 步：执行清理与真实空间复核
仅当用户明确回复「确认执行」后，才追加 `-Execute` 参数：

```powershell
powershell -ExecutionPolicy Bypass -File "<skill_dir>/scripts/clean_c_drive.ps1" -Categories temp,browser-cache -Execute
```

向用户汇报：实际删除文件数、被占用跳过的数量，以及**磁盘真实剩余空间的前后对比**。

## 沙盒安全测试模式
如需在不触碰真实 C 盘的情况下测试脚本逻辑，可向两个脚本传入 `-TestRoot "<沙盒目录>"` 参数进行全流程演练。
