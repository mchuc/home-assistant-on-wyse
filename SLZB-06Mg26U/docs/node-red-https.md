# Node-RED w Dockerze: HTTPS z własnym CA + logowanie do edytora

Poradnik krok po kroku: jak uruchomić Node-RED w kontenerze Docker, wystawiony **po HTTPS** z certyfikatem
z Twojego CA i z **hasłem do edytora**. Dostęp przez **adres IP** (bez DNS).

Dwie drogi:
- **A. Skryptem z tego repozytorium** (`scripts/nodered.sh`) – skrypt sam przygotuje `settings.js`, hasło i certyfikaty.
- **B. Na dowolnym serwerze z Dockerem** – `docker run` albo `docker compose`.
  Gotowe pliki są w katalogu **[node-red-https/](../../node-red-https/)**: `compose.yaml`, `docker-run.sh`
  oraz `prepare.sh`, który robi kroki B1–B5 automatycznie. Poniżej te same kroki opisane ręcznie, żeby było widać, co się dzieje.

Kroki 1–3 są wspólne dla obu dróg.

---

## 1. Certyfikat – co musi zawierać

Przeglądarki i Node.js **nie patrzą na CN**. Adres sprawdzany jest tylko w polu **subjectAltName (SAN)**.

| Pole | Wartość | Uwagi |
|---|---|---|
| **SAN** | `IP:192.168.1.20` | **wpis typu IP** – wpis `DNS:192.168.1.20` nie zadziała |
| SAN (opcjonalnie) | `IP:10.0.0.5`, `DNS:nodered.lan` | każdy inny adres/nazwa, pod którą otwierasz Node-RED |
| CN | dowolny, zwykle to samo IP | tylko opis |
| extendedKeyUsage | `serverAuth` | bez tego macOS/iOS odrzucą certyfikat |
| keyUsage | `digitalSignature, keyEncipherment` | |
| basicConstraints | `CA:FALSE` | |
| ważność | **maks. 825 dni**, najlepiej 397 | Apple (macOS, iOS) odrzuca dłuższe – także z prywatnego CA |
| klucz | RSA 2048/4096 albo EC P-256, **bez hasła** | Node-RED nie zapyta o passphrase |

Serwer musi mieć **stały adres IP** (rezerwacja DHCP w routerze). Po zmianie IP certyfikat przestaje pasować.

### Wystawienie certyfikatu (OpenSSL 3.x)

Na maszynie, na której trzymasz CA:

```bash
IP=192.168.1.20

# klucz + CSR
openssl req -new -newkey rsa:2048 -nodes -keyout nodered.key -out nodered.csr -subj "/CN=$IP"

# rozszerzenia
cat > nodered.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:$IP
EOF

# podpis: ca.crt / ca.key = Twój CA (root albo pośredni)
# rozszerzenia podajesz przy PODPISIE (-extfile) - "openssl x509 -req" nie kopiuje ich z CSR
openssl x509 -req -in nodered.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -days 397 -sha256 -extfile nodered.ext -out nodered.crt
```

Sprawdzenie:
```bash
openssl x509 -in nodered.crt -noout -subject -issuer -enddate -ext subjectAltName,extendedKeyUsage
openssl x509 -in nodered.crt -noout -checkip 192.168.1.20      # "does match certificate"
```

### Certyfikat z pośredniego CA

Jeśli `nodered.crt` podpisał **pośredni** CA (pole `issuer` to nie Twój root), serwer musi wysyłać
**pełny łańcuch**: certyfikat serwera, a za nim certyfikat pośredniego CA. **Root CA nie dokładaj.**
- droga A: podaj plik pośredniego CA w `NODERED_TLS_CHAIN`, skrypt złoży łańcuch sam;
- droga B: złóż łańcuch sam – patrz [krok B2](#b2-certyfikaty).

---

## 2. Root CA na urządzeniach, z których otwierasz Node-RED

Przeglądarka ufa certyfikatowi tylko wtedy, gdy zna Twój **root CA**. Zainstaluj go raz na każdym urządzeniu
(tylko `ca.crt` – **nigdy** `ca.key`):

| System | Jak |
|---|---|
| Windows | dwuklik `ca.crt` → Zainstaluj certyfikat → Komputer lokalny → „Zaufane główne urzędy certyfikacji” |
| macOS | dwuklik `ca.crt` → Pęk kluczy „System” → dwuklik na certyfikacie → Zaufaj → „Zawsze ufaj” |
| iOS / iPadOS | wyślij `ca.crt` (AirDrop/mail) → Ustawienia → Pobrany profil → Zainstaluj, potem **Ogólne → To urządzenie → Ustawienia zaufania certyfikatów** → włącz |
| Android | Ustawienia → Bezpieczeństwo → Szyfrowanie i dane logowania → Zainstaluj certyfikat → Certyfikat CA |
| Linux (Ubuntu/Debian) | `sudo cp ca.crt /usr/local/share/ca-certificates/moje-ca.crt && sudo update-ca-certificates` |
| Firefox (każdy system) | Ustawienia → Prywatność i bezpieczeństwo → Certyfikaty → Wyświetl certyfikaty → Organy certyfikacji → Importuj (zaznacz „witryny”) |

---

## 3. Wgranie certyfikatu na serwer

Certyfikat i klucz to **pliki PEM**. Kopiujesz je na serwer, nie wklejasz ich treści do konfiguracji.

```bash
# z komputera z CA
scp nodered.crt nodered.key user@192.168.1.20:/tmp/
# (+ intermediate.crt, jeśli podpisywał pośredni CA)
```

Na serwerze:
```bash
mkdir -p ~/app/certs                 # droga A: katalog certs/ obok .env (jest w .gitignore)
mv /tmp/nodered.crt /tmp/nodered.key ~/app/certs/
chmod 700 ~/app/certs                # KATALOG: 700 (bez "x" nie da się wejść do środka)
chmod 644 ~/app/certs/nodered.crt    # certyfikat jest publiczny
chmod 600 ~/app/certs/nodered.key    # klucz tylko dla właściciela
```

Pliki skopiowane z Windows mogą mieć końce linii CRLF. Skrypt z drogi A radzi sobie z tym sam.
Przy drodze B usuń je ręcznie:
```bash
sed -i 's/\r$//' ~/app/certs/*.crt ~/app/certs/*.key
```

---

## Droga A – skryptem `nodered.sh`

1. W `.env` (katalog `SLZB-06Mg26U/` albo `~/app/`, tam gdzie masz skrypty):
   ```bash
   NODERED_PORT=1880
   NODERED_ADMIN_AUTH=true
   NODERED_ADMIN_USER=admin
   NODERED_ADMIN_PASSWORD=            # puste = skrypt wygeneruje hasło i wpisze je tutaj
   NODERED_TLS_CERT=certs/nodered.crt # ścieżka względna od katalogu z .env albo bezwzględna
   NODERED_TLS_KEY=certs/nodered.key
   NODERED_TLS_CHAIN=                 # certs/intermediate.crt - tylko przy pośrednim CA
   NODERED_TLS_HOST=                  # puste = IP serwera; sprawdzane z SAN certyfikatu
   ```
2. Uruchom:
   ```bash
   ./scripts/nodered.sh
   ```
3. Skrypt po kolei:
   - sprawdza certyfikat: klucz pasuje do certyfikatu, klucz nie ma hasła, data ważności, IP jest w SAN, jest `serverAuth`;
   - przepisuje certyfikat (i łańcuch) do czystego PEM w `/var/docker/node-red/data/certs/` z właścicielem `1000:1000`;
   - generuje hasło (gdy puste), zapisuje do kontenera tylko jego hash bcrypt;
   - generuje `settings.js`;
   - **przed startem kontenera** sprawdza, czy Node-RED wczyta `settings.js` i certyfikat (jeśli nie – pokazuje błąd i nie startuje kontenera);
   - uruchamia kontener i wypisuje adres, użytkownika i (nowe) hasło.
4. Otwórz `https://192.168.1.20:1880` i zaloguj się.

Własne ustawienia Node-RED (np. `httpNodeAuth`, `functionTimeout`) wpisz do `/var/docker/node-red/data/settings.local.js`.
Plik `settings.js` jest nadpisywany przy każdym uruchomieniu skryptu.

Zmiana hasła: wpisz nowe w `NODERED_ADMIN_PASSWORD` i uruchom `./scripts/nodered.sh` ponownie.

---

## Droga B – ręcznie (dowolny serwer z Dockerem)

> Szybciej: skopiuj katalog [node-red-https/](../../node-red-https/), uzupełnij `.env` i uruchom
> `./prepare.sh && docker compose up -d` (albo `./docker-run.sh`). Szczegóły w jego README.

### B1. Katalog danych

Obraz `nodered/node-red` działa jako użytkownik **UID 1000** – katalog danych musi do niego należeć.

```bash
sudo mkdir -p /var/docker/node-red/data/certs
```

### B2. Certyfikaty

```bash
D=/var/docker/node-red/data

# certyfikat serwera (+ pośredni CA, jeśli jest) -> jeden plik; openssl x509 daje czysty PEM
openssl x509 -in ~/app/certs/nodered.crt | sudo tee $D/certs/cert.pem >/dev/null
# tylko przy pośrednim CA:
# openssl x509 -in ~/app/certs/intermediate.crt | sudo tee -a $D/certs/cert.pem >/dev/null

# klucz (openssl pkey: czysty PEM; błąd = klucz ma hasło albo jest uszkodzony)
openssl pkey -in ~/app/certs/nodered.key | sudo tee $D/certs/key.pem >/dev/null

sudo chown -R 1000:1000 /var/docker/node-red
sudo chmod 700 $D/certs
sudo chmod 644 $D/certs/cert.pem
sudo chmod 600 $D/certs/key.pem
```

Nie łącz plików samym `cat nodered.crt intermediate.crt`. Jeśli pierwszy plik nie kończy się znakiem nowej linii,
powstanie linia `-----END CERTIFICATE----------BEGIN CERTIFICATE-----`, a Node-RED padnie z błędem
`bad base64 decode`. Każdy certyfikat przepuszczony przez `openssl x509` jest poprawnie zakończony.

### B3. Hash hasła do edytora

Node-RED przechowuje hasło jako hash **bcrypt**. Policz go narzędziem z obrazu Node-RED
(hasło idzie przez stdin, nie zostaje w historii powłoki):

```bash
read -rsp "Hasło do edytora: " PW; echo
printf '%s' "$PW" | docker run --rm -i --entrypoint node -w /usr/src/node-red nodered/node-red:latest \
  -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(require("bcryptjs").hashSync(s,8)))'
unset PW
```

Wynik wygląda tak: `$2b$08$...` (60 znaków). Skopiuj go do `settings.js`.

Losowe hasło możesz wygenerować tak: `openssl rand -base64 18`.

### B4. `settings.js`

Zapisz jako `/var/docker/node-red/data/settings.js` (wstaw swój hash):

```js
const fs = require('fs');

module.exports = {
  flowFile: 'flows.json',
  uiPort: 1880,

  // HTTPS - funkcja + httpsRefreshInterval: certyfikat jest czytany ponownie co 12 h,
  // więc po odnowieniu wystarczy podmienić pliki (restart nie jest konieczny)
  https: () => ({
    key:  fs.readFileSync('/data/certs/key.pem'),
    cert: fs.readFileSync('/data/certs/cert.pem'),
  }),
  httpsRefreshInterval: 12,
  requireHttps: true,

  // logowanie do edytora i Admin API
  adminAuth: {
    type: 'credentials',
    users: [{
      username: 'admin',
      password: '$2b$08$WSTAW_TUTAJ_SWOJ_HASH................................',
      permissions: '*',
    }],
  },

  editorTheme: { projects: { enabled: false } },
  functionExternalModules: true,
};
```

```bash
sudo chown 1000:1000 /var/docker/node-red/data/settings.js
sudo chmod 644 /var/docker/node-red/data/settings.js
```

Jeśli Node-RED (UID 1000) nie może odczytać `settings.js`, kończy pracę z kodem 0.
Kontener wpada wtedy w pętlę `Restarting (0)`. Stąd `chown`/`chmod` powyżej.

### B5. Test przed startem

Sprawdź, czy Node-RED wczyta konfigurację i certyfikat jako UID 1000. Powinno wypisać `ok`:

```bash
docker run --rm --user 1000:1000 --entrypoint node -v /var/docker/node-red/data:/data nodered/node-red:latest -e '
  const s = require("/data/settings.js");
  require("tls").createSecureContext(s.https());
  console.log("ok");'
```

### B6. Start – `docker run`

```bash
docker run -d \
  --name nodered \
  --restart unless-stopped \
  -p 1880:1880 \
  -e TZ=Europe/Warsaw \
  -v /var/docker/node-red/data:/data \
  nodered/node-red:latest
```

Z `--net host` zamiast `-p 1880:1880` Node-RED widzi sieć hosta (np. `localhost:1883` = Mosquitto na tym samym serwerze).
Tak działa skrypt z drogi A.

### B7. Start – albo `docker compose`

`compose.yaml`:
```yaml
services:
  nodered:
    image: nodered/node-red:latest
    container_name: nodered
    restart: unless-stopped
    ports:
      - "1880:1880"
    environment:
      - TZ=Europe/Warsaw
    volumes:
      - /var/docker/node-red/data:/data
```
```bash
docker compose up -d
```

Hash hasła trzymaj w `settings.js`, nie w `compose.yaml`. W pliku compose znak `$` jest interpretowany i hash by się zepsuł.

---

## 4. Sprawdzenie

```bash
docker ps --filter name=nodered                 # STATUS: "Up ...", nie "Restarting"
docker logs nodered --tail 20                   # "Server now running at https://127.0.0.1:1880/"

# z komputera z root CA (ca.crt):
curl --cacert ca.crt -o /dev/null -w '%{http_code}\n' https://192.168.1.20:1880/        # 200
curl --cacert ca.crt -o /dev/null -w '%{http_code}\n' https://192.168.1.20:1880/flows   # 401 = logowanie działa
echo | openssl s_client -connect 192.168.1.20:1880 -CAfile ca.crt 2>/dev/null | grep 'Verify return code'
#   Verify return code: 0 (ok)
```

W przeglądarce: `https://192.168.1.20:1880` → kłódka bez ostrzeżeń → ekran logowania.

`Encrypted credentials not found` w logach przy pierwszym starcie to normalny komunikat: nie ma jeszcze zapisanych flow.

---

## 5. Odnowienie certyfikatu

- **Droga A:** podmień pliki w `certs/` i uruchom `./scripts/nodered.sh`.
- **Droga B:** powtórz [B2](#b2-certyfikaty). Node-RED sam wczyta nowy certyfikat w ciągu 12 h.
  Żeby od razu: `docker restart nodered`.

Datę ważności sprawdzisz tak: `openssl x509 -in /var/docker/node-red/data/certs/cert.pem -noout -enddate`.

---

## 6. Gdy coś nie działa

| Objaw | Przyczyna | Co zrobić |
|---|---|---|
| `Restarting (0)` w `docker ps` | Node-RED nie wczytał `settings.js` | `docker logs nodered --tail 30`; uprawnienia `settings.js` (B4); test z B5 |
| `PEM routines::bad base64 decode` | uszkodzony `cert.pem` (sklejone pliki, CRLF, śmieci w pliku) | odtwórz `cert.pem` przez `openssl x509` (B2) |
| `PEM routines::no start line` | w pliku nie ma PEM (np. format DER) | `openssl x509 -inform DER -in plik.cer -out plik.pem` |
| `bad decrypt` / pytanie o hasło | klucz zaszyfrowany | `openssl pkey -in nodered.key -out nodered-nopass.key` |
| `key values mismatch` | klucz nie pasuje do certyfikatu | porównaj: `openssl x509 -in c.crt -noout -pubkey` i `openssl pkey -in k.key -pubout` |
| `EACCES` w logach | UID 1000 nie może czytać plików | `sudo chown -R 1000:1000 /var/docker/node-red` |
| `EADDRINUSE` | port 1880 zajęty | `sudo ss -ltnp 'sport = :1880'`; zmień port |
| „Brak certyfikatu”, choć plik jest (droga A) | ukryty znak w ścieżce w `.env` (`\r`, spacja) | `grep -n NODERED_TLS .env \| cat -A` – `^M` na końcu = CRLF |
| `NET::ERR_CERT_COMMON_NAME_INVALID` | IP nie ma w SAN albo jest jako `DNS:` | wystaw cert z `subjectAltName=IP:...` (krok 1) |
| `NET::ERR_CERT_AUTHORITY_INVALID` | urządzenie nie zna root CA albo brak pośredniego CA w łańcuchu | krok 2; `NODERED_TLS_CHAIN` / B2 |
| działa w Firefoksie, nie na Macu/iPhonie | cert ważny > 825 dni albo brak `serverAuth` | wystaw nowy z `-days 397` i `extendedKeyUsage=serverAuth` |
| logowanie: „Login failed” | hash nie z tego hasła albo zepsuty `$` | policz hash ponownie (B3), trzymaj go w `settings.js` |
| `http://...` nie odpowiada | to poprawne – Node-RED słucha tylko HTTPS | używaj `https://` |

---

## Bezpieczeństwo – na koniec

- `ca.key` nigdy nie trafia na serwer z Node-RED ani na urządzenia klienckie.
- `nodered.key`, `.env` i kopie z `backup.sh` zawierają sekrety – trzymaj je poza gitem (`certs/` i `.env` są w `.gitignore`).
- `adminAuth` chroni **edytor i Admin API**. Strony z węzłów `http in` / dashboardu są osobno.
  Do nich służy `httpNodeAuth` (droga A: w `settings.local.js`).
- Node-RED nie powinien być wystawiony do internetu bezpośrednio. Z zewnątrz łącz się przez VPN (np. WireGuard).
