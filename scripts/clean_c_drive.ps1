<#
.SYNOPSIS
    按白名单类别安全清理 C 盘缓存。默认仅执行 Dry-Run 预览，必须显式传入 -Execute 才会删除。
    绝不接受任意 -Path 参数，绝不清理个人文件与社交软件主目录。支持 -TestRoot 沙盒测试。
#>
param(
    [string[]]$Categories = @("temp"),
    [int]$OlderThanDays = 0,
    [switch]$Execute,
    [string]$TestRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Format-Bytes {
    param([int64]$Bytes)
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N2} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

$isSandbox = -not [string]::IsNullOrWhiteSpace($TestRoot)
if ($isSandbox) {
    $baseUser = Join-Path $TestRoot "UserProfile"
    $baseLocal = Join-Path $TestRoot "LocalAppData"
    $baseRoaming = Join-Path $TestRoot "RoamingAppData"
    $baseWinTemp = Join-Path $TestRoot "WindowsTemp"
    $baseTemp = Join-Path $TestRoot "UserTemp"
} else {
    $baseUser = $env:USERPROFILE
    $baseLocal = $env:LOCALAPPDATA
    $baseRoaming = $env:APPDATA
    $baseWinTemp = "C:\Windows\Temp"
    $baseTemp = $env:TEMP
}

# 严格白名单映射（不包含 social-apps 及个人文档/下载/桌面目录）
$allowedMap = @{
    "temp" = @($baseTemp, $baseWinTemp)
    "browser-cache" = @(
        (Join-Path $baseLocal "Google\Chrome\User Data\Default\Cache"),
        (Join-Path $baseLocal "Microsoft\Edge\User Data\Default\Cache")
    )
    "dev-caches" = @(
        (Join-Path $baseLocal "pip\cache"),
        (Join-Path $baseLocal "uv\cache"),
        (Join-Path $baseRoaming "npm-cache")
    )
    "ai-tools" = @(
        (Join-Path $baseRoaming "WorkBuddy\Cache"),
        (Join-Path $baseLocal "Doubao\Cache"),
        (Join-Path $baseUser ".codex\log")
    )
}

$cutoff = (Get-Date).AddDays(-1 * $OlderThanDays)
$candidateFiles = New-Object System.Collections.Generic.List[object]
$skippedNotes = New-Object System.Collections.Generic.List[string]

$expandedCats = @()
foreach ($raw in $Categories) {
    foreach ($part in ($raw -split ',')) {
        $trimmed = $part.Trim().ToLower()
        if (-not [string]::IsNullOrWhiteSpace($trimmed)) {
            $expandedCats += $trimmed
        }
    }
}

foreach ($c in $expandedCats) {
    if (-not $allowedMap.ContainsKey($c)) {
        $skippedNotes.Add("忽略未授权或不支持的类别: $c")
        continue
    }

    if ($c -eq "browser-cache" -and (-not $isSandbox) -and $Execute) {
        $running = Get-Process -Name "chrome", "msedge" -ErrorAction SilentlyContinue
        if ($running) {
            $skippedNotes.Add("检测到 Chrome 或 Edge 正在运行，已安全跳过 browser-cache（不强杀进程）")
            continue
        }
    }

    foreach ($root in $allowedMap[$c]) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($root)

        while ($stack.Count -gt 0) {
            $cur = $stack.Pop()
            try {
                $di = New-Object System.IO.DirectoryInfo($cur)
                if (($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                foreach ($f in $di.GetFiles()) {
                    if ($OlderThanDays -le 0 -or $f.LastWriteTime -le $cutoff) {
                        $candidateFiles.Add([PSCustomObject]@{
                            Category = $c
                            Path = $f.FullName
                            Bytes = $f.Length
                        })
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
}

$totalCandBytes = [int64]0
if ($candidateFiles.Count -gt 0) {
    $totalCandBytes = [int64](($candidateFiles | Measure-Object -Property Bytes -Sum).Sum)
}
$modeLabel = if ($Execute) { "EXECUTE (真实清理)" } else { "DRY-RUN (仅预览，未删除任何文件)" }

Write-Output "=== c-drive-cleaner: $modeLabel ==="
if ($isSandbox) { Write-Output "SandboxRoot: $TestRoot" }
Write-Output "SelectedCategories: $($Categories -join ', ')"
Write-Output "CandidateFiles: $($candidateFiles.Count) | EstimatedSize: $(Format-Bytes -Bytes $totalCandBytes)"

foreach ($note in $skippedNotes) {
    Write-Output "NOTE: $note"
}

if (-not $Execute) {
    Write-Output "--- Preview (Top 10) ---"
    $candidateFiles | Select-Object -First 10 | ForEach-Object {
        Write-Output "  [$($_.Category)] $(Format-Bytes -Bytes $_.Bytes) - $($_.Path)"
    }
    Write-Output "提示：如需真正执行清理，请确认后追加 -Execute 参数。"
    exit 0
}

$freeBefore = if (-not $isSandbox) { ([System.IO.DriveInfo]::new("C")).AvailableFreeSpace } else { 0 }

$deletedCount = 0
$deletedBytes = [int64]0
$failedCount = 0

foreach ($item in $candidateFiles) {
    try {
        Remove-Item -LiteralPath $item.Path -Force -ErrorAction Stop
        $deletedCount++
        $deletedBytes += $item.Bytes
    } catch {
        $failedCount++
    }
}

$freeAfter = if (-not $isSandbox) { ([System.IO.DriveInfo]::new("C")).AvailableFreeSpace } else { 0 }

Write-Output "--- Execution Result ---"
Write-Output "DeletedFiles: $deletedCount | FailedOrLocked: $failedCount"
Write-Output "DeletedSum: $(Format-Bytes -Bytes $deletedBytes)"
if (-not $isSandbox) {
    $realGain = [math]::Max([int64]0, [int64]($freeAfter - $freeBefore))
    Write-Output "RealDiskFreeBefore: $(Format-Bytes -Bytes $freeBefore)"
    Write-Output "RealDiskFreeAfter:  $(Format-Bytes -Bytes $freeAfter)"
    Write-Output "RealDiskRecovered:  $(Format-Bytes -Bytes $realGain)"
}
