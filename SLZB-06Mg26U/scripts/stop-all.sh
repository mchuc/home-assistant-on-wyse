#!/usr/bin/env bash
# Zatrzymuje kontenery (dane zostają). Z opcją --rm usuwa kontenery (dane nadal zostają).
# Stops containers (data stays). With --rm removes containers (data still stays).
. "$(dirname "$0")/common.sh"
for c in homeassistant nodered zwave-js-ui zigbee2mqtt mosquitto; do
  if [ "${1:-}" = "--rm" ]; then docker_rm "$c"; else docker_cmd stop "$c" >/dev/null 2>&1 || true; fi
  log "$c: $( [ "${1:-}" = "--rm" ] && echo usunięty || echo zatrzymany )"
done
