@echo off
cd /d "%~dp0"

:: Yonetici yetkisi kontrolu
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo.
    echo [HATA] Bu betik Windows Gorev Zamanlayicisina erisecegi icin yonetici yetkisi gerektirir!
    echo Lutfen bu dosyaya sag tiklayip "Yonetici Olarak Calistir" secenegini secin.
    echo.
    pause
    exit /b 1
)

if exist "%~dp0nodejs\node.exe" (
    set "PATH=%~dp0nodejs;%PATH%"
) else (
    where node >nul 2>&1
    if errorlevel 1 (
        echo [HATA] Node.js bulunamadi! Once Node.js kurun ve kur.bat calistirin.
        pause
        exit /b 1
    )
)

if not exist "%~dp0node_modules\.bin\pm2.cmd" (
    echo [HATA] PM2 bulunamadi! Lutfen once kur.bat dosyasini calistirin.
    pause
    exit /b 1
)

:: PM2 Ev Dizinini Sabitliyoruz
set "PM2_HOME=%~dp0.pm2"

echo ===================================================
echo   WHATSAPP API - WINDOWS OTOMATIK BASLANGIC AYARI
echo ===================================================
echo.

echo [1/3] Arka plandaki eski PM2 surecleri temizleniyor...
call "%~dp0node_modules\.bin\pm2.cmd" kill >nul 2>&1

echo.
echo [2/3] WhatsApp API Uygulamasi Izole PM2 Uzerinde Baslatiliyor...
call "%~dp0node_modules\.bin\pm2.cmd" start "%~dp0server.js" --name "whatsapp-api"
call "%~dp0node_modules\.bin\pm2.cmd" save

echo.
echo [3/3] Windows Gorev Zamanlayicisina Otomatik Baslangic Komutu Ekleniyor...
schtasks /create /tn "WhatsApp_API_AutoStart" /sc ONSTART /ru "SYSTEM" /tr "cmd.exe /c set PM2_HOME=%~dp0.pm2 && \"%~dp0otostart.bat\"" /f

echo.
echo ===================================================
echo   ISLEM TAMAMLANDI!
echo   Gorev izole edilerek basariyla olusturuldu.
echo ===================================================
echo.
pause
