@echo off
setlocal
cd /d "%~dp0"

:: Yerel nodejs klasoru varsa onu, yoksa sisteme kurulu Node.js'i kullan
if exist "%~dp0nodejs\node.exe" (
    set "PATH=%~dp0nodejs;%PATH%"
    set "NODE_EXE=%~dp0nodejs\node.exe"
    set "NPM_CMD=%~dp0nodejs\npm.cmd"
) else (
    where node >nul 2>&1
    if errorlevel 1 (
        echo.
        echo [HATA] Node.js bulunamadi!
        echo Lutfen https://nodejs.org adresinden Node.js LTS surumunu kurun
        echo veya tasinabilir nodejs klasorunu bu dizine kopyalayin.
        echo.
        pause
        exit /b 1
    )
    set "NODE_EXE=node"
    set "NPM_CMD=npm"
)

echo ===================================================
echo   WhatsApp API - Kurulum
echo ===================================================
echo.
echo [*] Node Versiyonu:
"%NODE_EXE%" -v

if /i "%1"=="--clean" (
    if exist "%~dp0node_modules" (
        echo [*] Eski moduller temizleniyor...
        rd /s /q "%~dp0node_modules"
    )
)

echo.
echo [*] Kutuphaneler kuruluyor (PM2 dahil)...
call "%NPM_CMD%" install --no-audit --no-fund
if errorlevel 1 (
    echo.
    echo [HATA] npm install basarisiz oldu!
    pause
    exit /b 1
)

echo.
if not exist "%~dp0.env" (
    if exist "%~dp0.env.example" (
        copy "%~dp0.env.example" "%~dp0.env" >nul
        echo [+] Varsayilan .env dosyasi olusturuldu ^(PORT ve GITHUB_TOKEN buradan ayarlanabilir^).
    )
)

echo.
echo [+] Kurulum tamamlandi!
echo [*] Otomatik baslangic servisi icin servis_kur.bat dosyasini Yonetici olarak calistirin.
echo.
pause
exit /b 0
