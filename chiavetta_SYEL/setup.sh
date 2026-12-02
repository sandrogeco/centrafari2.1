#!/bin/bash
# Setup HMI da chiavetta SYEL.
# Lanciato da autoexec.bat (copiato prima in /home/pi, eseguito come root).
# Ordine: copie -> attesa rete -> install.sh -> (solo se ok) checkupd.sh
# Log passo per passo in /home/pi/setup.log

SRC=/media/pi/SYEL
APP=/home/pi/Applications/MW28912
LOG=/home/pi/setup.log

exec >> "$LOG" 2>&1
log() { echo "[$(date '+%F %T')] $*"; }

log "===== setup avviato (utente $(whoami)) ====="

if [ ! -d "$SRC" ]; then
    log "ERRORE: $SRC non trovata (chiavetta non montata o etichetta diversa da SYEL)"
    exit 1
fi

# --- 1. copie --------------------------------------------------------
log "1/4 copia file dalla chiavetta"
mkdir -p "$APP"
cp -f "$SRC/autostart.txt" /home/pi/                         || log "ERRORE copia autostart.txt"
cat "$SRC/MW289_12.fis"      > /home/pi/MW289_12.fis          || log "ERRORE copia MW289_12.fis"
cat "$SRC/data1.fis"         > /home/pi/data1.fis             || log "ERRORE copia data1.fis"
cat "$SRC/data2.fis"         > /home/pi/data2.fis             || log "ERRORE copia data2.fis"
cat "$SRC/config.json"       > "$APP/config.json"             || log "ERRORE copia config.json"
cat "$SRC/_mw28912_.desktop" > /home/pi/Desktop/_mw28912_.desktop || log "ERRORE copia .desktop"
cp -f "$SRC/install.sh" "$SRC/checkupd.sh" /home/pi/          || { log "ERRORE copia install.sh/checkupd.sh, stop"; exit 1; }
sync
log "copie completate"

# --- 2. attesa rete (max 10 minuti) ----------------------------------
log "2/4 attesa rete (raspbian.raspberrypi.org)"
ok=0
for i in $(seq 1 120); do
    if curl -s -o /dev/null -m 5 http://raspbian.raspberrypi.org; then ok=1; break; fi
    sleep 5
done
if [ $ok -ne 1 ]; then
    log "ERRORE: rete non disponibile dopo 10 minuti, stop (install e checkupd NON eseguiti)"
    exit 1
fi
log "rete ok"

# --- 3. install.sh ---------------------------------------------------
log "3/4 install.sh (output in /home/pi/install.log)"
if ! bash /home/pi/install.sh > /home/pi/install.log 2>&1; then
    log "ERRORE: install.sh fallito (vedi install.log), checkupd NON eseguito"
    tail -5 /home/pi/install.log
    exit 1
fi
if ! python3 -c "import cv2, scipy, tkinter; from PIL import ImageTk"; then
    log "ERRORE: dipendenze python ancora mancanti, checkupd NON eseguito"
    exit 1
fi
log "install.sh ok, dipendenze presenti"
grep tmpfs /etc/fstab

# --- 4. checkupd.sh --------------------------------------------------
# Se trova un aggiornamento lo installa e riavvia il pannello.
log "4/4 checkupd.sh (log in /tmp/checkupd.log)"
bash /home/pi/checkupd.sh
log "checkupd.sh terminato (rc=$?)"
log "===== setup finito: RIAVVIARE il pannello per avere /tmp in RAM ====="
