// PM2 yapilandirmasi - servis yonetimi icin tek kaynak.
// autostart.ps1, servis.bat ve install.ps1 bu dosyayi kullanir.
const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '.env') });

module.exports = {
    apps: [
        {
            name: 'whatsapp-api',
            script: path.join(__dirname, 'server.js'),
            cwd: __dirname,
            instances: 1,
            exec_mode: 'fork',
            autorestart: true,
            watch: false,
            // Uygulama portu acilinca process.send('ready') gonderir
            wait_ready: true,
            listen_timeout: 15000,
            kill_timeout: 5000,
            restart_delay: 2000,
            exp_backoff_restart_delay: 200,
            min_uptime: '10s',
            max_restarts: 30,
            max_memory_restart: '512M',
            time: true,
            merge_logs: true,
            env: {
                NODE_ENV: 'production',
                PORT: process.env.PORT || '3000'
            }
        }
    ]
};
