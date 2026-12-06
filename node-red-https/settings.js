// Node-RED settings.js - HTTPS + adminAuth. Kopiowany przez prepare.sh do $NR_DATA/settings.js.
// Hash hasła: /data/.adminauth.json, certyfikaty: /data/certs/{cert,key}.pem (przygotowuje prepare.sh).
const fs = require('fs');

const CERT = '/data/certs/cert.pem';
const KEY = '/data/certs/key.pem';
let auth = null;
try { auth = JSON.parse(fs.readFileSync('/data/.adminauth.json', 'utf8')); } catch (e) { /* brak = bez logowania */ }

const settings = {
  flowFile: 'flows.json',
  flowFilePretty: true,
  uiPort: 1880,
  editorTheme: { projects: { enabled: false } },
  functionExternalModules: true,
  logging: { console: { level: 'info', metrics: false, audit: false } },
};

if (auth && auth.username && auth.password) {
  settings.adminAuth = {
    type: 'credentials',
    users: [{ username: auth.username, password: auth.password, permissions: '*' }],
  };
}

// HTTPS: certyfikat czytany ponownie co 12 h (odnowienie bez restartu)
if (fs.existsSync(CERT) && fs.existsSync(KEY)) {
  settings.https = () => ({ key: fs.readFileSync(KEY), cert: fs.readFileSync(CERT) });
  settings.httpsRefreshInterval = 12;
  settings.requireHttps = true;
}

// Własne ustawienia: /data/settings.local.js (np. httpNodeAuth, functionTimeout)
if (fs.existsSync('/data/settings.local.js')) Object.assign(settings, require('/data/settings.local.js'));

module.exports = settings;
