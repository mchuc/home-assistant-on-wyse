# Home Assistant na Ubuntu Server 26.04 LTS – SLZB-06Mg26U (Zigbee) + Aeotec Z-Stick (Z-Wave)

> **Nowa konfiguracja (2026-11) – powstała, bo przyszły nowe urządzenia.**
> Zigbee obsługuje teraz **SMLIGHT SLZB-06Mg26U** po LAN/PoE zamiast kluczy USB (Sonoff Zigbee 3.0 / ConBee II + deCONZ),
> a Z-Wave – **Z-Wave JS UI** zamiast samego zwave-js-server.
> Stara konfiguracja (`start.sh`, `z2m.sh` w katalogu głównym repozytorium) zostaje bez zmian dla dotychczasowych instalacji.

Kontenery Docker, każdy uruchamiany osobnym skryptem:

| Kontener | Rola | Skrypt |
|---|---|---|
| `mosquitto` | broker MQTT | `scripts/mosquitto.sh` |
| `zigbee2mqtt` | sieć Zigbee – **baza urządzeń, klucze sieci** | `scripts/zigbee2mqtt.sh` |
| `zwave-js-ui` | sieć Z-Wave (stick USB, np. Aeotec) | `scripts/zwave-js-ui.sh` |
| `nodered` | automatyzacje Node-RED | `scripts/nodered.sh` |
| `homeassistant` | Home Assistant | `scripts/homeassistant.sh` |

**SMLIGHT SLZB-06Mg26U** (EFR32MG26, adapter Z2M `ember`) pracuje tylko jako **antena/koordynator po LAN/PoE** (TCP 6638).
Wszystkie dane sieci Zigbee trzyma Zigbee2MQTT na serwerze, więc SLZB można wymienić bez parowania urządzeń od nowa (patrz [Wymiana SLZB](#wymiana-slzb-awaria)).
Z-Wave obsługuje stick USB w kontenerze **Z-Wave JS UI**; Home Assistant łączy się z nim przez WebSocket.

```
SLZB-06Mg26U/
├── .env.example          # wzór konfiguracji (w gicie)
├── .env                  # Twoja konfiguracja + hasła (NIE w gicie)
├── install/
│   ├── 01-docker.sh      # Docker z repo docker.com + użytkownik w grupach docker/dialout
│   ├── 02-ssh-key.sh     # klucz SSH (plik / tekst / gh:login) + opcjonalnie wyłączenie haseł
│   └── 03-autostart.sh   # Docker przy starcie systemu + sprzątanie starych usług systemd/udev
└── scripts/
    ├── start-all.sh      # wszystkie kontenery po kolei
    ├── mosquitto.sh  zigbee2mqtt.sh  zwave-js-ui.sh  nodered.sh  homeassistant.sh
    ├── detect-zigbee.sh  # co zostanie wykryte jako koordynator Zigbee (nic nie uruchamia)
    ├── detect-zwave.sh   # co zostanie wykryte jako stick Z-Wave (nic nie uruchamia)
    ├── backup.sh  restore.sh  # kopia / przywracanie całej konfiguracji
    ├── status.sh  stop-all.sh [--rm]
    └── common.sh         # wspólne funkcje (nie uruchamiaj bezpośrednio)
```

## Przed instalacją – SLZB-06Mg26U

W panelu WWW SLZB (`http://IP-SLZB`):
1. **Mode → LAN** (Zigbee-to-Ethernet).
2. Firmware Zigbee: **Coordinator** (EmberZNet/EZSP) – **nie Router**, nie Thread/Matter.
   Wgrywasz go w panelu: **Settings and Tools → Firmware update → Zigbee** (typ: *Coordinator*).
3. Stały adres IP (najlepiej rezerwacja DHCP w routerze) – wpiszesz go w `.env` jako `ZIGBEE_HOST`.

### Koordynator czy router?

**Wybierz koordynator.** W tej konfiguracji SLZB jest „anteną” Zigbee2MQTT – Z2M przez nią tworzy i prowadzi sieć Zigbee.

| Firmware w SLZB | Kiedy | Z tą konfiguracją |
|---|---|---|
| **Coordinator** | SLZB jest jedynym/głównym radiem sieci, sterowany przez Z2M (albo ZHA) | **tak – to jest właściwy wybór** |
| Router | SLZB ma tylko *wzmacniać zasięg* sieci, którą prowadzi **inny** koordynator; Z2M się z nim nie łączy | nie – Z2M nie wystartuje |
| Thread / Matter (OpenThread RCP) | sieć Thread, nie Zigbee | nie |

W jednej sieci Zigbee jest dokładnie jeden koordynator. Drugi SLZB (albo dowolny inny router Zigbee) z firmware'em **Router**
możesz później dołożyć jako wzmacniacz zasięgu – paruje się go w Z2M jak zwykłe urządzenie.

## Instalacja krok po kroku

```bash
# na serwerze (Ubuntu Server 26.04 LTS)
git clone https://github.com/mchuc/home-assistant-on-wyse.git
cd home-assistant-on-wyse/SLZB-06Mg26U

# 1. klucz SSH - z Maca: scp ~/.ssh/id_ed25519.pub user@serwer:
./install/02-ssh-key.sh ~/id_ed25519.pub                    # albo: ./install/02-ssh-key.sh gh:mchuc
./install/02-ssh-key.sh ~/id_ed25519.pub --disable-password # dodatkowo wyłącza logowanie hasłem

# 2. Docker
./install/01-docker.sh
exit                       # wyloguj i zaloguj ponownie (grupa docker)

# 3. konfiguracja
cp .env.example .env && chmod 600 .env
nano .env                  # obowiązkowo: MQTT_PASSWORD; zalecane: ZIGBEE_HOST=<IP SLZB>

# 4. sprawdź, co jest widoczne
./scripts/detect-zigbee.sh # powinno pokazać tcp://<IP SLZB>:6638
./scripts/detect-zwave.sh  # powinno pokazać /dev/serial/by-id/usb-...Aeotec

# 5. uruchom - wszystko naraz...
./scripts/start-all.sh
#    ...albo każdy osobno, w tej kolejności (MQTT jako pierwszy):
./scripts/mosquitto.sh
./scripts/zigbee2mqtt.sh
./scripts/zwave-js-ui.sh
./scripts/nodered.sh
./scripts/homeassistant.sh

# 6. Docker przy starcie systemu (+ usunięcie starych usług autostartu, jeśli były)
./install/03-autostart.sh
```

Potem skonfiguruj Z-Wave JS UI i integracje w HA – [Pierwsze uruchomienie](#pierwsze-uruchomienie).

## Najważniejsze ustawienia `.env`

| Zmienna | Twoja wartość | Opis |
|---|---|---|
| `MQTT_USER` / `MQTT_PASSWORD` | własne | logowanie do brokera (HA, Z2M) |
| `ZIGBEE_PORT` | `auto` | albo na sztywno `tcp://192.168.1.50:6638` |
| `ZIGBEE_HOST` | IP SLZB | bez tego SLZB jest szukany przez mDNS |
| `ZIGBEE_ADAPTER` | `ember` | EFR32MG26 – nie zmieniaj |
| `ZIGBEE_CHANNEL` | `15` | tylko przy **tworzeniu** sieci; zmiana później = parowanie od nowa |
| `ZWAVE_PORT` | `auto` | Aeotec Z-Stick 7: na sztywno `/dev/serial/by-id/usb-Silicon_Labs_CP2102N_...`; bez Z-Wave: `off` |
| `ZWAVE_KEY_*` | puste | klucze sieci Z-Wave (32 znaki hex) – stick z istniejącą siecią: **stare** klucze; puste = bez zmian w UI |
| `NODERED_ADMIN_USER` / `NODERED_ADMIN_PASSWORD` | `admin` / puste | logowanie do edytora Node-RED; puste hasło = wygenerowane i zapisane w `.env` |
| `NODERED_TLS_CERT` / `NODERED_TLS_KEY` | puste | **ścieżki** do plików PEM z Twojego CA → Node-RED po HTTPS; puste = HTTP |

Pełny opis – komentarze w [.env.example](.env.example).

## Pierwsze uruchomienie

### Z-Wave JS UI – `http://IP:8091` → Settings
`zwave-js-ui.sh` ustawia to sam w `settings.json` (wystarczy uzupełnić `.env` i uruchomić skrypt):
1. **Z-Wave** → Serial Port `/dev/zwave` (pod tą nazwą stick jest widoczny w kontenerze) – gdy nie jest ustawiony.
2. Klucze S0/S2 (i Long Range) z `ZWAVE_KEY_*` w `.env` – przy każdym uruchomieniu.
   Jeśli stick ma już sieć z poprzedniej instalacji – wpisz **stare klucze**, inaczej urządzenia S0/S2 trzeba parować od nowa.
   Puste zmienne = skrypt nie rusza kluczy ustawionych w UI.
3. **Home Assistant** → **WS Server** (port `ZWAVE_WS_PORT`, domyślnie `3000`) – włączany, gdy nie był ustawiony.
4. **MQTT** → broker, login i hasło z `.env` (przy każdym uruchomieniu); tematy `zwave/#`, zapis `.../targetValue/set`.
   HA discovery w Z-Wave JS UI zostaje wyłączone – HA dostaje Z-Wave przez WS, MQTT służy do Node-RED.

### Home Assistant – `http://IP:8123` → Ustawienia → Urządzenia i usługi → Dodaj integrację
1. **MQTT** – broker `localhost`, port `1883`, login i hasło z `.env`. Urządzenia Zigbee pojawią się same (Z2M wysyła discovery).
2. **Z-Wave** – odznacz „Use the Z-Wave Supervisor add-on”, adres `ws://localhost:3000`.
3. **Node-RED** – integracja jest już wgrana przez `nodered.sh` (po pierwszym starcie zrestartuj HA: `docker restart homeassistant`).
   W Node-RED (`http://IP:1880` albo `https://IP:1880`, login z `.env`) doinstaluj paletę `node-red-contrib-home-assistant-websocket`.

## Node-RED: logowanie i HTTPS z własnym CA

Pełny poradnik (także Node-RED na innym serwerze przez `docker run` / `docker compose`): [docs/node-red-https.md](docs/node-red-https.md).
Gotowy przykład do skopiowania: [../node-red-https/](../node-red-https/).

`nodered.sh` generuje `/var/docker/node-red/data/settings.js` (nadpisywany przy każdym uruchomieniu – własne ustawienia
wpisz do `settings.local.js` obok; poprzedni, niezarządzany `settings.js` zostaje odłożony jako `settings.js.orig-DATA`).

### Logowanie do edytora (adminAuth)
- `NODERED_ADMIN_AUTH=true` (domyślnie), użytkownik `NODERED_ADMIN_USER` (domyślnie `admin`).
- `NODERED_ADMIN_PASSWORD` puste → skrypt generuje losowe hasło (24 znaki), **wpisuje je do `.env`** i pokazuje raz na ekranie.
  Kolejne uruchomienia używają tego samego hasła.
- Własne hasło: wpisz je w `.env` (bez spacji i bez `$` – `.env` czyta bash) i uruchom `./scripts/nodered.sh`.
- Do kontenera trafia tylko hash bcrypt (`data/.adminauth.json`, chmod 600), nie hasło.
- Logowanie chroni edytor i Admin API. Strony z węzłów `http in` / dashboard **nie** są nim objęte
  (do tego `httpNodeAuth` w `settings.local.js`).

### Certyfikat dla dostępu po IP – jaki CN / SAN
Przeglądarki (Chrome, Firefox, Safari) i Node.js **ignorują CN** – nazwa/IP jest sprawdzana tylko w **subjectAltName (SAN)**.

| Pole | Co wpisać | Uwagi |
|---|---|---|
| **SAN** | `IP:192.168.1.20` | **wpis typu IP**, nie `DNS:192.168.1.20` – wpis DNS z adresem IP nie przejdzie weryfikacji |
| SAN (opcjonalnie) | `DNS:nodered.lan`, `DNS:wyse.lan`, `IP:127.0.0.1` | każda inna nazwa/IP, pod którą otwierasz Node-RED |
| CN | dowolny, np. `192.168.1.20` albo `nodered` | tylko opis; zwyczajowo to samo IP |
| extendedKeyUsage | `serverAuth` | bez tego macOS/iOS odrzuci certyfikat |
| keyUsage | `digitalSignature, keyEncipherment` | |
| basicConstraints | `CA:FALSE` | |
| ważność | **≤ 825 dni** (bezpieczniej ≤ 397) | Apple odrzuca dłuższe – także z prywatnego CA |
| klucz | RSA ≥ 2048 albo EC P-256, **bez hasła** | Node-RED nie pyta o passphrase |

Warunki: serwer musi mieć **stały IP** (rezerwacja DHCP) – po zmianie IP certyfikat przestaje pasować.
Na komputerach/telefonach, z których otwierasz Node-RED, musi być zainstalowany i zaufany **root CA**.

Przykład (OpenSSL 3.x), gdy podpisujesz CSR w swoim CA:
```bash
IP=192.168.1.20
openssl req -new -newkey rsa:2048 -nodes -keyout nodered.key -out nodered.csr -subj "/CN=$IP"
cat > nodered.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:$IP,DNS:nodered.lan
EOF
# rozszerzenia trzeba podać przy PODPISIE (-extfile) - "openssl x509 -req" nie kopiuje ich z CSR
openssl x509 -req -in nodered.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 397 -sha256 \
  -extfile nodered.ext -out nodered.crt
openssl x509 -in nodered.crt -noout -ext subjectAltName -checkip $IP   # sprawdzenie
```

### Wdrożenie certyfikatu
`NODERED_TLS_CERT` / `NODERED_TLS_KEY` to **ścieżki do plików PEM**, nie treść certyfikatu:
```bash
mkdir -p certs && chmod 700 certs          # certs/ jest w .gitignore
# z komputera, na którym jest CA:  scp nodered.crt nodered.key user@serwer:~/home-assistant-on-wyse/SLZB-06Mg26U/certs/
chmod 644 certs/nodered.crt                # certyfikat jest publiczny
chmod 600 certs/nodered.key                # klucz tylko dla właściciela
# .env:
#   NODERED_TLS_CERT=certs/nodered.crt
#   NODERED_TLS_KEY=certs/nodered.key
#   NODERED_TLS_CHAIN=certs/intermediate.crt   # tylko jeśli podpisuje pośredni CA (nie wpisuj root CA)
./scripts/nodered.sh
```

Uprawnienia:

| Plik | Uprawnienia | Właściciel |
|---|---|---|
| źródłowy `nodered.crt` | `644` | Twój użytkownik (albo root) |
| źródłowy `nodered.key` | `600` | Twój użytkownik (albo root, np. `/etc/ssl/private` – skrypt czyta przez `sudo`) |
| `data/certs/` (kopia robi skrypt) | `700` | `1000:1000` (użytkownik `node-red` w kontenerze) |
| `data/certs/cert.pem` | `644` | `1000:1000` |
| `data/certs/key.pem` | `600` | `1000:1000` |

Nie musisz ustawiać właściciela `1000` sam – skrypt kopiuje pliki do `data/certs/` z właściwymi uprawnieniami
(dzięki temu cert i klucz są też w `backup.sh`).

Przed startem skrypt sprawdza: czy klucz pasuje do certyfikatu, czy klucz nie ma hasła, datę ważności (ostrzeżenie 30 dni przed),
czy IP serwera (albo `NODERED_TLS_HOST`) jest w SAN i czy jest `serverAuth`.
Odnowienie certyfikatu: podmień pliki i uruchom `./scripts/nodered.sh` (bez restartu Node-RED i tak wczyta nowy cert w ciągu 12 h).
Powrót do HTTP: wyczyść `NODERED_TLS_CERT` i `NODERED_TLS_KEY` i uruchom skrypt.

Integracji HA ↔ Node-RED HTTPS nie przeszkadza – to Node-RED łączy się z HA (`node-red-contrib-home-assistant-websocket`), nie odwrotnie.

### Zigbee2MQTT – `http://IP:8080`
Parowanie urządzeń: **Permit join (All)**. Lista urządzeń i ich nazwy są zapisywane w `/var/docker/z2m`.

## Porty

| Usługa | Adres |
|---|---|
| Home Assistant | `http://IP:8123` |
| Zigbee2MQTT | `http://IP:8080` |
| Z-Wave JS UI | `http://IP:8091` (WS dla HA: `ws://IP:3000`) |
| Node-RED | `http://IP:1880` albo `https://IP:1880` (gdy ustawiony certyfikat), login z `.env` |
| MQTT | `IP:1883` (user/hasło z `.env`) |
| SLZB-06Mg26U | `http://IP-SLZB` (panel), TCP `6638` (Zigbee) |

Wszystkie kontenery działają w `--net host`.

## Autostart i restart

Każdy kontener działa z `--restart unless-stopped`:
- działa, dopóki go ręcznie nie zatrzymasz (`docker stop zigbee2mqtt` albo `./scripts/stop-all.sh`),
- po restarcie systemu wstaje sam (ręcznie zatrzymany – zostaje zatrzymany),
- po awarii Docker go restartuje.

Stick Z-Wave jest przekazany ścieżką `/dev/serial/by-id/...` – Docker rozwiązuje ją przy każdym starcie, więc inny `/dev/ttyACMx` po restarcie nie przeszkadza.
Stick musi być podłączony, gdy kontener startuje. Po przełożeniu go do innego portu uruchom ponownie `./scripts/zwave-js-ui.sh`.

## Codzienna obsługa

```bash
./scripts/status.sh                 # stan kontenerów i adresy
docker logs -f zigbee2mqtt          # logi (zwave-js-ui, homeassistant, nodered, mosquitto)
./scripts/zigbee2mqtt.sh            # restart/aktualizacja jednego kontenera (pobiera nowy obraz)
./scripts/start-all.sh              # aktualizacja wszystkiego
./scripts/start-all.sh --no-pull    # odtworzenie kontenerów bez pobierania obrazów
./scripts/stop-all.sh               # zatrzymanie wszystkiego (dane zostają)
```

Każdy skrypt startowy można uruchamiać wielokrotnie – usuwa i tworzy od nowa tylko swój kontener, dane w `/var/docker` zostają.
Przed większą aktualizacją zrób kopię: `./scripts/backup.sh`.

## Dane i kopia zapasowa

Dane: `/var/docker/{z2m,zwave-js-ui,mosquitto,node-red,home-assistant}` (zmienna `DATA_DIR`).

| Gdzie | Co jest ważne |
|---|---|
| `z2m/configuration.yaml` | klucz sieci Zigbee, PAN ID, kanał |
| `z2m/database.db` | sparowane urządzenia Zigbee |
| `z2m/coordinator_backup.json` | kopia stanu koordynatora (Z2M zapisuje ją sam) |
| `zwave-js-ui/` | klucze S0/S2 i ustawienia Z-Wave (sama sieć Z-Wave jest zapisana w sticku) |
| `home-assistant/config/` | cała konfiguracja HA |

```bash
./scripts/backup.sh                               # -> ~/ha-backup/ha-RRRRMMDD-GGMMSS.tar.gz (wszystko powyżej + .env)
./scripts/backup.sh /mnt/usb                      # do innego katalogu
./scripts/restore.sh ~/ha-backup/ha-....tar.gz    # przywrócenie (np. nowy serwer), potem:
./scripts/start-all.sh --no-pull
```
Na czas kopii kontenery są zatrzymywane (kilka sekund). Kopię trzymaj poza serwerem – są w niej klucze sieci i hasła.

## Wymiana SLZB (awaria)

1. Nowy SLZB: firmware Zigbee **coordinator**, tryb **LAN**, ten sam stały IP (albo zmień `ZIGBEE_HOST` w `.env`).
2. `./scripts/zigbee2mqtt.sh` – Z2M wykryje pusty koordynator i odtworzy na nim sieć z `coordinator_backup.json`
   (ten sam klucz sieci i PAN ID). Urządzeń nie trzeba parować od nowa.
3. Zostań przy `ZIGBEE_ADAPTER=ember` (chip Silicon Labs) – przy zmianie rodziny chipu (np. TI `zstack`) odtworzenie z kopii może się nie udać.
   Urządzenia na bateriach mogą potrzebować chwili (albo wybudzenia), żeby znów się zgłosić.

Wymiana sticka Z-Wave: sieć Z-Wave jest zapisana w samym sticku – nowy stick wymaga ponownego parowania
(albo przeniesienia NVM: Z-Wave JS UI → Control Panel → Advanced actions → NVM Management, tylko między zgodnymi stickami).

## Gdy coś nie działa

| Objaw | Sprawdź |
|---|---|
| Z2M nie startuje | `./scripts/detect-zigbee.sh`; ping na IP SLZB; w panelu SLZB tryb **LAN**; `docker logs zigbee2mqtt` |
| Z-Wave JS UI nie startuje | `./scripts/detect-zwave.sh`; `ls -l /dev/serial/by-id/`; przy Z-Stick 7 ustaw `ZWAVE_PORT` na sztywno |
| Aeotec Z-Stick **Gen5** niewidoczny | stary Gen5 (nie Gen5+) nie lubi USB 3.0 – podłącz do portu USB 2.0 lub przez hub USB 2.0 |
| HA nie widzi urządzeń Zigbee | integracja MQTT w HA, login/hasło z `.env`; `docker logs mosquitto` |
| HA nie łączy się z Z-Wave | WS Server włączony w Z-Wave JS UI (port 3000) |

## Wykrywanie – szczegóły

**Zigbee** (`ZIGBEE_PORT=auto`), po kolei:
1. USB z nazwą `SMLIGHT`/`SLZB` w `/dev/serial/by-id/` (gdyby SLZB był podłączony kablem USB – wtedy w panelu tryb **USB**).
2. LAN/PoE: `ZIGBEE_HOST` z `.env`, a gdy pusty – mDNS `_slzb-06._tcp` (avahi); potem test portu 6638.
3. Ogólny mostek USB-UART (CH34x/CP210x) – tylko gdy nic wyżej. Stick Z-Wave jest zawsze pomijany.
4. Skrypt czeka `ZIGBEE_WAIT_SECONDS`. Bez koordynatora `start-all.sh` uruchamia resztę i pokazuje ostrzeżenie.

**Z-Wave** (`ZWAVE_PORT=auto`): Aeotec Z-Stick Gen5/Gen5+ (`usb-0658_0200-...`), Zooz i nazwy z „Z-Wave”.
Sticki z ogólną nazwą `CP2102N` (Aeotec Z-Stick 7, Zooz 700) trzeba wpisać na sztywno – `detect-zwave.sh` podpowie linię do `.env`.
