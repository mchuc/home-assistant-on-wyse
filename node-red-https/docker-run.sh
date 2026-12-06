#!/usr/bin/env bash
# Node-RED (HTTPS + logowanie) przez "docker run" - odpowiednik compose.yaml.
# Uruchamia prepare.sh, potem (od)tworzy kontener. Można uruchamiać wielokrotnie - dane zostają.
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh
. ./lib.sh

docker_cmd rm -f "$NR_CONTAINER" >/dev/null 2>&1 || true
docker_cmd run -d \
  --name "$NR_CONTAINER" \
  --restart unless-stopped \
  -p "$NR_PORT:1880" \
  -e TZ="$TZ" \
  -v "$DATA:/data" \
  "$NR_IMAGE" >/dev/null
# zamiast -p: --net host (port zawsze 1880, Node-RED widzi sieć hosta)
log "Kontener $NR_CONTAINER uruchomiony. Logi: docker logs -f $NR_CONTAINER"
