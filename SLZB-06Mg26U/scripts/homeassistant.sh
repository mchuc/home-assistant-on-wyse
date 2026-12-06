#!/usr/bin/env bash
# Home Assistant (kontener) - --net=host, port 8123.
. "$(dirname "$0")/common.sh"

D="$DATA_DIR/home-assistant"
sudo mkdir -p "$D/config"

docker_pull "$HA_IMAGE"
docker_rm homeassistant
docker_cmd run -d \
  --name homeassistant \
  --restart unless-stopped \
  --net host \
  --privileged \
  -e TZ="$TZ" \
  -v "$D/config:/config" \
  -v /run/dbus:/run/dbus:ro \
  -v /etc/localtime:/etc/localtime:ro \
  "$HA_IMAGE" >/dev/null

log "Home Assistant: http://$(host_ip):8123"
