#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-usv-karte-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-usv-karte-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-usv-karte-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
UPS_CONFIG="/etc/pve-sensor-dashboard/ups-source.json"
UPS_STATUS_URL="${PVE_DASHBOARD_UPS_STATUS_URL:-http://192.168.178.111/api/status}"

BACKUP="/home/backups/pve-dashboard-usv-karte-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP fehlt."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - USV / NAS KARTE"
echo "============================================================"
echo
echo "Quelle:"
echo "  $UPS_STATUS_URL"
echo
echo "Umbau:"
echo "  - Mainboard-Karte -> USV / NAS"
echo "  - USV-Karte verwendet denselben Rahmen wie das restliche Dashboard"
echo "  - Mainboard-Temperatur -> CPU-Unterzeile"
echo "  - USV-Ladestand / Laufzeit / Quelle / Akku / Last / Modell"
echo "  - fehlende Hardwarewerte werden nicht mehr als '-' angezeigt"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP" "$(dirname "$UPS_CONFIG")"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$UPS_CONFIG" ]] && cp -a "$UPS_CONFIG" "$BACKUP/ups-source.json"

rollback() {
    echo
    echo "============================================================"
    echo " AUTOMATISCHES ROLLBACK"
    echo "============================================================"

    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/ups-source.json" ]]; then
        cp -a "$BACKUP/ups-source.json" "$UPS_CONFIG"
    fi

    chown root:root "$APP" "$INDEX"
    chmod 644 "$APP" "$INDEX"

    systemctl restart pve-sensor-web.service || true
    systemctl restart nginx || true

    echo "Vorheriger Dashboard-Stand wiederhergestellt."
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo
echo "===== 1. USV-QUELLE SPEICHERN ====="

python3 - "$UPS_CONFIG" "$UPS_STATUS_URL" <<'PY'
from pathlib import Path
import json
import sys

path = Path(sys.argv[1])
url = sys.argv[2].strip()

if not url.startswith(("http://", "https://")):
    raise SystemExit("FEHLER: UPS-Status-URL muss mit http:// oder https:// beginnen.")

path.parent.mkdir(parents=True, exist_ok=True)

tmp = path.with_suffix(".tmp")
tmp.write_text(
    json.dumps(
        {
            "status_url": url,
            "display_name": "NAS",
        },
        ensure_ascii=False,
        indent=2,
    ) + "\n",
    encoding="utf-8",
)
tmp.chmod(0o644)
tmp.replace(path)
PY

chown root:root "$UPS_CONFIG"
chmod 644 "$UPS_CONFIG"

echo "[OK] $UPS_CONFIG"

echo
echo "===== 2. PVE-UPS DIREKT TESTEN ====="

if UPS_RAW="$(curl -fsS --connect-timeout 3 --max-time 8 "$UPS_STATUS_URL" 2>/dev/null)"; then
    echo "[OK] PVE-UPS /api/status erreichbar."

    printf '%s' "$UPS_RAW" |
    python3 -c '
import json
import sys

data = json.load(sys.stdin)
ups = data.get("ups") or []

print(f"  UPS-Einträge: {len(ups)}")

if ups:
    u = ups[0]
    for key in (
        "name",
        "type",
        "reachable",
        "manufacturer",
        "model",
        "power_source",
        "battery_status",
        "battery_charge_pct",
        "runtime_remaining_min",
        "load_pct",
        "ups_load_pct",
        "last_poll",
    ):
        if key in u:
            print(f"  {key}: {u.get(key)}")
'
else
    echo "[WARNUNG] $UPS_STATUS_URL ist vom Proxmox-Host aktuell nicht erreichbar."
    echo "Das Dashboard wird trotzdem installiert und zeigt dann 'USV nicht erreichbar'."
fi

echo
echo "===== 3. DASHBOARD-BACKEND ERWEITERN ====="

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import sys

path = Path(sys.argv[1])
app = path.read_text(encoding="utf-8")

MARKER = "# PVE_DASHBOARD_UPS_CARD_V1"

if MARKER not in app:
    # Imports
    if "import json\n" not in app:
        app = app.replace(
            "import os\n",
            "import json\nimport os\n",
            1,
        )

    if "import urllib.request\n" not in app:
        app = app.replace(
            "import time\n",
            "import time\nimport urllib.error\nimport urllib.request\n",
            1,
        )

    constants_anchor = 'POWER_HELPER = "/usr/local/sbin/pve-sensor-powerctl"\n'

    if constants_anchor not in app:
        raise SystemExit(
            "FEHLER: POWER_HELPER-Anker in app.py wurde nicht gefunden."
        )

    constants = r'''
# PVE_DASHBOARD_UPS_CARD_V1
UPS_SOURCE_FILE = Path("/etc/pve-sensor-dashboard/ups-source.json")
UPS_DEFAULT_STATUS_URL = "http://192.168.178.111/api/status"

_ups_cache_lock = threading.Lock()
_ups_cache = {
    "fetched_at": 0.0,
    "data": None,
}
UPS_CACHE_SECONDS = 10
UPS_STALE_SECONDS = 180

'''

    app = app.replace(
        constants_anchor,
        constants_anchor + constants,
        1,
    )

    helper_anchor = "\ndef client_ip():\n"

    if helper_anchor not in app:
        raise SystemExit(
            "FEHLER: client_ip()-Anker wurde nicht gefunden."
        )

    helpers = r'''

def ups_source_config():
    result = {
        "status_url": UPS_DEFAULT_STATUS_URL,
        "display_name": "NAS",
    }

    try:
        raw = json.loads(
            UPS_SOURCE_FILE.read_text(encoding="utf-8")
        )

        if isinstance(raw, dict):
            url = str(raw.get("status_url") or "").strip()
            name = str(raw.get("display_name") or "").strip()

            if url.startswith(("http://", "https://")):
                result["status_url"] = url

            if name:
                result["display_name"] = name[:40]
    except Exception:
        pass

    return result


def _ups_num(value, low=None, high=None):
    try:
        value = float(value)

        if low is not None and value < low:
            return None

        if high is not None and value > high:
            return None

        return value
    except Exception:
        return None


def _ups_recursive_value(obj, wanted_keys):
    wanted = {
        str(key).lower()
        for key in wanted_keys
    }

    if isinstance(obj, dict):
        # Direct key first, so a top-level normalized value wins.
        for key, value in obj.items():
            if str(key).lower() in wanted and value not in (None, ""):
                return value

        for value in obj.values():
            found = _ups_recursive_value(value, wanted)
            if found not in (None, ""):
                return found

    elif isinstance(obj, list):
        for value in obj:
            found = _ups_recursive_value(value, wanted)
            if found not in (None, ""):
                return found

    return None


def _normalize_ups_snapshot(payload, cfg):
    ups_list = payload.get("ups") if isinstance(payload, dict) else None

    if not isinstance(ups_list, list) or not ups_list:
        return {
            "ok": False,
            "reachable": False,
            "configured": False,
            "source_url": cfg["status_url"],
            "display_name": cfg["display_name"],
            "error": "PVE-UPS liefert keinen konfigurierten UPS-Eintrag.",
        }

    # Bevorzugt einen erreichbaren UPS-Eintrag.
    ups = next(
        (
            item
            for item in ups_list
            if isinstance(item, dict) and item.get("reachable") is True
        ),
        None,
    )

    if ups is None:
        ups = next(
            (
                item
                for item in ups_list
                if isinstance(item, dict)
            ),
            {},
        )

    # PVE-UPS /api/status stellt die für Shutdown relevanten Werte direkt
    # normalisiert bereit. "load" ist versionsabhängig; deshalb mehrere
    # mögliche Schreibweisen inklusive verschachtelter/raw Werte unterstützen.
    load_raw = _ups_recursive_value(
        ups,
        (
            "load_pct",
            "load_percent",
            "ups_load_pct",
            "ups.load",
            "load",
        ),
    )

    appliance = (
        payload.get("appliance")
        if isinstance(payload.get("appliance"), dict)
        else {}
    )

    return {
        "ok": True,
        "configured": True,
        "source_url": cfg["status_url"],
        "display_name": cfg["display_name"],
        "name": ups.get("name"),
        "type": ups.get("type"),
        "reachable": bool(ups.get("reachable")),
        "manufacturer": ups.get("manufacturer"),
        "model": ups.get("model"),
        "last_poll": ups.get("last_poll"),
        "power_source": ups.get("power_source"),
        "battery_status": ups.get("battery_status"),
        "runtime_remaining_min": _ups_num(
            ups.get("runtime_remaining_min"),
            0,
            100000,
        ),
        "battery_charge_pct": _ups_num(
            ups.get("battery_charge_pct"),
            0,
            100,
        ),
        "load_pct": _ups_num(
            load_raw,
            0,
            100,
        ),
        "alarm": bool(ups.get("alarm")),
        "triggered": bool(ups.get("triggered")),
        "error": ups.get("error"),
        "engine_state": appliance.get("engine_state"),
        "dry_run": appliance.get("dry_run"),
        "pve_ups_version": appliance.get("version"),
    }


def read_ups_status():
    cfg = ups_source_config()
    now = time.time()

    with _ups_cache_lock:
        cached = _ups_cache.get("data")
        fetched_at = float(_ups_cache.get("fetched_at") or 0)

        if cached is not None and now - fetched_at < UPS_CACHE_SECONDS:
            return dict(cached)

    req = urllib.request.Request(
        cfg["status_url"],
        headers={
            "User-Agent": "PVE-Hardware-Monitor/UPS",
            "Accept": "application/json",
        },
    )

    try:
        with urllib.request.urlopen(
            req,
            timeout=4,
        ) as response:
            raw = response.read(1024 * 1024)

        payload = json.loads(raw.decode("utf-8", "replace"))

        if not isinstance(payload, dict):
            raise ValueError("PVE-UPS Antwort ist kein JSON-Objekt.")

        result = _normalize_ups_snapshot(
            payload,
            cfg,
        )

        result["stale"] = False
        result["dashboard_query_at"] = int(now)

        with _ups_cache_lock:
            _ups_cache["fetched_at"] = now
            _ups_cache["data"] = dict(result)

        return result

    except Exception as exc:
        with _ups_cache_lock:
            cached = _ups_cache.get("data")
            fetched_at = float(_ups_cache.get("fetched_at") or 0)

        if cached is not None and now - fetched_at <= UPS_STALE_SECONDS:
            result = dict(cached)
            result["stale"] = True
            result["fetch_error"] = str(exc)
            return result

        return {
            "ok": False,
            "reachable": False,
            "configured": True,
            "source_url": cfg["status_url"],
            "display_name": cfg["display_name"],
            "stale": False,
            "error": str(exc),
        }

'''

    app = app.replace(
        helper_anchor,
        helpers + helper_anchor,
        1,
    )

    route_anchor = '@app.get("/api/current")\ndef current():\n'

    if route_anchor not in app:
        raise SystemExit(
            "FEHLER: /api/current-Anker wurde nicht gefunden."
        )

    route = r'''@app.get("/api/ups")
def ups_status():
    # PVE-UPS /api/status ist read-only; Fehler der externen Quelle
    # dürfen die Hardware-Metrik-API nie offline setzen.
    return jsonify(read_ups_status())


'''

    app = app.replace(
        route_anchor,
        route + route_anchor,
        1,
    )

temp = path.with_suffix(".py.ups-card")
temp.write_text(app, encoding="utf-8")

py_compile.compile(
    str(temp),
    doraise=True,
)

temp.replace(path)

print("[OK] /api/ups Backend eingebaut.")
PY

chmod 644 "$APP"
chown root:root "$APP"

echo
echo "===== 4. DASHBOARD-FRONTEND UMBAUEN ====="

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_DASHBOARD_UPS_CARD_V1"

if MARKER not in html:
    old_card = '''  <div class="card">
    <div class="label">Mainboard / Sensorik</div>
    <div class="value" id="board">–</div>
    <div class="sub" id="boardSub">–</div>
  </div>
'''

    new_card = '''  <div class="card ups-card ups-offline" id="upsCard">
    <div class="ups-head">
      <div class="label">USV / NAS</div>
      <div class="ups-badge" id="upsBadge">192.168.178.111</div>
    </div>
    <div class="value" id="upsValue">–</div>
    <div class="sub" id="upsSub">USV-Daten werden geladen</div>
    <div class="ups-meter"><span id="upsMeter"></span></div>
    <div class="sub ups-meta" id="upsMeta">PVE-UPS</div>
  </div>
'''

    if old_card not in html:
        raise SystemExit(
            "FEHLER: Mainboard-Karte wurde nicht gefunden."
        )

    html = html.replace(
        old_card,
        new_card,
        1,
    )

    css = r'''
/* PVE_DASHBOARD_UPS_CARD_V1 */
.ups-card{
  /* Gleicher Rahmen wie alle anderen Dashboard-Karten. */
  border-color:var(--line);
  box-shadow:none;
}
.ups-card.ups-ok,
.ups-card.ups-warning,
.ups-card.ups-danger,
.ups-card.ups-offline{
  border-color:var(--line);
  box-shadow:none;
}
.ups-head{
  display:flex;
  align-items:center;
  justify-content:space-between;
  gap:8px;
}
.ups-badge{
  max-width:48%;
  overflow:hidden;
  text-overflow:ellipsis;
  white-space:nowrap;
  color:#8fa9c8;
  font-size:10px;
}
.ups-meter{
  height:5px;
  margin:7px 0 6px;
  border-radius:999px;
  overflow:hidden;
  background:#223044;
}
.ups-meter>span{
  display:block;
  width:0;
  height:100%;
  border-radius:inherit;
  background:#37d996;
  transition:width .3s ease,background .2s ease;
}
.ups-meta{
  white-space:nowrap;
  overflow:hidden;
  text-overflow:ellipsis;
  font-size:10px;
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

    # Hilfsfunktionen vor current().
    current_anchor = "async function current(){\n"

    if current_anchor not in html:
        raise SystemExit(
            "FEHLER: current()-Funktion wurde nicht gefunden."
        )

    ups_js = r'''
function upsSourceText(value){
  return ({
    mains:'Netz',
    battery:'Akku',
    bypass:'Bypass',
    none:'Aus',
    other:'Andere',
    unknown:'Unbekannt'
  })[String(value||'').toLowerCase()]||'Unbekannt';
}

function upsBatteryText(value){
  return ({
    normal:'normal',
    low:'niedrig',
    depleted:'leer',
    unknown:'unbekannt'
  })[String(value||'').toLowerCase()]||String(value||'unbekannt');
}

function upsPollTime(value){
  if(!value)return null;

  const dt=new Date(value);

  if(Number.isNaN(dt.getTime())){
    return null;
  }

  return dt.toLocaleTimeString(
    'de-DE',
    {
      hour:'2-digit',
      minute:'2-digit',
      second:'2-digit'
    }
  );
}

function upsModelText(u){
  const mfr=String(u.manufacturer||'').trim();
  const model=String(u.model||'').trim();

  if(model&&mfr&&model.toLowerCase().startsWith(mfr.toLowerCase())){
    return model;
  }

  return [mfr,model].filter(Boolean).join(' ');
}

function renderUps(u){
  const card=$('upsCard');
  const value=$('upsValue');
  const sub=$('upsSub');
  const meta=$('upsMeta');
  const badge=$('upsBadge');
  const meter=$('upsMeter');

  card.classList.remove(
    'ups-ok',
    'ups-warning',
    'ups-danger',
    'ups-offline'
  );

  const sourceUrl=String(
    u?.source_url||'http://192.168.178.111/api/status'
  );

  try{
    badge.textContent=
      u?.name
      ||u?.display_name
      ||new URL(sourceUrl).hostname
      ||'NAS';
  }catch{
    badge.textContent=u?.name||u?.display_name||'NAS';
  }

  if(!u||!u.ok){
    value.textContent='nicht erreichbar';
    sub.textContent='PVE-UPS Statusabfrage fehlgeschlagen';
    meta.textContent=u?.error||sourceUrl;
    meter.style.width='0%';
    card.classList.add('ups-offline');
    return;
  }

  const charge=
    u.battery_charge_pct==null
      ? null
      : Number(u.battery_charge_pct);

  const runtime=
    u.runtime_remaining_min==null
      ? null
      : Number(u.runtime_remaining_min);

  const load=
    u.load_pct==null
      ? null
      : Number(u.load_pct);

  const source=upsSourceText(u.power_source);
  const battery=upsBatteryText(u.battery_status);

  const valueParts=[
    Number.isFinite(charge)
      ? `${Math.round(charge)} %`
      : null,
    Number.isFinite(runtime)
      ? `${Math.round(runtime)} min`
      : null
  ].filter(Boolean);

  value.textContent=
    valueParts.length
      ? valueParts.join(' · ')
      : source;

  const stateParts=[
    `Quelle ${source}`,
    u.type
      ? String(u.type).toUpperCase()
      : null,
    Number.isFinite(load)
      ? `Last ${n(load,0)} %`
      : null,
    u.battery_status
      ? `Akku ${battery}`
      : null
  ].filter(Boolean);

  sub.textContent=
    stateParts.join(' · ')
    ||'USV-Status verfügbar';

  if(Number.isFinite(charge)){
    const bounded=Math.max(0,Math.min(100,charge));
    meter.style.width=`${bounded}%`;

    meter.style.background=
      bounded<=20
        ? '#ff6573'
        : bounded<=40
          ? '#e1ad42'
          : '#37d996';
  }else{
    meter.style.width='0%';
  }

  const model=upsModelText(u);
  const poll=upsPollTime(u.last_poll);

  meta.textContent=[
    model||null,
    poll
      ? `Abfrage ${poll}`
      : null,
    u.stale
      ? 'zwischengespeichert'
      : null,
    u.dry_run===true
      ? 'TESTMODUS'
      : null
  ].filter(Boolean).join(' · ')
  ||sourceUrl;

  if(
    !u.reachable
  ){
    card.classList.add('ups-offline');
  }else if(
    u.alarm
    ||u.triggered
    ||String(u.battery_status||'').toLowerCase()==='low'
    ||String(u.battery_status||'').toLowerCase()==='depleted'
    ||String(u.power_source||'').toLowerCase()==='battery'
  ){
    card.classList.add('ups-danger');
  }else if(
    String(u.power_source||'').toLowerCase()==='bypass'
    ||u.stale
  ){
    card.classList.add('ups-warning');
  }else{
    card.classList.add('ups-ok');
  }
}

'''

    html = html.replace(
        current_anchor,
        ups_js + current_anchor,
        1,
    )

    # CPU-Zeile: Mainboard-Temperatur mit anzeigen, nicht verfügbare Werte ausblenden.
    old_cpu = '''    $('cpu').textContent=pct(d.cpu_percent);
    $('cpuSub').textContent=
      `${temp(d.cpu_temp)} · ${d.cpu_freq==null?'–':Math.round(d.cpu_freq)+' MHz'} · Vcore ${d.vcore==null?'–':n(d.vcore,3)+' V'}`;

    const boardTemps=[
      d.board_temp!=null?'MB '+temp(d.board_temp):null,
      d.vrm_temp!=null?'VRM '+temp(d.vrm_temp):null,
      d.chipset_temp!=null?'PCH '+temp(d.chipset_temp):null
    ].filter(Boolean);
    $('board').textContent=d.board_temp!=null?temp(d.board_temp):'Sensor n/v';

    const boardDetails=[
      d.vrm_temp!=null?'VRM '+temp(d.vrm_temp):null,
      d.chipset_temp!=null?'PCH '+temp(d.chipset_temp):null
    ].filter(Boolean);

    $('boardSub').textContent=d.board_temp!=null
      ? ('Mainboard / ACPI'+(boardDetails.length?' · '+boardDetails.join(' · '):''))
      : 'Mainboard stellt keine weiteren Sensoren bereit';
'''

    new_cpu = '''    $('cpu').textContent=pct(d.cpu_percent);

    const cpuDetails=[
      d.cpu_temp!=null
        ? `CPU ${temp(d.cpu_temp)}`
        : null,
      d.board_temp!=null
        ? `Board ${temp(d.board_temp)}`
        : null,
      d.cpu_freq!=null
        ? `${Math.round(d.cpu_freq)} MHz`
        : null,
      d.vcore!=null
        ? `Vcore ${n(d.vcore,3)} V`
        : null,
      d.vrm_temp!=null
        ? `VRM ${temp(d.vrm_temp)}`
        : null,
      d.chipset_temp!=null
        ? `PCH ${temp(d.chipset_temp)}`
        : null
    ].filter(Boolean);

    $('cpuSub').textContent=
      cpuDetails.join(' · ')
      ||'Keine Zusatzsensoren verfügbar';

    try{
      renderUps(
        await getJSON('/api/ups')
      );
    }catch(e){
      renderUps({
        ok:false,
        error:e.message
      });
    }
'''

    if old_cpu not in html:
        raise SystemExit(
            "FEHLER: CPU/Mainboard-JavaScriptblock wurde nicht gefunden."
        )

    html = html.replace(
        old_cpu,
        new_cpu,
        1,
    )

    # Speicher/Lüfter: fehlende Sensoren nicht mehr als "–" darstellen.
    old_disk = '''    $('disk').textContent=pct(d.root_percent);
    $('diskSub').textContent=
      `${bytes(d.root_used)} / ${bytes(d.root_total)} · SSD ${temp(d.drive_temp)} · CPU-Fan ${rpm(d.cpu_fan_rpm)}`;
'''

    new_disk = '''    $('disk').textContent=pct(d.root_percent);

    const diskDetails=[
      `${bytes(d.root_used)} / ${bytes(d.root_total)}`,
      d.drive_temp!=null
        ? `SSD ${temp(d.drive_temp)}`
        : null,
      d.cpu_fan_rpm!=null
        ? `CPU-Fan ${rpm(d.cpu_fan_rpm)}`
        : null,
      d.system_fan_rpm!=null
        &&d.system_fan_rpm!==d.cpu_fan_rpm
        ? `System-Fan ${rpm(d.system_fan_rpm)}`
        : null
    ].filter(Boolean);

    $('diskSub').textContent=diskDetails.join(' · ');
'''

    if old_disk not in html:
        raise SystemExit(
            "FEHLER: Speicher/Lüfter-JavaScriptblock wurde nicht gefunden."
        )

    html = html.replace(
        old_disk,
        new_disk,
        1,
    )

    # Leistungsaufnahme: nur Werte zeigen, die wirklich messbar sind.
    old_power = '''    const bp=bestPower(d);
    $('power').textContent=bp[0];
    $('powerSub').textContent=
      `${bp[1]} · Package ${watts(d.cpu_power_w)} · Cores ${watts(d.cpu_core_power_w)} · DRAM ${watts(d.dram_power_w)} · GPU ${watts(d.gpu_power_w)} · System ${watts(d.system_power_w)}`;
'''

    new_power = '''    const bp=bestPower(d);
    $('power').textContent=bp[0];

    const powerDetails=[
      bp[1],
      d.cpu_power_w!=null
        ? `Package ${watts(d.cpu_power_w)}`
        : null,
      d.cpu_core_power_w!=null
        ? `Cores ${watts(d.cpu_core_power_w)}`
        : null,
      d.uncore_power_w!=null
        ? `Uncore ${watts(d.uncore_power_w)}`
        : null,
      d.dram_power_w!=null
        ? `DRAM ${watts(d.dram_power_w)}`
        : null,
      d.gpu_power_w!=null
        ? `GPU ${watts(d.gpu_power_w)}`
        : null,
      d.system_power_w!=null
        ? `System ${watts(d.system_power_w)}`
        : null
    ].filter(Boolean);

    $('powerSub').textContent=powerDetails.join(' · ');
'''

    if old_power not in html:
        raise SystemExit(
            "FEHLER: Leistungsaufnahme-JavaScriptblock wurde nicht gefunden."
        )

    html = html.replace(
        old_power,
        new_power,
        1,
    )

required = [
    MARKER,
    'id="upsCard"',
    'id="upsValue"',
    'id="upsMeter"',
    "renderUps",
    "await getJSON('/api/ups')",
    "`Board ${temp(d.board_temp)}`",
]

for needle in required:
    if needle not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Prüfung fehlgeschlagen: {needle}"
        )

temp = path.with_suffix(".html.ups-card")
temp.write_text(html, encoding="utf-8")
temp.replace(path)

print("[OK] Mainboard-Karte durch USV/NAS ersetzt.")
print("[OK] Mainboard-Temperatur in CPU-Zeile verschoben.")
print("[OK] Nicht messbare Hardwarewerte werden ausgeblendet.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== 5. SYNTAX PRÜFEN ====="

python3 -m py_compile "$APP"
echo "[OK] app.py"

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-dashboard-ups-card.js <<'PY'
from pathlib import Path
import re
import sys

html = Path(sys.argv[1]).read_text(encoding="utf-8")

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

    node --check /tmp/pve-dashboard-ups-card.js
    rm -f /tmp/pve-dashboard-ups-card.js
    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht installiert; JavaScript-Prüfung übersprungen."
fi

echo
echo "===== 6. DIENSTE NEU STARTEN ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 4

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

echo "[OK] pve-sensor-web.service"
echo "[OK] nginx"

echo
echo "===== 7. DASHBOARD-APIS TESTEN ====="

CURRENT="$(
    curl -m 5 -fsS \
        http://127.0.0.1:9105/api/current
)"

[[ -n "$CURRENT" ]]

echo "[OK] /api/current"

UPS="$(
    curl -m 8 -fsS \
        http://127.0.0.1:9105/api/ups
)"

[[ -n "$UPS" ]]

echo "[OK] /api/ups"

echo
echo "USV-Dashboardantwort:"
printf '%s' "$UPS" |
    python3 -m json.tool 2>/dev/null || echo "$UPS"

trap - ERR

echo
echo "============================================================"
echo " TEST-UPDATE ERFOLGREICH"
echo "============================================================"
echo
echo "Browser:"
echo "  STRG + F5"
echo
echo "USV-Quelle:"
echo "  $UPS_STATUS_URL"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
