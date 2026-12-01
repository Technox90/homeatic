#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-standard-kategorien-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-standard-kategorien-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-standard-kategorien-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

INDEX="/opt/dashboard/static/index.html"
LINKS="/var/lib/pve-sensor-dashboard-web/links.json"
CATEGORIES="/var/lib/pve-sensor-dashboard-web/categories.json"
BACKUP="/home/backups/pve-dashboard-standard-kategorien-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

[[ -f "$LINKS" ]] || {
    echo "FEHLER: $LINKS fehlt."
    exit 1
}

grep -Fq "PVE_CATEGORY_UI_TEST_V1" "$INDEX" || {
    echo "FEHLER: Das Kategorien-Testupdate ist noch nicht installiert."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - STANDARDKATEGORIEN + MENÜTRENNER"
echo "============================================================"
echo
echo "Standardkategorien:"
echo "  Intern  -> geschlossen, aufklappbar"
echo "  Basics  -> immer geöffnet"
echo "  Extras  -> geschlossen, aufklappbar"
echo
echo "Menütrenner:"
echo "  Ohne Kategorie -> -----------------------"
echo "  Vor Einstellungen -> _________________________"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP"

cp -a "$INDEX" "$BACKUP/index.html"
cp -a "$LINKS" "$BACKUP/links.json"
[[ -f "$CATEGORIES" ]] && cp -a "$CATEGORIES" "$BACKUP/categories.json"

echo
echo "===== 1. STANDARDKATEGORIEN / ZUORDNUNGEN ====="

python3 - "$LINKS" "$CATEGORIES" <<'PY'
from pathlib import Path
import json
import sys

links_path = Path(sys.argv[1])
categories_path = Path(sys.argv[2])

try:
    links = json.loads(
        links_path.read_text(encoding="utf-8")
    )
except Exception as exc:
    raise SystemExit(
        f"FEHLER: links.json ist ungültig: {exc}"
    )

if not isinstance(links, list):
    raise SystemExit(
        "FEHLER: links.json muss eine Liste sein."
    )

try:
    data = json.loads(
        categories_path.read_text(encoding="utf-8")
    )
except FileNotFoundError:
    data = {}
except Exception as exc:
    raise SystemExit(
        f"FEHLER: categories.json ist ungültig: {exc}"
    )

if not isinstance(data, dict):
    data = {}

categories = data.get("categories", [])
assignments = data.get("assignments", {})

if not isinstance(categories, list):
    categories = []

if not isinstance(assignments, dict):
    assignments = {}

defaults_already_initialized = bool(
    data.get("defaults_initialized", False)
)

if not categories:
    categories = [
        {
            "id": "intern",
            "name": "Intern",
            "mode": "closed",
        },
        {
            "id": "basics",
            "name": "Basics",
            "mode": "always_open",
        },
        {
            "id": "extras",
            "name": "Extras",
            "mode": "closed",
        },
    ]

    data["defaults_initialized"] = True
    defaults_already_initialized = False

category_ids = {
    str(item.get("id", ""))
    for item in categories
    if isinstance(item, dict)
}

if not defaults_already_initialized:
    wanted = {
        "intern": {
            "id": "intern",
            "name": "Intern",
            "mode": "closed",
        },
        "basics": {
            "id": "basics",
            "name": "Basics",
            "mode": "always_open",
        },
        "extras": {
            "id": "extras",
            "name": "Extras",
            "mode": "closed",
        },
    }

    for category_id in ("intern", "basics", "extras"):
        if category_id not in category_ids:
            categories.append(wanted[category_id])
            category_ids.add(category_id)

    data["defaults_initialized"] = True

BASICS = {
    "home assistant",
    "paperless",
    "pi-hole",
    "netalertx",
    "proxmox backup server",
}

EXTRAS = {
    "uptime kuma",
    "vaultwarden",
    "caddy",
    "caddy reverse proxy",
    "stirling pdf",
    "pdf editor",
    "ntfy",
    "forgejo",
    "syncthing",
    "speedtest tracker",
    "scrutiny",
    "mealie",
    "pulse",
    "pve-ups",
    "semaphore",
    "pocket id",
    "prometheus",
    "prometheus pve exporter",
    "grafana",
    "pangolin",
    "gatus",
    "homepage",
    "nginx proxy manager",
    "emqx",
    "mqtt",
}

for item in links:
    if not isinstance(item, dict):
        continue

    link_id = str(item.get("id", "")).strip()
    name = str(item.get("name", "")).strip()
    name_key = name.casefold()

    if not link_id:
        continue

    existing = str(
        assignments.get(link_id, "") or ""
    ).strip()

    if existing:
        continue

    target = ""

    if (
        link_id in ("proxmox", "router")
        or name_key in (
            "proxmox web ui",
            "fritz!box / router",
            "fritzbox / router",
        )
    ):
        target = "intern"

    elif name_key in BASICS:
        target = "basics"

    elif name_key in EXTRAS:
        target = "extras"

    if target and target in category_ids:
        assignments[link_id] = target

data["categories"] = categories
data["assignments"] = assignments

categories_path.parent.mkdir(
    parents=True,
    exist_ok=True,
)

temp = categories_path.with_suffix(".tmp")

temp.write_text(
    json.dumps(
        data,
        ensure_ascii=False,
        indent=2,
    ) + "\n",
    encoding="utf-8",
)

temp.chmod(0o600)
temp.replace(categories_path)

print("Kategorien:")
for category in categories:
    if isinstance(category, dict):
        print(
            f"  {category.get('name')} "
            f"({category.get('mode')})"
        )

print()
print("Automatische Zuordnungen:")
for item in links:
    if not isinstance(item, dict):
        continue

    link_id = str(item.get("id", "")).strip()

    if not link_id:
        continue

    category_id = assignments.get(link_id, "")

    if category_id:
        print(
            f"  {item.get('name')} -> {category_id}"
        )
PY

chown pve-monitor:pve-monitor "$CATEGORIES" 2>/dev/null || true
chmod 600 "$CATEGORIES"

echo
echo "===== 2. MENÜTRENNER ====="

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_DEFAULT_CATEGORY_LAYOUT_V1"

if MARKER not in html:
    html, count = re.subn(
        r"(heading\.textContent\s*=\s*)"
        r"(['\"])Ohne Kategorie\2\s*;",
        r"\1'-----------------------';",
        html,
        count=1,
        flags=re.I,
    )

    if count != 1:
        html, count = re.subn(
            r"(['\"])Ohne Kategorie\1",
            "'-----------------------'",
            html,
            count=1,
            flags=re.I,
        )

    if count != 1:
        raise SystemExit(
            "FEHLER: 'Ohne Kategorie' konnte im Frontend "
            "nicht eindeutig ersetzt werden."
        )

    settings_button = re.search(
        r'<button\b'
        r'(?=[^>]*id=["\']dashboardSettingsHubButton["\'])'
        r'[^>]*>.*?</button>',
        html,
        re.S | re.I,
    )

    if not settings_button:
        raise SystemExit(
            "FEHLER: Einstellungen-Button wurde nicht gefunden."
        )

    divider = r'''
  <!-- PVE_DEFAULT_CATEGORY_LAYOUT_V1 -->
  <div
    id="navSettingsDivider"
    class="navTextCharacterDivider"
    aria-hidden="true"
  >_________________________</div>
'''

    html = (
        html[:settings_button.start()]
        + divider
        + "\n"
        + html[settings_button.start():]
    )

    css = r'''
/* PVE_DEFAULT_CATEGORY_LAYOUT_V1 */
.navUnassignedHeading{
  margin:12px 10px 7px !important;
  color:#647991 !important;
  font-family:monospace;
  font-size:10px !important;
  font-weight:500 !important;
  letter-spacing:0 !important;
  text-transform:none !important;
  white-space:nowrap;
  overflow:hidden;
}
.navTextCharacterDivider{
  margin:14px 10px 8px;
  color:#52667e;
  font-family:monospace;
  font-size:10px;
  line-height:1;
  white-space:nowrap;
  overflow:hidden;
  user-select:none;
}
'''

    if "</style>" not in html:
        raise SystemExit(
            "FEHLER: </style> wurde nicht gefunden."
        )

    html = html.replace(
        "</style>",
        css + "\n</style>",
        1,
    )

for required in (
    "-----------------------",
    "_________________________",
    'id="navSettingsDivider"',
    MARKER,
):
    if required not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Prüfung fehlgeschlagen: {required}"
        )

temp = path.with_suffix(".html.default-categories")

temp.write_text(
    html,
    encoding="utf-8",
)

temp.replace(path)

print("[OK] 'Ohne Kategorie' -> -----------------------")
print("[OK] Trenner vor Einstellungen -> _________________________")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== 3. DIENSTE / API ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 3

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/categories \
    | python3 -m json.tool

echo
echo "[OK] Live-API"
echo "[OK] Kategorie-API"

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Standardstruktur:"
echo "  Intern -> geschlossen / aufklappbar"
echo "  Basics -> immer geöffnet"
echo "  Extras -> geschlossen / aufklappbar"
echo
echo "Menü:"
echo "  Ohne Kategorie = -----------------------"
echo "  Vor Einstellungen = _________________________"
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
