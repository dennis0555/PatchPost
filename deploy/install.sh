#!/usr/bin/env bash
#
# PatchPost – Installation, Import und Update auf Ubuntu/Debian
#
# Aufruf (im entpackten Export-Ordner oder in einem Git-Klon):
#     sudo bash deploy/install.sh            # installieren bzw. aktualisieren
#     sudo bash deploy/install.sh --yes      # ohne Rückfragen
#     sudo bash deploy/install.sh --force-import
#                                            # .env und Datenbank aus dem Paket übernehmen,
#                                            # auch wenn auf dem Server schon welche existieren
#
# Was das Skript macht:
#   1. Python, venv und pip installieren (apt)
#   2. Systembenutzer "patchpost" anlegen (ohne Login)
#   3. Code nach /opt/patchpost kopieren
#   4. .env und Datenbank aus dem Export übernehmen (vorhandene werden NICHT
#      überschrieben, außer mit --force-import – dann vorher ein Backup)
#   5. Python-Umgebung einrichten und Pakete installieren
#   6. systemd-Dienst "patchpost" einrichten, beim Booten starten, jetzt starten
#
# Erneut ausführen = Update: Code wird ersetzt, Token und Abos bleiben erhalten.

set -euo pipefail

APP_USER="patchpost"
INSTALL_DIR="/opt/patchpost"
DATA_DIR="$INSTALL_DIR/data"
SERVICE="patchpost"
UNIT_FILE="/etc/systemd/system/$SERVICE.service"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ASSUME_YES=0
FORCE_IMPORT=0

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m✔\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31mFehler:\033[0m %s\n' "$*" >&2; exit 1; }

confirm() {
    if [ "$ASSUME_YES" -eq 1 ]; then return 0; fi
    local answer
    read -r -p "$1 [j/N] " answer || true
    [[ "$answer" =~ ^[jJyY] ]]
}

usage() {
    sed -n '3,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
}

for arg in "$@"; do
    case "$arg" in
        -y|--yes)        ASSUME_YES=1 ;;
        --force-import)  FORCE_IMPORT=1 ;;
        -h|--help)       usage ;;
        *)               die "Unbekannte Option: $arg (siehe --help)" ;;
    esac
done

# --------------------------------------------------------------------------- #
# Vorab-Prüfungen
# --------------------------------------------------------------------------- #

[ "$(id -u)" -eq 0 ] || die "Bitte mit sudo ausführen:  sudo bash $0"
command -v apt-get >/dev/null || die "Dieses Skript ist für Ubuntu/Debian (apt) gedacht."
command -v systemctl >/dev/null || die "systemd wurde nicht gefunden."
[ -f "$SRC_DIR/patchpost/__main__.py" ] || die "Kein PatchPost-Code in $SRC_DIR gefunden. Liegt install.sh im Ordner deploy/ des Pakets?"

FIRST_INSTALL=1
if [ -f "$UNIT_FILE" ]; then FIRST_INSTALL=0; fi

if [ "$FIRST_INSTALL" -eq 1 ]; then
    echo
    warn "Wichtig: Der Bot darf nur an EINEM Ort laufen."
    warn "Läuft PatchPost noch auf deinem Windows-PC, reagieren beide auf jeden Befehl"
    warn "und neue Patch Notes werden doppelt gepostet."
    confirm "Ist der Bot auf dem PC beendet?" || die "Abgebrochen. Beende zuerst den Bot auf dem PC (Strg+C) und starte das Skript erneut."
fi

# --------------------------------------------------------------------------- #
# 1. Pakete
# --------------------------------------------------------------------------- #

info "Systempakete installieren (python3, venv, pip, rsync)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq python3 python3-venv python3-pip rsync >/dev/null

python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' \
    || die "Python $(python3 -V 2>&1) ist zu alt – PatchPost braucht mindestens 3.10 (Ubuntu 22.04 oder neuer)."
ok "$(python3 -V)"

# --------------------------------------------------------------------------- #
# 2. Benutzer
# --------------------------------------------------------------------------- #

if id -u "$APP_USER" >/dev/null 2>&1; then
    ok "Benutzer $APP_USER existiert bereits"
else
    info "Systembenutzer $APP_USER anlegen"
    useradd --system --home-dir "$INSTALL_DIR" --no-create-home --shell /usr/sbin/nologin "$APP_USER"
fi

# Laufenden Dienst für das Update anhalten
if systemctl is-active --quiet "$SERVICE"; then
    info "Laufenden Dienst für das Update anhalten"
    systemctl stop "$SERVICE"
fi

mkdir -p "$INSTALL_DIR" "$DATA_DIR"
BACKUP_DIR="$INSTALL_DIR/backups/$(date +%Y%m%d-%H%M%S)"
backup() {
    mkdir -p "$BACKUP_DIR"
    cp -a "$1" "$BACKUP_DIR/"
    ok "Backup: $BACKUP_DIR/$(basename "$1")"
}

# --------------------------------------------------------------------------- #
# 3. Code
# --------------------------------------------------------------------------- #

info "Code nach $INSTALL_DIR kopieren"
rsync -a --delete --exclude '__pycache__' "$SRC_DIR/patchpost/" "$INSTALL_DIR/patchpost/"
for f in requirements.txt README.md LICENSE .env.example; do
    if [ -f "$SRC_DIR/$f" ]; then cp "$SRC_DIR/$f" "$INSTALL_DIR/"; fi
done
ok "Code aktualisiert"

# --------------------------------------------------------------------------- #
# 4. Daten importieren
# --------------------------------------------------------------------------- #

NEED_TOKEN=0

info "Einstellungen (.env)"
if [ -f "$SRC_DIR/.env" ]; then
    if [ ! -f "$INSTALL_DIR/.env" ]; then
        cp "$SRC_DIR/.env" "$INSTALL_DIR/.env"
        ok ".env aus dem Export übernommen"
    elif [ "$FORCE_IMPORT" -eq 1 ]; then
        backup "$INSTALL_DIR/.env"
        cp "$SRC_DIR/.env" "$INSTALL_DIR/.env"
        ok ".env aus dem Export übernommen (--force-import)"
    else
        ok "Vorhandene .env auf dem Server bleibt (mit --force-import überschreiben)"
    fi
elif [ ! -f "$INSTALL_DIR/.env" ]; then
    cp "$INSTALL_DIR/.env.example" "$INSTALL_DIR/.env"
    warn "Keine .env im Paket – Vorlage angelegt."
fi
# Windows-Zeilenenden entfernen
sed -i 's/\r$//' "$INSTALL_DIR/.env"
grep -Eq '^[[:space:]]*DISCORD_TOKEN[[:space:]]*=[[:space:]]*[^[:space:]]+' "$INSTALL_DIR/.env" || NEED_TOKEN=1

info "Datenbank (Abos)"
if [ -f "$SRC_DIR/patchpost.db" ]; then
    if [ ! -f "$DATA_DIR/patchpost.db" ]; then
        cp "$SRC_DIR/patchpost.db" "$DATA_DIR/patchpost.db"
        ok "Datenbank aus dem Export übernommen"
    elif [ "$FORCE_IMPORT" -eq 1 ]; then
        backup "$DATA_DIR/patchpost.db"
        cp "$SRC_DIR/patchpost.db" "$DATA_DIR/patchpost.db"
        ok "Datenbank aus dem Export übernommen (--force-import)"
    else
        ok "Vorhandene Datenbank auf dem Server bleibt (mit --force-import überschreiben)"
    fi
fi
if [ -f "$DATA_DIR/patchpost.db" ]; then
    SUBS=$(python3 -c "import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute('select count(*) from subscriptions').fetchone()[0])" "$DATA_DIR/patchpost.db" 2>/dev/null || echo "?")
    ok "Abos in der Datenbank: $SUBS"
else
    ok "Noch keine Datenbank – wird beim ersten Start angelegt"
fi

# --------------------------------------------------------------------------- #
# 5. Python-Umgebung
# --------------------------------------------------------------------------- #

info "Python-Umgebung einrichten"
if [ ! -x "$INSTALL_DIR/venv/bin/python" ] || ! "$INSTALL_DIR/venv/bin/python" -c 'import sys' 2>/dev/null; then
    rm -rf "$INSTALL_DIR/venv"
    python3 -m venv "$INSTALL_DIR/venv"
fi
"$INSTALL_DIR/venv/bin/pip" install -q --disable-pip-version-check --upgrade pip
"$INSTALL_DIR/venv/bin/pip" install -q --disable-pip-version-check -r "$INSTALL_DIR/requirements.txt"
ok "Pakete installiert"

# Rechte: nur der Bot-Benutzer darf Token und Daten lesen
chown -R "$APP_USER:$APP_USER" "$INSTALL_DIR"
chmod 750 "$INSTALL_DIR" "$DATA_DIR"
chmod 600 "$INSTALL_DIR/.env"
if [ -d "$INSTALL_DIR/backups" ]; then chmod -R go-rwx "$INSTALL_DIR/backups"; fi

# --------------------------------------------------------------------------- #
# 6. systemd-Dienst
# --------------------------------------------------------------------------- #

info "systemd-Dienst einrichten"
cat > "$UNIT_FILE" <<EOF
[Unit]
Description=PatchPost - Discord-Bot für Patch Notes
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APP_USER
Group=$APP_USER
WorkingDirectory=$INSTALL_DIR
# Datenbank im Datenordner (hat Vorrang vor DB_PATH in der .env)
Environment=DB_PATH=$DATA_DIR/patchpost.db
Environment=PYTHONUNBUFFERED=1
Environment=PYTHONDONTWRITEBYTECODE=1
ExecStart=$INSTALL_DIR/venv/bin/python -m patchpost
Restart=on-failure
RestartSec=15

# Absicherung: der Bot darf nur in seinen Datenordner schreiben
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=$DATA_DIR

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --quiet "$SERVICE"
ok "Dienst $SERVICE eingerichtet (startet automatisch beim Booten)"

if [ "$NEED_TOKEN" -eq 1 ]; then
    echo
    warn "In $INSTALL_DIR/.env fehlt noch der DISCORD_TOKEN. Trag ihn ein und starte dann den Bot:"
    echo "      sudo nano $INSTALL_DIR/.env"
    echo "      sudo systemctl start $SERVICE"
    exit 0
fi

info "Bot starten"
systemctl restart "$SERVICE"
sleep 8
if systemctl is-active --quiet "$SERVICE"; then
    echo
    journalctl -u "$SERVICE" -n 5 --no-pager -o cat || true
    echo
    ok "PatchPost läuft!"
    echo
    echo "Nützliche Befehle:"
    echo "  Logs live ansehen:   sudo journalctl -u $SERVICE -f"
    echo "  Status:              sudo systemctl status $SERVICE"
    echo "  Neu starten:         sudo systemctl restart $SERVICE"
    echo "  Stoppen:             sudo systemctl stop $SERVICE"
    echo "  Einstellungen:       sudo nano $INSTALL_DIR/.env   (danach neu starten)"
    echo
    warn "Lösch das Export-Paket jetzt, es enthält deinen Bot-Token:  rm -r ~/patchpost-export ~/patchpost-export.tar.gz"
else
    echo
    journalctl -u "$SERVICE" -n 30 --no-pager -o cat || true
    die "Der Bot ist nicht gestartet – siehe Log oben."
fi
