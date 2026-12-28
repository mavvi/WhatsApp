@echo off
cd /d "%~dp0"
if exist "%~dp0nodejs\node.exe" set "PATH=%~dp0nodejs;%PATH%"
:: PM2'nin izole klasorunu tanimasi icin ev dizinini sabitliyoruz
set "PM2_HOME=%~dp0.pm2"
set "PM2_CMD=%~dp0node_modules\.bin\pm2.cmd"

if not exist "%PM2_CMD%" (
    echo [HATA] PM2 bulunamadi! Lutfen once kur.bat dosyasini calistirin.
    pause
    exit /b 1
)

if /i "%1"=="start"   goto START
if /i "%1"=="stop"    goto STOP
if /i "%1"=="status"  goto STATUS
if /i "%1"=="restart" goto RESTART
if /i "%1"=="log"     goto LOG
if /i "%1"=="update"  goto UPDATE

:: Parametre verilmediyse menu goster
:MENU
cls
echo  ==========================================
echo   WhatsApp Sunucu Yonetimi (PM2 Altyapisi)
echo  ==========================================
echo   [1] Sunucuyu Baslat (Start)
echo   [2] Sunucuyu Durdur (Stop)
echo   [3] Yeniden Baslat (Restart)
echo   [4] Anlik Durum Kontrolu (Status)
echo   [5] Canli Log Akisi (Logs)
echo   [6] Git + Paket Guncelle ve Yenile (Update)
echo   [0] Cikis
echo  ==========================================
set /p "secim= Seciminiz: "

if "%secim%"=="1" goto START
if "%secim%"=="2" goto STOP
if "%secim%"=="3" goto RESTART
if "%secim%"=="4" goto STATUS
if "%secim%"=="5" goto LOG
if "%secim%"=="6" goto UPDATE
if "%secim%"=="0" exit
goto END

:START
echo [*] WhatsApp sunucusu PM2 uzerinde baslatiliyor...
if exist "%~dp0ecosystem.config.js" (
    call "%PM2_CMD%" start "%~dp0ecosystem.config.js" --update-env
) else (
    call "%PM2_CMD%" start "%~dp0server.js" --name "whatsapp-api" --update-env
)
echo.
echo [+] Islemler hafizaya kaydediliyor...
call "%PM2_CMD%" save
goto END

:STOP
echo [*] WhatsApp sunucusu PM2 uzerinde durduruluyor...
call "%PM2_CMD%" stop "whatsapp-api"
goto END

:RESTART
echo [*] WhatsApp sunucusu yeniden baslatiliyor...
call "%PM2_CMD%" restart "whatsapp-api" --update-env
if errorlevel 1 call "%PM2_CMD%" start "%~dp0ecosystem.config.js" --update-env
goto END

:STATUS
echo [*] PM2 Mevcut Surec Durumlari:
echo.
call "%PM2_CMD%" status "whatsapp-api"
goto END

:LOG
echo [*] Canli Log Akisi (Ayrilmak icin CTRL+C basin, sunucu kapanmaz):
echo.
call "%PM2_CMD%" logs "whatsapp-api"
goto END

:UPDATE
echo [*] Git ve paket guncellemesi calistiriliyor...
echo.
call "%~dp0guncelle.bat" --auto
goto END

:END
if not "%1"=="" exit /b 0
echo.
echo Islem tamamlandi.
pause
goto MENU
