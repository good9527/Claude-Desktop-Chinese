@echo off
chcp 65001 >nul
setlocal
echo ==========================================
echo   Claude Chinese Patch - INSTALL
echo ==========================================
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
