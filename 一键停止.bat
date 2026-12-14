@echo off
chcp 65001 >nul
title 动画小镇 - 一键停止
cd /d "%~dp0"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1"

echo.
pause >nul
