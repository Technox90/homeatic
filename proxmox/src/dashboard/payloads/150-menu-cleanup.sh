#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-feste-menuepunkte-entfernen-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-feste-menuepunkte-entfernen-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-feste-menuepunkte-entfernen-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-menue-cleanup-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

echo "============================================================"
echo " DASHBOARD MENÜ - FESTE PUNKTE ENTFERNEN"
echo "============================================================"
echo
echo "Entfernt werden:"
echo "  - ROUTER + fester Fritz!Box-Link"
echo "  - DASHBOARD + Live-Übersicht"
echo
echo "Erhalten bleiben:"
echo "  - dynamische Webseiten"
echo "  - Kategorien"
echo "  - Fritz!Box als normaler/dynamischer Link"
echo "  - ⚙ Einstellungen"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP"
cp -a "$INDEX" "$BACKUP/index.html"

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

before = html

# -------------------------------------------------------------------------
# 1) Fester Router-Block entfernen
# -------------------------------------------------------------------------

router_patterns = [
    # Aktueller Block mit Marker.
    re.compile(
        r'\s*<!--\s*PVE_ROUTER_TOP_V1\s*-->\s*'
        r'<div\s+class=["\']navSection["\']>\s*Router\s*</div>\s*'
        r'<a\b[^>]*class=["\'][^"\']*\bnavLink\b[^"\']*["\'][^>]*>'
        r'.*?'
        r'<div\s+class=["\']navName["\']>\s*Fritz!Box\s*/\s*Router\s*</div>'
        r'.*?'
        r'</a>\s*',
        re.S | re.I,
    ),

    # Fallback ohne Marker.
    re.compile(
        r'\s*<div\s+class=["\']navSection["\']>\s*Router\s*</div>\s*'
        r'<a\b[^>]*class=["\'][^"\']*\bnavLink\b[^"\']*["\'][^>]*>'
        r'.*?'
        r'<div\s+class=["\']navName["\']>\s*Fritz!Box\s*/\s*Router\s*</div>'
        r'.*?'
        r'</a>\s*',
        re.S | re.I,
    ),
]

router_removed = 0

for pattern in router_patterns:
    html, count = pattern.subn(
        "\n",
        html,
        count=1,
    )

    if count:
        router_removed = 1
        break


# -------------------------------------------------------------------------
# 2) Fester Dashboard-/Live-Übersicht-Block entfernen
# -------------------------------------------------------------------------

dashboard_pattern = re.compile(
    r'\s*<div\s+class=["\']navSection["\']>\s*Dashboard\s*</div>\s*'
    r'<a\b[^>]*class=["\'][^"\']*\bnavLink\b[^"\']*["\'][^>]*'
    r'href=["\']/["\'][^>]*>'
    r'.*?'
    r'<div\s+class=["\']navName["\']>\s*Live-Übersicht\s*</div>'
    r'.*?'
    r'</a>\s*',
    re.S | re.I,
)

html, dashboard_removed = dashboard_pattern.subn(
    "\n",
    html,
    count=1,
)


# -------------------------------------------------------------------------
# 3) Falls die feste "Dienste"-Überschrift jetzt direkt oben steht:
#    behalten wir sie vorerst absichtlich.
# -------------------------------------------------------------------------

if not router_removed:
    print(
        "[INFO] Fester Router-Block war bereits entfernt "
        "oder hatte eine unbekannte Variante."
    )
else:
    print("[OK] Fester ROUTER-Block entfernt.")

if not dashboard_removed:
    print(
        "[INFO] Fester Dashboard-Block war bereits entfernt "
        "oder hatte eine unbekannte Variante."
    )
else:
    print("[OK] Fester DASHBOARD-/Live-Übersicht-Block entfernt.")


# -------------------------------------------------------------------------
# 4) Prüfung
# -------------------------------------------------------------------------

fixed_top_router = re.search(
    r'<div\s+class=["\']navSection["\']>\s*Router\s*</div>',
    html,
    re.I,
)

fixed_dashboard = re.search(
    r'<div\s+class=["\']navSection["\']>\s*Dashboard\s*</div>',
    html,
    re.I,
)

fixed_live = re.search(
    r'<div\s+class=["\']navName["\']>\s*Live-Übersicht\s*</div>',
    html,
    re.I,
)

if fixed_top_router:
    raise SystemExit(
        "FEHLER: Fester ROUTER-Bereich ist noch vorhanden."
    )

if fixed_dashboard:
    raise SystemExit(
        "FEHLER: Fester DASHBOARD-Bereich ist noch vorhanden."
    )

if fixed_live:
    raise SystemExit(
        "FEHLER: Feste Live-Übersicht ist noch vorhanden."
    )

if 'id="serviceNavLinks"' not in html:
    raise SystemExit(
        "FEHLER: Dynamischer Webseiten-/Kategorienbereich fehlt."
    )

if "openUnifiedSettings" not in html:
    raise SystemExit(
        "FEHLER: Einstellungen-Funktion fehlt."
    )

if html == before:
    print("[INFO] Keine Änderung nötig; feste Blöcke waren bereits entfernt.")

temp = path.with_suffix(".html.menu-cleanup")
temp.write_text(
    html,
    encoding="utf-8",
)
temp.replace(path)

print("[OK] Dynamischer Kategorienbereich bleibt erhalten.")
print("[OK] Einstellungen bleiben erhalten.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== DIENSTE NEU STARTEN ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 3

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

echo "[OK] pve-sensor-web.service"
echo "[OK] nginx"

echo
echo "===== LIVE-API PRÜFEN ====="

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

echo "[OK] /api/current"

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/categories \
    >/dev/null

echo "[OK] /api/categories"

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Im Seitenmenü sind die festen Bereiche"
echo "ROUTER und DASHBOARD jetzt entfernt."
echo
echo "Übrig bleiben:"
echo "  - deine Kategorien"
echo "  - zugeordnete Webseiten"
echo "  - Webseiten ohne Kategorie"
echo "  - ⚙ Einstellungen"
echo
echo "Browser:"
echo "  STRG + F5"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
