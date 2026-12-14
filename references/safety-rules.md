# 安全红线与工程边界

## 1. 绝对禁删红线（脚本层硬编码拦截）

以下目录及内容**严禁任何自动或半自动清理**：
- Windows 核心系统目录：`C:\Windows\System32`、`C:\Windows\SysWOW64`、`C:\Windows\WinSxS`、`C:\Boot`
- 用户个人资产目录：`Desktop`、`Documents`、`Pictures`、`Videos`、`Music`、`Downloads`（仅做只读大文件统计，不删除）
- 聊天与办公主数据库：微信/企业微信/飞书/钉钉的聊天记录数据库、浏览器 `Login Data` / `Cookies` / `Bookmarks`
- AI 工具核心配置与记忆：`.codex/auth.json`、`.claude/` 配置、WorkBuddy 知识库与工作区源码

## 2. 四条硬性执行纪律

1. **扫描与删除严格分离**：`scan_c_drive.ps1` 全程只读，不包含任何 `Remove-Item`；`clean_c_drive.ps1` 只接受预设 `-Categories` 白名单，**不提供任意 `-Path` 删除参数**。
2. **默认 Dry-Run（只预览不删除）**：调用 `clean_c_drive.ps1` 时，未显式传入 `-Execute` 一律只打印待删前 10 项预览和总体积，不触碰磁盘。
3. **跳过重解析点与占用进程**：遍历目录时跳过符号链接/目录联接（ReparsePoint），防止顺着软链接跨盘误删；遇到运行中的浏览器或被锁定的文件，记录到跳过列表，绝不强杀进程。
4. **真实空间复核**：清理结束后重新读取系统盘 `AvailableFreeSpace`，以磁盘真实增量作为最终释放结果，不用“待删文件累加值”充数。
