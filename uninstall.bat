@echo off
chcp 65001 >nul
setlocal
echo ==========================================
echo   Claude Chinese Patch - UNINSTALL
echo ==========================================
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" %*
echo.
pause
