#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

APP_FILE="/opt/dashboard/app.py"
INDEX_FILE="/opt/dashboard/static/index.html"
LINK_TOOL="/usr/local/sbin/pve-dashboard-link"
BACKUP="/home/backups/pve-dashboard-sort-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP_FILE" ]] || { echo "FEHLER: $APP_FILE nicht gefunden."; exit 1; }
[[ -f "$INDEX_FILE" ]] || { echo "FEHLER: $INDEX_FILE nicht gefunden."; exit 1; }

mkdir -p "$BACKUP"
cp -a "$APP_FILE" "$BACKUP/app.py"
cp -a "$INDEX_FILE" "$BACKUP/index.html"
[[ -f "$LINK_TOOL" ]] && cp -a "$LINK_TOOL" "$BACKUP/pve-dashboard-link"

echo "Backup:"
echo "  $BACKUP"
echo

# ------------------------------------------------------------------
# API: Reihenfolge dauerhaft speichern
# ------------------------------------------------------------------

python3 - "$APP_FILE" <<'PYAPP_SORT'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

marker = "# PVE_SERVICE_MENU_SORT_API_V1"

if marker in text:
    print("Sortier-API bereits vorhanden.")
    raise SystemExit(0)

anchor = '''@app.post("/api/links/delete")
def delete_service_link():
'''

if anchor not in text:
    raise SystemExit(
        "FEHLER: Service-Menü API wurde nicht gefunden. "
        "Bitte zuerst das Dashboard-Service-Menü installieren."
    )

route = r'''
# PVE_SERVICE_MENU_SORT_API_V1
@app.post("/api/links/reorder")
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

    if len(requested_ids) != len(current_ids):
        return jsonify({
            "error": "Die Linkliste hat sich geändert. Bitte neu laden."
        }), 409

    if set(requested_ids) != set(current_ids):
        return jsonify({
            "error": "Die Linkliste hat sich geändert. Bitte neu laden."
        }), 409

    by_id = {item["id"]: item for item in links}
    reordered = [by_id[link_id] for link_id in requested_ids]

    write_service_links(reordered)

    return jsonify({
        "ok": True,
        "links": reordered,
    })


'''

text = text.replace(anchor, route + anchor, 1)
path.write_text(text, encoding="utf-8")
print("Sortier-API ergänzt.")
PYAPP_SORT

# ------------------------------------------------------------------
# Frontend: Pfeile + Sortierung speichern
# ------------------------------------------------------------------

python3 - "$INDEX_FILE" <<'PYINDEX_SORT'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

marker = "PVE_SERVICE_MENU_SORT_UI_V1"

if marker in text:
    print("Sortier-Oberfläche bereits vorhanden.")
    raise SystemExit(0)

if "PVE_SERVICE_MENU_UI_V2" not in text and "PVE_SERVICE_MENU_UI_V1" not in text:
    raise SystemExit(
        "FEHLER: Service-Menü Oberfläche wurde nicht gefunden. "
        "Bitte zuerst das Dashboard-Service-Menü installieren."
    )

css_anchor = "button.secondaryDanger{border-color:#61303a;color:#ff9ba5}\n"

css_extra = r'''/* PVE_SERVICE_MENU_SORT_UI_V1 */
.linkRowActions{
  display:flex;align-items:center;gap:5px;flex-wrap:nowrap
}
.linkRowActions button{
  min-width:34px;padding:6px 8px
}
.linkSortBtn{
  border-color:#355174;color:#b8d7ff
}
.linkSortBtn:disabled{
  opacity:.35;cursor:not-allowed
}
.sortBar{
  display:flex;gap:8px;align-items:center;justify-content:space-between;
  flex-wrap:wrap;margin:-3px 0 13px
}
.sortHint{
  color:var(--muted);font-size:11px;line-height:1.4
}
.sortDirty{
  color:#ffbd4a;font-weight:700
}
'''

if css_anchor not in text:
    raise SystemExit("FEHLER: CSS-Anker nicht gefunden.")

text = text.replace(css_anchor, css_anchor + css_extra, 1)

list_anchor = '''    <div id="linkList" class="linkList"></div>

    <div class="formGrid">
'''

list_replacement = '''    <div id="linkList" class="linkList"></div>

    <div class="sortBar">
      <div id="sortState" class="sortHint">
        Reihenfolge mit ↑ / ↓ ändern.
      </div>
      <button id="linkSortSave" class="linkSortBtn" type="button" onclick="saveLinkOrder()">
        Sortierung speichern
      </button>
    </div>

    <div class="formGrid">
'''

if list_anchor not in text:
    raise SystemExit("FEHLER: Linklisten-Anker nicht gefunden.")

text = text.replace(list_anchor, list_replacement, 1)

old_hint = '''          Speichern und Löschen sind mit demselben Sicherheitscode geschützt wie Neustart/Herunterfahren.
'''
new_hint = '''          Speichern, Löschen und die Menü-Sortierung sind mit demselben Sicherheitscode geschützt wie Neustart/Herunterfahren.
'''
text = text.replace(old_hint, new_hint, 1)

js_state_anchor = '''let serviceLinks=[];
let editingLinkId=null;
'''

js_state_replacement = '''let serviceLinks=[];
let editingLinkId=null;
let linkOrderDirty=false;
'''

if js_state_anchor not in text:
    raise SystemExit("FEHLER: JavaScript-Zustand nicht gefunden.")

text = text.replace(js_state_anchor, js_state_replacement, 1)

old_render = r'''function renderLinkManagerList(){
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
'''

new_render = r'''function renderLinkManagerList(){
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

    const up=document.createElement('button');
    up.type='button';
    up.className='linkSortBtn';
    up.textContent='↑';
    up.title='Nach oben';
    up.setAttribute('aria-label',`${item.name} nach oben`);
    up.disabled=index===0;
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

    main.append(name,url);
    actions.append(up,down,edit);
    row.append(main,actions);
    box.appendChild(row);
  });

  updateSortState();
}
'''

if old_render not in text:
    raise SystemExit("FEHLER: renderLinkManagerList() nicht in erwarteter Form gefunden.")

text = text.replace(old_render, new_render, 1)

edit_anchor = '''function editLink(id){
'''

sort_functions = r'''function updateSortState(){
  const el=$('sortState');
  if(!el)return;

  if(linkOrderDirty){
    el.textContent='Reihenfolge geändert – noch nicht gespeichert.';
    el.className='sortHint sortDirty';
  }else{
    el.textContent='Reihenfolge mit ↑ / ↓ ändern.';
    el.className='sortHint';
  }
}

function moveLink(id,delta){
  const index=serviceLinks.findIndex(x=>x.id===id);
  if(index<0)return;

  const next=index+delta;
  if(next<0||next>=serviceLinks.length)return;

  const copy=[...serviceLinks];
  [copy[index],copy[next]]=[copy[next],copy[index]];
  serviceLinks=copy;
  linkOrderDirty=true;

  renderServiceLinks();
  renderLinkManagerList();
}

async function saveLinkOrder(){
  if(!linkOrderDirty){
    $('linkMsg').textContent='Die Reihenfolge wurde nicht geändert.';
    $('linkMsg').className='msg';
    return;
  }

  const code=$('linkCode').value;

  if(code.length<6){
    $('linkMsg').textContent='Zum Speichern der Sortierung den Dashboard-Sicherheitscode eingeben.';
    $('linkMsg').className='msg err';
    return;
  }

  const btn=$('linkSortSave');
  btn.disabled=true;

  try{
    const d=await getJSON('/api/links/reorder',{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({
        ids:serviceLinks.map(x=>x.id),
        code
      })
    });

    serviceLinks=d.links||[];
    linkOrderDirty=false;
    renderServiceLinks();
    renderLinkManagerList();

    $('linkMsg').textContent='Menü-Sortierung gespeichert.';
    $('linkMsg').className='msg ok';

  }catch(e){
    $('linkMsg').textContent=e.message;
    $('linkMsg').className='msg err';
  }finally{
    btn.disabled=false;
  }
}

'''

if edit_anchor not in text:
    raise SystemExit("FEHLER: editLink-Anker nicht gefunden.")

text = text.replace(edit_anchor, sort_functions + edit_anchor, 1)

load_old = '''    serviceLinks=await getJSON('/api/links');
    renderServiceLinks();
    renderLinkManagerList();
'''
load_new = '''    serviceLinks=await getJSON('/api/links');
    linkOrderDirty=false;
    renderServiceLinks();
    renderLinkManagerList();
'''
text = text.replace(load_old, load_new, 1)

save_delete_old = '''    serviceLinks=d.links||[];
    renderServiceLinks();
    renderLinkManagerList();
    clearLinkForm();
'''
save_delete_new = '''    serviceLinks=d.links||[];
    linkOrderDirty=false;
    renderServiceLinks();
    renderLinkManagerList();
    clearLinkForm();
'''
text = text.replace(save_delete_old, save_delete_new, 2)

path.write_text(text, encoding="utf-8")
print("Sortier-Oberfläche ergänzt.")
PYINDEX_SORT

# ------------------------------------------------------------------
# CLI: position / up / down / top / bottom
# ------------------------------------------------------------------

if [[ -f "$LINK_TOOL" ]]; then
python3 - "$LINK_TOOL" <<'PYCLI_SORT'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

marker = "# PVE_DASHBOARD_LINK_SORT_CLI_V1"

if marker in text:
    print("CLI-Sortierung bereits vorhanden.")
    raise SystemExit(0)

main_anchor = '''def cmd_delete(args):
'''

cmd = r'''# PVE_DASHBOARD_LINK_SORT_CLI_V1
def cmd_move(args):
    links = read_links()
    item = find_link(links, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    old_index = next(i for i, x in enumerate(links) if x["id"] == item["id"])
    pos = str(args.position).strip().lower()

    if pos == "top":
        new_index = 0
    elif pos == "bottom":
        new_index = len(links) - 1
    elif pos == "up":
        new_index = max(0, old_index - 1)
    elif pos == "down":
        new_index = min(len(links) - 1, old_index + 1)
    else:
        try:
            requested = int(pos)
        except ValueError:
            raise SystemExit(
                "FEHLER: Position muss up, down, top, bottom "
                "oder eine Zahl ab 1 sein."
            )

        if requested < 1 or requested > len(links):
            raise SystemExit(
                f"FEHLER: Position muss zwischen 1 und {len(links)} liegen."
            )

        new_index = requested - 1

    moved = links.pop(old_index)
    links.insert(new_index, moved)
    write_links(links)

    print(
        f"Verschoben: {moved['name']} -> Position {new_index + 1}"
    )


'''

if main_anchor not in text:
    raise SystemExit("FEHLER: CLI cmd_delete-Anker nicht gefunden.")

text = text.replace(main_anchor, cmd + main_anchor, 1)

parser_anchor = '''    p = sub.add_parser("delete", help="Webseite löschen")
    p.add_argument("selector", help="ID oder exakter Name")
    p.set_defaults(func=cmd_delete)
'''

parser_replacement = '''    p = sub.add_parser("move", help="Menüeintrag verschieben")
    p.add_argument("selector", help="ID oder exakter Name")
    p.add_argument(
        "position",
        help="up, down, top, bottom oder Zielposition ab 1",
    )
    p.set_defaults(func=cmd_move)

    p = sub.add_parser("delete", help="Webseite löschen")
    p.add_argument("selector", help="ID oder exakter Name")
    p.set_defaults(func=cmd_delete)
'''

if parser_anchor not in text:
    raise SystemExit("FEHLER: CLI Parser-Anker nicht gefunden.")

text = text.replace(parser_anchor, parser_replacement, 1)
path.write_text(text, encoding="utf-8")
print("CLI-Sortierung ergänzt.")
PYCLI_SORT

chmod 755 "$LINK_TOOL"
fi

python3 -m py_compile "$APP_FILE"
[[ -f "$LINK_TOOL" ]] && python3 -m py_compile "$LINK_TOOL"

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "API-Test:"
curl -fsS http://127.0.0.1:9105/api/links | python3 -m json.tool || true

echo
echo "============================================================"
echo " MENÜ-SORTIERUNG INSTALLIERT"
echo "============================================================"
echo
echo "Webseite:"
echo "  Menü -> Dienste verwalten"
echo "  ↑ / ↓ zum Verschieben"
echo "  Sicherheitscode eingeben"
echo "  Sortierung speichern"
echo
echo "CLI-Beispiele:"
echo '  pve-dashboard-link move "NAS" top'
echo '  pve-dashboard-link move "Pi-hole" up'
echo '  pve-dashboard-link move "NetAlertX" 2'
echo
echo "Backup:"
echo "  $BACKUP"
echo "============================================================"

