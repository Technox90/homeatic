#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

STAMP="$(date +%d-%m-%H-%M)"
LOGDIR="/home/diagnose"
BACKUPDIR="/home/backups"
LOG="${LOGDIR}/pulse-security-repair-v87-${STAMP}.txt"

mkdir -p "$LOGDIR" "$BACKUPDIR"

if [[ -e "$LOG" ]]; then
    N=2
    while [[ -e "${LOGDIR}/pulse-security-repair-v87-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOG="${LOGDIR}/pulse-security-repair-v87-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOG") 2>&1

find_pulse_ct() {
    local id host

    while read -r id; do
        [[ "$id" =~ ^[0-9]+$ ]] || continue

        host="$(
            pct config "$id" 2>/dev/null |
            awk -F': ' '/^hostname:/ {print $2; exit}'
        )"

        if [[ "$host" == "pulse" ]]; then
            echo "$id"
            return 0
        fi
    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')

    return 1
}

CTID="$(find_pulse_ct || true)"

[[ -n "$CTID" ]] || {
    echo "FEHLER: Kein LXC mit Hostname 'pulse' gefunden."
    exit 1
}

if ! pct status "$CTID" | grep -q "status: running"; then
    pct start "$CTID"
    sleep 5
fi

IP="$(
    pct config "$CTID" |
    awk -F'ip=' '/^net0:/ {
        split($2,a,",");
        split(a[1],b,"/");
        print b[1];
        exit
    }'
)"

[[ -n "$IP" ]] || {
    echo "FEHLER: Pulse-IP konnte nicht ermittelt werden."
    exit 1
}

BACKUP="${BACKUPDIR}/pulse-ct${CTID}-v87-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"

pct exec "$CTID" -- bash -lc '
tar -C / -czf /tmp/pulse-v86-backup.tgz \
    etc/pulse \
    etc/systemd/system/pulse.service \
    2>/dev/null || true
'
pct pull "$CTID" /tmp/pulse-v86-backup.tgz "$BACKUP/pulse-v86-backup.tgz" >/dev/null 2>&1 || true
pct exec "$CTID" -- rm -f /tmp/pulse-v86-backup.tgz 2>/dev/null || true

echo "============================================================"
echo " PULSE SECURITY REPAIR V87"
echo "============================================================"
echo "CT: $CTID"
echo "IP: $IP"
echo
echo "V85/V86-Ursache:"
echo "  /etc/pulse/.env wurde root:root 0600 angelegt."
echo "  pulse.service läuft aber als Benutzer 'pulse'."
echo "  Dadurch konnte das Security-Setup nicht zuverlässig gespeichert werden.
  Zusätzlich prüfte V86 danach fälschlich Port 80 statt den nativen Pulse-Port 7655."
echo
echo "Backup:"
echo "  $BACKUP"
echo

ADMIN_USER="admin"

read -rsp "Neues Pulse Admin-Passwort (ENTER = automatisch): " ADMIN_PASS
echo

if [[ -z "$ADMIN_PASS" ]]; then
    ADMIN_PASS="$(
        python3 - <<'PY'
import secrets
alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%_-"
print("".join(secrets.choice(alphabet) for _ in range(24)))
PY
    )"
    echo "Starkes Admin-Passwort automatisch erzeugt."
fi

[[ ${#ADMIN_PASS} -ge 8 ]] || {
    echo "FEHLER: Passwort muss mindestens 8 Zeichen lang sein."
    exit 1
}

API_TOKEN="$(
    openssl rand -hex 32
)"

pct exec "$CTID" -- bash -s -- \
    "$IP" \
    "$ADMIN_USER" \
    "$ADMIN_PASS" \
    "$API_TOKEN" "$(timedatectl show -p Timezone --value)" <<'EOS'
set -Eeuo pipefail

HOST_TIMEZONE="$5"
IP="$1"
ADMIN_USER="$2"
ADMIN_PASS="$3"
API_TOKEN="$4"

DATA_DIR="/etc/pulse"
ENV_FILE="${DATA_DIR}/.env"
SERVICE="pulse.service"

SERVICE_USER="$(
    systemctl show "$SERVICE" -p User --value 2>/dev/null || true
)"
SERVICE_GROUP="$(
    systemctl show "$SERVICE" -p Group --value 2>/dev/null || true
)"

SERVICE_USER="${SERVICE_USER:-pulse}"
SERVICE_GROUP="${SERVICE_GROUP:-pulse}"

mkdir -p "$DATA_DIR"

# Erst Besitzrechte der gesamten Pulse-Konfiguration reparieren.
if id "$SERVICE_USER" >/dev/null 2>&1; then
    chown -R "$SERVICE_USER:$SERVICE_GROUP" "$DATA_DIR"
fi

chmod 700 "$DATA_DIR"

touch "$ENV_FILE"

sed -i \
    -e '/^PULSE_AUTH_USER=/d' \
    -e '/^PULSE_AUTH_PASS=/d' \
    -e '/^API_TOKENS=/d' \
    -e '/^API_TOKEN=/d' \
    -e '/^PULSE_PUBLIC_URL=/d' \
    -e '/^ALLOWED_ORIGINS=/d' \
    -e '/^FRONTEND_PORT=/d' \
    -e '/^BIND_ADDRESS=/d' \
    "$ENV_FILE"

cat >> "$ENV_FILE" <<EOF
PULSE_AUTH_USER=${ADMIN_USER}
PULSE_AUTH_PASS=${ADMIN_PASS}
API_TOKENS=${API_TOKEN}
PULSE_PUBLIC_URL=http://${IP}:7655
ALLOWED_ORIGINS=http://${IP}:7655
FRONTEND_PORT=7655
BIND_ADDRESS=0.0.0.0
TZ=${HOST_TIMEZONE}
EOF

if id "$SERVICE_USER" >/dev/null 2>&1; then
    chown -R "$SERVICE_USER:$SERVICE_GROUP" "$DATA_DIR"
fi

chmod 700 "$DATA_DIR"
chmod 600 "$ENV_FILE"

systemctl restart "$SERVICE"

for _ in $(seq 1 45); do
    if curl -fsS \
        --connect-timeout 2 \
        --max-time 4 \
        http://127.0.0.1:7655/api/health \
        >/dev/null 2>&1; then
        exit 0
    fi

    sleep 2
done

journalctl -u "$SERVICE" -n 100 --no-pager >&2 || true
exit 1
EOS

echo
echo "Prüfe Pulse nativen Listener auf Port 7655 ..."

LISTEN_CODE="$(
    curl -sS         --connect-timeout 4         --max-time 8         -o /dev/null         -w '%{http_code}'         "http://${IP}:7655/api/health"         2>/dev/null || true
)"

case "$LISTEN_CODE" in
    2??|3??)
        echo "  ✓ Pulse ist direkt auf ${IP}:7655 erreichbar."
        ;;
    *)
        echo "FEHLER: Pulse ist von Proxmox nicht auf ${IP}:7655 erreichbar."
        echo
        echo "Listener im Pulse-LXC:"
        pct exec "$CTID" -- bash -lc             'ss -lntp 2>/dev/null | grep -E "(:7655|pulse)" || true'
        echo
        echo "Pulse Service:"
        pct exec "$CTID" -- systemctl status pulse.service --no-pager -l || true
        echo
        echo "Pulse Journal:"
        pct exec "$CTID" -- journalctl -u pulse.service -n 120 --no-pager || true
        exit 1
        ;;
esac

echo
echo "Prüfe Pulse Admin-Login direkt auf Port 7655 ..."

LOGIN_CODE="$(
    PULSE_URL="http://${IP}:7655" \
    PULSE_USER="$ADMIN_USER" \
    PULSE_PASS="$ADMIN_PASS" \
    python3 <<'PY'
import json
import os
import urllib.error
import urllib.request

url = os.environ["PULSE_URL"].rstrip("/") + "/api/login"

req = urllib.request.Request(
    url,
    data=json.dumps({
        "username": os.environ["PULSE_USER"],
        "password": os.environ["PULSE_PASS"],
        "rememberMe": False,
    }).encode(),
    headers={"Content-Type": "application/json"},
    method="POST",
)

try:
    with urllib.request.urlopen(req, timeout=10) as response:
        print(response.status)
except urllib.error.HTTPError as exc:
    print(exc.code)
PY
)"

case "$LOGIN_CODE" in
    2??)
        echo "  ✓ Admin-Login funktioniert."
        ;;
    *)
        echo "FEHLER: Admin-Login fehlgeschlagen (HTTP $LOGIN_CODE)."
        exit 1
        ;;
esac

echo
echo "Prüfe API-Token an geschütztem Endpoint ..."

TOKEN_CODE="$(
    curl -sS \
        --connect-timeout 4 \
        --max-time 10 \
        -o /dev/null \
        -w '%{http_code}' \
        -H "X-API-Token: ${API_TOKEN}" \
        "http://${IP}:7655/api/state/summary" \
        2>/dev/null || true
)"

install -d -m 0700 -o root -g root /root/passwort
STAMP_SEC="$(date +%Y%m%d-%H%M%S)"
PWFILE_ADMIN="/root/passwort/pulse-admin-pw-${STAMP_SEC}.txt"
PWFILE_TOKEN="/root/passwort/pulse-api-token-pw-${STAMP_SEC}.txt"

umask 077
cat > "$PWFILE_ADMIN" <<EOF
Komponente: Pulse Admin
Erstellt: $(date '+%d.%m.%Y %H:%M:%S')
CT-ID: $CTID
Web: http://${IP}/
Benutzer: ${ADMIN_USER}

Secret:
${ADMIN_PASS}
EOF

cat > "$PWFILE_TOKEN" <<EOF
Komponente: Pulse API Token
Erstellt: $(date '+%d.%m.%Y %H:%M:%S')
CT-ID: $CTID
API-Token Test HTTP: ${TOKEN_CODE}

Secret:
${API_TOKEN}
EOF
chmod 600 "$PWFILE_ADMIN" "$PWFILE_TOKEN"

echo
echo "============================================================"
echo " REPARATUR ABGESCHLOSSEN"
echo "============================================================"
echo "Web (direkt):"
echo "  http://${IP}:7655/"
echo
echo "Port 80 ist nur verfügbar, wenn der Master-Reverse-Proxy"
echo "für Pulse bereits eingerichtet wurde."
echo
echo "Admin:"
echo "  ${ADMIN_USER}"
echo
echo "Passwort:"
echo "  ${ADMIN_PASS}"
echo
echo "API-Token Test:"
case "$TOKEN_CODE" in
    2??)
        echo "  ✓ gültig (HTTP $TOKEN_CODE)"
        ;;
    *)
        echo "  ! noch nicht als Managed Token aktiv (HTTP ${TOKEN_CODE:-kein Code})"
        echo "  Pulse selbst funktioniert trotzdem."
        echo "  Falls nötig: Settings → Security → API Tokens → New token"
        ;;
esac
echo
echo "Gespeichert:"
echo "  $PWFILE_ADMIN"
echo "  $PWFILE_TOKEN"
echo
echo "Log:"
echo "  $LOG"
