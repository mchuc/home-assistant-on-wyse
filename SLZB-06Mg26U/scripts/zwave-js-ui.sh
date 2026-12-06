#!/usr/bin/env bash
# Z-Wave JS UI dla sticka Z-Wave na USB (np. Aeotec Z-Stick). Wykrywa stick i (re)startuje kontener.
# Z-Wave JS UI for a USB Z-Wave stick (e.g. Aeotec Z-Stick). Detects the stick and (re)creates the container.
#   UI:        http://IP:$ZWAVE_UI_PORT (8091)
#   WS server: ws://IP:$ZWAVE_WS_PORT (3000) <- integracja "Z-Wave" w Home Assistant
# Można uruchamiać wielokrotnie - dane (klucze sieci!) w $DATA_DIR/zwave-js-ui zostają. Safe to re-run.
. "$(dirname "$0")/common.sh"

case "$ZWAVE_PORT" in off|none|false) log "Z-Wave wyłączone (ZWAVE_PORT=$ZWAVE_PORT)"; exit 0 ;; esac

if ! detect_zwave; then
  warn "Z-Wave JS UI NIE uruchomiony - podłącz stick Z-Wave albo ustaw ZWAVE_PORT w .env"
  exit 2
fi

D="$DATA_DIR/zwave-js-ui"
sudo mkdir -p "$D"

docker_pull "$ZWAVE_IMAGE"
docker_rm zwave-js-ui

# Ustawienia z .env -> settings.json Z-Wave JS UI (kontener jest teraz usunięty, więc plik można bezpiecznie zmienić).
# Wymuszane przy każdym uruchomieniu (jak w zigbee2mqtt.sh):
#   - MQTT: adres brokera, login, hasło (MQTT_SERVER/MQTT_PORT, MQTT_USER, MQTT_PASSWORD)
#   - klucze sieci ZWAVE_KEY_* - tylko te, które nie są puste (puste = zostaje to, co jest w UI)
# Ustawiane tylko gdy ich brak (potem można zmieniać w UI): port /dev/zwave, WS Server dla HA (ZWAVE_WS_PORT),
# prefix "zwave", tematy ValueID, payload "just value", nazwy węzłów, wyłączone HA discovery.
# Settings from .env are enforced on every run; the rest is only defaulted.
docker_cmd run --rm --entrypoint node \
  -v "$D:/store" \
  -e MQTT_URL="$(mqtt_url)" \
  -e MQTT_USER="${MQTT_USER:-}" \
  -e MQTT_PASSWORD="${MQTT_PASSWORD:-}" \
  -e ZWAVE_WS_PORT="${ZWAVE_WS_PORT:-3000}" \
  -e ZWAVE_KEY_S0_LEGACY="${ZWAVE_KEY_S0_LEGACY:-}" \
  -e ZWAVE_KEY_S2_UNAUTHENTICATED="${ZWAVE_KEY_S2_UNAUTHENTICATED:-}" \
  -e ZWAVE_KEY_S2_AUTHENTICATED="${ZWAVE_KEY_S2_AUTHENTICATED:-}" \
  -e ZWAVE_KEY_S2_ACCESS_CONTROL="${ZWAVE_KEY_S2_ACCESS_CONTROL:-}" \
  -e ZWAVE_KEY_LR_S2_AUTHENTICATED="${ZWAVE_KEY_LR_S2_AUTHENTICATED:-}" \
  -e ZWAVE_KEY_LR_S2_ACCESS_CONTROL="${ZWAVE_KEY_LR_S2_ACCESS_CONTROL:-}" \
  "$ZWAVE_IMAGE" -e '
const fs = require("fs");
const env = process.env;
const f = "/store/settings.json";
const s = fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, "utf8")) : {};

// --- MQTT ---
let raw = env.MQTT_URL || "mqtt://localhost:1883";
if (!raw.includes("://")) raw = "mqtt://" + raw;
const u = new URL(raw);
const user = env.MQTT_USER || "";
s.mqtt = Object.assign(
  { name: "zwave-js-ui", prefix: "zwave", qos: 1, retain: true, clean: true, reconnectPeriod: 3000 },
  s.mqtt,
  {
    disabled: false,
    host: u.protocol + "//" + u.hostname,
    port: Number(u.port) || (u.protocol === "mqtts:" ? 8883 : 1883),
    auth: user !== "",
    username: user || undefined,
    password: user ? (env.MQTT_PASSWORD || "") : undefined,
  }
);
s.gateway = Object.assign({ type: 0, payloadType: 2, nodeNames: true, hassDiscovery: false }, s.gateway);

// --- Z-Wave: port, WS Server dla HA, klucze sieci ---
const z = (s.zwave = s.zwave || {});
if (!z.port) z.port = "/dev/zwave";
if (z.serverEnabled === undefined) {
  z.serverEnabled = true;
  z.serverPort = Number(env.ZWAVE_WS_PORT) || 3000;
}
const setKeys = [];
function putKeys(target, map, label) {
  for (const [name, varName] of Object.entries(map)) {
    const val = (env[varName] || "").trim();
    if (!val) continue;
    if (!/^[0-9a-fA-F]{32}$/.test(val)) {
      console.error("[!] Pomijam " + varName + " - klucz musi mieć dokładnie 32 znaki hex");
      continue;
    }
    target[name] = val.toUpperCase();
    setKeys.push(label + name);
  }
}
z.securityKeys = z.securityKeys || {};
z.securityKeysLongRange = z.securityKeysLongRange || {};
putKeys(z.securityKeys, {
  S0_Legacy: "ZWAVE_KEY_S0_LEGACY",
  S2_Unauthenticated: "ZWAVE_KEY_S2_UNAUTHENTICATED",
  S2_Authenticated: "ZWAVE_KEY_S2_AUTHENTICATED",
  S2_AccessControl: "ZWAVE_KEY_S2_ACCESS_CONTROL",
}, "");
putKeys(z.securityKeysLongRange, {
  S2_Authenticated: "ZWAVE_KEY_LR_S2_AUTHENTICATED",
  S2_AccessControl: "ZWAVE_KEY_LR_S2_ACCESS_CONTROL",
}, "LR_");
const main = Object.values(z.securityKeys).filter(Boolean);
if (new Set(main).size !== main.length) console.error("[!] Uwaga: niektóre klucze S0/S2 są takie same - każdy powinien być inny");

fs.writeFileSync(f, JSON.stringify(s, null, 2));
fs.chmodSync(f, 0o600);
console.log("Z-Wave JS UI MQTT: " + s.mqtt.host + ":" + s.mqtt.port + ", user: " + (user || "anonim") + ", prefix: " + s.mqtt.prefix);
console.log("Z-Wave JS UI klucze z .env: " + (setKeys.length ? setKeys.join(", ") : "brak (zostają klucze z UI)"));
' || warn "Nie udało się zapisać ustawień w $D/settings.json - ustaw ręcznie w UI (Settings)"
docker_cmd run -d \
  --name zwave-js-ui \
  --restart unless-stopped \
  --net host \
  --stop-signal SIGINT \
  "${ZWAVE_DEVICE_ARGS[@]}" \
  -e TZ="$TZ" \
  -e PORT="$ZWAVE_UI_PORT" \
  -v "$D:/usr/src/app/store" \
  "$ZWAVE_IMAGE" >/dev/null

log "Z-Wave JS UI: http://$(host_ip):$ZWAVE_UI_PORT   (port /dev/zwave, klucze i MQTT z .env)"
log "   HA -> integracja Z-Wave -> ws://localhost:$ZWAVE_WS_PORT   logi: docker logs -f zwave-js-ui"
log "   MQTT: $(mqtt_url)  tematy: zwave/#  (zapis: .../targetValue/set)"
