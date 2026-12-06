@echo off
setlocal
set "VARIANT=%~1"
if "%VARIANT%"=="" set "VARIANT=KSU"
if /I "%VARIANT%"=="setup" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup_offline_wsl.ps1"
    exit /b %ERRORLEVEL%
)
set "EXTRA="
if /I "%VARIANT%"=="--clean" (
    set "VARIANT=KSU"
    set "EXTRA=-Clean"
)
if /I "%VARIANT%"=="-Clean" (
    set "VARIANT=KSU"
    set "EXTRA=-Clean"
)
if /I "%~2"=="--clean" set "EXTRA=-Clean"
if /I "%~2"=="-Clean" set "EXTRA=-Clean"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0compile_offline.ps1" -Variant "%VARIANT%" %EXTRA%
exit /b %ERRORLEVEL%
