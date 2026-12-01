#!/usr/bin/env bash
set -Eeuo pipefail

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-settings-panels-v81-$(date +%Y%m%d-%H%M%S)"
STAMP="$(date +%d-%m-%H-%M)"
LOG="/home/diagnose/diagnose-dashboard-settings-panels-v81-${STAMP}.txt"

if [[ -e "$LOG" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-settings-panels-v81-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOG="/home/diagnose/diagnose-dashboard-settings-panels-v81-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOG") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

for id in \
    settingsHubPanelLinks \
    settingsHubPanelCategories \
    settingsHubPanelUps \
    settingsHubPanelPihole \
    settingsHubPanelLayout \
    settingsHubPanelDashboard
do
    grep -Fq "id=\"$id\"" "$INDEX" || {
        echo "FEHLER: $id fehlt."
        exit 1
    }
done

mkdir -p "$BACKUP"
cp -a "$INDEX" "$BACKUP/index.html"

rollback() {
    echo
    echo "AUTOMATISCHES ROLLBACK"
    cp -a "$BACKUP/index.html" "$INDEX"
    chown root:root "$INDEX"
    chmod 644 "$INDEX"
    systemctl restart pve-sensor-web.service 2>/dev/null || true
    nginx -t >/dev/null 2>&1 && systemctl reload nginx 2>/dev/null || true
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

python3 - "$INDEX" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_SETTINGS_PANELS_HOST_V81"

if MARKER not in html:
    css = r'''
/* PVE_SETTINGS_PANELS_HOST_V81 */
#settingsHubPanelsHostV81{
  width:100%;
}
#settingsHubPanelsHostV81 > .settingsHubPanel{
  display:none !important;
  width:100%;
}
#settingsHubPanelsHostV81 > .settingsHubPanel.active{
  display:block !important;
}
'''

    if "</style>" not in html:
        raise SystemExit("FEHLER: </style> fehlt.")

    html = html.replace(
        "</style>",
        css + "\n</style>",
        1,
    )

    js = r'''
/* PVE_SETTINGS_PANELS_HOST_V81 */

const SETTINGS_TABS_V81=[
  'links',
  'categories',
  'ups',
  'pihole',
  'layout',
  'dashboard'
];

const SETTINGS_TAB_IDS_V81={
  links:'settingsHubTabLinks',
  categories:'settingsHubTabCategories',
  ups:'settingsHubTabUps',
  pihole:'settingsHubTabPihole',
  layout:'settingsHubTabLayout',
  dashboard:'settingsHubTabDashboard'
};

const SETTINGS_PANEL_IDS_V81={
  links:'settingsHubPanelLinks',
  categories:'settingsHubPanelCategories',
  ups:'settingsHubPanelUps',
  pihole:'settingsHubPanelPihole',
  layout:'settingsHubPanelLayout',
  dashboard:'settingsHubPanelDashboard'
};

function ensureSettingsPanelsHostV81(){
  const modal=$('settingsHubModal');

  if(!modal){
    return null;
  }

  const dialog=modal.querySelector(
    '.settingsHubDialog'
  );

  const tabs=dialog?.querySelector(
    '.settingsHubTabs'
  );

  if(!dialog||!tabs){
    return null;
  }

  let host=$(
    'settingsHubPanelsHostV81'
  );

  if(!host){
    host=document.createElement(
      'div'
    );

    host.id=
      'settingsHubPanelsHostV81';

    host.setAttribute(
      'data-v81',
      'settings-panels-host'
    );

    tabs.insertAdjacentElement(
      'afterend',
      host
    );
  }

  /*
   * Entscheidend: ALLE Settings-Panels werden aus eventuell
   * verschachtelten Alt-Strukturen herausgenommen und in einer
   * festen Reihenfolge als direkte Geschwister in den Host gelegt.
   * appendChild verschiebt bestehende DOM-Knoten samt Inhalt und
   * Event-Handlern, es wird nichts dupliziert.
   */
  SETTINGS_TABS_V81.forEach(
    name=>{
      const panel=$(
        SETTINGS_PANEL_IDS_V81[name]
      );

      if(
        panel
        && panel.parentElement!==host
      ){
        host.appendChild(
          panel
        );
      }
    }
  );

  return host;
}

function activateSettingsPanelV81(
  wanted
){
  if(
    !SETTINGS_TABS_V81.includes(
      wanted
    )
  ){
    wanted='links';
  }

  ensureSettingsPanelsHostV81();

  SETTINGS_TABS_V81.forEach(
    name=>{
      const active=
        name===wanted;

      const tab=$(
        SETTINGS_TAB_IDS_V81[name]
      );

      const panel=$(
        SETTINGS_PANEL_IDS_V81[name]
      );

      if(tab){
        tab.classList.toggle(
          'active',
          active
        );

        tab.setAttribute(
          'aria-selected',
          String(active)
        );
      }

      if(panel){
        panel.classList.toggle(
          'active',
          active
        );

        panel.style.display=
          active
            ? 'block'
            : 'none';
      }
    }
  );
}

const settingsSwitchBeforeV81=
  typeof switchUnifiedSettingsTab==='function'
    ? switchUnifiedSettingsTab
    : null;

switchUnifiedSettingsTab=async function(tab){
  const wanted=
    SETTINGS_TABS_V81.includes(tab)
      ? tab
      : 'links';

  if(
    !settingsSessionCode
    && typeof requestSettingsUnlock==='function'
  ){
    return requestSettingsUnlock(
      wanted
    );
  }

  /*
   * Zuerst Struktur korrigieren, dann alten Loader ausführen.
   * Alte Wrapper dürfen Daten laden, aber nicht mehr dauerhaft
   * mehrere Panels sichtbar lassen.
   */
  ensureSettingsPanelsHostV81();

  if(settingsSwitchBeforeV81){
    try{
      await settingsSwitchBeforeV81(
        wanted
      );
    }catch(e){
      console.error(
        'Settings Legacy-Tabfehler:',
        e
      );
    }
  }

  activateSettingsPanelV81(
    wanted
  );

  /*
   * Einige ältere Wrapper arbeiten asynchron weiter.
   * Ein zweiter exklusiver Schaltlauf im nächsten Event-Loop
   * verhindert, dass USV/Pi-hole/Layout danach wieder gemeinsam
   * eingeblendet werden.
   */
  setTimeout(
    ()=>activateSettingsPanelV81(
      wanted
    ),
    0
  );
};

const settingsOpenBeforeV81=
  typeof openUnifiedSettings==='function'
    ? openUnifiedSettings
    : null;

openUnifiedSettings=async function(tab='links'){
  const wanted=
    SETTINGS_TABS_V81.includes(tab)
      ? tab
      : 'links';

  ensureSettingsPanelsHostV81();

  if(settingsOpenBeforeV81){
    try{
      await settingsOpenBeforeV81(
        wanted
      );
    }catch(e){
      console.error(
        'Settings Legacy-Openfehler:',
        e
      );
    }
  }else{
    $('settingsHubModal')?.classList.add(
      'show'
    );
  }

  activateSettingsPanelV81(
    wanted
  );

  setTimeout(
    ()=>activateSettingsPanelV81(
      wanted
    ),
    0
  );
};

function settingsPanelsV81SelfCheck(){
  const host=
    ensureSettingsPanelsHostV81();

  if(!host){
    return false;
  }

  return SETTINGS_TABS_V81.every(
    name=>{
      const panel=$(
        SETTINGS_PANEL_IDS_V81[name]
      );

      return (
        panel
        && panel.parentElement===host
      );
    }
  );
}

setTimeout(
  ()=>{
    ensureSettingsPanelsHostV81();

    const activeTab=
      SETTINGS_TABS_V81.find(
        name=>
          $(
            SETTINGS_TAB_IDS_V81[name]
          )?.classList.contains(
            'active'
          )
      )
      ||'links';

    activateSettingsPanelV81(
      activeTab
    );
  },
  0
);
'''

    script_end = html.rfind(
        "</script>"
    )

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

for marker in (
    MARKER,
    "ensureSettingsPanelsHostV81",
    "activateSettingsPanelV81",
    "settingsPanelsV81SelfCheck",
):
    if marker not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Marker fehlt: {marker}"
        )

print("[OK] Settings Panel-Host V81 eingebaut.")
PY

chown root:root "$INDEX"
chmod 644 "$INDEX"

grep -Fq "PVE_SETTINGS_PANELS_HOST_V81" "$INDEX"
grep -Fq "ensureSettingsPanelsHostV81" "$INDEX"
grep -Fq "activateSettingsPanelV81" "$INDEX"

systemctl restart pve-sensor-web.service
nginx -t
systemctl reload nginx

trap - ERR

echo
echo "============================================================"
echo " SETTINGS-PANEL-HOST V81 FERTIG"
echo "============================================================"
echo
echo "Alle sechs Settings-Bereiche werden jetzt als echte"
echo "Geschwister-Panels in einem gemeinsamen Host geführt."
echo
echo "Reihenfolge:"
echo "  Webseitenverwaltung"
echo "  Kategorien"
echo "  USV"
echo "  Pi-hole"
echo "  Layout"
echo "  Dashboard"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOG"
