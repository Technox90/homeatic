#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

find_ct() {
    local id host
    while read -r id; do
        [[ "$id" =~ ^[0-9]+$ ]] || continue
        host="$(pct config "$id" 2>/dev/null | awk -F': ' '/^hostname:/ {print $2; exit}')"
        if [[ "$host" == "pihole" ]]; then
            echo "$id"
            return 0
        fi
    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')
    return 1
}

CTID="$(find_ct || true)"
[[ -n "$CTID" ]] || {
    echo "FEHLER: Pi-hole LXC nicht gefunden."
    exit 1
}

if ! pct status "$CTID" | grep -q "status: running"; then
    pct start "$CTID"
    sleep 5
fi

PIHOLE_IP="$(
    pct config "$CTID" |
    awk -F'ip=' '/^net0:/ {
        split($2,a,",");
        split(a[1],b,"/");
        print b[1];
        exit
    }'
)"

[[ -n "$PIHOLE_IP" ]] || {
    echo "FEHLER: Pi-hole IP konnte nicht ermittelt werden."
    exit 1
}

ADMIN_PASS="$(
    pct exec "$CTID" -- python3 - <<'PY'
from pathlib import Path
import re

path = Path("/opt/pihole/docker-compose.yml")
if not path.exists():
    raise SystemExit(1)

text = path.read_text(encoding="utf-8")
m = re.search(
    r'FTLCONF_webserver_api_password:\s*["\']?([^"\'\n]*)',
    text,
)
if not m or not m.group(1):
    raise SystemExit(2)

print(m.group(1).strip())
PY
)" || true

if [[ -z "$ADMIN_PASS" ]]; then
    echo "FEHLER: Kein aktives Web/API-Passwort in docker-compose.yml gefunden."
    echo "Zuerst ausführen: pihole-reset-password"
    exit 1
fi

echo "Erzeuge neues Home-Assistant App-Passwort ..."

APP_PASS="$(
    PIHOLE_URL="http://${PIHOLE_IP}" \
    PIHOLE_ADMIN_PASS="$ADMIN_PASS" \
    python3 <<'PY'
import json
import os
import urllib.error
import urllib.request

base = os.environ["PIHOLE_URL"].rstrip("/")
admin = os.environ["PIHOLE_ADMIN_PASS"]

def req(method, path, payload=None, sid=None):
    data = None
    headers = {
        "Accept": "application/json",
        "User-Agent": "Proxmox-Pi-hole-Auth-V84/1.0",
    }
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    if sid:
        headers["X-FTL-SID"] = sid

    request = urllib.request.Request(
        base + path,
        data=data,
        headers=headers,
        method=method,
    )

    try:
        with urllib.request.urlopen(request, timeout=12) as response:
            return json.loads(response.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        body = exc.read().decode(errors="replace")
        raise RuntimeError(f"HTTP {exc.code}: {body[:500]}") from exc

auth = req("POST", "/api/auth", {"password": admin})
session = auth.get("session") or {}
sid = session.get("sid")
if not session.get("valid") or not sid:
    raise RuntimeError("Web/API-Passwort liefert keine echte Pi-hole SID.")

generated = req("GET", "/api/auth/app", sid=sid).get("app") or {}
password = generated.get("password")
app_hash = generated.get("hash")

if not password or not app_hash:
    raise RuntimeError("Pi-hole lieferte kein App-Passwort/Hash.")

req(
    "PATCH",
    "/api/config",
    {"config": {"webserver": {"api": {
        "app_pwhash": app_hash,
        "app_sudo": False,
    }}}},
    sid=sid,
)

# Pi-hole schützt den Login vor zu schnellen Folgelogins.
# Daher kurz warten und bei Bedarf kontrolliert erneut versuchen.
import time

last_error = None

for _ in range(4):
    time.sleep(2)

    try:
        verify = req(
            "POST",
            "/api/auth",
            {"password": password},
        )

        vs = verify.get("session") or {}

        if vs.get("valid") and vs.get("sid"):
            print(password)
            break

        last_error = RuntimeError(
            "App-Passwort liefert keine gültige SID."
        )

    except Exception as exc:
        last_error = exc
else:
    raise RuntimeError(
        f"App-Passwort-Verifikation fehlgeschlagen: {last_error}"
    )
PY
)"

STAMP="$(date +%Y%m%d-%H%M%S)"
install -d -m 0700 -o root -g root /root/passwort
FILE="/root/passwort/pihole-home-assistant-app-pw-${STAMP}.txt"
N=2
while [[ -e "$FILE" ]]; do
    FILE="/root/passwort/pihole-home-assistant-app-pw-${STAMP}-${N}.txt"
    N=$((N + 1))
done

umask 077
cat > "$FILE" <<EOF
============================================================
 PI-HOLE · HOME ASSISTANT
============================================================
Erstellt: $(date '+%d.%m.%Y %H:%M:%S')
CT-ID: $CTID
Pi-hole: http://${PIHOLE_IP}/admin

Home Assistant Pi-hole Integration:
Host: ${PIHOLE_IP}
Port: 80
Location: /admin
App-Passwort/API-Schlüssel: ${APP_PASS}
SSL verwenden: AUS
SSL prüfen: AUS
EOF
chmod 600 "$FILE"

echo
echo "============================================================"
echo " HOME-ASSISTANT APP-PASSWORT ERZEUGT"
echo "============================================================"
echo "Host:       $PIHOLE_IP"
echo "Port:       80"
echo "Location:   /admin"
echo "SSL:        AUS"
echo
echo "App-Passwort:"
echo "  $APP_PASS"
echo
echo "Gespeichert:"
echo "  $FILE"
