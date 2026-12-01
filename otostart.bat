@echo off
cd /d "%~dp0"
if exist "%~dp0nodejs\node.exe" set "PATH=%~dp0nodejs;%PATH%"
:: PM2'nin yetki karmasasina girmemesi icin ev dizinini proje klasorune sabitliyoruz
set "PM2_HOME=%~dp0.pm2"
call "%~dp0node_modules\.bin\pm2.cmd" resurrect
