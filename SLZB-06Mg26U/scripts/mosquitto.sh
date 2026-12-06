#!/usr/bin/env bash
# Mosquitto (broker MQTT) - --net=host, port MQTT_PORT. Pomijany gdy MQTT_SERVER wskazuje zewnętrzny broker.
# Mosquitto MQTT broker - skipped when MQTT_SERVER points to an external broker.
. "$(dirname "$0")/common.sh"

if [ -n "$MQTT_SERVER" ]; then
  log "MQTT_SERVER=$MQTT_SERVER - używam zewnętrznego brokera, nie uruchamiam Mosquitto"
  exit 0
fi

D="$DATA_DIR/mosquitto"
sudo mkdir -p "$D/config/conf.d" "$D/data" "$D/log"

# mosquitto.conf jest zarządzany przez skrypt; własne ustawienia wrzucaj do config/conf.d/*.conf
# mosquitto.conf is managed by this script; put your own settings in config/conf.d/*.conf
if [ -n "$MQTT_USER" ]; then
  AUTH="allow_anonymous false
password_file /mosquitto/config/passwd"
else
  warn "MQTT_USER puste - broker bez uwierzytelniania (allow_anonymous true)"
  AUTH="allow_anonymous true"
fi
sudo tee "$D/config/mosquitto.conf" >/dev/null <<EOF
listener $MQTT_PORT
$AUTH
persistence true
persistence_location /mosquitto/data/
log_dest file /mosquitto/log/mosquitto.log
log_dest stdout
include_dir /mosquitto/config/conf.d
EOF

docker_pull "$MOSQUITTO_IMAGE"

if [ -n "$MQTT_USER" ]; then
  # plik haseł generowany od nowa z .env / password file regenerated from .env
  sudo rm -f "$D/config/passwd"
  docker_cmd run --rm -v "$D/config:/mosquitto/config" "$MOSQUITTO_IMAGE" \
    mosquitto_passwd -b -c /mosquitto/config/passwd "$MQTT_USER" "$MQTT_PASSWORD"
  sudo chmod 0700 "$D/config/passwd"
fi
sudo chown -R 1883:1883 "$D"

docker_rm mosquitto
docker_cmd run -d \
  --name mosquitto \
  --restart unless-stopped \
  --net host \
  -e TZ="$TZ" \
  -v "$D/config:/mosquitto/config" \
  -v "$D/data:/mosquitto/data" \
  -v "$D/log:/mosquitto/log" \
  "$MOSQUITTO_IMAGE" >/dev/null

log "Mosquitto: mqtt://$(host_ip):$MQTT_PORT  (user: ${MQTT_USER:-anonim})"
