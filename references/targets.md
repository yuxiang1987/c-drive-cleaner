# C 盘扫描与清理目标清单

本清单定义扫描脚本的检测类别与风险分级，**所有未列入本清单的路径默认不主动删除**。

## 1. 🟢 低风险（可安全清理的再生缓存：`temp` / `browser-cache`）

| 类别 ID | 名称 | 典型路径 | 清理影响 |
| --- | --- | --- | --- |
| `temp` | 系统与用户临时文件 | `%TEMP%`、`C:\Windows\Temp`（仅用户有权限部分） | 无影响，正在被占用的文件自动跳过 |
| `browser-cache` | 浏览器网页缓存 | Chrome / Edge `User Data\Default\Cache`、`Code Cache`、`GPUCache` | 仅清理网页图片/脚本缓存，**不碰书签、密码、Cookie、登录态**；若浏览器正在运行则跳过 |
| `update-cache` | Windows 更新下载缓存 | `C:\Windows\SoftwareDistribution\Download` | 仅清理已下载的更新安装包；需要管理员权限，无权限时自动跳过 |

## 2. 🟡 中风险（默认只报告或需二次确认：`dev-caches` / `ai-tools` / `social-apps`）

| 类别 ID | 名称 | 典型路径 | 清理影响与建议 |
| --- | --- | --- | --- |
| `dev-caches` | 开发工具包缓存 | `%LOCALAPPDATA%\pip\cache`、`%LOCALAPPDATA%\uv\cache`、`%LOCALAPPDATA%\npm-cache`、`%USERPROFILE%\.npm\_cacache` | 下次装包需重新下载；Maven/Gradle 等可能含离线依赖，建议按需确认 |
| `ai-tools` | AI 工具与桌面端缓存 | `%APPDATA%\WorkBuddy\Cache`、`%LOCALAPPDATA%\Doubao`（缓存子目录）、`%USERPROFILE%\.codex\log`、`%USERPROFILE%\.claude\debug` | 仅统计客户端缓存与调试日志，**绝不碰账号配置、对话数据库与本地知识库** |
| `social-apps` | 社交与办公软件（只扫不自动删） | `%USERPROFILE%\Documents\WeChat Files`、`%APPDATA%\Tencent\WeChat`、`%LOCALAPPDATA%\Feishu` | **只统计体积并提示去软件内清理或迁移到 D 盘**，脚本禁止直接删除 |

## 3. 🔵 大文件审计（只报不删）

- 扫描范围：`%USERPROFILE%\Downloads`、`%USERPROFILE%\Desktop`、`%USERPROFILE%\Documents`、`%USERPROFILE%\Videos`
- 阈值：默认扫描 `>= 200 MB` 的单个文件（如 `.mp4`、`.zip`、`.iso`、`.exe`）。
- 处理原则：**永远只列清单展示，绝不纳入自动清理脚本**。由用户自行决定保留或手动移至 D 盘。
