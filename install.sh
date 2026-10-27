#!/bin/bash
set -e  # interrompe in caso di errore

echo "🔧 Aggiornamento pacchetti..."
sudo apt-get update -qq

echo "📦 Installazione librerie Python (OpenCV, Tkinter, SciPy)..."
sudo apt-get install -y \
    python3-opencv \
    python3-tk \
    python3-scipy \
    python3-pil \
    python3-pil.imagetk
echo "✅ Installazione completata!"
echo
echo "Verifica rapida:"
python3 - <<'EOF'
try:
    import cv2, tkinter, scipy
    from PIL import ImageTk
    print("OpenCV:", cv2.__version__)
    print("SciPy:", scipy.__version__)
    print("Tkinter: OK")
    print("ImageTk: OK")
except Exception as e:
    print("❌ Errore:", e)
EOF

# ======================================================
# Cartelle in RAM (tmpfs) montate automaticamente all'avvio
#   /mnt/temp -> log python (MW28912py_log_*.log)
#   /tmp      -> frame.jpg della telecamera, file temporanei
# ======================================================

FSTAB="/etc/fstab"

# aggiunge_tmpfs <directory> <dimensione>
aggiungi_tmpfs() {
    local dir="$1"
    local size="$2"

    echo " Creazione folder in RAM (${dir}, ${size})"

    # 1️⃣ Crea la directory se non esiste
    if [ ! -d "$dir" ]; then
        echo "📁 Creo directory $dir"
        sudo mkdir -p "$dir"
    fi

    # 2️⃣ Controlla se il mount point esiste già in /etc/fstab (match esatto sul 2° campo)
    if ! awk -v d="$dir" '$1 !~ /^#/ && $2 == d { found=1 } END { exit !found }' "$FSTAB"; then
        echo "📝 Aggiungo voce in $FSTAB"
        echo "tmpfs   $dir   tmpfs   defaults,size=${size},noatime,mode=1777   0   0" | sudo tee -a "$FSTAB" > /dev/null
    else
        echo "ℹ️  Voce per $dir già presente in fstab, salto."
    fi
}

aggiungi_tmpfs "/mnt/temp" "200M"
aggiungi_tmpfs "/tmp" "200M"

# 3️⃣ Monta subito /mnt/temp.
#    /tmp NON viene montato a caldo: coprirebbe i file già aperti
#    (socket X11, frame.jpg di usb_video_capture) -> serve un riavvio.
echo "⚙️  Montaggio immediato di /mnt/temp..."
if ! mountpoint -q /mnt/temp; then
    sudo mount /mnt/temp
fi

# 4️⃣ Mostra conferma
if mountpoint -q /mnt/temp; then
    echo "✅ RAM disk montato correttamente in /mnt/temp"
    df -h /mnt/temp
else
    echo "❌ Errore: il mount di /mnt/temp non è riuscito!"
fi

if mountpoint -q /tmp; then
    echo "✅ /tmp già in RAM"
    df -h /tmp
else
    echo "⚠️  /tmp sarà in RAM dopo il riavvio (sudo reboot)"
fi
