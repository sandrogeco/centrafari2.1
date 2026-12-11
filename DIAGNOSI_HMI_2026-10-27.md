# Diagnosi HMI 10.25.13.125 — telecamera non funzionante

**Data:** 2026-10-27
**Macchina:** Raspberry Pi 4 (BCM2711), Raspberry Pi OS Bullseye, kernel 5.15.61-v7l+, Python 3.9.2
**Path installazione:** `/home/pi/Applications/MW28912/`

---

## Riepilogo

| Problema | Stato |
|---|---|
| `MW28912.py` non partiva (mancavano cv2, scipy, PIL.ImageTk) | ✅ risolto |
| `/mnt/temp` inesistente (crash del FileHandler dei log) | ✅ risolto |
| `/tmp` su SD invece che in RAM | ✅ risolto |
| **Immagine telecamera completamente nera (valore costante 16)** | ❌ **aperto, problema hardware probabile** |
| HMI non calibrato (`config.json` = `default.json`) | ⚠️ da fare dopo aver sistemato la camera |

---

## 1. Accesso alla macchina

La VM di sviluppo (VMware, Ubuntu 24.04) non vedeva la rete 10.25.x.x: la VPN girava solo sull'host Windows.

Configurata WireGuard direttamente nella VM:

- Config sorgente: `vpn_syel_linux.txt` (cartella condivisa `Downloads` dell'host)
- Installata come `/etc/wireguard/syel.conf`, interfaccia `syel`, servizio `wg-quick@syel` abilitato all'avvio
- Indirizzo VM in VPN: `10.25.0.9/16`, route solo per `10.25.0.0/16` (il resto del traffico non passa in VPN)
- Endpoint: `s1.syel-service.it:10030`
- Convive con la `wg0` già esistente (10.0.0.3/24), nessun conflitto

**Cartelle condivise VMware:** Ubuntu non le monta da solo. Mount manuale (non persistente):

```bash
mkdir -p ~/hgfs && vmhgfs-fuse .host:/ ~/hgfs -o subtype=vmhgfs-fuse
```

Attenzione: montata così, **root non la legge** (manca `allow_other`). Per un mount persistente:

```bash
echo '.host:/ /mnt/hgfs fuse.vmhgfs-fuse allow_other,defaults,nofail 0 0' | sudo tee -a /etc/fstab && sudo mount -a
```

---

## 2. Stato trovato all'arrivo

### Telecamera e cattura: in apparenza OK

- `lsusb`: `0bda:5805 Realtek Semiconductor Corp. UC60 Video` presente
- `dmesg`: `Found UVC 1.00 device UC60 Video`, nessun errore uvc
- `/dev/video0` presente
- `usb_video_capture_cm4 -c 10000000 -d /dev/video0 -f /tmp/frame.jpg` in esecuzione, `/tmp/frame.jpg` aggiornato
- `config.json`: `CAMERA=true`, `AUTOEXP=true`, `COMM=true`, `DEBUG=false`

### MW28912.py: NON in esecuzione

L'app C `mw28912` lo lancia con `python3 /home/pi/Applications/MW28912/MW28912.py&`, ma il processo moriva subito.

**Causa 1: mancavano le dipendenze Python**

| modulo | stato |
|---|---|
| `cv2` | mancante |
| `scipy` (usato da `fari_detection` per `curve_fit`) | mancante |
| `PIL.ImageTk` | mancante |
| numpy 1.19.5, PIL 8.1.2, tkinter | presenti |

L'HMI non è mai stato preparato con `install.sh`. Il binario `mw28912` contiene un suo comando di setup (`sudo pip3 install opencv-contrib-python==4.5.4.60` + `apt-get install python3-pil.imagetk`), ma qui non è mai stato eseguito e comunque **non installa scipy**, che serve dal nuovo `fari_detection`.

**Causa 2: `/mnt/temp` inesistente**

`MW28912.py:514` scrive il log in `/mnt/temp/MW28912py_log_<data_ora>.log`. Senza la directory, `logging.FileHandler` solleva un'eccezione all'avvio. `/mnt/temp` doveva essere un tmpfs creato da `install.sh`.

### Note secondarie

- Le due WARNING kernel in `dmesg` (`rtw_lps_state_chk` in `8192eu`) vengono dal driver wifi TP-Link TL-WN823N e **non c'entrano** con la camera.
- Disco root: 5,4G, 80% occupato prima dell'intervento.
- Un aggiornamento via `checkupd.sh` era stato eseguito il 26/10 alle 12:03: `config.json` e `.refresh_token` sono di proprietà root.

---

## 3. Confronto file: repo / immagineOperativa / HMI

- **Codice (`.py`):** identico byte per byte in tutte e tre le copie (repo root, `immagineOperativa/`, HMI).
- **`.sh`, `config_*.json`, `mw28912`, `usb_video_capture_cm4`:** identici fra `immagineOperativa/` e HMI.
- **`default.json`:** repo root (sviluppo) e `immagineOperativa/` (produzione) volutamente diversi. L'HMI ha quello di produzione.
- **`config.json` sull'HMI = copia di `default.json` di produzione** → **HMI non calibrato**: `y_calib_m=1`, `lux_m=1`, `lux_m_abb=1`, `crop_center=[315,160]`.
- `immagineOperativa/commonConfig/config.json` contiene la calibrazione di un'altra macchina (`y_calib_m=-12.65`, `crop_center=[325,229]`): **non va copiata**.
- In `immagineOperativa/commonConfig/` c'è un file di swap vim dimenticato: `.config.json.swp`.

---

## 4. Interventi eseguiti

### 4.1 `install.sh` riscritto (repo)

Modifiche rispetto alla versione precedente:

- Crea **due tmpfs da 200M**: `/mnt/temp` (log Python) e `/tmp` (frame camera, file temporanei)
- Logica in funzione `aggiungi_tmpfs <dir> <size>`
- Controllo fstab con match esatto sul punto di mount (ignora righe commentate), invece di `grep` sul testo
- `/mnt/temp` montato subito; **`/tmp` solo dopo il riavvio**: montarlo a caldo coprirebbe i socket X11 e il `frame.jpg` aperto da `usb_video_capture_cm4`
- La verifica finale controlla anche `PIL.ImageTk`

Parte apt invariata: `python3-opencv python3-tk python3-scipy python3-pil python3-pil.imagetk`.

### 4.2 Esecuzione sull'HMI

```bash
scp install.sh pi@10.25.13.125:/home/pi/install.sh
sudo cp /etc/fstab /etc/fstab.bak_20261027_115444    # backup
bash /home/pi/install.sh                             # log in /home/pi/install.log
sudo reboot
```

Risultato:

- OpenCV **4.5.1** (apt), SciPy **1.6.0**, Tkinter OK, ImageTk OK
- Tutti i moduli MW28912 importano correttamente
- fstab aggiunto:
  ```
  tmpfs   /mnt/temp   tmpfs   defaults,size=200M,noatime,mode=1777   0   0
  tmpfs   /tmp   tmpfs   defaults,size=200M,noatime,mode=1777   0   0
  ```
- Disco root: dall'80% all'**85%** (824M liberi), circa 250 MB di dipendenze OpenCV

### 4.3 Verifica dopo il riavvio

- `/tmp` e `/mnt/temp` montati come tmpfs ✅
- Processi attivi: `mw28912`, `usb_video_capture_cm4`, **`python3 MW28912.py`** ✅
- `/tmp/frame.jpg` si aggiorna ✅
- Comunicazione TCP con l'app C attiva (porta 28500, un ciclo ogni circa 100 ms) ✅
  ```
  [RX] croce 0 ;pattern 0 ;pos 0 ;rot 0 ;run 0 ;UMI 0 ;UMB 0 ;incl -1.500000 ;luxnom 0.000000 ;
       luxnom_abb 0.000000 ;tipo_faro anabbagliante ;lato SX ;targa  ;index 0 ;save 0 ;TOH 10 ;TOV 10 ;
  ```
- Log: `/mnt/temp/MW28912py_log_2026-10-27_11-59-31.log`, unico errore `detect_anabbagliante: No contours found`

---

## 5. Problema aperto: immagine nera

Con lo script attivo l'autoexp ha portato l'esposizione al massimo, ma il frame resta nero:

```
exposure_absolute: 10000   (massimo, config autoexp_exp_max)
exposure_auto: 1           (manuale)
frame (480, 640)  min 16  max 16  mean 16.0
```

- Un sensore reale, al massimo dell'esposizione, mostrerebbe almeno un po' di rumore. Un valore **esattamente costante a 16** è il "nero video" dello standard YUV (limited range), quello che i dispositivi UVC mandano di solito quando non arriva segnale dal sensore.
- Quindi la parte software (cattura, Python, autoexp) **funziona**: il problema è a monte.
- **Ipotesi da verificare:** non è chiaro se "UC60 Video" (Realtek 0bda:5805) sia una telecamera integrata o un convertitore analogico→USB. Nel secondo caso il 16 costante indica che manca il segnale video in ingresso.

### Prove da fare con qualcuno presente sulla macchina

1. Faro acceso davanti allo strumento, oppure una torcia puntata direttamente nell'ottica
2. Verificare che il tappo o l'otturatore dell'ottica sia aperto
3. Leggere i valori del frame mentre si illumina:
   ```bash
   python3 -c "import cv2; im=cv2.imread('/tmp/frame.jpg',0); print(im.min(), im.max(), im.mean())"
   ```
4. Se con luce forte resta **esattamente 16** → controllare cavo e connettore del sensore, e la telecamera stessa

---

## 6. Da tenere presente

- **Crescita del log:** circa 3 KB/s, quasi tutto `No contours found` ripetuto circa 10 volte al secondo. Il tmpfs da 200M si riempie in **circa 20 ore** di macchina accesa senza riavvio. Il tmpfs si svuota a ogni riavvio.
- **Due OpenCV possibili:** ora c'è la 4.5.1 da apt. Se qualcuno lancia anche il comando di setup dal menu di `mw28912` (`pip3 install opencv-contrib-python==4.5.4.60`), quella pip finisce in `/usr/local` e ha la precedenza.
- **Calibrazione:** dopo aver risolto la camera, l'HMI va calibrato (`tipo_faro calibrazione`). Attualmente ha i valori di default.
- **Backup fstab:** `/etc/fstab.bak_20261027_115444` sull'HMI.

---

## 7. Altri HMI sistemati con la stessa procedura

| HMI | Data | Esito | Backup fstab |
|---|---|---|---|
| 10.25.137.125 ("secondo") | 2026-10-28 | deps + tmpfs ok, `MW28912.py` gira | `/etc/fstab.bak_20261028_103935` |
| 10.25.38.177 (pannello) | 2026-12-02 | deps + tmpfs ok, `MW28912.py` gira, **camera ok** (frame 0–255, media 17.8) | `/etc/fstab.bak_20261202_120004` |

Procedura via ssh (utente `pi`):

```bash
scp install.sh pi@<IP>:/home/pi/
ssh pi@<IP> 'sudo cp /etc/fstab /etc/fstab.bak_$(date +%Y%m%d_%H%M%S)
             sudo pkill -9 -x mw28912; sudo pkill -9 -f "MW28912\.py"; sudo pkill -9 -x usb_video_captu
             nohup bash /home/pi/install.sh > /home/pi/install.log 2>&1 < /dev/null &'
# a install finito: controllare install.log (OpenCV/SciPy/ImageTk), poi
ssh pi@<IP> 'sudo reboot'
# verifica
ssh pi@<IP> 'mount | grep -E " /tmp | /mnt/temp "; pgrep -af "mw28912|MW28912|usb_video"'
```

---

## 8. Chiavetta USB SYEL: perché non funzionava

Ricostruito dal syslog del pannello 10.25.38.177 (il journal è volatile, `/var/log/syslog` no):

| Ora | Evento |
|---|---|
| 10:27:03 | chiavetta inserita a caldo, montata in `/media/pi/SYEL` |
| 10:27:06 | copiati `autostart.txt`, `config.json`, `_mw28912_.desktop` |
| 10:27:09 | rinnovato `.refresh_token` → `checkupd.sh` partito |
| 10:27:16 | **reboot** |

- Sulla chiavetta c'era l'`autoexec.bat` originale (righe separate). `console2` lancia le righe senza aspettare la precedente: `install.sh` e `checkupd.sh` sono partiti **in parallelo**.
- `checkupd.sh` ha trovato un aggiornamento: `update.sh` termina con `sudo reboot`, che ha interrotto `install.sh` ancora ad `apt-get update`. Nessun pacchetto installato, fstab invariato.
- Nessun log prima di `install.sh` → impossibile capirlo dal pannello senza il syslog.
- L'inserimento a caldo funziona: `console2` rileva la chiavetta senza riavvio.

### Nuova chiavetta (`chiavetta_SYEL/`)

- `autoexec.bat`: una riga corta (82 caratteri, CRLF), per non dipendere dal buffer di lettura di `console2`:
  ```
  sudo bash -c "cp -f /media/pi/SYEL/setup.sh /home/pi/ && bash /home/pi/setup.sh"
  ```
- `setup.sh`: in sequenza, con log in `/home/pi/setup.log`:
  1. copia file dalla chiavetta
  2. attesa rete (max 10 minuti)
  3. `install.sh` (output in `/home/pi/install.log`) + verifica import cv2/scipy/ImageTk
  4. `checkupd.sh` **solo se il passo 3 è ok**

Lettura di `/home/pi/setup.log`:
- assente → `autoexec.bat` non eseguito (etichetta chiavetta ≠ `SYEL`, file non nella radice)
- riga `ERRORE` → passo in cui si è fermato
- arriva a 4/4 → installazione fatta

Note:
- Se `checkupd.sh` non trova aggiornamenti non riavvia: serve un **riavvio manuale** perché `/tmp` vada in RAM.
- La chiavetta **sovrascrive `config.json`** con il default: su un pannello già calibrato la calibrazione si perde.
- I file vanno nella **radice** della chiavetta, che deve chiamarsi `SYEL` (lo zip `_mw28912_.zip` li contiene in una sottocartella).
- Non ancora provata su un pannello reale.
