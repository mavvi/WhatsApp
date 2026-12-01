@echo off
setlocal enabledelayedexpansion
set "PATH=%~dp0nodejs;%PATH%"
set "PM2_HOME=%~dp0.pm2"
set "PM2_CMD=%~dp0node_modules\.bin\pm2.cmd"
set "AUTO_MODE=0"
if /i "%1"=="--auto" set "AUTO_MODE=1"
if /i "%1"=="--schedule" goto SCHEDULE

cd /d "%~dp0"

echo ===================================================
echo   WhatsApp API - Otomatik Guncelleme ve Bakim
echo ===================================================
echo.

set "NEEDS_RESTART=0"

:: 1. Mevcut ve son uyumlu Baileys surumunu karsilastir (sadece 7.x icinde guvenli guncelleme)
for /f "delims=" %%i in ('"%~dp0nodejs\node.exe" -e "try{console.log(require('./node_modules/@whiskeysockets/baileys/package.json').version)}catch(e){console.log('yok')}"') do set "CUR_VER=%%i"
for /f "delims=" %%i in ('"%~dp0nodejs\npm.cmd" view @whiskeysockets/baileys version 2^>nul') do set "LAT_VER=%%i"

echo [*] Mevcut Baileys surumu : %CUR_VER%
echo [*] En son Baileys surumu : %LAT_VER%

if "%LAT_VER%"=="" (
    echo [!] npm uzerinden surum bilgisi alinamadi (internet/erisim kontrol edin).
) else (
    for /f "delims=" %%r in ('"%~dp0nodejs\node.exe" -e "const cur='%CUR_VER%', lat='%LAT_VER%'; const latMajor=parseInt(lat.split('.')[0],10); console.log((cur!==lat && latMajor===7)?'UPDATE':'SKIP');"') do set "ACT=%%r"
    if "!ACT!"=="UPDATE" (
        echo [*] Yeni uyumlu Baileys surumu yukleniyor: @whiskeysockets/baileys@%LAT_VER% ...
        call "%~dp0nodejs\npm.cmd" install @whiskeysockets/baileys@%LAT_VER% --no-audit --no-fund
        if !errorlevel! equ 0 (
            echo [+] Baileys basariyla guncellendi.
            set "NEEDS_RESTART=1"
        ) else (
            echo [HATA] Baileys guncellemesi basarisiz oldu.
        )
    ) else (
        echo [+] Baileys zaten guncel veya farkli ana surum (manuel kontrol gerekir).
    )
)

:: 2. PM2 loglari 5 MB ustundeyse temizle (disk sisimini onle)
"%~dp0nodejs\node.exe" -e "const fs=require('fs'),p=require('path'),d=p.join(process.cwd(),'.pm2','logs');if(fs.existsSync(d)){for(const f of fs.readdirSync(d)){const fp=p.join(d,f);try{const s=fs.statSync(fp);if(s.size>5*1024*1024){fs.truncateSync(fp,0);console.log('[+] Buyuk log temizlendi:',f);}}catch(e){}}}"

:: 3. server.js sozdizimi dogrulamasi ve gerekirse yeniden baslatma
if "%NEEDS_RESTART%"=="1" (
    echo [*] server.js kontrol ediliyor...
    "%~dp0nodejs\node.exe" --check "%~dp0server.js"
    if !errorlevel! equ 0 (
        echo [*] whatsapp-api servisi yeniden baslatiliyor...
        call "%PM2_CMD%" restart "whatsapp-api"
        echo [+] Guncelleme tamamlandi ve servis yeniden baslatildi.
    ) else (
        echo [HATA] server.js sozdizimi hatasi! Servis yeniden baslatilmadi.
    )
) else (
    echo [+] Servis yeniden baslatmaya gerek yok.
)

if "%AUTO_MODE%"=="0" (
    echo.
    pause
)
exit /b 0

:SCHEDULE
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo [HATA] Otomatik guncelleme gorevi olusturmak icin Yonetici yetkisi gerekir!
    pause
    exit /b 1
)
echo [*] Haftalik otomatik guncelleme gorevi olusturuluyor (Her Pazar 04:00)...
schtasks /create /tn "WhatsApp_API_AutoUpdate" /sc WEEKLY /d SUN /st 04:00 /ru "SYSTEM" /tr "cmd.exe /c \"%~dp0guncelle.bat\" --auto" /f
echo [+] Zamanlanmis gorev olusturuldu: WhatsApp_API_AutoUpdate
pause
exit /b 0

