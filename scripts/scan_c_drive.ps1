<#
.SYNOPSIS
    只读扫描 Windows C 盘空间占用，输出结构化 JSON 与交互式 HTML 可视化报告。
    全程不包含任何删除操作。支持 -TestRoot 参数在沙盒目录中安全演练。
#>
param(
    [int]$LargeFileMB = 200,
    [string]$OutputDir = "",
    [string]$TestRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Get-SafeDirectoryStats {
    param([string]$RootPath)

    if (-not (Test-Path -LiteralPath $RootPath)) {
        return @{ Exists = $false; Bytes = [int64]0; Files = 0 }
    }

    $totalBytes = [int64]0
    $fileCount = 0
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($RootPath)

    while ($stack.Count -gt 0) {
        $current = $stack.Pop()
        try {
            $dirInfo = New-Object System.IO.DirectoryInfo($current)
            if (($dirInfo.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                continue
            }
            foreach ($file in $dirInfo.GetFiles()) {
                $totalBytes += $file.Length
                $fileCount++
            }
            foreach ($sub in $dirInfo.GetDirectories()) {
                if (($sub.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                    $stack.Push($sub.FullName)
                }
            }
        } catch {
            # 无权限或已锁定目录安全跳过
        }
    }

    return @{ Exists = $true; Bytes = $totalBytes; Files = $fileCount }
}

function Format-Bytes {
    param([int64]$Bytes)
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N2} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

function Escape-Html {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "" }
    return $Text.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace('"', "&quot;")
}

$isSandbox = -not [string]::IsNullOrWhiteSpace($TestRoot)
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    if ($isSandbox) {
        $OutputDir = Join-Path $TestRoot "_report"
    } else {
        $OutputDir = Join-Path $env:TEMP "c-drive-cleaner-report"
    }
}
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

# 1. 磁盘容量信息
if ($isSandbox) {
    $diskInfo = @{
        Drive = "SANDBOX ($TestRoot)"
        TotalGB = 100.0
        FreeGB = 50.0
        UsedGB = 50.0
        UsedPercent = 50.0
    }
    $baseUser = Join-Path $TestRoot "UserProfile"
    $baseLocal = Join-Path $TestRoot "LocalAppData"
    $baseRoaming = Join-Path $TestRoot "RoamingAppData"
    $baseWinTemp = Join-Path $TestRoot "WindowsTemp"
    $baseTemp = Join-Path $TestRoot "UserTemp"
} else {
    $drive = [System.IO.DriveInfo]::new("C")
    $totalGB = [math]::Round($drive.TotalSize / 1GB, 2)
    $freeGB = [math]::Round($drive.AvailableFreeSpace / 1GB, 2)
    $usedGB = [math]::Round(($drive.TotalSize - $drive.AvailableFreeSpace) / 1GB, 2)
    $usedPct = if ($drive.TotalSize -gt 0) { [math]::Round((($drive.TotalSize - $drive.AvailableFreeSpace) / $drive.TotalSize) * 100, 1) } else { 0 }
    $diskInfo = @{
        Drive = "C:\"
        TotalGB = $totalGB
        FreeGB = $freeGB
        UsedGB = $usedGB
        UsedPercent = $usedPct
    }
    $baseUser = $env:USERPROFILE
    $baseLocal = $env:LOCALAPPDATA
    $baseRoaming = $env:APPDATA
    $baseWinTemp = "C:\Windows\Temp"
    $baseTemp = $env:TEMP
}

# 2. 目标目录定义（与 references/targets.md 对齐）
$targets = @(
    @{ Category = "temp"; Risk = "low"; Label = "用户临时文件"; Path = $baseTemp; Note = "可再生临时文件，占用中自动跳过" },
    @{ Category = "temp"; Risk = "low"; Label = "Windows 临时目录"; Path = $baseWinTemp; Note = "系统临时文件，仅扫描当前用户可读部分" },
    @{ Category = "browser-cache"; Risk = "low"; Label = "Chrome 网页缓存"; Path = (Join-Path $baseLocal "Google\Chrome\User Data\Default\Cache"); Note = "仅网页图片/脚本缓存，不含书签与密码" },
    @{ Category = "browser-cache"; Risk = "low"; Label = "Edge 网页缓存"; Path = (Join-Path $baseLocal "Microsoft\Edge\User Data\Default\Cache"); Note = "仅网页图片/脚本缓存，不含书签与密码" },
    @{ Category = "dev-caches"; Risk = "medium"; Label = "pip 依赖缓存"; Path = (Join-Path $baseLocal "pip\cache"); Note = "下次装包需重新下载" },
    @{ Category = "dev-caches"; Risk = "medium"; Label = "uv 依赖缓存"; Path = (Join-Path $baseLocal "uv\cache"); Note = "Python uv 包缓存，可再生" },
    @{ Category = "dev-caches"; Risk = "medium"; Label = "npm 全局缓存"; Path = (Join-Path $baseRoaming "npm-cache"); Note = "Node.js 包缓存，可再生" },
    @{ Category = "ai-tools"; Risk = "medium"; Label = "WorkBuddy 客户端缓存"; Path = (Join-Path $baseRoaming "WorkBuddy\Cache"); Note = "仅统计客户端缓存，绝不碰知识库与配置" },
    @{ Category = "ai-tools"; Risk = "medium"; Label = "豆包客户端缓存"; Path = (Join-Path $baseLocal "Doubao\Cache"); Note = "仅统计客户端缓存，不动登录与对话" },
    @{ Category = "ai-tools"; Risk = "medium"; Label = "Codex 运行日志"; Path = (Join-Path $baseUser ".codex\log"); Note = "仅统计日志目录，绝不碰 auth.json" },
    @{ Category = "social-apps"; Risk = "report_only"; Label = "微信本地文件（只报不删）"; Path = (Join-Path $baseUser "Documents\WeChat Files"); Note = "包含聊天文件与图片，禁止脚本自动删除，建议在微信设置内迁移" },
    @{ Category = "social-apps"; Risk = "report_only"; Label = "飞书本地缓存（只报不删）"; Path = (Join-Path $baseLocal "Feishu"); Note = "办公软件缓存，建议在客户端内清理" }
)

$scanResults = @()
foreach ($t in $targets) {
    $stats = Get-SafeDirectoryStats -RootPath $t.Path
    if ($stats.Exists -and $stats.Bytes -gt 0) {
        $scanResults += [PSCustomObject]@{
            Category = $t.Category
            Risk = $t.Risk
            Label = $t.Label
            Path = $t.Path
            Bytes = $stats.Bytes
            SizeHuman = Format-Bytes -Bytes $stats.Bytes
            Files = $stats.Files
            Note = $t.Note
        }
    }
}
$scanResults = @($scanResults | Sort-Object -Property Bytes -Descending)

# 3. 个人大文件审计（只报不删）
$largeThreshold = [int64]$LargeFileMB * 1MB
$personalDirs = @(
    (Join-Path $baseUser "Downloads"),
    (Join-Path $baseUser "Desktop"),
    (Join-Path $baseUser "Videos")
)
$largeFiles = @()
foreach ($pDir in $personalDirs) {
    if (-not (Test-Path -LiteralPath $pDir)) { continue }
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($pDir)
    while ($stack.Count -gt 0) {
        $cur = $stack.Pop()
        try {
            $di = New-Object System.IO.DirectoryInfo($cur)
            if (($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            foreach ($f in $di.GetFiles()) {
                if ($f.Length -ge $largeThreshold) {
                    $largeFiles += [PSCustomObject]@{
                        Name = $f.Name
                        Path = $f.FullName
                        Bytes = $f.Length
                        SizeHuman = Format-Bytes -Bytes $f.Length
                        LastWrite = $f.LastWriteTime.ToString("yyyy-MM-dd")
                    }
                }
            }
            foreach ($sub in $di.GetDirectories()) {
                if (($sub.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                    $stack.Push($sub.FullName)
                }
            }
        } catch {}
    }
}
$largeFiles = @($largeFiles | Sort-Object -Property Bytes -Descending | Select-Object -First 20)

$lowRiskBytes = [int64](($scanResults | Where-Object { $_.Risk -eq "low" } | Measure-Object -Property Bytes -Sum).Sum)
$medRiskBytes = [int64](($scanResults | Where-Object { $_.Risk -eq "medium" } | Measure-Object -Property Bytes -Sum).Sum)

# 4. 导出 JSON
$jsonPath = Join-Path $OutputDir "c-drive-report.json"
$reportObj = [PSCustomObject]@{
    GeneratedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    SandboxMode = $isSandbox
    Disk = $diskInfo
    Summary = @{
        LowRiskHuman = Format-Bytes -Bytes $lowRiskBytes
        LowRiskBytes = $lowRiskBytes
        MediumRiskHuman = Format-Bytes -Bytes $medRiskBytes
        MediumRiskBytes = $medRiskBytes
        LargeFilesCount = $largeFiles.Count
    }
    Categories = $scanResults
    LargeFiles = $largeFiles
}
$reportObj | ConvertTo-Json -Depth 5 | Out-File -FilePath $jsonPath -Encoding UTF8

# 5. 生成交互式 HTML 报告
$htmlPath = Join-Path $OutputDir "c-drive-report.html"
$rowsHtml = ""
foreach ($item in $scanResults) {
    $badge = switch ($item.Risk) {
        "low" { '<span class="badge low">🟢 低风险可清</span>' }
        "medium" { '<span class="badge med">🟡 需确认</span>' }
        default { '<span class="badge ro">🔒 只报不删</span>' }
    }
    $rowsHtml += "<tr data-risk='$(Escape-Html $item.Risk)'><td>$badge</td><td><strong>$(Escape-Html $item.Label)</strong><div class='path'>$(Escape-Html $item.Path)</div></td><td>$(Escape-Html $item.Category)</td><td><strong>$(Escape-Html $item.SizeHuman)</strong></td><td>$($item.Files)</td><td>$(Escape-Html $item.Note)</td></tr>`n"
}
if ([string]::IsNullOrEmpty($rowsHtml)) {
    $rowsHtml = "<tr><td colspan='6' style='text-align:center;color:#64748b;'>未检测到明显占用目录</td></tr>"
}

$largeHtml = ""
foreach ($lf in $largeFiles) {
    $largeHtml += "<tr><td><strong>$(Escape-Html $lf.Name)</strong><div class='path'>$(Escape-Html $lf.Path)</div></td><td><strong>$(Escape-Html $lf.SizeHuman)</strong></td><td>$(Escape-Html $lf.LastWrite)</td><td>🔵 只报不删（请手动决定保留或移至 D 盘）</td></tr>`n"
}
if ([string]::IsNullOrEmpty($largeHtml)) {
    $largeHtml = "<tr><td colspan='4' style='text-align:center;color:#64748b;'>未发现大于 ${LargeFileMB} MB 的个人大文件</td></tr>"
}

$modeBadge = if ($isSandbox) { "🧪 沙盒演练模式" } else { "💻 真实只读扫描" }
$barColor = if ($diskInfo.UsedPercent -ge 85) { "#ef4444" } elseif ($diskInfo.UsedPercent -ge 70) { "#f59e0b" } else { "#10b981" }

$htmlContent = @"
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>C 盘空间体检报告 - c-drive-cleaner</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Microsoft YaHei", sans-serif; background: #f8fafc; color: #0f172a; margin: 0; padding: 24px; }
  .wrap { max-width: 1080px; margin: 0 auto; }
  .header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 20px; }
  .header h1 { margin: 0; font-size: 22px; }
  .pill { background: #e0f2fe; color: #0369a1; padding: 4px 12px; border-radius: 999px; font-size: 13px; font-weight: 600; }
  .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 16px; margin-bottom: 20px; }
  .card { background: #fff; border: 1px solid #e2e8f0; border-radius: 12px; padding: 16px; box-shadow: 0 1px 2px rgba(0,0,0,0.03); }
  .card .label { font-size: 13px; color: #64748b; margin-bottom: 6px; }
  .card .val { font-size: 22px; font-weight: 700; }
  .progress { height: 10px; background: #e2e8f0; border-radius: 999px; overflow: hidden; margin-top: 10px; }
  .progress > div { height: 100%; background: $barColor; width: $($diskInfo.UsedPercent)%; }
  .toolbar { display: flex; gap: 8px; margin-bottom: 12px; align-items: center; }
  .btn { border: 1px solid #cbd5e1; background: #fff; padding: 6px 12px; border-radius: 8px; cursor: pointer; font-size: 13px; }
  .btn.active { background: #0f172a; color: #fff; border-color: #0f172a; }
  table { width: 100%; border-collapse: collapse; background: #fff; border-radius: 12px; overflow: hidden; border: 1px solid #e2e8f0; margin-bottom: 24px; }
  th, td { text-align: left; padding: 12px 14px; border-bottom: 1px solid #f1f5f9; font-size: 13px; vertical-align: top; }
  th { background: #f8fafc; color: #475569; font-weight: 600; }
  .path { font-family: Consolas, monospace; font-size: 12px; color: #64748b; margin-top: 3px; word-break: break-all; }
  .badge { display: inline-block; padding: 2px 8px; border-radius: 6px; font-size: 12px; font-weight: 600; white-space: nowrap; }
  .badge.low { background: #dcfce7; color: #166534; }
  .badge.med { background: #fef9c3; color: #854d0e; }
  .badge.ro { background: #f1f5f9; color: #334155; }
  h2 { font-size: 17px; margin: 20px 0 10px; }
</style>
</head>
<body>
<div class="wrap">
  <div class="header">
    <div>
      <h1>C 盘空间体检报告</h1>
      <div style="font-size:13px;color:#64748b;margin-top:4px;">生成时间：$($reportObj.GeneratedAt) ｜ 扫描目标：$(Escape-Html $diskInfo.Drive)</div>
    </div>
    <span class="pill">$modeBadge</span>
  </div>

  <div class="grid">
    <div class="card">
      <div class="label">磁盘已用 / 总容量</div>
      <div class="val">$($diskInfo.UsedGB) GB / $($diskInfo.TotalGB) GB</div>
      <div class="progress"><div></div></div>
      <div style="font-size:12px;color:#64748b;margin-top:6px;">剩余可用：$($diskInfo.FreeGB) GB（已用 $($diskInfo.UsedPercent)%）</div>
    </div>
    <div class="card">
      <div class="label">🟢 低风险可安全清理</div>
      <div class="val" style="color:#16a34a;">$(Format-Bytes -Bytes $lowRiskBytes)</div>
      <div style="font-size:12px;color:#64748b;margin-top:6px;">系统临时文件与网页缓存</div>
    </div>
    <div class="card">
      <div class="label">🟡 中风险待确认项</div>
      <div class="val" style="color:#d97706;">$(Format-Bytes -Bytes $medRiskBytes)</div>
      <div style="font-size:12px;color:#64748b;margin-top:6px;">开发包缓存与 AI 工具缓存</div>
    </div>
  </div>

  <h2>1. 缓存与目录占用明细</h2>
  <div class="toolbar">
    <button class="btn active" onclick="filterRisk('all', this)">全部</button>
    <button class="btn" onclick="filterRisk('low', this)">🟢 仅看低风险</button>
    <button class="btn" onclick="filterRisk('medium', this)">🟡 仅看需确认</button>
    <button class="btn" onclick="filterRisk('report_only', this)">🔒 只报不删</button>
  </div>
  <table id="catTable">
    <thead><tr><th>风险等级</th><th>项目与路径</th><th>类别</th><th>占用空间</th><th>文件数</th><th>说明</th></tr></thead>
    <tbody>$rowsHtml</tbody>
  </table>

  <h2>2. 个人大文件审计（&ge; ${LargeFileMB} MB，永远只报不删）</h2>
  <table>
    <thead><tr><th>文件名与路径</th><th>大小</th><th>最后修改</th><th>处理原则</th></tr></thead>
    <tbody>$largeHtml</tbody>
  </table>
</div>
<script>
function filterRisk(risk, btn) {
  document.querySelectorAll('.toolbar .btn').forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  document.querySelectorAll('#catTable tbody tr').forEach(tr => {
    if (risk === 'all' || tr.dataset.risk === risk) { tr.style.display = ''; }
    else { tr.style.display = 'none'; }
  });
}
</script>
</body>
</html>
"@

$htmlContent | Out-File -FilePath $htmlPath -Encoding UTF8

Write-Output "SCAN_OK"
Write-Output "JSON_REPORT: $jsonPath"
Write-Output "HTML_REPORT: $htmlPath"
Write-Output "LOW_RISK: $(Format-Bytes -Bytes $lowRiskBytes) | MEDIUM_RISK: $(Format-Bytes -Bytes $medRiskBytes) | LARGE_FILES: $($largeFiles.Count)"
