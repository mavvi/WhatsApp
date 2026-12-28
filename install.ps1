# ==============================================================================
#  WhatsApp API - Kurulum, Guncelleme ve Yonetim Betigi (PowerShell)
#  Kullanim (Private Repo):
#    $env:WA_TOKEN="TOKEN"; irm -Headers @{Authorization="Bearer $env:WA_TOKEN"} https://raw.githubusercontent.com/mavvi/WhatsApp/main/install.ps1 | iex
#  Katilimsiz (Otomatik Tam Kurulum):
#    $env:WA_ACTION="install"; $env:WA_PORT="3000"; $env:WA_TOKEN="TOKEN"; irm -Headers @{Authorization="Bearer $env:WA_TOKEN"} https://raw.githubusercontent.com/mavvi/WhatsApp/main/install.ps1 | iex
# ==============================================================================

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# --- VARSAYILAN AYARLAR ---
function Resolve-InitialInstallDir {
    if ($env:WA_DIR) { return $env:WA_DIR.TrimEnd('\') }
    $machineDir = [Environment]::GetEnvironmentVariable("WA_DIR", "Machine")
    if ($machineDir) { return $machineDir.TrimEnd('\') }
    $userDir = [Environment]::GetEnvironmentVariable("WA_DIR", "User")
    if ($userDir) { return $userDir.TrimEnd('\') }
    if (Test-Path (Join-Path (Get-Location).Path "server.js")) {
        return (Get-Location).Path.TrimEnd('\')
    }
    return "C:\whatsapp"
}

$script:RepoUrl      = if ($env:WA_REPO)   { $env:WA_REPO }   else { "https://github.com/mavvi/WhatsApp.git" }
$script:InstallDir   = Resolve-InitialInstallDir
$script:DefaultPort  = if ($env:WA_PORT)   { $env:WA_PORT }   else { "3000" }
$script:GitHubToken  = if ($env:WA_TOKEN)  { $env:WA_TOKEN }  else { "" }
$script:AutoAction   = if ($env:WA_ACTION) { $env:WA_ACTION.ToLower() } else { "" }

# --- YARDIMCI FONKSIYONLAR ---
function Write-Title($text) {
    Write-Host ""
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "  $text" -ForegroundColor White
    Write-Host "================================================================" -ForegroundColor Cyan
}

function Write-Info($text)    { Write-Host "[*] $text" -ForegroundColor Cyan }
function Write-Ok($text)      { Write-Host "[+] $text" -ForegroundColor Green }
function Write-Warn($text)    { Write-Host "[!] $text" -ForegroundColor Yellow }
function Write-Err($text)     { Write-Host "[HATA] $text" -ForegroundColor Red }

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Require-Admin {
    if (-not (Test-IsAdmin)) {
        Write-Err "Bu islem Yonetici (Administrator) yetkisi gerektirir!"
        Write-Warn "Lutfen PowerShell'i 'Yonetici Olarak Calistir' secenegiyle acip tekrar deneyin."
        return $false
    }
    return $true
}

function Refresh-SessionPath {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath    = [Environment]::GetEnvironmentVariable("Path", "User")
    $extra = @()
    $localNode = Join-Path $script:InstallDir "nodejs"
    if (Test-Path (Join-Path $localNode "node.exe")) { $extra += $localNode }
    foreach ($p in @("C:\Program Files\nodejs", "C:\Program Files\Git\cmd", "C:\Program Files (x86)\Git\cmd")) {
        if (Test-Path $p) { $extra += $p }
    }
    $parts = @($extra) + ($machinePath -split ";") + ($userPath -split ";") | Where-Object { $_ -and $_.Trim() -ne "" } | Select-Object -Unique
    $env:Path = ($parts -join ";")
}

function Get-NodeInfo {
    Refresh-SessionPath
    $localNode = Join-Path $script:InstallDir "nodejs\node.exe"
    if (Test-Path $localNode) {
        $ver = (& $localNode -v 2>$null)
        return @{ Found = $true; Path = $localNode; Version = $ver; Local = $true }
    }
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) {
        $ver = (& $cmd.Source -v 2>$null)
        return @{ Found = $true; Path = $cmd.Source; Version = $ver; Local = $false }
    }
    return @{ Found = $false; Path = $null; Version = "Kurulu degil"; Local = $false }
}

function Get-GitInfo {
    Refresh-SessionPath
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) {
        $ver = (& $cmd.Source --version 2>$null)
        return @{ Found = $true; Path = $cmd.Source; Version = $ver }
    }
    return @{ Found = $false; Path = $null; Version = "Kurulu degil" }
}

function Read-EnvMap($dir) {
    $map = @{}
    $envFile = Join-Path $dir ".env"
    if (Test-Path $envFile) {
        foreach ($line in Get-Content $envFile -ErrorAction SilentlyContinue) {
            if ($line -match '^\s*#' -or $line -match '^\s*$') { continue }
            $idx = $line.IndexOf('=')
            if ($idx -gt 0) {
                $k = $line.Substring(0, $idx).Trim()
                $v = $line.Substring($idx + 1).Trim()
                $map[$k] = $v
            }
        }
    }
    return $map
}

function Save-GlobalInstallDir($dir) {
    $cleanDir = $dir.TrimEnd('\')
    $env:WA_DIR = $cleanDir
    try {
        if (Test-IsAdmin) {
            [Environment]::SetEnvironmentVariable("WA_DIR", $cleanDir, "Machine")
        } else {
            [Environment]::SetEnvironmentVariable("WA_DIR", $cleanDir, "User")
        }
    } catch {}
}

function Write-EnvFile($dir, $port, $repo, $token) {
    $cleanDir = $dir.TrimEnd('\')
    $envFile = Join-Path $cleanDir ".env"
    $existing = Read-EnvMap $cleanDir
    $webhook  = if ($existing.ContainsKey("ALERT_WEBHOOK_URL")) { $existing["ALERT_WEBHOOK_URL"] } else { "" }
    $tgToken  = if ($existing.ContainsKey("TELEGRAM_BOT_TOKEN")) { $existing["TELEGRAM_BOT_TOKEN"] } else { "" }
    $tgChat   = if ($existing.ContainsKey("TELEGRAM_CHAT_ID")) { $existing["TELEGRAM_CHAT_ID"] } else { "" }
    $cooldown = if ($existing.ContainsKey("ALERT_COOLDOWN_MINUTES") -and $existing["ALERT_COOLDOWN_MINUTES"]) { $existing["ALERT_COOLDOWN_MINUTES"] } else { "15" }
    $country  = if ($existing.ContainsKey("DEFAULT_COUNTRY_CODE") -and $existing["DEFAULT_COUNTRY_CODE"]) { $existing["DEFAULT_COUNTRY_CODE"] } else { "90" }
    $maxMb    = if ($existing.ContainsKey("UPLOAD_MAX_MB") -and $existing["UPLOAD_MAX_MB"]) { $existing["UPLOAD_MAX_MB"] } else { "100" }

    $content = @(
        "# Makineye ozel ayarlar (bu dosya Git'e gonderilmez)"
        "INSTALL_DIR=$cleanDir"
        "PORT=$port"
        ""
        "# Otomatik Git guncellemesi (guncelle.bat) icin sadece okuma yetkili GitHub token"
        "GITHUB_REPO=$repo"
        "GITHUB_TOKEN=$token"
        ""
        "# Telefon bicimi ve medya boyut siniri"
        "DEFAULT_COUNTRY_CODE=$country"
        "UPLOAD_MAX_MB=$maxMb"
        ""
        "# Istege bagli oturum dusme/kopma bildirimleri (bos birakilirsa kapali)"
        "ALERT_WEBHOOK_URL=$webhook"
        "TELEGRAM_BOT_TOKEN=$tgToken"
        "TELEGRAM_CHAT_ID=$tgChat"
        "ALERT_COOLDOWN_MINUTES=$cooldown"
    )
    Set-Content -Path $envFile -Value $content -Encoding ASCII
    Save-GlobalInstallDir $cleanDir
    Write-Ok ".env dosyasi kaydedildi: $envFile (INSTALL_DIR=$cleanDir, PORT=$port)"
}

function Get-EffectiveToken {
    if ($script:GitHubToken) { return $script:GitHubToken }
    $envMap = Read-EnvMap $script:InstallDir
    if ($envMap.ContainsKey("GITHUB_TOKEN") -and $envMap["GITHUB_TOKEN"]) {
        $script:GitHubToken = $envMap["GITHUB_TOKEN"]
        return $script:GitHubToken
    }
    if ($script:AutoAction) { return "" }
    Write-Host ""
    Write-Warn "Private repo erisimi icin GitHub Read-Only Token (PAT) gerekli."
    $entered = Read-Host "GitHub Token (bos birakilirsa mevcut Git kimligi kullanilir)"
    if ($entered) { $script:GitHubToken = $entered.Trim() }
    return $script:GitHubToken
}

function Get-EffectivePort {
    $envMap = Read-EnvMap $script:InstallDir
    if ($envMap.ContainsKey("PORT") -and $envMap["PORT"]) { return $envMap["PORT"] }
    return $script:DefaultPort
}

function Get-LanIP {
    try {
        $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" -and $_.PrefixOrigin -ne "WellKnown" } |
            Select-Object -First 1 -ExpandProperty IPAddress
        if ($ip) { return $ip }
    } catch {}
    return "localhost"
}

function Invoke-GitWithAuth([string[]]$GitArgs, [string]$WorkDir = "") {
    $env:GIT_TERMINAL_PROMPT = "0"
    $fullArgs = @()
    $tok = $script:GitHubToken
    if ($tok) {
        $fullArgs += "-c"
        $fullArgs += "credential.helper="
        $fullArgs += "-c"
        $fullArgs += "url.https://x-access-token:$tok@github.com/.insteadOf=https://github.com/"
    }
    $fullArgs += $GitArgs

    if ($WorkDir) {
        Push-Location $WorkDir
        try {
            & git @fullArgs
            return $LASTEXITCODE
        } finally {
            Pop-Location
        }
    } else {
        & git @fullArgs
        return $LASTEXITCODE
    }
}

# --- SISTEM GEREKSINIMLERI KURULUMU (PORTABLE NODE.JS LTS + GIT) ---
function Install-NodeJS {
    param([switch]$ForcePortable)

    $localNode = Join-Path $script:InstallDir "nodejs\node.exe"
    if (Test-Path $localNode) {
        $ver = (& $localNode -v 2>$null)
        $major = 0
        if ($ver -match 'v(\d+)') { $major = [int]$Matches[1] }
        if ($major -ge 18) {
            Write-Ok "Tasinabilir (Portable) Node.js zaten kurulu: $ver ($localNode)"
            Refresh-SessionPath
            return $true
        }
        Write-Warn "Calisma klasorunde eski Portable Node.js surumu tespit edildi ($ver). Son LTS surumune yukseltiliyor..."
    } else {
        $sysInfo = Get-NodeInfo
        if ($sysInfo.Found -and -not $sysInfo.Local) {
            Write-Warn "Sistemde Node.js ($($sysInfo.Version)) var ancak calisma klasorunde tasinabilir nodejs\ bulunamadi."
            Write-Info "Izole ve tutarli calisma icin '$($script:InstallDir)\nodejs' icine Portable Node.js LTS kuruluyor..."
        } else {
            Write-Warn "Node.js kurulu degil!"
            Write-Info "Resmi nodejs.org uzerinden son LTS tasinabilir (portable) surum '$($script:InstallDir)\nodejs' klasorune otomatik kuruluyor..."
        }
    }

    try {
        if (-not (Test-Path $script:InstallDir)) {
            New-Item -ItemType Directory -Path $script:InstallDir -Force | Out-Null
        }

        $arch = if ([Environment]::Is64BitOperatingSystem) { "x64" } else { "x86" }
        $zipKey = "win-$arch-zip"

        Write-Info "Resmi nodejs.org uzerinden son LTS surumu sorgulaniyor..."
        $releases = Invoke-RestMethod -Uri "https://nodejs.org/dist/index.json" -TimeoutSec 30
        $lts = $releases | Where-Object { $_.lts -and $_.lts -ne $false -and ($_.files -contains $zipKey) } | Select-Object -First 1
        if (-not $lts) { throw "Uygun LTS portable ZIP surumu bulunamadi ($zipKey)" }

        $folderName = "node-$($lts.version)-win-$arch"
        $zipName    = "$folderName.zip"
        $zipUrl     = "https://nodejs.org/dist/$($lts.version)/$zipName"
        $zipPath    = Join-Path $env:TEMP $zipName
        $tmpExtract = Join-Path $env:TEMP ("wa-node-extract-" + [Guid]::NewGuid().ToString("N"))

        Write-Info "Indiriliyor: $zipUrl"
        Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 240

        Write-Info "Tasinabilir Node.js ($($lts.version)) cikartiliyor..."
        Expand-Archive -Path $zipPath -DestinationPath $tmpExtract -Force
        Remove-Item $zipPath -Force -ErrorAction SilentlyContinue

        $extractedDir = Join-Path $tmpExtract $folderName
        if (-not (Test-Path (Join-Path $extractedDir "node.exe"))) {
            throw "Indirilen arsivde node.exe bulunamadi"
        }

        $targetNodeDir = Join-Path $script:InstallDir "nodejs"
        if (Test-Path $targetNodeDir) {
            # Eski nodejs\ varsa PM2 durdurulmus olmali; temizleyip yenisini koy
            Invoke-Pm2Command "kill" | Out-Null
            Start-Sleep -Seconds 2
            Remove-Item $targetNodeDir -Recurse -Force
        }

        Move-Item -Path $extractedDir -Destination $targetNodeDir -Force
        Remove-Item $tmpExtract -Recurse -Force -ErrorAction SilentlyContinue

        Refresh-SessionPath
        if (Test-Path (Join-Path $targetNodeDir "node.exe")) {
            $newVer = (& (Join-Path $targetNodeDir "node.exe") -v 2>$null)
            Write-Ok "Tasinabilir (Portable) Node.js LTS kuruldu: $newVer ($targetNodeDir)"
            return $true
        }
        throw "Kurulum sonrasi $targetNodeDir\node.exe dogrulanamadi"
    } catch {
        Write-Err "Portable Node.js kurulumu basarisiz: $($_.Exception.Message)"
        return $false
    }
}

function Install-GitForWindows {
    $info = Get-GitInfo
    if ($info.Found) {
        Write-Ok "Git zaten kurulu: $($info.Version)"
        return $true
    }

    Write-Warn "Git for Windows kurulu degil! Otomatik olarak indirilip kurulacak..."
    if (-not (Require-Admin)) { return $false }

    # 1. Yontem: winget varsa kullan
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Info "Git for Windows winget ile kuruluyor..."
        & winget install -e --id Git.Git --silent --accept-package-agreements --accept-source-agreements
        Refresh-SessionPath
        if ((Get-GitInfo).Found) {
            Write-Ok "Git kuruldu: $((Get-GitInfo).Version)"
            return $true
        }
        Write-Warn "winget kurulumu dogrulanamadi, resmi Git kurulum dosyasina geciliyor..."
    }

    # 2. Yontem: GitHub Releases uzerinden resmi 64-bit/32-bit kurulum
    try {
        Write-Info "Git for Windows son surumu sorgulaniyor..."
        $headers = @{ "User-Agent" = "WhatsApp-API-Installer" }
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/git-for-windows/git/releases/latest" -Headers $headers -TimeoutSec 30
        $pattern = if ([Environment]::Is64BitOperatingSystem) { '^Git-.*-64-bit\.exe$' } else { '^Git-.*-32-bit\.exe$' }
        $asset = $rel.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
        if (-not $asset) { throw "Git kurulum paketi bulunamadi" }

        $exePath = Join-Path $env:TEMP $asset.name
        Write-Info "Indiriliyor: $($asset.name)"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $exePath -UseBasicParsing -TimeoutSec 240

        Write-Info "Git sessiz kuruluyor..."
        $proc = Start-Process -FilePath $exePath -ArgumentList "/VERYSILENT /NORESTART /NOCANCEL /SP-" -Wait -PassThru
        Remove-Item $exePath -Force -ErrorAction SilentlyContinue

        if ($proc.ExitCode -ne 0) {
            throw "Git kurulum cikis kodu: $($proc.ExitCode)"
        }

        Refresh-SessionPath
        $after = Get-GitInfo
        if ($after.Found) {
            Write-Ok "Git basariyla kuruldu: $($after.Version)"
            return $true
        }
        throw "Kurulum sonrasi git.exe bulunamadi"
    } catch {
        Write-Err "Git kurulumu basarisiz: $($_.Exception.Message)"
        return $false
    }
}

# --- FIREWALL & ZAMANLANMIS GOREVLER ---
function Ensure-FirewallRule($port) {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Yonetici yetkisi olmadigi icin Firewall kurali atlandi."
        return
    }
    try {
        $ruleName = "WhatsApp API (Port $port)"
        # Eski WhatsApp API port kurallarini temizle (port degistiyse)
        Get-NetFirewallRule -DisplayName "WhatsApp API (Port *)" -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -ne $ruleName } |
            Remove-NetFirewallRule -ErrorAction SilentlyContinue

        $existing = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
        if (-not $existing) {
            New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol TCP -LocalPort ([int]$port) -Action Allow -Profile Domain,Private | Out-Null
            Write-Ok "Windows Guvenlik Duvari kurali eklendi: TCP $port (Domain/Private)"
        } else {
            Write-Ok "Windows Guvenlik Duvari kurali zaten mevcut: TCP $port"
        }
    } catch {
        Write-Warn "Firewall kurali eklenemedi: $($_.Exception.Message)"
    }
}

function Register-ScheduledTasks {
    if (-not (Require-Admin)) { return $false }

    $dir = $script:InstallDir
    $autoScript = Join-Path $dir "autostart.ps1"
    $updateBat    = Join-Path $dir "guncelle.bat"
    $psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

    if (-not (Test-Path $autoScript)) {
        Write-Warn "autostart.ps1 bulunamadi ($autoScript). Once [2] Guncelleme yapin."
        return $false
    }

    Write-Info "Otomatik baslangic gorevi kaydediliyor (WhatsApp_API_AutoStart)..."
    # XML ile kayit: bosluk/ozel karakterli yollar ve uzun komutlar sorun cikarmaz.
    # Tetikleyici: sistem acilisi + her 5 dakikada bekci (servis saglikliysa islem yapmaz).
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$autoScript`""
    $xmlEsc = { param($s) [System.Security.SecurityElement]::Escape([string]$s) }
    $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>WhatsApp API sunucusunu acilista baslatir ve 5 dakikada bir kontrol eder.</Description>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Repetition>
        <Interval>PT5M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>3</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$(& $xmlEsc $psExe)</Command>
      <Arguments>$(& $xmlEsc $psArgs)</Arguments>
      <WorkingDirectory>$(& $xmlEsc $dir)</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@
    $xmlPath = Join-Path $env:TEMP ("wa-autostart-task-" + [Guid]::NewGuid().ToString("N") + ".xml")
    try {
        Set-Content -Path $xmlPath -Value $xml -Encoding Unicode
        & schtasks /Create /TN "WhatsApp_API_AutoStart" /XML $xmlPath /F | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Ok "WhatsApp_API_AutoStart olusturuldu (Sistem acilisinda + 5 dk bekci)." }
        else { Write-Warn "WhatsApp_API_AutoStart olusturulamadi (kod: $LASTEXITCODE)." }
    } catch {
        Write-Warn "WhatsApp_API_AutoStart olusturulamadi: $($_.Exception.Message)"
    } finally {
        Remove-Item -Path $xmlPath -Force -ErrorAction SilentlyContinue
    }

    Write-Info "Haftalik otomatik guncelleme gorevi kaydediliyor (WhatsApp_API_AutoUpdate)..."
    & schtasks /create /tn "WhatsApp_API_AutoUpdate" /sc WEEKLY /d SUN /st 04:00 /ru "SYSTEM" /tr "cmd.exe /c `"$updateBat`" --auto" /f | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Ok "WhatsApp_API_AutoUpdate olusturuldu (Her Pazar 04:00)." }
    else { Write-Warn "WhatsApp_API_AutoUpdate olusturulamadi." }

    return $true
}

function Invoke-Pm2Command([string]$ArgString, [string]$TargetDir = "", [int]$TimeoutSec = 25) {
    $dir = if ($TargetDir) { $TargetDir } else { $script:InstallDir }
    $pm2Bin = Join-Path $dir "node_modules\pm2\bin\pm2"
    if (-not (Test-Path $pm2Bin)) { return 1 }

    $localNode = Join-Path $dir "nodejs\node.exe"
    $nodeExe = if (Test-Path $localNode) { $localNode } else { (Get-NodeInfo).Path }
    if (-not $nodeExe) { return 1 }

    $env:PM2_HOME = Join-Path $dir ".pm2"
    $proc = Start-Process -FilePath $nodeExe `
        -ArgumentList "`"$pm2Bin`" $ArgString" `
        -WorkingDirectory $dir `
        -WindowStyle Hidden `
        -PassThru

    $elapsed = 0
    while (-not $proc.HasExited -and $elapsed -lt ($TimeoutSec * 1000)) {
        Start-Sleep -Milliseconds 300
        $elapsed += 300
    }
    if (-not $proc.HasExited) {
        try { $proc.Kill() } catch {}
        return 124
    }
    return $proc.ExitCode
}

function Start-OrRestart-Service {
    Refresh-SessionPath
    $pm2Bin = Join-Path $script:InstallDir "node_modules\pm2\bin\pm2"
    $serverJs = Join-Path $script:InstallDir "server.js"

    if (-not (Test-Path $pm2Bin)) {
        Write-Err "PM2 bulunamadi ($pm2Bin). Once npm install calistirilmali."
        return $false
    }

    Write-Info "server.js sozdizimi kontrol ediliyor..."
    $nodeInfo = Get-NodeInfo
    & $nodeInfo.Path --check $serverJs
    if ($LASTEXITCODE -ne 0) {
        Write-Err "server.js sozdizimi hatasi! Servis baslatilmadi."
        return $false
    }

    Write-Info "PM2 uzerinde whatsapp-api baslatiliyor / yenileniyor..."
    $ecosystem = Join-Path $script:InstallDir "ecosystem.config.js"
    $rc = Invoke-Pm2Command "restart whatsapp-api --update-env"
    if ($rc -ne 0) {
        if (Test-Path $ecosystem) {
            $rc = Invoke-Pm2Command "start `"$ecosystem`" --update-env"
        } else {
            $rc = Invoke-Pm2Command "start `"$serverJs`" --name whatsapp-api --update-env"
        }
    }
    if ($rc -ne 0) {
        Write-Err "PM2 servis baslatma basarisiz (kod: $rc)."
        return $false
    }
    Invoke-Pm2Command "save" | Out-Null

    Write-Ok "Servis calistirildi ve PM2 kaydi guncellendi."
    return $true
}

function Show-HealthCheck($openBrowser = $false) {
    $port = Get-EffectivePort
    $lanIp = Get-LanIP
    Write-Info "Sunucu saglik kontrolu bekleniyor (http://localhost:$port/health)..."

    $ok = $false
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Seconds 1
        try {
            $h = Invoke-RestMethod -Uri "http://localhost:$port/health" -TimeoutSec 3
            Write-Ok "Sunucu AKTIF!"
            Write-Host "    Durum      : $($h.state) (Bagli: $($h.connected))" -ForegroundColor White
            Write-Host "    WA Web     : v$($h.waVersion)" -ForegroundColor White
            Write-Host "    Yerel URL  : http://localhost:$port" -ForegroundColor Green
            Write-Host "    Ag (LAN)   : http://${lanIp}:$port" -ForegroundColor Green
            $ok = $true
            break
        } catch {}
    }

    if (-not $ok) {
        Write-Warn "Saglik kontrolune henuz yanit alinamadi. 'servis.bat log' ile loglari inceleyebilirsiniz."
    } elseif ($openBrowser) {
        Start-Process "http://localhost:$port"
    }
}

# --- ANA ISLEMLER ---
function Invoke-FullInstall {
    Write-Title "TAM KURULUM BASLATILIYOR"
    if (-not (Require-Admin)) { return }

    # 1. Hedef klasor, port ve token ayarlari (Portable Node.js bu dizinin icine kurulacak)
    if (-not $script:AutoAction) {
        $dirIn = Read-Host "Kurulum klasoru [$($script:InstallDir)]"
        if ($dirIn) { $script:InstallDir = $dirIn.Trim().TrimEnd('\') }
    }

    $port = Get-EffectivePort
    if (-not $script:AutoAction) {
        $portIn = Read-Host "Sunucu portu [$port]"
        if ($portIn) { $port = $portIn.Trim() }
    }

    $tok = Get-EffectiveToken

    # 2. Git kontrolu ve gerekiyorsa otomatik kurulum
    if (-not (Install-GitForWindows)) { return }

    # 3. Git clone (hizli --depth 1) veya mevcut repo guncelle
    if (Test-Path (Join-Path $script:InstallDir ".git")) {
        Write-Info "Mevcut Git deposu bulundu, guncelleniyor..."
        $rc = Invoke-GitWithAuth -GitArgs @("fetch", "origin", "main") -WorkDir $script:InstallDir
        if ($rc -eq 0) {
            Invoke-GitWithAuth -GitArgs @("pull", "--ff-only", "origin", "main") -WorkDir $script:InstallDir | Out-Null
        }
    } else {
        if ((Test-Path $script:InstallDir) -and (Get-ChildItem $script:InstallDir -Force | Measure-Object).Count -gt 0) {
            Write-Warn "$($script:InstallDir) klasoru bos degil ve .git icermiyor."
            Write-Info "Mevcut klasor git deposuna baglaniyor (baileys_auth_info, nodejs ve .env korunur)..."
            Invoke-GitWithAuth -GitArgs @("init", "-b", "main") -WorkDir $script:InstallDir | Out-Null
            Invoke-GitWithAuth -GitArgs @("remote", "add", "origin", $script:RepoUrl) -WorkDir $script:InstallDir | Out-Null
            $rc = Invoke-GitWithAuth -GitArgs @("fetch", "--depth", "1", "origin", "main") -WorkDir $script:InstallDir
            if ($rc -ne 0) { Write-Err "GitHub'a baglanilamadi. Token/ag ayarlarini kontrol edin."; return }
            Invoke-GitWithAuth -GitArgs @("reset", "--hard", "origin/main") -WorkDir $script:InstallDir | Out-Null
        } else {
            Write-Info "Depo hizli klonlaniyor (--depth 1): $($script:InstallDir)"
            $rc = Invoke-GitWithAuth -GitArgs @("clone", "--depth", "1", $script:RepoUrl, $script:InstallDir)
            if ($rc -ne 0) {
                Write-Err "Git clone basarisiz oldu! Token ve internet baglantisini kontrol edin."
                return
            }
        }
        Write-Ok "Kodlar indirildi."
    }

    # 4. Portable Node.js LTS (<InstallDir>\nodejs\ icine izole kurulum)
    if (-not (Install-NodeJS)) { return }

    # 5. .env dosyasi olustur / guncelle
    Write-EnvFile -dir $script:InstallDir -port $port -repo $script:RepoUrl -token $tok

    # 6. npm install
    Write-Info "Bagimliliklar kuruluyor (npm install)..."
    Refresh-SessionPath
    $npmCmd = if (Test-Path (Join-Path $script:InstallDir "nodejs\npm.cmd")) { Join-Path $script:InstallDir "nodejs\npm.cmd" } else { "npm" }
    Push-Location $script:InstallDir
    try {
        & cmd.exe /c "`"$npmCmd`" install --no-audit --no-fund"
        if ($LASTEXITCODE -ne 0) { Write-Err "npm install basarisiz oldu!"; return }
    } finally {
        Pop-Location
    }
    Write-Ok "Bagimliliklar kuruldu."

    # 7. Firewall + PM2 + Zamanlanmis Gorevler
    Ensure-FirewallRule $port
    if (-not (Start-OrRestart-Service)) { return }
    Register-ScheduledTasks | Out-Null

    # 8. Saglik kontrolu
    Show-HealthCheck -openBrowser (-not [bool]$script:AutoAction)
    Write-Ok "TAM KURULUM BASARIYLA TAMAMLANDI!"
}

function Invoke-UpdateOnly {
    Write-Title "GUNCELLEME VE BAKIM"
    if (-not (Test-Path $script:InstallDir)) {
        Write-Err "Kurulum klasoru bulunamadi: $($script:InstallDir). Once [1] Tam Kurulum yapin."
        return
    }

    # Token varsa .env'de eksikse tamamla
    $envMap = Read-EnvMap $script:InstallDir
    if ($script:GitHubToken -and (-not $envMap.ContainsKey("GITHUB_TOKEN") -or -not $envMap["GITHUB_TOKEN"])) {
        $port = Get-EffectivePort
        Write-EnvFile -dir $script:InstallDir -port $port -repo $script:RepoUrl -token $script:GitHubToken
    }

    $updateBat = Join-Path $script:InstallDir "guncelle.bat"
    if (Test-Path $updateBat) {
        Write-Info "guncelle.bat calistiriliyor..."
        & cmd.exe /c "`"$updateBat`" --auto"
    } else {
        Write-Warn "guncelle.bat bulunamadi, dogrudan git pull uygulaniyor..."
        Get-EffectiveToken | Out-Null
        Invoke-GitWithAuth -GitArgs @("fetch", "origin", "main") -WorkDir $script:InstallDir | Out-Null
        Invoke-GitWithAuth -GitArgs @("pull", "--ff-only", "origin", "main") -WorkDir $script:InstallDir | Out-Null
        Start-OrRestart-Service | Out-Null
    }

    Show-HealthCheck -openBrowser $false
}

function Invoke-EditSettings {
    Write-Title "AYARLAR (DIZIN, PORT & TOKEN)"
    $oldDir = $script:InstallDir.TrimEnd('\')
    $hasOld = Test-Path (Join-Path $oldDir "server.js")

    $newDir = Read-Host "Kurulum Dizini [$oldDir]"
    if (-not $newDir) { $newDir = $oldDir } else { $newDir = $newDir.Trim().TrimEnd('\') }

    if ($newDir -ne $oldDir) {
        if ($hasOld -and -not (Test-Path (Join-Path $newDir "server.js"))) {
            $moveAsk = Read-Host "Mevcut kurulum '$oldDir' -> '$newDir' konumuna tasinsin mi? (E/H) [E]"
            if (-not $moveAsk -or $moveAsk.ToUpper() -eq "E") {
                if (-not (Require-Admin)) { return }
                Write-Info "Mevcut PM2 servisi durduruluyor..."
                Invoke-Pm2Command "kill" -TargetDir $oldDir | Out-Null
                Start-Sleep -Seconds 2
                Write-Info "Dosyalar yeni dizine kopyalaniyor (oturum ve ayarlar korunur)..."
                if (-not (Test-Path $newDir)) { New-Item -ItemType Directory -Path $newDir -Force | Out-Null }
                & robocopy "$oldDir" "$newDir" /E /COPY:DAT /R:2 /W:2 /XD ".pm2" /NFL /NDL /NJH /NJS | Out-Null
                if ($LASTEXITCODE -ge 8) {
                    Write-Err "Dosya tasima sirasinda hata olustu (robocopy kodu: $LASTEXITCODE)."
                    return
                }
                Write-Ok "Dosyalar '$newDir' konumuna aktarildi (eski klasor guvenlik icin silinmedi)."
            }
        }
        $script:InstallDir = $newDir
        Save-GlobalInstallDir $newDir
    }

    if (-not (Test-Path $script:InstallDir)) {
        Write-Warn "Secilen dizin henuz mevcut degil: $($script:InstallDir). Tam kurulum [1] ile kurabilirsiniz."
        return
    }

    $envMap = Read-EnvMap $script:InstallDir
    $curPort = if ($envMap["PORT"]) { $envMap["PORT"] } else { "3000" }
    $curTok  = if ($envMap["GITHUB_TOKEN"]) { $envMap["GITHUB_TOKEN"] } else { $script:GitHubToken }

    $newPort = Read-Host "Yeni Port [$curPort]"
    if (-not $newPort) { $newPort = $curPort }

    $tokMask = if ($curTok.Length -gt 12) { $curTok.Substring(0, 12) + "..." } else { "(tanimsiz)" }
    $newTok = Read-Host "Yeni GitHub Token [$tokMask] (degistirmemek icin Enter)"
    if (-not $newTok) { $newTok = $curTok } else { $script:GitHubToken = $newTok.Trim() }

    Write-EnvFile -dir $script:InstallDir -port $newPort.Trim() -repo $script:RepoUrl -token $newTok
    Ensure-FirewallRule $newPort.Trim()
    if ($newDir -ne $oldDir -and (Test-IsAdmin)) {
        Register-ScheduledTasks | Out-Null
    }
    if (Test-Path (Join-Path $script:InstallDir "server.js")) {
        Start-OrRestart-Service | Out-Null
        Show-HealthCheck -openBrowser $false
    }
}

function Invoke-BackupSession {
    Write-Title "OTURUM YEDEKLEME (BACKUP)"
    if (-not (Test-Path $script:InstallDir)) {
        Write-Err "Kurulum klasoru bulunamadi: $($script:InstallDir)"
        return
    }
    $authDir = Join-Path $script:InstallDir "baileys_auth_info"
    $envFile = Join-Path $script:InstallDir ".env"
    if (-not (Test-Path $authDir) -and -not (Test-Path $envFile)) {
        Write-Err "Yedeklenecek oturum (baileys_auth_info) veya .env bulunamadi."
        return
    }

    $backupDir = Join-Path $script:InstallDir "backups"
    if (-not (Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force | Out-Null }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $defaultZip = Join-Path $backupDir "whatsapp-backup-$($env:COMPUTERNAME)-$stamp.zip"
    $targetZip = $defaultZip
    if (-not $script:AutoAction) {
        $inZip = Read-Host "Yedek dosya yolu [$defaultZip]"
        if ($inZip) { $targetZip = $inZip.Trim() }
    } elseif ($env:WA_BACKUP_PATH) {
        $targetZip = $env:WA_BACKUP_PATH.Trim()
    }

    $parentDir = Split-Path -Parent $targetZip
    if ($parentDir -and -not (Test-Path $parentDir)) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }

    $tmpStage = Join-Path $env:TEMP ("wa-backup-stage-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmpStage -Force | Out-Null
    try {
        if (Test-Path $authDir) {
            Copy-Item -Path $authDir -Destination (Join-Path $tmpStage "baileys_auth_info") -Recurse -Force
        }
        if (Test-Path $envFile) {
            Copy-Item -Path $envFile -Destination (Join-Path $tmpStage ".env") -Force
        }
        if (Test-Path $targetZip) { Remove-Item $targetZip -Force }
        Compress-Archive -Path (Join-Path $tmpStage "*") -DestinationPath $targetZip -CompressionLevel Optimal
        Write-Ok "Oturum ve .env basariyla yedeklendi:"
        Write-Host "    $targetZip" -ForegroundColor Green
    } catch {
        Write-Err "Yedekleme basarisiz: $($_.Exception.Message)"
    } finally {
        Remove-Item $tmpStage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-RestoreSession {
    Write-Title "OTURUM GERI YUKLEME (RESTORE)"
    if (-not (Test-Path $script:InstallDir)) {
        Write-Err "Kurulum klasoru bulunamadi: $($script:InstallDir). Once [1] Tam Kurulum yapin."
        return
    }

    $zipPath = if ($env:WA_BACKUP_PATH) { $env:WA_BACKUP_PATH.Trim() } else { "" }
    if (-not $zipPath) {
        $backupDir = Join-Path $script:InstallDir "backups"
        if (Test-Path $backupDir) {
            $zips = Get-ChildItem $backupDir -Filter "*.zip" | Sort-Object LastWriteTime -Descending
            if ($zips.Count -gt 0) {
                Write-Host "  Mevcut yedekler:" -ForegroundColor Gray
                for ($i = 0; $i -lt [Math]::Min($zips.Count, 5); $i++) {
                    Write-Host "    [$($i + 1)] $($zips[$i].FullName)" -ForegroundColor Cyan
                }
                Write-Host ""
            }
        }
        $zipPath = (Read-Host "Geri yuklenecek .zip dosya yolunu girin").Trim().Trim('"')
    }

    if (-not $zipPath -or -not (Test-Path $zipPath)) {
        Write-Err "Yedek dosyasi bulunamadi: $zipPath"
        return
    }

    Write-Info "Geri yukleme oncesi servis durduruluyor..."
    Invoke-Pm2Command "stop whatsapp-api" | Out-Null
    Start-Sleep -Seconds 2

    $tmpExtract = Join-Path $env:TEMP ("wa-restore-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmpExtract -Force | Out-Null
    try {
        Expand-Archive -Path $zipPath -DestinationPath $tmpExtract -Force
        $srcAuth = Join-Path $tmpExtract "baileys_auth_info"
        $srcEnv  = Join-Path $tmpExtract ".env"

        if (Test-Path $srcAuth) {
            $dstAuth = Join-Path $script:InstallDir "baileys_auth_info"
            if (Test-Path $dstAuth) { Remove-Item $dstAuth -Recurse -Force }
            Copy-Item -Path $srcAuth -Destination $dstAuth -Recurse -Force
            Write-Ok "baileys_auth_info geri yuklendi."
        } else {
            Write-Warn "Yedek icinde baileys_auth_info bulunamadi."
        }

        if (Test-Path $srcEnv) {
            Copy-Item -Path $srcEnv -Destination (Join-Path $script:InstallDir ".env") -Force
            # INSTALL_DIR degerini yeni makinenin dizinine gore guncelle
            $m = Read-EnvMap $script:InstallDir
            $p = if ($m["PORT"]) { $m["PORT"] } else { "3000" }
            $r = if ($m["GITHUB_REPO"]) { $m["GITHUB_REPO"] } else { $script:RepoUrl }
            $t = if ($m["GITHUB_TOKEN"]) { $m["GITHUB_TOKEN"] } else { $script:GitHubToken }
            Write-EnvFile -dir $script:InstallDir -port $p -repo $r -token $t
        }

        Start-OrRestart-Service | Out-Null
        Show-HealthCheck -openBrowser $false
        Write-Ok "Oturum geri yukleme tamamlandi (QR okutmadan baglanmasi beklenir)."
    } catch {
        Write-Err "Geri yukleme basarisiz: $($_.Exception.Message)"
    } finally {
        Remove-Item $tmpExtract -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-BackupMenu {
    Write-Title "OTURUM YEDEKLEME VE GERI YUKLEME"
    Write-Host "  [1] Oturumu Yedekle (baileys_auth_info + .env -> .zip)" -ForegroundColor Green
    Write-Host "  [2] Yedekten Geri Yukle (.zip -> Oturum + .env)" -ForegroundColor Cyan
    Write-Host "  [0] Geri Don" -ForegroundColor DarkGray
    Write-Host ""
    $sub = Read-Host "Seciminiz"
    switch ($sub) {
        "1" { Invoke-BackupSession }
        "2" { Invoke-RestoreSession }
        default { return }
    }
}

function Invoke-Uninstall {
    Write-Title "KALDIRMA (UNINSTALL)"
    if (-not (Require-Admin)) { return }

    if (-not $script:AutoAction) {
        $confirm = Read-Host "WhatsApp API servisi, zamanlanmis gorevler ve Firewall kurali kaldirilacak. Onayliyor musunuz? (E/H)"
        if ($confirm.ToUpper() -ne "E") { Write-Info "Islem iptal edildi."; return }
    }

    Write-Info "PM2 surecleri durduruluyor..."
    Invoke-Pm2Command "kill" | Out-Null

    Write-Info "Windows Zamanlanmis Gorevleri siliniyor..."
    & schtasks /delete /tn "WhatsApp_API_AutoStart" /f 2>$null | Out-Null
    & schtasks /delete /tn "WhatsApp_API_AutoUpdate" /f 2>$null | Out-Null

    Write-Info "Firewall kurallari temizleniyor..."
    Get-NetFirewallRule -DisplayName "WhatsApp API (Port *)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue

    [Environment]::SetEnvironmentVariable("WA_DIR", $null, "Machine")
    [Environment]::SetEnvironmentVariable("WA_DIR", $null, "User")
    Write-Ok "Servis, gorevler, Firewall kurali ve WA_DIR kaydi temizlendi."

    if ((Test-Path $script:InstallDir) -and -not $script:AutoAction) {
        $delDir = Read-Host "Kurulum klasoru ($($script:InstallDir)) diskten tamamen silinsin mi? (E/H) [H]"
        if ($delDir.ToUpper() -eq "E") {
            Remove-Item $script:InstallDir -Recurse -Force -ErrorAction SilentlyContinue
            Write-Ok "Klasor silindi: $($script:InstallDir)"
        } else {
            Write-Info "Klasor korundu: $($script:InstallDir)"
        }
    }
}

function Invoke-Repair {
    Write-Title "ONARIM (OTURUM KORUNARAK)"
    if (-not (Test-Path $script:InstallDir)) {
        Write-Err "Kurulum klasoru bulunamadi: $($script:InstallDir)"
        return
    }
    Refresh-SessionPath
    Write-Info "Mevcut PM2 surecleri durduruluyor..."
    Invoke-Pm2Command "kill" | Out-Null
    Start-Sleep -Seconds 1

    $nm = Join-Path $script:InstallDir "node_modules"
    if (Test-Path $nm) {
        Write-Info "node_modules temizleniyor (baileys_auth_info ve .env korunur)..."
        Remove-Item $nm -Recurse -Force -ErrorAction SilentlyContinue
    }

    $npmCmd = if (Test-Path (Join-Path $script:InstallDir "nodejs\npm.cmd")) { Join-Path $script:InstallDir "nodejs\npm.cmd" } else { "npm" }
    Write-Info "Temiz npm install calistiriliyor..."
    Push-Location $script:InstallDir
    try {
        & cmd.exe /c "`"$npmCmd`" install --no-audit --no-fund"
    } finally {
        Pop-Location
    }

    Start-OrRestart-Service | Out-Null
    Show-HealthCheck -openBrowser $false
}

# --- KATILIMSIZ (UNATTENDED) MOD ---
if ($script:AutoAction) {
    switch ($script:AutoAction) {
        "install"  { Invoke-FullInstall }
        "update"   { Invoke-UpdateOnly }
        "prereqs"  { Install-NodeJS | Out-Null; Install-GitForWindows | Out-Null }
        "schedule" { Register-ScheduledTasks | Out-Null }
        "repair"    { Invoke-Repair }
        "status"    { Show-HealthCheck -openBrowser $false }
        "backup"    { Invoke-BackupSession }
        "restore"   { Invoke-RestoreSession }
        "uninstall" { Invoke-Uninstall }
        default     { Write-Err "Gecersiz WA_ACTION: $($script:AutoAction) (install|update|prereqs|schedule|repair|status|backup|restore|uninstall)" }
    }
    return
}

# --- INTERAKTIF MENU ---
while ($true) {
    $nodeInfo = Get-NodeInfo
    $gitInfo  = Get-GitInfo
    $installed = Test-Path (Join-Path $script:InstallDir "server.js")
    $port     = Get-EffectivePort
    $isAdm    = if (Test-IsAdmin) { "Evet" } else { "Hayir (Bazi adimlar icin Yonetici gerekir)" }

    $nodeLabel = if ($nodeInfo.Found -and $nodeInfo.Local) {
        "$($nodeInfo.Version) (Portable: $($script:InstallDir)\nodejs)"
    } elseif ($nodeInfo.Found) {
        "$($nodeInfo.Version) (Sistem - Portable nodejs\ yok)"
    } else {
        "KURULU DEGIL! ([1] veya [3] ile otomatik portable kurulur)"
    }
    $nodeColor = if ($nodeInfo.Found -and $nodeInfo.Local) { "Green" } elseif ($nodeInfo.Found) { "Yellow" } else { "Red" }

    $gitLabel = if ($gitInfo.Found) { $gitInfo.Version } else { "KURULU DEGIL! ([1] veya [3] ile otomatik kurulur)" }
    $gitColor = if ($gitInfo.Found) { "Green" } else { "Red" }

    Write-Title "WhatsApp API - Kurulum ve Yonetim Merkezi"
    Write-Host "  Kurulum Dizini : $($script:InstallDir) ($(if ($installed) { 'Kurulu' } else { 'Kurulu degil' }))" -ForegroundColor Gray
    Write-Host "  Node.js        : $nodeLabel" -ForegroundColor $nodeColor
    Write-Host "  Git            : $gitLabel" -ForegroundColor $gitColor
    Write-Host "  Port           : $port" -ForegroundColor Gray
    Write-Host "  Yonetici Modu  : $isAdm" -ForegroundColor Gray

    $missingList = @()
    if (-not ($nodeInfo.Found -and $nodeInfo.Local)) { $missingList += "Portable Node.js (nodejs\)" }
    if (-not $gitInfo.Found) { $missingList += "Git for Windows" }
    if ($missingList.Count -gt 0) {
        Write-Host ""
        Write-Warn "Eksik gereksinimler: $($missingList -join ', ')"
        Write-Host "      [1] Tam Kurulum veya [3] Sistem Gereksinimleri Kur secenegi eksik olanlari otomatik kurar." -ForegroundColor Yellow
    }

    Write-Host ""
    Write-Host "  [1] Tam Kurulum (Yeni PC: Portable Node.js + Git + Repo + .env + Firewall + Servis)" -ForegroundColor Green
    Write-Host "  [2] Guncelleme ve Bakim (Git Pull + Baileys + Log Temizligi + Restart)" -ForegroundColor Cyan
    Write-Host "  [3] Sadece Sistem Gereksinimleri Kur (Portable nodejs\ + Git)" -ForegroundColor White
    Write-Host "  [4] Ayarlar (Kurulum Dizini Tasi/Degistir, Port, Token, Firewall)" -ForegroundColor White
    Write-Host "  [5] Windows Otomatik Baslangic & Haftalik Guncelleme Gorevlerini Kur" -ForegroundColor White
    Write-Host "  [6] Durum, Saglik Kontrolu ve Yonetim Panelini Ac" -ForegroundColor White
    Write-Host "  [7] Onarim (Temiz npm install + PM2 Yeniden Kur, Oturumu Koru)" -ForegroundColor Yellow
    Write-Host "  [8] Oturum Yedekle / Geri Yukle (Backup & Restore .zip)" -ForegroundColor Cyan
    Write-Host "  [9] Kaldir (Uninstall: Servis, Gorevler ve Firewall Temizle)" -ForegroundColor Red
    Write-Host "  [0] Cikis" -ForegroundColor DarkGray
    Write-Host ""

    $choice = Read-Host "Seciminiz"
    switch ($choice) {
        "1" { Invoke-FullInstall }
        "2" { Invoke-UpdateOnly }
        "3" { Install-NodeJS | Out-Null; Install-GitForWindows | Out-Null }
        "4" { Invoke-EditSettings }
        "5" { Register-ScheduledTasks | Out-Null }
        "6" { Show-HealthCheck -openBrowser $true }
        "7" { Invoke-Repair }
        "8" { Invoke-BackupMenu }
        "9" { Invoke-Uninstall }
        "0" { Write-Info "Cikiliyor..."; return }
        default { Write-Warn "Gecersiz secim!" }
    }

    Write-Host ""
    Read-Host "Menuye donmek icin Enter'a basin" | Out-Null
}
