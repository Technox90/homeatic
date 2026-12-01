#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-menu-fix-${STAMP}.txt"
if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-menu-fix-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-menu-fix-${STAMP}-${N}.txt"
fi
exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
LINKS="/var/lib/pve-sensor-dashboard-web/links.json"
STAMP2="$(date +%Y%m%d-%H%M%S)"
BACKUP="/home/backups/pve-dashboard-menu-v3-backup-${STAMP2}"

[[ -f "$APP" ]] || { echo "FEHLER: $APP nicht gefunden."; exit 1; }
[[ -f "$INDEX" ]] || { echo "FEHLER: $INDEX nicht gefunden."; exit 1; }

ROUTER_IP="$(
    ip -4 route show default 2>/dev/null |
    awk '{print $3; exit}'
)"
ROUTER_IP="${ROUTER_IP:-192.168.178.1}"

echo "============================================================"
echo " DASHBOARD SERVICE-MENÜ V3"
echo "============================================================"
echo
echo "Router/Gateway:"
echo "  $ROUTER_IP"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP"
cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$LINKS" ]] && cp -a "$LINKS" "$BACKUP/links.json"

ROUTER_IP="$ROUTER_IP" python3 - "$APP" "$INDEX" "$LINKS" <<'PY'
from pathlib import Path
from urllib.parse import urlparse
import json
import os
import re
import sys

app_path = Path(sys.argv[1])
index_path = Path(sys.argv[2])
links_path = Path(sys.argv[3])
router_ip = os.environ["ROUTER_IP"].strip()

app = app_path.read_text(encoding="utf-8")
index = index_path.read_text(encoding="utf-8")

def replace_one(text, pattern, replacement, label, flags=re.S):
    new, count = re.subn(pattern, lambda _m: replacement, text, count=1, flags=flags)
    if count != 1:
        raise SystemExit(f"FEHLER: {label} konnte nicht eindeutig gefunden werden.")
    return new

normalize = r'''def normalize_service_url(value):
    value = str(value or "").strip()

    if not value:
        raise ValueError("Adresse/URL fehlt.")

    if len(value) > 500:
        raise ValueError("Adresse/URL ist zu lang.")

    if any(ch.isspace() for ch in value):
        raise ValueError("Adresse/URL darf keine Leerzeichen enthalten.")

    if value.startswith("//"):
        value = "http:" + value
    elif "://" not in value:
        value = "http://" + value

    parsed = urlparse(value)

    if parsed.scheme.lower() not in ("http", "https"):
        raise ValueError("Nur HTTP- oder HTTPS-Adressen sind erlaubt.")

    if not parsed.netloc or not parsed.hostname:
        raise ValueError("Domain, Hostname oder IP-Adresse ist ungültig.")

    try:
        _ = parsed.port
    except ValueError:
        raise ValueError("Portangabe ist ungültig.")

    scheme = parsed.scheme.lower()
    if scheme != parsed.scheme:
        value = scheme + value[len(parsed.scheme):]

    return value


'''

app = replace_one(
    app,
    r'def normalize_service_url\(value\):.*?(?=def read_service_links\(\):)',
    normalize,
    "normalize_service_url()",
)

app = app.replace("    return out[:30]\n", "    return out[:100]\n")

write_func = r'''def pin_router_first(links):
    links = list(links or [])
    router = None
    rest = []

    for item in links:
        if str(item.get("id", "")).strip() == "router":
            if router is None:
                router = item
            continue
        rest.append(item)

    return ([router] if router else []) + rest


def write_service_links(links):
    LINKS_FILE.parent.mkdir(parents=True, exist_ok=True)

    links = pin_router_first(links)
    temp = LINKS_FILE.with_suffix(".tmp")

    with _links_lock:
        temp.write_text(
            json.dumps(links, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        temp.chmod(0o600)
        temp.replace(LINKS_FILE)


'''

app = replace_one(
    app,
    r'def write_service_links\(links\):.*?(?=def verify_control_request\(payload\):)',
    write_func,
    "write_service_links()",
)

if "    return out[:100]\n" in app:
    app = app.replace(
        "    return out[:100]\n",
        "    out = pin_router_first(out)\n    return out[:100]\n",
        1,
    )

save_route = r'''@app.post("/api/links/save")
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

    requested_id = str(payload.get("id") or "").strip()

    if requested_id == "router":
        return jsonify({
            "error": "Der Router ist ein automatischer Systemeintrag."
        }), 400

    links = read_service_links()

    if requested_id:
        saved = None

        for item in links:
            if item["id"] == requested_id:
                item["name"] = name
                item["url"] = url
                item["target"] = target
                saved = item
                break

        if saved is None:
            return jsonify({"error": "Eintrag wurde nicht gefunden."}), 404

        link_id = requested_id

    else:
        if len(links) >= 100:
            return jsonify({"error": "Maximal 100 Dienste sind möglich."}), 400

        link_id = secrets.token_hex(6)
        saved = {
            "id": link_id,
            "name": name,
            "url": url,
            "target": target,
        }
        links.append(saved)

    try:
        write_service_links(links)
        verified_links = read_service_links()
    except Exception as exc:
        app.logger.exception("Service-Link konnte nicht gespeichert werden")
        return jsonify({
            "error": f"Speichern fehlgeschlagen: {exc}"
        }), 500

    verified = next(
        (item for item in verified_links if item["id"] == link_id),
        None,
    )

    if verified is None:
        return jsonify({
            "error": "Eintrag wurde geschrieben, konnte aber nicht erneut gelesen werden."
        }), 500

    return jsonify({
        "ok": True,
        "id": link_id,
        "item": verified,
        "links": verified_links,
    })


'''

app = replace_one(
    app,
    r'@app\.post\("/api/links/save"\)\ndef save_service_link\(\):.*?(?=@app\.post\("/api/links/reorder"\)|@app\.post\("/api/links/delete"\))',
    save_route,
    "save_service_link()",
)

if '@app.post("/api/links/reorder")' in app:
    reorder_route = r'''@app.post("/api/links/reorder")
def reorder_service_links():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    requested_ids = payload.get("ids", [])

    if not isinstance(requested_ids, list):
        return jsonify({"error": "Ungültige Sortierung."}), 400

    requested_ids = [str(x).strip() for x in requested_ids]

    if not requested_ids or any(not x for x in requested_ids):
        return jsonify({"error": "Ungültige Sortierung."}), 400

    if len(requested_ids) != len(set(requested_ids)):
        return jsonify({"error": "Eine Eintrag-ID kommt mehrfach vor."}), 400

    links = read_service_links()
    current_ids = [item["id"] for item in links]

    if len(requested_ids) != len(current_ids) or set(requested_ids) != set(current_ids):
        return jsonify({
            "error": "Die Linkliste hat sich geändert. Bitte neu laden."
        }), 409

    if "router" in current_ids:
        requested_ids = ["router"] + [
            link_id for link_id in requested_ids
            if link_id != "router"
        ]

    by_id = {item["id"]: item for item in links}
    reordered = [by_id[link_id] for link_id in requested_ids]

    write_service_links(reordered)

    return jsonify({
        "ok": True,
        "links": read_service_links(),
    })


'''
    app = replace_one(
        app,
        r'@app\.post\("/api/links/reorder"\)\ndef reorder_service_links\(\):.*?(?=@app\.post\("/api/links/delete"\))',
        reorder_route,
        "reorder_service_links()",
    )

delete_pat = r'(@app\.post\("/api/links/delete"\)\ndef delete_service_link\(\):.*?link_id = str\(payload\.get\("id", ""\)\)\.strip\(\)\n)'
m = re.search(delete_pat, app, re.S)
if not m:
    raise SystemExit("FEHLER: delete_service_link() konnte nicht gefunden werden.")
inject = m.group(1) + '''
    if link_id == "router":
        return jsonify({
            "error": "Der Router ist ein automatischer Systemeintrag."
        }), 400
'''
app = app[:m.start()] + inject + app[m.end():]

app = app.replace("# PVE_SERVICE_MENU_API_V1", "# PVE_SERVICE_MENU_API_V3")
app = app.replace("# PVE_SERVICE_MENU_API_V2", "# PVE_SERVICE_MENU_API_V3")
app = app.replace("# PVE_SERVICE_MENU_SORT_API_V1", "# PVE_SERVICE_MENU_SORT_API_V2")

index = index.replace(
    'Hier kannst du interne Webseiten hinzufügen. Beispiele:',
    'Hier kannst du IP-Adressen, Hostnamen und Domains hinzufügen. Beispiele:',
)
index = index.replace(
    'placeholder="192.168.178.183:5001"',
    'placeholder="nas.local oder 192.168.178.183:5001"',
)

render_manager = r'''function renderLinkManagerList(){
  const box=$('linkList');
  if(!box)return;

  box.innerHTML='';

  if(!serviceLinks.length){
    const row=document.createElement('div');
    row.className='linkRow';
    row.textContent='Noch keine Dienste eingetragen.';
    box.appendChild(row);
    updateSortState();
    return;
  }

  serviceLinks.forEach((item,index)=>{
    const row=document.createElement('div');
    row.className='linkRow';

    const main=document.createElement('div');
    main.className='linkRowMain';

    const name=document.createElement('div');
    name.className='linkRowName';
    name.textContent=`${index+1}. ${item.name}`;

    const url=document.createElement('div');
    url.className='linkRowUrl';
    url.textContent=item.url;

    const actions=document.createElement('div');
    actions.className='linkRowActions';

    if(item.id==='router'){
      const fixed=document.createElement('span');
      fixed.className='sortHint';
      fixed.textContent='Router · fest';
      actions.append(fixed);
    }else{
      const up=document.createElement('button');
      up.type='button';
      up.className='linkSortBtn';
      up.textContent='↑';
      up.title='Nach oben';
      up.setAttribute('aria-label',`${item.name} nach oben`);
      up.disabled=index<=1;
      up.onclick=()=>moveLink(item.id,-1);

      const down=document.createElement('button');
      down.type='button';
      down.className='linkSortBtn';
      down.textContent='↓';
      down.title='Nach unten';
      down.setAttribute('aria-label',`${item.name} nach unten`);
      down.disabled=index===serviceLinks.length-1;
      down.onclick=()=>moveLink(item.id,1);

      const edit=document.createElement('button');
      edit.type='button';
      edit.textContent='Bearbeiten';
      edit.onclick=()=>editLink(item.id);

      actions.append(up,down,edit);
    }

    main.append(name,url);
    row.append(main,actions);
    box.appendChild(row);
  });

  updateSortState();
}
'''

index = replace_one(
    index,
    r'function renderLinkManagerList\(\)\{.*?(?=function updateSortState\(\)\{)',
    render_manager,
    "renderLinkManagerList()",
)

move_func = r'''function moveLink(id,delta){
  if(id==='router')return;

  const index=serviceLinks.findIndex(x=>x.id===id);
  if(index<0)return;

  const next=index+delta;
  if(next<1||next>=serviceLinks.length)return;

  const copy=[...serviceLinks];
  [copy[index],copy[next]]=[copy[next],copy[index]];
  serviceLinks=copy;
  linkOrderDirty=true;

  renderServiceLinks();
  renderLinkManagerList();
}

'''

index = replace_one(
    index,
    r'function moveLink\(id,delta\)\{.*?(?=async function saveLinkOrder\(\)\{)',
    move_func,
    "moveLink()",
)

edit_func = r'''function editLink(id){
  if(id==='router'){
    $('linkMsg').textContent='Der Router wird automatisch aus dem Proxmox-Gateway übernommen.';
    $('linkMsg').className='msg';
    return;
  }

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

'''

index = replace_one(
    index,
    r'function editLink\(id\)\{.*?(?=function clearLinkForm\(\)\{)',
    edit_func,
    "editLink()",
)

save_js = r'''async function saveLink(){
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
    const payload={
      name,
      url,
      target:$('linkTarget').value,
      code
    };

    if(editingLinkId){
      payload.id=editingLinkId;
    }

    const d=await getJSON('/api/links/save',{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify(payload)
    });

    serviceLinks=await getJSON('/api/links');
    linkOrderDirty=false;

    renderServiceLinks();
    renderLinkManagerList();

    editingLinkId=d.id||null;

    if(d.item){
      $('linkName').value=d.item.name||name;
      $('linkUrl').value=d.item.url||url;
      $('linkTarget').value=d.item.target||'new';
    }

    $('linkCode').value='';
    $('linkDelete').style.display=editingLinkId ? '' : 'none';

    $('linkMsg').textContent=`Gespeichert: ${$('linkUrl').value}`;
    $('linkMsg').className='msg ok';

  }catch(e){
    $('linkMsg').textContent=e.message;
    $('linkMsg').className='msg err';
  }finally{
    $('linkSave').disabled=false;
  }
}

'''

index = replace_one(
    index,
    r'async function saveLink\(\)\{.*?(?=async function deleteLink\(\)\{)',
    save_js,
    "saveLink()",
)

index = index.replace("PVE_SERVICE_MENU_UI_V1", "PVE_SERVICE_MENU_UI_V3")
index = index.replace("PVE_SERVICE_MENU_UI_V2", "PVE_SERVICE_MENU_UI_V3")
index = index.replace("PVE_SERVICE_MENU_SORT_UI_V1", "PVE_SERVICE_MENU_SORT_UI_V2")

try:
    links = json.loads(links_path.read_text(encoding="utf-8")) if links_path.exists() else []
except Exception:
    links = []

if not isinstance(links, list):
    links = []

router_url = f"http://{router_ip}/"
clean = []

for item in links:
    if not isinstance(item, dict):
        continue

    item_id = str(item.get("id", "")).strip()
    name = str(item.get("name", "")).strip().lower()
    url = str(item.get("url", "")).strip()

    is_router = item_id == "router"
    is_router_name = name in {"router", "fritzbox", "fritz!box", "router / fritzbox"}

    host = ""
    try:
        candidate = url if "://" in url else "http://" + url
        host = urlparse(candidate).hostname or ""
    except Exception:
        pass

    if is_router or is_router_name or host == router_ip:
        continue

    clean.append(item)

router_item = {
    "id": "router",
    "name": "Router",
    "url": router_url,
    "target": "new",
}
links = [router_item] + clean

compile(app, str(app_path), "exec")

app_path.write_text(app, encoding="utf-8")
index_path.write_text(index, encoding="utf-8")

links_path.parent.mkdir(parents=True, exist_ok=True)
links_path.write_text(
    json.dumps(links, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)

print("[OK] Backend aktualisiert.")
print("[OK] Frontend aktualisiert.")
print(f"[OK] Router auf Position 1: {router_url}")
print("[OK] Domain-/Hostname-Speichern mit Read-Back-Prüfung aktiviert.")
PY

chown pve-monitor:pve-monitor "$(dirname "$LINKS")"
chown pve-monitor:pve-monitor "$LINKS"
chmod 700 "$(dirname "$LINKS")"
chmod 600 "$LINKS"

python3 -m py_compile "$APP"

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "API-Test:"
curl -fsS http://127.0.0.1:9105/api/links | python3 -m json.tool

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Router:"
echo "  http://${ROUTER_IP}/"
echo "  immer Position 1"
echo
echo "Unterstützte Eingaben:"
echo "  nas.local"
echo "  server.home"
echo "  192.168.178.183"
echo "  192.168.178.183:5001"
echo "  https://mein-server.local"
echo
echo "Browser anschließend einmal mit STRG+F5 neu laden."
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"

