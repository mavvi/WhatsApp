// --- 1. SİSTEM VE KRİPTO YAPILANDIRMASI ---
const crypto = require('crypto');
if (!global.crypto) {
    global.crypto = crypto.webcrypto;
}

require('dotenv').config();
const express = require('express');
const https = require('https');
const http = require('http');
const os = require('os');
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
const HOSTNAME = os.hostname();
const UPLOAD_DIR = path.join(__dirname, 'uploads');
const AUTH_DIR = path.join(__dirname, 'baileys_auth_info');
const VERSION_CACHE_FILE = path.join(__dirname, 'wa_version_cache.json');
const FALLBACK_WA_VERSION = [2, 3000, 1056665813];
const VERSION_REFRESH_INTERVAL_MS = 6 * 60 * 60 * 1000; // 6 saat
const UPLOAD_MAX_AGE_MS = 60 * 60 * 1000; // 1 saat

// İsteğe bağlı bildirim ayarları (.env içinden; boşsa tamamen kapalı)
const ALERT_WEBHOOK_URL = (process.env.ALERT_WEBHOOK_URL || '').trim();
const TELEGRAM_BOT_TOKEN = (process.env.TELEGRAM_BOT_TOKEN || '').trim();
const TELEGRAM_CHAT_ID = (process.env.TELEGRAM_CHAT_ID || '').trim();
const ALERT_COOLDOWN_MS = (Number(process.env.ALERT_COOLDOWN_MINUTES) || 15) * 60 * 1000;
const ALERTS_ENABLED = Boolean(ALERT_WEBHOOK_URL || (TELEGRAM_BOT_TOKEN && TELEGRAM_CHAT_ID));
const DEFAULT_COUNTRY_CODE = (process.env.DEFAULT_COUNTRY_CODE || '90').replace(/[^0-9]/g, '') || '90';
const UPLOAD_MAX_MB = Number(process.env.UPLOAD_MAX_MB) > 0 ? Number(process.env.UPLOAD_MAX_MB) : 100;
const VERSION_FETCH_TIMEOUT_MS = 4000;

// Anti-ban gonderim ayarlari (.env uzerinden degistirilebilir)
function readNumberEnv(name, fallback, min = 0) {
    const raw = process.env[name];
    if (raw === undefined || String(raw).trim() === '') return fallback;
    const value = Number(raw);
    if (!Number.isFinite(value) || value < min) return fallback;
    return value;
}
const SEND_MIN_INTERVAL_MS = Math.round(readNumberEnv('SEND_MIN_INTERVAL_SEC', 5, 1) * 1000);
const SEND_DELAY_MIN_MS = Math.round(readNumberEnv('SEND_DELAY_MIN_SEC', 10, 1) * 1000);
const SEND_DELAY_MAX_MS = Math.max(SEND_DELAY_MIN_MS, Math.round(readNumberEnv('SEND_DELAY_MAX_SEC', 20, 1) * 1000));
const DAILY_SEND_LIMIT = Math.floor(readNumberEnv('DAILY_SEND_LIMIT', 100, 0)); // 0 = sinirsiz
const PAUSE_AFTER_FAILURES = Math.floor(readNumberEnv('PAUSE_AFTER_FAILURES', 3, 0)); // 0 = kapali
const PAUSE_DURATION_MS = Math.round(readNumberEnv('PAUSE_MINUTES', 30, 1) * 60 * 1000);
const INTERNET_CHECK_TIMEOUT_MS = 4000;

let BAILEYS_PKG_VERSION = 'bilinmiyor';
try {
    BAILEYS_PKG_VERSION = require('@whiskeysockets/baileys/package.json').version;
} catch (e) {}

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
    minTime: SEND_MIN_INTERVAL_MS // Teknik alt sınır
});
const getRandomDelay = () => Math.floor(Math.random() * (SEND_DELAY_MAX_MS - SEND_DELAY_MIN_MS + 1) + SEND_DELAY_MIN_MS);

let sock = null;
let reconnectTimer = null;
let reconnectAttempts = 0;
let internetRetryCount = 0;
let isConnected = false;
let qrCodeData = '';
let currentWaVersion = null;
let connectedUser = null;
let sentCount = 0;
let failedCount = 0;
let consecutiveFailures = 0;
let pauseUntil = 0;
let dailyUsage = { date: '', accepted: 0, sent: 0, failed: 0 };
let lastDisconnectAlertAt = 0;
let messageSeq = 0;

function getLocalDateKey(date = new Date()) {
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

function getDailyUsage() {
    const today = getLocalDateKey();
    if (dailyUsage.date !== today) {
        dailyUsage = { date: today, accepted: 0, sent: 0, failed: 0 };
    }
    return dailyUsage;
}

function getPauseRemainingMs() {
    return Math.max(0, pauseUntil - Date.now());
}

function tryReserveDailyQuota() {
    const usage = getDailyUsage();
    if (DAILY_SEND_LIMIT > 0 && usage.accepted >= DAILY_SEND_LIMIT) return false;
    usage.accepted++;
    return true;
}

function triggerSendPause(reason) {
    pauseUntil = Date.now() + PAUSE_DURATION_MS;
    consecutiveFailures = 0;
    const minutes = Math.max(1, Math.round(PAUSE_DURATION_MS / 60000));
    appLog(`>> Güvenlik duraklaması: art arda hatalar nedeniyle gönderim ${minutes} dk duraklatıldı (${reason}).`);
    sendAlert(
        'send_paused',
        'Gonderim Gecici Olarak Duraklatildi',
        `Ardisik hatalar nedeniyle ${minutes} dakika duraklatildi (${reason}).`
    ).catch(() => {});
    sendEvent('status', getStatusPayload());
}

const MAX_RECENT_MESSAGES = 20;
const MAX_RECENT_LOGS = 80;
let recentMessages = [];
let recentLogs = [];

function recordMessage(entry) {
    recentMessages.unshift(entry);
    if (recentMessages.length > MAX_RECENT_MESSAGES) {
        recentMessages = recentMessages.slice(0, MAX_RECENT_MESSAGES);
    }
    sendEvent('history', recentMessages);
}

function updateMessage(id, patch) {
    const item = recentMessages.find((m) => m.id === id);
    if (item) {
        Object.assign(item, patch);
        sendEvent('history', recentMessages);
    }
}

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
function pushLog(level, msg) {
    const entry = { level, msg, time: new Date().toISOString() };
    recentLogs.push(entry);
    if (recentLogs.length > MAX_RECENT_LOGS) {
        recentLogs = recentLogs.slice(-MAX_RECENT_LOGS);
    }
    sendEvent('log', entry);
}
function appLog(msg) {
    console.log(msg);
    pushLog('INFO', msg);
}
function appError(msg) {
    console.error(msg);
    pushLog('ERROR', msg);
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

// --- 4. İSTEĞE BAĞLI BİLDİRİM SİSTEMİ (WEBHOOK / TELEGRAM) ---
function postJson(targetUrl, bodyObj, timeoutMs = 10000) {
    return new Promise((resolve, reject) => {
        try {
            const parsed = new URL(targetUrl);
            const lib = parsed.protocol === 'http:' ? http : https;
            const payload = JSON.stringify(bodyObj);
            const req = lib.request(
                {
                    hostname: parsed.hostname,
                    port: parsed.port || (parsed.protocol === 'http:' ? 80 : 443),
                    path: parsed.pathname + parsed.search,
                    method: 'POST',
                    headers: {
                        'Content-Type': 'application/json',
                        'Content-Length': Buffer.byteLength(payload)
                    },
                    timeout: timeoutMs
                },
                (res) => {
                    res.resume();
                    if (res.statusCode >= 200 && res.statusCode < 300) {
                        resolve(res.statusCode);
                    } else {
                        reject(new Error(`HTTP ${res.statusCode}`));
                    }
                }
            );
            req.on('timeout', () => req.destroy(new Error('Zaman asimi')));
            req.on('error', reject);
            req.write(payload);
            req.end();
        } catch (e) {
            reject(e);
        }
    });
}

async function sendAlert(eventType, title, detail = '', bypassCooldown = false) {
    if (!ALERTS_ENABLED) return { sent: false, reason: 'disabled' };

    const now = Date.now();
    if (!bypassCooldown && (now - lastDisconnectAlertAt) < ALERT_COOLDOWN_MS) {
        return { sent: false, reason: 'cooldown' };
    }
    if (!bypassCooldown) {
        lastDisconnectAlertAt = now;
    }

    const header = `[${HOSTNAME}:${PORT}] ${title}`;
    const fullText = detail ? `${header}\n${detail}` : header;
    const results = [];

    if (ALERT_WEBHOOK_URL) {
        try {
            await postJson(ALERT_WEBHOOK_URL, {
                event: eventType,
                host: HOSTNAME,
                port: PORT,
                title,
                detail,
                text: fullText,
                content: fullText,
                timestamp: new Date().toISOString()
            });
            results.push('webhook:ok');
        } catch (e) {
            appError(`>> Webhook bildirim hatası: ${e.message}`);
            results.push(`webhook:err(${e.message})`);
        }
    }

    if (TELEGRAM_BOT_TOKEN && TELEGRAM_CHAT_ID) {
        try {
            const tgUrl = `https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage`;
            await postJson(tgUrl, {
                chat_id: TELEGRAM_CHAT_ID,
                text: fullText
            });
            results.push('telegram:ok');
        } catch (e) {
            appError(`>> Telegram bildirim hatası: ${e.message}`);
            results.push(`telegram:err(${e.message})`);
        }
    }

    if (results.some((r) => r.endsWith(':ok'))) {
        appLog(`>> Bildirim gönderildi (${eventType}): ${results.join(', ')}`);
    }
    return { sent: results.some((r) => r.endsWith(':ok')), results };
}

// --- 5. YARDIMCI FONKSİYONLAR ---
const slugify = (text) => {
    const trMap = {
        'ç':'c','Ç':'C','ğ':'g','Ğ':'G','ş':'s','Ş':'S','ü':'u','Ü':'U','ı':'i','İ':'I','ö':'o','Ö':'O'
    };
    for (let key in trMap) { text = text.replace(new RegExp(key, 'g'), trMap[key]); }
    return text.replace(/[^a-zA-Z0-9.-]/g, '_');
};

const formatJID = (phone) => {
    const raw = String(phone ?? '').trim();
    if (!raw) return '';
    // Grup / zaten JID formatinda gelirse oldugu gibi birak
    if (raw.includes('@')) return raw;
    const hasPlus = raw.startsWith('+');
    let clean = raw.replace(/[^0-9]/g, '');
    // Uluslararasi format: +90..., 0090... => ulke kodu zaten var, tekrar ekleme
    const isInternational = hasPlus || clean.startsWith('00');
    if (clean.startsWith('00')) clean = clean.substring(2);
    if (!isInternational) {
        if (clean.startsWith('0')) clean = clean.substring(1);
        if (!clean.startsWith(DEFAULT_COUNTRY_CODE)) clean = DEFAULT_COUNTRY_CODE + clean;
    }
    if (clean.length < 7) return '';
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
                res.on('error', reject);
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

// Bir Promise'e kesin ust sinir koyar (Baileys fetch fonksiyonlarinda zaman asimi yok)
function withTimeout(promise, ms, label = 'Zaman asimi') {
    let timer = null;
    const timeout = new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error(label)), ms);
    });
    return Promise.race([promise, timeout]).finally(() => {
        if (timer) clearTimeout(timer);
    });
}

function fetchLatestBaileysNpmVersion(timeoutMs = 8000) {
    return new Promise((resolve, reject) => {
        const req = https.get(
            'https://registry.npmjs.org/@whiskeysockets/baileys/latest',
            {
                headers: { 'Accept': 'application/json', 'User-Agent': 'WhatsApp-API-Server' },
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
                    try {
                        const parsed = JSON.parse(body);
                        resolve(parsed.version || null);
                    } catch (e) {
                        reject(e);
                    }
                });
            }
        );
        req.on('timeout', () => req.destroy(new Error('Zaman asimi')));
        req.on('error', reject);
    });
}

async function getWhatsAppVersion() {
    // 1. Doğrudan web.whatsapp.com/sw.js üzerinden canlı sürüm (kısa zaman aşımlı)
    try {
        const directVersion = await fetchWaWebVersionDirect(VERSION_FETCH_TIMEOUT_MS);
        if (isValidVersionTuple(directVersion)) {
            writeCachedWaVersion(directVersion);
            return directVersion;
        }
    } catch (e) {}

    // 2. Baileys yerleşik fetchLatestWaWebVersion (mutlaka zaman aşımlı)
    if (typeof fetchLatestWaWebVersion === 'function') {
        try {
            const waWeb = await withTimeout(
                fetchLatestWaWebVersion(),
                VERSION_FETCH_TIMEOUT_MS,
                'WA surum zaman asimi'
            );
            if (waWeb?.isLatest && isValidVersionTuple(waWeb.version)) {
                writeCachedWaVersion(waWeb.version);
                return waWeb.version;
            }
        } catch (e) {}
    }

    // 3. Yerel önbellekteki son çalışan canlı sürüm (ağ yoksa anında devam)
    const cached = readCachedWaVersion();
    if (cached) {
        refreshVersionCacheSilently();
        return cached;
    }

    // 4. Baileys GitHub sürümü (mutlaka zaman aşımlı)
    if (typeof fetchLatestBaileysVersion === 'function') {
        try {
            const baileysVer = await withTimeout(
                fetchLatestBaileysVersion(),
                VERSION_FETCH_TIMEOUT_MS,
                'Baileys surum zaman asimi'
            );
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

// Internet ve WhatsApp erisimi var mi? (Kisa zaman asimli on kontrol)
function checkInternet(timeoutMs = INTERNET_CHECK_TIMEOUT_MS) {
    return new Promise((resolve) => {
        let done = false;
        const finish = (ok) => {
            if (!done) {
                done = true;
                resolve(ok);
            }
        };
        let req;
        try {
            req = https.get(
                'https://web.whatsapp.com/sw.js',
                { timeout: timeoutMs, headers: { 'User-Agent': 'WhatsApp-API-Server' } },
                (res) => {
                    res.resume();
                    finish(true);
                }
            );
            req.on('timeout', () => { req.destroy(); finish(false); });
            req.on('error', () => finish(false));
        } catch (e) {
            return finish(false);
        }
        setTimeout(() => {
            try { req.destroy(); } catch (e) {}
            finish(false);
        }, timeoutMs + 500).unref();
    });
}

// Bağlantı yokken kuyruktaki mesajı silmeden, bağlantı gelene kadar beklet
async function waitForConnectedWhileSending() {
    let lastLogAt = 0;
    while (!isConnected || !sock) {
        if (Date.now() - lastLogAt > 30000) {
            lastLogAt = Date.now();
            appLog('>> WhatsApp bağlı değil; gönderim bağlantı gelene kadar bekletiliyor...');
        }
        await wait(1000);
    }
    return true;
}

async function waitWhilePaused() {
    let lastLogAt = 0;
    while (getPauseRemainingMs() > 0) {
        if (Date.now() - lastLogAt > 30000) {
            lastLogAt = Date.now();
            const remainingSec = Math.ceil(getPauseRemainingMs() / 1000);
            appLog(`>> Gönderim güvenlik duraklamasında; ${remainingSec}s sonra devam edecek...`);
        }
        await wait(Math.min(1000, Math.max(200, getPauseRemainingMs())));
    }
}

function getStatusPayload() {
    const usage = getDailyUsage();
    const pauseMs = getPauseRemainingMs();
    return {
        state: isConnected ? 'Bağlı' : (qrCodeData ? 'QR Bekleniyor' : 'Bağlanıyor'),
        connected: isConnected,
        sentCount,
        failedCount,
        pending: limiter.queued() || 0,
        qrAvailable: !!qrCodeData,
        waVersion: currentWaVersion ? currentWaVersion.join('.') : null,
        baileysVersion: BAILEYS_PKG_VERSION,
        user: connectedUser,
        hostname: HOSTNAME,
        port: PORT,
        uptimeSeconds: Math.floor(process.uptime()),
        alertsEnabled: ALERTS_ENABLED,
        dailyLimit: DAILY_SEND_LIMIT,
        dailyRemaining: DAILY_SEND_LIMIT > 0 ? Math.max(0, DAILY_SEND_LIMIT - usage.accepted) : null,
        sentToday: usage.sent,
        failedToday: usage.failed,
        paused: pauseMs > 0,
        pauseRemainingSeconds: Math.ceil(pauseMs / 1000),
        sendDelayRangeSec: [Math.round(SEND_DELAY_MIN_MS / 1000), Math.round(SEND_DELAY_MAX_MS / 1000)]
    };
}

// --- 6. WHATSAPP BAĞLANTI MANTIĞI ---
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
        const online = await checkInternet();
        if (!online) {
            internetRetryCount++;
            if (internetRetryCount === 1 || internetRetryCount % 6 === 0) {
                appLog(`>> İnternet bağlantısı yok; 10 sn sonra tekrar denenecek (deneme ${internetRetryCount}).`);
            }
            scheduleReconnect(10000);
            return;
        }
        internetRetryCount = 0;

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
                connectedUser = null;
                appLog('>> Yeni QR kod oluşturuldu. WhatsApp ile okutun.');
                sendEvent('status', getStatusPayload());
            }
            if (connection === 'open') {
                const rawId = currentSock?.user?.id || state?.creds?.me?.id || '';
                const phone = rawId.split(':')[0].split('@')[0] || '';
                const name = currentSock?.user?.name || state?.creds?.me?.name || '';
                connectedUser = phone ? { id: rawId, phone, name } : null;
                reconnectAttempts = 0;
                appLog(`>> WhatsApp Bağlandı${phone ? ` (+${phone})` : ''}! Medya ayrımı ve Anti-Ban aktif.`);
                isConnected = true;
                qrCodeData = '';
                sendEvent('status', getStatusPayload());
            }
            if (connection === 'close') {
                isConnected = false;
                connectedUser = null;
                const statusCode = (lastDisconnect?.error)?.output?.statusCode;
                const reason = (lastDisconnect?.error)?.message || '';
                sendEvent('status', getStatusPayload());

                if (statusCode === DisconnectReason.loggedOut) {
                    reconnectAttempts = 0;
                    appLog('>> Oturum kapatıldı (Logged Out). Lütfen yeniden QR okutun.');
                    qrCodeData = '';
                    sendAlert(
                        'logged_out',
                        'WhatsApp Oturumu Kapandi (Logged Out)',
                        'Panelden yeni QR kod okutulmasi gerekiyor.',
                        true
                    ).catch(() => {});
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
                    sendAlert(
                        'connection_replaced',
                        'WhatsApp Oturumu Baska Bir Cihaz Tarafindan Devralindi (440)',
                        'Ayni oturum iki yerde birden acik olabilir.'
                    ).catch(() => {});
                    scheduleReconnect(15000);
                } else {
                    reconnectAttempts++;
                    const backoffMs = Math.min(3000 * Math.pow(2, Math.min(reconnectAttempts - 1, 4)), 60000);
                    const detail = `kod: ${statusCode ?? 'bilinmiyor'}${reason ? ', ' + reason : ''}`;
                    appLog(`>> Bağlantı koptu (${detail}), ${Math.round(backoffMs / 1000)} sn sonra yeniden bağlanılıyor...`);
                    if (reconnectAttempts >= 3) {
                        sendAlert(
                            'disconnected',
                            'WhatsApp Baglantisi Uzun Suredir Kopuk',
                            `Ardisik ${reconnectAttempts} deneme basarisiz (${detail}).`
                        ).catch(() => {});
                    }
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

// --- 7. DOSYA YÜKLEME (MULTER) ---
const storage = multer.diskStorage({
    destination: (req, file, cb) => cb(null, UPLOAD_DIR),
    filename: (req, file, cb) => {
        cb(null, Date.now() + '-' + slugify(file.originalname));
    }
});
const upload = multer({
    storage,
    limits: {
        fileSize: UPLOAD_MAX_MB * 1024 * 1024,
        files: 1
    }
}).single('file');

// --- 8. API ENDPOINTS ---

app.get('/health', (req, res) => {
    res.json({
        status: 'ok',
        connected: isConnected,
        state: isConnected ? 'connected' : (qrCodeData ? 'qr' : 'connecting'),
        waVersion: currentWaVersion ? currentWaVersion.join('.') : null,
        baileysVersion: BAILEYS_PKG_VERSION,
        hostname: HOSTNAME,
        port: PORT,
        uptimeSeconds: Math.floor(process.uptime()),
        alertsEnabled: ALERTS_ENABLED,
        timestamp: new Date().toISOString()
    });
});

app.get('/status', (req, res) => {
    res.json(getStatusPayload());
});

app.get('/history', (req, res) => {
    res.json({ items: recentMessages });
});

app.get('/check-update', async (req, res) => {
    const waCurrent = currentWaVersion ? currentWaVersion.join('.') : null;
    let waLatest = null;
    let baileysLatest = null;

    try {
        const v = await fetchWaWebVersionDirect(8000);
        if (isValidVersionTuple(v)) {
            waLatest = v.join('.');
            writeCachedWaVersion(v);
        }
    } catch (e) {}

    try {
        baileysLatest = await fetchLatestBaileysNpmVersion(8000);
    } catch (e) {}

    res.json({
        waCurrent,
        waLatest,
        waUpdateAvailable: Boolean(waCurrent && waLatest && waCurrent !== waLatest),
        baileysCurrent: BAILEYS_PKG_VERSION,
        baileysLatest,
        baileysUpdateAvailable: Boolean(baileysLatest && BAILEYS_PKG_VERSION !== baileysLatest),
        checkedAt: new Date().toISOString()
    });
});

app.post('/test-alert', async (req, res) => {
    if (!ALERTS_ENABLED) {
        return res.status(400).json({
            success: false,
            error: 'Bildirim ayari tanimli degil (.env icinde ALERT_WEBHOOK_URL veya TELEGRAM_BOT_TOKEN/TELEGRAM_CHAT_ID ekleyin).'
        });
    }
    const result = await sendAlert(
        'test',
        'WhatsApp API Test Bildirimi',
        `Durum: ${isConnected ? 'Bagli' : 'Bagli degil'} | WA Web v${currentWaVersion ? currentWaVersion.join('.') : '-'}`,
        true
    );
    res.json({ success: result.sent, ...result });
});

app.get('/qr', (req, res) => {
    if (isConnected) return res.json({ status: 'connected', user: connectedUser });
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
    connectedUser = null;
    qrCodeData = '';
    sendEvent('status', getStatusPayload());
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

    // Yeni bağlanan panele son logları, durumu ve geçmişi hemen aktar
    try {
        res.write(`event: status\ndata: ${JSON.stringify(getStatusPayload())}\n\n`);
        res.write(`event: history\ndata: ${JSON.stringify(recentMessages)}\n\n`);
        for (const entry of recentLogs.slice(-30)) {
            res.write(`event: log\ndata: ${JSON.stringify(entry)}\n\n`);
        }
    } catch (e) {}

    req.on('close', () => {
        clients = clients.filter((c) => c !== client);
    });
});

app.post('/send-message', (req, res) => {
    const { phone, message } = req.body || {};
    if (!isConnected) return res.status(503).json({ error: 'WhatsApp bağlı değil' });
    if (!phone || !message) return res.status(400).json({ error: 'Telefon ve mesaj zorunludur' });
    const targetJid = formatJID(phone);
    if (!targetJid) return res.status(400).json({ error: 'Geçersiz telefon numarası' });
    if (!tryReserveDailyQuota()) {
        return res.status(429).json({
            success: false,
            error: `Günlük gönderim limiti doldu (${DAILY_SEND_LIMIT} mesaj). Yarın tekrar deneyin veya .env içindeki DAILY_SEND_LIMIT değerini artırın.`
        });
    }

    const msgId = ++messageSeq;
    const msgText = String(message);
    recordMessage({
        id: msgId,
        time: new Date().toISOString(),
        phone: String(phone),
        type: 'text',
        preview: msgText.length > 60 ? msgText.slice(0, 60) + '...' : msgText,
        status: 'queued',
        error: null
    });

    res.json({ success: true, message: 'Mesaj kuyruğa alındı.', id: msgId });

    limiter.schedule(async () => {
        try {
            await waitWhilePaused();
            await waitForConnectedWhileSending();
            const waitTime = getRandomDelay();
            appLog(`>> Bekleniyor: ${waitTime / 1000}s | Hedef: ${phone}`);
            await wait(waitTime);
            await waitWhilePaused();
            await waitForConnectedWhileSending();
            await sock.sendMessage(targetJid, { text: msgText });
            sentCount++;
            consecutiveFailures = 0;
            getDailyUsage().sent++;
            updateMessage(msgId, { status: 'sent', finishedAt: new Date().toISOString() });
            appLog(`>> Metin iletildi: ${phone}`);
            sendEvent('status', getStatusPayload());
        } catch (error) {
            failedCount++;
            getDailyUsage().failed++;
            consecutiveFailures++;
            updateMessage(msgId, { status: 'failed', error: error.message, finishedAt: new Date().toISOString() });
            appError(`>> Metin hatası: ${error.message}`);
            if (PAUSE_AFTER_FAILURES > 0 && consecutiveFailures >= PAUSE_AFTER_FAILURES) {
                triggerSendPause(error.message);
            } else {
                sendEvent('status', getStatusPayload());
            }
        }
    });
});

app.post('/send-media', (req, res) => {
    // Bağlı değilse dosyayı diske yazmadan erken reddet
    if (!isConnected) {
        return res.status(503).json({ success: false, error: 'WhatsApp bağlı değil' });
    }
    if (DAILY_SEND_LIMIT > 0 && getDailyUsage().accepted >= DAILY_SEND_LIMIT) {
        return res.status(429).json({
            success: false,
            error: `Günlük gönderim limiti doldu (${DAILY_SEND_LIMIT} mesaj). Yarın tekrar deneyin veya .env içindeki DAILY_SEND_LIMIT değerini artırın.`
        });
    }
    upload(req, res, async (err) => {
        const filePath = req.file?.path;
        const removeFile = () => {
            if (filePath && fs.existsSync(filePath)) {
                fs.promises.unlink(filePath).catch(() => {});
            }
        };

        if (err) {
            removeFile();
            const tooBig = err.code === 'LIMIT_FILE_SIZE';
            return res.status(tooBig ? 413 : 400).json({
                success: false,
                error: tooBig ? `Dosya boyutu en fazla ${UPLOAD_MAX_MB} MB olabilir` : 'Dosya alınamadı'
            });
        }
        if (!req.file) {
            removeFile();
            return res.status(400).json({ success: false, error: 'Dosya alınamadı' });
        }

        const { phone, caption } = req.body || {};
        if (!phone) {
            removeFile();
            return res.status(400).json({ success: false, error: 'Telefon numarası zorunludur' });
        }
        const targetJid = formatJID(phone);
        if (!targetJid) {
            removeFile();
            return res.status(400).json({ success: false, error: 'Geçersiz telefon numarası' });
        }
        if (!tryReserveDailyQuota()) {
            removeFile();
            return res.status(429).json({
                success: false,
                error: `Günlük gönderim limiti doldu (${DAILY_SEND_LIMIT} mesaj). Yarın tekrar deneyin veya .env içindeki DAILY_SEND_LIMIT değerini artırın.`
            });
        }

        const ext = path.extname(filePath).toLowerCase();
        const mimeType = req.file.mimetype || 'application/octet-stream';
        const isImage = ['.jpg', '.jpeg', '.png', '.webp'].includes(ext) || mimeType.includes('image');
        const isVideo = ['.mp4', '.mov'].includes(ext) || mimeType.includes('video');
        const mediaType = isImage ? 'image' : (isVideo ? 'video' : 'document');

        const msgId = ++messageSeq;
        recordMessage({
            id: msgId,
            time: new Date().toISOString(),
            phone: String(phone),
            type: mediaType,
            preview: req.file.originalname + (caption ? ` — ${String(caption).slice(0, 40)}` : ''),
            status: 'queued',
            error: null
        });

        res.json({ success: true, message: 'Medya kuyruğa alındı.', id: msgId });

        limiter.schedule(async () => {
            try {
                await waitWhilePaused();
                await waitForConnectedWhileSending();
                const waitTime = getRandomDelay();
                appLog(`>> Bekleniyor: ${waitTime / 1000}s | Hedef: ${phone}`);
                await wait(waitTime);
                await waitWhilePaused();
                await waitForConnectedWhileSending();

                const buffer = await fs.promises.readFile(filePath);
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

                await sock.sendMessage(targetJid, messageOptions);
                sentCount++;
                consecutiveFailures = 0;
                getDailyUsage().sent++;
                updateMessage(msgId, { status: 'sent', finishedAt: new Date().toISOString() });
                appLog(`>> Gönderim tamamlandı.`);
                sendEvent('status', getStatusPayload());

            } catch (error) {
                failedCount++;
                getDailyUsage().failed++;
                consecutiveFailures++;
                updateMessage(msgId, { status: 'failed', error: error.message, finishedAt: new Date().toISOString() });
                appError(`>> Medya Hatası: ${error.message}`);
                if (PAUSE_AFTER_FAILURES > 0 && consecutiveFailures >= PAUSE_AFTER_FAILURES) {
                    triggerSendPause(error.message);
                } else {
                    sendEvent('status', getStatusPayload());
                }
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
    appError(`>> Beklenmeyen sistem hatası: ${err?.stack || err?.message || err}`);
    // Bozuk durumda çalışmaya devam etme; PM2 süreci temiz şekilde yeniden başlatsın
    process.exit(1);
});

const server = app.listen(PORT, () => {
    appLog(`Sunucu aktif: ${PORT} (${HOSTNAME})${ALERTS_ENABLED ? ' | Bildirimler aktif' : ''}`);
    // PM2 wait_ready: port hazır olunca PM2'ye bildir
    if (typeof process.send === 'function') {
        try { process.send('ready'); } catch (e) {}
    }
});
server.on('error', (err) => {
    if (err && err.code === 'EADDRINUSE') {
        appError(`>> Port ${PORT} kullanımda! Başka bir süreç bu portu dinliyor.`);
    } else {
        appError(`>> HTTP sunucu hatası: ${err?.message || err}`);
    }
    process.exit(1);
});

connectToWhatsApp();

// Düzgün kapanış: PM2 stop/restart sırasında oturumu ve bağlantıyı temiz kapat
let shuttingDown = false;
function gracefulShutdown(signal) {
    if (shuttingDown) return;
    shuttingDown = true;
    appLog(`>> Kapanış sinyali alındı (${signal}), servis durduruluyor...`);
    try { if (reconnectTimer) clearTimeout(reconnectTimer); } catch (e) {}
    try { if (sock) sock.end(undefined); } catch (e) {}
    try {
        server.close(() => process.exit(0));
        setTimeout(() => process.exit(0), 3000).unref();
    } catch (e) {
        process.exit(0);
    }
}
process.on('SIGINT', () => gracefulShutdown('SIGINT'));
process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
