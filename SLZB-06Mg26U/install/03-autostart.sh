#!/usr/bin/env bash
# Autostart = sam Docker. Każdy kontener jest uruchamiany z --restart unless-stopped:
#   - działa, dopóki go ręcznie nie zatrzymasz (docker stop ... / scripts/stop-all.sh),
#   - po restarcie systemu wstaje sam (o ile nie był ręcznie zatrzymany),
#   - po awarii procesu Docker restartuje go automatycznie.
# Sticki USB (Z-Wave, ew. Zigbee na USB) są przekazane ścieżką /dev/serial/by-id/..., którą Docker
# rozwiązuje przy każdym starcie - inny numer /dev/ttyACMx po restarcie nie przeszkadza.
#
# Ten skrypt: włącza Dockera przy starcie systemu i usuwa usługi systemd/udev z poprzedniej wersji
# (zigbee2mqtt-autostart / zwave-js-ui-autostart), które odtwarzały kontenery przy każdym boocie.
# Autostart is handled by Docker (--restart unless-stopped). This script enables Docker at boot
# and removes the old systemd/udev autostart units, if present.
set -euo pipefail

sudo systemctl enable --now docker containerd
echo "[+] Docker startuje razem z systemem"

OLD=0
for u in zigbee2mqtt-autostart.service zwave-js-ui-autostart.service; do
  if [ -f "/etc/systemd/system/$u" ]; then
    sudo systemctl disable "$u" 2>/dev/null || true
    sudo rm -f "/etc/systemd/system/$u"; OLD=1
    echo "[+] Usunięto starą usługę $u"
  fi
done
for r in /etc/udev/rules.d/99-slzb-06mg26u.rules /etc/udev/rules.d/99-zwave-stick.rules; do
  if [ -f "$r" ]; then sudo rm -f "$r"; OLD=1; echo "[+] Usunięto starą regułę udev $r"; fi
done
if [ "$OLD" = 1 ]; then
  sudo systemctl daemon-reload
  sudo udevadm control --reload-rules
fi

echo
echo "Polityka restartu kontenerów / container restart policies:"
sudo docker ps -a --filter name='^(mosquitto|zigbee2mqtt|zwave-js-ui|nodered|homeassistant)$' \
  --format '{{.Names}}' | while read -r c; do
  printf '  %-14s %s\n' "$c" "$(sudo docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$c")"
done
