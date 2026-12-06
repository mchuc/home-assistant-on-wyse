#!/usr/bin/env bash
# Pokazuje, co skrypt wykrywa jako koordynator Zigbee SLZB-06Mg26U (USB albo LAN/PoE). Nic nie uruchamia.
# Shows what would be detected as the Zigbee coordinator (starts nothing). Z-Wave: ./detect-zwave.sh
. "$(dirname "$0")/common.sh"
ZIGBEE_WAIT_SECONDS=0

echo "== /dev/serial/by-id"
ls -l /dev/serial/by-id/ 2>/dev/null || echo "  (brak urządzeń USB-serial)"
if command -v avahi-browse >/dev/null 2>&1; then
  echo "== mDNS _slzb-06._tcp"
  avahi-browse -rpt _slzb-06._tcp 2>/dev/null | awk -F';' '$1=="=" {print "  "$4" -> "$8":"$9}' || true
fi
echo "== Zigbee (ZIGBEE_PORT=$ZIGBEE_PORT, ZIGBEE_HOST=${ZIGBEE_HOST:-mDNS})"
if detect_zigbee; then
  if [ -n "${ZIGBEE_HOST_DEVICE:-}" ]; then
    udevadm info -q property -n "$ZIGBEE_HOST_DEVICE" 2>/dev/null \
      | grep -E '^ID_(VENDOR|MODEL|SERIAL_SHORT|VENDOR_ID|MODEL_ID)=' | sed 's/^/  /'
  fi
  exit 0
fi
exit 1
