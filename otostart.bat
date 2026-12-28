@echo off
cd /d "%~dp0"
set "PM2_HOME=%~dp0.pm2"
if exist "%~dp0nodejs\node.exe" set "PATH=%~dp0nodejs;%PATH%"
:: Tum acilis mantigi autostart.ps1 icinde: saglik kontrolu + PM2 baslatma + log
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0autostart.ps1"
exit /b %ERRORLEVEL%
