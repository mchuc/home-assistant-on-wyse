#!/usr/bin/env bash
# Instalacja Dockera (oficjalne repo docker.com) na Ubuntu Server 26.04 LTS
# + dodanie użytkownika do grup docker i dialout.
# Docker install (official docker.com repo) on Ubuntu Server 26.04 LTS + user -> docker, dialout groups.
#
# Użycie / usage:  ./01-docker.sh [użytkownik]     (domyślnie / default: ten, kto wywołał sudo)
set -euo pipefail

TARGET_USER="${1:-${SUDO_USER:-$USER}}"
id "$TARGET_USER" >/dev/null 2>&1 || { echo "Nie ma użytkownika $TARGET_USER"; exit 1; }

. /etc/os-release
[ "${ID:-}" = "ubuntu" ] || echo "[!] To nie Ubuntu ($ID) - kontynuuję, ale bez gwarancji"
CODENAME="${UBUNTU_CODENAME:-$VERSION_CODENAME}"

echo "[+] Usuwam konfliktujące pakiety (docker.io, podman-docker, containerd, runc, snap docker)"
for p in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
  sudo apt-get remove -y "$p" >/dev/null 2>&1 || true
done
if command -v snap >/dev/null 2>&1 && snap list docker >/dev/null 2>&1; then
  sudo snap remove --purge docker
fi

echo "[+] Pakiety bazowe"
sudo apt-get update
sudo apt-get install -y ca-certificates curl git avahi-utils
sudo apt-get upgrade -y

echo "[+] Repozytorium Docker"
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

# Tuż po premierze nowego Ubuntu docker.com może jeszcze nie mieć jego gałęzi -> fallback na 24.04 (noble)
# Right after a new Ubuntu release docker.com may lack its suite -> fall back to 24.04 (noble)
SUITE="$CODENAME"
if ! curl -fsI "https://download.docker.com/linux/ubuntu/dists/$SUITE/Release" >/dev/null; then
  echo "[!] docker.com nie ma jeszcze '$SUITE' - używam 'noble'"
  SUITE=noble
fi
sudo rm -f /etc/apt/sources.list.d/docker.list
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $SUITE
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker containerd

echo "[+] Dodaję $TARGET_USER do grup docker i dialout"
sudo usermod -aG docker,dialout "$TARGET_USER"

# Rotacja logów kontenerów, żeby nie zapchać dysku / container log rotation
if [ ! -f /etc/docker/daemon.json ]; then
  sudo tee /etc/docker/daemon.json >/dev/null <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF
  sudo systemctl restart docker
fi

sudo docker version --format 'Docker {{.Server.Version}} OK'
echo
echo "[+] Gotowe. Wyloguj się i zaloguj ponownie (albo: newgrp docker), żeby grupa docker zadziałała."
echo "    Done. Log out and back in (or: newgrp docker) for the docker group to take effect."
