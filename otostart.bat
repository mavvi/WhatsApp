@echo off
set "PATH=%~dp0nodejs;%PATH%"
:: PM2'nin yetki karmasasina girmemesi icin ev dizinini proje klasorune ekiyoruz
set "PM2_HOME=%~dp0.pm2"
call "%~dp0node_modules\.bin\pm2.cmd" resurrect