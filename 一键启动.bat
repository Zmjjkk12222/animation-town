@echo off
chcp 65001 >nul
title 动画小镇 - 一键启动
cd /d "%~dp0"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch.ps1" %*

echo.
echo  启动器执行完毕。后端 / 前端 / 游戏服务在最小化的窗口里运行。
echo  按任意键关闭本窗口（不会关闭服务）。
pause >nul
