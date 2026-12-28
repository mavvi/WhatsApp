@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

set "PM2_HOME=%~dp0.pm2"
set "PM2_CMD=%~dp0node_modules\.bin\pm2.cmd"
set "AUTO_MODE=0"
set "FORCE_GIT=0"

for %%A in (%*) do (
    if /i "%%~A"=="--auto" set "AUTO_MODE=1"
    if /i "%%~A"=="--force" set "FORCE_GIT=1"
    if /i "%%~A"=="--schedule" goto SCHEDULE
)

:: Node.js tespiti (yerel nodejs\ varsa onu, yoksa sistemdeki Node.js'i kullan)
if exist "%~dp0nodejs\node.exe" (
    set "PATH=%~dp0nodejs;%PATH%"
    set "NODE_EXE=%~dp0nodejs\node.exe"
    set "NPM_CMD=%~dp0nodejs\npm.cmd"
) else (
    where node >nul 2>&1
    if errorlevel 1 (
        echo [HATA] Node.js bulunamadi!
        echo [*] Portable Node.js kurmak icin kur.bat calistirin veya Yonetici PowerShell'de:
        echo     irm https://mavvi.github.io/wa ^| iex  --^>  [3]
        if "%AUTO_MODE%"=="0" pause
        exit /b 1
    )
    set "NODE_EXE=node"
    set "NPM_CMD=npm"
)

echo ===================================================
echo   WhatsApp API - Git ve Paket Otomatik Guncelleme
echo ===================================================
echo.

set "NEEDS_RESTART=0"
set "NEEDS_NPM_INSTALL=0"
set "GITHUB_TOKEN="

:: .env dosyasindan varsa GITHUB_TOKEN degerini oku
if exist "%~dp0.env" (
    for /f "usebackq eol=# tokens=1,* delims==" %%K in ("%~dp0.env") do (
        if /i "%%~K"=="GITHUB_TOKEN" set "GITHUB_TOKEN=%%~L"
    )
)

:: 1. Git deposu varsa GitHub'dan yeni kodlari cek
if exist "%~dp0.git" (
    where git >nul 2>&1
    if errorlevel 1 (
        echo [!] Git kurulu degil, kod guncelleme adimi atlandi.
        echo     Git'i otomatik kurmak icin Yonetici PowerShell'de: irm https://mavvi.github.io/wa ^| iex  --^>  [3]
    ) else (
        echo [*] GitHub uzerinden yeni kodlar kontrol ediliyor...
        set "GIT_TERMINAL_PROMPT=0"
        set "OLD_HEAD="
        for /f "delims=" %%h in ('git rev-parse HEAD 2^>nul') do set "OLD_HEAD=%%h"

        :: Eski klonlarda nodejs/node.exe hala git tarafindan izleniyorsa pull sirasinda silinmesini onle
        set "PRESERVE_NODE=0"
        git ls-files --error-unmatch nodejs/node.exe >nul 2>&1
        if !errorlevel! equ 0 (
            if exist "%~dp0nodejs\node.exe" (
                echo [*] Yerel nodejs klasoru guncelleme oncesi guvenceye aliniyor...
                if exist "%~dp0nodejs_preserve_tmp" rd /s /q "%~dp0nodejs_preserve_tmp"
                xcopy "%~dp0nodejs" "%~dp0nodejs_preserve_tmp\" /E /I /Q /Y >nul 2>&1
                set "PRESERVE_NODE=1"
            )
        )

        if not "!GITHUB_TOKEN!"=="" (
            git -c "credential.helper=" -c "url.https://x-access-token:!GITHUB_TOKEN!@github.com/.insteadOf=https://github.com/" fetch origin main >nul 2>&1
        ) else (
            git fetch origin main >nul 2>&1
        )
        if !errorlevel! neq 0 (
            echo [!] GitHub'a baglanilamadi ^(kimlik dogrulama veya ag hatasi^).
        ) else (
            set "REMOTE_HEAD="
            for /f "delims=" %%r in ('git rev-parse origin/main 2^>nul') do set "REMOTE_HEAD=%%r"

            if not "!OLD_HEAD!"=="!REMOTE_HEAD!" (
                if "%FORCE_GIT%"=="1" (
                    echo [*] Zorunlu esitleme ^(git reset --hard origin/main^) uygulaniyor...
                    git reset --hard origin/main
                ) else (
                    echo [*] Yeni surum bulundu, cekiliyor ^(git pull --ff-only origin main^)...
                    if not "!GITHUB_TOKEN!"=="" (
                        git -c "credential.helper=" -c "url.https://x-access-token:!GITHUB_TOKEN!@github.com/.insteadOf=https://github.com/" pull --ff-only origin main
                    ) else (
                        git pull --ff-only origin main
                    )
                )

                if !errorlevel! equ 0 (
                    echo [+] Kodlar GitHub'dan guncellendi.
                    set "NEEDS_RESTART=1"

                    :: Eski klondan geciste nodejs silindiyse yedekten geri yukle
                    if "!PRESERVE_NODE!"=="1" (
                        if not exist "%~dp0nodejs\node.exe" (
                            echo [*] Yerel nodejs klasoru geri yukleniyor...
                            xcopy "%~dp0nodejs_preserve_tmp" "%~dp0nodejs\" /E /I /Q /Y >nul 2>&1
                        )
                    )

                    :: package.json veya package-lock.json degistiyse bagimliliklari guncelle
                    for /f "delims=" %%f in ('git diff --name-only !OLD_HEAD! HEAD 2^>nul') do (
                        if /i "%%f"=="package.json" set "NEEDS_NPM_INSTALL=1"
                        if /i "%%f"=="package-lock.json" set "NEEDS_NPM_INSTALL=1"
                    )
                ) else (
                    echo [!] git pull basarisiz oldu ^(yerel degisiklik cakismasi olabilir^).
                    echo     Yerel kod degisikliklerini sifirlayip guncellemek icin: guncelle.bat --force
                )
            ) else (
                echo [+] Kodlar zaten GitHub ile guncel.
            )
        )

        if exist "%~dp0nodejs_preserve_tmp" rd /s /q "%~dp0nodejs_preserve_tmp"
    )
)

:: 2. package.json degistiyse veya node_modules eksikse npm install calistir
if not exist "%~dp0node_modules" set "NEEDS_NPM_INSTALL=1"
if "%NEEDS_NPM_INSTALL%"=="1" (
    echo [*] Bagimliliklar yukleniyor ^(npm install^)...
    call "%NPM_CMD%" install --no-audit --no-fund
    if !errorlevel! equ 0 (
        echo [+] Bagimliliklar guncellendi.
        set "NEEDS_RESTART=1"
    ) else (
        echo [HATA] npm install basarisiz oldu.
    )
)

:: 3. Mevcut ve son uyumlu Baileys surumunu karsilastir (7.x icinde --no-save ile guvenli guncelleme)
set "CUR_VER=yok"
set "LAT_VER="
set "TMP_VER=%TEMP%\wa_baileys_ver_%RANDOM%.tmp"

"%NODE_EXE%" -p "require('./node_modules/@whiskeysockets/baileys/package.json').version" >"%TMP_VER%" 2>nul
if exist "%TMP_VER%" (
    set /p CUR_VER=<"%TMP_VER%"
    del /q "%TMP_VER%" >nul 2>&1
)

call "%NPM_CMD%" view @whiskeysockets/baileys version >"%TMP_VER%" 2>nul
if exist "%TMP_VER%" (
    set /p LAT_VER=<"%TMP_VER%"
    del /q "%TMP_VER%" >nul 2>&1
)

echo [*] Mevcut Baileys surumu : !CUR_VER!
echo [*] En son Baileys surumu : !LAT_VER!

if "!LAT_VER!"=="" (
    echo [!] npm uzerinden Baileys surumu alinamadi.
) else (
    set "LAT_MAJOR="
    for /f "tokens=1 delims=." %%m in ("!LAT_VER!") do set "LAT_MAJOR=%%m"
    if not "!CUR_VER!"=="!LAT_VER!" if "!LAT_MAJOR!"=="7" (
        echo [*] Yeni uyumlu Baileys surumu yukleniyor: @whiskeysockets/baileys@!LAT_VER! ...
        call "%NPM_CMD%" install @whiskeysockets/baileys@!LAT_VER! --no-save --no-audit --no-fund
        if !errorlevel! equ 0 (
            echo [+] Baileys basariyla guncellendi ^(package.json kirletilmeden^).
            set "NEEDS_RESTART=1"
        ) else (
            echo [HATA] Baileys guncellemesi basarisiz oldu.
        )
    ) else (
        echo [+] Baileys zaten guncel veya farkli ana surum.
    )
)

:: 4. PM2 loglari 5 MB ustundeyse temizle (disk sisimini onle)
"%NODE_EXE%" -e "const fs=require('fs'),p=require('path'),d=p.join(process.cwd(),'.pm2','logs');if(fs.existsSync(d)){for(const f of fs.readdirSync(d)){const fp=p.join(d,f);try{const s=fs.statSync(fp);if(s.size>5*1024*1024){fs.truncateSync(fp,0);console.log('[+] Buyuk log temizlendi:',f);}}catch(e){}}}"

:: 5. server.js sozdizimi dogrulamasi ve gerekirse PM2 yeniden baslatma
if "%NEEDS_RESTART%"=="1" (
    echo [*] server.js sozdizimi kontrol ediliyor...
    "%NODE_EXE%" --check "%~dp0server.js"
    if !errorlevel! equ 0 (
        if exist "%PM2_CMD%" (
            echo [*] whatsapp-api servisi yeniden baslatiliyor...
            call "%PM2_CMD%" restart "whatsapp-api" --update-env >nul 2>&1
            if !errorlevel! neq 0 (
                if exist "%~dp0ecosystem.config.js" (
                    call "%PM2_CMD%" start "%~dp0ecosystem.config.js" --update-env
                ) else (
                    call "%PM2_CMD%" start "%~dp0server.js" --name "whatsapp-api" --update-env
                )
                call "%PM2_CMD%" save
            )
            echo [+] Guncelleme tamamlandi ve servis yeniden baslatildi.
        ) else (
            echo [!] PM2 bulunamadi, servis yeniden baslatilamadi.
        )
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
echo [*] Haftalik otomatik guncelleme gorevi olusturuluyor ^(Her Pazar 04:00^)...
schtasks /create /tn "WhatsApp_API_AutoUpdate" /sc WEEKLY /d SUN /st 04:00 /ru "SYSTEM" /tr "cmd.exe /c \"%~dp0guncelle.bat\" --auto" /f
echo [+] Zamanlanmis gorev olusturuldu: WhatsApp_API_AutoUpdate
pause
exit /b 0
