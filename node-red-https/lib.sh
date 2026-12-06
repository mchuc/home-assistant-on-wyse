#!/usr/bin/env bash
# Wspólne funkcje dla prepare.sh / docker-run.sh (source, nie uruchamiaj bezpośrednio).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$HERE/.env"

log()  { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

[ -f "$ENV_FILE" ] || die "Brak .env - zrób: cp .env.example .env  i uzupełnij"
grep -q $'\r' "$ENV_FILE" && warn ".env ma końce linii CRLF - ignoruję \\r"
set -a; eval "$(tr -d '\r' < "$ENV_FILE")"; set +a

: "${TZ:=Europe/Warsaw}" "${NR_IMAGE:=nodered/node-red:latest}" "${NR_CONTAINER:=nodered}"
: "${NR_PORT:=1880}" "${NR_DATA:=./data}" "${NR_ADMIN_USER:=admin}" "${NR_ADMIN_PASSWORD:=}"
: "${NR_TLS_CERT:=}" "${NR_TLS_KEY:=}" "${NR_TLS_CHAIN:=}"

# ścieżka z .env: bez spacji/cudzysłowów, ~ = $HOME, względna = od katalogu z .env
abs_path() {
  local p="$1"
  p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
  p="${p#[\"\']}"; p="${p%[\"\']}"
  case "$p" in "~/"*) p="$HOME/${p#\~/}" ;; esac
  case "$p" in /*) echo "$p" ;; *) echo "$HERE/${p#./}" ;; esac
}
DATA="$(abs_path "$NR_DATA")"

# Linux: pliki muszą należeć do UID 1000 (użytkownik node-red w obrazie) -> sudo.
# Docker Desktop (macOS/Windows) nie wymaga zmiany właściciela.
if [ "$(id -u)" = 0 ] || [ "$(uname)" != Linux ]; then AS_ROOT=(); else AS_ROOT=(sudo); fi
as_root() { ${AS_ROOT[@]+"${AS_ROOT[@]}"} "$@"; }
fix_owner() { [ "$(uname)" = Linux ] && as_root chown -R 1000:1000 "$@" || true; }

if docker info >/dev/null 2>&1; then DOCKER=(docker); else DOCKER=(sudo docker); fi
docker_cmd() { "${DOCKER[@]}" "$@"; }
