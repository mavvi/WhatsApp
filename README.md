# WhatsApp API Sunucusu (Baileys + PM2)

Metin ve medya gönderimi, web yönetim paneli, canlı WhatsApp Web sürüm takibi ve otomatik güncelleme destekli WhatsApp API sunucusu.

## Özellikler

- Doğrudan `web.whatsapp.com/sw.js` üzerinden canlı WhatsApp Web sürümü algılama ve önbellekleme (`wa_version_cache.json`)
- Web yönetim paneli ve canlı SSE log akışı (`http://localhost:3000`)
- Anti-Ban kuyruğu (Bottleneck + rastgele bekleme)
- Metin ve medya (görsel, video, belge) gönderimi + sahipsiz yükleme dosyalarının otomatik temizliği
- İzole PM2 servis yönetimi (`.pm2/`) ve Windows otomatik başlangıç desteği
- GitHub üzerinden tek komutla veya haftalık zamanlanmış otomatik güncelleme

---

## Yeni Bilgisayara Kurulum

### Yöntem 1 (Önerilen): Tek Komutluk PowerShell Kurulum / Yönetim Merkezi (`irm | iex`)
Node.js ve Git **kurulu olmasa bile** yeni bir Windows bilgisayarda **Yönetici PowerShell** açıp aşağıdaki tek satırı çalıştırmanız yeterlidir:

```powershell
$env:WA_TOKEN="BURAYA_TOKEN_YAZIN"; irm -Headers @{Authorization="Bearer $env:WA_TOKEN"} https://raw.githubusercontent.com/mavvi/WhatsApp/main/install.ps1 | iex
```

Açılan menüden `[1] Tam Kurulum` seçildiğinde otomatik olarak:
- **Node.js LTS** ve **Git** kurulu değilse otomatik indirip sessiz kurar (`winget` veya doğrudan resmi MSI/EXE ile Windows Server dahil her sürümde çalışır).
- Depoyu `--depth 1` ile hızlı klonlar ve `.env` dosyasını oluşturur.
- `npm install` ile bağımlılıkları kurar.
- Seçilen port için **Windows Güvenlik Duvarı (Firewall)** kuralını ekler.
- PM2 servisini başlatır, **otomatik başlangıç** (`WhatsApp_API_AutoStart`) ve **haftalık otomatik güncelleme** (`WhatsApp_API_AutoUpdate`) görevlerini tanımlar.
- `/health` sağlık kontrolü yapıp yerel + LAN adresini gösterir.

**Tamamen katılımsız (menüsüz) kurulum / güncelleme:**
```powershell
# Katilimsiz tam kurulum (ornek port 3000)
$env:WA_ACTION="install"; $env:WA_PORT="3000"; $env:WA_TOKEN="BURAYA_TOKEN_YAZIN"; irm -Headers @{Authorization="Bearer $env:WA_TOKEN"} https://raw.githubusercontent.com/mavvi/WhatsApp/main/install.ps1 | iex

# Katilimsiz guncelleme
$env:WA_ACTION="update"; $env:WA_TOKEN="BURAYA_TOKEN_YAZIN"; irm -Headers @{Authorization="Bearer $env:WA_TOKEN"} https://raw.githubusercontent.com/mavvi/WhatsApp/main/install.ps1 | iex
```

### Yöntem 2: Manuel Kurulum

1. **Ön Gereksinimler:** Node.js LTS (https://nodejs.org) ve Git for Windows (https://git-scm.com/download/win) kurun.
2. **Depoyu Hızlı Klonlayın:**
   ```powershell
   git clone --depth 1 https://github.com/mavvi/WhatsApp.git C:\whatsapp
   cd C:\whatsapp
   ```
3. **Kurulum ve Servis:**
   - `kur.bat` çalıştırın.
   - `servis_kur.bat` dosyasını **Yönetici olarak** çalıştırın.
   - Tarayıcıdan `http://localhost:3000` adresini açıp QR kodu okutun.

---

## Güncelleme ve Bakım

- **Manuel güncelleme:** `guncelle.bat` veya `servis.bat update`
  - GitHub `main` dalındaki yeni kodları çeker (`git pull --ff-only`).
  - `package.json` değiştiyse `npm install` çalıştırır.
  - Uyumlu yeni `@whiskeysockets/baileys` (`7.x`) sürümü varsa `package.json` dosyasını kirletmeden (`--no-save`) günceller.
  - 5 MB'ı aşan PM2 loglarını temizler, `server.js` sözdizimini doğrulayıp servisi yeniden başlatır.
- **Yerel değişiklik çakışması varsa:** `guncelle.bat --force` (yerel kod değişikliklerini `origin/main` ile eşitler; `baileys_auth_info/`, `.pm2/`, `.env` ve `nodejs/` korunur).
- **Haftalık otomatik güncelleme:** Yönetici yetkisiyle `guncelle.bat --schedule` çalıştırın (Her Pazar `04:00`'te `WhatsApp_API_AutoUpdate` görevi otomatik çalışır).

### Servis Komutları (`servis.bat`)
```bat
servis.bat start
servis.bat stop
servis.bat restart
servis.bat status
servis.bat log
servis.bat update
```

---

## İsteğe Bağlı Yapılandırma (`.env`)

`kur.bat` çalıştırıldığında `.env.example` dosyasından otomatik olarak `.env` oluşturulur (`.env` Git tarafından takip edilmez). Makineye özel port ve otomatik güncelleme token'ını bu dosyada tutabilirsiniz:

```env
PORT=3000
GITHUB_REPO=https://github.com/mavvi/WhatsApp.git
GITHUB_TOKEN=BURAYA_TOKEN_YAZIN
```

`GITHUB_TOKEN` tanımlı olduğunda `guncelle.bat` hem manuel çalışmada hem de Windows Görev Zamanlayıcı (`SYSTEM`) altında şifre sormadan GitHub'dan güncel kodları çeker.

---

## API Uç Noktaları

| Metod | Yol | Açıklama |
| --- | --- | --- |
| `GET` | `/status` | Bağlantı durumu, gönderim sayaçları, kuyruk ve aktif WA Web sürümü |
| `GET` | `/health` | Sağlık kontrolü (`status`, `connected`, `waVersion`, `uptimeSeconds`) |
| `GET` | `/qr` | Aktif QR kod verisi (`dataUrl`) veya bağlı durumu |
| `POST` | `/reset-session` | Oturumu sıfırlar ve yeni QR kod üretir |
| `GET` | `/events` | Canlı log akışı (SSE) |
| `POST` | `/send-message` | JSON `{ "phone": "5551234567", "message": "Merhaba" }` |
| `POST` | `/send-media` | `multipart/form-data`: `phone`, `caption` (opsiyonel), `file` |
