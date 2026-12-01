#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================================
# PVE Hardware Monitor - Service-Menü Update
# ============================================================================
# Fügt hinzu:
#   - obere Leiste: Menü | LIVE | Neustart | Herunterfahren
#   - ausklappbares Menü von links
#   - Standardlinks zu Proxmox / HA / Paperless / Pi-hole / NetAlertX
#   - eigene Dienste per Name + IP/URL
#   - Bearbeiten/Löschen nur mit bestehendem Dashboard-Steuer-Code
#
# Bestehende Sensorwerte, Historie und Power-Funktionen bleiben erhalten.
# ============================================================================

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP_DIR="/opt/dashboard"
APP_FILE="${APP_DIR}/app.py"
INDEX_FILE="${APP_DIR}/static/index.html"
SERVICE_FILE="/etc/systemd/system/pve-sensor-web.service"
WEB_DATA="/var/lib/pve-sensor-dashboard-web"
LINKS_FILE="${WEB_DATA}/links.json"
BACKUP="/home/backups/pve-dashboard-menu-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP_FILE" ]] || { echo "FEHLER: $APP_FILE nicht gefunden."; exit 1; }
[[ -f "$INDEX_FILE" ]] || { echo "FEHLER: $INDEX_FILE nicht gefunden."; exit 1; }
[[ -f "$SERVICE_FILE" ]] || { echo "FEHLER: $SERVICE_FILE nicht gefunden."; exit 1; }

echo "============================================================"
echo " PVE DASHBOARD - SERVICE-MENÜ UPDATE"
echo "============================================================"
echo

mkdir -p "$BACKUP"
cp -a "$APP_FILE" "$BACKUP/app.py"
cp -a "$INDEX_FILE" "$BACKUP/index.html"
cp -a "$SERVICE_FILE" "$BACKUP/pve-sensor-web.service"
[[ -f "$LINKS_FILE" ]] && cp -a "$LINKS_FILE" "$BACKUP/links.json"

echo "Backup:"
echo "  $BACKUP"
echo

mkdir -p "$WEB_DATA"
chown pve-monitor:pve-monitor "$WEB_DATA"
chmod 700 "$WEB_DATA"

if [[ ! -s "$LINKS_FILE" ]]; then
    HOST_IP="$(
        ip -4 route get 1.1.1.1 2>/dev/null |
        awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}'
    )"
    HOST_IP="${HOST_IP:-192.168.178.100}"

    find_ct_ip() {
        local wanted="$1"
        local id host net ip

        while read -r id; do
            [[ "$id" =~ ^[0-9]+$ ]] || continue

            host="$(
                pct config "$id" 2>/dev/null |
                awk -F': ' '/^hostname:/ {print $2; exit}'
            )"

            [[ "$host" == "$wanted" ]] || continue

            net="$(
                pct config "$id" 2>/dev/null |
                awk -F': ' '/^net0:/ {print $2; exit}'
            )"

            ip="$(
                printf '%s\n' "$net" |
                sed -n 's/.*[, ]ip=\([^,]*\).*/\1/p' |
                cut -d/ -f1
            )"

            if [[ -n "$ip" && "$ip" != "dhcp" ]]; then
                printf '%s' "$ip"
                return 0
            fi
        done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')

        return 1
    }

    PAPERLESS_IP="$(find_ct_ip paperless || true)"
    PIHOLE_IP="$(find_ct_ip pihole || true)"
    NETALERTX_IP="$(find_ct_ip netalertx || true)"

    HAS_HA=0
    HA_MENU_IP=""

    while read -r ha_vm_id; do
        [[ "$ha_vm_id" =~ ^[0-9]+$ ]] || continue

        ha_name="$(
            qm config "$ha_vm_id" 2>/dev/null |
            awk -F': ' '/^name:/ {print $2; exit}'
        )"

        [[ "$ha_name" == "homeassistant" ]] || continue

        HAS_HA=1

        HA_MENU_IP="$(
            qm config "$ha_vm_id" 2>/dev/null |
            sed -n 's/.*static-ip=\([0-9][0-9.]*\).*/\1/p' |
            head -n1
        )"

        break
    done < <(qm list 2>/dev/null | awk 'NR>1 {print $1}')

    HOST_IP="$HOST_IP" \
    HA_MENU_IP="$HA_MENU_IP" \
    PAPERLESS_IP="$PAPERLESS_IP" \
    PIHOLE_IP="$PIHOLE_IP" \
    NETALERTX_IP="$NETALERTX_IP" \
    HAS_HA="$HAS_HA" \
    python3 - "$LINKS_FILE" <<'PYDEFAULT'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
links = []

def add(link_id, name, url, target="new"):
    if url:
        links.append({
            "id": link_id,
            "name": name,
            "url": url,
            "target": target,
        })

host = os.environ.get("HOST_IP", "")
add("proxmox", "Proxmox Web UI", f"https://{host}:8006" if host else "")

if os.environ.get("HAS_HA") == "1":
    ha_ip = os.environ.get("HA_MENU_IP", "")
    add(
        "homeassistant",
        "Home Assistant",
        f"http://{ha_ip}/" if ha_ip else "http://homeassistant.local/",
    )

ip = os.environ.get("PAPERLESS_IP", "")
add("paperless", "Paperless", f"http://{ip}/" if ip else "")

ip = os.environ.get("PIHOLE_IP", "")
add("pihole", "Pi-hole", f"http://{ip}/admin/" if ip else "")

ip = os.environ.get("NETALERTX_IP", "")
add("netalertx", "NetAlertX", f"http://{ip}/" if ip else "")

path.write_text(
    json.dumps(links, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)
PYDEFAULT

    chown pve-monitor:pve-monitor "$LINKS_FILE"
    chmod 600 "$LINKS_FILE"

    echo "Standard-Dienste wurden automatisch angelegt."
else
    echo "Vorhandene Menüeinträge werden beibehalten."
fi

python3 - "$APP_FILE" <<'PYAPP_PATCH'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

if "# PVE_SERVICE_MENU_API_V2" in text or "# PVE_SERVICE_MENU_API_V1" in text:
    print("Service-Menü API ist bereits vorhanden.")
    raise SystemExit(0)

if "import json\n" not in text:
    anchor = "import os\n"
    if anchor not in text:
        raise SystemExit("FEHLER: Import-Anker in app.py nicht gefunden.")
    text = text.replace(anchor, "import json\nimport os\n", 1)

if "import secrets\n" not in text:
    anchor = "import platform\n"
    if anchor not in text:
        raise SystemExit("FEHLER: platform-Import nicht gefunden.")
    text = text.replace(anchor, "import platform\nimport secrets\n", 1)

if "from urllib.parse import urlparse\n" not in text:
    anchor = "from pathlib import Path\n"
    if anchor not in text:
        raise SystemExit("FEHLER: pathlib-Import nicht gefunden.")
    text = text.replace(anchor, anchor + "from urllib.parse import urlparse\n", 1)

const_anchor = 'CONTROL_HASH_FILE = Path("/etc/pve-sensor-dashboard/control.hash")\n'
if const_anchor not in text:
    raise SystemExit("FEHLER: CONTROL_HASH_FILE-Anker nicht gefunden.")

text = text.replace(
    const_anchor,
    const_anchor +
    'LINKS_FILE = Path("/var/lib/pve-sensor-dashboard-web/links.json")\n',
    1,
)

lock_anchor = "_failed_lock = threading.Lock()\n"
if lock_anchor not in text:
    raise SystemExit("FEHLER: Lock-Anker nicht gefunden.")

text = text.replace(
    lock_anchor,
    lock_anchor + "_links_lock = threading.Lock()\n",
    1,
)

route_anchor = '@app.get("/")\ndef index():\n'
if route_anchor not in text:
    raise SystemExit("FEHLER: Route-Anker nicht gefunden.")

helpers = r'''
# PVE_SERVICE_MENU_API_V2

def normalize_service_url(value):
    value = str(value or "").strip()

    if not value:
        raise ValueError("Adresse/URL fehlt.")

    if len(value) > 300:
        raise ValueError("Adresse/URL ist zu lang.")

    if "://" not in value:
        value = "http://" + value

    parsed = urlparse(value)

    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValueError("Nur gültige HTTP- oder HTTPS-Adressen sind erlaubt.")

    return value


def read_service_links():
    with _links_lock:
        try:
            data = json.loads(LINKS_FILE.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return []
        except Exception:
            return []

    out = []

    if not isinstance(data, list):
        return out

    for item in data:
        if not isinstance(item, dict):
            continue

        link_id = str(item.get("id", "")).strip()
        name = str(item.get("name", "")).strip()
        url = str(item.get("url", "")).strip()
        target = str(item.get("target", "new")).strip()

        if not link_id or not name or not url:
            continue

        if target not in ("new", "same"):
            target = "new"

        out.append({
            "id": link_id,
            "name": name,
            "url": url,
            "target": target,
        })

    return out[:30]


def write_service_links(links):
    LINKS_FILE.parent.mkdir(parents=True, exist_ok=True)

    temp = LINKS_FILE.with_suffix(".tmp")

    with _links_lock:
        temp.write_text(
            json.dumps(links, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        temp.chmod(0o600)
        temp.replace(LINKS_FILE)


def verify_control_request(payload):
    ip = client_ip()
    locked, remaining = rate_state(ip)

    if locked:
        return False, (
            jsonify({
                "error": f"Zu viele Fehlversuche. Noch {remaining} Sekunden gesperrt."
            }),
            429,
        )

    code = str((payload or {}).get("code", ""))

    if not verify_code(code):
        fails, locked_until = record_failure(ip)

        if locked_until > time.time():
            return False, (
                jsonify({
                    "error": "Zu viele Fehlversuche. Diese IP ist 5 Minuten gesperrt."
                }),
                429,
            )

        return False, (
            jsonify({
                "error": f"Steuer-Code ist falsch. Fehlversuch {fails}/{MAX_FAILS}."
            }),
            403,
        )

    clear_failures(ip)
    return True, None


@app.get("/api/links")
def service_links():
    return jsonify(read_service_links())


@app.post("/api/links/save")
def save_service_link():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    name = str(payload.get("name", "")).strip()

    if not name:
        return jsonify({"error": "Name fehlt."}), 400

    if len(name) > 50:
        return jsonify({"error": "Name darf höchstens 50 Zeichen haben."}), 400

    try:
        url = normalize_service_url(payload.get("url", ""))
    except ValueError as exc:
        return jsonify({"error": str(exc)}), 400

    target = str(payload.get("target", "new")).strip()
    if target not in ("new", "same"):
        target = "new"

    # JSON "id": null bedeutet: neuer Eintrag.
    requested_id = str(payload.get("id") or "").strip()
    links = read_service_links()

    if requested_id:
        found = False

        for item in links:
            if item["id"] == requested_id:
                item["name"] = name
                item["url"] = url
                item["target"] = target
                found = True
                break

        if not found:
            return jsonify({"error": "Eintrag wurde nicht gefunden."}), 404

        link_id = requested_id

    else:
        if len(links) >= 30:
            return jsonify({"error": "Maximal 30 Dienste sind möglich."}), 400

        link_id = secrets.token_hex(6)

        links.append({
            "id": link_id,
            "name": name,
            "url": url,
            "target": target,
        })

    write_service_links(links)

    return jsonify({
        "ok": True,
        "id": link_id,
        "links": links,
    })


@app.post("/api/links/delete")
def delete_service_link():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    link_id = str(payload.get("id", "")).strip()

    if not link_id:
        return jsonify({"error": "Eintrag-ID fehlt."}), 400

    links = read_service_links()
    new_links = [item for item in links if item["id"] != link_id]

    if len(new_links) == len(links):
        return jsonify({"error": "Eintrag wurde nicht gefunden."}), 404

    write_service_links(new_links)

    return jsonify({
        "ok": True,
        "links": new_links,
    })


'''

text = text.replace(route_anchor, helpers + route_anchor, 1)

path.write_text(text, encoding="utf-8")
print("Flask API erweitert.")
PYAPP_PATCH

python3 - "$INDEX_FILE" <<'PYINDEX_PATCH'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

if "PVE_SERVICE_MENU_UI_V2" in text or "PVE_SERVICE_MENU_UI_V1" in text:
    print("Service-Menü Oberfläche ist bereits vorhanden.")
    raise SystemExit(0)

css = r'''
/* PVE_SERVICE_MENU_UI_V2 */
.toolbar{
  display:flex;gap:9px;align-items:center;flex-wrap:wrap
}
.top .brand{margin-left:auto;text-align:right}
.menuBtn{border-color:#315783;color:#a9ceff}
.navShade{
  position:fixed;inset:0;background:#02060ca8;z-index:30;
  opacity:0;pointer-events:none;transition:opacity .18s ease
}
.navShade.show{opacity:1;pointer-events:auto}
.sideNav{
  position:fixed;top:0;bottom:0;left:0;width:min(360px,88vw);
  background:linear-gradient(180deg,#101b2b,#0a121e);
  border-right:1px solid #304159;z-index:31;
  transform:translateX(-102%);transition:transform .2s ease;
  box-shadow:22px 0 65px #0009;padding:18px;
  display:flex;flex-direction:column
}
.sideNav.show{transform:translateX(0)}
.navHead{
  display:flex;justify-content:space-between;align-items:center;
  padding-bottom:15px;border-bottom:1px solid var(--line)
}
.navHead strong{font-size:18px}
.navClose{padding:7px 10px}
.navSection{
  margin:17px 3px 7px;color:var(--muted);font-size:11px;
  font-weight:750;letter-spacing:.09em;text-transform:uppercase
}
.navLink{
  display:flex;align-items:center;gap:11px;text-decoration:none;color:var(--text);
  border:1px solid transparent;border-radius:11px;padding:10px 11px;margin:2px 0
}
.navLink:hover{background:#142238;border-color:#263a55}
.navIcon{
  width:34px;height:34px;border-radius:10px;display:grid;place-items:center;
  background:#1a2b43;border:1px solid #2d4464;font-size:11px;font-weight:800
}
.navText{min-width:0;flex:1}
.navName{font-size:13px;font-weight:700}
.navUrl{
  color:var(--muted);font-size:11px;margin-top:2px;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis
}
.navManage{
  margin-top:auto;width:100%;text-align:left;border-color:#355174
}
.linkDialog{width:min(690px,100%)}
.linkList{
  max-height:220px;overflow:auto;border:1px solid var(--line);
  border-radius:11px;margin:10px 0 14px;background:#0a121d
}
.linkRow{
  display:flex;gap:8px;align-items:center;padding:9px 10px;
  border-bottom:1px solid #202e41
}
.linkRow:last-child{border-bottom:0}
.linkRowMain{flex:1;min-width:0}
.linkRowName{font-weight:700;font-size:13px}
.linkRowUrl{
  font-size:11px;color:var(--muted);overflow:hidden;
  white-space:nowrap;text-overflow:ellipsis
}
.linkRow button{padding:6px 9px;font-size:11px}
.formGrid{display:grid;grid-template-columns:1fr 1.5fr;gap:9px}
.formGrid .full{grid-column:1/-1}
.dialog label{
  display:block;font-size:11px;color:var(--muted);
  margin:3px 0 5px;font-weight:700
}
.dialog select{
  width:100%;padding:11px;background:#09111c;color:white;
  border:1px solid #35465e;border-radius:10px
}
.dialog .smallHint{color:var(--muted);font-size:11px;margin-top:5px}
button.secondaryDanger{border-color:#61303a;color:#ff9ba5}
@media(max-width:760px){
  .top .brand{width:100%;margin-left:0;text-align:left}
  .toolbar{width:100%}
  .formGrid{grid-template-columns:1fr}
  .formGrid .full{grid-column:auto}
}
'''

if "</style>" not in text:
    raise SystemExit("FEHLER: </style> nicht gefunden.")
text = text.replace("</style>", css + "\n</style>", 1)

old_top = '''<div class="top">
  <div class="brand">
    <h1>PVE Hardware Monitor</h1>
    <p id="hostinfo">Proxmox Server</p>
  </div>
  <div class="actions">
    <div class="live"><span id="dot" class="dot"></span><span id="state">START</span></div>
    <button class="reboot" onclick="openPower('reboot')">↻ Neustart</button>
    <button class="danger" onclick="openPower('poweroff')">⏻ Herunterfahren</button>
  </div>
</div>'''

new_top = '''<div class="top">
  <div class="toolbar">
    <button class="menuBtn" onclick="openNav()">☰ Menü</button>
    <div class="live"><span id="dot" class="dot"></span><span id="state">START</span></div>
    <button class="reboot" onclick="openPower('reboot')">↻ Neustart</button>
    <button class="danger" onclick="openPower('poweroff')">⏻ Herunterfahren</button>
  </div>
  <div class="brand">
    <h1>PVE Hardware Monitor</h1>
    <p id="hostinfo">Proxmox Server</p>
  </div>
</div>'''

if old_top not in text:
    raise SystemExit("FEHLER: Kopfzeile nicht in erwarteter Form gefunden.")
text = text.replace(old_top, new_top, 1)

sidebar = r'''
<div id="navShade" class="navShade" onclick="closeNav()"></div>

<aside id="sideNav" class="sideNav" aria-label="Dashboard Menü">
  <div class="navHead">
    <strong>Server-Menü</strong>
    <button class="navClose" onclick="closeNav()">✕</button>
  </div>

  <div class="navSection">Dashboard</div>

  <a class="navLink" href="/">
    <span class="navIcon">PVE</span>
    <span class="navText">
      <div class="navName">Live-Übersicht</div>
      <div class="navUrl">Hardware-Monitoring</div>
    </span>
  </a>

  <div class="navSection">Dienste</div>
  <div id="serviceNavLinks"></div>

  <button class="navManage" onclick="openLinkManager()">⚙ Dienste verwalten</button>
</aside>
'''

if "<body>" not in text:
    raise SystemExit("FEHLER: <body> nicht gefunden.")
text = text.replace("<body>", "<body>\n" + sidebar, 1)

power_modal_anchor = '<div class="modal" id="modal">\n'
if power_modal_anchor not in text:
    raise SystemExit("FEHLER: Power-Modal nicht gefunden.")

link_modal = r'''
<div class="modal" id="linksModal">
  <div class="dialog linkDialog">
    <h2>Dienste verwalten</h2>
    <p>
      Hier kannst du interne Webseiten hinzufügen. Beispiele:
      <b>192.168.178.104</b> oder <b>https://mein-server.local</b>.
    </p>

    <div id="linkList" class="linkList"></div>

    <div class="formGrid">
      <div>
        <label for="linkName">Name</label>
        <input id="linkName" type="text" maxlength="50" placeholder="z. B. NAS">
      </div>

      <div>
        <label for="linkUrl">IP / Adresse / URL</label>
        <input id="linkUrl" type="text" maxlength="300" placeholder="192.168.178.183:5001">
      </div>

      <div>
        <label for="linkTarget">Öffnen</label>
        <select id="linkTarget">
          <option value="new">Neuer Tab</option>
          <option value="same">Gleicher Tab</option>
        </select>
      </div>

      <div>
        <label for="linkCode">Sicherheitscode</label>
        <input id="linkCode" type="password" autocomplete="off" placeholder="Dashboard-Steuer-Code">
      </div>

      <div class="full">
        <div id="linkMsg" class="msg"></div>
        <div class="smallHint">
          Speichern und Löschen sind mit demselben Sicherheitscode geschützt wie Neustart/Herunterfahren.
        </div>
      </div>
    </div>

    <div class="modalButtons">
      <button id="linkDelete" class="secondaryDanger" style="display:none" onclick="deleteLink()">Löschen</button>
      <button onclick="clearLinkForm()">Neu</button>
      <button onclick="closeLinkManager()">Schließen</button>
      <button id="linkSave" onclick="saveLink()">Speichern</button>
    </div>
  </div>
</div>

'''
text = text.replace(power_modal_anchor, link_modal + power_modal_anchor, 1)

js_anchor = "const colors=['#64a7ff','#9b7cff','#37d996','#ffbd4a','#ff7080'];\n"
if js_anchor not in text:
    raise SystemExit("FEHLER: JavaScript-Anker nicht gefunden.")

js = r'''

let serviceLinks=[];
let editingLinkId=null;

function initials(name){
  const p=String(name||'').trim().split(/\s+/).filter(Boolean);
  if(!p.length)return 'WEB';
  if(p.length===1)return p[0].slice(0,3).toUpperCase();
  return (p[0][0]+p[1][0]).toUpperCase();
}

function openNav(){
  $('navShade').classList.add('show');
  $('sideNav').classList.add('show');
}

function closeNav(){
  $('navShade').classList.remove('show');
  $('sideNav').classList.remove('show');
}

function renderServiceLinks(){
  const box=$('serviceNavLinks');
  box.innerHTML='';

  if(!serviceLinks.length){
    const empty=document.createElement('div');
    empty.className='navUrl';
    empty.style.padding='9px 11px';
    empty.textContent='Noch keine Dienste eingetragen';
    box.appendChild(empty);
    return;
  }

  serviceLinks.forEach(item=>{
    const a=document.createElement('a');
    a.className='navLink';
    a.href=item.url;
    if(item.target!=='same'){
      a.target='_blank';
      a.rel='noopener noreferrer';
    }

    const icon=document.createElement('span');
    icon.className='navIcon';
    icon.textContent=initials(item.name);

    const tx=document.createElement('span');
    tx.className='navText';

    const nm=document.createElement('div');
    nm.className='navName';
    nm.textContent=item.name;

    const ur=document.createElement('div');
    ur.className='navUrl';
    ur.textContent=item.url;

    tx.append(nm,ur);
    a.append(icon,tx);
    box.appendChild(a);
  });
}

async function loadServiceLinks(){
  try{
    serviceLinks=await getJSON('/api/links');
    renderServiceLinks();
    renderLinkManagerList();
  }catch(e){
    console.error(e);
  }
}

function openLinkManager(){
  closeNav();
  clearLinkForm();
  renderLinkManagerList();
  $('linksModal').classList.add('show');
  setTimeout(()=>$('linkName').focus(),80);
}

function closeLinkManager(){
  $('linksModal').classList.remove('show');
}

function renderLinkManagerList(){
  const box=$('linkList');
  if(!box)return;

  box.innerHTML='';

  if(!serviceLinks.length){
    const row=document.createElement('div');
    row.className='linkRow';
    row.textContent='Noch keine Dienste eingetragen.';
    box.appendChild(row);
    return;
  }

  serviceLinks.forEach(item=>{
    const row=document.createElement('div');
    row.className='linkRow';

    const main=document.createElement('div');
    main.className='linkRowMain';

    const name=document.createElement('div');
    name.className='linkRowName';
    name.textContent=item.name;

    const url=document.createElement('div');
    url.className='linkRowUrl';
    url.textContent=item.url;

    const edit=document.createElement('button');
    edit.textContent='Bearbeiten';
    edit.onclick=()=>editLink(item.id);

    main.append(name,url);
    row.append(main,edit);
    box.appendChild(row);
  });
}

function editLink(id){
  const item=serviceLinks.find(x=>x.id===id);
  if(!item)return;

  editingLinkId=item.id;
  $('linkName').value=item.name;
  $('linkUrl').value=item.url;
  $('linkTarget').value=item.target||'new';
  $('linkCode').value='';
  $('linkDelete').style.display='';
  $('linkMsg').textContent='Eintrag wird bearbeitet.';
  $('linkMsg').className='msg';
}

function clearLinkForm(){
  editingLinkId=null;
  $('linkName').value='';
  $('linkUrl').value='';
  $('linkTarget').value='new';
  $('linkCode').value='';
  $('linkDelete').style.display='none';
  $('linkMsg').textContent='';
  $('linkMsg').className='msg';
}

async function saveLink(){
  const name=$('linkName').value.trim();
  const url=$('linkUrl').value.trim();
  const code=$('linkCode').value;

  if(!name||!url){
    $('linkMsg').textContent='Name und Adresse müssen ausgefüllt sein.';
    $('linkMsg').className='msg err';
    return;
  }

  if(code.length<6){
    $('linkMsg').textContent='Bitte den Dashboard-Sicherheitscode eingeben.';
    $('linkMsg').className='msg err';
    return;
  }

  $('linkSave').disabled=true;

  try{
    const d=await getJSON('/api/links/save',{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({
        ...(editingLinkId ? {id:editingLinkId} : {}),
        name,
        url,
        target:$('linkTarget').value,
        code
      })
    });

    serviceLinks=d.links||[];
    renderServiceLinks();
    renderLinkManagerList();
    clearLinkForm();

    $('linkMsg').textContent='Dienst gespeichert.';
    $('linkMsg').className='msg ok';

  }catch(e){
    $('linkMsg').textContent=e.message;
    $('linkMsg').className='msg err';
  }finally{
    $('linkSave').disabled=false;
  }
}

async function deleteLink(){
  if(!editingLinkId)return;

  const item=serviceLinks.find(x=>x.id===editingLinkId);
  const code=$('linkCode').value;

  if(code.length<6){
    $('linkMsg').textContent='Zum Löschen den Dashboard-Sicherheitscode eingeben.';
    $('linkMsg').className='msg err';
    return;
  }

  if(!confirm(`Dienst "${item?.name||''}" wirklich löschen?`))return;

  $('linkDelete').disabled=true;

  try{
    const d=await getJSON('/api/links/delete',{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({
        id:editingLinkId,
        code
      })
    });

    serviceLinks=d.links||[];
    renderServiceLinks();
    renderLinkManagerList();
    clearLinkForm();

    $('linkMsg').textContent='Dienst gelöscht.';
    $('linkMsg').className='msg ok';

  }catch(e){
    $('linkMsg').textContent=e.message;
    $('linkMsg').className='msg err';
  }finally{
    $('linkDelete').disabled=false;
  }
}

document.addEventListener('keydown',e=>{
  if(e.key==='Escape'){
    closeNav();
    if($('linksModal').classList.contains('show'))closeLinkManager();
  }
});

'''
text = text.replace(js_anchor, js_anchor + js, 1)

init_anchor = "(async()=>{\n  try{await info()}catch(e){}\n"
if init_anchor not in text:
    raise SystemExit("FEHLER: Initialisierungsblock nicht gefunden.")

text = text.replace(
    init_anchor,
    "(async()=>{\n  await loadServiceLinks();\n  try{await info()}catch(e){}\n",
    1,
)

path.write_text(text, encoding="utf-8")
print("Frontend erweitert.")
PYINDEX_PATCH

python3 - "$SERVICE_FILE" "$WEB_DATA" <<'PYSYSTEMD'
from pathlib import Path
import sys

path = Path(sys.argv[1])
web_data = sys.argv[2]
text = path.read_text(encoding="utf-8")

line = f"ReadWritePaths={web_data}"

if line not in text:
    if "[Install]" in text:
        text = text.replace("[Install]", line + "\n\n[Install]", 1)
    else:
        text += "\n" + line + "\n"

path.write_text(text, encoding="utf-8")
print("systemd Schreibbereich ergänzt.")
PYSYSTEMD

chown root:root "$APP_FILE" "$INDEX_FILE"
chmod 644 "$APP_FILE" "$INDEX_FILE"

chown -R pve-monitor:pve-monitor "$WEB_DATA"
chmod 700 "$WEB_DATA"
[[ -f "$LINKS_FILE" ]] && chmod 600 "$LINKS_FILE"

echo
echo "Prüfe Python-Syntax ..."
python3 -m py_compile "$APP_FILE"

echo "Prüfe systemd Unit ..."
systemd-analyze verify "$SERVICE_FILE" >/dev/null 2>&1 || {
    echo "FEHLER: systemd Unit ist ungültig. Backup liegt unter $BACKUP"
    exit 1
}

systemctl daemon-reload
systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "===== API TEST ====="

echo -n "Dashboard: "
curl -fsS http://127.0.0.1:9105/api/health >/dev/null && echo "OK" || echo "FEHLER"

echo -n "Menü-API:  "
curl -fsS http://127.0.0.1:9105/api/links >/tmp/pve-menu-links.json && echo "OK" || echo "FEHLER"

if [[ -s /tmp/pve-menu-links.json ]]; then
    echo
    python3 -m json.tool /tmp/pve-menu-links.json || cat /tmp/pve-menu-links.json
fi
rm -f /tmp/pve-menu-links.json

echo
echo "============================================================"
echo " UPDATE FERTIG"
echo "============================================================"
echo
echo "Obere Leiste:"
echo "  ☰ Menü | ● LIVE | ↻ Neustart | ⏻ Herunterfahren"
echo
echo "Im Menü:"
echo "  - erkannte Dienste"
echo "  - eigene Name/IP/URL-Einträge"
echo "  - Dienste verwalten"
echo
echo "Änderungen an Diensten benötigen denselben Sicherheitscode"
echo "wie Neustart und Herunterfahren."
echo
echo "Browser anschließend mit STRG + F5 neu laden."
echo
echo "Backup:"
echo "  $BACKUP"
echo "============================================================"

