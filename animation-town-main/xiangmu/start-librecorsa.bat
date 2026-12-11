@echo off
setlocal

rem LibreCorsa dev server for the Animation Town game hall.
rem Override LIBRECORSA_DIR if the source is checked out somewhere else.
set "GAME_DIR=C:\Users\Administrator\Downloads\librecorsa-main\librecorsa-main"
if not "%LIBRECORSA_DIR%"=="" set "GAME_DIR=%LIBRECORSA_DIR%"

if not exist "%GAME_DIR%\package.json" (
  echo [ERROR] LibreCorsa source not found: %GAME_DIR%
  echo Set LIBRECORSA_DIR to the folder containing package.json.
  pause
  exit /b 1
)

where npm >nul 2>&1
if errorlevel 1 set "PATH=C:\Users\Administrator\.workbuddy\binaries\node\versions\22.22.2-2;%PATH%"

cd /d "%GAME_DIR%"

rem Match the Vite /librecorsa proxy so Next.js routes and assets Resolve.
set "NEXT_PUBLIC_BASE_PATH=/librecorsa"
set "NEXT_DEV_ORIGINS=localhost:5173,127.0.0.1:5173"

if not exist "node_modules" (
  echo Installing LibreCorsa dependencies...
  call npm ci --no-audit --no-fund
  if errorlevel 1 (
    echo [ERROR] Failed to install LibreCorsa dependencies.
    pause
    exit /b 1
  )
)

echo Starting LibreCorsa at http://localhost:3000/librecorsa/play
call npm run dev -- --hostname 0.0.0.0 --port 3000
