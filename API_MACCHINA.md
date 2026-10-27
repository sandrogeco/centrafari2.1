# API per le macchine

Sequenza completa per una macchina che deve autenticarsi, controllare se le è stato assegnato un aggiornamento e scaricarne i file.

## Sequenza tipica

```
1. POST /auth_machine        → refresh_token   (validità ~30 giorni)
2. POST /freshen_token       → access_token    (validità ~6 ore)
3. GET  /check → metadati aggiornamento
4. GET  /download?file=script.sh   → contenuto file
5. GET  /download?file=archivio.zip → contenuto file (se presente)
```

Quando l'access token scade (HTTP 401 o timer locale): tornare al passo 2.
Quando anche il refresh token scade (~30 giorni): tornare al passo 1.

---

## 1. Login — `POST /auth_machine`

Scambia username/password con un **refresh token**.

**Richiesta**

- Method: `POST`
- Content-Type: `application/x-www-form-urlencoded`
- Body:
  - `username` — seriale della macchina
  - `password` — password della macchina

**Esempio**

```
POST /auth_machine HTTP/1.1
Content-Type: application/x-www-form-urlencoded

username=MAC001&password=segreta
```

```bash
curl -X POST https://server/auth_machine \
     -d "username=MAC001" \
     -d "password=segreta"
```

**Risposta**

- `200 OK` — il body contiene il refresh token come stringa (JWT).
- `400 Bad Request` — username o password mancanti / form malformato.
- `401 Unauthorized` — credenziali non valide.
- `500 Internal Server Error` — errore lato server.

```
eyJhbGciOiJIUzI1NiIs...
```

> Salvare il refresh token in modo persistente sulla macchina (filesystem locale, NVRAM, ecc.). Sopravvive ai riavvii.

---

## 2. Ottenere un access token — `POST /freshen_token`

Scambia il refresh token con un **access token**.

**Richiesta**

- Method: `POST`
- Body: il refresh token come testo grezzo (no JSON, no form).

**Esempio**

```
POST /freshen_token HTTP/1.1

eyJhbGciOiJIUzI1NiIs...
```

```bash
curl -X POST https://server/freshen_token \
     --data "$REFRESH_TOKEN"
```

**Risposta**

- `200 OK` — body contiene l'access token come stringa.
- `400 Bad Request` — body mancante.
- `401 Unauthorized` — refresh token non valido o scaduto. Bisogna rifare il login (passo 1).

```
eyJhbGciOiJIUzI1NiIs...
```

> L'access token è valido ~6 ore. Tenerlo solo in RAM. Quando scade, ripetere questa chiamata; non serve rifare il login fino a che il refresh resta valido.

---

## 3. Controllo aggiornamento — `GET /check`

Verifica se per questa macchina è stato impostato un aggiornamento. Il seriale viene letto dal token, non va passato.

**Richiesta**

- Method: `GET`
- Header: `Authorization: Bearer <access_token>`

**Esempio**

```
GET /check HTTP/1.1
Authorization: Bearer eyJhbGciOi...
```

```bash
curl -H "Authorization: Bearer $ACCESS_TOKEN" \
     https://server/check
```

**Risposta — JSON (default)**

`200 OK`, `Content-Type: application/json`

Aggiornamento presente:

```json
{
  "presente": true,
  "vers": "v1.0.0",
  "script": "script.sh",
  "script_md5": "d41d8cd98f00b204e9800998ecf8427e",
  "archive": "archivio.zip",
  "archive_md5": "9e107d9d372bb6826bd81d3542a419d6",
  "msg": "Aggiornamento di sicurezza"
}
```

- `archive` e `archive_md5` sono entrambi `null` se l'aggiornamento non ha un archivio.
- `msg` può essere assente se non è stato configurato.
- Gli hash MD5 servono per verificare l'integrità dei file scaricati.

Aggiornamento non presente:

```json
{"presente": false}
```

**Risposta — formato testuale (per dispositivi che non parsano JSON)**

Aggiungere i query param:

- `format=txt` (obbligatorio per attivare la modalità)
- `fields=<lista,separata,virgole>` (obbligatorio) — campi tra `presente`, `vers`, `msg`, `script`, `script_md5`, `archive`, `archive_md5`
- `sep=<sep>` (opzionale, default `,`) — separatore tra valori
- `delim=<delim>` (opzionale, default vuoto) — stringa messa prima e dopo l'output

Esempio:

```
GET /check?format=txt&sep=,&delim=***&fields=presente,vers,script,archive
Authorization: Bearer eyJhbGciOi...
```

Risposta `200 OK`, `Content-Type: text/plain`:

```
***True,v1.0.0,script.sh,archivio.zip***
```

- Booleani: `True` / `False`.
- Campi vuoti (es. `archive` quando manca): stringa vuota tra i separatori.

**Errori**

- `401 Unauthorized` — token mancante, non valido, scaduto, o non di tipo `machine`.
- `400 Bad Request` — solo per `format=txt`: parametri `fields` mancante o nome campo non valido.
- `500 Internal Server Error`.

---

## 4. Download di un file — `GET /download`

Scarica un file dell'aggiornamento attualmente assegnato alla macchina.

**Richiesta**

- Method: `GET`
- Header: `Authorization: Bearer <access_token>`
- Query:
  - `file` — nome del file da scaricare (es. `script.sh`, `archivio.zip`). I nomi corretti sono quelli ritornati da `/check` nei campi `script` e `archive`.

> L'id dell'aggiornamento NON va passato dalle macchine: viene determinato lato server dall'assegnazione corrente. Questo significa che una macchina può scaricare solo i file dell'aggiornamento che gli è stato assegnato, niente altro.

**Esempio**

```
GET /download?file=script.sh HTTP/1.1
Authorization: Bearer eyJhbGciOi...
```

```bash
curl -H "Authorization: Bearer $ACCESS_TOKEN" \
     -o script.sh \
     "https://server/download?file=script.sh"
```

**Risposta**

- `200 OK`
  - Header: `Content-Disposition: attachment; filename="script.sh"`
  - Body: il contenuto binario del file.
  - Supporta `Range` (download parziale) e `If-Modified-Since`.
- `400 Bad Request`
  - `file` mancante.
  - File non esiste sul server.
- `401 Unauthorized`
  - Token mancante / non valido / scaduto.
  - Nessun aggiornamento assegnato a questa macchina.
- `500 Internal Server Error`.

---

## Strategia di refresh

Pseudocodice della logica consigliata su macchina:

```
all'avvio:
  refresh = leggi_da_storage("refresh_token")
  se refresh non esiste:
    refresh = login()                    # passo 1
    salva_su_storage("refresh_token", refresh)
  access = freshen(refresh)              # passo 2
  se freshen fallisce:
    refresh = login()
    salva_su_storage("refresh_token", refresh)
    access = freshen(refresh)

ad ogni ciclo (es. ogni 10 minuti):
  risposta = check(access)               # passo 3
  se risposta == 401:
    access = freshen(refresh)
    se freshen fallisce → ricomincia da login()
    risposta = check(access)
  se presente:
    download(file=script, access)
    se archive non null:
      download(file=archive, access)
    esegui script
```

---

## Riepilogo token

| Token   | Validità   | Dove tenerlo                     | Come si rinnova                   |
|---------|------------|----------------------------------|-----------------------------------|
| refresh | ~30 giorni | storage persistente              | rifacendo il login `/auth_machine`|
| access  | ~6 ore     | solo RAM                         | `/freshen_token` con il refresh   |

Entrambi sono JWT firmati con HMAC-SHA256. Le claim rilevanti:

- `sub` — username (seriale macchina)
- `type` — `machine`
- `kind` — `access` o `refresh`
- `exp` — scadenza (Unix timestamp)

Il server rifiuta un access token usato come refresh e viceversa.
