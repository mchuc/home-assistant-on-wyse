#!/usr/bin/env bash
# Stan kontenerów / container status
. "$(dirname "$0")/common.sh"
docker_cmd ps -a --filter name='^(mosquitto|zigbee2mqtt|zwave-js-ui|nodered|homeassistant)$' \
  --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'
IP=$(host_ip)
echo
echo "Home Assistant : http://$IP:8123"
echo "Zigbee2MQTT    : http://$IP:$Z2M_FRONTEND_PORT"
echo "Z-Wave JS UI   : http://$IP:$ZWAVE_UI_PORT  (WS: ws://$IP:$ZWAVE_WS_PORT)"
NR_SCHEME=http; [ -f "$DATA_DIR/node-red/data/certs/cert.pem" ] && NR_SCHEME=https
echo "Node-RED       : $NR_SCHEME://${NODERED_TLS_HOST:-$IP}:$NODERED_PORT"
echo "MQTT           : $(mqtt_url)"
