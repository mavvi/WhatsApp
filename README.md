# WhatsApp API Sunucusu (Baileys + PM2)

Metin ve medya gönderimi, web yönetim paneli, canlı WhatsApp Web sürüm takibi ve otomatik güncelleme destekli WhatsApp API sunucusu.

## Özellikler

- Doğrudan `web.whatsapp.com/sw.js` üzerinden canlı WhatsApp Web sürümü algılama ve önbellekleme (`wa_version_cache.json`)
- Modern web yönetim paneli: bağlı hesap bilgisi, WA sürüm & çalışma süresi, canlı sürüm kontrolü, son gönderimler tablosu, log temizleme/indirme ve SSE akışı
- İsteğe bağlı oturum düşme / uzun kopma bildirimi (`.env` üzerinden Webhook veya Telegram Bot — boş bırakılırsa tamamen kapalı)
- Anti-Ban kuyruğu (Bottleneck + rastgele bekleme) ve sahipsiz yükleme dosyalarının otomatik temizliği
- İzole PM2 servis yönetimi (`.pm2/`, `ecosystem.config.js`), Windows otomatik başlangıç (açılış + 5 dakikalık bekçi) ve haftalık otomatik güncelleme
- Tek komutluk PowerShell kurulum, dizin taşıma, oturum yedekleme/geri yükleme (`.zip`) ve kaldırma merkezi (`irm https://mavvi.github.io/wa | iex`)
- GitHub Actions CI ile otomatik sözdizimi ve gizli bilgi taraması

---

## Yeni Bilgisayara Kurulum

### Yöntem 1 (Önerilen): Tek Komutluk PowerShell Kurulum / Yönetim Merkezi (`irm | iex`)
Node.js ve Git **kurulu olmasa bile** yeni bir Windows bilgisayarda **Yönetici PowerShell** açıp aşağıdaki kısa komutu çalıştırmanız yeterlidir:

```powershell
# Yeni PC (token vererek):
$env:WA_TOKEN="BURAYA_TOKEN_YAZIN"; irm https://mavvi.github.io/wa | iex

# Zaten kurulu PC (token'i C:\whatsapp\.env icinden otomatik okur) veya etkileşimli token girisi:
irm https://mavvi.github.io/wa | iex
```

Açılan menüden `[1] Tam Kurulum` seçildiğinde otomatik olarak:
- **Git** kurulu değilse bildirir ve otomatik sessiz kurar (`winget` veya resmi GitHub Releases kurulum dosyasıyla Windows Server dahil her sürümde çalışır).
- Depoyu `--depth 1` ile hızlı klonlar ve `.env` dosyasını oluşturur.
- Çalışma klasöründe `nodejs\` yoksa bildirir ve resmi `nodejs.org` üzerinden son **Node.js LTS taşınabilir (portable) ZIP** paketini doğrudan `<KurulumDizini>\nodejs\` içine izole olarak kurar.
- `npm install` ile bağımlılıkları kurar.
- Seçilen port için **Windows Güvenlik Duvarı (Firewall)** kuralını ekler.
- PM2 servisini `ecosystem.config.js` ile başlatır, **otomatik başlangıç** (`WhatsApp_API_AutoStart`: açılış + 5 dakikalık bekçi) ve **haftalık otomatik güncelleme** (`WhatsApp_API_AutoUpdate`) görevlerini tanımlar.
- `/health` sağlık kontrolü yapıp yerel + LAN adresini gösterir.

**Tamamen katılımsız (menüsüz) kurulum / güncelleme:**
```powershell
# Katilimsiz tam kurulum (ozel dizin ve port ornegi)
$env:WA_ACTION="install"; $env:WA_DIR="D:\Servisler\whatsapp"; $env:WA_PORT="3000"; $env:WA_TOKEN="BURAYA_TOKEN_YAZIN"; irm https://mavvi.github.io/wa | iex

# Katilimsiz guncelleme (kurulu PC'de dizin ve .env icindeki token otomatik bulunur)
$env:WA_ACTION="update"; irm https://mavvi.github.io/wa | iex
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

### Açılış Hızı ve Sağlamlık
* Açılış görevi artık `autostart.ps1` dosyasını çalıştırır. Bu betik servisin sağlığını kontrol eder, gerekirse PM2'yi `ecosystem.config.js` ile başlatır ve adımları zaman damgasıyla `.pm2\autostart.log` dosyasına yazar.
* Görev hem sistem açılışında hem de her 5 dakikada bir çalışır. Servis zaten sağlıklıysa hiçbir şey yapmaz; kapalıysa otomatik başlatır.
* Sunucu, ağ hazır olmasa bile WhatsApp sürüm bilgisini en fazla birkaç saniye içinde çözer ve önbellekteki sürümle hemen bağlanmayı dener. Böylece açılışta uzun bekleme olmaz.
* Medya yükleme boyutu `UPLOAD_MAX_MB` ile sınırlıdır. Yeni kurulumlarda `npm install`, npm 12'de git bağımlılığı engelini aşmak için `.npmrc` dosyasını (`allow-git=all`) otomatik kullanır.

### Servis Komutları ( `servis.bat` )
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
INSTALL_DIR=C:\whatsapp
PORT=3000
GITHUB_REPO=https://github.com/mavvi/WhatsApp.git
GITHUB_TOKEN=BURAYA_TOKEN_YAZIN

# Telefon bicimi (varsayilan ulke kodu: 90; + ile baslayan numaralar uluslararasi kabul edilir)
DEFAULT_COUNTRY_CODE=90
# Maksimum medya dosya boyutu (MB)
UPLOAD_MAX_MB=100

# Anti-ban gonderim ayarlari
SEND_MIN_INTERVAL_SEC=5     # Mesajlar arasi teknik alt sinir (saniye)
SEND_DELAY_MIN_SEC=10       # Rastgele bekleme alt siniri (saniye)
SEND_DELAY_MAX_SEC=20       # Rastgele bekleme ust siniri (saniye)
DAILY_SEND_LIMIT=100        # Gunluk toplam gonderim limiti (0 = sinirsiz)
PAUSE_AFTER_FAILURES=3      # Art arda hata olursa duraklatma esigi (0 = kapali)
PAUSE_MINUTES=30            # Duraklatma suresi (dakika)

# Istege bagli oturum dusme/kopma bildirimleri (bos birakilirsa kapali):
ALERT_WEBHOOK_URL=
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
ALERT_COOLDOWN_MINUTES=15
```

`GITHUB_TOKEN` tanımlı olduğunda `guncelle.bat` hem manuel çalışmada hem de Windows Görev Zamanlayıcı (`SYSTEM`) altında şifre sormadan GitHub'dan güncel kodları çeker. Bildirim alanları tamamen isteğe bağlıdır; boş bırakıldığında bildirim mekanizması devre dışıdır.

### Anti-ban davranışı
- Mesajlar aynı anda tek tek gönderilir. İki mesaj arasında `SEND_DELAY_MIN_SEC` ile `SEND_DELAY_MAX_SEC` arasında rastgele süre beklenir; ayrıca `SEND_MIN_INTERVAL_SEC` alt sınırı uygulanır.
- Günlük gönderim `DAILY_SEND_LIMIT` sayısına ulaşınca yeni mesajlar `429` ile reddedilir. Sayaç gece yarısı sıfırlanır.
- Art arda `PAUSE_AFTER_FAILURES` mesaj hata verirse kuyruk `PAUSE_MINUTES` boyunca duraklatılır; yeni mesajlar kaybolmaz, sırası gelince gönderilir. Bildirim ayarlıysa uyarı da gider.
- WhatsApp bağlantısı yokken kuyruktaki mesajlar silinmez; bağlantı gelene kadar bekletilir.
- Servis açılışta önce internet ve WhatsApp erişimini kısa bir zaman aşımıyla kontrol eder. Erişim yoksa 10 saniyede bir tekrar dener ve hazır olunca bağlanır.
- `/status` yanıtı `dailyLimit`, `dailyRemaining`, `sentToday`, `failedToday`, `paused`, `pauseRemainingSeconds` alanlarını içerir.

---

## API Uç Noktaları

| Metod | Yol | Açıklama |
| --- | --- | --- |
| `GET` | `/status` | Bağlantı durumu, bağlı hesap bilgisi, sayaçlar, kuyruk, WA/Baileys sürümü ve uptime |
| `GET` | `/health` | Sağlık kontrolü (`status`, `connected`, `waVersion`, `uptimeSeconds`) |
| `GET` | `/history` | Son 20 mesaj/medya gönderiminin durum geçmişi |
| `GET` | `/check-update` | Canlı WA Web ve npm Baileys sürüm karşılaştırması |
| `POST` | `/test-alert` | `.env` içinde bildirim tanımlıysa test bildirimi gönderir |
| `GET` | `/qr` | Aktif QR kod verisi (`dataUrl`) veya bağlı durumu |
| `POST` | `/reset-session` | Oturumu sıfırlar ve yeni QR kod üretir |
| `GET` | `/events` | Canlı log, durum ve geçmiş akışı (SSE) |
| `POST` | `/send-message` | JSON `{ "phone": "5551234567", "message": "Merhaba" }` |
| `POST` | `/send-media` | `multipart/form-data`: `phone`, `caption` (opsiyonel), `file` |
