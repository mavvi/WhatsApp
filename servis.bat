@echo off
set "PATH=%~dp0nodejs;%PATH%"
:: PM2'nin izole klasörünü tanıması için ev dizinini sabitliyoruz
set "PM2_HOME=%~dp0.pm2"
set "PM2_CMD=%~dp0node_modules\.bin\pm2.cmd"

if "%1"=="start"   goto START
if "%1"=="stop"    goto STOP
if "%1"=="status"  goto STATUS
if "%1"=="restart" goto RESTART
if "%1"=="log"     goto LOG
if "%1"=="update"  goto UPDATE

:: Parametre verilmediyse menü göster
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
echo   [6] Guncelleme ve Bakim (Update)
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
:: Eğer uygulama listede varsa tetikler, yoksa sıfırdan ekler
call "%PM2_CMD%" start "%~dp0server.js" --name "whatsapp-api"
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
call "%PM2_CMD%" restart "whatsapp-api"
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
echo [*] Guncelleme ve bakim calistiriliyor...
echo.
call "%~dp0guncelle.bat" --auto
goto END

:END
echo.
echo Islem tamamlandi.
pause
goto MENU