#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-layout-v71-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-layout-v71-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-layout-v71-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
WEB_DATA="/var/lib/pve-sensor-dashboard-web"
LAYOUT_FILE="${WEB_DATA}/dashboard-layout.json"
BACKUP="/home/backups/pve-dashboard-layout-v71-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP fehlt."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

grep -Fq 'id="settingsHubTabUps"' "$INDEX" || {
    echo "FEHLER: USV-Reiter fehlt. Dashboard zuerst auf aktuellen Stand bringen."
    exit 1
}

grep -Fq 'PVE_SETTINGS_REMEMBER_UI_V4' "$INDEX" || {
    echo "FEHLER: aktueller Settings-Login fehlt."
    exit 1
}

mkdir -p "$BACKUP" "$WEB_DATA"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$LAYOUT_FILE" ]] && cp -a "$LAYOUT_FILE" "$BACKUP/dashboard-layout.json"

rollback() {
    echo
    echo "AUTOMATISCHES ROLLBACK"

    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/dashboard-layout.json" ]]; then
        cp -a "$BACKUP/dashboard-layout.json" "$LAYOUT_FILE"
    else
        rm -f "$LAYOUT_FILE"
    fi

    chown root:root "$APP" "$INDEX"
    chmod 644 "$APP" "$INDEX"

    systemctl restart pve-sensor-web.service || true
    systemctl reload nginx || true
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo "============================================================"
echo " DASHBOARD LAYOUT-EDITOR V71"
echo "============================================================"
echo
echo "  - Status-Kacheln verschieben"
echo "  - Diagramme verschieben"
echo "  - Kacheln/Diagramme ein- oder ausblenden"
echo "  - Drag & Drop direkt auf dem Dashboard"
echo "  - serverweit speichern"
echo

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import sys

path = Path(sys.argv[1])
app = path.read_text(encoding="utf-8")

MARKER = "# PVE_DASHBOARD_LAYOUT_API_V71"

if MARKER not in app:
    anchor = '\nif __name__ == "__main__":\n'

    if anchor not in app:
        raise SystemExit(
            "FEHLER: app.py Abschlussanker fehlt."
        )

    backend = r'''

# PVE_DASHBOARD_LAYOUT_API_V71
DASHBOARD_LAYOUT_FILE_V71 = Path(
    "/var/lib/pve-sensor-dashboard-web/dashboard-layout.json"
)

DASHBOARD_CARD_IDS_V71 = [
    "cpu",
    "ups",
    "ram",
    "disk",
    "network",
    "power",
    "guests",
    "pihole",
]

DASHBOARD_CHART_IDS_V71 = [
    "cpu-io",
    "temperature",
    "memory",
    "power",
    "network",
    "disk-io",
    "load",
    "cpu-gpu-temp",
]


def _dashboard_layout_default_v71():
    return {
        "version": 1,
        "cards": list(DASHBOARD_CARD_IDS_V71),
        "charts": list(DASHBOARD_CHART_IDS_V71),
        "hidden": [],
        "card_columns": 4,
        "chart_columns": 2,
    }


def _dashboard_layout_normalize_v71(data):
    default = _dashboard_layout_default_v71()

    if not isinstance(data, dict):
        data = {}

    def normalized_order(key, allowed):
        raw = data.get(key)

        if not isinstance(raw, list):
            raw = []

        out = []

        for item in raw:
            item = str(item)

            if item in allowed and item not in out:
                out.append(item)

        for item in allowed:
            if item not in out:
                out.append(item)

        return out

    cards = normalized_order(
        "cards",
        DASHBOARD_CARD_IDS_V71,
    )

    charts = normalized_order(
        "charts",
        DASHBOARD_CHART_IDS_V71,
    )

    allowed_hidden = {
        f"card:{item}"
        for item in DASHBOARD_CARD_IDS_V71
    } | {
        f"chart:{item}"
        for item in DASHBOARD_CHART_IDS_V71
    }

    hidden_raw = data.get("hidden")

    if not isinstance(hidden_raw, list):
        hidden_raw = []

    hidden = []

    for item in hidden_raw:
        item = str(item)

        if item in allowed_hidden and item not in hidden:
            hidden.append(item)

    try:
        card_columns = int(
            data.get(
                "card_columns",
                default["card_columns"],
            )
        )
    except Exception:
        card_columns = default["card_columns"]

    try:
        chart_columns = int(
            data.get(
                "chart_columns",
                default["chart_columns"],
            )
        )
    except Exception:
        chart_columns = default["chart_columns"]

    card_columns = max(1, min(4, card_columns))
    chart_columns = max(1, min(2, chart_columns))

    return {
        "version": 1,
        "cards": cards,
        "charts": charts,
        "hidden": hidden,
        "card_columns": card_columns,
        "chart_columns": chart_columns,
    }


def _dashboard_layout_read_v71():
    try:
        data = json.loads(
            DASHBOARD_LAYOUT_FILE_V71.read_text(
                encoding="utf-8"
            )
        )
    except Exception:
        data = {}

    return _dashboard_layout_normalize_v71(
        data
    )


def _dashboard_layout_write_v71(data):
    clean = _dashboard_layout_normalize_v71(
        data
    )

    DASHBOARD_LAYOUT_FILE_V71.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    temp = DASHBOARD_LAYOUT_FILE_V71.with_suffix(
        ".tmp"
    )

    temp.write_text(
        json.dumps(
            clean,
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )

    temp.chmod(0o640)
    temp.replace(DASHBOARD_LAYOUT_FILE_V71)

    return clean


@app.get("/api/dashboard/layout")
def dashboard_layout_read_v71():
    return jsonify({
        "ok": True,
        "layout": _dashboard_layout_read_v71(),
    })


@app.post("/api/dashboard/layout")
def dashboard_layout_save_v71():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = verify_control_request(
        payload
    )

    if not allowed:
        return error

    try:
        clean = _dashboard_layout_write_v71(
            payload.get("layout") or {}
        )

        return jsonify({
            "ok": True,
            "layout": clean,
        })
    except Exception as exc:
        return jsonify({
            "error": (
                "Dashboard-Layout konnte nicht "
                f"gespeichert werden: {exc}"
            )
        }), 500


@app.post("/api/dashboard/layout/reset")
def dashboard_layout_reset_v71():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = verify_control_request(
        payload
    )

    if not allowed:
        return error

    try:
        clean = _dashboard_layout_write_v71(
            _dashboard_layout_default_v71()
        )

        return jsonify({
            "ok": True,
            "layout": clean,
        })
    except Exception as exc:
        return jsonify({
            "error": (
                "Dashboard-Layout konnte nicht "
                f"zurückgesetzt werden: {exc}"
            )
        }), 500
'''

    app = app.replace(
        anchor,
        backend + anchor,
        1,
    )

temp = path.with_suffix(".py.layout-v71")
temp.write_text(app, encoding="utf-8")
py_compile.compile(str(temp), doraise=True)
temp.replace(path)

print("[OK] Dashboard Layout API eingebaut.")
PY

chown root:root "$APP"
chmod 644 "$APP"

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_DASHBOARD_LAYOUT_UI_V71"

if MARKER not in html:
    dashboard_tab = re.search(
        r'<button\b'
        r'(?=[^>]*id=["\']settingsHubTabDashboard["\'])'
        r'.*?</button>',
        html,
        re.S | re.I,
    )

    if not dashboard_tab:
        raise SystemExit(
            "FEHLER: Dashboard-Tab wurde nicht gefunden."
        )

    layout_tab = r'''
      <button
        id="settingsHubTabLayout"
        class="settingsHubTab"
        type="button"
        role="tab"
        aria-selected="false"
        onclick="switchDashboardLayoutTabV71()"
      >Layout</button>
'''

    html = (
        html[:dashboard_tab.start()]
        + layout_tab
        + html[dashboard_tab.start():]
    )

    dashboard_panel = re.search(
        r'<div\b'
        r'(?=[^>]*id=["\']settingsHubPanelDashboard["\'])',
        html,
        re.I,
    )

    if not dashboard_panel:
        raise SystemExit(
            "FEHLER: Dashboard-Panel wurde nicht gefunden."
        )

    layout_panel = r'''
    <div
      id="settingsHubPanelLayout"
      class="settingsHubPanel"
      role="tabpanel"
    >
      <div class="layoutEditorV71">
        <div class="layoutEditorIntroV71">
          <strong>Dashboard-Layout</strong>
          <div>
            Kacheln und Diagramme können verschoben, ausgeblendet
            und wieder eingeblendet werden. Das Layout wird auf dem
            Server gespeichert und gilt damit für alle Browser.
          </div>
        </div>

        <div class="layoutColumnsV71">
          <label>
            Status-Kacheln pro Reihe
            <select id="layoutCardColumnsV71">
              <option value="1">1</option>
              <option value="2">2</option>
              <option value="3">3</option>
              <option value="4">4</option>
            </select>
          </label>

          <label>
            Diagramme pro Reihe
            <select id="layoutChartColumnsV71">
              <option value="1">1</option>
              <option value="2">2</option>
            </select>
          </label>
        </div>

        <div class="layoutEditorGridV71">
          <div>
            <h3>Status-Kacheln</h3>
            <div id="layoutCardsListV71" class="layoutListV71"></div>
          </div>

          <div>
            <h3>Diagramme</h3>
            <div id="layoutChartsListV71" class="layoutListV71"></div>
          </div>
        </div>

        <div class="layoutButtonsV71">
          <button
            type="button"
            onclick="startDashboardDirectEditV71()"
          >↕ Direkt auf dem Dashboard verschieben</button>

          <button
            type="button"
            onclick="resetDashboardLayoutV71()"
          >Standard wiederherstellen</button>

          <button
            id="layoutSaveButtonV71"
            type="button"
            onclick="saveDashboardLayoutV71()"
          >Speichern & anwenden</button>
        </div>

        <div id="layoutMessageV71" class="msg"></div>
      </div>
    </div>
'''

    html = (
        html[:dashboard_panel.start()]
        + layout_panel
        + html[dashboard_panel.start():]
    )

    body_end = html.rfind("</body>")

    if body_end < 0:
        raise SystemExit(
            "FEHLER: </body> fehlt."
        )

    toolbar = r'''
<div
  id="dashboardLayoutToolbarV71"
  class="dashboardLayoutToolbarV71"
>
  <strong>Layout bearbeiten</strong>
  <span>Kacheln mit der Maus ziehen.</span>

  <button
    type="button"
    onclick="cancelDashboardDirectEditV71()"
  >Abbrechen</button>

  <button
    type="button"
    onclick="finishDashboardDirectEditV71()"
  >Speichern</button>
</div>
'''

    html = (
        html[:body_end]
        + toolbar
        + "\n"
        + html[body_end:]
    )

    css = r'''
/* PVE_DASHBOARD_LAYOUT_UI_V71 */
.layoutEditorIntroV71{
  margin-bottom:14px;
  padding:12px;
  border:1px solid var(--line);
  border-radius:11px;
  background:#0b1420;
  color:#aebed3;
  font-size:12px;
  line-height:1.55;
}
.layoutEditorIntroV71 strong{
  display:block;
  margin-bottom:4px;
  color:#eef5ff;
}
.layoutColumnsV71{
  display:grid;
  grid-template-columns:1fr 1fr;
  gap:10px;
  margin-bottom:15px;
}
.layoutColumnsV71 label{
  color:#aebed3;
  font-size:11px;
  font-weight:700;
}
.layoutColumnsV71 select{
  width:100%;
  margin-top:5px;
  padding:10px;
  border:1px solid #334762;
  border-radius:9px;
  background:#09121e;
  color:#eef5ff;
}
.layoutEditorGridV71{
  display:grid;
  grid-template-columns:1fr 1fr;
  gap:14px;
}
.layoutEditorGridV71 h3{
  margin:0 0 8px;
  font-size:12px;
  color:#dbe9f8;
}
.layoutListV71{
  border:1px solid var(--line);
  border-radius:10px;
  overflow:hidden;
}
.layoutRowV71{
  display:grid;
  grid-template-columns:auto 1fr auto;
  align-items:center;
  gap:8px;
  padding:8px 9px;
  border-bottom:1px solid var(--line);
  background:#0b1420;
}
.layoutRowV71:last-child{
  border-bottom:0;
}
.layoutRowV71.dragging{
  opacity:.5;
}
.layoutRowV71 input{
  width:auto;
  margin:0;
}
.layoutRowNameV71{
  min-width:0;
  font-size:11px;
  font-weight:700;
}
.layoutRowActionsV71{
  display:flex;
  gap:4px;
}
.layoutRowActionsV71 button{
  padding:5px 8px;
  min-width:30px;
}
.layoutButtonsV71{
  display:flex;
  justify-content:flex-end;
  gap:7px;
  flex-wrap:wrap;
  margin-top:14px;
  padding-top:12px;
  border-top:1px solid var(--line);
}
.dashboardTileHiddenV71{
  display:none!important;
}
.dashboardLayoutEditingV71 .dashboardTileV71{
  cursor:grab;
  outline:2px dashed #64a7ff99!important;
  outline-offset:-4px;
  user-select:none;
}
.dashboardLayoutEditingV71 .dashboardTileV71:active{
  cursor:grabbing;
}
.dashboardLayoutEditingV71 .dashboardTileV71.dragging{
  opacity:.42;
}
.dashboardLayoutToolbarV71{
  display:none;
  position:fixed;
  left:50%;
  bottom:18px;
  transform:translateX(-50%);
  z-index:9999;
  align-items:center;
  gap:9px;
  padding:10px 12px;
  border:1px solid #44658d;
  border-radius:13px;
  background:#0d1827ee;
  box-shadow:0 14px 45px #000a;
}
.dashboardLayoutToolbarV71.show{
  display:flex;
}
.dashboardLayoutToolbarV71 span{
  color:#9db2cd;
  font-size:11px;
}
@media(min-width:1051px){
  .cards.dashboardLayoutColumnsV71{
    grid-template-columns:
      repeat(
        var(--dashboard-card-columns-v71,4),
        minmax(0,1fr)
      )!important;
  }
  .charts.dashboardLayoutColumnsV71{
    grid-template-columns:
      repeat(
        var(--dashboard-chart-columns-v71,2),
        minmax(0,1fr)
      )!important;
  }
}
@media(max-width:760px){
  .layoutEditorGridV71,
  .layoutColumnsV71{
    grid-template-columns:1fr;
  }
}
'''

    if "</style>" not in html:
        raise SystemExit(
            "FEHLER: </style> fehlt."
        )

    html = html.replace(
        "</style>",
        css + "\n</style>",
        1,
    )

    js = r'''
/* PVE_DASHBOARD_LAYOUT_UI_V71 */

const DASHBOARD_LAYOUT_DEFAULT_V71={
  version:1,
  cards:[
    'cpu','ups','ram','disk',
    'network','power','guests','pihole'
  ],
  charts:[
    'cpu-io','temperature','memory','power',
    'network','disk-io','load','cpu-gpu-temp'
  ],
  hidden:[],
  card_columns:4,
  chart_columns:2
};

const DASHBOARD_LAYOUT_NAMES_V71={
  'card:cpu':'CPU',
  'card:ups':'USV / NAS',
  'card:ram':'RAM / Swap',
  'card:disk':'Speicher / Lüfter',
  'card:network':'Netzwerk',
  'card:power':'Leistungsaufnahme',
  'card:guests':'VM / LXC',
  'card:pihole':'Pi-hole · Geblockt in %',
  'chart:cpu-io':'CPU / I/O Wait',
  'chart:temperature':'Temperaturen',
  'chart:memory':'RAM / Systemlaufwerk',
  'chart:power':'Leistungsaufnahme',
  'chart:network':'Netzwerk',
  'chart:disk-io':'Disk I/O',
  'chart:load':'Load Average',
  'chart:cpu-gpu-temp':'CPU / GPU Temperatur'
};

let dashboardLayoutV71=
  JSON.parse(
    JSON.stringify(
      DASHBOARD_LAYOUT_DEFAULT_V71
    )
  );

let dashboardLayoutBeforeDirectEditV71=null;
let dashboardDraggedTileV71=null;

function dashboardTileKeyV71(type,id){
  return `${type}:${id}`;
}

function cloneDashboardLayoutV71(layout){
  return JSON.parse(
    JSON.stringify(layout)
  );
}

function normalizeDashboardLayoutClientV71(layout){
  const source=
    layout&&typeof layout==='object'
      ? layout
      : {};

  const normalizeOrder=(raw,defaults)=>{
    const out=[];

    (Array.isArray(raw)?raw:[]).forEach(id=>{
      id=String(id);

      if(defaults.includes(id)&&!out.includes(id)){
        out.push(id);
      }
    });

    defaults.forEach(id=>{
      if(!out.includes(id)){
        out.push(id);
      }
    });

    return out;
  };

  const clean={
    version:1,
    cards:normalizeOrder(
      source.cards,
      DASHBOARD_LAYOUT_DEFAULT_V71.cards
    ),
    charts:normalizeOrder(
      source.charts,
      DASHBOARD_LAYOUT_DEFAULT_V71.charts
    ),
    hidden:[],
    card_columns:Number(source.card_columns)||4,
    chart_columns:Number(source.chart_columns)||2
  };

  const allowedHidden=new Set([
    ...DASHBOARD_LAYOUT_DEFAULT_V71.cards.map(
      id=>dashboardTileKeyV71('card',id)
    ),
    ...DASHBOARD_LAYOUT_DEFAULT_V71.charts.map(
      id=>dashboardTileKeyV71('chart',id)
    )
  ]);

  (Array.isArray(source.hidden)?source.hidden:[])
    .forEach(item=>{
      item=String(item);

      if(
        allowedHidden.has(item)
        &&!clean.hidden.includes(item)
      ){
        clean.hidden.push(item);
      }
    });

  clean.card_columns=Math.max(
    1,
    Math.min(4,clean.card_columns)
  );

  clean.chart_columns=Math.max(
    1,
    Math.min(2,clean.chart_columns)
  );

  return clean;
}

function identifyDashboardTilesV71(){
  const cards=document.querySelector('.cards');
  const charts=document.querySelector('.charts');

  if(cards){
    cards.classList.add('dashboardLayoutColumnsV71');

    [...cards.children].forEach(tile=>{
      if(!tile.classList.contains('card'))return;

      let id='';

      if(tile.id==='upsCard')id='ups';
      else if(tile.querySelector('#cpu'))id='cpu';
      else if(tile.querySelector('#ram'))id='ram';
      else if(tile.querySelector('#disk'))id='disk';
      else if(tile.querySelector('#net'))id='network';
      else if(tile.querySelector('#power'))id='power';
      else if(tile.querySelector('#guests'))id='guests';
      else if(tile.querySelector('#piholeBlockedPct'))id='pihole';

      if(!id)return;

      tile.dataset.dashboardTileType='card';
      tile.dataset.dashboardTileId=id;
      tile.classList.add('dashboardTileV71');
    });
  }

  const chartMap={
    cCpu:'cpu-io',
    cTemp:'temperature',
    cMem:'memory',
    cPower:'power',
    cNet:'network',
    cIO:'disk-io',
    cLoad:'load',
    cCpuGpu:'cpu-gpu-temp'
  };

  if(charts){
    charts.classList.add('dashboardLayoutColumnsV71');

    [...charts.children].forEach(tile=>{
      if(!tile.classList.contains('chart'))return;

      const canvas=tile.querySelector('canvas');
      const id=canvas?chartMap[canvas.id]:'';

      if(!id)return;

      tile.dataset.dashboardTileType='chart';
      tile.dataset.dashboardTileId=id;
      tile.classList.add('dashboardTileV71');
    });
  }
}

function dashboardTileElementV71(type,id){
  return document.querySelector(
    `.dashboardTileV71`
    +`[data-dashboard-tile-type="${type}"]`
    +`[data-dashboard-tile-id="${id}"]`
  );
}

function applyDashboardLayoutV71(layout){
  identifyDashboardTilesV71();

  dashboardLayoutV71=
    normalizeDashboardLayoutClientV71(layout);

  const cards=document.querySelector('.cards');
  const charts=document.querySelector('.charts');

  if(cards){
    dashboardLayoutV71.cards.forEach(id=>{
      const tile=dashboardTileElementV71('card',id);
      if(tile)cards.appendChild(tile);
    });

    cards.style.setProperty(
      '--dashboard-card-columns-v71',
      String(dashboardLayoutV71.card_columns)
    );
  }

  if(charts){
    dashboardLayoutV71.charts.forEach(id=>{
      const tile=dashboardTileElementV71('chart',id);
      if(tile)charts.appendChild(tile);
    });

    charts.style.setProperty(
      '--dashboard-chart-columns-v71',
      String(dashboardLayoutV71.chart_columns)
    );
  }

  document.querySelectorAll('.dashboardTileV71')
    .forEach(tile=>{
      const key=dashboardTileKeyV71(
        tile.dataset.dashboardTileType,
        tile.dataset.dashboardTileId
      );

      tile.classList.toggle(
        'dashboardTileHiddenV71',
        dashboardLayoutV71.hidden.includes(key)
      );
    });

  if($('layoutCardColumnsV71')){
    $('layoutCardColumnsV71').value=
      String(dashboardLayoutV71.card_columns);
  }

  if($('layoutChartColumnsV71')){
    $('layoutChartColumnsV71').value=
      String(dashboardLayoutV71.chart_columns);
  }
}

async function loadDashboardLayoutV71(){
  try{
    const data=await getJSON('/api/dashboard/layout');
    applyDashboardLayoutV71(data.layout);
  }catch(e){
    console.error('Dashboard Layout:',e);
    applyDashboardLayoutV71(
      DASHBOARD_LAYOUT_DEFAULT_V71
    );
  }
}

function layoutOrderArrayV71(type){
  return type==='card'
    ? dashboardLayoutV71.cards
    : dashboardLayoutV71.charts;
}

function moveLayoutItemV71(type,id,delta){
  const order=layoutOrderArrayV71(type);
  const index=order.indexOf(id);
  const next=index+delta;

  if(index<0||next<0||next>=order.length)return;

  [order[index],order[next]]=[
    order[next],order[index]
  ];

  applyDashboardLayoutV71(dashboardLayoutV71);
  renderDashboardLayoutEditorV71();
}

function toggleLayoutVisibilityV71(type,id,visible){
  const key=dashboardTileKeyV71(type,id);

  dashboardLayoutV71.hidden=
    dashboardLayoutV71.hidden.filter(
      item=>item!==key
    );

  if(!visible){
    dashboardLayoutV71.hidden.push(key);
  }

  applyDashboardLayoutV71(dashboardLayoutV71);
  renderDashboardLayoutEditorV71();
}

function layoutRowV71(type,id,index,total){
  const row=document.createElement('div');
  row.className='layoutRowV71';
  row.draggable=true;

  const checkbox=document.createElement('input');
  checkbox.type='checkbox';

  const key=dashboardTileKeyV71(type,id);

  checkbox.checked=
    !dashboardLayoutV71.hidden.includes(key);

  checkbox.onchange=()=>{
    toggleLayoutVisibilityV71(
      type,
      id,
      checkbox.checked
    );
  };

  const name=document.createElement('div');
  name.className='layoutRowNameV71';
  name.textContent=
    DASHBOARD_LAYOUT_NAMES_V71[key]||id;

  const actions=document.createElement('div');
  actions.className='layoutRowActionsV71';

  const up=document.createElement('button');
  up.type='button';
  up.textContent='↑';
  up.disabled=index===0;
  up.onclick=()=>moveLayoutItemV71(type,id,-1);

  const down=document.createElement('button');
  down.type='button';
  down.textContent='↓';
  down.disabled=index===total-1;
  down.onclick=()=>moveLayoutItemV71(type,id,1);

  actions.append(up,down);
  row.append(checkbox,name,actions);

  row.addEventListener('dragstart',event=>{
    event.dataTransfer.setData(
      'text/plain',
      `${type}:${id}`
    );
    row.classList.add('dragging');
  });

  row.addEventListener('dragend',()=>{
    row.classList.remove('dragging');
  });

  row.addEventListener('dragover',event=>{
    event.preventDefault();
  });

  row.addEventListener('drop',event=>{
    event.preventDefault();

    const raw=event.dataTransfer.getData('text/plain');
    const split=raw.split(':');
    const sourceType=split[0];
    const sourceId=split.slice(1).join(':');

    if(sourceType!==type)return;

    const order=layoutOrderArrayV71(type);
    const from=order.indexOf(sourceId);
    const to=order.indexOf(id);

    if(from<0||to<0||from===to)return;

    const item=order.splice(from,1)[0];
    order.splice(to,0,item);

    applyDashboardLayoutV71(dashboardLayoutV71);
    renderDashboardLayoutEditorV71();
  });

  return row;
}

function renderDashboardLayoutEditorV71(){
  const cards=$('layoutCardsListV71');
  const charts=$('layoutChartsListV71');

  if(!cards||!charts)return;

  cards.innerHTML='';
  charts.innerHTML='';

  dashboardLayoutV71.cards.forEach(
    (id,index)=>{
      cards.appendChild(
        layoutRowV71(
          'card',
          id,
          index,
          dashboardLayoutV71.cards.length
        )
      );
    }
  );

  dashboardLayoutV71.charts.forEach(
    (id,index)=>{
      charts.appendChild(
        layoutRowV71(
          'chart',
          id,
          index,
          dashboardLayoutV71.charts.length
        )
      );
    }
  );
}

function layoutMessageV71(text,kind=''){
  const box=$('layoutMessageV71');
  if(!box)return;

  box.textContent=text;
  box.className=`msg ${kind}`.trim();
}

async function saveDashboardLayoutV71(){
  if(!settingsSessionCode){
    return requestSettingsUnlock('links');
  }

  dashboardLayoutV71.card_columns=
    Number($('layoutCardColumnsV71')?.value||4);

  dashboardLayoutV71.chart_columns=
    Number($('layoutChartColumnsV71')?.value||2);

  applyDashboardLayoutV71(dashboardLayoutV71);

  layoutMessageV71('Layout wird gespeichert ...');

  try{
    const data=await getJSON(
      '/api/dashboard/layout',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          code:settingsSessionCode,
          layout:dashboardLayoutV71
        })
      }
    );

    applyDashboardLayoutV71(data.layout);
    renderDashboardLayoutEditorV71();

    layoutMessageV71(
      'Gespeichert und sofort angewendet.',
      'ok'
    );
  }catch(e){
    layoutMessageV71(e.message,'err');
  }
}

async function resetDashboardLayoutV71(){
  if(!settingsSessionCode){
    return requestSettingsUnlock('links');
  }

  if(!confirm(
    'Dashboard-Layout wirklich auf Standard zurücksetzen?'
  )){
    return;
  }

  try{
    const data=await getJSON(
      '/api/dashboard/layout/reset',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          code:settingsSessionCode
        })
      }
    );

    applyDashboardLayoutV71(data.layout);
    renderDashboardLayoutEditorV71();

    layoutMessageV71(
      'Standardlayout wiederhergestellt.',
      'ok'
    );
  }catch(e){
    layoutMessageV71(e.message,'err');
  }
}

function deactivateOtherSettingsTabsV71(){
  [
    'settingsHubTabLinks',
    'settingsHubTabCategories',
    'settingsHubTabUps',
    'settingsHubTabDashboard'
  ].forEach(id=>{
    const el=$(id);

    if(el){
      el.classList.remove('active');
      el.setAttribute('aria-selected','false');
    }
  });

  [
    'settingsHubPanelLinks',
    'settingsHubPanelCategories',
    'settingsHubPanelUps',
    'settingsHubPanelDashboard'
  ].forEach(id=>{
    $(id)?.classList.remove('active');
  });
}

async function switchDashboardLayoutTabV71(){
  if(!settingsSessionCode){
    return requestSettingsUnlock('links');
  }

  deactivateOtherSettingsTabsV71();

  $('settingsHubTabLayout')?.classList.add('active');
  $('settingsHubTabLayout')?.setAttribute(
    'aria-selected',
    'true'
  );
  $('settingsHubPanelLayout')?.classList.add('active');

  await loadDashboardLayoutV71();
  renderDashboardLayoutEditorV71();
}

const dashboardLayoutLegacySwitchSettingsV71=
  typeof switchUnifiedSettingsTab==='function'
    ? switchUnifiedSettingsTab
    : null;

if(dashboardLayoutLegacySwitchSettingsV71){
  switchUnifiedSettingsTab=async function(tab){
    if(tab==='layout'){
      return switchDashboardLayoutTabV71();
    }

    $('settingsHubTabLayout')?.classList.remove('active');
    $('settingsHubTabLayout')?.setAttribute(
      'aria-selected',
      'false'
    );
    $('settingsHubPanelLayout')?.classList.remove('active');

    return dashboardLayoutLegacySwitchSettingsV71(tab);
  };
}

function updateLayoutFromDashboardDomV71(){
  const cards=document.querySelector('.cards');
  const charts=document.querySelector('.charts');

  if(cards){
    dashboardLayoutV71.cards=[
      ...cards.querySelectorAll(':scope > .dashboardTileV71')
    ].map(
      tile=>tile.dataset.dashboardTileId
    ).filter(Boolean);
  }

  if(charts){
    dashboardLayoutV71.charts=[
      ...charts.querySelectorAll(':scope > .dashboardTileV71')
    ].map(
      tile=>tile.dataset.dashboardTileId
    ).filter(Boolean);
  }
}

function directDragStartV71(event){
  dashboardDraggedTileV71=event.currentTarget;
  dashboardDraggedTileV71.classList.add('dragging');
  event.dataTransfer.effectAllowed='move';
}

function directDragEndV71(event){
  event.currentTarget.classList.remove('dragging');
  dashboardDraggedTileV71=null;
}

function directDragOverV71(event){
  event.preventDefault();

  if(!dashboardDraggedTileV71)return;

  const target=event.currentTarget;

  if(
    target===dashboardDraggedTileV71
    ||target.dataset.dashboardTileType
      !==dashboardDraggedTileV71.dataset.dashboardTileType
  ){
    return;
  }

  const parent=target.parentElement;
  if(!parent)return;

  const rect=target.getBoundingClientRect();
  const before=
    event.clientY<rect.top+(rect.height/2);

  parent.insertBefore(
    dashboardDraggedTileV71,
    before?target:target.nextSibling
  );
}

function setDirectDragHandlersV71(enabled){
  document.querySelectorAll('.dashboardTileV71')
    .forEach(tile=>{
      tile.draggable=enabled;

      if(enabled){
        tile.addEventListener(
          'dragstart',
          directDragStartV71
        );
        tile.addEventListener(
          'dragend',
          directDragEndV71
        );
        tile.addEventListener(
          'dragover',
          directDragOverV71
        );
      }else{
        tile.removeEventListener(
          'dragstart',
          directDragStartV71
        );
        tile.removeEventListener(
          'dragend',
          directDragEndV71
        );
        tile.removeEventListener(
          'dragover',
          directDragOverV71
        );
      }
    });
}

function startDashboardDirectEditV71(){
  identifyDashboardTilesV71();

  dashboardLayoutBeforeDirectEditV71=
    cloneDashboardLayoutV71(dashboardLayoutV71);

  $('settingsHubModal')?.classList.remove('show');

  document.body.classList.add(
    'dashboardLayoutEditingV71'
  );

  $('dashboardLayoutToolbarV71')?.classList.add('show');

  setDirectDragHandlersV71(true);
}

function stopDashboardDirectEditV71(){
  document.body.classList.remove(
    'dashboardLayoutEditingV71'
  );

  $('dashboardLayoutToolbarV71')?.classList.remove('show');

  setDirectDragHandlersV71(false);
}

function cancelDashboardDirectEditV71(){
  stopDashboardDirectEditV71();

  if(dashboardLayoutBeforeDirectEditV71){
    applyDashboardLayoutV71(
      dashboardLayoutBeforeDirectEditV71
    );
  }

  dashboardLayoutBeforeDirectEditV71=null;
}

async function finishDashboardDirectEditV71(){
  updateLayoutFromDashboardDomV71();
  stopDashboardDirectEditV71();

  try{
    const data=await getJSON(
      '/api/dashboard/layout',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          code:settingsSessionCode,
          layout:dashboardLayoutV71
        })
      }
    );

    applyDashboardLayoutV71(data.layout);
    dashboardLayoutBeforeDirectEditV71=null;
  }catch(e){
    alert(
      'Layout konnte nicht gespeichert werden: '
      +e.message
    );

    if(dashboardLayoutBeforeDirectEditV71){
      applyDashboardLayoutV71(
        dashboardLayoutBeforeDirectEditV71
      );
    }

    dashboardLayoutBeforeDirectEditV71=null;
  }
}

$('layoutCardColumnsV71')?.addEventListener(
  'change',
  ()=>{
    dashboardLayoutV71.card_columns=
      Number($('layoutCardColumnsV71').value);

    applyDashboardLayoutV71(dashboardLayoutV71);
  }
);

$('layoutChartColumnsV71')?.addEventListener(
  'change',
  ()=>{
    dashboardLayoutV71.chart_columns=
      Number($('layoutChartColumnsV71').value);

    applyDashboardLayoutV71(dashboardLayoutV71);
  }
);

setTimeout(
  async()=>{
    identifyDashboardTilesV71();
    await loadDashboardLayoutV71();
  },
  0
);
'''

    script_end = html.rfind("</script>")

    if script_end < 0:
        raise SystemExit(
            "FEHLER: </script> fehlt."
        )

    html = (
        html[:script_end]
        + js
        + "\n"
        + html[script_end:]
    )

path.write_text(
    html,
    encoding="utf-8",
)

required = [
    MARKER,
    'id="settingsHubTabLayout"',
    'id="settingsHubPanelLayout"',
    'dashboardLayoutToolbarV71',
    'switchDashboardLayoutTabV71',
    'startDashboardDirectEditV71',
    'saveDashboardLayoutV71',
]

for marker in required:
    if marker not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Marker fehlt: {marker}"
        )

print("[OK] Dashboard Layout-Editor eingebaut.")
PY

chown root:root "$INDEX"
chmod 644 "$INDEX"

if [[ ! -f "$LAYOUT_FILE" ]]; then
    cat > "$LAYOUT_FILE" <<'JSON'
{
  "version": 1,
  "cards": [
    "cpu",
    "ups",
    "ram",
    "disk",
    "network",
    "power",
    "guests",
    "pihole"
  ],
  "charts": [
    "cpu-io",
    "temperature",
    "memory",
    "power",
    "network",
    "disk-io",
    "load",
    "cpu-gpu-temp"
  ],
  "hidden": [],
  "card_columns": 4,
  "chart_columns": 2
}
JSON
fi

chown pve-monitor:pve-monitor "$LAYOUT_FILE"
chmod 640 "$LAYOUT_FILE"

python3 -m py_compile "$APP"

systemctl restart pve-sensor-web.service
nginx -t
systemctl reload nginx

sleep 3

curl -fsS \
    http://127.0.0.1:9105/api/dashboard/layout |
python3 -m json.tool

trap - ERR

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Einstellungen:"
echo "  Webseitenverwaltung | Kategorien | USV | Layout | Dashboard"
echo
echo "Persistenz:"
echo "  $LAYOUT_FILE"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
