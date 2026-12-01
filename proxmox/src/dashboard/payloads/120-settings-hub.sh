#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-einstellungen-tabs-${STAMP}.txt"
if [[ -e "$LOGFILE" ]]; then
  N=2
  while [[ -e "/home/diagnose/diagnose-dashboard-einstellungen-tabs-${STAMP}-${N}.txt" ]]; do N=$((N+1)); done
  LOGFILE="/home/diagnose/diagnose-dashboard-einstellungen-tabs-${STAMP}-${N}.txt"
fi
exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo "FEHLER: Bitte als root ausführen."; exit 1; }

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-einstellungen-tabs-backup-$(date +%Y%m%d-%H%M%S)"
[[ -f "$INDEX" ]] || { echo "FEHLER: $INDEX fehlt."; exit 1; }

echo "============================================================"
echo " DASHBOARD - EINSTELLUNGEN MIT 2 REITERN"
echo "============================================================"
echo "Seitenmenü: ⚙ Einstellungen"
echo "Reiter: [ Linkverwaltung ] [ Dashboard ]"
echo "Standard: Linkverwaltung"
echo "Log: $LOGFILE"
echo

mkdir -p "$BACKUP"
cp -a "$INDEX" "$BACKUP/index.html"

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re, sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

# 1) Seitenmenü: genau ein Button
if 'id="dashboardSettingsHubButton"' not in text:
    link_btn = re.compile(
        r'<button\b(?=[^>]*class=["\'][^"\']*\bnavManage\b[^"\']*["\'])'
        r'(?=[^>]*onclick=["\']openLinkManager\(\)["\'])[^>]*>.*?</button>',
        re.S | re.I
    )
    settings_btn = re.compile(
        r'<button\b(?=[^>]*class=["\'][^"\']*\bnavManage\b[^"\']*["\'])'
        r'(?=[^>]*onclick=["\']openDashboardSettings\(\)["\'])[^>]*>.*?</button>',
        re.S | re.I
    )
    if not link_btn.search(text):
        raise SystemExit("FEHLER: Linkverwaltungs-Button nicht gefunden.")
    replacement = (
        '<button id="dashboardSettingsHubButton" class="navManage" '
        'onclick="openUnifiedSettings(\'links\')">⚙ Einstellungen</button>'
    )
    text = link_btn.sub(lambda _: replacement, text, count=1)
    text = settings_btn.sub("", text, count=1)
else:
    text = re.sub(
        r'<button\b(?=[^>]*class=["\'][^"\']*\bnavManage\b[^"\']*["\'])'
        r'(?=[^>]*onclick=["\']openDashboardSettings\(\)["\'])[^>]*>.*?</button>',
        "", text, count=1, flags=re.S | re.I
    )

# V128: Projekt-/Quellenverweis direkt unterhalb von "Einstellungen".
github_link = (
    '<a id="dashboardGithubLink" class="navGithub" '
    'href="https://github.com/Technox90/homeatic" '
    'target="_blank" rel="noopener noreferrer" '
    'aria-label="GitHub Repository Technox90 homeatic">'
    '<span class="navGithubIcon" aria-hidden="true">GH</span>'
    '<span class="navGithubText">'
    '<span class="navGithubName">GitHub</span>'
    '<span class="navGithubRepo">Technox90 / homeatic</span>'
    '</span>'
    '</a>'
)

settings_anchor = re.compile(
    r'(<button\b(?=[^>]*id=["\']dashboardSettingsHubButton["\'])[^>]*>.*?</button>)',
    re.S | re.I
)

if 'id="dashboardGithubLink"' not in text:
    if not settings_anchor.search(text):
        raise SystemExit("FEHLER: Einstellungen-Button für GitHub-Verweis nicht gefunden.")
    text = settings_anchor.sub(lambda m: m.group(1) + "\n  " + github_link, text, count=1)

github_css = r'''
/* PVE_DASHBOARD_GITHUB_LINK_V1 */
.navGithub{
  display:flex;align-items:center;gap:10px;
  margin-top:9px;padding:10px 11px;
  border-top:1px solid #26384f;
  border-radius:10px;
  color:var(--text);text-decoration:none;
  transition:background .15s ease,border-color .15s ease
}
.navGithub:hover{
  background:#121f31;
  border-color:#355174
}
.navGithubIcon{
  width:32px;height:32px;display:grid;place-items:center;
  flex:0 0 32px;border-radius:9px;
  background:#172437;border:1px solid #304966;
  color:#d8e7f8;font-size:10px;font-weight:850;letter-spacing:.05em
}
.navGithubText{display:flex;flex-direction:column;min-width:0}
.navGithubName{font-size:12px;font-weight:750}
.navGithubRepo{
  margin-top:2px;color:var(--muted);font-size:10px;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis
}
'''

if "/* PVE_DASHBOARD_GITHUB_LINK_V1 */" not in text:
    if "</style>" not in text:
        raise SystemExit("FEHLER: </style> für GitHub-CSS nicht gefunden.")
    text = text.replace("</style>", github_css + "\n</style>", 1)

visibility_css = r'''
/* PVE_SETTINGS_MENU_VISIBILITY_V133 */
/* V134: Footerblock aus Trenner + Einstellungen + GitHub unten halten. */
.sideNav{
  overflow-y:auto;
}
#navSettingsDivider{
  flex:0 0 auto;
  margin-top:auto !important;
}
#dashboardSettingsHubButton{
  margin-top:0 !important;
  flex:0 0 auto;
}
#dashboardGithubLink{
  flex:0 0 auto;
  margin-bottom:6px;
}
'''

if "/* PVE_SETTINGS_MENU_VISIBILITY_V133 */" not in text:
    if "</style>" not in text:
        raise SystemExit(
            "FEHLER: </style> für Settings-Sichtbarkeit nicht gefunden."
        )
    text = text.replace(
        "</style>",
        visibility_css + "\n</style>",
        1,
    )

# 2) Alte Dialogtitel umbenennen
text = re.sub(
    r'(<div class="modal" id="linksModal">.*?<h2>).*?(</h2>)',
    r'\1Linkverwaltung\2', text, count=1, flags=re.S
)
text = re.sub(
    r'(<div class="modal" id="settingsModal">.*?<h2>).*?(</h2>)',
    r'\1Dashboard\2', text, count=1, flags=re.S
)

# 3) CSS
css = r'''
/* PVE_SETTINGS_HUB_V1 */
.settingsHubDialog{width:min(980px,calc(100vw - 28px));max-width:980px}
.settingsHubHeader{display:flex;align-items:flex-start;justify-content:space-between;gap:16px;margin-bottom:14px}
.settingsHubHeader h2{margin:0 0 4px}
.settingsHubHeader p{margin:0;color:var(--muted);font-size:12px}
.settingsHubTabs{display:flex;gap:7px;margin-bottom:16px;padding-bottom:10px;border-bottom:1px solid var(--line)}
.settingsHubTab{min-height:40px;padding:8px 15px;border:1px solid #344a66;border-radius:9px;background:#0b1420;color:#aebed3;font-weight:750;cursor:pointer}
.settingsHubTab:hover{background:#132033;color:#eef5ff}
.settingsHubTab.active{border-color:#5d8fc9;background:#192b43;color:#eef5ff}
.settingsHubPanel{display:none}
.settingsHubPanel.active{display:block}
.settingsHubPanel>.dialog{width:100%;max-width:none;margin:0;padding:0;border:0;border-radius:0;background:transparent;box-shadow:none}
.settingsHubPanel>.dialog>h2{display:none}
.settingsHubPanel>.dialog>p:first-of-type{margin-top:0}
#linksModal.settingsHubSource,#settingsModal.settingsHubSource{display:none!important}
'''
if "/* PVE_SETTINGS_HUB_V1 */" not in text:
    if "</style>" not in text:
        raise SystemExit("FEHLER: </style> fehlt.")
    text = text.replace("</style>", css + "\n</style>", 1)

# 4) Gemeinsames Fenster
hub = r'''
<div class="modal" id="settingsHubModal">
  <div class="dialog settingsHubDialog">
    <div class="settingsHubHeader">
      <div>
        <h2>Einstellungen</h2>
        <p>Linkverwaltung und Dashboard zentral verwalten.</p>
      </div>
    </div>
    <div class="settingsHubTabs" role="tablist" aria-label="Einstellungen">
      <button id="settingsHubTabLinks" class="settingsHubTab active" type="button"
        role="tab" aria-selected="true"
        onclick="switchUnifiedSettingsTab('links')">Linkverwaltung</button>
      <button id="settingsHubTabDashboard" class="settingsHubTab" type="button"
        role="tab" aria-selected="false"
        onclick="switchUnifiedSettingsTab('dashboard')">Dashboard</button>
    </div>
    <div id="settingsHubPanelLinks" class="settingsHubPanel active" role="tabpanel"></div>
    <div id="settingsHubPanelDashboard" class="settingsHubPanel" role="tabpanel"></div>
  </div>
</div>
'''
if 'id="settingsHubModal"' not in text:
    anchor = '<div class="modal" id="modal">'
    if anchor not in text:
        raise SystemExit("FEHLER: Modal-Einfügepunkt fehlt.")
    text = text.replace(anchor, hub + "\n" + anchor, 1)

# 5) JS
js = r'''
/* PVE_SETTINGS_HUB_V1 */
let dashboardSettingsHubInitialized=false;

function initializeUnifiedSettings(){
  if(dashboardSettingsHubInitialized)return;
  const linksSource=$('linksModal');
  const dashboardSource=$('settingsModal');
  const linksPanel=$('settingsHubPanelLinks');
  const dashboardPanel=$('settingsHubPanelDashboard');
  if(!linksSource||!dashboardSource||!linksPanel||!dashboardPanel){
    console.error('Einstellungs-Hub: Quelldialoge fehlen.');
    return;
  }
  const linksDialog=linksSource.querySelector('.dialog');
  const dashboardDialog=dashboardSource.querySelector('.dialog');
  if(!linksDialog||!dashboardDialog){
    console.error('Einstellungs-Hub: Dialoginhalt fehlt.');
    return;
  }
  linksPanel.appendChild(linksDialog);
  dashboardPanel.appendChild(dashboardDialog);
  linksSource.classList.add('settingsHubSource');
  dashboardSource.classList.add('settingsHubSource');
  dashboardSettingsHubInitialized=true;
}

function setUnifiedSettingsTab(tab){
  const d=tab==='dashboard';
  $('settingsHubTabLinks').classList.toggle('active',!d);
  $('settingsHubTabDashboard').classList.toggle('active',d);
  $('settingsHubPanelLinks').classList.toggle('active',!d);
  $('settingsHubPanelDashboard').classList.toggle('active',d);
  $('settingsHubTabLinks').setAttribute('aria-selected',String(!d));
  $('settingsHubTabDashboard').setAttribute('aria-selected',String(d));
}

const dashboardLegacyOpenLinkManager=
  typeof openLinkManager==='function' ? openLinkManager : null;
const dashboardLegacyOpenSettings=
  typeof openDashboardSettings==='function' ? openDashboardSettings : null;

async function prepareUnifiedSettingsTab(tab){
  if(tab==='dashboard'){
    if(dashboardLegacyOpenSettings){
      await dashboardLegacyOpenSettings();
      if($('settingsModal'))$('settingsModal').classList.remove('show');
    }
  }else{
    if(dashboardLegacyOpenLinkManager){
      dashboardLegacyOpenLinkManager();
      if($('linksModal'))$('linksModal').classList.remove('show');
    }
  }
}

async function openUnifiedSettings(tab='links'){
  closeNav();
  initializeUnifiedSettings();
  const wanted=tab==='dashboard'?'dashboard':'links';
  await prepareUnifiedSettingsTab(wanted);
  setUnifiedSettingsTab(wanted);
  $('settingsHubModal').classList.add('show');
}

async function switchUnifiedSettingsTab(tab){
  initializeUnifiedSettings();
  const wanted=tab==='dashboard'?'dashboard':'links';
  await prepareUnifiedSettingsTab(wanted);
  setUnifiedSettingsTab(wanted);
}

function closeUnifiedSettings(){
  if(typeof applyThemeColors==='function' && typeof uiSettings!=='undefined'){
    applyThemeColors(uiSettings);
  }
  $('settingsHubModal').classList.remove('show');
  if($('linksModal'))$('linksModal').classList.remove('show');
  if($('settingsModal'))$('settingsModal').classList.remove('show');
}

openLinkManager=function(){return openUnifiedSettings('links')};
openDashboardSettings=function(){return openUnifiedSettings('dashboard')};
closeLinkManager=function(){closeUnifiedSettings()};
closeDashboardSettings=function(){closeUnifiedSettings()};

document.addEventListener('keydown',event=>{
  if(event.key==='Escape' && $('settingsHubModal') &&
     $('settingsHubModal').classList.contains('show')){
    closeUnifiedSettings();
  }
});
'''
# Insert only once into script area
script_start = text.find("<script")
script_part = text[script_start:] if script_start >= 0 else text
if "/* PVE_SETTINGS_HUB_V1 */" not in script_part:
    m = re.search(r'\(async\(\)=>\{', text)
    if m:
        pos = m.start()
    else:
        pos = text.rfind("</script>")
        if pos < 0:
            raise SystemExit("FEHLER: JS-Einfügepunkt fehlt.")
    text = text[:pos] + js + "\n" + text[pos:]

for required in (
    'id="dashboardSettingsHubButton"',
    'id="settingsHubModal"',
    ">Linkverwaltung</button>",
    ">Dashboard</button>",
    "function openUnifiedSettings",
):
    if required not in text:
        raise SystemExit("FEHLER: Prüfung fehlgeschlagen: " + required)

path.write_text(text, encoding="utf-8")
print("[OK] Nur noch '⚙ Einstellungen' im Seitenmenü.")
print("[OK] Ein gemeinsames Fenster mit zwei Reitern.")
print("[OK] Standardreiter: Linkverwaltung.")
PY

systemctl restart pve-sensor-web.service
systemctl restart nginx
sleep 2

echo
echo "Prüfung:"
grep -Fq 'id="dashboardSettingsHubButton"' "$INDEX" && echo "  [OK] Einstellungen-Button"
grep -Fq 'id="dashboardGithubLink"' "$INDEX" && echo "  [OK] GitHub-Verweis"
grep -Fq 'https://github.com/Technox90/homeatic' "$INDEX" && echo "  [OK] GitHub-Ziel"
grep -Fq 'id="settingsHubModal"' "$INDEX" && echo "  [OK] Gemeinsames Fenster"
grep -Fq '>Linkverwaltung</button>' "$INDEX" && echo "  [OK] Reiter Linkverwaltung"
grep -Fq '>Dashboard</button>' "$INDEX" && echo "  [OK] Reiter Dashboard"

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo "Seitenmenü: ⚙ Einstellungen"
echo "Fenster: [ Linkverwaltung ] [ Dashboard ]"
echo "Standardreiter: Linkverwaltung"
echo "Browser: STRG + F5"
echo "Backup: $BACKUP"
echo "Log: $LOGFILE"
