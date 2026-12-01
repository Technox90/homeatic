#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-usv-ui-fix-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-usv-ui-fix-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-usv-ui-fix-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-usv-ui-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

grep -Fq 'id="upsCard"' "$INDEX" || {
    echo "FEHLER: USV-Karte ist nicht installiert."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - USV UI FIX V3"
echo "============================================================"
echo
echo "Korrekturen:"
echo "  - USV-Reiter zuverlässig anklickbar"
echo "  - USV-Karte normaler Standardrahmen"
echo "  - USV Netz/Batterie neben LIVE"
echo "  - Statuszeile gekürzt"
echo "  - APC-Modellbezeichnung gekürzt"
echo "  - Abfragezeit nur HH:MM Uhr"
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

MARKER = "PVE_UPS_UI_FIX_V3"

if MARKER not in html:
    css = r'''
/* PVE_UPS_UI_FIX_V3 */

/* USV-Karte exakt wie alle normalen Cards.
   Keine Statusfarbe darf Rahmen oder Schatten verändern. */
#upsCard.card,
#upsCard.card.ups-ok,
#upsCard.card.ups-warning,
#upsCard.card.ups-danger,
#upsCard.card.ups-offline{
  background:linear-gradient(155deg,#121d2d,#0e1724)!important;
  border:1px solid var(--line)!important;
  box-shadow:none!important;
  outline:none!important;
}

/* USV-Status direkt neben LIVE */
.upsTopState{
  padding:9px 13px;
  border:1px solid var(--line);
  border-radius:12px;
  background:#0e1724;
  font-size:13px;
  font-weight:700;
  white-space:nowrap;
}
.upsTopDot{
  width:9px;
  height:9px;
  border-radius:50%;
  display:inline-block;
  margin-right:7px;
  vertical-align:-1px;
  background:#6f8198;
  box-shadow:none;
}
.upsTopState.mains .upsTopDot{
  background:#35d39a;
}
.upsTopState.battery .upsTopDot{
  background:#e1ad42;
}
.upsTopState.bypass .upsTopDot{
  background:#e1ad42;
}
.upsTopState.offline .upsTopDot{
  background:#6f8198;
}

/* Entsperr-Dialog immer über dem Settings-Hub. */
#settingsUnlockModal{
  z-index:10050!important;
}
'''

    if "</style>" not in html:
        raise SystemExit("FEHLER: </style> nicht gefunden.")

    html = html.replace(
        "</style>",
        css + "\n</style>",
        1,
    )

    js = r'''
/* PVE_UPS_UI_FIX_V3 */

function ensureUpsTopState(){
  let state=$('upsTopState');

  if(state){
    return state;
  }

  const live=$('state')?.closest('.live');

  if(!live){
    return null;
  }

  state=document.createElement('div');
  state.id='upsTopState';
  state.className='upsTopState offline';
  state.innerHTML=
    '<span class="upsTopDot"></span>'
    +'<span id="upsTopStateText">USV …</span>';

  live.insertAdjacentElement(
    'afterend',
    state
  );

  return state;
}

function setUpsTopState(data){
  const state=ensureUpsTopState();

  if(!state){
    return;
  }

  const text=$('upsTopStateText');

  state.classList.remove(
    'mains',
    'battery',
    'bypass',
    'offline'
  );

  if(!data||!data.ok||!data.reachable){
    state.classList.add('offline');
    text.textContent='USV Offline';
    return;
  }

  const source=String(
    data.power_source||''
  ).toLowerCase();

  if(source==='mains'){
    state.classList.add('mains');
    text.textContent='USV Netz';
  }else if(source==='battery'){
    state.classList.add('battery');
    text.textContent='USV Batterie';
  }else if(source==='bypass'){
    state.classList.add('bypass');
    text.textContent='USV Bypass';
  }else{
    state.classList.add('offline');
    text.textContent='USV Status';
  }
}

/* Gewünschte kurze Bezeichnungen. */
upsSourceText=function(value){
  return ({
    mains:'Netz',
    battery:'Batterie',
    bypass:'Bypass',
    none:'Aus',
    other:'Andere',
    unknown:'Unbekannt'
  })[String(value||'').toLowerCase()]
  ||'Unbekannt';
};

upsPollTime=function(value){
  if(!value){
    return null;
  }

  const dt=new Date(value);

  if(Number.isNaN(dt.getTime())){
    return null;
  }

  return dt.toLocaleTimeString(
    'de-DE',
    {
      hour:'2-digit',
      minute:'2-digit'
    }
  );
};

upsModelText=function(u){
  let mfr=String(
    u?.manufacturer||''
  ).trim();

  let model=String(
    u?.model||''
  ).trim();

  const combined=
    `${mfr} ${model}`.toLowerCase();

  const isApc=
    /american power conversion|\bapc\b/.test(
      combined
    );

  if(isApc){
    mfr='APC';

    model=model
      .replace(
        /^American Power Conversion\s*/i,
        ''
      )
      .replace(
        /^APC\s*/i,
        ''
      )
      .replace(
        /^Back-UPS\s*/i,
        ''
      )
      .trim();

    return [
      'APC',
      model
    ].filter(Boolean).join(' ');
  }

  if(
    model
    &&mfr
    &&model.toLowerCase().startsWith(
      mfr.toLowerCase()
    )
  ){
    return model;
  }

  return [
    mfr,
    model
  ].filter(Boolean).join(' ');
};

/*
 * Renderfunktion vollständig überschreiben:
 * - keine "Quelle " Vorsilbe
 * - kurzer APC-Name
 * - HH:MM Uhr
 * - Topbar-USV-Status
 */
renderUps=function(u){
  const card=$('upsCard');
  const value=$('upsValue');
  const sub=$('upsSub');
  const meta=$('upsMeta');
  const badge=$('upsBadge');
  const meter=$('upsMeter');

  setUpsTopState(u);

  if(!card||!value||!sub||!meta||!badge||!meter){
    return;
  }

  card.classList.remove(
    'ups-ok',
    'ups-warning',
    'ups-danger',
    'ups-offline'
  );

  const sourceUrl=String(
    u?.source_url
    ||'http://192.168.178.111/api/status'
  );

  try{
    badge.textContent=
      u?.name
      ||u?.display_name
      ||new URL(sourceUrl).hostname
      ||'NAS';
  }catch{
    badge.textContent=
      u?.name
      ||u?.display_name
      ||'NAS';
  }

  if(!u||!u.ok){
    value.textContent='nicht erreichbar';
    sub.textContent='USV-Status nicht verfügbar';
    meta.textContent=
      u?.error
      ||sourceUrl;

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

  const source=upsSourceText(
    u.power_source
  );

  const battery=upsBatteryText(
    u.battery_status
  );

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
    source!=='Unbekannt'
      ? source
      : null,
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
    const bounded=Math.max(
      0,
      Math.min(100,charge)
    );

    meter.style.width=
      `${bounded}%`;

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
  const poll=upsPollTime(
    u.last_poll
  );

  meta.textContent=[
    model||null,
    poll
      ? `Abfrage ${poll} Uhr`
      : null,
    u.stale
      ? 'zwischengespeichert'
      : null,
    u.dry_run===true
      ? 'TESTMODUS'
      : null
  ].filter(Boolean).join(' · ')
  ||sourceUrl;

  /*
   * Klassen bleiben für eventuelle spätere Statuslogik bestehen,
   * beeinflussen wegen CSS oben aber NICHT den Kartenrahmen.
   */
  if(!u.reachable){
    card.classList.add('ups-offline');
  }else if(
    u.alarm
    ||u.triggered
    ||String(
      u.battery_status||''
    ).toLowerCase()==='low'
    ||String(
      u.battery_status||''
    ).toLowerCase()==='depleted'
    ||String(
      u.power_source||''
    ).toLowerCase()==='battery'
  ){
    card.classList.add('ups-danger');
  }else if(
    String(
      u.power_source||''
    ).toLowerCase()==='bypass'
    ||u.stale
  ){
    card.classList.add('ups-warning');
  }else{
    card.classList.add('ups-ok');
  }
};

/*
 * USV-Tab robust machen.
 * Ältere Kategorien-/Settings-Patches dürfen ihn nicht mehr auf
 * "Webseitenverwaltung" zurückbiegen.
 */
const upsUiFixPreviousSwitch=
  typeof switchUnifiedSettingsTab==='function'
    ? switchUnifiedSettingsTab
    : null;

async function forceUpsSettingsTab(){
  if(
    typeof settingsSessionCode!=='undefined'
    &&!settingsSessionCode
  ){
    /*
     * Falls ein alter Event-Handler den Settings-Hub bereits geöffnet hat,
     * diesen ausblenden, damit der Unlock-Dialog garantiert sichtbar ist.
     */
    $('settingsHubModal')?.classList.remove(
      'show'
    );

    if(
      typeof requestSettingsUnlock==='function'
    ){
      requestSettingsUnlock('ups');
      return;
    }
  }

  /*
   * Sofort sichtbar umschalten. Erst danach Daten laden.
   * Damit bleibt der Klick auch bei einem API-Fehler sichtbar wirksam.
   */
  if(
    typeof setUnifiedSettingsTab==='function'
  ){
    setUnifiedSettingsTab('ups');
  }else{
    [
      'settingsHubPanelLinks',
      'settingsHubPanelCategories',
      'settingsHubPanelDashboard'
    ].forEach(id=>{
      $(id)?.classList.remove(
        'active'
      );
    });

    $('settingsHubPanelUps')?.classList.add(
      'active'
    );
  }

  try{
    if(
      typeof loadUpsSettings==='function'
    ){
      await loadUpsSettings();
    }
  }catch(e){
    const msg=$('upsSettingsMsg');

    if(msg){
      msg.textContent=e.message;
      msg.className='msg err';
    }
  }
}

switchUnifiedSettingsTab=async function(tab){
  if(tab==='ups'){
    return await forceUpsSettingsTab();
  }

  if(upsUiFixPreviousSwitch){
    return await upsUiFixPreviousSwitch(
      tab
    );
  }
};

function installUpsTabClickFix(){
  const tab=$('settingsHubTabUps');

  if(!tab||tab.dataset.upsUiFix==='1'){
    return;
  }

  tab.dataset.upsUiFix='1';

  /* Inline-Handler entfernen und selbst zuverlässig übernehmen. */
  tab.removeAttribute('onclick');

  tab.addEventListener(
    'click',
    async event=>{
      event.preventDefault();
      event.stopPropagation();

      await forceUpsSettingsTab();
    },
    true
  );
}

setTimeout(()=>{
  ensureUpsTopState();
  installUpsTabClickFix();
},0);

'''

    init = re.search(
        r'\(async\(\)=>\{',
        html,
    )

    if not init:
        raise SystemExit(
            "FEHLER: JavaScript-Hauptinitialisierung nicht gefunden."
        )

    html = (
        html[:init.start()]
        + js
        + "\n"
        + html[init.start():]
    )

required = [
    MARKER,
    "#upsCard.card.ups-ok",
    "USV Netz",
    "USV Batterie",
    "forceUpsSettingsTab",
    "installUpsTabClickFix",
    "Abfrage ${poll} Uhr",
    "Last ${n(load,0)} %",
    "replace(\n        /^Back-UPS",
]

for needle in required:
    if needle not in html:
        raise SystemExit(
            f"FEHLER: Prüfung fehlgeschlagen: {needle}"
        )

temp = path.with_suffix(
    ".html.ups-ui-v3"
)

temp.write_text(
    html,
    encoding="utf-8",
)

temp.replace(path)

print("[OK] USV-Reiter repariert.")
print("[OK] Kartenrahmen auf Standardrahmen erzwungen.")
print("[OK] USV Netz/Batterie neben LIVE eingebaut.")
print("[OK] Status- und Modelltexte gekürzt.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== SYNTAX ====="

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-ups-ui-v3.js <<'PY'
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

    node --check /tmp/pve-ups-ui-v3.js
    rm -f /tmp/pve-ups-ui-v3.js
    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht vorhanden; JS-Prüfung übersprungen."
fi

echo
echo "===== DIENSTE ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 3

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

curl -m 8 -fsS \
    http://127.0.0.1:9105/api/ups \
    >/dev/null

echo "[OK] Dashboard + USV API"

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Browser:"
echo "  STRG + F5"
echo
echo "Erwartet:"
echo "  LIVE | USV Netz"
echo "  oder"
echo "  LIVE | USV Batterie"
echo
echo "USV-Karte:"
echo "  Netz · NUT · Last 16 % · Akku normal"
echo "  APC RS 900G · Abfrage 22:23 Uhr"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
