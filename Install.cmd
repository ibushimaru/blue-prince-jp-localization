@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %*
if errorlevel 1 (
    echo Installation failed. See the message above.
    pause
    exit /b 1
)
echo.
pause
