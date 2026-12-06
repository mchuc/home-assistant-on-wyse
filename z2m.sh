#!/bin/sh
# Dokłada Zigbee2MQTT 2.x + Mosquitto do JUŻ DZIAŁAJĄCEJ instalacji ze start.sh
# (można uruchamiać wielokrotnie - stare kontenery zigbee2mqtt/mosquitto są usuwane i tworzone od nowa,
#  dane w /var/docker/z2m i /var/docker/mosquitto zostają).
# Adds Zigbee2MQTT 2.x + Mosquitto to an EXISTING start.sh installation (safe to re-run).

# Klucz USB - każdy ma inny ID! Sprawdź:  ls -l /dev/serial/by-id/
# USB dongle - every device has a different ID! Check:  ls -l /dev/serial/by-id/
ZIGBEE_DONGLE_ID="usb-ITead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_XXXXXXXXXXXXXXXXXX-if00-port0"
# zstack = Sonoff Dongle-P (CC2652P) ; ember = Sonoff Dongle-E ; deconz = ConBee ; zigate ; zboss
ZIGBEE_ADAPTER="zstack"
# Koordynator Zigbee po sieci (LAN/PoE, np. SMLIGHT SLZB-06 / SLZB-06Mg24):
#   puste "" = klucz USB wg ZIGBEE_DONGLE_ID ; albo adres TCP, np. "tcp://192.168.30.50:6638" (wtedy ZIGBEE_DONGLE_ID jest ignorowane)
# Network Zigbee coordinator (LAN/PoE): empty "" = USB dongle from ZIGBEE_DONGLE_ID, or a TCP address like "tcp://192.168.30.50:6638"
ZIGBEE_PORT=""
# Broker MQTT dla Zigbee2MQTT / MQTT broker for Zigbee2MQTT:
#   puste ""  = skrypt uruchomi własny Mosquitto na tym hoście (mqtt://localhost:1883)
#   empty ""  = the script starts its own Mosquitto on this host (mqtt://localhost:1883)
#   albo podaj istniejący / or point to an existing one, e.g. "mqtt://192.168.30.133:1884"
MQTT_SERVER=""
MQTT_USER=""        # opcjonalnie / optional
MQTT_PASSWORD=""    # opcjonalnie / optional

TZ="Europe/Warsaw"

if [ -z "$ZIGBEE_PORT" ] && [ ! -e /dev/serial/by-id/$ZIGBEE_DONGLE_ID ]; then
  echo "!!! Nie ma /dev/serial/by-id/$ZIGBEE_DONGLE_ID - ustaw ZIGBEE_DONGLE_ID. Dostępne / available:"
  ls -l /dev/serial/by-id/
  exit 1
fi


# zatrzymaj deCONZ jeśli był (Z2M zastępuje deCONZ) / stop deCONZ if present
# docker rm -f deconz 2>/dev/null

docker rm -f zigbee2mqtt 2>/dev/null
[ -z "$MQTT_SERVER" ] && docker rm -f mosquitto 2>/dev/null && docker pull eclipse-mosquitto
docker pull koenkk/zigbee2mqtt:latest

# Własny Mosquitto tylko gdy MQTT_SERVER puste / own Mosquitto only when MQTT_SERVER is empty
if [ -z "$MQTT_SERVER" ]; then
# Mosquitto
sudo mkdir -p /var/docker/mosquitto/config /var/docker/mosquitto/data /var/docker/mosquitto/log
if [ ! -f /var/docker/mosquitto/config/mosquitto.conf ]; then
sudo tee /var/docker/mosquitto/config/mosquitto.conf > /dev/null <<EOF
listener 1883
allow_anonymous true
persistence true
persistence_location /mosquitto/data/
log_dest file /mosquitto/log/mosquitto.log
log_dest stdout
EOF
fi
sudo chown -R 1883:1883 /var/docker/mosquitto/data /var/docker/mosquitto/log
docker run -d \
--name=mosquitto \
--restart=always \
--net=host \
-e TZ=$TZ \
-v /var/docker/mosquitto/config:/mosquitto/config \
-v /var/docker/mosquitto/data:/mosquitto/data \
-v /var/docker/mosquitto/log:/mosquitto/log \
eclipse-mosquitto
MQTT_SERVER="mqtt://localhost:1883"
fi

# Zigbee2MQTT
sudo mkdir -p /var/docker/z2m
# USB albo TCP / USB or TCP
if [ -z "$ZIGBEE_PORT" ]; then
  Z2M_DEVICE="--device=/dev/serial/by-id/$ZIGBEE_DONGLE_ID:/dev/ttyACM0"
  ZIGBEE_PORT="/dev/ttyACM0"
else
  Z2M_DEVICE=""
fi
if [ ! -f /var/docker/z2m/configuration.yaml ]; then
sudo tee /var/docker/z2m/configuration.yaml > /dev/null <<EOF
version: 5
homeassistant:
  enabled: true
frontend:
  enabled: true
  port: 8080
mqtt:
  base_topic: zigbee2mqtt
  server: $MQTT_SERVER
serial:
  port: $ZIGBEE_PORT
  adapter: $ZIGBEE_ADAPTER
advanced:
  channel: 11
  network_key: GENERATE
  pan_id: GENERATE
  ext_pan_id: GENERATE
EOF
fi
sudo chown -R root.docker /var/docker/z2m
sudo chmod -R ug+rw /var/docker/z2m
docker run -d \
--name=zigbee2mqtt \
--restart=always \
--net=host \
$Z2M_DEVICE \
-v /var/docker/z2m:/app/data \
-v /run/udev:/run/udev:ro \
-e TZ=$TZ \
-e ZIGBEE2MQTT_CONFIG_SERIAL_PORT=$ZIGBEE_PORT \
-e ZIGBEE2MQTT_CONFIG_SERIAL_ADAPTER=$ZIGBEE_ADAPTER \
-e ZIGBEE2MQTT_CONFIG_MQTT_SERVER=$MQTT_SERVER \
${MQTT_USER:+-e ZIGBEE2MQTT_CONFIG_MQTT_USER=$MQTT_USER} \
${MQTT_PASSWORD:+-e ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD=$MQTT_PASSWORD} \
-e ZIGBEE2MQTT_CONFIG_FRONTEND_ENABLED=true \
-e ZIGBEE2MQTT_CONFIG_FRONTEND_PORT=8080 \
-e ZIGBEE2MQTT_CONFIG_HOMEASSISTANT_ENABLED=true \
koenkk/zigbee2mqtt

echo "Frontend Z2M: http://$(hostname -I | awk '{print $1}'):8080   ;  logi: docker logs -f zigbee2mqtt"
echo "MQTT: $MQTT_SERVER  (w Home Assistant dodaj integrację MQTT z tym brokerem)"
