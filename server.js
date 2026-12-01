// --- 1. SİSTEM VE KRİPTO YAPILANDIRMASI ---
const crypto = require('crypto');
if (!global.crypto) {
    global.crypto = crypto.webcrypto;
}

require('dotenv').config();
const express = require('express');
const https = require('https');
const baileys = require('@whiskeysockets/baileys');
const makeWASocket = baileys.makeWASocket || baileys.default;
const {
    useMultiFileAuthState,
    DisconnectReason,
    fetchLatestBaileysVersion,
    fetchLatestWaWebVersion,
    makeCacheableSignalKeyStore,
    delay
} = baileys;
const wait = typeof delay === 'function' ? delay : (ms) => new Promise((r) => setTimeout(r, ms));
const pino = require('pino');
const qrcode = require('qrcode');
const cors = require('cors');
const path = require('path');
const multer = require('multer');
const fs = require('fs');
const helmet = require('helmet');
const Bottleneck = require('bottleneck');

// --- 2. AYARLAR VE DİZİNLER ---
const PORT = Number(process.env.PORT) || 3000;
const UPLOAD_DIR = path.join(__dirname, 'uploads');
const AUTH_DIR = path.join(__dirname, 'baileys_auth_info');
const VERSION_CACHE_FILE = path.join(__dirname, 'wa_version_cache.json');
const FALLBACK_WA_VERSION = [2, 3000, 1056658690];
const VERSION_REFRESH_INTERVAL_MS = 6 * 60 * 60 * 1000; // 6 saat
const UPLOAD_MAX_AGE_MS = 60 * 60 * 1000; // 1 saat

if (!fs.existsSync(UPLOAD_DIR)) fs.mkdirSync(UPLOAD_DIR, { recursive: true });
if (!fs.existsSync(AUTH_DIR)) fs.mkdirSync(AUTH_DIR, { recursive: true });

const app = express();
app.use(helmet({
    contentSecurityPolicy: false // Frontend'in sorunsuz çalışması için
}));
app.use(cors());
app.use(express.json({ limit: '50mb' }));
app.use(express.urlencoded({ extended: true, limit: '50mb' }));
app.use(express.static(path.join(__dirname, 'public'))); // Frontend dosyaları için

// --- 3. ANTI-BAN, KUYRUK YÖNETİMİ VE DURUM ---
const limiter = new Bottleneck({
    maxConcurrent: 1,
    minTime: 5000 // Teknik alt sınır
});
const getRandomDelay = () => Math.floor(Math.random() * (20000 - 10000 + 1) + 10000);

let sock = null;
let reconnectTimer = null;
let reconnectAttempts = 0;
let isConnected = false;
let qrCodeData = '';
let currentWaVersion = null;
let sentCount = 0;
let failedCount = 0;

// SSE Clients (Canlı Log ve Durum için)
let clients = [];
function sendEvent(type, data) {
    const payload = `event: ${type}\ndata: ${JSON.stringify(data)}\n\n`;
    clients = clients.filter((client) => {
        try {
            client.res.write(payload);
            return true;
        } catch (e) {
            return false;
        }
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

// SSE bağlantılarını canlı tut (30 saniyede bir heartbeat)
setInterval(() => {
    clients = clients.filter((client) => {
        try {
            client.res.write(': heartbeat\n\n');
            return true;
        } catch (e) {
            return false;
        }
    });
}, 30000).unref();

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

function isValidVersionTuple(v) {
    return Array.isArray(v) && v.length === 3 && v.every((n) => Number.isInteger(n) && n >= 0);
}

function readCachedWaVersion() {
    try {
        if (!fs.existsSync(VERSION_CACHE_FILE)) return null;
        const raw = JSON.parse(fs.readFileSync(VERSION_CACHE_FILE, 'utf8'));
        if (isValidVersionTuple(raw?.version)) {
            return raw.version;
        }
    } catch (e) {}
    return null;
}

function writeCachedWaVersion(version) {
    if (!isValidVersionTuple(version)) return;
    try {
        fs.writeFileSync(
            VERSION_CACHE_FILE,
            JSON.stringify({ version, updatedAt: new Date().toISOString() }, null, 2),
            'utf8'
        );
    } catch (e) {}
}

// Baileys sürümünden tamamen bağımsız olarak canlı WhatsApp Web sürümünü doğrudan çeker
function fetchWaWebVersionDirect(timeoutMs = 10000) {
    return new Promise((resolve, reject) => {
        const req = https.get(
            'https://web.whatsapp.com/sw.js',
            {
                headers: {
                    'sec-fetch-site': 'none',
                    'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
                },
                timeout: timeoutMs
            },
            (res) => {
                if (res.statusCode !== 200) {
                    res.resume();
                    return reject(new Error(`HTTP ${res.statusCode}`));
                }
                let body = '';
                res.setEncoding('utf8');
                res.on('data', (chunk) => { body += chunk; });
                res.on('end', () => {
                    const match = body.match(/\\?"client_revision\\?":\s*(\d+)/);
                    if (!match || !match[1]) {
                        return reject(new Error('client_revision bulunamadi'));
                    }
                    const rev = parseInt(match[1], 10);
                    if (!Number.isInteger(rev) || rev <= 0) {
                        return reject(new Error('Gecersiz client_revision'));
                    }
                    resolve([2, 3000, rev]);
                });
            }
        );
        req.on('timeout', () => {
            req.destroy(new Error('Zaman asimi'));
        });
        req.on('error', reject);
    });
}

async function getWhatsAppVersion() {
    // 1. Doğrudan web.whatsapp.com/sw.js üzerinden canlı sürüm (tüm Baileys sürümlerinden bağımsız)
    try {
        const directVersion = await fetchWaWebVersionDirect();
        if (isValidVersionTuple(directVersion)) {
            writeCachedWaVersion(directVersion);
            return directVersion;
        }
    } catch (e) {}

    // 2. Baileys yerleşik fetchLatestWaWebVersion (mevcutsa)
    if (typeof fetchLatestWaWebVersion === 'function') {
        try {
            const waWeb = await fetchLatestWaWebVersion();
            if (waWeb?.isLatest && isValidVersionTuple(waWeb.version)) {
                writeCachedWaVersion(waWeb.version);
                return waWeb.version;
            }
        } catch (e) {}
    }

    // 3. Yerel önbellekteki son çalışan canlı sürüm
    const cached = readCachedWaVersion();
    if (cached) {
        return cached;
    }

    // 4. Baileys GitHub sürümü (mevcutsa)
    if (typeof fetchLatestBaileysVersion === 'function') {
        try {
            const baileysVer = await fetchLatestBaileysVersion();
            if (isValidVersionTuple(baileysVer?.version)) {
                return baileysVer.version;
            }
        } catch (e) {}
    }

    // 5. Son çare yedek sürüm
    return FALLBACK_WA_VERSION;
}

// Periyodik olarak canlı WA Web sürüm önbelleğini arka planda güncel tut
async function refreshVersionCacheSilently() {
    try {
        const latest = await fetchWaWebVersionDirect();
        if (isValidVersionTuple(latest)) {
            const prev = readCachedWaVersion();
            writeCachedWaVersion(latest);
            if (prev && prev.join('.') !== latest.join('.')) {
                appLog(`>> Yeni WhatsApp Web sürümü algılandı: v${latest.join('.')} (sonraki bağlantıda otomatik kullanılacak)`);
            }
        }
    } catch (e) {}
}
setInterval(refreshVersionCacheSilently, VERSION_REFRESH_INTERVAL_MS).unref();

// uploads klasöründe sahipsiz kalan eski geçici dosyaları otomatik temizle
async function cleanupOldUploads() {
    try {
        const files = await fs.promises.readdir(UPLOAD_DIR);
        const now = Date.now();
        let removed = 0;
        for (const file of files) {
            const fullPath = path.join(UPLOAD_DIR, file);
            try {
                const stat = await fs.promises.stat(fullPath);
                if (stat.isFile() && (now - stat.mtimeMs) > UPLOAD_MAX_AGE_MS) {
                    await fs.promises.unlink(fullPath);
                    removed++;
                }
            } catch (e) {}
        }
        if (removed > 0) {
            appLog(`>> Bakım: ${removed} adet eski geçici yükleme dosyası temizlendi.`);
        }
    } catch (e) {}
}
cleanupOldUploads();
setInterval(cleanupOldUploads, UPLOAD_MAX_AGE_MS).unref();

async function waitForConnection(maxWaitMs = 15000) {
    const start = Date.now();
    while ((!isConnected || !sock) && (Date.now() - start) < maxWaitMs) {
        await wait(1000);
    }
    return isConnected && !!sock;
}

// --- 5. WHATSAPP BAĞLANTI MANTIĞI ---
function scheduleReconnect(ms = 3000) {
    if (reconnectTimer) clearTimeout(reconnectTimer);
    reconnectTimer = setTimeout(() => {
        reconnectTimer = null;
        connectToWhatsApp();
    }, ms);
}

async function connectToWhatsApp() {
    if (reconnectTimer) {
        clearTimeout(reconnectTimer);
        reconnectTimer = null;
    }

    if (sock) {
        try {
            sock.ev.removeAllListeners('connection.update');
            sock.ev.removeAllListeners('creds.update');
            sock.end(undefined);
        } catch (e) {}
        sock = null;
    }

    try {
        if (!fs.existsSync(AUTH_DIR)) fs.mkdirSync(AUTH_DIR, { recursive: true });
        const { state, saveCreds } = await useMultiFileAuthState(AUTH_DIR);
        const version = await getWhatsAppVersion();
        currentWaVersion = version;
        appLog(`>> WhatsApp bağlantısı başlatılıyor (WA Web v${version.join('.')})...`);

        const keys = typeof makeCacheableSignalKeyStore === 'function'
            ? makeCacheableSignalKeyStore(state.keys, pino({ level: "silent" }))
            : state.keys;

        const currentSock = makeWASocket({
            version,
            auth: {
                creds: state.creds,
                keys,
            },
            logger: pino({ level: 'silent' }),
            browser: ["Windows", "Chrome", "10.0"],
            syncFullHistory: false,
        });
        sock = currentSock;

        currentSock.ev.on('creds.update', saveCreds);
        currentSock.ev.on('connection.update', async (update) => {
            if (sock !== currentSock) return;
            const { connection, lastDisconnect, qr } = update;
            if (qr) {
                reconnectAttempts = 0;
                qrCodeData = await qrcode.toDataURL(qr);
                isConnected = false;
                appLog('>> Yeni QR kod oluşturuldu. WhatsApp ile okutun.');
            }
            if (connection === 'open') {
                reconnectAttempts = 0;
                appLog('>> WhatsApp Bağlandı! Medya ayrımı ve Anti-Ban aktif.');
                isConnected = true;
                qrCodeData = '';
            }
            if (connection === 'close') {
                isConnected = false;
                const statusCode = (lastDisconnect?.error)?.output?.statusCode;
                const reason = (lastDisconnect?.error)?.message || '';

                if (statusCode === DisconnectReason.loggedOut) {
                    reconnectAttempts = 0;
                    appLog('>> Oturum kapatıldı (Logged Out). Lütfen yeniden QR okutun.');
                    qrCodeData = '';
                    try {
                        fs.rmSync(AUTH_DIR, { recursive: true, force: true });
                        fs.mkdirSync(AUTH_DIR, { recursive: true });
                    } catch (e) {}
                    scheduleReconnect(3000);
                } else if (statusCode === DisconnectReason.restartRequired) {
                    reconnectAttempts = 0;
                    appLog('>> WhatsApp oturum yenilemesi istedi (515), hızlıca yeniden bağlanılıyor...');
                    scheduleReconnect(1500);
                } else if (statusCode === DisconnectReason.connectionReplaced) {
                    appError('>> Oturum başka bir cihaz/örnek tarafından devralındı (440). 15 sn sonra tekrar denenecek.');
                    scheduleReconnect(15000);
                } else {
                    reconnectAttempts++;
                    const backoffMs = Math.min(3000 * Math.pow(2, Math.min(reconnectAttempts - 1, 4)), 60000);
                    const detail = `kod: ${statusCode ?? 'bilinmiyor'}${reason ? ', ' + reason : ''}`;
                    appLog(`>> Bağlantı koptu (${detail}), ${Math.round(backoffMs / 1000)} sn sonra yeniden bağlanılıyor...`);
                    scheduleReconnect(backoffMs);
                }
            }
        });
    } catch (error) {
        reconnectAttempts++;
        const backoffMs = Math.min(5000 * Math.pow(2, Math.min(reconnectAttempts - 1, 3)), 60000);
        appError(`>> Bağlantı başlatma hatası: ${error.message} (${Math.round(backoffMs / 1000)} sn sonra tekrar denenecek)`);
        scheduleReconnect(backoffMs);
    }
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

app.get('/health', (req, res) => {
    res.json({
        status: 'ok',
        connected: isConnected,
        state: isConnected ? 'connected' : (qrCodeData ? 'qr' : 'connecting'),
        waVersion: currentWaVersion ? currentWaVersion.join('.') : null,
        uptimeSeconds: Math.floor(process.uptime()),
        timestamp: new Date().toISOString()
    });
});

app.get('/status', (req, res) => {
    res.json({
        state: isConnected ? 'Bağlı' : (qrCodeData ? 'QR Bekleniyor' : 'Bağlanıyor'),
        connected: isConnected,
        sentCount,
        failedCount,
        pending: limiter.queued() || 0,
        qrAvailable: !!qrCodeData,
        waVersion: currentWaVersion ? currentWaVersion.join('.') : null
    });
});

app.get('/qr', (req, res) => {
    if (isConnected) return res.json({ status: 'connected' });
    if (qrCodeData) return res.json({ status: 'qr', dataUrl: qrCodeData });
    res.status(404).json({ status: 'waiting' });
});

app.post('/reset-session', async (req, res) => {
    appLog('Oturum sıfırlanıyor...');
    if (reconnectTimer) {
        clearTimeout(reconnectTimer);
        reconnectTimer = null;
    }
    reconnectAttempts = 0;
    if (sock) {
        const oldSock = sock;
        sock = null;
        try {
            oldSock.ev.removeAllListeners('connection.update');
            oldSock.ev.removeAllListeners('creds.update');
            await oldSock.logout();
        } catch (e) {}
        try { oldSock.end(undefined); } catch (e) {}
    }
    isConnected = false;
    qrCodeData = '';
    reconnectTimer = setTimeout(() => {
        reconnectTimer = null;
        try {
            fs.rmSync(AUTH_DIR, { recursive: true, force: true });
            fs.mkdirSync(AUTH_DIR, { recursive: true });
        } catch (e) {}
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
        clients = clients.filter((c) => c !== client);
    });
});

app.post('/send-message', (req, res) => {
    const { phone, message } = req.body || {};
    if (!isConnected) return res.status(503).json({ error: 'WhatsApp bağlı değil' });
    if (!phone || !message) return res.status(400).json({ error: 'Telefon ve mesaj zorunludur' });

    res.json({ success: true, message: 'Mesaj kuyruğa alındı.' });

    limiter.schedule(async () => {
        try {
            const waitTime = getRandomDelay();
            appLog(`>> Bekleniyor: ${waitTime / 1000}s | Hedef: ${phone}`);
            await wait(waitTime);
            const ready = await waitForConnection(15000);
            if (!ready) {
                throw new Error('WhatsApp bağlantısı gönderim sırasında kapalıydı');
            }
            await sock.sendMessage(formatJID(phone), { text: String(message) });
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
        const filePath = req.file?.path;
        const removeFile = () => {
            if (filePath && fs.existsSync(filePath)) {
                fs.promises.unlink(filePath).catch(() => {});
            }
        };

        if (!isConnected) {
            removeFile();
            return res.status(503).json({ success: false, error: 'WhatsApp bağlı değil' });
        }
        if (err || !req.file) {
            removeFile();
            return res.status(400).json({ success: false, error: 'Dosya alınamadı' });
        }

        const { phone, caption } = req.body || {};
        if (!phone) {
            removeFile();
            return res.status(400).json({ success: false, error: 'Telefon numarası zorunludur' });
        }

        res.json({ success: true, message: 'Medya kuyruğa alındı.' });

        limiter.schedule(async () => {
            try {
                const waitTime = getRandomDelay();
                appLog(`>> Bekleniyor: ${waitTime / 1000}s | Hedef: ${phone}`);
                await wait(waitTime);

                const ready = await waitForConnection(15000);
                if (!ready) {
                    throw new Error('WhatsApp bağlantısı gönderim sırasında kapalıydı');
                }

                const buffer = await fs.promises.readFile(filePath);
                const ext = path.extname(filePath).toLowerCase();
                const mimeType = req.file.mimetype || 'application/octet-stream';

                const isImage = ['.jpg', '.jpeg', '.png', '.webp'].includes(ext) || mimeType.includes('image');
                const isVideo = ['.mp4', '.mov'].includes(ext) || mimeType.includes('video');

                let messageOptions = {};

                if (isImage) {
                    const imageMime = ['image/jpeg', 'image/png', 'image/webp', 'image/gif'].includes(mimeType)
                        ? mimeType
                        : (ext === '.png' ? 'image/png' : ext === '.webp' ? 'image/webp' : 'image/jpeg');
                    messageOptions = {
                        image: buffer,
                        caption: caption || '',
                        mimetype: imageMime
                    };
                } else if (isVideo) {
                    messageOptions = {
                        video: buffer,
                        caption: caption || '',
                        mimetype: mimeType.includes('video') ? mimeType : 'video/mp4'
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
                removeFile();
            }
        });
    });
});

// Beklenmeyen hatalarda sürecin sessizce çökmesini önle
process.on('unhandledRejection', (reason) => {
    appError(`>> İşlenmeyen Promise hatası: ${reason?.message || reason}`);
});
process.on('uncaughtException', (err) => {
    appError(`>> Beklenmeyen sistem hatası: ${err?.message || err}`);
});

app.listen(PORT, () => appLog(`Sunucu aktif: ${PORT}`));
connectToWhatsApp();
