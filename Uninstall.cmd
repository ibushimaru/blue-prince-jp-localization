@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" -Uninstall
if errorlevel 1 (
    pause
    exit /b 1
)
echo.
pause
