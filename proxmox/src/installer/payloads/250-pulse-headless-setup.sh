set -Eeuo pipefail

PULSE_IP="$1"
ADMIN_USER="$2"
ADMIN_PASS="$3"
API_TOKEN="$4"
DISCOVERY_SUBNET="$5"
HOST_TIMEZONE="$6"

DATA_DIR="/etc/pulse"
ENV_FILE="${DATA_DIR}/.env"
SERVICE="pulse.service"

# Aktuelle Community-Scripts-Installation:
#   User=pulse
#   PULSE_DATA_DIR=/etc/pulse
#   kein systemd EnvironmentFile=
#
# Pulse selbst liest ${PULSE_DATA_DIR}/.env. V85 legte die Datei zwar dort an,
# aber root:root 0600. Da pulse.service als User=pulse läuft, konnte Pulse diese
# Datei weder zuverlässig lesen noch im Security-Setup aktualisieren.
SERVICE_USER="$(
    systemctl show "$SERVICE" -p User --value 2>/dev/null || true
)"
SERVICE_GROUP="$(
    systemctl show "$SERVICE" -p Group --value 2>/dev/null || true
)"

SERVICE_USER="${SERVICE_USER:-pulse}"
SERVICE_GROUP="${SERVICE_GROUP:-pulse}"

mkdir -p "$DATA_DIR"

if id "$SERVICE_USER" >/dev/null 2>&1; then
    chown "$SERVICE_USER:$SERVICE_GROUP" "$DATA_DIR"
fi

chmod 700 "$DATA_DIR"

touch "$ENV_FILE"

# Nur vom Master verwaltete Werte austauschen.
sed -i \
    -e '/^PULSE_AUTH_USER=/d' \
    -e '/^PULSE_AUTH_PASS=/d' \
    -e '/^API_TOKENS=/d' \
    -e '/^API_TOKEN=/d' \
    -e '/^PULSE_PUBLIC_URL=/d' \
    -e '/^ALLOWED_ORIGINS=/d' \
    -e '/^PULSE_TRUSTED_PROXY_CIDRS=/d' \
    -e '/^DISCOVERY_SUBNET=/d' \
    -e '/^FRONTEND_PORT=/d' \
    -e '/^BIND_ADDRESS=/d' \
    -e '/^TZ=/d' \
    "$ENV_FILE"

cat >> "$ENV_FILE" <<EOF
PULSE_AUTH_USER=${ADMIN_USER}
PULSE_AUTH_PASS=${ADMIN_PASS}
API_TOKENS=${API_TOKEN}
PULSE_PUBLIC_URL=http://${PULSE_IP}
ALLOWED_ORIGINS=http://${PULSE_IP}
PULSE_TRUSTED_PROXY_CIDRS=127.0.0.1/32
DISCOVERY_SUBNET=${DISCOVERY_SUBNET}
FRONTEND_PORT=7655
BIND_ADDRESS=0.0.0.0
TZ=${HOST_TIMEZONE}
EOF

if id "$SERVICE_USER" >/dev/null 2>&1; then
    chown "$SERVICE_USER:$SERVICE_GROUP" "$ENV_FILE"

    # Bereits durch einen fehlgeschlagenen First-Run erzeugte Security-Dateien
    # müssen ebenfalls vom Pulse-Dienst beschreibbar sein.
    chown -R "$SERVICE_USER:$SERVICE_GROUP" "$DATA_DIR"
fi

chmod 700 "$DATA_DIR"
chmod 600 "$ENV_FILE"

systemctl daemon-reload
systemctl restart "$SERVICE"

# Auf die öffentliche Health-API warten.
for _ in $(seq 1 60); do
    code="$(
        curl -sS \
            --connect-timeout 2 \
            --max-time 4 \
            -o /dev/null \
            -w '%{http_code}' \
            http://127.0.0.1:7655/api/health \
            2>/dev/null || true
    )"

    case "$code" in
        2??|3??)
            break
            ;;
    esac

    sleep 2
done

code="$(
    curl -sS \
        --connect-timeout 2 \
        --max-time 4 \
        -o /dev/null \
        -w '%{http_code}' \
        http://127.0.0.1:7655/api/health \
        2>/dev/null || true
)"

case "$code" in
    2??|3??)
        ;;
    *)
        echo "FEHLER: Pulse API wurde nach Security-Konfiguration nicht erreichbar." >&2
        echo "--- Listener ---" >&2
        ss -lntp 2>/dev/null | grep -E '(:7655|pulse)' >&2 || true
        echo "--- Service ---" >&2
        systemctl status "$SERVICE" --no-pager -l >&2 || true
        echo "--- Journal ---" >&2
        journalctl -u "$SERVICE" -n 120 --no-pager >&2 || true
        exit 1
        ;;
esac

# Wirklich prüfen, ob Benutzer/Passwort akzeptiert werden.
LOGIN_JSON="$(
    python3 - \
        "$ADMIN_USER" \
        "$ADMIN_PASS" <<'PY'
import json
import sys
print(json.dumps({
    "username": sys.argv[1],
    "password": sys.argv[2],
    "rememberMe": False,
}))
PY
)"

LOGIN_CODE="$(
    curl -sS \
        --connect-timeout 3 \
        --max-time 8 \
        -o /tmp/pulse-login-v86.json \
        -w '%{http_code}' \
        -H 'Content-Type: application/json' \
        -X POST \
        --data "$LOGIN_JSON" \
        http://127.0.0.1:7655/api/login \
        2>/dev/null || true
)"

case "$LOGIN_CODE" in
    2??)
        echo "[OK] Pulse Admin-Authentifizierung funktioniert."
        ;;
    *)
        echo "FEHLER: Pulse Admin-Login fehlgeschlagen (HTTP ${LOGIN_CODE:-kein Code})." >&2
        cat /tmp/pulse-login-v86.json >&2 2>/dev/null || true
        journalctl -u "$SERVICE" -n 80 --no-pager >&2 || true
        rm -f /tmp/pulse-login-v86.json
        exit 1
        ;;
esac

rm -f /tmp/pulse-login-v86.json

echo "[OK] Pulse Security-Dateien gehören ${SERVICE_USER}:${SERVICE_GROUP}."
