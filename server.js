// --- 1. SİSTEM VE KRİPTO YAPILANDIRMASI ---
const crypto = require('crypto');
if (!global.crypto) {
    global.crypto = crypto.webcrypto;
}

require('dotenv').config();
const express = require('express');
const { 
    makeWASocket, 
    useMultiFileAuthState, 
    DisconnectReason,
    fetchLatestBaileysVersion,
    makeCacheableSignalKeyStore,
    delay 
} = require('@whiskeysockets/baileys');
const pino = require('pino');
const qrcode = require('qrcode');
const cors = require('cors');
const path = require('path');
const multer = require('multer');
const fs = require('fs');
const helmet = require('helmet');
const Bottleneck = require('bottleneck');

// --- 2. AYARLAR VE DİZİNLER ---
const PORT = 3000;
const UPLOAD_DIR = path.join(__dirname, 'uploads');
const AUTH_DIR = path.join(__dirname, 'baileys_auth_info');

if (!fs.existsSync(UPLOAD_DIR)) fs.mkdirSync(UPLOAD_DIR, { recursive: true });
if (!fs.existsSync(AUTH_DIR)) fs.mkdirSync(AUTH_DIR, { recursive: true });

const app = express();
app.use(helmet({
    contentSecurityPolicy: false // Frontend'in sorunsuz çalışması için
}));
app.use(cors());
app.use(express.json({ limit: '50mb' }));
app.use(express.urlencoded({ extended: true, limit: '50mb' }));
app.use(express.static('public')); // Frontend dosyaları için

// --- 3. ANTI-BAN, KUYRUK YÖNETİMİ VE DURUM ---
const limiter = new Bottleneck({
    maxConcurrent: 1,
    minTime: 2000 // Teknik alt sınır
});
const getRandomDelay = () => Math.floor(Math.random() * (20000 - 10000 + 1) + 10000);

let sock;
let isConnected = false;
let qrCodeData = '';
let sentCount = 0;
let failedCount = 0;

// SSE Clients (Canlı Log ve Durum için)
let clients = [];
function sendEvent(type, data) {
    clients.forEach(client => {
        try {
            client.res.write(`event: ${type}\ndata: ${JSON.stringify(data)}\n\n`);
        } catch(e) {}
    });
}
function appLog(msg) {
    console.log(msg);
    sendEvent('log', { level: 'INFO', msg });
}
function appError(msg) {
    console.error(msg);
    sendEvent('log', { level: 'ERROR', msg });
}

// --- 4. YARDIMCI FONKSİYONLAR ---
const slugify = (text) => {
    const trMap = {
        'ç':'c','Ç':'C','ğ':'g','Ğ':'G','ş':'s','Ş':'S','ü':'u','Ü':'U','ı':'i','İ':'I','ö':'o','Ö':'O'
    };
    for (let key in trMap) { text = text.replace(new RegExp(key, 'g'), trMap[key]); }
    return text.replace(/[^a-zA-Z0-9.-]/g, '_');
};

const formatJID = (phone) => {
    let clean = phone.toString().replace(/[^0-9]/g, '');
    if (clean.startsWith('0')) clean = clean.substring(1);
    if (!clean.startsWith('90')) clean = '90' + clean;
    return clean + "@s.whatsapp.net";
};

// --- 5. WHATSAPP BAĞLANTI MANTIĞI ---
async function connectToWhatsApp() {
    const { state, saveCreds } = await useMultiFileAuthState(AUTH_DIR);
    let version;
    try {
        const v = await fetchLatestBaileysVersion();
        version = v.version;
    } catch (e) {
        version = [2, 3000, 1015901307]; 
    }

    sock = makeWASocket({
        version,
        auth: {
            creds: state.creds,
            keys: makeCacheableSignalKeyStore(state.keys, pino({ level: "silent" })),
        },
        printQRInTerminal: true,
        logger: pino({ level: 'silent' }),
        browser: ["Windows", "Chrome", "10.0"], 
        syncFullHistory: false,
    });

    sock.ev.on('creds.update', saveCreds);
    sock.ev.on('connection.update', async (update) => {
        const { connection, lastDisconnect, qr } = update;
        if (qr) {
            qrCodeData = await qrcode.toDataURL(qr);
            isConnected = false;
        }
        if (connection === 'open') {
            appLog('>> WhatsApp Bağlandı! Medya ayrımı ve Anti-Ban aktif.');
            isConnected = true;
            qrCodeData = '';
        }
        if (connection === 'close') {
            const statusCode = (lastDisconnect?.error)?.output?.statusCode;
            if (statusCode !== DisconnectReason.loggedOut) {
                appLog('>> Bağlantı koptu, yeniden bağlanılıyor...');
                setTimeout(connectToWhatsApp, 3000);
            } else {
                appLog('>> Oturum kapatıldı (Logged Out). Lütfen yeniden QR okutun.');
                isConnected = false;
                qrCodeData = '';
                try {
                    fs.rmSync(AUTH_DIR, { recursive: true, force: true });
                } catch(e) {}
                setTimeout(connectToWhatsApp, 3000);
            }
        }
    });
}

// --- 6. DOSYA YÜKLEME (MULTER) ---
const storage = multer.diskStorage({
    destination: (req, file, cb) => cb(null, UPLOAD_DIR),
    filename: (req, file, cb) => {
        cb(null, Date.now() + '-' + slugify(file.originalname));
    }
});
const upload = multer({ storage }).single('file');

// --- 7. API ENDPOINTS ---

app.get('/status', (req, res) => {
    res.json({
        state: isConnected ? 'Bağlı' : (qrCodeData ? 'QR Bekleniyor' : 'Bağlanıyor'),
        connected: isConnected,
        sentCount,
        failedCount,
        pending: limiter.queued() || 0,
        qrAvailable: !!qrCodeData
    });
});

app.get('/qr', (req, res) => {
    if (isConnected) return res.json({ status: 'connected' });
    if (qrCodeData) return res.json({ status: 'qr', dataUrl: qrCodeData });
    res.status(404).json({ status: 'waiting' });
});

app.post('/reset-session', async (req, res) => {
    appLog('Oturum sıfırlanıyor...');
    if (sock) {
        try { await sock.logout(); } catch(e) {}
        sock.end(undefined);
    }
    isConnected = false;
    qrCodeData = '';
    setTimeout(() => {
        try {
            fs.rmSync(AUTH_DIR, { recursive: true, force: true });
            fs.mkdirSync(AUTH_DIR, { recursive: true });
        } catch(e) {}
        connectToWhatsApp();
    }, 1000);
    res.json({ success: true });
});

app.get('/events', (req, res) => {
    res.setHeader('Content-Type', 'text/event-stream');
    res.setHeader('Cache-Control', 'no-cache');
    res.setHeader('Connection', 'keep-alive');
    res.flushHeaders();

    const client = { res };
    clients.push(client);

    req.on('close', () => {
        clients = clients.filter(c => c !== client);
    });
});

app.post('/send-message', (req, res) => {
    const { phone, message } = req.body;
    if (!isConnected) return res.status(503).json({ error: 'WhatsApp bağlı değil' });

    res.json({ success: true, message: 'Mesaj kuyruğa alındı.' });

    limiter.schedule(async () => {
        try {
            const waitTime = getRandomDelay();
            appLog(`>> Bekleniyor: ${waitTime/1000}s | Hedef: ${phone}`);
            await delay(waitTime);
            await sock.sendMessage(formatJID(phone), { text: message });
            sentCount++;
            appLog(`>> Metin iletildi: ${phone}`);
        } catch (error) {
            failedCount++;
            appError(`>> Metin hatası: ${error.message}`);
        }
    });
});

app.post('/send-media', (req, res) => {
    upload(req, res, async (err) => {
        if (!isConnected) return res.status(503).json({ success: false, error: 'WhatsApp bağlı değil' });
        if (err || !req.file) return res.status(400).json({ success: false, error: 'Dosya alınamadı' });

        const { phone, caption } = req.body;
        const filePath = req.file.path;

        res.json({ success: true, message: 'Medya kuyruğa alındı.' });

        limiter.schedule(async () => {
            try {
                const waitTime = getRandomDelay();
                appLog(`>> Bekleniyor: ${waitTime/1000}s | Hedef: ${phone}`);
                await delay(waitTime);

                const buffer = await fs.promises.readFile(filePath);
                const ext = path.extname(filePath).toLowerCase();
                const mimeType = req.file.mimetype;

                const isImage = ['.jpg', '.jpeg', '.png', '.webp'].includes(ext) || mimeType.includes('image');
                const isVideo = ['.mp4', '.mov'].includes(ext) || mimeType.includes('video');

                let messageOptions = {};

                if (isImage) {
                    messageOptions = { 
                        image: buffer, 
                        caption: caption || '',
                        mimetype: 'image/jpeg' 
                    };
                } else if (isVideo) {
                    messageOptions = { 
                        video: buffer, 
                        caption: caption || '',
                        mimetype: 'video/mp4' 
                    };
                } else {
                    messageOptions = { 
                        document: buffer, 
                        mimetype: mimeType, 
                        fileName: slugify(req.file.originalname),
                        caption: caption || '' 
                    };
                }

                const typeKey = Object.keys(messageOptions)[0];
                appLog(`>> WhatsApp Protokolü: [${typeKey}] gönderiliyor...`);

                await sock.sendMessage(formatJID(phone), messageOptions);
                sentCount++;
                appLog(`>> Gönderim tamamlandı.`);

            } catch (error) {
                failedCount++;
                appError(`>> Medya Hatası: ${error.message}`);
            } finally {
                if (fs.existsSync(filePath)) await fs.promises.unlink(filePath).catch(() => {});
            }
        });
    });
});

app.listen(PORT, () => appLog(`Sunucu aktif: ${PORT}`));
connectToWhatsApp();
