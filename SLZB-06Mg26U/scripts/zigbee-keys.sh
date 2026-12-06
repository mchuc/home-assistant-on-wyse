#!/usr/bin/env bash
# Zigbee: klucz sieci / Extended PAN ID / PAN ID - zamiana dziesiętne <-> hex (w obie strony).
# Zigbee network key / ext PAN ID / PAN ID converter, decimal <-> hex.
#
# Użycie / usage:
#   ./zigbee-keys.sh                               parametry sieci z configuration.yaml Z2M
#   ./zigbee-keys.sh 12,83,154,37,62,220,9,13      lista dziesiętna -> wszystkie formaty
#   ./zigbee-keys.sh 0C539A253EDC090D              hex -> wszystkie formaty
#   ./zigbee-keys.sh 0C:53:9A:25:3E:DC:09:0D       (też z dwukropkami, spacjami, 0x...)
#   ./zigbee-keys.sh 61816   /   ./zigbee-keys.sh 0xF178        PAN ID
#
# Plik konfiguracji: Z2M_CONFIG=/inna/sciezka/configuration.yaml ./zigbee-keys.sh
set -euo pipefail

CONF="${Z2M_CONFIG:-${DATA_DIR:-/var/docker}/z2m/configuration.yaml}"

die() { echo "Błąd: $*" >&2; exit 1; }

# Wypisuje bajty we wszystkich formatach. $1 = nagłówek, dalej bajty dziesiętnie.
show_bytes() {
  local label=$1; shift
  local b hex="" colon="" ox="" dec="" rev=""
  for b in "$@"; do
    (( b <= 255 )) || die "$b > 255 - to nie jest bajt"
    hex+=$(printf '%02X' "$b")
    colon+=$(printf '%02X:' "$b")
    ox+=$(printf '0x%02X, ' "$b")
    dec+="$b, "
    rev=$(printf '%02X' "$b")$rev
  done
  echo "$label - liczba bajtów: $#"
  echo "  hex:             $hex"
  echo "  hex z ':':       ${colon%:}"
  echo "  dziesiętnie:     ${dec%, }"
  echo "  YAML (hex):      [${ox%, }]"
  echo "  odwrócony hex:   $rev   (odwrotna kolejność bajtów - tak EPID pokazują niektóre huby)"
}

show_pan() {
  echo "PAN ID"
  printf '  dziesiętnie:     %d\n  hex:             0x%04X\n' "$1" "$1"
}

# Rozpoznaje format wejścia i pokazuje wszystkie pozostałe.
convert() {
  local in="$*" clean x
  in=${in//[\[\]]/}                                   # nawiasy z YAML-a
  local nospace=${in//[[:space:]]/}

  if [[ $nospace =~ ^[0-9]{1,5}$ ]] && (( 10#$nospace <= 65535 )); then
    show_pan "$((10#$nospace))"                       # 61816
  elif [[ $nospace =~ ^0[xX][0-9a-fA-F]{1,4}$ ]]; then
    show_pan "$((nospace))"                           # 0xF178
  elif [[ $in =~ ^[[:space:]]*[0-9]+([[:space:],\;]+[0-9]+)+[[:space:],\;]*$ ]]; then
    local -a arr d=()                                 # 12,83,154,...
    read -ra arr <<< "${in//[,;]/ }"
    for x in "${arr[@]}"; do d+=("$((10#$x))"); done
    show_bytes "Dziesiętne -> hex" "${d[@]}"
  else
    clean=$(sed -E 's/0[xX]//g; s/[^0-9a-fA-F]//g' <<< "$in")   # 0C539A.., 0C:53:.., 0x0C,0x53..
    [[ -n $clean ]] || die "nie rozpoznaję: '$in'"
    (( ${#clean} % 2 == 0 )) || die "nieparzysta liczba cyfr hex: '$clean'"
    local -a d=()
    for ((x = 0; x < ${#clean}; x += 2)); do d+=("$((16#${clean:x:2}))"); done
    show_bytes "Hex -> dziesiętne" "${d[@]}"
  fi
}

# Lista bajtów spod klucza YAML ($1), w formie blokowej (- 33) albo [33, 20, ...]
cfg_list() {
  local key=$1 on=0 line rest
  while IFS= read -r line; do
    if [[ $line =~ ^[[:space:]]+$key:[[:space:]]*(.*)$ ]]; then
      rest=${BASH_REMATCH[1]}
      if [[ $rest == \[* ]]; then rest=${rest//[\[\],]/ }; echo $rest; return; fi
      [[ -n $rest ]] && { echo "$rest"; return; }    # np. GENERATE
      on=1; continue
    fi
    if (( on )); then
      if [[ $line =~ ^[[:space:]]+-[[:space:]]*([0-9]+) ]]; then
        printf '%s ' "${BASH_REMATCH[1]}"
      else
        break
      fi
    fi
  done <<< "$CONF_TXT"
  echo
}

cfg_val() { grep -E "^[[:space:]]+$1:" <<< "$CONF_TXT" | head -1 | sed -E 's/^[^:]*:[[:space:]]*//'; }

from_config() {
  if [[ -r $CONF ]]; then CONF_TXT=$(cat "$CONF")
  else CONF_TXT=$(sudo cat "$CONF") || die "nie mogę odczytać $CONF (ustaw Z2M_CONFIG=...)"
  fi
  echo "Plik: $CONF"
  echo "Kanał: $(cfg_val channel)"
  echo

  local pan; pan=$(cfg_val pan_id)
  if [[ $pan =~ ^[0-9]+$ ]]; then show_pan "$pan"; else echo "PAN ID: $pan"; fi
  echo

  local k v
  for k in ext_pan_id:"Extended PAN ID" network_key:"Klucz sieci"; do
    v=$(cfg_list "${k%%:*}")
    if [[ $v =~ ^[0-9\ ]+$ ]]; then
      # shellcheck disable=SC2086
      show_bytes "${k#*:}" $v
    else
      echo "${k#*:}: ${v:-brak w pliku} (sieć jeszcze nie utworzona?)"
    fi
    echo
  done
}

if (( $# == 0 )); then from_config; else convert "$@"; fi
