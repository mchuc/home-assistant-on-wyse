#!/usr/bin/env bash
# Przygotowuje katalog danych Node-RED: settings.js, hash hasła do edytora, certyfikaty (czysty PEM),
# i sprawdza, czy Node-RED to wczyta. Nie uruchamia kontenera - potem: docker compose up -d  albo  ./docker-run.sh
# Uruchamiaj ponownie po zmianie hasła lub certyfikatu.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

as_root mkdir -p "$DATA"
docker_cmd pull -q "$NR_IMAGE" >/dev/null

# --- settings.js --------------------------------------------------------------
as_root cp "$HERE/settings.js" "$DATA/settings.js"
as_root chmod 644 "$DATA/settings.js"

# --- hasło do edytora (do kontenera trafia tylko hash bcrypt) -------------------
NEW_PW=0
if [ -z "$NR_ADMIN_PASSWORD" ]; then
  NR_ADMIN_PASSWORD=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 24)
  tmp=$(mktemp)
  if grep -q '^NR_ADMIN_PASSWORD=' "$ENV_FILE"; then
    sed "s|^NR_ADMIN_PASSWORD=.*|NR_ADMIN_PASSWORD=$NR_ADMIN_PASSWORD|" "$ENV_FILE" > "$tmp"
  else
    { cat "$ENV_FILE"; echo "NR_ADMIN_PASSWORD=$NR_ADMIN_PASSWORD"; } > "$tmp"
  fi
  cat "$tmp" > "$ENV_FILE"; rm -f "$tmp"; chmod 600 "$ENV_FILE"
  NEW_PW=1
fi
HASH=$(printf '%s' "$NR_ADMIN_PASSWORD" | docker_cmd run --rm -i --entrypoint node -w /usr/src/node-red "$NR_IMAGE" \
  -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(require("bcryptjs").hashSync(s,8)))')
[[ "$HASH" == \$2* ]] || die "Nie udało się policzyć hasha hasła: $HASH"
printf '{"username":"%s","password":"%s"}\n' "$NR_ADMIN_USER" "$HASH" | as_root tee "$DATA/.adminauth.json" >/dev/null
as_root chmod 600 "$DATA/.adminauth.json"

# --- certyfikaty -----------------------------------------------------------------
# każdy certyfikat z pliku -> czysty PEM (naprawia CRLF, sklejone linie, tekst wokół; DER też)
pem_certs() {
  local f="$1" out="" blk
  if grep -q 'BEGIN CERTIFICATE' "$f"; then
    while IFS= read -r -d $'\x01' blk; do
      [ -n "${blk//[[:space:]]/}" ] || continue
      blk=$(printf '%s\n' "$blk" | openssl x509 2>/dev/null) || { warn "$f: uszkodzony blok certyfikatu - pomijam"; continue; }
      out+="$blk"$'\n'
    done < <(tr -d '\r' < "$f" \
               | sed -e 's/-----BEGIN /\n&/g' -e 's/-----END CERTIFICATE-----/&\n/g' \
               | awk '/-----BEGIN CERTIFICATE-----/{p=1; b=""} p{b=b $0 "\n"} /-----END CERTIFICATE-----/{if(p) printf "%s\x01", b; p=0}')
  else
    out=$(openssl x509 -inform DER -in "$f" 2>/dev/null) || true
  fi
  [ -n "$out" ] || return 1
  printf '%s' "${out%$'\n'}"
}

CD="$DATA/certs"
SCHEME=http
if [ -n "$NR_TLS_CERT$NR_TLS_KEY" ]; then
  [ -n "$NR_TLS_CERT" ] && [ -n "$NR_TLS_KEY" ] || die "Ustaw oba: NR_TLS_CERT i NR_TLS_KEY (albo oba puste = HTTP)"
  CRT=$(abs_path "$NR_TLS_CERT"); KEY=$(abs_path "$NR_TLS_KEY")
  [ -r "$CRT" ] || die "Nie mogę odczytać certyfikatu: $(printf '%q' "$CRT")"
  [ -r "$KEY" ] || die "Nie mogę odczytać klucza: $(printf '%q' "$KEY")  (klucz ma być Twój: chmod 600, właściciel = Ty)"

  BUNDLE=$(pem_certs "$CRT") || die "Brak poprawnego certyfikatu w $CRT"
  LEAF=$(printf '%s\n' "$BUNDLE" | openssl x509)   # pierwszy cert = certyfikat serwera
  KEY_PEM=$(openssl pkey -in <(tr -d '\r' < "$KEY") -passin pass: 2>/dev/null) \
    || die "Nie da się wczytać klucza $KEY (zaszyfrowany hasłem? zdejmij: openssl pkey -in key -out key.nopass)"
  [ "$(printf '%s\n' "$LEAF" | openssl x509 -noout -pubkey)" = "$(printf '%s\n' "$KEY_PEM" | openssl pkey -pubout)" ] \
    || die "Klucz $KEY nie pasuje do certyfikatu $CRT"
  printf '%s\n' "$LEAF" | openssl x509 -noout -checkend 0 >/dev/null || warn "Certyfikat WYGASŁ"
  printf '%s\n' "$LEAF" | openssl x509 -noout -ext subjectAltName 2>/dev/null | grep -q 'IP Address' \
    || warn "Certyfikat nie ma wpisu IP w SAN - dostęp po IP nie przejdzie weryfikacji w przeglądarce"
  log "SAN: $(printf '%s\n' "$LEAF" | openssl x509 -noout -ext subjectAltName 2>/dev/null | tail -n +2 | xargs)"

  if [ -n "$NR_TLS_CHAIN" ]; then
    CHAIN=$(abs_path "$NR_TLS_CHAIN"); [ -r "$CHAIN" ] || die "Nie mogę odczytać łańcucha: $CHAIN"
    CHAIN_PEM=$(pem_certs "$CHAIN") || die "Brak poprawnego certyfikatu w $CHAIN"
    BUNDLE="$BUNDLE"$'\n'"$CHAIN_PEM"
  fi

  as_root mkdir -p "$CD"
  printf '%s\n' "$BUNDLE"  | as_root tee "$CD/cert.pem" >/dev/null
  printf '%s\n' "$KEY_PEM" | as_root tee "$CD/key.pem"  >/dev/null
  as_root chmod 700 "$CD"; as_root chmod 644 "$CD/cert.pem"; as_root chmod 600 "$CD/key.pem"
  log "Certyfikaty: $(grep -c 'BEGIN CERTIFICATE' <<<"$BUNDLE") szt. -> $CD/cert.pem"
  SCHEME=https
else
  as_root rm -rf "$CD"
  warn "Brak NR_TLS_CERT/NR_TLS_KEY - Node-RED po zwykłym HTTP"
fi

fix_owner "$DATA"

# --- test: czy Node-RED (UID 1000) wczyta settings.js i certyfikat -------------------
OUT=$(docker_cmd run --rm --user 1000:1000 --entrypoint node -v "$DATA:/data" "$NR_IMAGE" -e '
  const s = require("/data/settings.js");
  if (typeof s.https === "function") require("tls").createSecureContext(s.https());
  console.log("ok");' 2>&1) || { printf '%s\n' "$OUT" >&2; die "Node-RED nie wczyta konfiguracji (szczegóły wyżej)"; }

log "Gotowe: $DATA"
log "Adres: $SCHEME://<IP-serwera>:$NR_PORT   użytkownik: $NR_ADMIN_USER"
[ "$NEW_PW" = 1 ] && log "NOWE hasło: $NR_ADMIN_PASSWORD  (zapisane w .env)"
log "Start: docker compose up -d   albo   ./docker-run.sh"
