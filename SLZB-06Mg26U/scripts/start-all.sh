#!/usr/bin/env bash
# Uruchamia cały stos: Mosquitto -> Zigbee2MQTT (jeśli wykryto SLZB-06Mg26U) -> Z-Wave JS UI (jeśli jest stick Z-Wave) -> Node-RED -> Home Assistant.
# Starts the whole stack. Bez sticka startuje resztę i ostrzega / without the stick starts the rest and warns.
# Opcje / options:  --no-pull  (nie pobieraj nowych obrazów / skip image pulls)
. "$(dirname "$0")/common.sh"
S="$(dirname "$0")"

[ "${1:-}" = "--no-pull" ] && export NO_PULL=1

sudo mkdir -p "$DATA_DIR"

bash "$S/mosquitto.sh"
Z2M_OK=1
bash "$S/zigbee2mqtt.sh" || Z2M_OK=0
ZW_OK=1
bash "$S/zwave-js-ui.sh" || ZW_OK=0
bash "$S/nodered.sh"
bash "$S/homeassistant.sh"

echo
bash "$S/status.sh"
echo
log "MQTT w Home Assistant: Ustawienia -> Urządzenia i usługi -> Dodaj integrację -> MQTT"
log "   broker: $( [ -n "$MQTT_SERVER" ] && echo "$MQTT_SERVER" || echo localhost ), port: $MQTT_PORT, user: ${MQTT_USER:-(brak)}"
[ "$ZW_OK" = 1 ] && [ "${ZWAVE_PORT}" != off ] && \
  log "Z-Wave w Home Assistant: Dodaj integrację -> Z-Wave -> ws://localhost:$ZWAVE_WS_PORT"
[ "$ZW_OK" = 1 ] || warn "Z-Wave JS UI nie wystartował - sprawdź: $S/detect-zwave.sh"
[ "$Z2M_OK" = 1 ] || warn "Zigbee2MQTT nie wystartował - sprawdź: $S/detect-zigbee.sh"
