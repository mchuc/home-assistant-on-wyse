#!/usr/bin/env bash
# Pokazuje, co skrypt wykrywa jako stick Z-Wave (np. Aeotec Z-Stick) dla Z-Wave JS UI. Nic nie uruchamia.
# Shows what would be detected as the Z-Wave stick (starts nothing). Zigbee: ./detect-zigbee.sh
. "$(dirname "$0")/common.sh"
ZWAVE_WAIT_SECONDS=0

echo "== /dev/serial/by-id"
ls -l /dev/serial/by-id/ 2>/dev/null || echo "  (brak urządzeń USB-serial)"
echo "== Z-Wave (ZWAVE_PORT=$ZWAVE_PORT)"
case "$ZWAVE_PORT" in
  off|none|false) echo "  wyłączone w .env"; exit 0 ;;
esac
if detect_zwave; then
  udevadm info -q property -n "$ZWAVE_HOST_DEVICE" 2>/dev/null \
    | grep -E '^ID_(VENDOR|MODEL|SERIAL_SHORT|VENDOR_ID|MODEL_ID)=' | sed 's/^/  /'
  exit 0
fi
# Podpowiedź dla sticków z ogólną nazwą (Aeotec Z-Stick 7 / Zooz 700 = CP2102N)
GENERIC=$(ls -1 /dev/serial/by-id 2>/dev/null | grep -Ei 'CP2102N|Silicon_Labs' || true)
if [ -n "$GENERIC" ]; then
  echo "  Może to Aeotec Z-Stick 7 / Zooz 700 (ogólna nazwa CP2102N)? Wpisz w .env, np.:"
  echo "$GENERIC" | sed 's|^|    ZWAVE_PORT=/dev/serial/by-id/|'
fi
exit 1
