#!/usr/bin/env bash
# Wgrywa Twój klucz publiczny SSH do ~/.ssh/authorized_keys (logowanie kluczem).
# Installs your SSH public key into ~/.ssh/authorized_keys (key-based login).
#
# Użycie / usage:
#   ./02-ssh-key.sh <klucz> [--user nazwa] [--disable-password]
#     <klucz> to jedno z / one of:
#       ~/id_ed25519.pub                 plik z kluczem publicznym / public key file
#       "ssh-ed25519 AAAA... ja@mac"     klucz wklejony jako tekst / key as text
#       gh:login                         klucze z https://github.com/login.keys
#     --user nazwa         dla którego użytkownika (domyślnie ten, kto wywołał sudo)
#     --disable-password   po wgraniu wyłącz logowanie hasłem w sshd
#
# Z Maca najprościej / from a Mac:  scp ~/.ssh/id_ed25519.pub user@serwer:  i potem ten skrypt.
set -euo pipefail

usage() { sed -n '2,15p' "$0"; exit 1; }

KEY_SRC=""; TARGET_USER="${SUDO_USER:-$USER}"; DISABLE_PW=0
while [ $# -gt 0 ]; do
  case "$1" in
    --user) TARGET_USER="$2"; shift 2 ;;
    --disable-password) DISABLE_PW=1; shift ;;
    -h|--help) usage ;;
    *) [ -z "$KEY_SRC" ] && KEY_SRC="$1" || usage; shift ;;
  esac
done
[ -n "$KEY_SRC" ] || usage
id "$TARGET_USER" >/dev/null 2>&1 || { echo "Nie ma użytkownika $TARGET_USER"; exit 1; }

TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
case "$KEY_SRC" in
  gh:*)          curl -fsSL "https://github.com/${KEY_SRC#gh:}.keys" > "$TMP" ;;
  ssh-*|ecdsa-*|sk-*) printf '%s\n' "$KEY_SRC" > "$TMP" ;;
  *)
    [ -f "$KEY_SRC" ] || { echo "Brak pliku $KEY_SRC"; exit 1; }
    case "$KEY_SRC" in *.pub) ;; *)
      if grep -q 'PRIVATE KEY' "$KEY_SRC"; then echo "To jest klucz PRYWATNY! Podaj plik .pub"; exit 1; fi ;;
    esac
    cat "$KEY_SRC" > "$TMP" ;;
esac

# Walidacja każdej linii / validate each line
VALID="$(mktemp)"; trap 'rm -f "$TMP" "$VALID"' EXIT
while IFS= read -r line; do
  [ -z "$line" ] && continue
  case "$line" in \#*) continue ;; esac
  if ssh-keygen -l -f <(printf '%s\n' "$line") >/dev/null 2>&1; then
    printf '%s\n' "$line" >> "$VALID"
    echo "[+] klucz: $(ssh-keygen -l -f <(printf '%s\n' "$line"))"
  else
    echo "[!] pomijam niepoprawną linię: ${line:0:40}..."
  fi
done < "$TMP"
[ -s "$VALID" ] || { echo "Nie znaleziono żadnego poprawnego klucza publicznego"; exit 1; }

# openssh-server (Ubuntu Server zwykle ma, ale na wszelki wypadek)
dpkg -s openssh-server >/dev/null 2>&1 || { sudo apt-get update; sudo apt-get install -y openssh-server; }

HOME_DIR="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
AK="$HOME_DIR/.ssh/authorized_keys"
sudo install -d -m 700 -o "$TARGET_USER" -g "$(id -gn "$TARGET_USER")" "$HOME_DIR/.ssh"
sudo touch "$AK"
ADDED=0
while IFS= read -r line; do
  # porównanie po typie+kluczu (bez komentarza) / compare by type+key (without comment)
  core="$(printf '%s' "$line" | awk '{print $1" "$2}')"
  if sudo grep -qF "$core" "$AK"; then
    echo "    już jest / already present"
  else
    printf '%s\n' "$line" | sudo tee -a "$AK" >/dev/null; ADDED=$((ADDED+1))
  fi
done < "$VALID"
sudo chown "$TARGET_USER:$(id -gn "$TARGET_USER")" "$AK"
sudo chmod 600 "$AK"
echo "[+] Dodano $ADDED klucz(y) do $AK"

if [ "$DISABLE_PW" = 1 ]; then
  echo "[+] Wyłączam logowanie hasłem (tylko klucze)"
  sudo tee /etc/ssh/sshd_config.d/10-key-only.conf >/dev/null <<'EOF'
# zarządzane przez 02-ssh-key.sh
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
PermitRootLogin prohibit-password
EOF
  sudo sshd -t
  sudo systemctl reload ssh 2>/dev/null || sudo systemctl reload sshd
  echo "[!] NIE zamykaj tej sesji, dopóki nie sprawdzisz w nowym oknie: ssh $TARGET_USER@$(hostname -I | awk '{print $1}')"
fi
