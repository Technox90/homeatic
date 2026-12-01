#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

find_pihole_ct() {
    local id host

    while read -r id; do
        [[ "$id" =~ ^[0-9]+$ ]] || continue

        host="$(
            pct config "$id" 2>/dev/null |
            awk -F': ' '/^hostname:/ {print $2; exit}'
        )"

        if [[ "$host" == "pihole" ]]; then
            echo "$id"
            return 0
        fi
    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')

    return 1
}

random_password() {
    python3 - <<'PY'
import secrets
alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%_-"
print("".join(secrets.choice(alphabet) for _ in range(24)))
PY
}

new_pw_file() {
    local stamp file nr
    install -d -m 0700 -o root -g root /root/passwort
    stamp="$(date +%Y%m%d-%H%M%S)"
    file="/root/passwort/pihole-web-api-pw-${stamp}.txt"

    if [[ -e "$file" ]]; then
        nr=2
        while [[ -e "/root/passwort/pihole-web-api-pw-${stamp}-${nr}.txt" ]]; do
            nr=$((nr + 1))
        done
        file="/root/passwort/pihole-web-api-pw-${stamp}-${nr}.txt"
    fi

    printf '%s\n' "$file"
}

clear 2>/dev/null || true

echo "============================================================"
echo " PI-HOLE WEB/API-PASSWORT"
echo "============================================================"
echo

CTID="$(find_pihole_ct || true)"

if [[ -z "$CTID" ]]; then
    echo "FEHLER: Kein LXC mit hostname 'pihole' gefunden."
    pct list || true
    exit 1
fi

if ! pct status "$CTID" | grep -q "status: running"; then
    echo "Starte CT $CTID ..."
    pct start "$CTID"
    sleep 5
fi

COMPOSE="/opt/pihole/docker-compose.yml"

pct exec "$CTID" -- test -f "$COMPOSE" || {
    echo "FEHLER: $COMPOSE wurde nicht gefunden."
    exit 1
}

echo "Pi-hole:"
echo "  CT-ID: $CTID"
echo
echo "Neues Passwort eingeben."
echo "ENTER = automatisch starkes Passwort erzeugen."
echo

read -rsp "Neues Pi-hole Web/API-Passwort: " NEW_PASS
echo

if [[ -z "$NEW_PASS" ]]; then
    NEW_PASS="$(random_password)"
    echo "Zufälliges Passwort wurde erzeugt."
else
    read -rsp "Passwort wiederholen: " NEW_PASS_2
    echo

    [[ "$NEW_PASS" == "$NEW_PASS_2" ]] || {
        echo "FEHLER: Passwörter stimmen nicht überein."
        exit 1
    }

    unset NEW_PASS_2
fi

[[ ${#NEW_PASS} -ge 6 ]] || {
    echo "FEHLER: Passwort muss mindestens 6 Zeichen lang sein."
    exit 1
}

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/home/backups/pihole-compose-ct${CTID}-pw-v84-${STAMP}.yml"
mkdir -p /home/backups

pct exec "$CTID" -- cat "$COMPOSE" > "$BACKUP"
chmod 600 "$BACKUP"

echo
echo "Aktualisiere Docker-Compose ..."

pct exec "$CTID" -- env PIHOLE_NEW_PASSWORD="$NEW_PASS" python3 - <<'PY'
from pathlib import Path
import os

password = os.environ["PIHOLE_NEW_PASSWORD"]
path = Path("/opt/pihole/docker-compose.yml")

lines = path.read_text(encoding="utf-8").splitlines()
out = []
found = False

safe = password.replace("\\", "\\\\").replace('"', '\\"')

for line in lines:
    stripped = line.strip()
    indent = line[:len(line) - len(line.lstrip())]

    if stripped.startswith("FTLCONF_webserver_api_password:"):
        out.append(
            f'{indent}FTLCONF_webserver_api_password: "{safe}"'
        )
        found = True
    elif stripped.startswith("PIHOLE_PASSWORD:"):
        # V113: Exporter verwendet dasselbe Pi-hole Web/API-Passwort.
        out.append(
            f'{indent}PIHOLE_PASSWORD: "{safe}"'
        )
    else:
        out.append(line)

if not found:
    raise SystemExit(
        "FEHLER: FTLCONF_webserver_api_password fehlt in docker-compose.yml."
    )

path.write_text(
    "\n".join(out) + "\n",
    encoding="utf-8",
)
PY

echo
echo "Prüfe Compose-Datei ..."
pct exec "$CTID" -- bash -lc \
    'cd /opt/pihole && docker compose config >/dev/null'

echo "Erstelle Pi-hole Container neu ..."
pct exec "$CTID" -- bash -lc '
    set -Eeuo pipefail
    cd /opt/pihole
    if docker compose config --services | grep -qx pihole-exporter; then
        docker compose up -d --force-recreate pihole pihole-exporter
    else
        docker compose up -d --force-recreate pihole
    fi
'

echo "Warte auf Pi-hole API ..."

PIHOLE_IP="$(
    pct config "$CTID" 2>/dev/null |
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

for i in $(seq 1 30); do
    if curl -fsS \
        --max-time 2 \
        "http://${PIHOLE_IP}/api/info/version" \
        >/dev/null 2>&1; then
        break
    fi

    if (( i == 30 )); then
        echo "FEHLER: Pi-hole API wurde nicht erreichbar."
        pct exec "$CTID" -- docker logs pihole --tail 100 || true
        exit 1
    fi

    sleep 2
done

echo "Verifiziere das neue Passwort ..."

VERIFY="$(
    PIHOLE_URL="http://${PIHOLE_IP}" \
    PIHOLE_PASSWORD="$NEW_PASS" \
    python3 <<'PY'
import json
import os
import urllib.error
import urllib.request

url = os.environ["PIHOLE_URL"].rstrip("/") + "/api/auth"
password = os.environ["PIHOLE_PASSWORD"]

req = urllib.request.Request(
    url,
    data=json.dumps(
        {"password": password}
    ).encode("utf-8"),
    headers={
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": "Proxmox-Pi-hole-V84/1.0",
    },
    method="POST",
)

try:
    with urllib.request.urlopen(req, timeout=10) as response:
        data = json.loads(
            response.read().decode("utf-8") or "{}"
        )
except urllib.error.HTTPError as exc:
    body = exc.read().decode("utf-8", errors="replace")
    raise SystemExit(
        f"HTTP {exc.code}: {body}"
    )

session = data.get("session") or {}

if not session.get("valid") or not session.get("sid"):
    raise SystemExit(
        "Pi-hole meldet keine gültige SID: "
        + json.dumps(data, ensure_ascii=False)
    )

print("OK")
PY
)" || {
    echo
    echo "FEHLER: Neues Passwort wird von Pi-hole nicht akzeptiert."
    echo "Compose-Backup:"
    echo "  $BACKUP"
    exit 1
}

[[ "$VERIFY" == "OK" ]] || {
    echo "FEHLER: Unerwartete Passwortprüfung: $VERIFY"
    exit 1
}

if pct exec "$CTID" -- bash -lc 'cd /opt/pihole && docker compose config --services | grep -qx pihole-exporter' 2>/dev/null; then
    echo "Prüfe Pi-hole Exporter nach Passwortänderung ..."
    for i in $(seq 1 30); do
        if curl -fsS --max-time 3 "http://${PIHOLE_IP}:9617/metrics" 2>/dev/null | grep -q '^pihole_'; then
            break
        fi
        if (( i == 30 )); then
            echo "FEHLER: Pi-hole Exporter akzeptiert das neue Passwort nicht."
            pct exec "$CTID" -- docker logs --tail 100 pihole-exporter || true
            exit 1
        fi
        sleep 2
    done
fi

PASSWORD_FILE="$(new_pw_file)"
umask 077

{
    echo "============================================================"
    echo " PI-HOLE WEB/API-PASSWORT"
    echo "============================================================"
    echo
    echo "Erstellt: $(date '+%d.%m.%Y %H:%M:%S')"
    echo "CT-ID:    $CTID"
    echo "Web:      http://${PIHOLE_IP}/admin"
    echo
    echo "Web/API-Passwort:"
    echo "$NEW_PASS"
    echo
    echo "Home Assistant:"
    echo "  separates App-Passwort verwenden"
    echo "  erzeugen/ersetzen mit: pihole-ha-app-password"
} > "$PASSWORD_FILE"

chmod 600 "$PASSWORD_FILE"

echo
echo "============================================================"
echo " PASSWORT AKTIV UND VERIFIZIERT"
echo "============================================================"
echo "Web:"
echo "  http://${PIHOLE_IP}/admin"
echo
echo "Web/API-Passwort:"
echo "  $NEW_PASS"
echo
echo "Gespeichert:"
echo "  $PASSWORD_FILE"
echo
echo "Compose-Backup:"
echo "  $BACKUP"
echo
echo "Home-Assistant App-Passwort:"
echo "  pihole-ha-app-password"
