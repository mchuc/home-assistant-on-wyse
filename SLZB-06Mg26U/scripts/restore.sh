#!/usr/bin/env bash
# Przywraca kopię z backup.sh (np. na nowym serwerze albo po awarii), potem uruchom ./start-all.sh
# Restores a backup.sh archive, then run ./start-all.sh
# Użycie / usage:  ./restore.sh ~/ha-backup/ha-YYYYMMDD-HHMMSS.tar.gz
set -euo pipefail
FILE="${1:?Podaj plik kopii / give the backup file}"
BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$FILE" ] || { echo "Brak pliku $FILE"; exit 1; }

# DATA_DIR z kopii .env (albo domyślny) / DATA_DIR from the backed-up .env (or default)
DATA_DIR=$(tar -xzOf "$FILE" .env 2>/dev/null | grep -E '^DATA_DIR=' | cut -d= -f2- || true)
DATA_DIR="${DATA_DIR:-/var/docker}"

echo "Przywracam $FILE -> $DATA_DIR oraz $BASE_DIR/.env"
read -r -p "Istniejące dane w $DATA_DIR zostaną nadpisane. Kontynuować? [t/N] " ok
[ "$ok" = t ] || [ "$ok" = T ] || exit 1

for c in homeassistant nodered zwave-js-ui zigbee2mqtt mosquitto; do
  sudo docker stop "$c" >/dev/null 2>&1 || true
done
[ -f "$BASE_DIR/.env" ] && cp "$BASE_DIR/.env" "$BASE_DIR/.env.bak"
sudo mkdir -p "$DATA_DIR"
sudo tar -xzf "$FILE" -C "$DATA_DIR"
sudo mv "$DATA_DIR/.env" "$BASE_DIR/.env"
sudo chown "$(id -u):$(id -g)" "$BASE_DIR/.env"
chmod 600 "$BASE_DIR/.env"
echo "[+] Gotowe. Teraz: $BASE_DIR/scripts/start-all.sh --no-pull"
