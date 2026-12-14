#requires -version 5.1
# 动画小镇一键停止器：只关掉本启动器拉起来的服务，不误伤其它程序。

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$Root = Split-Path -Parent $MyInvocation.MyCommand.Definition
$Proj = Join-Path $Root 'animation-town-main\xiangmu'
$FrontDir = Join-Path $Proj 'vue'
$ViewerDir = Join-Path $Root '3d-town-viewer'

$patterns = @(
    'springBootTest-0.0.1-SNAPSHOT.jar',
    'com.fenglin.springboottest.SpringBootTestApplication',
    'animation-town-前端',
    [regex]::Escape($FrontDir),
    'librecorsa-赛车',
    'http.server 18900'
)

Write-Host ''
Write-Host '  动画小镇 - 一键停止' -ForegroundColor Magenta
Write-Host ''

$procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue
$hits = @()
foreach ($p in $procs) {
    $cl = [string]$p.CommandLine
    if (-not $cl) { continue }
    foreach ($pat in $patterns) {
        if ($cl -match $pat) { $hits += $p; break }
    }
}

if ($hits.Count -eq 0) {
    Write-Host '  没有发现运行中的动画小镇服务。' -ForegroundColor Yellow
} else {
    foreach ($p in $hits) {
        $name = [string]$p.Name
        $id = [int]$p.ProcessId
        Write-Host ('  停止 ' + $name + ' (PID ' + $id + ')') -ForegroundColor Gray
        Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    }
    Write-Host ''
    Write-Host '  已停止全部服务。' -ForegroundColor Green
}

# 兜底：确认关键端口确实释放
foreach ($port in @(8081, 5173, 3000, 18900)) {
    $c = New-Object System.Net.Sockets.TcpClient
    $open = $false
    try {
        $iar = $c.BeginConnect('127.0.0.1', $port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(300, $false)) { $c.EndConnect($iar); $open = $true }
    } catch { } finally { $c.Close() }
    if ($open) { Write-Host ('  [!] 端口 ' + $port + ' 仍被占用，可能由其它程序持有。') -ForegroundColor Yellow }
}
Write-Host ''
