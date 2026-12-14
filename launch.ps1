#requires -version 5.1
# 动画小镇一键启动器（核心逻辑）
# 由同目录的「一键启动.bat」调用，不要直接双击本文件。

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$Root       = Split-Path -Parent $MyInvocation.MyCommand.Definition
$Proj       = Join-Path $Root 'animation-town-main\xiangmu'
$BackendDir = Join-Path $Proj 'springBootTest'
$FrontDir   = Join-Path $Proj 'vue'
$Jar        = Join-Path $BackendDir 'target\springBootTest-0.0.1-SNAPSHOT.jar'
$MVN        = Join-Path $Proj 'tools\apache-maven-3.9.16\bin\mvn.cmd'
$Settings   = Join-Path $Proj 'tools\settings.xml'
$SqlDir     = Join-Path $BackendDir 'src\main\resources\sql'
$ViewerDir  = Join-Path $Root '3d-town-viewer'
$DbUser     = 'root'
$DbPass     = '123456'
$FrontUrl   = 'http://localhost:5173'
$StartViewer = ($args -contains '-Viewer')

function Say([string]$msg, [string]$color = 'Gray') { Write-Host ('    ' + $msg) -ForegroundColor $color }
function Step([string]$msg) { Write-Host ''; Write-Host ('==> ' + $msg) -ForegroundColor Cyan }
function Ok([string]$msg) { Say ('[OK] ' + $msg) 'Green' }
function Warn([string]$msg) { Say ('[!]  ' + $msg) 'Yellow' }
function Fail([string]$msg) { Say ('[FAIL] ' + $msg) 'Red' }

function Test-Port([int]$port) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect('127.0.0.1', $port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(400, $false)) { $c.EndConnect($iar); return $true }
        return $false
    } catch { return $false } finally { $c.Close() }
}

function Wait-Port([int]$port, [int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-Port $port) { return $true }
        Start-Sleep -Milliseconds 800
    }
    return $false
}

function Find-MysqlExe {
    $cands = @(
        'C:\Program Files\MySQL\MySQL Server 8.4\bin\mysql.exe',
        'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
        'C:\Program Files\MySQL\MySQL Server 5.7\bin\mysql.exe',
        'C:\Program Files (x86)\MySQL\MySQL Server 5.7\bin\mysql.exe'
    )
    foreach ($p in $cands) { if (Test-Path $p) { return $p } }
    Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^MySQL' } | ForEach-Object {
        $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $_.Name
        $img = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).ImagePath
        if ($img) {
            $img = $img.Trim('"')
            $cand = Join-Path (Split-Path -Parent $img) 'mysql.exe'
            if (Test-Path $cand) { return $cand }
        }
    }
    $cmd = Get-Command mysql.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return ''
}

function Find-Npm {
    $cmd = Get-Command npm.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    $cands = @('C:\Program Files\nodejs\npm.cmd')
    $cands += @(Get-ChildItem (Join-Path $env:USERPROFILE '.workbuddy\binaries\node\versions\*\npm.cmd') -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    foreach ($p in $cands) { if (Test-Path $p) { return $p } }
    return ''
}

Write-Host ''
Write-Host '  ==========================================================' -ForegroundColor Magenta
Write-Host '   动画小镇 Animation Town - 一键启动' -ForegroundColor Magenta
Write-Host '  ==========================================================' -ForegroundColor Magenta
Write-Host ('   项目目录: ' + $Root) -ForegroundColor DarkGray

# ---------------------------------------------------------------- 1. MySQL
Step '1/6 检查 MySQL (3306)'
if (Test-Port 3306) {
    Ok 'MySQL 已经在运行'
} else {
    $svc = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^MySQL' -and $_.Name -notmatch 'Notifier' } | Select-Object -First 1
    if ($svc) {
        Say ('正在启动 MySQL 服务: ' + $svc.Name)
        net start $svc.Name 2>&1 | Out-Null
        if (Test-Port 3306) { Ok 'MySQL 服务已启动' }
        else { Fail ('MySQL 启动失败。请右键「一键启动.bat」→ 以管理员身份运行，或手动执行: net start ' + $svc.Name) }
    } else {
        Fail '未找到 MySQL 服务，请确认 MySQL 已安装'
    }
}

# ---------------------------------------------------------------- 2. 数据库
Step '2/6 检查数据库（首次会自动建库导入）'
$mysqlExe = Find-MysqlExe
if (-not (Test-Port 3306)) {
    Warn 'MySQL 未运行，跳过数据库检查'
} elseif (-not $mysqlExe) {
    Warn '未找到 mysql.exe，跳过（若数据库已存在不影响使用）'
} else {
    $probe = '"' + $mysqlExe + '" -u' + $DbUser + ' -p' + $DbPass + ' -D animation_town -e "SELECT 1 FROM town_user LIMIT 1;"'
    $dbReady = $false
    try { $null = cmd.exe /c $probe 2>$null; if ($LASTEXITCODE -eq 0) { $dbReady = $true } } catch { }
    if ($dbReady) {
        Ok '数据库 animation_town 已就绪'
    } else {
        Say '首次运行，正在建库并导入数据...'
        $files = @('animation_town.sql', 'animation_town_data.sql', 'town_admin.sql', 'town_friend.sql', 'town_friend_request.sql', 'town_message.sql', 'town_user_avatar.sql')
        foreach ($f in $files) {
            $fp = Join-Path $SqlDir $f
            if (-not (Test-Path $fp)) { continue }
            if ($f -eq 'animation_town.sql') {
                $line = '"' + $mysqlExe + '" -u' + $DbUser + ' -p' + $DbPass + ' --default-character-set=utf8mb4 < "' + $fp + '"'
            } else {
                $line = '"' + $mysqlExe + '" -u' + $DbUser + ' -p' + $DbPass + ' -D animation_town --default-character-set=utf8mb4 < "' + $fp + '"'
            }
            $null = cmd.exe /c $line 2>$null
            Say ($f + ' -> ' + $(if ($LASTEXITCODE -eq 0) { 'done' } else { 'skip/see log' })) 'DarkGray'
        }
        if (Test-Path $SqlDir) { Ok '数据库导入完成' }
    }
}

# ---------------------------------------------------------------- 3. 后端
Step '3/6 后端 Spring Boot (8081)'
if (Test-Port 8081) {
    Ok '后端已经在运行'
} else {
    if (-not (Test-Path $Jar)) {
        Say '首次运行，正在打包后端（约 10 秒）...'
        if (Test-Path $MVN) {
            Push-Location $BackendDir
            & $MVN -s $Settings -q -DskipTests package 2>&1 | Out-Null
            Pop-Location
        } else {
            Fail '未找到项目自带 Maven，无法打包后端'
        }
    }
    if (Test-Path $Jar) {
        $javaExe = Join-Path $env:JAVA_HOME 'bin\java.exe'
        if (-not (Test-Path $javaExe)) { $javaExe = 'java' }
        $argsLine = '-jar "' + $Jar + '" --server.port=8081'
        Start-Process -FilePath $javaExe -ArgumentList $argsLine -WorkingDirectory $BackendDir -WindowStyle Minimized
        if (Wait-Port 8081 90) { Ok '后端已启动' } else { Fail '后端启动超时，请查看最小化的「后端」窗口日志' }
    } else {
        Fail '后端 jar 不存在且打包失败'
    }
}

# ---------------------------------------------------------------- 4. 前端
Step '4/6 前端 Vite (5173)'
if (Test-Port 5173) {
    Ok '前端已经在运行'
} else {
    $npm = Find-Npm
    if (-not $npm) {
        Fail '未找到 npm，请先安装 Node.js: https://nodejs.org'
    } else {
        $env:PATH = (Split-Path -Parent $npm) + ';' + $env:PATH
        if (-not (Test-Path (Join-Path $FrontDir 'node_modules'))) {
            Say '首次运行，正在安装前端依赖（约 1 分钟）...'
            Push-Location $FrontDir
            & $npm install --registry=https://registry.npmmirror.com --no-audit --no-fund 2>&1 | Out-Null
            Pop-Location
        }
        $cmdLine = 'title animation-town-前端 && cd /d "' + $FrontDir + '" && call "' + $npm + '" run dev'
        Start-Process -FilePath 'cmd.exe' -ArgumentList ('/k ' + $cmdLine) -WorkingDirectory $FrontDir -WindowStyle Minimized
        if (Wait-Port 5173 60) { Ok '前端已启动' } else { Fail '前端启动超时，请查看最小化的「前端」窗口' }
    }
}

# ---------------------------------------------------------------- 5. 赛车游戏（可选）
Step '5/6 赛车游戏 LibreCorsa (3000)'
$gameDir = $env:LIBRECORSA_DIR
if (-not $gameDir) {
    $searchRoots = @(
        (Join-Path $env:USERPROFILE 'Downloads'),
        (Join-Path $env:USERPROFILE 'Desktop'),
        (Join-Path $env:USERPROFILE 'Documents'),
        (Split-Path -Parent $Root),
        'D:\workSpace'
    )
    foreach ($r in $searchRoots) {
        if (-not (Test-Path $r)) { continue }
        $cands = @(Get-ChildItem -Path $r -Directory -Filter 'librecorsa*' -ErrorAction SilentlyContinue)
        foreach ($c in $cands) {
            if (Test-Path (Join-Path $c.FullName 'package.json')) { $gameDir = $c.FullName; break }
            $sub = Get-ChildItem -Path $c.FullName -Directory -Filter 'librecorsa*' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($sub -and (Test-Path (Join-Path $sub.FullName 'package.json'))) { $gameDir = $sub.FullName; break }
        }
        if ($gameDir) { break }
    }
}
if (-not $gameDir) { $gameDir = 'C:\Users\Administrator\Downloads\librecorsa-main\librecorsa-main' }
if (-not (Test-Path (Join-Path $gameDir 'package.json'))) {
    Warn '未找到赛车游戏源码，跳过（不影响主站使用）'
} elseif (Test-Port 3000) {
    Ok '赛车游戏已经在运行'
} else {
    $env:NEXT_PUBLIC_BASE_PATH = '/librecorsa'
    $env:NEXT_DEV_ORIGINS = 'localhost:5173,127.0.0.1:5173'
    $cmdLine = 'title librecorsa-赛车 && cd /d "' + $gameDir + '" && set NEXT_PUBLIC_BASE_PATH=/librecorsa&& set NEXT_DEV_ORIGINS=localhost:5173,127.0.0.1:5173&& call npm run dev -- --hostname 0.0.0.0 --port 3000'
    Start-Process -FilePath 'cmd.exe' -ArgumentList ('/k ' + $cmdLine) -WorkingDirectory $gameDir -WindowStyle Minimized
    Ok '赛车游戏已启动（首次运行需下载依赖，稍等）'
}

# ---------------------------------------------------------------- 5b. 独立 3D 查看器（可选）
if ($StartViewer -and (Test-Path (Join-Path $ViewerDir 'viewer_combined.html'))) {
    Step '5b 独立 3D 小镇查看器 (18900)'
    if (Test-Port 18900) {
        Ok '3D 查看器已经在运行'
    } else {
        $py = Get-Command python.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($py) {
            $cmdLine = 'title 3D小镇查看器 && cd /d "' + $ViewerDir + '" && call "' + $py.Source + '" -m http.server 18900 --bind 127.0.0.1'
            Start-Process -FilePath 'cmd.exe' -ArgumentList ('/k ' + $cmdLine) -WorkingDirectory $ViewerDir -WindowStyle Minimized
            Ok '3D 查看器已启动: http://localhost:18900/viewer_combined.html'
        } else {
            Warn '未找到 Python，跳过独立 3D 查看器'
        }
    }
}

# ---------------------------------------------------------------- 6. 浏览器
Step '6/6 打开浏览器'
if (Test-Port 5173) {
    Start-Process $FrontUrl
    Ok ('已打开 ' + $FrontUrl)
} else {
    Fail '前端未启动，浏览器未打开。请检查上面的报错。'
}

Write-Host ''
Write-Host '  ==========================================================' -ForegroundColor Magenta
Write-Host '   启动完成' -ForegroundColor Magenta
Write-Host '  ==========================================================' -ForegroundColor Magenta
Say '服务窗口已最小化到任务栏，请勿关闭。'
Say '要停止全部服务：双击同目录的「一键停止.bat」。'
Say '想额外打开独立 3D 查看器：用「一键启动.bat -Viewer」方式运行。'
Write-Host ''
