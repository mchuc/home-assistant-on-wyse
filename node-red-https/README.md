# Node-RED w Dockerze: HTTPS (certyfikat z własnego CA) + logowanie do edytora

Gotowy przykład, niezależny od reszty repozytorium. Skopiuj ten katalog na dowolny serwer z Dockerem.
Pełny poradnik (jaki CN/SAN, root CA na urządzeniach, rozwiązywanie problemów):
[SLZB-06Mg26U/docs/node-red-https.md](../SLZB-06Mg26U/docs/node-red-https.md).

```
node-red-https/
├── .env.example    # wzór konfiguracji -> skopiuj do .env
├── certs/          # tu wgrywasz nodered.crt / nodered.key (+ pośredni CA) - w .gitignore
├── settings.js     # szablon settings.js Node-RED (HTTPS + adminAuth)
├── prepare.sh      # przygotowuje data/: settings.js, hash hasła, certyfikaty, test
├── compose.yaml    # start przez docker compose
├── docker-run.sh   # start przez docker run (sam woła prepare.sh)
└── lib.sh          # wspólne funkcje
```

## Szybki start

```bash
# 1. katalog na serwer
scp -r node-red-https user@192.168.1.20:~/
ssh user@192.168.1.20
cd ~/node-red-https

# 2. certyfikat z Twojego CA (SAN musi mieć IP:192.168.1.20 - patrz poradnik)
#    z komputera z CA:  scp nodered.crt nodered.key user@192.168.1.20:~/node-red-https/certs/
chmod 700 certs; chmod 644 certs/nodered.crt; chmod 600 certs/nodered.key

# 3. konfiguracja
cp .env.example .env && chmod 600 .env
nano .env        # NR_TLS_CERT / NR_TLS_KEY (ścieżki), NR_TLS_CHAIN przy pośrednim CA, hasło puste = wygeneruje

# 4a. docker compose
./prepare.sh
docker compose up -d

# 4b. ...albo docker run (prepare.sh uruchamia się sam)
./docker-run.sh
```

Otwórz `https://192.168.1.20:1880` i zaloguj się użytkownikiem i hasłem z `.env`.
`prepare.sh` wypisuje wygenerowane hasło raz i zapisuje je w `.env`.

## Co robi `prepare.sh`

1. Kopiuje `settings.js` do `data/`.
2. Liczy hash bcrypt hasła (narzędziem z obrazu Node-RED) → `data/.adminauth.json`.
   Hasło w jawnej postaci zostaje tylko w `.env`.
3. Certyfikat (+ łańcuch) i klucz przepisuje przez `openssl` do czystego PEM → `data/certs/cert.pem`, `key.pem`.
   Naprawia CRLF, sklejone pliki i tekst wokół certyfikatu, przyjmuje też DER.
   Sprawdza, czy klucz pasuje do certyfikatu, czy klucz nie ma hasła, datę ważności i wpis IP w SAN.
4. Na Linuksie ustawia właściciela `data/` na UID 1000 (użytkownik `node-red` w obrazie). Używa do tego `sudo`.
5. Sprawdza, czy Node-RED wczyta `settings.js` i certyfikat. Jeśli nie, pokazuje błąd i kończy pracę,
   zamiast zostawić kontener w pętli restartów.

## Zmiana hasła / odnowienie certyfikatu

```bash
nano .env                  # nowe NR_ADMIN_PASSWORD (bez spacji i $) albo puste = wygeneruj
# albo podmień pliki w certs/
./prepare.sh
docker compose restart     # albo: ./docker-run.sh
```

Nowy certyfikat Node-RED wczyta też sam, w ciągu 12 h, bez restartu.

## Uwagi

- `NR_TLS_CERT` / `NR_TLS_KEY` to **ścieżki** do plików, nie treść certyfikatu.
- Puste `NR_TLS_CERT` i `NR_TLS_KEY` = Node-RED po zwykłym HTTP, logowanie nadal działa.
- Własne ustawienia Node-RED wpisz do `data/settings.local.js`. `settings.js` jest nadpisywany przez `prepare.sh`.
- Kopia zapasowa = katalog `data/` + `.env`. Są w nich klucz prywatny i hasło, więc trzymaj kopię w bezpiecznym miejscu.
- Sieć hosta (np. Node-RED ma widzieć `localhost:1883`): w `compose.yaml` zamień `ports:` na `network_mode: host`,
  a w `docker-run.sh` zamień `-p` na `--net host`. Port jest wtedy zawsze 1880.
