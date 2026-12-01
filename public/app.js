const brandDot = document.getElementById("brandDot");
const hostChip = document.getElementById("hostChip");
const statusPill = document.getElementById("statusPill");
const waVersionChip = document.getElementById("waVersionChip");
const uptimeChip = document.getElementById("uptimeChip");
const alertChip = document.getElementById("alertChip");
const baileysChip = document.getElementById("baileysChip");
const connectedEl = document.getElementById("connected");
const stateEl = document.getElementById("state");
const sentCountEl = document.getElementById("sentCount");
const failedCountEl = document.getElementById("failedCount");
const pendingCountEl = document.getElementById("pendingCount");
const qrCardTitle = document.getElementById("qrCardTitle");
const qrImage = document.getElementById("qrImage");
const qrPlaceholder = document.getElementById("qrPlaceholder");
const qrHint = document.getElementById("qrHint");
const connectedCard = document.getElementById("connectedCard");
const connectedPhone = document.getElementById("connectedPhone");
const connectedName = document.getElementById("connectedName");
const connectedMeta = document.getElementById("connectedMeta");
const resetBtn = document.getElementById("resetBtn");
const checkUpdateBtn = document.getElementById("checkUpdateBtn");
const testAlertBtn = document.getElementById("testAlertBtn");
const updateInfo = document.getElementById("updateInfo");
const toast = document.getElementById("toast");
const textForm = document.getElementById("textForm");
const mediaForm = document.getElementById("mediaForm");
const textPhone = document.getElementById("textPhone");
const textMessage = document.getElementById("textMessage");
const mediaPhone = document.getElementById("mediaPhone");
const mediaCaption = document.getElementById("mediaCaption");
const mediaFile = document.getElementById("mediaFile");
const themeSelect = document.getElementById("themeSelect");
const logBox = document.getElementById("logBox");
const clearLogBtn = document.getElementById("clearLogBtn");
const downloadLogBtn = document.getElementById("downloadLogBtn");
const historyBody = document.getElementById("historyBody");
const historyCount = document.getElementById("historyCount");

let pollTimer = null;
let rawLogs = [];

function applyTheme(t) {
    document.body.classList.remove("theme-dark", "theme-green", "theme-blue");
    document.body.classList.add(t);
}

function initTheme() {
    const t = localStorage.getItem("theme") || "theme-dark";
    themeSelect.value = t;
    applyTheme(t);
}

function showToast(msg) {
    toast.textContent = msg;
    toast.classList.add("show");
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => toast.classList.remove("show"), 2600);
}

function formatUptime(sec) {
    if (typeof sec !== "number" || sec < 0) return "-";
    const d = Math.floor(sec / 86400);
    const h = Math.floor((sec % 86400) / 3600);
    const m = Math.floor((sec % 3600) / 60);
    if (d > 0) return `${d}g ${h}s ${m}d`;
    if (h > 0) return `${h}s ${m}d`;
    return `${m}d ${sec % 60}sn`;
}

function formatPhone(raw) {
    if (!raw) return "Bağlı Hesap";
    const digits = raw.replace(/\D/g, "");
    if (digits.length === 12 && digits.startsWith("90")) {
        return `+90 ${digits.slice(2, 5)} ${digits.slice(5, 8)} ${digits.slice(8, 10)} ${digits.slice(10)}`;
    }
    return `+${digits}`;
}

function renderStatus(s) {
    statusPill.textContent = `Durum: ${s.state}`;
    statusPill.classList.remove("online", "qr");
    brandDot.classList.remove("online", "offline");

    if (s.connected) {
        statusPill.classList.add("online");
        brandDot.classList.add("online");
    } else if (s.qrAvailable) {
        statusPill.classList.add("qr");
    } else {
        brandDot.classList.add("offline");
    }

    connectedEl.textContent = s.connected ? "Evet" : "Hayır";
    stateEl.textContent = s.state;
    sentCountEl.textContent = s.sentCount ?? 0;
    failedCountEl.textContent = s.failedCount ?? 0;
    pendingCountEl.textContent = s.pending ?? 0;

    if (s.hostname) hostChip.textContent = `${s.hostname}:${s.port || 3000}`;
    waVersionChip.textContent = s.waVersion ? `WA v${s.waVersion}` : "WA: -";
    uptimeChip.textContent = `Çalışma: ${formatUptime(s.uptimeSeconds)}`;
    baileysChip.textContent = s.baileysVersion ? `Baileys ${s.baileysVersion}` : "Baileys: -";

    const alertsOn = Boolean(s.alertsEnabled);
    alertChip.style.display = alertsOn ? "inline-block" : "none";
    testAlertBtn.style.display = alertsOn ? "inline-block" : "none";

    if (s.connected) {
        qrCardTitle.textContent = "Bağlı Hesap";
        qrImage.style.display = "none";
        qrPlaceholder.style.display = "none";
        connectedCard.style.display = "flex";
        connectedPhone.textContent = formatPhone(s.user?.phone);
        connectedName.textContent = s.user?.name || "";
        connectedMeta.textContent = s.waVersion ? `WA Web v${s.waVersion} • Anti-Ban aktif` : "Aktif oturum hazır";
        qrHint.textContent = "Oturum aktif. Farklı bir telefon bağlamak için Oturumu Sıfırla'yı kullanın.";
    } else {
        qrCardTitle.textContent = "QR Kod";
        connectedCard.style.display = "none";
        qrHint.textContent = "WhatsApp > Bağlı Cihazlar > Cihaz Bağla ile QR kodu okutun";
    }
}

function setQRVisible(src) {
    if (src) {
        qrImage.src = src;
        qrImage.style.display = "block";
        qrPlaceholder.style.display = "none";
        connectedCard.style.display = "none";
    } else {
        qrImage.style.display = "none";
        if (connectedCard.style.display === "none") {
            qrPlaceholder.style.display = "flex";
        }
    }
}

function escapeHtml(str) {
    return String(str ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

function renderHistory(items) {
    const list = Array.isArray(items) ? items : [];
    historyCount.textContent = `${list.length} kayıt`;
    if (list.length === 0) {
        historyBody.innerHTML = '<tr><td colspan="5" class="empty-cell">Henüz gönderim kaydı yok</td></tr>';
        return;
    }

    const typeLabels = { text: "Metin", image: "Görsel", video: "Video", document: "Belge" };
    const statusMap = {
        sent: { cls: "pill-sent", label: "İletildi" },
        queued: { cls: "pill-queued", label: "Kuyrukta" },
        failed: { cls: "pill-failed", label: "Hata" }
    };

    historyBody.innerHTML = list.map((item) => {
        const t = item.time ? new Date(item.time).toLocaleTimeString("tr-TR") : "-";
        const st = statusMap[item.status] || { cls: "pill-queued", label: item.status };
        const tip = item.error ? ` title="${escapeHtml(item.error)}"` : "";
        return `<tr>
            <td>${escapeHtml(t)}</td>
            <td>${escapeHtml(item.phone)}</td>
            <td>${escapeHtml(typeLabels[item.type] || item.type)}</td>
            <td>${escapeHtml(item.preview || "-")}</td>
            <td><span class="pill-sm ${st.cls}"${tip}>${st.label}</span></td>
        </tr>`;
    }).join("");
}

async function refreshStatus() {
    try {
        const r = await fetch("/status");
        if (!r.ok) throw new Error("status");
        const s = await r.json();
        renderStatus(s);
        if (!s.connected) {
            if (s.qrAvailable) {
                const qr = await fetch("/qr");
                if (qr.ok) {
                    const q = await qr.json();
                    setQRVisible(q.dataUrl);
                } else {
                    setQRVisible(null);
                }
            } else {
                setQRVisible(null);
            }
        }
    } catch (e) {
        showToast("Sunucu bağlantı hatası");
    }
}

async function refreshHistory() {
    try {
        const r = await fetch("/history");
        if (r.ok) {
            const data = await r.json();
            renderHistory(data.items);
        }
    } catch (e) {}
}

async function resetSession() {
    if (!confirm("Aktif WhatsApp oturumu kapatılıp yeni QR kod istenecek. Devam edilsin mi?")) {
        return;
    }
    resetBtn.disabled = true;
    try {
        const r = await fetch("/reset-session", { method: "POST" });
        if (r.ok) {
            showToast("Oturum sıfırlanıyor...");
            setTimeout(refreshStatus, 800);
        } else {
            showToast("Sıfırlama başarısız");
        }
    } catch (e) {
        showToast("Sıfırlama hatası");
    } finally {
        resetBtn.disabled = false;
    }
}

async function checkUpdates() {
    checkUpdateBtn.disabled = true;
    updateInfo.style.display = "block";
    updateInfo.textContent = "Sürümler kontrol ediliyor...";
    try {
        const r = await fetch("/check-update");
        if (!r.ok) throw new Error("check-update");
        const d = await r.json();
        const waLine = d.waUpdateAvailable
            ? `WA Web: v${d.waCurrent} -> v${d.waLatest} (Sonraki bağlantıda otomatik güncellenir)`
            : `WA Web: v${d.waCurrent || "-"} (Güncel)`;
        const bLine = d.baileysUpdateAvailable
            ? `Baileys: ${d.baileysCurrent} -> ${d.baileysLatest} (Güncelleme için guncelle.bat çalıştırın)`
            : `Baileys: ${d.baileysCurrent} (Güncel)`;
        updateInfo.innerHTML = `<div>${escapeHtml(waLine)}</div><div>${escapeHtml(bLine)}</div>`;
    } catch (e) {
        updateInfo.textContent = "Sürüm kontrolü yapılamadı.";
    } finally {
        checkUpdateBtn.disabled = false;
    }
}

async function testAlert() {
    testAlertBtn.disabled = true;
    try {
        const r = await fetch("/test-alert", { method: "POST" });
        const d = await r.json();
        if (r.ok && d.success) {
            showToast("Test bildirimi gönderildi");
        } else {
            showToast(d.error || "Bildirim gönderilemedi");
        }
    } catch (e) {
        showToast("Bildirim test hatası");
    } finally {
        testAlertBtn.disabled = false;
    }
}

async function sendText(ev) {
    ev.preventDefault();
    try {
        const body = { phone: textPhone.value.trim(), message: textMessage.value.trim() };
        const r = await fetch("/send-message", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body)
        });
        const d = await r.json().catch(() => ({}));
        if (r.ok) {
            showToast("Mesaj kuyruğa alındı");
            textMessage.value = "";
            refreshStatus();
        } else {
            showToast(d.error || "Mesaj gönderilemedi");
        }
    } catch (e) {
        showToast("Mesaj hatası");
    }
}

async function sendMedia(ev) {
    ev.preventDefault();
    try {
        const fd = new FormData();
        fd.append("phone", mediaPhone.value.trim());
        fd.append("caption", mediaCaption.value.trim());
        if (mediaFile.files[0]) fd.append("file", mediaFile.files[0]);
        const r = await fetch("/send-media", { method: "POST", body: fd });
        const d = await r.json().catch(() => ({}));
        if (r.ok) {
            showToast("Medya kuyruğa alındı");
            mediaCaption.value = "";
            mediaFile.value = "";
            refreshStatus();
        } else {
            showToast(d.error || "Medya gönderilemedi");
        }
    } catch (e) {
        showToast("Medya hatası");
    }
}

function appendLog(level, msg, isoTime) {
    const t = isoTime ? new Date(isoTime).toLocaleTimeString("tr-TR") : new Date().toLocaleTimeString("tr-TR");
    const lineText = `[${t}] ${level}: ${msg}`;
    rawLogs.push(lineText);
    if (rawLogs.length > 500) rawLogs = rawLogs.slice(-500);

    const div = document.createElement("div");
    div.className = `log-line ${level === "ERROR" ? "log-err" : "log-info"}`;
    div.innerHTML = `<span class="log-time">[${escapeHtml(t)}]</span><span>${escapeHtml(level)}: ${escapeHtml(msg)}</span>`;
    logBox.appendChild(div);
    while (logBox.childNodes.length > 300) {
        logBox.removeChild(logBox.firstChild);
    }
    logBox.scrollTop = logBox.scrollHeight;
}

function initSSE() {
    try {
        const es = new EventSource("/events");
        es.addEventListener("status", (e) => {
            try { renderStatus(JSON.parse(e.data)); } catch (_) {}
        });
        es.addEventListener("history", (e) => {
            try { renderHistory(JSON.parse(e.data)); } catch (_) {}
        });
        es.addEventListener("log", (e) => {
            try {
                const d = JSON.parse(e.data);
                appendLog(d.level || "INFO", d.msg || "", d.time);
            } catch (_) {}
        });
        es.onerror = () => {};
    } catch (_) {}
}

// Sekme geçişleri (Metin / Medya)
document.querySelectorAll(".tab").forEach((btn) => {
    btn.addEventListener("click", () => {
        const target = btn.dataset.tab;
        document.querySelectorAll(".tab").forEach((b) => b.classList.toggle("active", b === btn));
        document.querySelectorAll(".tab-panel").forEach((p) => p.classList.toggle("active", p.dataset.panel === target));
    });
});

clearLogBtn.addEventListener("click", () => {
    logBox.innerHTML = "";
    rawLogs = [];
});

downloadLogBtn.addEventListener("click", () => {
    const blob = new Blob([rawLogs.join("\n")], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `whatsapp-log-${new Date().toISOString().slice(0, 10)}.txt`;
    a.click();
    URL.revokeObjectURL(url);
});

resetBtn.addEventListener("click", resetSession);
checkUpdateBtn.addEventListener("click", checkUpdates);
testAlertBtn.addEventListener("click", testAlert);
textForm.addEventListener("submit", sendText);
mediaForm.addEventListener("submit", sendMedia);
themeSelect.addEventListener("change", () => {
    applyTheme(themeSelect.value);
    localStorage.setItem("theme", themeSelect.value);
});

initTheme();
refreshStatus();
refreshHistory();
pollTimer = setInterval(refreshStatus, 5000);
initSSE();
window.addEventListener("beforeunload", () => {
    if (pollTimer) clearInterval(pollTimer);
});
