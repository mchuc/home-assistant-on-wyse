#!/usr/bin/env bash
# Zigbee2MQTT 2.x dla SMLIGHT SLZB-06Mg26U (adapter ember). Wykrywa stick (USB/LAN) i (re)startuje kontener.
# Zigbee2MQTT 2.x for SMLIGHT SLZB-06Mg26U. Detects the stick (USB/LAN) and (re)creates the container.
# Można uruchamiać wielokrotnie - dane w $DATA_DIR/z2m zostają. Safe to re-run.
. "$(dirname "$0")/common.sh"

if ! detect_zigbee; then
  warn "Zigbee2MQTT NIE uruchomiony - podłącz SLZB-06Mg26U albo ustaw ZIGBEE_PORT/ZIGBEE_HOST w .env"
  exit 2
fi

D="$DATA_DIR/z2m"
sudo mkdir -p "$D"
MQTT_URL="$(mqtt_url)"

# Konfiguracja startowa tylko przy pierwszym uruchomieniu (potem Z2M zapisuje w niej klucze sieci).
# Port/adapter/MQTT i tak są wymuszane zmiennymi ZIGBEE2MQTT_CONFIG_* poniżej.
# Initial config only on first run; port/adapter/MQTT are enforced via env vars below anyway.
if [ ! -f "$D/configuration.yaml" ]; then
  log "Tworzę $D/configuration.yaml (nowa sieć Zigbee, kanał $ZIGBEE_CHANNEL)"
  sudo tee "$D/configuration.yaml" >/dev/null <<EOF
version: 5
homeassistant:
  enabled: true
frontend:
  enabled: true
  port: $Z2M_FRONTEND_PORT
mqtt:
  base_topic: zigbee2mqtt
  server: $MQTT_URL
serial:
  port: $Z2M_SERIAL_PORT
  adapter: $ZIGBEE_ADAPTER
  baudrate: $ZIGBEE_BAUDRATE
  rtscts: $ZIGBEE_RTSCTS
advanced:
  channel: $ZIGBEE_CHANNEL
  network_key: GENERATE
  pan_id: GENERATE
  ext_pan_id: GENERATE
  log_level: info
EOF
fi
sudo chmod 600 "$D/configuration.yaml"

ENV_ARGS=(
  -e TZ="$TZ"
  -e ZIGBEE2MQTT_CONFIG_SERIAL_PORT="$Z2M_SERIAL_PORT"
  -e ZIGBEE2MQTT_CONFIG_SERIAL_ADAPTER="$ZIGBEE_ADAPTER"
  -e ZIGBEE2MQTT_CONFIG_SERIAL_BAUDRATE="$ZIGBEE_BAUDRATE"
  -e ZIGBEE2MQTT_CONFIG_SERIAL_RTSCTS="$ZIGBEE_RTSCTS"
  -e ZIGBEE2MQTT_CONFIG_MQTT_SERVER="$MQTT_URL"
  -e ZIGBEE2MQTT_CONFIG_FRONTEND_ENABLED=true
  -e ZIGBEE2MQTT_CONFIG_FRONTEND_PORT="$Z2M_FRONTEND_PORT"
  -e ZIGBEE2MQTT_CONFIG_HOMEASSISTANT_ENABLED=true
)
[ -n "$MQTT_USER" ]          && ENV_ARGS+=(-e ZIGBEE2MQTT_CONFIG_MQTT_USER="$MQTT_USER")
[ -n "$MQTT_PASSWORD" ]      && ENV_ARGS+=(-e ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD="$MQTT_PASSWORD")
[ -n "$Z2M_FRONTEND_TOKEN" ] && ENV_ARGS+=(-e ZIGBEE2MQTT_CONFIG_FRONTEND_AUTH_TOKEN="$Z2M_FRONTEND_TOKEN")

docker_pull "$Z2M_IMAGE"
docker_rm zigbee2mqtt
docker_cmd run -d \
  --name zigbee2mqtt \
  --restart unless-stopped \
  --net host \
  "${Z2M_DEVICE_ARGS[@]}" \
  -v "$D:/app/data" \
  -v /run/udev:/run/udev:ro \
  "${ENV_ARGS[@]}" \
  "$Z2M_IMAGE" >/dev/null

log "Zigbee2MQTT: http://$(host_ip):$Z2M_FRONTEND_PORT   logi: docker logs -f zigbee2mqtt"
