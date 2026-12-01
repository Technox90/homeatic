#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-menu-editor-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-menu-editor-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-menu-editor-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
LINKS="/var/lib/pve-sensor-dashboard-web/links.json"
CLI="/usr/local/sbin/pve-dashboard-link"
BACKUP="/home/backups/pve-dashboard-menu-editor-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP nicht gefunden."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX nicht gefunden."
    exit 1
}

echo "============================================================"
echo " DASHBOARD MENÜ-EDITOR V4"
echo "============================================================"
echo
echo "Neue Elementtypen:"
echo "  - Link"
echo "  - Dropdown / Gruppe"
echo "  - Überschrift"
echo "  - Trennstrich"
echo "  - Abstandshalter"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP"
cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$LINKS" ]] && cp -a "$LINKS" "$BACKUP/links.json"
[[ -f "$CLI" ]] && cp -a "$CLI" "$BACKUP/pve-dashboard-link"

python3 - "$APP" "$INDEX" "$LINKS" <<'PY'
from pathlib import Path
import json
import re
import secrets
import sys

app_path = Path(sys.argv[1])
index_path = Path(sys.argv[2])
links_path = Path(sys.argv[3])

app = app_path.read_text(encoding="utf-8")
index = index_path.read_text(encoding="utf-8")


def replace_one(text, pattern, replacement, label, flags=re.S):
    new, count = re.subn(
        pattern,
        lambda _m: replacement,
        text,
        count=1,
        flags=flags,
    )

    if count != 1:
        raise SystemExit(
            f"FEHLER: {label} konnte nicht eindeutig gefunden werden."
        )

    return new


backend_helpers = r'''def normalize_menu_item(item):
    if not isinstance(item, dict):
        return None

    item_id = str(item.get("id", "")).strip()

    if not item_id:
        return None

    item_type = str(item.get("type", "link")).strip().lower()

    if item_type not in ("link", "group", "heading", "separator", "spacer"):
        item_type = "link"

    if item_id == "router":
        item_type = "link"

    if item_type == "link":
        name = str(item.get("name", "")).strip()
        url = str(item.get("url", "")).strip()
        target = str(item.get("target", "new")).strip()
        group = str(item.get("group", "") or "").strip()

        if not name or not url:
            return None

        if target not in ("new", "same"):
            target = "new"

        return {
            "id": item_id,
            "type": "link",
            "name": name,
            "url": url,
            "target": target,
            "group": group,
        }

    if item_type in ("group", "heading"):
        name = str(item.get("name", "")).strip()

        if not name:
            return None

        out = {
            "id": item_id,
            "type": item_type,
            "name": name,
        }

        if item_type == "group":
            out["collapsed"] = bool(item.get("collapsed", False))

        return out

    return {
        "id": item_id,
        "type": item_type,
    }


def pin_router_first(items):
    items = list(items or [])
    router = None
    rest = []

    for item in items:
        if str(item.get("id", "")).strip() == "router":
            if router is None:
                router = item
            continue

        rest.append(item)

    return ([router] if router else []) + rest


def read_service_links():
    with _links_lock:
        try:
            data = json.loads(
                LINKS_FILE.read_text(encoding="utf-8")
            )
        except FileNotFoundError:
            return []
        except Exception:
            return []

    if not isinstance(data, list):
        return []

    out = []

    for raw in data:
        item = normalize_menu_item(raw)

        if item is not None:
            out.append(item)

    group_ids = {
        item["id"]
        for item in out
        if item.get("type") == "group"
    }

    for item in out:
        if item.get("type") == "link":
            group = str(item.get("group", "") or "")

            if group and group not in group_ids:
                item["group"] = ""

    return pin_router_first(out)[:100]


def write_service_links(items):
    LINKS_FILE.parent.mkdir(parents=True, exist_ok=True)

    normalized = []

    for raw in items or []:
        item = normalize_menu_item(raw)

        if item is not None:
            normalized.append(item)

    normalized = pin_router_first(normalized)

    temp = LINKS_FILE.with_suffix(".tmp")

    with _links_lock:
        temp.write_text(
            json.dumps(
                normalized,
                ensure_ascii=False,
                indent=2,
            ) + "\n",
            encoding="utf-8",
        )

        temp.chmod(0o600)
        temp.replace(LINKS_FILE)


def unique_menu_id(items):
    used = {
        str(item.get("id", ""))
        for item in items
        if isinstance(item, dict)
    }

    while True:
        ident = secrets.token_hex(6)

        if ident not in used:
            return ident


def group_ids(items):
    return {
        item["id"]
        for item in items
        if item.get("type") == "group"
    }


'''

app = replace_one(
    app,
    r'def read_service_links\(\):.*?(?=def verify_control_request\(payload\):)',
    backend_helpers,
    "Menü-Datenmodell",
)

save_route = r'''@app.post("/api/links/save")
def save_service_link():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    requested_id = str(payload.get("id") or "").strip()

    if requested_id == "router":
        return jsonify({
            "error": "Der Router ist ein fester Systemeintrag."
        }), 400

    item_type = str(payload.get("type", "link")).strip().lower()

    if item_type not in ("link", "group", "heading", "separator", "spacer"):
        return jsonify({
            "error": "Ungültiger Elementtyp."
        }), 400

    items = read_service_links()

    if requested_id:
        saved = next(
            (
                item
                for item in items
                if item.get("id") == requested_id
            ),
            None,
        )

        if saved is None:
            return jsonify({
                "error": "Menüelement wurde nicht gefunden."
            }), 404
    else:
        if len(items) >= 100:
            return jsonify({
                "error": "Maximal 100 Menüelemente sind möglich."
            }), 400

        requested_id = unique_menu_id(items)
        saved = {
            "id": requested_id,
        }
        items.append(saved)

    saved.clear()
    saved["id"] = requested_id
    saved["type"] = item_type

    if item_type == "link":
        name = str(payload.get("name", "")).strip()

        if not name:
            return jsonify({"error": "Name fehlt."}), 400

        if len(name) > 50:
            return jsonify({
                "error": "Name darf höchstens 50 Zeichen haben."
            }), 400

        try:
            url = normalize_service_url(
                payload.get("url", "")
            )
        except ValueError as exc:
            return jsonify({
                "error": str(exc)
            }), 400

        target = str(
            payload.get("target", "new")
        ).strip()

        if target not in ("new", "same"):
            target = "new"

        group = str(
            payload.get("group", "") or ""
        ).strip()

        available_groups = group_ids(items)

        if group and group not in available_groups:
            return jsonify({
                "error": "Das ausgewählte Dropdown existiert nicht mehr."
            }), 400

        saved.update({
            "name": name,
            "url": url,
            "target": target,
            "group": group,
        })

    elif item_type in ("group", "heading"):
        name = str(payload.get("name", "")).strip()

        if not name:
            return jsonify({
                "error": "Bezeichnung fehlt."
            }), 400

        if len(name) > 50:
            return jsonify({
                "error": "Bezeichnung darf höchstens 50 Zeichen haben."
            }), 400

        saved["name"] = name

        if item_type == "group":
            saved["collapsed"] = bool(
                payload.get("collapsed", False)
            )

    try:
        write_service_links(items)
        verified_items = read_service_links()
    except Exception as exc:
        app.logger.exception(
            "Menüelement konnte nicht gespeichert werden"
        )

        return jsonify({
            "error": f"Speichern fehlgeschlagen: {exc}"
        }), 500

    verified = next(
        (
            item
            for item in verified_items
            if item.get("id") == requested_id
        ),
        None,
    )

    return jsonify({
        "ok": True,
        "id": requested_id,
        "item": verified,
        "links": verified_items,
    })


'''

app = replace_one(
    app,
    r'@app\.post\("/api/links/save"\)\ndef save_service_link\(\):.*?(?=@app\.post\("/api/links/reorder"\)|@app\.post\("/api/links/delete"\))',
    save_route,
    "save_service_link()",
)

reorder_route = r'''@app.post("/api/links/reorder")
def reorder_service_links():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    requested_ids = payload.get("ids", [])

    if not isinstance(requested_ids, list):
        return jsonify({
            "error": "Ungültige Sortierung."
        }), 400

    requested_ids = [
        str(value).strip()
        for value in requested_ids
    ]

    if (
        not requested_ids
        or any(not value for value in requested_ids)
        or len(requested_ids) != len(set(requested_ids))
    ):
        return jsonify({
            "error": "Ungültige Sortierung."
        }), 400

    items = read_service_links()
    current_ids = [
        item["id"]
        for item in items
    ]

    if (
        len(requested_ids) != len(current_ids)
        or set(requested_ids) != set(current_ids)
    ):
        return jsonify({
            "error": "Die Menüliste hat sich geändert. Bitte neu laden."
        }), 409

    if "router" in current_ids:
        requested_ids = [
            "router"
        ] + [
            item_id
            for item_id in requested_ids
            if item_id != "router"
        ]

    by_id = {
        item["id"]: item
        for item in items
    }

    reordered = [
        by_id[item_id]
        for item_id in requested_ids
    ]

    write_service_links(reordered)

    return jsonify({
        "ok": True,
        "links": read_service_links(),
    })


'''

if '@app.post("/api/links/reorder")' in app:
    app = replace_one(
        app,
        r'@app\.post\("/api/links/reorder"\)\ndef reorder_service_links\(\):.*?(?=@app\.post\("/api/links/delete"\))',
        reorder_route,
        "reorder_service_links()",
    )
else:
    delete_anchor = '@app.post("/api/links/delete")'

    if delete_anchor not in app:
        raise SystemExit(
            "FEHLER: Delete-Route konnte nicht gefunden werden."
        )

    app = app.replace(
        delete_anchor,
        reorder_route + delete_anchor,
        1,
    )

delete_route = r'''@app.post("/api/links/delete")
def delete_service_link():
    payload = request.get_json(silent=True) or {}

    allowed, error = verify_control_request(payload)
    if not allowed:
        return error

    item_id = str(payload.get("id", "")).strip()

    if not item_id:
        return jsonify({
            "error": "Menüelement-ID fehlt."
        }), 400

    if item_id == "router":
        return jsonify({
            "error": "Der Router ist ein fester Systemeintrag."
        }), 400

    items = read_service_links()
    item = next(
        (
            value
            for value in items
            if value.get("id") == item_id
        ),
        None,
    )

    if item is None:
        return jsonify({
            "error": "Menüelement wurde nicht gefunden."
        }), 404

    if item.get("type") == "group":
        for value in items:
            if (
                value.get("type") == "link"
                and value.get("group") == item_id
            ):
                value["group"] = ""

    items = [
        value
        for value in items
        if value.get("id") != item_id
    ]

    write_service_links(items)

    return jsonify({
        "ok": True,
        "links": read_service_links(),
    })


'''

app = replace_one(
    app,
    r'@app\.post\("/api/links/delete"\)\ndef delete_service_link\(\):.*?(?=@app\.(?:get|post)\(|\Z)',
    delete_route,
    "delete_service_link()",
)

app = app.replace(
    "# PVE_SERVICE_MENU_API_V3",
    "# PVE_SERVICE_MENU_API_V4",
)

if "# PVE_SERVICE_MENU_API_V4" not in app:
    app = app.replace(
        "# PVE_SERVICE_MENU_API_V2",
        "# PVE_SERVICE_MENU_API_V4",
    )

menu_css = r'''
/* PVE_MENU_EDITOR_V4 */
.navCustomHeading{
  padding:14px 11px 6px;
  color:#8ea2bd;
  font-size:10px;
  font-weight:800;
  letter-spacing:.09em;
  text-transform:uppercase;
}
.navSeparator{
  height:1px;
  margin:10px 10px;
  background:#29384c;
}
.navSpacer{
  height:18px;
}
.navGroup{
  margin:2px 0 5px;
}
.navGroupToggle{
  width:100%;
  display:flex;
  align-items:center;
  gap:8px;
  padding:9px 11px;
  border:0;
  border-radius:8px;
  background:transparent;
  color:#d9e5f5;
  font-size:13px;
  font-weight:750;
  text-align:left;
  cursor:pointer;
}
.navGroupToggle:hover{
  background:#172437;
}
.navGroupArrow{
  width:15px;
  color:#8fa7c4;
  transition:transform .15s ease;
}
.navGroup.open .navGroupArrow{
  transform:rotate(90deg);
}
.navGroupChildren{
  display:none;
  margin-left:11px;
  padding-left:8px;
  border-left:1px solid #263850;
}
.navGroup.open .navGroupChildren{
  display:block;
}
.navGroupChildren .navLink{
  margin:1px 0;
}
.menuTypeBadge{
  display:inline-block;
  margin-right:7px;
  padding:2px 6px;
  border:1px solid #344a66;
  border-radius:999px;
  color:#9fb4cf;
  font-size:9px;
  font-weight:800;
  letter-spacing:.04em;
  text-transform:uppercase;
}
.menuRowMeta{
  margin-top:3px;
  color:#8194ad;
  font-size:10px;
}
.menuFormHidden{
  display:none !important;
}
.linkRowActions{
  display:flex;
  gap:5px;
  align-items:center;
}
'''

if "/* PVE_MENU_EDITOR_V4 */" not in index:
    if "</style>" not in index:
        raise SystemExit(
            "FEHLER: </style> im Dashboard nicht gefunden."
        )

    index = index.replace(
        "</style>",
        menu_css + "\n</style>",
        1,
    )

menu_modal = r'''<div class="modal" id="linksModal">
  <div class="dialog linkDialog">
    <h2>Menü bearbeiten</h2>
    <p>
      Hier kannst du das Server-Menü selbst aufbauen:
      Links, Dropdowns, Überschriften, Trennstriche und Abstandshalter.
    </p>

    <div id="linkList" class="linkList"></div>

    <div class="formGrid">
      <div>
        <label for="linkType">Elementtyp</label>
        <select id="linkType" onchange="updateMenuEditorForm()">
          <option value="link">Link</option>
          <option value="group">Dropdown / Gruppe</option>
          <option value="heading">Überschrift</option>
          <option value="separator">Trennstrich</option>
          <option value="spacer">Abstandshalter</option>
        </select>
      </div>

      <div id="menuNameWrap">
        <label for="linkName">Name / Bezeichnung</label>
        <input id="linkName" type="text" maxlength="50" placeholder="z. B. Monitoring">
      </div>

      <div id="menuUrlWrap">
        <label for="linkUrl">IP / Adresse / URL</label>
        <input id="linkUrl" type="text" maxlength="500" placeholder="nas.local oder 192.168.178.183:5001">
      </div>

      <div id="menuTargetWrap">
        <label for="linkTarget">Öffnen</label>
        <select id="linkTarget">
          <option value="new">Neuer Tab</option>
          <option value="same">Gleicher Tab</option>
        </select>
      </div>

      <div id="menuGroupWrap">
        <label for="linkGroup">In Dropdown</label>
        <select id="linkGroup">
          <option value="">Kein Dropdown</option>
        </select>
      </div>

      <div id="menuCollapsedWrap" class="menuFormHidden">
        <label for="linkCollapsed">Standardzustand</label>
        <select id="linkCollapsed">
          <option value="0">Geöffnet</option>
          <option value="1">Eingeklappt</option>
        </select>
      </div>

      <div>
        <label for="linkCode">Sicherheitscode</label>
        <input id="linkCode" type="password" autocomplete="off" placeholder="Dashboard-Steuer-Code">
      </div>

      <div class="full">
        <div id="sortState" class="sortHint">Reihenfolge mit ↑ / ↓ ändern.</div>
        <div id="linkMsg" class="msg"></div>
        <div class="smallHint">
          Fritz!Box / Router bleibt ein fester Systemeintrag.
          Beim Löschen eines Dropdowns bleiben dessen Links erhalten.
        </div>
      </div>
    </div>

    <div class="modalButtons">
      <button id="linkDelete" class="secondaryDanger" style="display:none" onclick="deleteLink()">Löschen</button>
      <button onclick="clearLinkForm()">Neu</button>
      <button onclick="closeLinkManager()">Schließen</button>
      <button id="linkSortSave" onclick="saveLinkOrder()">Sortierung speichern</button>
      <button id="linkSave" onclick="saveLink()">Element speichern</button>
    </div>
  </div>
</div>

'''

index = replace_one(
    index,
    r'<div class="modal" id="linksModal">.*?(?=<div class="modal" id="modal">)',
    menu_modal,
    "Menü-Editor Modal",
)

menu_js = r'''let serviceLinks=[];
let editingLinkId=null;
let linkOrderDirty=false;

function initials(name){
  const p=String(name||'').trim().split(/\s+/).filter(Boolean);
  if(!p.length)return 'WEB';
  if(p.length===1)return p[0].slice(0,3).toUpperCase();
  return (p[0][0]+p[1][0]).toUpperCase();
}

function menuType(item){
  return String(item?.type||'link');
}

function openNav(){
  $('navShade').classList.add('show');
  $('sideNav').classList.add('show');
}

function closeNav(){
  $('navShade').classList.remove('show');
  $('sideNav').classList.remove('show');
}

function makeNavLink(item,sub=false){
  const a=document.createElement('a');
  a.className='navLink';
  if(sub)a.classList.add('navSubLink');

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

  return a;
}

function groupStorageKey(id){
  return `pve-menu-group-${id}`;
}

function groupCollapsed(item){
  const stored=localStorage.getItem(groupStorageKey(item.id));

  if(stored==='1')return true;
  if(stored==='0')return false;

  return !!item.collapsed;
}

function toggleMenuGroup(id){
  const group=$(`menuGroup-${id}`);
  if(!group)return;

  const open=!group.classList.contains('open');
  group.classList.toggle('open',open);

  localStorage.setItem(
    groupStorageKey(id),
    open ? '0' : '1'
  );
}

function renderServiceLinks(){
  const box=$('serviceNavLinks');
  box.innerHTML='';

  const dynamic=serviceLinks.filter(item=>item.id!=='router');

  if(!dynamic.length){
    const empty=document.createElement('div');
    empty.className='navUrl';
    empty.style.padding='9px 11px';
    empty.textContent='Noch keine Menüelemente eingetragen';
    box.appendChild(empty);
    return;
  }

  const groups=new Map(
    dynamic
      .filter(item=>menuType(item)==='group')
      .map(item=>[item.id,item])
  );

  const groupChildren=new Map();

  for(const item of dynamic){
    if(
      menuType(item)==='link'
      && item.group
      && groups.has(item.group)
    ){
      if(!groupChildren.has(item.group)){
        groupChildren.set(item.group,[]);
      }
      groupChildren.get(item.group).push(item);
    }
  }

  for(const item of dynamic){
    const type=menuType(item);

    if(
      type==='link'
      && item.group
      && groups.has(item.group)
    ){
      continue;
    }

    if(type==='link'){
      box.appendChild(makeNavLink(item));
      continue;
    }

    if(type==='heading'){
      const heading=document.createElement('div');
      heading.className='navCustomHeading';
      heading.textContent=item.name;
      box.appendChild(heading);
      continue;
    }

    if(type==='separator'){
      const line=document.createElement('div');
      line.className='navSeparator';
      box.appendChild(line);
      continue;
    }

    if(type==='spacer'){
      const spacer=document.createElement('div');
      spacer.className='navSpacer';
      box.appendChild(spacer);
      continue;
    }

    if(type==='group'){
      const wrap=document.createElement('div');
      wrap.className='navGroup';
      wrap.id=`menuGroup-${item.id}`;

      if(!groupCollapsed(item)){
        wrap.classList.add('open');
      }

      const btn=document.createElement('button');
      btn.type='button';
      btn.className='navGroupToggle';
      btn.onclick=()=>toggleMenuGroup(item.id);

      const arrow=document.createElement('span');
      arrow.className='navGroupArrow';
      arrow.textContent='›';

      const label=document.createElement('span');
      label.textContent=item.name;

      btn.append(arrow,label);

      const children=document.createElement('div');
      children.className='navGroupChildren';

      const links=groupChildren.get(item.id)||[];

      if(!links.length){
        const empty=document.createElement('div');
        empty.className='navUrl';
        empty.style.padding='7px 10px';
        empty.textContent='Keine Links';
        children.appendChild(empty);
      }else{
        links.forEach(link=>children.appendChild(makeNavLink(link,true)));
      }

      wrap.append(btn,children);
      box.appendChild(wrap);
    }
  }
}

function menuTypeLabel(type){
  return ({
    link:'Link',
    group:'Dropdown',
    heading:'Überschrift',
    separator:'Trennstrich',
    spacer:'Abstand'
  })[type]||type;
}

function refreshGroupChoices(selected=''){
  const select=$('linkGroup');
  if(!select)return;

  select.innerHTML='';

  const none=document.createElement('option');
  none.value='';
  none.textContent='Kein Dropdown';
  select.appendChild(none);

  serviceLinks
    .filter(item=>menuType(item)==='group' && item.id!==editingLinkId)
    .forEach(item=>{
      const option=document.createElement('option');
      option.value=item.id;
      option.textContent=item.name;
      select.appendChild(option);
    });

  select.value=selected||'';
}

function updateMenuEditorForm(){
  const type=$('linkType').value;

  const show=(id,value)=>{
    const el=$(id);
    if(!el)return;
    el.classList.toggle('menuFormHidden',!value);
  };

  show('menuNameWrap',['link','group','heading'].includes(type));
  show('menuUrlWrap',type==='link');
  show('menuTargetWrap',type==='link');
  show('menuGroupWrap',type==='link');
  show('menuCollapsedWrap',type==='group');

  if(type==='separator'){
    $('linkMsg').textContent='Trennstrich: erzeugt eine horizontale Linie im Menü.';
    $('linkMsg').className='msg';
  }else if(type==='spacer'){
    $('linkMsg').textContent='Abstandshalter: fügt etwas freien Platz im Menü ein.';
    $('linkMsg').className='msg';
  }
}

async function loadServiceLinks(){
  try{
    serviceLinks=await getJSON('/api/links');
    linkOrderDirty=false;
    renderServiceLinks();
    refreshGroupChoices();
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
  setTimeout(()=>$('linkType').focus(),80);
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
    row.textContent='Noch keine Menüelemente eingetragen.';
    box.appendChild(row);
    updateSortState();
    return;
  }

  const groups=new Map(
    serviceLinks
      .filter(item=>menuType(item)==='group')
      .map(item=>[item.id,item.name])
  );

  serviceLinks.forEach((item,index)=>{
    const type=menuType(item);
    const row=document.createElement('div');
    row.className='linkRow';

    const main=document.createElement('div');
    main.className='linkRowMain';

    const name=document.createElement('div');
    name.className='linkRowName';

    const badge=document.createElement('span');
    badge.className='menuTypeBadge';
    badge.textContent=item.id==='router' ? 'System' : menuTypeLabel(type);

    const title=document.createElement('span');
    title.textContent=
      type==='separator'
        ? 'Trennstrich'
        : type==='spacer'
          ? 'Abstandshalter'
          : item.name||'Ohne Namen';

    name.append(badge,title);

    const meta=document.createElement('div');
    meta.className='menuRowMeta';

    if(item.id==='router'){
      meta.textContent='Fester Router-Systemeintrag';
    }else if(type==='link'){
      const groupName=
        item.group && groups.has(item.group)
          ? ` · Dropdown: ${groups.get(item.group)}`
          : '';
      meta.textContent=`${item.url||''}${groupName}`;
    }else if(type==='group'){
      meta.textContent=item.collapsed ? 'Standard: eingeklappt' : 'Standard: geöffnet';
    }else if(type==='heading'){
      meta.textContent='Freie Menü-Überschrift';
    }else if(type==='separator'){
      meta.textContent='Horizontale Trennlinie';
    }else if(type==='spacer'){
      meta.textContent='Freier vertikaler Abstand';
    }

    const actions=document.createElement('div');
    actions.className='linkRowActions';

    if(item.id==='router'){
      const fixed=document.createElement('span');
      fixed.className='navUrl';
      fixed.textContent='fest';
      actions.appendChild(fixed);
    }else{
      const up=document.createElement('button');
      up.type='button';
      up.className='linkSortBtn';
      up.textContent='↑';
      up.disabled=index<=1;
      up.onclick=()=>moveLink(item.id,-1);

      const down=document.createElement('button');
      down.type='button';
      down.className='linkSortBtn';
      down.textContent='↓';
      down.disabled=index===serviceLinks.length-1;
      down.onclick=()=>moveLink(item.id,1);

      const edit=document.createElement('button');
      edit.type='button';
      edit.textContent='Bearbeiten';
      edit.onclick=()=>editLink(item.id);

      actions.append(up,down,edit);
    }

    main.append(name,meta);
    row.append(main,actions);
    box.appendChild(row);
  });

  updateSortState();
}

function updateSortState(){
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
  if(id==='router')return;

  const index=serviceLinks.findIndex(item=>item.id===id);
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

async function saveLinkOrder(){
  if(!linkOrderDirty){
    $('linkMsg').textContent='Die Reihenfolge wurde nicht geändert.';
    $('linkMsg').className='msg';
    return;
  }

  const code=$('linkCode').value;

  if(code.length<6){
    $('linkMsg').textContent='Zum Speichern der Sortierung den Sicherheitscode eingeben.';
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
        ids:serviceLinks.map(item=>item.id),
        code
      })
    });

    serviceLinks=d.links||[];
    linkOrderDirty=false;

    renderServiceLinks();
    refreshGroupChoices();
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

function editLink(id){
  if(id==='router'){
    $('linkMsg').textContent='Der Router ist ein fester Systemeintrag.';
    $('linkMsg').className='msg';
    return;
  }

  const item=serviceLinks.find(value=>value.id===id);
  if(!item)return;

  editingLinkId=item.id;

  $('linkType').value=menuType(item);
  $('linkName').value=item.name||'';
  $('linkUrl').value=item.url||'';
  $('linkTarget').value=item.target||'new';
  $('linkCollapsed').value=item.collapsed ? '1' : '0';

  refreshGroupChoices(item.group||'');

  $('linkCode').value='';
  $('linkDelete').style.display='';

  $('linkMsg').textContent=`${menuTypeLabel(menuType(item))} wird bearbeitet.`;
  $('linkMsg').className='msg';

  updateMenuEditorForm();
}

function clearLinkForm(){
  editingLinkId=null;

  $('linkType').value='link';
  $('linkName').value='';
  $('linkUrl').value='';
  $('linkTarget').value='new';
  $('linkCollapsed').value='0';
  $('linkCode').value='';

  refreshGroupChoices('');

  $('linkDelete').style.display='none';
  $('linkMsg').textContent='';
  $('linkMsg').className='msg';

  updateMenuEditorForm();
}

async function saveLink(){
  const type=$('linkType').value;
  const code=$('linkCode').value;

  if(code.length<6){
    $('linkMsg').textContent='Bitte den Dashboard-Sicherheitscode eingeben.';
    $('linkMsg').className='msg err';
    return;
  }

  const payload={type,code};

  if(editingLinkId){
    payload.id=editingLinkId;
  }

  if(type==='link'){
    const name=$('linkName').value.trim();
    const url=$('linkUrl').value.trim();

    if(!name||!url){
      $('linkMsg').textContent='Für einen Link werden Name und Adresse benötigt.';
      $('linkMsg').className='msg err';
      return;
    }

    payload.name=name;
    payload.url=url;
    payload.target=$('linkTarget').value;
    payload.group=$('linkGroup').value;

  }else if(type==='group'||type==='heading'){
    const name=$('linkName').value.trim();

    if(!name){
      $('linkMsg').textContent='Bitte eine Bezeichnung eingeben.';
      $('linkMsg').className='msg err';
      return;
    }

    payload.name=name;

    if(type==='group'){
      payload.collapsed=$('linkCollapsed').value==='1';
    }
  }

  $('linkSave').disabled=true;

  try{
    const d=await getJSON('/api/links/save',{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify(payload)
    });

    serviceLinks=d.links||[];
    editingLinkId=d.id||null;
    linkOrderDirty=false;

    renderServiceLinks();
    refreshGroupChoices(d.item?.group||'');
    renderLinkManagerList();

    $('linkCode').value='';
    $('linkDelete').style.display=editingLinkId ? '' : 'none';

    $('linkMsg').textContent='Menüelement gespeichert.';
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

  const item=serviceLinks.find(value=>value.id===editingLinkId);
  const code=$('linkCode').value;

  if(code.length<6){
    $('linkMsg').textContent='Zum Löschen den Dashboard-Sicherheitscode eingeben.';
    $('linkMsg').className='msg err';
    return;
  }

  const label=item?.name||menuTypeLabel(menuType(item));

  if(!confirm(`Menüelement "${label}" wirklich löschen?`))return;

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
    editingLinkId=null;
    linkOrderDirty=false;

    renderServiceLinks();
    refreshGroupChoices();
    renderLinkManagerList();
    clearLinkForm();

    $('linkMsg').textContent='Menüelement gelöscht.';
    $('linkMsg').className='msg ok';

  }catch(e){
    $('linkMsg').textContent=e.message;
    $('linkMsg').className='msg err';
  }finally{
    $('linkDelete').disabled=false;
  }
}

'''

index = replace_one(
    index,
    r'let serviceLinks=\[\];.*?(?=document\.addEventListener\(\'keydown\',e=>\{)',
    menu_js,
    "Menü-JavaScript",
)

index = index.replace(
    "PVE_SERVICE_MENU_UI_V3",
    "PVE_SERVICE_MENU_UI_V4",
)

try:
    raw_items = json.loads(
        links_path.read_text(encoding="utf-8")
    ) if links_path.exists() else []
except Exception:
    raw_items = []

if not isinstance(raw_items, list):
    raw_items = []

migrated = []

for raw in raw_items:
    if not isinstance(raw, dict):
        continue

    item_id = str(raw.get("id", "")).strip() or secrets.token_hex(6)
    item_type = str(raw.get("type", "link")).strip().lower()

    if item_type not in ("link", "group", "heading", "separator", "spacer"):
        item_type = "link"

    if item_id == "router":
        item_type = "link"

    item = {"id": item_id, "type": item_type}

    if item_type == "link":
        name = str(raw.get("name", "")).strip()
        url = str(raw.get("url", "")).strip()

        if not name or not url:
            continue

        item.update({
            "name": name,
            "url": url,
            "target": raw.get("target", "new") if raw.get("target") in ("new", "same") else "new",
            "group": str(raw.get("group", "") or "").strip(),
        })

    elif item_type in ("group", "heading"):
        name = str(raw.get("name", "")).strip()

        if not name:
            continue

        item["name"] = name

        if item_type == "group":
            item["collapsed"] = bool(raw.get("collapsed", False))

    migrated.append(item)

router = [item for item in migrated if item.get("id") == "router"]
rest = [item for item in migrated if item.get("id") != "router"]
migrated = router[:1] + rest

compile(app, str(app_path), "exec")

app_tmp = app_path.with_suffix(".py.v4")
index_tmp = index_path.with_suffix(".html.v4")
links_tmp = links_path.with_suffix(".json.v4")

app_tmp.write_text(app, encoding="utf-8")
index_tmp.write_text(index, encoding="utf-8")

links_tmp.parent.mkdir(parents=True, exist_ok=True)
links_tmp.write_text(
    json.dumps(migrated, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)

app_tmp.replace(app_path)
index_tmp.replace(index_path)
links_tmp.replace(links_path)

print("[OK] Backend auf Menü-Schema V4 erweitert.")
print("[OK] Menü-Editor eingebaut.")
print("[OK] Bestehende Links wurden automatisch migriert.")
PY

cat > "$CLI" <<'PYCLI'
#!/usr/bin/env python3

import argparse
import json
import os
import pwd
import secrets
from pathlib import Path
from urllib.parse import urlparse

LINKS_FILE = Path("/var/lib/pve-sensor-dashboard-web/links.json")
MAX_ITEMS = 100
VALID_TYPES = {"link", "group", "heading", "separator", "spacer"}


def normalize_url(value):
    value = str(value or "").strip()

    if not value:
        raise ValueError("Adresse/URL fehlt.")

    if any(ch.isspace() for ch in value):
        raise ValueError("Adresse/URL darf keine Leerzeichen enthalten.")

    if value.startswith("//"):
        value = "http:" + value
    elif "://" not in value:
        value = "http://" + value

    parsed = urlparse(value)

    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc or not parsed.hostname:
        raise ValueError("Nur gültige HTTP-/HTTPS-Adressen sind erlaubt.")

    try:
        _ = parsed.port
    except ValueError:
        raise ValueError("Portangabe ist ungültig.")

    return value


def normalize_item(raw):
    if not isinstance(raw, dict):
        return None

    item_id = str(raw.get("id", "")).strip()

    if not item_id:
        return None

    item_type = str(raw.get("type", "link")).strip().lower()

    if item_type not in VALID_TYPES:
        item_type = "link"

    if item_id == "router":
        item_type = "link"

    if item_type == "link":
        name = str(raw.get("name", "")).strip()
        url = str(raw.get("url", "")).strip()

        if not name or not url:
            return None

        return {
            "id": item_id,
            "type": "link",
            "name": name,
            "url": url,
            "target": raw.get("target", "new") if raw.get("target") in ("new", "same") else "new",
            "group": str(raw.get("group", "") or "").strip(),
        }

    if item_type in ("group", "heading"):
        name = str(raw.get("name", "")).strip()

        if not name:
            return None

        item = {"id": item_id, "type": item_type, "name": name}

        if item_type == "group":
            item["collapsed"] = bool(raw.get("collapsed", False))

        return item

    return {"id": item_id, "type": item_type}


def read_items():
    if not LINKS_FILE.exists():
        return []

    try:
        data = json.loads(LINKS_FILE.read_text(encoding="utf-8"))
    except Exception as exc:
        raise SystemExit(f"FEHLER: links.json ist ungültig: {exc}")

    if not isinstance(data, list):
        raise SystemExit("FEHLER: links.json muss eine JSON-Liste enthalten.")

    out = []

    for raw in data:
        item = normalize_item(raw)
        if item is not None:
            out.append(item)

    router = [item for item in out if item.get("id") == "router"]
    rest = [item for item in out if item.get("id") != "router"]

    return router[:1] + rest


def write_items(items):
    LINKS_FILE.parent.mkdir(parents=True, exist_ok=True)

    temp = LINKS_FILE.with_suffix(".tmp")
    temp.write_text(
        json.dumps(items, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    temp.chmod(0o600)
    temp.replace(LINKS_FILE)

    try:
        pw = pwd.getpwnam("pve-monitor")
        os.chown(LINKS_FILE, pw.pw_uid, pw.pw_gid)
    except Exception:
        pass


def unique_id(items):
    used = {item["id"] for item in items}

    while True:
        ident = secrets.token_hex(6)
        if ident not in used:
            return ident


def find_item(items, selector):
    for item in items:
        if item["id"] == selector:
            return item

    matches = [
        item for item in items
        if str(item.get("name", "")).casefold() == selector.casefold()
    ]

    if len(matches) == 1:
        return matches[0]

    if len(matches) > 1:
        raise SystemExit("FEHLER: Mehrere Einträge mit diesem Namen. Bitte ID verwenden.")

    return None


def cmd_list(args):
    items = read_items()

    if not items:
        print("Keine Menüelemente vorhanden.")
        return

    groups = {
        item["id"]: item.get("name", "")
        for item in items
        if item.get("type") == "group"
    }

    print(f"{'ID':<14} {'TYP':<11} {'NAME':<28} INFO")
    print("-" * 100)

    for item in items:
        item_type = item.get("type", "link")
        name = item.get("name", "")

        if item_type == "link":
            info = item.get("url", "")
            if item.get("group"):
                info += " | Dropdown: " + groups.get(item["group"], item["group"])
        elif item_type == "group":
            info = "eingeklappt" if item.get("collapsed") else "geöffnet"
        else:
            info = ""

        print(f"{item['id']:<14} {item_type:<11} {name[:27]:<28} {info}")


def cmd_add(args):
    items = read_items()

    if len(items) >= MAX_ITEMS:
        raise SystemExit(f"FEHLER: Maximal {MAX_ITEMS} Menüelemente.")

    name = args.name.strip()

    if not name:
        raise SystemExit("FEHLER: Name fehlt.")

    url = normalize_url(args.url)

    for item in items:
        if item.get("type") == "link" and item.get("name", "").casefold() == name.casefold():
            item["url"] = url
            item["target"] = args.target
            write_items(items)
            print(f"Aktualisiert: {name} -> {url}")
            return

    items.append({
        "id": unique_id(items),
        "type": "link",
        "name": name,
        "url": url,
        "target": args.target,
        "group": "",
    })

    write_items(items)
    print(f"Hinzugefügt: {name} -> {url}")


def cmd_edit(args):
    items = read_items()
    item = find_item(items, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    if item["id"] == "router":
        raise SystemExit("FEHLER: Router ist ein fester Systemeintrag.")

    if item.get("type") != "link":
        raise SystemExit(
            "FEHLER: CLI edit unterstützt nur Links. Spezialelemente bitte im Dashboard-Editor bearbeiten."
        )

    if args.name is not None:
        value = args.name.strip()
        if not value:
            raise SystemExit("FEHLER: Neuer Name ist leer.")
        item["name"] = value

    if args.url is not None:
        item["url"] = normalize_url(args.url)

    if args.target is not None:
        item["target"] = args.target

    write_items(items)
    print(f"Geändert: {item['name']} -> {item['url']}")


def cmd_delete(args):
    items = read_items()
    item = find_item(items, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    if item["id"] == "router":
        raise SystemExit("FEHLER: Router ist ein fester Systemeintrag.")

    if item.get("type") == "group":
        for value in items:
            if value.get("type") == "link" and value.get("group") == item["id"]:
                value["group"] = ""

    items = [value for value in items if value["id"] != item["id"]]
    write_items(items)

    print(f"Gelöscht: {item.get('name') or item.get('type')}")


def cmd_move(args):
    items = read_items()
    item = find_item(items, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    if item["id"] == "router":
        raise SystemExit("FEHLER: Router ist fest auf Position 1.")

    old_index = next(
        index for index, value in enumerate(items)
        if value["id"] == item["id"]
    )

    position = str(args.position).strip().lower()

    if position == "top":
        new_index = 1 if items and items[0]["id"] == "router" else 0
    elif position == "bottom":
        new_index = len(items) - 1
    elif position == "up":
        minimum = 1 if items and items[0]["id"] == "router" else 0
        new_index = max(minimum, old_index - 1)
    elif position == "down":
        new_index = min(len(items) - 1, old_index + 1)
    else:
        try:
            requested = int(position)
        except ValueError:
            raise SystemExit(
                "FEHLER: Position muss up, down, top, bottom oder eine Zahl sein."
            )

        minimum = 2 if items and items[0]["id"] == "router" else 1

        if requested < minimum or requested > len(items):
            raise SystemExit(
                f"FEHLER: Position muss zwischen {minimum} und {len(items)} liegen."
            )

        new_index = requested - 1

    moved = items.pop(old_index)
    items.insert(new_index, moved)
    write_items(items)

    print(f"Verschoben -> Position {new_index + 1}")


def parse_import_line(line, lineno):
    line = line.strip()

    if not line or line.startswith("#"):
        return None

    parts = [value.strip() for value in line.split("|")]

    if len(parts) < 2 or len(parts) > 3:
        raise ValueError(
            f"Zeile {lineno}: NAME|URL oder NAME|URL|new/same erwartet."
        )

    name = parts[0]
    url = normalize_url(parts[1])
    target = parts[2].lower() if len(parts) == 3 and parts[2] else "new"

    if target not in ("new", "same"):
        raise ValueError(
            f"Zeile {lineno}: Ziel muss new oder same sein."
        )

    return name, url, target


def cmd_import(args):
    source = Path(args.file)

    if not source.is_file():
        raise SystemExit(f"FEHLER: Datei nicht gefunden: {source}")

    items = read_items()

    for lineno, raw in enumerate(
        source.read_text(encoding="utf-8").splitlines(),
        start=1,
    ):
        parsed = parse_import_line(raw, lineno)

        if parsed is None:
            continue

        name, url, target = parsed

        existing = next(
            (
                item
                for item in items
                if item.get("type") == "link"
                and item.get("name", "").casefold() == name.casefold()
            ),
            None,
        )

        if existing:
            existing["url"] = url
            existing["target"] = target
        else:
            items.append({
                "id": unique_id(items),
                "type": "link",
                "name": name,
                "url": url,
                "target": target,
                "group": "",
            })

    write_items(items)
    print("Import abgeschlossen.")


def cmd_export(args):
    items = read_items()
    target = Path(args.file)

    lines = [
        "# PVE Dashboard Links",
        "# Spezialelemente werden im Web-Editor verwaltet.",
        "# Format: NAME|URL|new",
        "",
    ]

    for item in items:
        if item.get("type") != "link" or item.get("id") == "router":
            continue

        lines.append(
            f"{item['name']}|{item['url']}|{item['target']}"
        )

    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Exportiert: {target}")


def main():
    parser = argparse.ArgumentParser(
        prog="pve-dashboard-link",
        description="Menüelemente des PVE Hardware Monitors verwalten",
    )

    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("list", help="Alle Menüelemente anzeigen")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("add", help="Link hinzufügen oder aktualisieren")
    p.add_argument("name")
    p.add_argument("url")
    p.add_argument("--target", choices=("new", "same"), default="new")
    p.set_defaults(func=cmd_add)

    p = sub.add_parser("edit", help="Link ändern")
    p.add_argument("selector")
    p.add_argument("--name")
    p.add_argument("--url")
    p.add_argument("--target", choices=("new", "same"))
    p.set_defaults(func=cmd_edit)

    p = sub.add_parser("delete", help="Menüelement löschen")
    p.add_argument("selector")
    p.set_defaults(func=cmd_delete)

    p = sub.add_parser("move", help="Menüelement verschieben")
    p.add_argument("selector")
    p.add_argument("position", help="up, down, top, bottom oder Zielposition")
    p.set_defaults(func=cmd_move)

    p = sub.add_parser("import", help="Links importieren")
    p.add_argument("file")
    p.set_defaults(func=cmd_import)

    p = sub.add_parser("export", help="Links exportieren")
    p.add_argument("file")
    p.set_defaults(func=cmd_export)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
PYCLI

chmod 755 "$CLI"

chown pve-monitor:pve-monitor \
    "$(dirname "$LINKS")" \
    "$LINKS" 2>/dev/null || true

chmod 700 "$(dirname "$LINKS")"
chmod 600 "$LINKS"

python3 -m py_compile "$APP"
python3 -m py_compile "$CLI"

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "API-Test:"
curl -fsS http://127.0.0.1:9105/api/links |
    python3 -m json.tool || true

echo
echo "============================================================"
echo " MENÜ-EDITOR V4 INSTALLIERT"
echo "============================================================"
echo
echo "Im Dashboard:"
echo "  ☰ Menü -> ⚙ Dienste verwalten"
echo
echo "Elementtypen:"
echo "  Link"
echo "  Dropdown / Gruppe"
echo "  Überschrift"
echo "  Trennstrich"
echo "  Abstandshalter"
echo
echo "Links können über 'In Dropdown' einer Gruppe zugeordnet werden."
echo
echo "Browser anschließend einmal:"
echo "  STRG + F5"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
