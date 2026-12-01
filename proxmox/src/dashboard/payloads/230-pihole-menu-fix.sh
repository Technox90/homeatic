#!/usr/bin/env bash
set -Eeuo pipefail

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-pihole-menu-v80-$(date +%Y%m%d-%H%M%S)"
STAMP="$(date +%d-%m-%H-%M)"
LOG="/home/diagnose/diagnose-dashboard-pihole-menu-v80-${STAMP}.txt"

if [[ -e "$LOG" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-pihole-menu-v80-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOG="/home/diagnose/diagnose-dashboard-pihole-menu-v80-${STAMP}-${N}.txt"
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

grep -Fq 'id="settingsHubTabPihole"' "$INDEX" || {
    echo "FEHLER: Pi-hole Reiter V78 fehlt."
    exit 1
}

grep -Fq 'id="settingsHubPanelPihole"' "$INDEX" || {
    echo "FEHLER: Pi-hole Panel V78 fehlt."
    exit 1
}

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

MARKER = "PVE_PIHOLE_MENU_ISOLATION_V80"

if MARKER not in html:
    css = r'''
/* PVE_PIHOLE_MENU_ISOLATION_V80 */
#settingsHubModal .settingsHubPanel{
  display:none !important;
}
#settingsHubModal .settingsHubPanel.active{
  display:block !important;
}
#settingsHubPanelPihole{
  width:100%;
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
/* PVE_PIHOLE_MENU_ISOLATION_V80 */

function normalizePiholeSettingsPanelV80(){
  const modal=$('settingsHubModal');
  const pihole=$('settingsHubPanelPihole');
  const layout=$('settingsHubPanelLayout');
  const dashboard=$('settingsHubPanelDashboard');

  if(!modal||!pihole){
    return false;
  }

  const dialog=modal.querySelector(
    '.settingsHubDialog'
  );

  if(!dialog){
    return false;
  }

  if(pihole.parentElement!==dialog){
    if(layout && layout.parentElement===dialog){
      dialog.insertBefore(
        pihole,
        layout
      );
    }else if(
      dashboard
      && dashboard.parentElement===dialog
    ){
      dialog.insertBefore(
        pihole,
        dashboard
      );
    }else{
      dialog.appendChild(
        pihole
      );
    }
  }

  return true;
}

function setExclusiveSettingsTabV80(wanted){
  normalizePiholeSettingsPanelV80();

  const tabs={
    links:'settingsHubTabLinks',
    categories:'settingsHubTabCategories',
    ups:'settingsHubTabUps',
    pihole:'settingsHubTabPihole',
    layout:'settingsHubTabLayout',
    dashboard:'settingsHubTabDashboard'
  };

  const panels={
    links:'settingsHubPanelLinks',
    categories:'settingsHubPanelCategories',
    ups:'settingsHubPanelUps',
    pihole:'settingsHubPanelPihole',
    layout:'settingsHubPanelLayout',
    dashboard:'settingsHubPanelDashboard'
  };

  Object.entries(tabs).forEach(([name,id])=>{
    const el=$(id);
    if(!el)return;

    const active=name===wanted;
    el.classList.toggle('active',active);
    el.setAttribute('aria-selected',String(active));
  });

  Object.entries(panels).forEach(([name,id])=>{
    const el=$(id);
    if(!el)return;

    const active=name===wanted;
    el.classList.toggle('active',active);
    el.style.display=active ? 'block' : 'none';
  });
}

const piholeMenuLegacySwitchV80=
  typeof switchUnifiedSettingsTab==='function'
    ? switchUnifiedSettingsTab
    : null;

switchUnifiedSettingsTab=async function(tab){
  if(tab==='pihole'){
    if(!settingsSessionCode){
      return requestSettingsUnlock('links');
    }

    setExclusiveSettingsTabV80('pihole');

    if(typeof loadPiholeSettingsV78==='function'){
      await loadPiholeSettingsV78();
    }

    return;
  }

  normalizePiholeSettingsPanelV80();

  const piholeTab=$('settingsHubTabPihole');
  const piholePanel=$('settingsHubPanelPihole');

  if(piholeTab){
    piholeTab.classList.remove('active');
    piholeTab.setAttribute('aria-selected','false');
  }

  if(piholePanel){
    piholePanel.classList.remove('active');
    piholePanel.style.display='none';
  }

  if(piholeMenuLegacySwitchV80){
    const result=await piholeMenuLegacySwitchV80(tab);

    if(
      ['links','categories','ups','layout','dashboard'].includes(tab)
    ){
      setExclusiveSettingsTabV80(tab);
    }

    return result;
  }
};

setTimeout(()=>{
  normalizePiholeSettingsPanelV80();

  if(
    !$('settingsHubTabPihole')?.classList.contains('active')
  ){
    const panel=$('settingsHubPanelPihole');

    if(panel){
      panel.classList.remove('active');
      panel.style.display='none';
    }
  }
},0);
'''

    script_end = html.rfind("</script>")

    if script_end < 0:
        raise SystemExit("FEHLER: </script> fehlt.")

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
    "normalizePiholeSettingsPanelV80",
    "setExclusiveSettingsTabV80",
    "piholeMenuLegacySwitchV80",
):
    if marker not in html:
        raise SystemExit(
            f"FEHLER: Marker fehlt: {marker}"
        )

print("[OK] Pi-hole Menü-Isolation V80 eingebaut.")
PY

chown root:root "$INDEX"
chmod 644 "$INDEX"

grep -Fq "PVE_PIHOLE_MENU_ISOLATION_V80" "$INDEX"
grep -Fq "normalizePiholeSettingsPanelV80" "$INDEX"
grep -Fq "setExclusiveSettingsTabV80" "$INDEX"

systemctl restart pve-sensor-web.service
nginx -t
systemctl reload nginx

trap - ERR

echo
echo "============================================================"
echo " PI-HOLE MENÜ-TRENNUNG V80 FERTIG"
echo "============================================================"
echo
echo "Der Pi-hole-Reiter ist jetzt ein eigenständiger Settings-Bereich."
echo "Webseitenverwaltung und Pi-hole können nicht mehr gleichzeitig sichtbar sein."
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOG"
