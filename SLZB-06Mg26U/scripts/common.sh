#!/usr/bin/env bash
# Wspólne funkcje: wczytanie .env, docker, wykrywanie SLZB-06Mg26U.
# Shared helpers: load .env, docker wrapper, SLZB-06Mg26U detection.
# Ładowane przez inne skrypty (source), nie uruchamiaj bezpośrednio.

set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$BASE_DIR/.env}"

log()  { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

if [ ! -f "$ENV_FILE" ]; then
  die "Brak $ENV_FILE - zrób: cp $BASE_DIR/.env.example $BASE_DIR/.env  i uzupełnij / missing .env"
fi
if grep -q $'\r' "$ENV_FILE"; then
  warn "$ENV_FILE ma końce linii Windows (CRLF) - ignoruję znaki \\r (napraw: sed -i 's/\\r\$//' .env)"
fi
set -a
# shellcheck disable=SC1090
eval "$(tr -d '\r' < "$ENV_FILE")"
set +a

: "${TZ:=Europe/Warsaw}"
: "${DATA_DIR:=/var/docker}"
: "${HA_IMAGE:=ghcr.io/home-assistant/home-assistant:stable}"
: "${Z2M_IMAGE:=koenkk/zigbee2mqtt:latest}"
: "${MOSQUITTO_IMAGE:=eclipse-mosquitto:2}"
: "${NODERED_IMAGE:=nodered/node-red:latest}"
: "${ZIGBEE_PORT:=auto}"
: "${ZIGBEE_HOST:=}"
: "${ZIGBEE_TCP_PORT:=6638}"
: "${ZIGBEE_ADAPTER:=ember}"
: "${ZIGBEE_BAUDRATE:=115200}"
: "${ZIGBEE_RTSCTS:=false}"
: "${ZIGBEE_CHANNEL:=15}"
: "${ZIGBEE_WAIT_SECONDS:=30}"
: "${Z2M_FRONTEND_PORT:=8080}"
: "${Z2M_FRONTEND_TOKEN:=}"
: "${MQTT_SERVER:=}"
: "${MQTT_PORT:=1883}"
: "${MQTT_USER:=}"
: "${MQTT_PASSWORD:=}"
: "${NODERED_PORT:=1880}"
: "${NODERED_INSTALL_HA_COMPONENT:=true}"
: "${NODERED_ADMIN_AUTH:=true}"
: "${NODERED_ADMIN_USER:=admin}"
: "${NODERED_ADMIN_PASSWORD:=}"
: "${NODERED_TLS_CERT:=}"
: "${NODERED_TLS_KEY:=}"
: "${NODERED_TLS_CHAIN:=}"
: "${NODERED_TLS_HOST:=}"
: "${ZWAVE_PORT:=auto}"
: "${ZWAVE_IMAGE:=zwavejs/zwave-js-ui:latest}"
: "${ZWAVE_UI_PORT:=8091}"
: "${ZWAVE_WS_PORT:=3000}"
: "${ZWAVE_WAIT_SECONDS:=10}"

if [ "${MQTT_PASSWORD}" = "CHANGE_ME" ]; then
  die "Ustaw MQTT_PASSWORD w .env (teraz: CHANGE_ME) / set MQTT_PASSWORD in .env"
fi

# docker bez sudo, jeśli użytkownik jest już w grupie docker
if docker info >/dev/null 2>&1; then
  DOCKER=(docker)
else
  DOCKER=(sudo docker)
fi
docker_cmd() { "${DOCKER[@]}" "$@"; }
# pull pomijany przy NO_PULL=1 (start-all.sh --no-pull)
docker_pull() { [ "${NO_PULL:-0}" = 1 ] || docker_cmd pull "$1"; }

# Usuwa kontener jeśli istnieje / removes container if it exists
docker_rm() { docker_cmd rm -f "$1" >/dev/null 2>&1 || true; }

host_ip() { hostname -I 2>/dev/null | awk '{print $1}'; }

# Adres brokera, z którego korzystają Z2M i HA / broker URL used by Z2M and HA
mqtt_url() {
  if [ -n "$MQTT_SERVER" ]; then echo "$MQTT_SERVER"; else echo "mqtt://localhost:$MQTT_PORT"; fi
}

###########################################################################
# Wykrywanie SLZB-06Mg26U / SLZB-06Mg26U detection
###########################################################################
# Wzorce nazw w /dev/serial/by-id. Najpierw nazwy SMLIGHT, potem ogólne mostki USB-UART
# (SLZB-06* używają CH34x / CP210x - nazwa zależy od rewizji płytki).
# By-id name patterns: SMLIGHT names first, then generic USB-UART bridges.
ZIGBEE_USB_PATTERNS_STRONG='SMLIGHT|SLZB'
ZIGBEE_USB_PATTERNS_GENERIC='1a86|QinHeng|WCH|CH9102|CH340|CP210|Silicon_Labs'

# Sticki Z-Wave (Aeotec Z-Stick Gen5/Gen5+ = 0658_0200, Zooz ZST*, ...) - nigdy nie są brane jako Zigbee.
# Aeotec Z-Stick 7 / Zooz 700 mają ogólną nazwę CP2102N - wtedy ustaw ZWAVE_PORT na sztywno w .env.
# Z-Wave stick patterns - never treated as Zigbee.
ZWAVE_USB_PATTERNS='0658_0200|Sigma_Designs|Aeotec|Z-Wave|ZWave|Zooz|ZST[0-9]'

_by_id_matches() {  # wzorzec -> pełne ścieżki / pattern -> full paths
  ls -1 /dev/serial/by-id 2>/dev/null | grep -Ei "$1" | sed 's|^|/dev/serial/by-id/|' || true
}

find_zwave_stick() {
  local hit
  hit=$(_by_id_matches "$ZWAVE_USB_PATTERNS" | head -n1)
  [ -n "$hit" ] || return 1
  echo "$hit"
}

# Urządzenie Z-Wave wg .env (do wykluczenia z wykrywania Zigbee) / Z-Wave device to exclude from Zigbee detection
zwave_configured_device() {
  case "$ZWAVE_PORT" in
    /dev/*)  echo "$ZWAVE_PORT" ;;
    auto|"") find_zwave_stick || true ;;
  esac
}

# find_usb_stick [strong|generic|any]
find_usb_stick() {
  local kind="${1:-any}" skip p cand pats=()
  skip=$(zwave_configured_device)
  [ -n "$skip" ] && skip=$(readlink -f "$skip" 2>/dev/null || echo "$skip")
  case "$kind" in
    strong)  pats=("$ZIGBEE_USB_PATTERNS_STRONG") ;;
    generic) pats=("$ZIGBEE_USB_PATTERNS_GENERIC") ;;
    *)       pats=("$ZIGBEE_USB_PATTERNS_STRONG" "$ZIGBEE_USB_PATTERNS_GENERIC") ;;
  esac
  for p in "${pats[@]}"; do
    while read -r cand; do
      [ -n "$cand" ] || continue
      [ -n "$skip" ] && [ "$(readlink -f "$cand")" = "$skip" ] && continue
      echo "$cand" | grep -Eqi "$ZWAVE_USB_PATTERNS" && continue
      [ "$p" = "$ZIGBEE_USB_PATTERNS_GENERIC" ] && warn "Brak nazwy SMLIGHT/SLZB - używam ogólnego mostka USB-UART: $cand"
      echo "$cand"; return 0
    done < <(_by_id_matches "$p")
  done
  return 1
}

tcp_open() {  # host port
  timeout 3 bash -c "exec 3<>/dev/tcp/$1/$2" >/dev/null 2>&1
}

find_lan_stick() {
  local host="$ZIGBEE_HOST"
  if [ -z "$host" ] && command -v avahi-browse >/dev/null 2>&1; then
    # SLZB-06* ogłaszają się przez mDNS jako _slzb-06._tcp
    host=$(avahi-browse -rpt _slzb-06._tcp 2>/dev/null \
           | awk -F';' '$1=="=" && $3=="IPv4" {print $8; exit}' || true)
    [ -n "$host" ] && log "mDNS: znaleziono SLZB pod adresem $host" >&2
  fi
  [ -n "$host" ] || return 1
  tcp_open "$host" "$ZIGBEE_TCP_PORT" || { warn "SLZB $host:$ZIGBEE_TCP_PORT nie odpowiada"; return 1; }
  echo "tcp://$host:$ZIGBEE_TCP_PORT"
}

# Ustawia / sets: Z2M_SERIAL_PORT (ścieżka w kontenerze lub tcp://) i Z2M_DEVICE_ARGS
# Zwraca 1 gdy nic nie znaleziono / returns 1 when nothing found
detect_zigbee() {
  local found="" waited=0
  Z2M_DEVICE_ARGS=()
  ZIGBEE_HOST_DEVICE=""

  case "$ZIGBEE_PORT" in
    tcp://*)
      found="$ZIGBEE_PORT" ;;
    /dev/*)
      while [ ! -e "$ZIGBEE_PORT" ] && [ "$waited" -lt "$ZIGBEE_WAIT_SECONDS" ]; do sleep 2; waited=$((waited+2)); done
      [ -e "$ZIGBEE_PORT" ] && found="$ZIGBEE_PORT" ;;
    auto|"")
      while :; do
        # 1) USB z nazwą SMLIGHT/SLZB  2) LAN/PoE  3) ogólny mostek USB-UART (bez sticka Z-Wave)
        found=$(find_usb_stick strong || true)
        [ -z "$found" ] && found=$(find_lan_stick || true)
        [ -z "$found" ] && found=$(find_usb_stick generic || true)
        [ -n "$found" ] && break
        [ "$waited" -ge "$ZIGBEE_WAIT_SECONDS" ] && break
        sleep 2; waited=$((waited+2))
      done ;;
    *)
      die "Nieznana wartość ZIGBEE_PORT=$ZIGBEE_PORT (auto | /dev/... | tcp://ip:port)" ;;
  esac

  if [ -z "$found" ]; then
    warn "Nie wykryto SLZB-06Mg26U (USB ani LAN). Dostępne porty / available ports:"
    ls -l /dev/serial/by-id/ 2>/dev/null >&2 || warn "  (brak /dev/serial/by-id)"
    return 1
  fi

  if [[ "$found" == tcp://* ]]; then
    Z2M_SERIAL_PORT="$found"
  else
    # stała nazwa w kontenerze niezależnie od nazwy by-id / stable name inside container
    # Ścieżka by-id (nie /dev/ttyUSBx): Docker rozwiązuje symlink przy każdym starcie kontenera,
    # więc po restarcie systemu stick się znajdzie, nawet jeśli dostał inny numer ttyUSB/ttyACM.
    Z2M_SERIAL_PORT=/dev/zigbee
    Z2M_DEVICE_ARGS=(--device "$found:/dev/zigbee")
    ZIGBEE_HOST_DEVICE="$found"
  fi
  log "Zigbee: $found  ->  Z2M serial.port=$Z2M_SERIAL_PORT (adapter: $ZIGBEE_ADAPTER)"
}

###########################################################################
# Wykrywanie sticka Z-Wave (Aeotec) / Z-Wave stick detection
###########################################################################
# Ustawia / sets: ZWAVE_HOST_DEVICE, ZWAVE_DEVICE_ARGS (w kontenerze zawsze /dev/zwave)
# Zwraca 1 gdy brak sticka lub ZWAVE_PORT=off / returns 1 when not found or disabled
detect_zwave() {
  local found="" waited=0
  ZWAVE_DEVICE_ARGS=(); ZWAVE_HOST_DEVICE=""
  case "$ZWAVE_PORT" in
    off|none|false) return 1 ;;
    /dev/*)
      while [ ! -e "$ZWAVE_PORT" ] && [ "$waited" -lt "$ZWAVE_WAIT_SECONDS" ]; do sleep 2; waited=$((waited+2)); done
      [ -e "$ZWAVE_PORT" ] && found="$ZWAVE_PORT" ;;
    auto|"")
      while :; do
        found=$(find_zwave_stick || true)
        [ -n "$found" ] && break
        [ "$waited" -ge "$ZWAVE_WAIT_SECONDS" ] && break
        sleep 2; waited=$((waited+2))
      done ;;
    *) die "Nieznana wartość ZWAVE_PORT=$ZWAVE_PORT (auto | /dev/... | off)" ;;
  esac
  if [ -z "$found" ]; then
    warn "Nie wykryto sticka Z-Wave. Dostępne porty / available ports:"
    ls -l /dev/serial/by-id/ 2>/dev/null >&2 || warn "  (brak /dev/serial/by-id)"
    return 1
  fi
  ZWAVE_HOST_DEVICE="$found"
  # by-id: Docker rozwiązuje symlink przy każdym starcie kontenera (także po restarcie systemu)
  ZWAVE_DEVICE_ARGS=(--device "$found:/dev/zwave")
  log "Z-Wave: $found  ->  /dev/zwave w kontenerze zwave-js-ui"
}
