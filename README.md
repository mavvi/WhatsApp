# 🚀 WhatsApp Bot Server

Güvenli ve stabil WhatsApp Bot Server - Mesaj ve medya gönderimi için RESTful API

## ✨ Özellikler

- 📱 QR kod ile WhatsApp Web bağlantısı
- 💬 Metin mesajı gönderimi
- 📎 Dosya/medya gönderimi (resim, video, doküman)
- 🔗 URL üzerinden medya gönderimi
- 🛡️ Rate limiting koruması
- ✅ Telefon numarası validasyonu
- 🔄 Otomatik yeniden bağlanma
- 📊 Sağlık durumu kontrolü
- 🎨 Modern ve responsive web arayüzü

## 🔧 Kurulum

### Gereksinimler
- Node.js 16.0.0 veya üzeri
- npm veya yarn

### Adımlar

1. **Bağımlılıkları yükleyin:**
   ```bash
   npm install
   ```

2. **Sunucuyu başlatın:**
   ```bash
   npm start
   ```

3. **Tarayıcıda açın:**
   ```
   http://localhost:3000
   ```

4. **QR kodu okutun:**
   - WhatsApp uygulamanızı açın
   - Ayarlar > Bağlı Cihazlar > Cihaz Bağla
   - QR kodu okutun

## 📡 API Endpoints

### 1. Durum Kontrolü
```http
GET /status
```
**Yanıt:**
```json
{
  "isConnected": true
}
```

### 2. Mesaj Gönderme
```http
POST /send-message
Content-Type: application/json

{
  "phone": "5551234567",
  "message": "Merhaba! Bu bir test mesajıdır."
}
```

### 3. Dosya Gönderme
```http
POST /send-media
Content-Type: multipart/form-data

phone: 5551234567
caption: Dosya açıklaması (opsiyonel)
file: [dosya]
```

### 4. URL ile Medya Gönderme
```http
POST /send-media-url
Content-Type: application/json

{
  "phone": "5551234567",
  "url": "https://example.com/image.jpg",
  "caption": "Resim açıklaması"
}
```

### 5. Sağlık Kontrolü
```http
GET /health
```
**Yanıt:**
```json
{
  "status": "ok",
  "whatsapp": "connected",
  "timestamp": "2024-01-20T10:30:00.000Z"
}
```

## 🔒 Güvenlik Özellikleri

- **Rate Limiting:** Dakikada maksimum 10 istek
- **Input Validation:** Tüm girdiler doğrulanır
- **File Size Limit:** Maksimum 16MB dosya boyutu
- **Phone Validation:** Türkiye telefon numarası formatı kontrolü
- **WhatsApp Registration Check:** Numaranın WhatsApp'ta kayıtlı olup olmadığı kontrol edilir

## 📱 Desteklenen Dosya Formatları

- **Resimler:** JPEG, PNG, GIF
- **Dokümanlar:** PDF, DOC, DOCX
- **Diğer:** Çoğu dosya formatı desteklenir

## 🚨 Hata Kodları

| Kod | Açıklama |
|-----|----------|
| 400 | Geçersiz istek (eksik/hatalı parametreler) |
| 429 | Çok fazla istek (rate limit) |
| 500 | Sunucu hatası |

## 🔧 Yapılandırma

### Environment Variables
```bash
NODE_ENV=production  # production veya development
PORT=3000           # Sunucu portu (varsayılan: 3000)
```

### Geliştirme Modu
```bash
npm run dev
```

### Üretim Modu
```bash
npm run prod
```

## 📝 Telefon Numarası Formatı

- **Kabul edilen formatlar:**
  - `5551234567`
  - `05551234567`
  - `+905551234567`
  - `90 555 123 45 67`
  - `(555) 123-45-67`

- **Otomatik dönüştürülür:** `905551234567`

## 🛠️ Sorun Giderme

### WhatsApp Bağlantı Sorunları
1. QR kodu yeniden okutun
2. WhatsApp Web oturumlarını temizleyin
3. Sunucuyu yeniden başlatın

### Dosya Yükleme Sorunları
1. Dosya boyutunu kontrol edin (max 16MB)
2. Desteklenen format olduğundan emin olun
3. İnternet bağlantınızı kontrol edin

## 📊 Performans İpuçları

- Rate limiting sayesinde sunucu korunur
- Dosyalar gönderildikten sonra otomatik silinir
- Puppeteer headless modda çalışır (daha az kaynak)
- Bağlantı durumu sürekli izlenir

## 🤝 Katkıda Bulunma

1. Fork yapın
2. Feature branch oluşturun (`git checkout -b feature/amazing-feature`)
3. Commit yapın (`git commit -m 'Add amazing feature'`)
4. Push yapın (`git push origin feature/amazing-feature`)
5. Pull Request açın

## 📄 Lisans

Bu proje MIT lisansı altında lisanslanmıştır.

## ⚠️ Önemli Notlar

- Bu bot WhatsApp'ın resmi API'si değildir
- WhatsApp'ın kullanım şartlarına uygun kullanın
- Spam göndermek için kullanmayın
- Ticari kullanım için WhatsApp Business API'yi tercih edin

## 📞 Destek

Sorularınız için issue açabilir veya documentation'ı inceleyebilirsiniz.

---

**Made with ❤️ for WhatsApp automation**