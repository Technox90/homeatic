#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-router-top-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-router-top-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-router-top-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

INDEX="/opt/dashboard/static/index.html"
LINKS="/var/lib/pve-sensor-dashboard-web/links.json"
BACKUP="/home/backups/pve-dashboard-router-top-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX nicht gefunden."
    exit 1
}

ROUTER_IP="$(
    ip -4 route show default 2>/dev/null |
    awk '{print $3; exit}'
)"
ROUTER_IP="${ROUTER_IP:-192.168.178.1}"
ROUTER_URL="http://${ROUTER_IP}/"

echo "============================================================"
echo " DASHBOARD - FRITZ!BOX / ROUTER GANZ OBEN"
echo "============================================================"
echo
echo "Router-IP:"
echo "  $ROUTER_IP"
echo
echo "URL:"
echo "  $ROUTER_URL"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$LINKS" ]] && cp -a "$LINKS" "$BACKUP/links.json"

ROUTER_IP="$ROUTER_IP" python3 - "$INDEX" "$LINKS" <<'PY'
from pathlib import Path
import json
import os
import re
import sys

index_path = Path(sys.argv[1])
links_path = Path(sys.argv[2])
router_ip = os.environ["ROUTER_IP"].strip()
router_url = "http://{}/".format(router_ip)

text = index_path.read_text(encoding="utf-8")

marker = "<!-- PVE_ROUTER_TOP_V1 -->"

router_block = (
    "\n"
    "  " + marker + "\n"
    '  <div class="navSection">Router</div>\n'
    "\n"
    '  <a class="navLink" href="' + router_url + '" target="_blank" rel="noopener noreferrer">\n'
    '    <span class="navIcon">FB</span>\n'
    '    <span class="navText">\n'
    '      <div class="navName">Fritz!Box / Router</div>\n'
    '      <div class="navUrl">' + router_url + '</div>\n'
    '    </span>\n'
    '  </a>\n'
)

if marker in text:
    pattern = re.compile(
        r'\s*<!-- PVE_ROUTER_TOP_V1 -->.*?'
        r'(?=\s*<div class="navSection">Dashboard</div>)',
        re.S,
    )

    text, count = pattern.subn(
        lambda _m: router_block + "\n",
        text,
        count=1,
    )

    if count != 1:
        raise SystemExit(
            "FEHLER: Vorhandener Router-Block konnte nicht aktualisiert werden."
        )
else:
    anchor = '  <div class="navSection">Dashboard</div>\n'

    if anchor not in text:
        raise SystemExit(
            "FEHLER: Dashboard-Menüanker wurde nicht gefunden."
        )

    text = text.replace(
        anchor,
        router_block + "\n" + anchor,
        1,
    )

# Router innerhalb der dynamischen Dienste-Liste ausblenden,
# damit er nicht doppelt angezeigt wird.
render_start = text.find("function renderServiceLinks(){")

if render_start < 0:
    raise SystemExit(
        "FEHLER: renderServiceLinks() wurde nicht gefunden."
    )

render_end = text.find(
    "\n}\n\nasync function loadServiceLinks",
    render_start,
)

if render_end < 0:
    raise SystemExit(
        "FEHLER: Ende von renderServiceLinks() wurde nicht gefunden."
    )

render = text[render_start:render_end]

if "serviceLinks.filter(item=>item.id!=='router').forEach(item=>" not in render:
    if "serviceLinks.forEach(item=>{" not in render:
        raise SystemExit(
            "FEHLER: Dienste-Rendering konnte nicht angepasst werden."
        )

    render = render.replace(
        "serviceLinks.forEach(item=>{",
        "serviceLinks.filter(item=>item.id!=='router').forEach(item=>{",
        1,
    )

text = text[:render_start] + render + text[render_end:]

index_path.write_text(text, encoding="utf-8")

# Router zusätzlich in links.json als Systemeintrag hinterlegen.
try:
    if links_path.exists():
        data = json.loads(
            links_path.read_text(encoding="utf-8")
        )
    else:
        data = []
except Exception:
    data = []

if not isinstance(data, list):
    data = []

rest = []

for item in data:
    if not isinstance(item, dict):
        continue

    if str(item.get("id", "")).strip() == "router":
        continue

    rest.append(item)

router = {
    "id": "router",
    "name": "Fritz!Box / Router",
    "url": router_url,
    "target": "new",
}

links_path.parent.mkdir(
    parents=True,
    exist_ok=True,
)

links_path.write_text(
    json.dumps(
        [router] + rest,
        ensure_ascii=False,
        indent=2,
    ) + "\n",
    encoding="utf-8",
)

print(
    "[OK] Fritz!Box / Router fest ganz oben: "
    + router_url
)
print(
    "[OK] Router wird in der dynamischen Dienste-Liste "
    "nicht doppelt angezeigt."
)
PY

if getent passwd pve-monitor >/dev/null 2>&1; then
    chown pve-monitor:pve-monitor "$LINKS" 2>/dev/null || true
    chmod 600 "$LINKS" 2>/dev/null || true
fi

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "API-Linkliste:"
curl -fsS http://127.0.0.1:9105/api/links | python3 -m json.tool || true

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Im Server-Menü steht jetzt GANZ OBEN:"
echo
echo "  Fritz!Box / Router"
echo "  $ROUTER_URL"
echo
echo "Danach folgen:"
echo "  Dashboard"
echo "  Dienste"
echo
echo "Browser bitte einmal hart neu laden:"
echo "  STRG + F5"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
