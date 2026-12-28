# WhatsApp API - Acilista baslatma ve bekci (watchdog) betigi.
# Windows gorev zamanlayicisi tarafindan SYSTEM hesabiyla calistirilir.
# Servis saglikliysa hicbir sey yapmaz; degilse PM2 uzerinden baslatir.
# Not: PowerShell 5.1 uyumu icin bu dosya saf ASCII olmalidir.

$ErrorActionPreference = 'SilentlyContinue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$pm2Home = Join-Path $dir '.pm2'
if (-not (Test-Path $pm2Home)) { New-Item -ItemType Directory -Path $pm2Home -Force | Out-Null }
$logFile = Join-Path $pm2Home 'autostart.log'

# Log dosyasi 1 MB'i gecerse dondur
try {
    if ((Test-Path $logFile) -and ((Get-Item $logFile).Length -gt 1MB)) {
        Move-Item -Path $logFile -Destination ($logFile + '.1') -Force
    }
} catch {}

function Write-Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -Path $logFile -Value $line -Encoding ASCII
}

# Node.js: once kurulum klasorundeki tasinabilir surum, sonra sistemdeki
$localNode = Join-Path $dir 'nodejs\node.exe'
$nodeExe = $null
if (Test-Path $localNode) {
    $nodeExe = $localNode
    $env:Path = (Join-Path $dir 'nodejs') + ';' + $env:Path
} else {
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { $nodeExe = $cmd.Source }
}
if (-not $nodeExe -or -not (Test-Path $nodeExe)) {
    Write-Log 'HATA: node.exe bulunamadi (portable nodejs\ veya sistem Node.js yok).'
    exit 1
}

$pm2Bin = Join-Path $dir 'node_modules\pm2\bin\pm2'
if (-not (Test-Path $pm2Bin)) {
    Write-Log "HATA: PM2 bulunamadi ($pm2Bin). Once npm install calistirilmali."
    exit 1
}

$env:PM2_HOME = $pm2Home

# Port degerini .env icinden oku
$port = '3000'
$envFile = Join-Path $dir '.env'
if (Test-Path $envFile) {
    foreach ($line in Get-Content -Path $envFile -ErrorAction SilentlyContinue) {
        if ($line -match '^\s*PORT\s*=\s*([0-9]+)') { $port = $Matches[1] }
    }
}

function Test-Health {
    try {
        $h = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $port) -TimeoutSec 2
        return ($h.status -eq 'ok')
    } catch {
        return $false
    }
}

function Invoke-Pm2([string[]]$pm2Args) {
    $out = & $nodeExe $pm2Bin @pm2Args 2>&1
    $code = $LASTEXITCODE
    if ($out) {
        $text = ($out | Out-String).Trim()
        if ($text) {
            foreach ($ln in ($text -split "`r?`n")) {
                $clean = ($ln -replace '[^\x20-\x7E]', '').Trim()
                if ($clean) { Write-Log ("pm2: " + $clean) }
            }
        }
    }
    return $code
}

# Servis zaten calisiyorsa (bekci tetiklemesi) hemen cik
if (Test-Health) {
    exit 0
}

Write-Log "Baslatma basliyor (port: $port, node: $nodeExe)"
$ecosystem = Join-Path $dir 'ecosystem.config.js'
$serverJs = Join-Path $dir 'server.js'

for ($attempt = 1; $attempt -le 3; $attempt++) {
    Write-Log "Deneme $attempt/3"
    if (-not (Test-Health)) {
        if (Test-Path $ecosystem) {
            $rc = Invoke-Pm2 @('describe', 'whatsapp-api')
            if ($rc -eq 0) {
                $rc = Invoke-Pm2 @('startOrReload', $ecosystem, '--update-env')
            } else {
                $rc = Invoke-Pm2 @('start', $ecosystem, '--update-env')
            }
        } else {
            $rc = Invoke-Pm2 @('restart', 'whatsapp-api', '--update-env')
            if ($rc -ne 0) {
                $rc = Invoke-Pm2 @('start', $serverJs, '--name', 'whatsapp-api', '--update-env')
            }
        }
        Write-Log "PM2 komut sonucu: $rc"
        if ($rc -eq 0) {
            Invoke-Pm2 @('save') | Out-Null
        }
    }

    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-Health) {
            Write-Log "Servis AKTIF (port: $port)."
            exit 0
        }
    }
    Start-Sleep -Seconds 1
}

Write-Log 'HATA: Servis 3 denemede baslatilamadi. Ayrintilar: .pm2\logs\ klasoru.'
exit 1
