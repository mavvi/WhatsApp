@echo off
:: Yönetici yetkisi kontrolü
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo.
    echo [HATA] Bu betik Windows Gorev Zamanlayicisina erisecegi icin yonetici yetkisi gerektirir!
    echo Lutfen bu dosyaya sag tiklayip "Yonetici Olarak Calistir" secenegini secin.
    echo.
    pause
    exit /b
)

set "PATH=%~dp0nodejs;%PATH%"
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
:: Gorev zamanlayici tetiklendiginde PM2_HOME degiskenini de okuyarak dogru klasorden resurrect yapacak
schtasks /create /tn "WhatsApp_API_AutoStart" /sc ONSTART /ru "SYSTEM" /tr "cmd.exe /c set PM2_HOME=%~dp0.pm2 && %~dp0otostart.bat" /f

echo.
echo ===================================================
echo   ISLEM TAMAMLANDI! 
echo   Gorev izole edilerek basariyla olusturuldu.
echo ===================================================
echo.
pause