#!/usr/bin/env bash
# Kopia zapasowa całej konfiguracji: .env + dane kontenerów (Z2M = baza urządzeń Zigbee i klucze sieci,
# Z-Wave JS UI = klucze Z-Wave, Mosquitto, Node-RED, Home Assistant).
# Backup of the whole configuration. Kontenery są na chwilę zatrzymywane, żeby pliki były spójne.
# Użycie / usage:  ./backup.sh [katalog_docelowy]      (domyślnie / default: ~/ha-backup)
. "$(dirname "$0")/common.sh"

DEST="${1:-$HOME/ha-backup}"
mkdir -p "$DEST"
FILE="$DEST/ha-$(date +%Y%m%d-%H%M%S).tar.gz"
CONTAINERS=(homeassistant nodered zwave-js-ui zigbee2mqtt mosquitto)

# zatrzymujemy tylko te, które działają - i tylko je potem uruchamiamy
RUNNING=()
for c in "${CONTAINERS[@]}"; do
  if [ "$(docker_cmd inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ]; then
    RUNNING+=("$c"); docker_cmd stop "$c" >/dev/null
  fi
done

DIRS=()
for d in z2m zwave-js-ui mosquitto node-red home-assistant; do
  [ -d "$DATA_DIR/$d" ] && DIRS+=("$d")
done
sudo tar -czf "$FILE" -C "$DATA_DIR" "${DIRS[@]}" -C "$BASE_DIR" .env
sudo chown "$(id -u):$(id -g)" "$FILE"
chmod 600 "$FILE"

# start w odwrotnej kolejności (najpierw MQTT) / start in reverse order (MQTT first)
for ((i=${#RUNNING[@]}-1; i>=0; i--)); do docker_cmd start "${RUNNING[$i]}" >/dev/null; done

log "Kopia: $FILE  ($(du -h "$FILE" | cut -f1))"
log "   zawiera: ${DIRS[*]} + .env  (hasła i klucze sieci - trzymaj w bezpiecznym miejscu)"
