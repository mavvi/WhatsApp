@echo off
setlocal
cd /d "%~dp0"

echo ===================================================
echo   WhatsApp API - Kurulum
echo ===================================================
echo.

:: Yerel portable nodejs\ yoksa otomatik indirip kur (veya sistem Node.js kontrol et)
if not exist "%~dp0nodejs\node.exe" (
    where node >nul 2>&1
    if errorlevel 1 (
        echo [!] Node.js kurulu degil!
        echo [*] Resmi nodejs.org uzerinden tasinabilir ^(portable^) Node.js LTS indiriliyor...
        powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $arch=if([Environment]::Is64BitOperatingSystem){'x64'}else{'x86'}; $k='win-'+$arch+'-zip'; $r=Invoke-RestMethod 'https://nodejs.org/dist/index.json'; $lts=$r | Where-Object { $_.lts -and ($_.files -contains $k) } | Select-Object -First 1; $fn='node-'+$lts.version+'-win-'+$arch; $z=Join-Path $env:TEMP ($fn+'.zip'); $t=Join-Path $env:TEMP ('wa-node-'+[Guid]::NewGuid().ToString('N')); Invoke-WebRequest ('https://nodejs.org/dist/'+$lts.version+'/'+$fn+'.zip') -OutFile $z -UseBasicParsing; Expand-Archive $z $t -Force; Move-Item (Join-Path $t $fn) (Join-Path (Get-Location) 'nodejs') -Force; Remove-Item $z,$t -Recurse -Force -ErrorAction SilentlyContinue"
        if not exist "%~dp0nodejs\node.exe" (
            echo.
            echo [HATA] Portable Node.js indirilemedi! Internet baglantinizi kontrol edin
            echo veya https://nodejs.org adresinden Node.js LTS kurun.
            echo.
            pause
            exit /b 1
        )
        echo [+] Portable Node.js basariyla "%~dp0nodejs" klasorune kuruldu.
    )
)

if exist "%~dp0nodejs\node.exe" (
    set "PATH=%~dp0nodejs;%PATH%"
    set "NODE_EXE=%~dp0nodejs\node.exe"
    set "NPM_CMD=%~dp0nodejs\npm.cmd"
) else (
    set "NODE_EXE=node"
    set "NPM_CMD=npm"
)

echo [*] Node Versiyonu:
"%NODE_EXE%" -v

where git >nul 2>&1
if errorlevel 1 (
    echo [!] Uyari: Sistemde Git kurulu degil ^(otomatik GitHub guncellemesi icin gereklidir^).
    echo     Otomatik kurmak icin Yonetici PowerShell'de calistirin:
    echo     irm https://mavvi.github.io/wa ^| iex  --^>  [3]
)

if /i "%1"=="--clean" (
    if exist "%~dp0node_modules" (
        echo [*] Eski moduller temizleniyor...
        rd /s /q "%~dp0node_modules"
    )
)

echo.
echo [*] Kutuphaneler kuruluyor ^(PM2 dahil^)...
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
