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

### 1. Ön Gereksinimler
- **Node.js (LTS - v20+ önerilir):** https://nodejs.org adresinden sisteme kurun (veya taşınabilir `nodejs\` klasörünü proje dizinine koyun).
- **Git for Windows:** https://git-scm.com/download/win

### 2. Depoyu İndirme (Private Repo)
Depo **Private** olduğu için klonlama sırasında GitHub kimlik doğrulaması gerekir. İlk klonlamada `--depth 1` kullanmanız eski büyük geçmiş dosyalarını indirmeden hızlı kurulum sağlar:

```powershell
git clone --depth 1 https://github.com/mavvi/WhatsApp.git C:\whatsapp
cd C:\whatsapp
```

> **Çoklu bilgisayar / otomatik güncelleme tavsiyesi:** Diğer bilgisayarlarda GitHub üzerinden **sadece bu repoya özel, `Contents: Read-only` yetkili bir Fine-grained Personal Access Token (PAT)** ile klonlamanız önerilir. Böylece Windows Görev Zamanlayıcı (`SYSTEM`) altında arka planda şifre sormadan `git pull` çalışır ve istemci makineler depoya yazma yetkisine sahip olmaz:
> ```powershell
> git clone --depth 1 https://x-access-token:TOKENINIZ@github.com/mavvi/WhatsApp.git C:\whatsapp
> ```

### 3. Bağımlılıkların Kurulumu ve Servisin Başlatılması
1. `kur.bat` dosyasını çalıştırın (PM2 dahil tüm Node paketlerini kurar).
2. `servis_kur.bat` dosyasına sağ tıklayıp **Yönetici olarak çalıştır** deyin (PM2 servisini başlatır ve Windows açılışında otomatik başlatma görevi ekler).
3. Tarayıcıdan `http://localhost:3000` adresini açıp QR kodu okutun.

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
