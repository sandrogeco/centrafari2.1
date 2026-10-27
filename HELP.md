# HELP - Sistema Centrafari MW28912 v2.1

## 1. Panoramica

Il sistema Centrafari MW28912 e' un sistema di allineamento fari per veicoli basato su Raspberry Pi e telecamera USB. Il software acquisisce immagini del fascio luminoso proiettato su uno schermo, rileva il pattern del faro (cut-off per anabbagliante, linea per fendinebbia, centro di massa per abbagliante), calcola la posizione e l'intensita' luminosa, e comunica i risultati a un'applicazione di controllo (Proteus/TopAuto) tramite socket TCP.

Il sistema supporta tre tipi di faro:
- **Anabbagliante**: rilevamento cut-off a 2 linee spezzate con angolazione ~15 gradi
- **Fendinebbia**: rilevamento cut-off a 1 linea orizzontale
- **Abbagliante**: rilevamento punto luminoso centrale tramite centro di massa

Include inoltre una procedura di calibrazione guidata a 3 step (buio, centraggio, inclinazione) e un sistema di autoesposizione PID.

---

## 2. Architettura

```
+------------------+       +------------------+       +-------------------+
|   Telecamera     | frame  |   MW28912.py     |  TCP  | Proteus/TopAuto   |
|   USB (/dev/     |------->|   (main loop)    |<----->| (controller)      |
|   videoN)        | .jpg   |                  |       |                   |
+------------------+        +--------+---------+       +-------------------+
                                     |
              +----------------------+----------------------+
              |                      |                      |
    +---------v--------+   +---------v--------+   +---------v--------+
    | fari_detection.py|   | funcs_misc.py    |   | comms.py         |
    | - detect_anabb.  |   | - preprocess     |   | - thread_comunic.|
    | - detect_fendin. |   | - is_punto_ok    |   | - encode_response|
    | - detect_abbag.  |   | - visualizza_    |   | - decode_cmd1    |
    | - draw_results   |   |   croce          |   +------------------+
    +------------------+   +------------------+
              |                      |
    +---------v--------+   +---------v--------+
    | funcs_anabbagl.py|   | funcs_luminosita |
    | - rileva_contorno|   | - calcola_px_lux |
    | - rileva_punto_  |   +------------------+
    |   angoloso       |
    +------------------+   +---------v--------+
                           | camera.py        |
    +------------------+   | - set_camera     |
    | calibrazione.py  |   | - autoexp (PID)  |
    | - Calibration    |   | - apri_camera    |
    |   Manager        |   +------------------+
    +------------------+
              |
    +---------v--------+
    | utils.py         |
    | - disegna_*      |
    | - get_colore     |
    | - angolo_vettori |
    +------------------+

    +------------------+       +------------------+
    | config.json      |       | default.json     |
    | (parametri op.)  |       | (parametri calib.)|
    +------------------+       +------------------+
```

**Flusso principale (MW28912.py - show_frame)**:
1. Legge frame da `/mnt/temp/frame.jpg`
2. Preprocessing: crop + scala luminosita'
3. Autoesposizione PID (se abilitata)
4. Flip orizzontale se posizione sinistra (`pos=1`)
5. Detection del tipo di faro selezionato
6. Calcolo luminosita' nella zona di interesse
7. Visualizzazione croce di riferimento
8. Invio dati alla coda per il thread di comunicazione
9. Visualizzazione GUI tkinter (con eventuale rotazione 180 gradi)

---

## 3. File principali

### File Python

| File | Descrizione |
|------|-------------|
| `MW28912.py` | **Applicazione principale**. Inizializza GUI tkinter, cache, thread di comunicazione. Contiene il loop `show_frame()` che elabora ogni frame: preprocessing, detection, calcolo luminosita', visualizzazione croce, invio dati. |
| `fari_detection.py` | **Modulo di detection unificato**. Contiene `detect_anabbagliante()` (curve fitting 2 linee spezzate), `detect_fendinebbia()` (fitting 1 linea), `detect_abbagliante()` (centro di massa). Funzione `draw_results()` per rendering con colori a 3 livelli (verde/giallo/rosso). |
| `comms.py` | **Comunicazione TCP**. Thread sincrono request-response: invia dati punto (TX), riceve comandi (RX). Gestisce encode/decode messaggi, calibrazione pixel->unita' di misura, conversione UMI/UMH/UMB. |
| `camera.py` | **Gestione telecamera**. Imposta parametri v4l2 (brightness, contrast, saturation, exposure). Contiene autoesposizione PID (`autoexp()`) e legacy (`autoexp_legacy()`). |
| `calibrazione.py` | **Calibrazione guidata**. Classe `CalibrationManager` con 3 step: buio, centraggio, inclinazione. Gestisce overlay grafico, click utente, salvataggio configurazione. |
| `funcs_misc.py` | **Funzioni ausiliarie di elaborazione**. `preprocess()` (crop immagine), `is_punto_ok()` (verifica posizione punto con 3 livelli), `visualizza_croce_riferimento()`, filtri sharpen. |
| `funcs_anabbagliante.py` | **Detection legacy anabbagliante**. Funzioni `rileva_contorno()`, `rileva_punto_angoloso()` basate su analisi angoli lungo il contorno. Usate dal CLI. |
| `funcs_luminosita.py` | **Calcolo luminosita'**. `calcola_px_lux()`: calcola valore lux dalla media pixel in una ROI, usando modello camera inverso con gamma e costanti. |
| `utils.py` | **Utility grafiche e matematiche**. Funzioni di disegno (pallino, segmento, croce, rettangolo, linea), conversione colori, calcolo angoli tra vettori, `uccidi_processo()`. |
| `MW28912_cli.py` | **CLI per test singola immagine**. Carica immagine, applica preprocessing e detection anabbagliante, salva risultato. Usa: `python MW28912_cli.py <tipo_faro> <immagine>`. |
| `MW28912_centra_telecamera.py` | **Tool di centraggio telecamera**. GUI interattiva per definire `crop_center` cliccando sull'immagine. Salva in `config_<tipo>.json`. |
| `emulatore_proteus.py` | **Emulatore del controller Proteus/TopAuto**. Server TCP che simula l'applicazione di controllo. Supporta formato `CFG->` legacy e nuovo formato. |
| `detect_lines.py` | **Script di analisi linee con HoughLinesP**. Tool di debug per rilevamento linee con scoring. Standalone. |
| `test_server.py` | **Server di test** per comunicazione con MW28912.py. Risponde con comandi nel nuovo formato. |
| `test_toh_tov_comm.py` | **Test verifica TOH/TOV** da comunicazione vs config. |
| `debug_detection.py` | **Debug detection** e colori a 3 livelli con immagini simulate. |
| `debug_inclinazione.py` | **Debug inclinazione** negli indicatori direzionali. |

### File JSON di configurazione

| File | Descrizione |
|------|-------------|
| `config.json` | Configurazione operativa principale. Usata in produzione da MW28912.py. Contiene parametri camera, crop, comunicazione, calibrazione. |
| `default.json` | Configurazione di default. Caricata all'avvio della calibrazione per partire da valori noti. |
| `config_anabbagliante.json` | Configurazione specifica per anabbagliante. Usata da `MW28912_centra_telecamera.py` e CLI. |
| `config_fendinebbia.json` | Configurazione specifica per fendinebbia. |
| `config_abbagliante.json` | Configurazione specifica per abbagliante. |

---

## 4. Comunicazione

### Protocollo

- **Trasporto**: TCP socket
- **Porta default**: 28500 (configurabile in `config.json` campo `port`)
- **IP server**: configurabile in `config.json` campo `ip` (default `localhost`)
- **Architettura**: Client sincrono request-response. MW28912.py e' il **client** che si connette al server (Proteus/TopAuto).

### Ciclo di comunicazione (thread_comunicazione)

1. **Connessione**: Il client si connette al server all'indirizzo `ip:port`
2. **TX**: Invia dati del punto rilevato (o `"idle "` se nessun dato)
3. **RX**: Attende risposta con timeout (`comm_timeout_ms`, default 500ms)
4. **Chiude** la connessione
5. **Pausa**: Rispetta tempo minimo di ciclo (`comm_cycle_min_ms`, default 100ms)
6. Ripete dal punto 1

### Formato messaggi TX (MW28912 -> Proteus)

**Nuovo formato** (USE_NEW_FORMAT = True):
```
x <val>; y <val>; lux <val>; roll <val>; yaw <val>; pitch <val>; left <val>; right <val>; up <val>; down <val>;\n
```

Esempio:
```
x 1.23; y -0.45; lux 12.50; roll 0.00; yaw 0.12; pitch -0.03; left 3; right 3; up 3; down 3;
```

**Vecchio formato** (USE_NEW_FORMAT = False):
```
XYL <x> <y> <lux> <roll> <yaw> <pitch> <left> <right> <up> <down>\n
```

Il messaggio viene troncato a 278 byte.

I valori `x` e `y` sono gia' convertiti nell'unita' di misura richiesta (UMI). Il valore `lux` e' convertito secondo UMB.

### Formato messaggi RX (Proteus -> MW28912)

Formato a coppie chiave-valore separati da punto e virgola:
```
parametro valore; parametro2 valore2;
```

Esempio:
```
croce 1; run 1; tipo_faro anabbagliante; incl -4; TOH 30; TOV 20; pos 0; rot 0;
```

Esiste anche un **formato legacy** (`CFG->...`) supportato da `decode_cmd()` ma non usato nel flusso principale attuale.

---

## 5. Parametri config.json

| Parametro | Tipo | Default | Descrizione |
|-----------|------|---------|-------------|
| `DEBUG` | bool | `false` | Abilita log di debug e overlay FPS/tempi sull'immagine |
| `CAMERA` | bool | `false` | Abilita configurazione telecamera v4l2 all'avvio |
| `COMM` | bool | `true` | Abilita thread di comunicazione TCP |
| `AUTOEXP` | bool | `false` | Abilita autoesposizione PID |
| `width` | int | 630 | Larghezza immagine di output (pixel) |
| `height` | int | 320 | Altezza immagine di output (pixel) |
| `window_shift_x` | int | 278 | Posizione X della finestra sullo schermo |
| `window_shift_y` | int | 130 | Posizione Y della finestra sullo schermo |
| `crop_w` | int | 630 | Larghezza del crop (pixel) |
| `crop_h` | int | 320 | Altezza del crop (pixel) |
| `crop_center` | [int,int] | [325,168] | Centro del crop [x, y] sull'immagine originale della camera |
| `brightness` | int | 0 | Luminosita' camera v4l2 |
| `contrast` | int | 100 | Contrasto camera v4l2 |
| `saturation` | int | 0 | Saturazione camera v4l2 |
| `exposure_absolute` | int | 1000 | Esposizione assoluta camera v4l2 |
| `numero_medie_punto` | int | 5 | Numero di frame per media mobile del punto rilevato (smoothing) |
| `lux_sft_x` | int | 20 | Offset X della ROI luminosita' rispetto al punto (unita' relative, scalate con crop_w/160) |
| `lux_sft_y` | int | 20 | Offset Y della ROI luminosita' rispetto al punto (unita' relative, scalate con crop_h/160) |
| `lux_w` | int | 10 | Larghezza ROI luminosita' (pixel) |
| `lux_h` | int | 10 | Altezza ROI luminosita' (pixel) |
| `cam_g` | float | 0.22 | Gamma della camera (per modello inverso luminosita') |
| `cam_c` | float | 0 | Costante offset camera (per modello inverso luminosita') |
| `port` | int | 28500 | Porta TCP per comunicazione |
| `ip` | string | "192.168.194.127" | Indirizzo IP del server Proteus/TopAuto |
| `margin_r` | float | 0.1 | Margine destro per esclusione bordi (frazione della larghezza) |
| `margin_l` | float | 0.1 | Margine sinistro per esclusione bordi (frazione della larghezza) |
| `x_coeff_pixel_m` | float | 1.375 | Coefficiente conversione pixel/metro asse X |
| `y_coeff_pixel_m` | float | 1.375 | Coefficiente conversione pixel/metro asse Y |
| `TOH` | int | 10 | Tolleranza orizzontale della croce di riferimento (pixel). Sovrascrivibile da comunicazione. |
| `TOV` | int | 10 | Tolleranza verticale della croce di riferimento (pixel). Sovrascrivibile da comunicazione. |
| `y_calib_m` | float | - | Coefficiente calibrazione inclinazione: pixel per 1% di inclinazione. Calcolato durante calibrazione step 3. |
| `lux_m` | float | 1.0 | Coefficiente moltiplicativo calibrazione luminosita': `lux_reali = lux_m * px_lux + lux_q` |
| `lux_q` | float | 0.0 | Coefficiente additivo calibrazione luminosita' |
| `px_lux_dark` | float | - | Valore px_lux misurato a faro spento (calibrazione step 1) |
| `px_lux_bright` | float | - | Valore px_lux misurato a faro acceso (calibrazione step 3) |
| `comm_cycle_min_ms` | int | 100 | Tempo minimo di ciclo comunicazione (ms) |
| `comm_timeout_ms` | int | 500 | Timeout ricezione risposta (ms) |
| `autoexp_Kp` | float | 0.5 | Guadagno proporzionale PID autoesposizione |
| `autoexp_Ki` | float | 0.05 | Guadagno integrale PID autoesposizione |
| `autoexp_Kd` | float | 0.1 | Guadagno derivativo PID autoesposizione |
| `autoexp_setpoint` | int | 237 | Setpoint autoesposizione: valore massimo pixel target |
| `autoexp_stable_tol` | int | 3 | Tolleranza stabilita' autoesposizione (errore ammesso) |
| `autoexp_stable_frames` | int | 5 | Numero frame consecutivi stabili per dichiarare `autoexp_ok` |
| `autoexp_exp_min` | int | 50 | Esposizione minima ammessa dal PID |
| `autoexp_exp_max` | int | 10000 | Esposizione massima ammessa dal PID |
| `autoexp_integral_max` | int | 500 | Limite anti-windup del termine integrale |

---

## 6. Calibrazione

La calibrazione e' gestita dalla classe `CalibrationManager` in `calibrazione.py`. Si attiva inviando `tipo_faro calibrazione;` tramite comunicazione.

### Procedura step by step

#### Step 1 - Calibrazione buio

1. **Spegnere il faro** del veicolo
2. Il sistema acquisisce la media dei pixel dell'intera immagine come riferimento buio (`px_lux_dark`)
3. Sullo schermo appare l'istruzione: "Spegnere faro e premere un punto qualsiasi"
4. **Cliccare in un punto qualsiasi** dell'immagine per confermare
5. Il valore `px_lux_dark` viene salvato in configurazione

#### Step 2 - Centraggio

1. **Accendere il faro** a inclinazione 0%
2. Sullo schermo appare l'istruzione: "Accendere a inclinazione 0 e cliccare su punto centrale"
3. **Cliccare sul punto** che deve essere al centro del frame (il punto di cut-off del faro)
4. Le coordinate vengono salvate come `crop_center` in `config.json`
5. La configurazione viene ricaricata automaticamente

#### Step 3 - Inclinazione (-4%)

1. **Portare il faro** a inclinazione -4%
2. Sullo schermo appare l'istruzione: "Portare a inclinazione -4% e cliccare per confermare"
3. Il sistema esegue la detection automatica del punto cut-off
4. **Cliccare per confermare** la posizione rilevata
5. Il sistema calcola:
   - `y_calib_m = (punto.y - center_y) / -4.0` (pixel per 1% di inclinazione)
   - `lux_m` e `lux_q` per calibrazione luminosita' (se `luxnom` disponibile)
6. I coefficienti vengono salvati in `config.json`

#### Terminazione

- In qualsiasi momento si puo' premere il pulsante **TERMINA** (rosso, in basso a destra) per interrompere la calibrazione, salvare la configurazione corrente e tornare alla modalita' operativa.
- Se tutti e 3 gli step vengono completati, appare la schermata "Calibrazione terminata".

---

## 7. Unita' di misura

### UMI - Unita' di Misura Inclinazione

Converte lo spostamento X/Y del punto rilevato rispetto al centro. Prima il sistema converte da pixel a percentuale usando `y_calib_m`:

```
perc_x = (pixel_x - center_x) / y_calib_m
perc_y = (pixel_y - (center_y + incl_pixel)) / y_calib_m
```

| UMI | Unita' | Formula conversione |
|-----|--------|---------------------|
| 0 | cm | `valore = perc * 10` |
| 1 | inches | `valore = perc * 10 * 0.3937` |
| 2 | % (percentuale) | `valore = perc` (nessuna conversione) |

Default: UMI = 2 (percentuale).

### UMH - Unita' di Misura Altezza

| UMH | Unita' |
|-----|--------|
| 0 | mm |
| 1 | cm |
| 2 | inches |

Default: UMH = 0. Attualmente non applicata (TODO nel codice).

### UMB - Unita' di Misura Luminosita'

Il valore lux calibrato si ottiene con: `lux_cal = lux_m * px_lux + lux_q`

La conversione da lux a candele usa la distanza di 25 metri: `candela = lux * d^2 = lux * 625`

| UMB | Unita' | Formula conversione |
|-----|--------|---------------------|
| 0 | lux a 25m | `out_lux = lux_cal` (nessuna conversione) |
| 1 | Kcandele a 1m | `out_lux = lux_cal * 0.625` (= lux * 625 / 1000) |
| 2 | Klux a 1m | `out_lux = lux_cal * 0.625` (= lux * 625 / 1000) |

Default: UMB = 0 (lux a 25m).

### Modello luminosita' (px -> lux grezzo)

In `funcs_luminosita.py`, la conversione dal valore medio pixel (`r`) al valore px_lux usa il modello inverso della camera:

```
a = 255 - cam_c
l = -(100000 / t) * ln(1 - (r^cam_g / (a * 255^(cam_g - 1))) + cam_c / a)
```

Dove:
- `t` = `exposure_absolute` (tempo esposizione)
- `cam_g` = gamma della camera (default 0.22)
- `cam_c` = costante offset camera (default 0)
- `r` = media pixel nella ROI

---

## 8. Autoesposizione

L'autoesposizione e' un controllore **PID** che regola il parametro `exposure_absolute` della camera per mantenere il valore massimo dei pixel vicino a un setpoint.

### Parametri PID

| Parametro | Simbolo | Default | Descrizione |
|-----------|---------|---------|-------------|
| `autoexp_Kp` | Kp | 0.5 | Guadagno proporzionale |
| `autoexp_Ki` | Ki | 0.05 | Guadagno integrale |
| `autoexp_Kd` | Kd | 0.1 | Guadagno derivativo |
| `autoexp_setpoint` | SP | 237 | Valore massimo pixel target (0-255) |
| `autoexp_stable_tol` | - | 3 | Tolleranza errore per stabilita' |
| `autoexp_stable_frames` | - | 5 | Frame consecutivi stabili richiesti |
| `autoexp_exp_min` | - | 50 | Esposizione minima |
| `autoexp_exp_max` | - | 10000 | Esposizione massima |
| `autoexp_integral_max` | - | 500 | Limite anti-windup |

### Funzionamento

1. **Misura**: `r = max(image_input)` (valore massimo pixel nell'immagine)
2. **Errore**: `error = setpoint - r`
3. **PID**:
   - `integral += error` (con anti-windup: clamp a +/- `integral_max`)
   - `derivative = error - prev_error`
   - `output = Kp * error + Ki * integral + Kd * derivative`
4. **Attuazione**: `exp_new = exp_old + output` (clamp tra `exp_min` e `exp_max`)
5. **Stabilita'**: Se `|error| <= stable_tol` per `stable_frames` frame consecutivi, `autoexp_ok = True`
6. L'esposizione viene applicata tramite `v4l2-ctl --set-ctrl=exposure_absolute=<valore>`

Il flag `autoexp_ok` e' importante: quando diventa True, la cache di detection viene resettata permettendo al curve fitting di ripartire con bounds aggiornati.

---

## 9. Detection

### Anabbagliante (`detect_anabbagliante`)

1. **Preprocessing**: GaussianBlur (5x5) + threshold binaria (soglia 25) + Canny edge detection (40/120)
2. **Estrazione contorno**: Trova il contorno piu' grande con `findContours(RETR_EXTERNAL)`
3. **Filtraggio punti**: Seleziona i punti del bordo superiore nella ROI (con margini)
4. **Curve fitting**: Fitting a **2 linee spezzate** (`two_lines_model`) con `scipy.optimize.curve_fit`
   - Modello: `y = Y0 + mo*(x-X0)` per x<=X0, `y = Y0 + mi*(x-X0)` per x>X0
   - Vincolo: `mi > mo` (pendenza interna < esterna)
   - X0, Y0 = punto di giunzione (il "gomito" del cut-off)
   - mo = pendenza linea sinistra (outer), mi = pendenza linea destra (inner)
5. **Output**: Punto (X0, Y0), 2 linee, angoli (yaw, pitch, roll)

### Fendinebbia (`detect_fendinebbia`)

1. **Preprocessing**: Identico all'anabbagliante
2. **Estrazione contorno**: Identico all'anabbagliante
3. **Curve fitting**: Fitting a **1 linea** (`one_line_model`) con `curve_fit`
   - Modello: `y = mo*(x-X0) + Y0`
   - X0 forzato al centro immagine (`width/2`)
4. **Output**: Punto (center_x, Y0), 1 linea, angoli

### Abbagliante (`detect_abbagliante`)

1. **Normalizzazione**: `cv2.normalize(0, 255, NORM_MINMAX)`
2. **Soglia**: Pixel sotto 210 azzerati
3. **Centro di massa**: `cv2.moments()` -> `x_cms = m10/m00`, `y_cms = m01/m00`
4. **Output**: Punto (x_cms, y_cms), nessuna linea, angoli (yaw, pitch, roll=0)

### Rendering (`draw_results`)

Colori a 3 livelli basati su `is_punto_ok()`:
- **Verde** (0,255,0): punto dentro la croce di tolleranza
- **Giallo** (0,255,255): punto poco fuori (entro 2x la tolleranza TOH/TOV)
- **Rosso** (0,0,255): punto molto fuori (oltre 2x la tolleranza)
- **Grigio** (128,128,128): nessun punto rilevato

---

## 10. Indicatori direzionali

Gli indicatori `left`, `right`, `up`, `down` comunicano la direzione in cui spostare il faro per centrarlo. Sono calcolati dalla funzione `is_punto_ok()` in `funcs_misc.py`.

### Codici

| Valore | Significato |
|--------|-------------|
| 0 | Direzione opposta (il faro e' fuori dalla parte opposta) |
| 1 | Molto fuori in questa direzione (oltre 2x la tolleranza) |
| 2 | Fuori in questa direzione (entro 2x la tolleranza) |
| 3 | OK, centrato in questa direzione (entro la tolleranza) |

### Logica di calcolo

Il punto di riferimento e' il centro immagine + inclinazione:
```
center_x = width / 2
center_y = height / 2 + inclinazione
dx = punto_x - center_x
dy = punto_y - center_y
```

**Asse orizzontale (left/right)**:
- Se `dx < -TOH`: punto a sinistra, indicare spostamento a destra
  - `dx < -2*TOH` -> `right=1` (molto fuori), `left=0`
  - altrimenti -> `right=2` (fuori), `left=0`
- Se `dx > +TOH`: punto a destra, indicare spostamento a sinistra
  - `dx > +2*TOH` -> `left=1` (molto fuori), `right=0`
  - altrimenti -> `left=2` (fuori), `right=0`
- Se `|dx| <= TOH`: centrato -> `left=3, right=3`

**Asse verticale (up/down)**: analoga logica con `dy` e `TOV`.

### Status complessivo

| Status | Condizione |
|--------|------------|
| `ok` | Tutti gli indicatori attivi sono 3 |
| `warning` | Almeno un indicatore e' 2 (e nessuno e' 1) |
| `error` | Almeno un indicatore e' 1 |

---

## 11. Parametri di comunicazione ricevibili (RX)

Tutti i parametri vengono ricevuti nel formato `parametro valore;` e memorizzati in `cache['stato_comunicazione']`.

| Parametro | Tipo | Descrizione |
|-----------|------|-------------|
| `tipo_faro` | string | Tipo di faro da rilevare: `anabbagliante`, `abbagliante`, `fendinebbia`, `calibrazione` |
| `pos` | int | Posizione faro: `0` = destra (default), `1` = sinistra (flip orizzontale immagine), `2` = fendinebbia (forza tipo fendinebbia) |
| `rot` | int | Rotazione display: `0` = normale (default), `1` = ruotato 180 gradi (flip visualizzazione, sposta finestra) |
| `incl` | float/int | Inclinazione richiesta in percentuale. Viene convertita in pixel tramite `y_calib_m`: `pixel = incl_percent * y_calib_m` |
| `pattern` | int | Modalita' visualizzazione: `0` o `1` = scala di grigi, `2` = colormap JET (falsi colori) |
| `croce` | int | Visualizzazione croce di riferimento: `0` = nascosta, `1` = visibile |
| `luxnom` | float | Luminosita' nominale in lux (usata per calibrazione: riferimento faro campione) |
| `UMI` | int | Unita' misura inclinazione: `0` = cm, `1` = inches, `2` = percentuale |
| `UMH` | int | Unita' misura altezza: `0` = mm, `1` = cm, `2` = inches (attualmente non usata) |
| `UMB` | int | Unita' misura luminosita': `0` = lux/25m, `1` = Kcandele/1m, `2` = Klux/1m |
| `TOH` | int | Tolleranza orizzontale della croce (pixel). Sovrascrive il valore in config.json. |
| `TOV` | int | Tolleranza verticale della croce (pixel). Sovrascrive il valore in config.json. |
| `run` | int | Controllo finestra: `1` = mostra finestra, `0` = nascondi finestra |
| `qin` | float | Fattore di scala per calcolo angoli yaw/pitch |

### Esempio comando completo

```
croce 1; run 1; tipo_faro anabbagliante; pos 0; rot 0; incl -4; TOH 30; TOV 20; UMI 2; UMB 0; luxnom 15000;
```

### Priorita' parametri

Per `TOH`, `TOV` e altri parametri condivisi:
1. Valore da comunicazione (se presente in `stato_comunicazione`)
2. Valore da `config.json` (fallback)

Questo permette aggiustamenti in tempo reale senza modificare la configurazione su disco.
