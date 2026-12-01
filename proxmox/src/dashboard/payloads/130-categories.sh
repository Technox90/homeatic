#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-kategorien-test-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-kategorien-test-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-kategorien-test-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
DATA_DIR="/var/lib/pve-sensor-dashboard-web"
CATEGORY_FILE="${DATA_DIR}/categories.json"

BACKUP="/home/backups/pve-dashboard-kategorien-test-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP fehlt."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - KATEGORIEN TEST-UPDATE V1"
echo "============================================================"
echo
echo "Ziel:"
echo "  ⚙ Einstellungen"
echo "  [ Webseitenverwaltung ] [ Kategorien ] [ Dashboard ]"
echo
echo "Kategorien:"
echo "  - Immer offen"
echo "  - Geöffnet, aber einklappbar"
echo "  - Eingeklappt, aber aufklappbar"
echo
echo "Technik:"
echo "  Kategorien werden separat gespeichert."
echo "  Das bestehende Link-Backend wird NICHT ersetzt."
echo "  Live-Metriken / Verlauf werden NICHT verändert."
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP" "$DATA_DIR"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$CATEGORY_FILE" ]] && cp -a "$CATEGORY_FILE" "$BACKUP/categories.json"

rollback() {
    echo
    echo "============================================================"
    echo " AUTOMATISCHES ROLLBACK"
    echo "============================================================"
    echo

    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/categories.json" ]]; then
        cp -a "$BACKUP/categories.json" "$CATEGORY_FILE"
    else
        rm -f "$CATEGORY_FILE"
    fi

    chmod 644 "$APP" "$INDEX"
    chown root:root "$APP" "$INDEX"

    if [[ -f "$CATEGORY_FILE" ]]; then
        chmod 600 "$CATEGORY_FILE"
        chown pve-monitor:pve-monitor "$CATEGORY_FILE" 2>/dev/null || true
    fi

    systemctl restart pve-sensor-web.service || true
    systemctl restart nginx || true

    echo "Vorheriger Dashboard-Stand wurde wiederhergestellt."
    echo "Backup:"
    echo "  $BACKUP"
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo "===== 1. BASIS VORHER PRÜFEN ====="

python3 -m py_compile "$APP"

CURRENT_BEFORE="$(
    curl -m 5 -fsS \
        http://127.0.0.1:9105/api/current \
        2>/dev/null || true
)"

if [[ -z "$CURRENT_BEFORE" ]]; then
    echo "FEHLER: /api/current antwortet bereits VOR dem Update nicht."
    echo "Update wird nicht gestartet."
    exit 1
fi

echo "[OK] /api/current funktioniert vor dem Update."

echo
echo "===== 2. KATEGORIE-DATEI VORBEREITEN ====="

if [[ ! -s "$CATEGORY_FILE" ]]; then
    cat > "$CATEGORY_FILE" <<'JSON'
{
  "categories": [],
  "assignments": {}
}
JSON
fi

chmod 600 "$CATEGORY_FILE"
chown pve-monitor:pve-monitor "$CATEGORY_FILE" 2>/dev/null || true

echo "[OK] $CATEGORY_FILE"

echo
echo "===== 3. BACKEND ERWEITERN ====="

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import sys

app_path = Path(sys.argv[1])
app = app_path.read_text(encoding="utf-8")

MARKER = "# PVE_CATEGORY_API_V1"

if MARKER not in app:
    if "import json\n" not in app:
        anchor = "import os\n"
        if anchor in app:
            app = app.replace(anchor, "import json\n" + anchor, 1)
        else:
            app = "import json\n" + app

    if "import secrets\n" not in app:
        anchor = "import sqlite3\n"
        if anchor in app:
            app = app.replace(anchor, anchor + "import secrets\n", 1)
        else:
            app = "import secrets\n" + app

    category_api = r'''
# PVE_CATEGORY_API_V1
CATEGORY_CONFIG_FILE = Path(
    "/var/lib/pve-sensor-dashboard-web/categories.json"
)
_category_config_lock = threading.Lock()


def _category_default_config():
    return {
        "categories": [],
        "assignments": {},
    }


def _category_normalize_mode(value):
    value = str(value or "").strip().lower()

    if value not in (
        "always_open",
        "open",
        "closed",
    ):
        value = "open"

    return value


def _category_read_config():
    with _category_config_lock:
        try:
            data = json.loads(
                CATEGORY_CONFIG_FILE.read_text(
                    encoding="utf-8"
                )
            )
        except Exception:
            data = _category_default_config()

    if not isinstance(data, dict):
        data = _category_default_config()

    raw_categories = data.get("categories", [])
    raw_assignments = data.get("assignments", {})

    if not isinstance(raw_categories, list):
        raw_categories = []

    if not isinstance(raw_assignments, dict):
        raw_assignments = {}

    categories = []
    seen = set()

    for raw in raw_categories:
        if not isinstance(raw, dict):
            continue

        category_id = str(raw.get("id", "")).strip()
        name = str(raw.get("name", "")).strip()

        if (
            not category_id
            or category_id in seen
            or not name
        ):
            continue

        seen.add(category_id)

        categories.append({
            "id": category_id,
            "name": name[:50],
            "mode": _category_normalize_mode(
                raw.get("mode")
            ),
        })

    valid_ids = {
        item["id"]
        for item in categories
    }

    assignments = {}

    for link_id, category_id in raw_assignments.items():
        link_id = str(link_id).strip()
        category_id = str(category_id or "").strip()

        if not link_id:
            continue

        if category_id and category_id not in valid_ids:
            category_id = ""

        assignments[link_id] = category_id

    return {
        "categories": categories,
        "assignments": assignments,
    }


def _category_write_config(data):
    CATEGORY_CONFIG_FILE.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    temp = CATEGORY_CONFIG_FILE.with_suffix(".tmp")

    with _category_config_lock:
        temp.write_text(
            json.dumps(
                data,
                ensure_ascii=False,
                indent=2,
            ) + "\n",
            encoding="utf-8",
        )

        temp.chmod(0o600)
        temp.replace(CATEGORY_CONFIG_FILE)


def _category_verify_request(payload):
    ip = client_ip()

    locked, remaining = rate_state(ip)

    if locked:
        return False, (
            jsonify({
                "error": (
                    "Zu viele Fehlversuche. "
                    f"Noch {remaining} Sekunden gesperrt."
                )
            }),
            429,
        )

    code = str(payload.get("code", ""))

    if not verify_code(code):
        fails, locked_until = record_failure(ip)

        if locked_until > time.time():
            return False, (
                jsonify({
                    "error": (
                        "Zu viele Fehlversuche. "
                        "Diese IP ist 5 Minuten gesperrt."
                    )
                }),
                429,
            )

        return False, (
            jsonify({
                "error": (
                    "Steuer-Code ist falsch. "
                    f"Fehlversuch {fails}/{MAX_FAILS}."
                )
            }),
            403,
        )

    clear_failures(ip)

    return True, None


@app.get("/api/categories")
def category_config_get():
    return jsonify(
        _category_read_config()
    )


@app.post("/api/categories/save")
def category_save():
    payload = request.get_json(silent=True) or {}

    allowed, error = _category_verify_request(payload)
    if not allowed:
        return error

    category_id = str(
        payload.get("id", "") or ""
    ).strip()

    name = str(
        payload.get("name", "")
    ).strip()

    mode = _category_normalize_mode(
        payload.get("mode")
    )

    if not name:
        return jsonify({
            "error": "Kategoriename fehlt."
        }), 400

    if len(name) > 50:
        return jsonify({
            "error": (
                "Kategoriename darf höchstens "
                "50 Zeichen haben."
            )
        }), 400

    data = _category_read_config()
    categories = data["categories"]

    if category_id:
        item = next(
            (
                category
                for category in categories
                if category["id"] == category_id
            ),
            None,
        )

        if item is None:
            return jsonify({
                "error": "Kategorie wurde nicht gefunden."
            }), 404

        item["name"] = name
        item["mode"] = mode

    else:
        used = {
            category["id"]
            for category in categories
        }

        while True:
            category_id = secrets.token_hex(6)
            if category_id not in used:
                break

        categories.append({
            "id": category_id,
            "name": name,
            "mode": mode,
        })

    _category_write_config(data)

    return jsonify({
        "ok": True,
        "id": category_id,
        **_category_read_config(),
    })


@app.post("/api/categories/delete")
def category_delete():
    payload = request.get_json(silent=True) or {}

    allowed, error = _category_verify_request(payload)
    if not allowed:
        return error

    category_id = str(
        payload.get("id", "")
    ).strip()

    if not category_id:
        return jsonify({
            "error": "Kategorie-ID fehlt."
        }), 400

    data = _category_read_config()

    exists = any(
        item["id"] == category_id
        for item in data["categories"]
    )

    if not exists:
        return jsonify({
            "error": "Kategorie wurde nicht gefunden."
        }), 404

    data["categories"] = [
        item
        for item in data["categories"]
        if item["id"] != category_id
    ]

    for link_id, assigned in list(
        data["assignments"].items()
    ):
        if assigned == category_id:
            data["assignments"][link_id] = ""

    _category_write_config(data)

    return jsonify({
        "ok": True,
        **_category_read_config(),
    })


@app.post("/api/categories/reorder")
def category_reorder():
    payload = request.get_json(silent=True) or {}

    allowed, error = _category_verify_request(payload)
    if not allowed:
        return error

    ids = payload.get("ids", [])

    if not isinstance(ids, list):
        return jsonify({
            "error": "Ungültige Sortierung."
        }), 400

    ids = [
        str(value).strip()
        for value in ids
    ]

    data = _category_read_config()

    current_ids = [
        item["id"]
        for item in data["categories"]
    ]

    if (
        len(ids) != len(current_ids)
        or set(ids) != set(current_ids)
        or len(ids) != len(set(ids))
    ):
        return jsonify({
            "error": (
                "Die Kategorienliste hat sich geändert. "
                "Bitte neu laden."
            )
        }), 409

    by_id = {
        item["id"]: item
        for item in data["categories"]
    }

    data["categories"] = [
        by_id[item_id]
        for item_id in ids
    ]

    _category_write_config(data)

    return jsonify({
        "ok": True,
        **_category_read_config(),
    })


@app.post("/api/category-assignment/save")
def category_assignment_save():
    payload = request.get_json(silent=True) or {}

    allowed, error = _category_verify_request(payload)
    if not allowed:
        return error

    link_id = str(
        payload.get("link_id", "")
    ).strip()

    category_id = str(
        payload.get("category_id", "") or ""
    ).strip()

    if not link_id:
        return jsonify({
            "error": "Webseiten-ID fehlt."
        }), 400

    data = _category_read_config()

    valid_categories = {
        item["id"]
        for item in data["categories"]
    }

    if (
        category_id
        and category_id not in valid_categories
    ):
        return jsonify({
            "error": "Kategorie existiert nicht mehr."
        }), 400

    data["assignments"][link_id] = category_id

    _category_write_config(data)

    return jsonify({
        "ok": True,
        **_category_read_config(),
    })


'''

    anchor = '@app.get("/api/current")'

    if anchor not in app:
        raise SystemExit(
            "FEHLER: /api/current wurde in app.py nicht gefunden."
        )

    app = app.replace(
        anchor,
        category_api + anchor,
        1,
    )

temp = app_path.with_suffix(".py.categories-test")
temp.write_text(app, encoding="utf-8")

py_compile.compile(
    str(temp),
    doraise=True,
)

temp.replace(app_path)

print("[OK] Kategorie-API ergänzt.")
print("[OK] Bestehendes Link-Backend blieb unangetastet.")
print("[OK] /api/current-Code blieb unangetastet.")
PY

echo
echo "===== 4. FRONTEND ERWEITERN ====="

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_CATEGORY_UI_TEST_V1"

if MARKER not in html:
    html = html.replace(
        ">Linkverwaltung</button>",
        ">Webseitenverwaltung</button>",
        1,
    )

    html = html.replace(
        "<h2>Linkverwaltung</h2>",
        "<h2>Webseitenverwaltung</h2>",
        1,
    )

    html = html.replace(
        "Linkverwaltung und Dashboard zentral verwalten.",
        "Webseiten, Kategorien und Dashboard zentral verwalten.",
        1,
    )

    categories_tab = '''
      <button
        id="settingsHubTabCategories"
        class="settingsHubTab"
        type="button"
        role="tab"
        aria-selected="false"
        onclick="switchUnifiedSettingsTab('categories')"
      >Kategorien</button>
'''

    dashboard_tab_match = re.search(
        r'(?P<block>'
        r'<button\b'
        r'(?=[^>]*id=["\']settingsHubTabDashboard["\'])'
        r'.*?</button>'
        r')',
        html,
        re.S,
    )

    if not dashboard_tab_match:
        raise SystemExit(
            "FEHLER: Dashboard-Reiter wurde nicht gefunden."
        )

    html = (
        html[:dashboard_tab_match.start()]
        + categories_tab
        + dashboard_tab_match.group("block")
        + html[dashboard_tab_match.end():]
    )

    categories_panel = r'''
    <div
      id="settingsHubPanelCategories"
      class="settingsHubPanel"
      role="tabpanel"
    >
      <div class="categoryEditor">
        <p class="categoryIntro">
          Kategorien gruppieren die Webseiten im Seitenmenü.
          Beim Löschen einer Kategorie bleiben die Webseiten erhalten.
        </p>

        <div id="categoryList" class="categoryList"></div>

        <div class="formGrid categoryForm">
          <div>
            <label for="categoryName">Kategoriename</label>
            <input
              id="categoryName"
              type="text"
              maxlength="50"
              placeholder="z. B. Monitoring"
            >
          </div>

          <div>
            <label for="categoryMode">Verhalten</label>
            <select id="categoryMode">
              <option value="always_open">Immer offen</option>
              <option value="open">Geöffnet, aber einklappbar</option>
              <option value="closed">Eingeklappt, aber aufklappbar</option>
            </select>
          </div>

          <div>
            <label for="categoryCode">Sicherheitscode</label>
            <input
              id="categoryCode"
              type="password"
              autocomplete="off"
              placeholder="Dashboard-Steuer-Code"
            >
          </div>

          <div class="full">
            <div id="categoryMsg" class="msg"></div>
            <div class="smallHint">
              Die Reihenfolge der Kategorien bestimmt die Reihenfolge im Seitenmenü.
            </div>
          </div>
        </div>

        <div class="modalButtons categoryButtons">
          <button
            id="categoryDelete"
            class="secondaryDanger"
            style="display:none"
            onclick="deleteCategory()"
          >Löschen</button>

          <button onclick="clearCategoryForm()">Neu</button>

          <button
            id="categoryOrderSave"
            onclick="saveCategoryOrder()"
          >Sortierung speichern</button>

          <button
            id="categorySave"
            onclick="saveCategory()"
          >Kategorie speichern</button>
        </div>
      </div>
    </div>
'''

    dashboard_panel_anchor = re.search(
        r'<div\b'
        r'(?=[^>]*id=["\']settingsHubPanelDashboard["\'])',
        html,
    )

    if not dashboard_panel_anchor:
        raise SystemExit(
            "FEHLER: Dashboard-Panel wurde nicht gefunden."
        )

    html = (
        html[:dashboard_panel_anchor.start()]
        + categories_panel
        + "\n"
        + html[dashboard_panel_anchor.start():]
    )

    category_select = r'''
      <div id="linkCategoryWrap">
        <label for="linkCategory">Kategorie</label>
        <select id="linkCategory">
          <option value="">Keine Kategorie</option>
        </select>
      </div>
'''

    target_block = re.search(
        r'(?P<block>'
        r'<div\b[^>]*>\s*'
        r'<label\b[^>]*for=["\']linkTarget["\'][^>]*>.*?</label>\s*'
        r'<select\b(?=[^>]*id=["\']linkTarget["\'])[^>]*>.*?</select>\s*'
        r'</div>'
        r')',
        html,
        re.S | re.I,
    )

    if not target_block:
        raise SystemExit(
            "FEHLER: Feld 'Öffnen' der Webseitenverwaltung wurde nicht gefunden."
        )

    html = (
        html[:target_block.start()]
        + category_select
        + "\n"
        + target_block.group("block")
        + html[target_block.end():]
    )

    css = r'''
/* PVE_CATEGORY_UI_TEST_V1 */
.categoryEditor{width:100%}
.categoryIntro{margin-top:0;color:var(--muted);font-size:12px}
.categoryList{
  max-height:310px;
  overflow:auto;
  border:1px solid var(--line);
  border-radius:10px;
  margin-bottom:14px
}
.categoryRow{
  display:flex;
  align-items:center;
  justify-content:space-between;
  gap:10px;
  padding:9px 10px;
  border-bottom:1px solid var(--line)
}
.categoryRow:last-child{border-bottom:0}
.categoryRowMain{min-width:0;flex:1}
.categoryRowName{font-weight:750;color:#eef5ff}
.categoryRowMeta{margin-top:3px;color:var(--muted);font-size:10px}
.categoryRowActions{display:flex;gap:5px;align-items:center}
.categoryRowActions button{padding:6px 9px}
.categoryButtons{border-top:1px solid var(--line);padding-top:12px}
.categoryEmpty{padding:14px;color:var(--muted);font-size:12px}
.navCategory{margin:4px 0 7px}
.navCategoryHeader{
  width:100%;
  display:flex;
  align-items:center;
  gap:8px;
  padding:9px 11px;
  border:0;
  border-radius:8px;
  background:transparent;
  color:#dce7f5;
  text-align:left;
  font-size:12px;
  font-weight:800;
  letter-spacing:.02em
}
.navCategoryHeader.toggleable{cursor:pointer}
.navCategoryHeader.toggleable:hover{background:#172437}
.navCategoryArrow{
  width:14px;
  color:#91a9c6;
  transition:transform .15s ease
}
.navCategory.open .navCategoryArrow{transform:rotate(90deg)}
.navCategory.always-open .navCategoryArrow{visibility:hidden}
.navCategoryChildren{
  display:none;
  margin-left:9px;
  padding-left:7px;
  border-left:1px solid #273a51
}
.navCategory.open .navCategoryChildren,
.navCategory.always-open .navCategoryChildren{display:block}
.navCategoryChildren .navLink{margin:1px 0}
.navUnassignedHeading{
  margin:12px 10px 5px;
  color:#7e93ad;
  font-size:9px;
  font-weight:800;
  letter-spacing:.08em;
  text-transform:uppercase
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

    js = r'''
/* PVE_CATEGORY_UI_TEST_V1 */

let categoryConfig={
  categories:[],
  assignments:{}
};

let editingCategoryId=null;
let categoryOrderDirty=false;

function categoryModeLabel(mode){
  return ({
    always_open:'Immer offen',
    open:'Geöffnet, aber einklappbar',
    closed:'Eingeklappt, aber aufklappbar'
  })[mode]||'Geöffnet, aber einklappbar';
}

async function loadCategoryConfig(){
  try{
    categoryConfig=await getJSON('/api/categories');

    if(!Array.isArray(categoryConfig.categories)){
      categoryConfig.categories=[];
    }

    if(
      !categoryConfig.assignments
      || typeof categoryConfig.assignments!=='object'
    ){
      categoryConfig.assignments={};
    }
  }catch(e){
    console.error('Kategorien:',e);
    categoryConfig={
      categories:[],
      assignments:{}
    };
  }

  refreshLinkCategorySelect();
  renderCategoryList();
}

function refreshLinkCategorySelect(selected){
  const select=$('linkCategory');
  if(!select)return;

  const wanted=
    selected!==undefined
      ? selected
      : select.value;

  select.innerHTML='';

  const none=document.createElement('option');
  none.value='';
  none.textContent='Keine Kategorie';
  select.appendChild(none);

  categoryConfig.categories.forEach(category=>{
    const option=document.createElement('option');
    option.value=category.id;
    option.textContent=category.name;
    select.appendChild(option);
  });

  if(
    wanted
    && categoryConfig.categories.some(
      category=>category.id===wanted
    )
  ){
    select.value=wanted;
  }else{
    select.value='';
  }
}

function categoryStorageKey(id){
  return `pve-category-open-${id}`;
}

function categoryIsOpen(category){
  if(category.mode==='always_open'){
    return true;
  }

  const stored=localStorage.getItem(
    categoryStorageKey(category.id)
  );

  if(stored==='1')return true;
  if(stored==='0')return false;

  return category.mode!=='closed';
}

function toggleCategory(id){
  const category=categoryConfig.categories.find(
    item=>item.id===id
  );

  if(!category||category.mode==='always_open'){
    return;
  }

  const box=$(`navCategory-${id}`);
  if(!box)return;

  const open=!box.classList.contains('open');

  box.classList.toggle('open',open);

  localStorage.setItem(
    categoryStorageKey(id),
    open ? '1' : '0'
  );
}

function makeCategoryNavLink(item){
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

  return a;
}

function renderCategorizedServiceLinks(){
  const box=$('serviceNavLinks');
  if(!box)return;

  box.innerHTML='';

  const links=Array.isArray(serviceLinks)
    ? serviceLinks
    : [];

  if(!links.length){
    const empty=document.createElement('div');
    empty.className='navUrl';
    empty.style.padding='9px 11px';
    empty.textContent='Noch keine Webseiten eingetragen';
    box.appendChild(empty);
    return;
  }

  const assigned=new Set();

  categoryConfig.categories.forEach(category=>{
    const members=links.filter(
      item=>
        categoryConfig.assignments[item.id]
        === category.id
    );

    if(!members.length){
      return;
    }

    members.forEach(
      item=>assigned.add(item.id)
    );

    const wrap=document.createElement('div');
    wrap.className='navCategory';
    wrap.id=`navCategory-${category.id}`;

    if(category.mode==='always_open'){
      wrap.classList.add('always-open');
    }else if(categoryIsOpen(category)){
      wrap.classList.add('open');
    }

    const header=document.createElement('button');
    header.type='button';
    header.className='navCategoryHeader';

    if(category.mode!=='always_open'){
      header.classList.add('toggleable');
      header.onclick=()=>toggleCategory(category.id);
    }

    const arrow=document.createElement('span');
    arrow.className='navCategoryArrow';
    arrow.textContent='›';

    const label=document.createElement('span');
    label.textContent=category.name;

    header.append(arrow,label);

    const children=document.createElement('div');
    children.className='navCategoryChildren';

    members.forEach(
      item=>children.appendChild(
        makeCategoryNavLink(item)
      )
    );

    wrap.append(header,children);
    box.appendChild(wrap);
  });

  const unassigned=links.filter(
    item=>!assigned.has(item.id)
  );

  if(unassigned.length){
    if(categoryConfig.categories.length){
      const heading=document.createElement('div');
      heading.className='navUnassignedHeading';
      heading.textContent='Ohne Kategorie';
      box.appendChild(heading);
    }

    unassigned.forEach(
      item=>box.appendChild(
        makeCategoryNavLink(item)
      )
    );
  }
}

function renderCategoryList(){
  const box=$('categoryList');
  if(!box)return;

  box.innerHTML='';

  if(!categoryConfig.categories.length){
    const empty=document.createElement('div');
    empty.className='categoryEmpty';
    empty.textContent='Noch keine Kategorien angelegt.';
    box.appendChild(empty);
    updateCategoryOrderState();
    return;
  }

  categoryConfig.categories.forEach(
    (category,index)=>{
      const row=document.createElement('div');
      row.className='categoryRow';

      const main=document.createElement('div');
      main.className='categoryRowMain';

      const name=document.createElement('div');
      name.className='categoryRowName';
      name.textContent=category.name;

      const count=Object.values(
        categoryConfig.assignments
      ).filter(
        value=>value===category.id
      ).length;

      const meta=document.createElement('div');
      meta.className='categoryRowMeta';
      meta.textContent=
        `${categoryModeLabel(category.mode)} · `
        + `${count} Webseite${count===1?'':'n'}`;

      main.append(name,meta);

      const actions=document.createElement('div');
      actions.className='categoryRowActions';

      const up=document.createElement('button');
      up.type='button';
      up.textContent='↑';
      up.title='Nach oben';
      up.disabled=index===0;
      up.onclick=()=>moveCategory(category.id,-1);

      const down=document.createElement('button');
      down.type='button';
      down.textContent='↓';
      down.title='Nach unten';
      down.disabled=
        index===categoryConfig.categories.length-1;
      down.onclick=()=>moveCategory(category.id,1);

      const edit=document.createElement('button');
      edit.type='button';
      edit.textContent='Bearbeiten';
      edit.onclick=()=>editCategory(category.id);

      actions.append(up,down,edit);
      row.append(main,actions);
      box.appendChild(row);
    }
  );

  updateCategoryOrderState();
}

function updateCategoryOrderState(){
  const button=$('categoryOrderSave');
  if(!button)return;

  button.disabled=!categoryOrderDirty;
}

function moveCategory(id,delta){
  const index=categoryConfig.categories.findIndex(
    item=>item.id===id
  );

  if(index<0)return;

  const next=index+delta;

  if(
    next<0
    || next>=categoryConfig.categories.length
  ){
    return;
  }

  const copy=[...categoryConfig.categories];

  [copy[index],copy[next]]=[
    copy[next],copy[index]
  ];

  categoryConfig.categories=copy;
  categoryOrderDirty=true;

  renderCategoryList();
  renderCategorizedServiceLinks();
}

function editCategory(id){
  const item=categoryConfig.categories.find(
    category=>category.id===id
  );

  if(!item)return;

  editingCategoryId=id;

  $('categoryName').value=item.name;
  $('categoryMode').value=item.mode||'open';
  $('categoryCode').value='';
  $('categoryDelete').style.display='';

  $('categoryMsg').textContent='Kategorie wird bearbeitet.';
  $('categoryMsg').className='msg';
}

function clearCategoryForm(){
  editingCategoryId=null;

  $('categoryName').value='';
  $('categoryMode').value='open';
  $('categoryCode').value='';
  $('categoryDelete').style.display='none';

  $('categoryMsg').textContent='';
  $('categoryMsg').className='msg';
}

async function saveCategory(){
  const name=$('categoryName').value.trim();
  const code=$('categoryCode').value;

  if(!name){
    $('categoryMsg').textContent=
      'Bitte einen Kategorienamen eingeben.';
    $('categoryMsg').className='msg err';
    return;
  }

  if(code.length<6){
    $('categoryMsg').textContent=
      'Bitte den Dashboard-Sicherheitscode eingeben.';
    $('categoryMsg').className='msg err';
    return;
  }

  $('categorySave').disabled=true;

  try{
    const data=await getJSON(
      '/api/categories/save',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          ...(editingCategoryId
            ? {id:editingCategoryId}
            : {}),
          name,
          mode:$('categoryMode').value,
          code
        })
      }
    );

    categoryConfig={
      categories:data.categories||[],
      assignments:data.assignments||{}
    };

    editingCategoryId=data.id||null;
    categoryOrderDirty=false;

    refreshLinkCategorySelect();
    renderCategoryList();
    renderCategorizedServiceLinks();

    $('categoryCode').value='';
    $('categoryDelete').style.display='';

    $('categoryMsg').textContent='Kategorie gespeichert.';
    $('categoryMsg').className='msg ok';

  }catch(e){
    $('categoryMsg').textContent=e.message;
    $('categoryMsg').className='msg err';
  }finally{
    $('categorySave').disabled=false;
  }
}

async function deleteCategory(){
  if(!editingCategoryId)return;

  const item=categoryConfig.categories.find(
    category=>category.id===editingCategoryId
  );

  const code=$('categoryCode').value;

  if(code.length<6){
    $('categoryMsg').textContent=
      'Zum Löschen den Sicherheitscode eingeben.';
    $('categoryMsg').className='msg err';
    return;
  }

  if(!confirm(
    `Kategorie "${item?.name||''}" löschen?\n`
    + 'Die Webseiten bleiben erhalten und werden auf '
    + '"Keine Kategorie" gesetzt.'
  )){
    return;
  }

  $('categoryDelete').disabled=true;

  try{
    const data=await getJSON(
      '/api/categories/delete',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          id:editingCategoryId,
          code
        })
      }
    );

    categoryConfig={
      categories:data.categories||[],
      assignments:data.assignments||{}
    };

    categoryOrderDirty=false;
    clearCategoryForm();

    refreshLinkCategorySelect();
    renderCategoryList();
    renderCategorizedServiceLinks();

    $('categoryMsg').textContent=
      'Kategorie gelöscht. Webseiten wurden nicht gelöscht.';
    $('categoryMsg').className='msg ok';

  }catch(e){
    $('categoryMsg').textContent=e.message;
    $('categoryMsg').className='msg err';
  }finally{
    $('categoryDelete').disabled=false;
  }
}

async function saveCategoryOrder(){
  if(!categoryOrderDirty){
    return;
  }

  const code=$('categoryCode').value;

  if(code.length<6){
    $('categoryMsg').textContent=
      'Zum Speichern der Sortierung den Sicherheitscode eingeben.';
    $('categoryMsg').className='msg err';
    return;
  }

  $('categoryOrderSave').disabled=true;

  try{
    const data=await getJSON(
      '/api/categories/reorder',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          ids:categoryConfig.categories.map(
            item=>item.id
          ),
          code
        })
      }
    );

    categoryConfig={
      categories:data.categories||[],
      assignments:data.assignments||{}
    };

    categoryOrderDirty=false;
    $('categoryCode').value='';

    renderCategoryList();
    renderCategorizedServiceLinks();

    $('categoryMsg').textContent=
      'Kategorie-Sortierung gespeichert.';
    $('categoryMsg').className='msg ok';

  }catch(e){
    $('categoryMsg').textContent=e.message;
    $('categoryMsg').className='msg err';
  }finally{
    updateCategoryOrderState();
  }
}

async function saveLinkCategoryAssignment(
  linkId,
  categoryId,
  code
){
  const data=await getJSON(
    '/api/category-assignment/save',
    {
      method:'POST',
      headers:{
        'Content-Type':'application/json'
      },
      body:JSON.stringify({
        link_id:linkId,
        category_id:categoryId||'',
        code
      })
    }
  );

  categoryConfig={
    categories:data.categories||[],
    assignments:data.assignments||{}
  };
}

const categoryOriginalLoadServiceLinks=
  typeof loadServiceLinks==='function'
    ? loadServiceLinks
    : null;

if(categoryOriginalLoadServiceLinks){
  loadServiceLinks=async function(...args){
    const result=
      await categoryOriginalLoadServiceLinks.apply(
        this,
        args
      );

    await loadCategoryConfig();
    renderCategorizedServiceLinks();

    return result;
  };
}

renderServiceLinks=function(){
  renderCategorizedServiceLinks();
};

const categoryOriginalEditLink=
  typeof editLink==='function'
    ? editLink
    : null;

if(categoryOriginalEditLink){
  editLink=function(id,...args){
    const result=
      categoryOriginalEditLink.call(
        this,
        id,
        ...args
      );

    refreshLinkCategorySelect(
      categoryConfig.assignments[id]||''
    );

    return result;
  };
}

const categoryOriginalClearLinkForm=
  typeof clearLinkForm==='function'
    ? clearLinkForm
    : null;

if(categoryOriginalClearLinkForm){
  clearLinkForm=function(...args){
    const result=
      categoryOriginalClearLinkForm.apply(
        this,
        args
      );

    refreshLinkCategorySelect('');

    return result;
  };
}

const categoryOriginalSaveLink=
  typeof saveLink==='function'
    ? saveLink
    : null;

if(categoryOriginalSaveLink){
  saveLink=async function(...args){
    const beforeIds=new Set(
      (serviceLinks||[]).map(
        item=>item.id
      )
    );

    const editId=
      typeof editingLinkId!=='undefined'
        ? editingLinkId
        : null;

    const selectedCategory=
      $('linkCategory')
        ? $('linkCategory').value
        : '';

    const code=
      $('linkCode')
        ? $('linkCode').value
        : '';

    const result=
      await categoryOriginalSaveLink.apply(
        this,
        args
      );

    let savedId=null;

    if(
      editId
      && (serviceLinks||[]).some(
        item=>item.id===editId
      )
      && (
        typeof editingLinkId==='undefined'
        || editingLinkId===null
      )
    ){
      savedId=editId;
    }

    if(!savedId){
      const added=(serviceLinks||[]).filter(
        item=>!beforeIds.has(item.id)
      );

      if(added.length===1){
        savedId=added[0].id;
      }
    }

    if(savedId&&code.length>=6){
      try{
        await saveLinkCategoryAssignment(
          savedId,
          selectedCategory,
          code
        );

        renderCategorizedServiceLinks();
        renderCategoryList();

        if($('linkMsg')){
          $('linkMsg').textContent=
            'Webseite gespeichert und Kategorie zugeordnet.';
          $('linkMsg').className='msg ok';
        }

      }catch(e){
        if($('linkMsg')){
          $('linkMsg').textContent=
            'Webseite wurde gespeichert, '
            + 'aber Kategorie konnte nicht gespeichert werden: '
            + e.message;
          $('linkMsg').className='msg err';
        }
      }
    }

    return result;
  };
}

setUnifiedSettingsTab=function(tab){
  const wanted=
    ['links','categories','dashboard'].includes(tab)
      ? tab
      : 'links';

  const mapping={
    links:[
      'settingsHubTabLinks',
      'settingsHubPanelLinks'
    ],
    categories:[
      'settingsHubTabCategories',
      'settingsHubPanelCategories'
    ],
    dashboard:[
      'settingsHubTabDashboard',
      'settingsHubPanelDashboard'
    ]
  };

  Object.entries(mapping).forEach(
    ([name,[tabId,panelId]])=>{
      const active=name===wanted;
      const tabEl=$(tabId);
      const panelEl=$(panelId);

      if(tabEl){
        tabEl.classList.toggle('active',active);
        tabEl.setAttribute(
          'aria-selected',
          String(active)
        );
      }

      if(panelEl){
        panelEl.classList.toggle('active',active);
      }
    }
  );
};

const categoryOriginalPrepareUnifiedSettingsTab=
  typeof prepareUnifiedSettingsTab==='function'
    ? prepareUnifiedSettingsTab
    : null;

prepareUnifiedSettingsTab=async function(tab){
  if(tab==='categories'){
    await loadCategoryConfig();
    clearCategoryForm();
    return;
  }

  if(categoryOriginalPrepareUnifiedSettingsTab){
    return await categoryOriginalPrepareUnifiedSettingsTab(tab);
  }
};

openUnifiedSettings=async function(tab='links'){
  closeNav();

  if(
    typeof initializeUnifiedSettings==='function'
  ){
    initializeUnifiedSettings();
  }

  const wanted=
    ['links','categories','dashboard'].includes(tab)
      ? tab
      : 'links';

  await prepareUnifiedSettingsTab(wanted);
  setUnifiedSettingsTab(wanted);

  $('settingsHubModal').classList.add('show');
};

switchUnifiedSettingsTab=async function(tab){
  const wanted=
    ['links','categories','dashboard'].includes(tab)
      ? tab
      : 'links';

  await prepareUnifiedSettingsTab(wanted);
  setUnifiedSettingsTab(wanted);
};

setTimeout(async()=>{
  await loadCategoryConfig();
  renderCategorizedServiceLinks();
},0);

'''

    init = re.search(
        r'\(async\(\)=>\{',
        html,
    )

    if not init:
        raise SystemExit(
            "FEHLER: JavaScript-Hauptinitialisierung wurde nicht gefunden."
        )

    html = (
        html[:init.start()]
        + js
        + "\n"
        + html[init.start():]
    )

required = [
    MARKER,
    'id="settingsHubTabCategories"',
    'id="settingsHubPanelCategories"',
    'id="linkCategory"',
    "renderCategorizedServiceLinks",
    "saveLinkCategoryAssignment",
    "Webseitenverwaltung",
]

for item in required:
    if item not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Prüfung fehlgeschlagen: {item}"
        )

temp = path.with_suffix(".html.categories-test")
temp.write_text(
    html,
    encoding="utf-8",
)
temp.replace(path)

print("[OK] Reiter 'Webseitenverwaltung' eingerichtet.")
print("[OK] Reiter 'Kategorien' ergänzt.")
print("[OK] Reiter 'Dashboard' bleibt bestehen.")
print("[OK] Kategorie-Auswahl in Webseitenverwaltung ergänzt.")
print("[OK] Seitenmenü kann Webseiten nach Kategorien gruppieren.")
PY

chmod 644 "$APP" "$INDEX"
chown root:root "$APP" "$INDEX"

echo
echo "===== 5. SYNTAX / JAVASCRIPT PRÜFEN ====="

python3 -m py_compile "$APP"
echo "[OK] app.py"

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-dashboard-category-test.js <<'PY'
from pathlib import Path
import re
import sys

html = Path(sys.argv[1]).read_text(
    encoding="utf-8"
)

scripts = re.findall(
    r"<script[^>]*>(.*?)</script>",
    html,
    re.S | re.I,
)

Path(sys.argv[2]).write_text(
    "\n".join(scripts),
    encoding="utf-8",
)
PY

    node --check /tmp/pve-dashboard-category-test.js
    rm -f /tmp/pve-dashboard-category-test.js
    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht installiert; JavaScript-Syntaxprüfung übersprungen."
fi

echo
echo "===== 6. WEB-DIENST NEU STARTEN ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 4

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

echo "[OK] Webdienst aktiv"
echo "[OK] nginx aktiv"

echo
echo "===== 7. API NACH UPDATE PRÜFEN ====="

CURRENT_AFTER="$(
    curl -m 5 -fsS \
        http://127.0.0.1:9105/api/current \
        2>/dev/null || true
)"

if [[ -z "$CURRENT_AFTER" ]]; then
    echo "FEHLER: /api/current antwortet nach dem Update nicht."
    false
fi

echo "[OK] /api/current antwortet weiterhin."

CATEGORY_AFTER="$(
    curl -m 5 -fsS \
        http://127.0.0.1:9105/api/categories \
        2>/dev/null || true
)"

if [[ -z "$CATEGORY_AFTER" ]]; then
    echo "FEHLER: /api/categories antwortet nicht."
    false
fi

echo "[OK] /api/categories antwortet."

echo
echo "Kategorie-API:"
echo "$CATEGORY_AFTER" |
    python3 -m json.tool 2>/dev/null || echo "$CATEGORY_AFTER"

echo
echo "===== 8. LIVE-WERTE KURZ PRÜFEN ====="

echo "$CURRENT_AFTER" |
python3 -c '
import json
import sys

data=json.load(sys.stdin)

for key in (
    "cpu_percent",
    "ram_percent",
    "board_temp",
    "net_rx_bps",
):
    print(f"  {key}: {data.get(key)}")
'

trap - ERR

echo
echo "============================================================"
echo " TEST-UPDATE ERFOLGREICH"
echo "============================================================"
echo
echo "Live-Metrik-API funktioniert weiterhin."
echo
echo "Jetzt im Browser:"
echo "  STRG + F5"
echo
echo "Dann:"
echo "  ☰ Menü -> ⚙ Einstellungen"
echo
echo "Reiter:"
echo "  1. Webseitenverwaltung"
echo "  2. Kategorien"
echo "  3. Dashboard"
echo
echo "Empfohlener Test:"
echo "  1. Kategorie 'Router' anlegen"
echo "  2. Modus 'Immer offen' wählen"
echo "  3. Kategorie 'Monitoring' anlegen"
echo "  4. Fritz!Box / Router der Kategorie Router zuweisen"
echo "  5. Uptime Kuma der Kategorie Monitoring zuweisen"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
