#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-kategorie-zuordnung-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-kategorie-zuordnung-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-kategorie-zuordnung-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

INDEX="/opt/dashboard/static/index.html"
BACKUP="/home/backups/pve-dashboard-kategorie-zuordnung-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - KATEGORIE-ZUORDNUNG FIX V2"
echo "============================================================"
echo
echo "Neu:"
echo "  - Zuordnung wird unabhängig vom Link-Speichern verwaltet"
echo "  - Jeder Link kann einer Kategorie zugeordnet werden"
echo "  - Auch Fritz!Box / Router kann einer Kategorie zugeordnet werden"
echo "  - Sicherheitscode wird sichtbar in der Webseitenverwaltung verwendet"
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

if "PVE_CATEGORY_UI_TEST_V1" not in html:
    raise SystemExit(
        "FEHLER: Kategorien Test-Update V1 ist nicht installiert."
    )

MARKER = "PVE_CATEGORY_ASSIGNMENT_FIX_V2"

if MARKER not in html:
    # ---------------------------------------------------------------------
    # 1. Eigener Zuordnungsbereich in Webseitenverwaltung
    # ---------------------------------------------------------------------

    assignment_html = r'''
    <!-- PVE_CATEGORY_ASSIGNMENT_FIX_V2 -->
    <div class="categoryAssignBox">
      <div class="categoryAssignTitle">
        Kategorie zuordnen
      </div>

      <div class="formGrid categoryAssignGrid">
        <div>
          <label for="categoryAssignLink">
            Webseite
          </label>
          <select id="categoryAssignLink"></select>
        </div>

        <div>
          <label for="categoryAssignCategory">
            Kategorie
          </label>
          <select id="categoryAssignCategory">
            <option value="">Keine Kategorie</option>
          </select>
        </div>

        <div>
          <label for="categoryAssignCode">
            Sicherheitscode
          </label>
          <input
            id="categoryAssignCode"
            type="password"
            autocomplete="new-password"
            placeholder="Dashboard-Steuer-Code"
          >
        </div>

        <div class="categoryAssignAction">
          <button
            id="categoryAssignSave"
            type="button"
            onclick="saveSelectedCategoryAssignment()"
          >
            Zuordnung speichern
          </button>
        </div>

        <div class="full">
          <div id="categoryAssignMsg" class="msg"></div>
        </div>
      </div>
    </div>
'''

    # Im Link-Panel direkt NACH der Linkliste/Sortierung, vor dem Eingabeformular.
    panel_match = re.search(
        r'(<div\b'
        r'(?=[^>]*id=["\']settingsHubPanelLinks["\'])'
        r'.*?'
        r'<div\b[^>]*class=["\'][^"\']*\bformGrid\b[^"\']*["\'][^>]*>)',
        html,
        re.S | re.I,
    )

    if not panel_match:
        raise SystemExit(
            "FEHLER: Formular der Webseitenverwaltung wurde nicht gefunden."
        )

    form_start = panel_match.end() - len(
        re.search(
            r'<div\b[^>]*class=["\'][^"\']*\bformGrid\b[^"\']*["\'][^>]*>$',
            panel_match.group(1),
            re.I,
        ).group(0)
    )

    html = (
        html[:form_start]
        + assignment_html
        + "\n"
        + html[form_start:]
    )

    # ---------------------------------------------------------------------
    # 2. Falls linkCode im vorhandenen Formular unsichtbar ist:
    #    nicht duplizieren, sondern sichtbar machen.
    # ---------------------------------------------------------------------

    # CSS für Zuordnungsbereich.
    css = r'''
/* PVE_CATEGORY_ASSIGNMENT_FIX_V2 */
.categoryAssignBox{
  margin:14px 0 16px;
  padding:12px;
  border:1px solid #30435c;
  border-radius:10px;
  background:#0a1320;
}
.categoryAssignTitle{
  margin-bottom:10px;
  color:#eef5ff;
  font-size:12px;
  font-weight:800;
}
.categoryAssignGrid{
  align-items:end;
}
.categoryAssignAction{
  display:flex;
  align-items:flex-end;
}
.categoryAssignAction button{
  width:100%;
  min-height:42px;
}
.categoryAssignmentBadge{
  display:inline-block;
  margin-left:7px;
  padding:2px 6px;
  border:1px solid #38506e;
  border-radius:999px;
  color:#a9bed8;
  font-size:9px;
  font-weight:700;
}
'''

    if "</style>" not in html:
        raise SystemExit(
            "FEHLER: </style> nicht gefunden."
        )

    html = html.replace(
        "</style>",
        css + "\n</style>",
        1,
    )

    # ---------------------------------------------------------------------
    # 3. JavaScript: separate Zuordnung, unabhängig vom Link-Save
    # ---------------------------------------------------------------------

    js = r'''
/* PVE_CATEGORY_ASSIGNMENT_FIX_V2 */

function assignmentCategoryName(categoryId){
  if(!categoryId){
    return 'Keine Kategorie';
  }

  const category=categoryConfig.categories.find(
    item=>item.id===categoryId
  );

  return category
    ? category.name
    : 'Keine Kategorie';
}

function refreshCategoryAssignmentEditor(
  preferredLinkId
){
  const linkSelect=$('categoryAssignLink');
  const categorySelect=$('categoryAssignCategory');

  if(!linkSelect||!categorySelect){
    return;
  }

  const wantedLink=
    preferredLinkId!==undefined
      ? preferredLinkId
      : linkSelect.value;

  linkSelect.innerHTML='';

  (serviceLinks||[]).forEach(item=>{
    const option=document.createElement('option');
    option.value=item.id;
    option.textContent=item.name;
    linkSelect.appendChild(option);
  });

  if(
    wantedLink
    && (serviceLinks||[]).some(
      item=>item.id===wantedLink
    )
  ){
    linkSelect.value=wantedLink;
  }

  categorySelect.innerHTML='';

  const none=document.createElement('option');
  none.value='';
  none.textContent='Keine Kategorie';
  categorySelect.appendChild(none);

  categoryConfig.categories.forEach(category=>{
    const option=document.createElement('option');
    option.value=category.id;
    option.textContent=category.name;
    categorySelect.appendChild(option);
  });

  syncCategoryAssignmentSelection();
}

function syncCategoryAssignmentSelection(){
  const linkSelect=$('categoryAssignLink');
  const categorySelect=$('categoryAssignCategory');

  if(!linkSelect||!categorySelect){
    return;
  }

  const linkId=linkSelect.value;

  categorySelect.value=
    categoryConfig.assignments[linkId]
    || '';
}

async function saveSelectedCategoryAssignment(){
  const linkSelect=$('categoryAssignLink');
  const categorySelect=$('categoryAssignCategory');
  const codeInput=$('categoryAssignCode');
  const msg=$('categoryAssignMsg');
  const button=$('categoryAssignSave');

  if(
    !linkSelect
    || !categorySelect
    || !codeInput
    || !msg
  ){
    return;
  }

  const linkId=linkSelect.value;
  const categoryId=categorySelect.value;
  const code=codeInput.value;

  if(!linkId){
    msg.textContent='Bitte eine Webseite auswählen.';
    msg.className='msg err';
    return;
  }

  if(code.length<6){
    msg.textContent=
      'Bitte den Dashboard-Sicherheitscode eingeben.';
    msg.className='msg err';
    return;
  }

  button.disabled=true;

  try{
    const data=await getJSON(
      '/api/category-assignment/save',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          link_id:linkId,
          category_id:categoryId,
          code
        })
      }
    );

    categoryConfig={
      categories:data.categories||[],
      assignments:data.assignments||{}
    };

    codeInput.value='';

    refreshCategoryAssignmentEditor(
      linkId
    );

    refreshLinkCategorySelect(
      categoryConfig.assignments[linkId]||''
    );

    renderCategorizedServiceLinks();
    renderCategoryList();

    const link=(serviceLinks||[]).find(
      item=>item.id===linkId
    );

    msg.textContent=
      `${link?.name||'Webseite'} → `
      + assignmentCategoryName(
        categoryConfig.assignments[linkId]
      );

    msg.className='msg ok';

  }catch(e){
    msg.textContent=e.message;
    msg.className='msg err';
  }finally{
    button.disabled=false;
  }
}

document.addEventListener(
  'change',
  event=>{
    if(event.target?.id==='categoryAssignLink'){
      syncCategoryAssignmentSelection();
    }
  }
);

/*
 * Die bisherige Save-Link-Erweiterung war für vorhandene Links zu streng.
 * Wir legen eine zusätzliche, sichere Wrapper-Schicht darüber.
 */
const categoryAssignmentFixOriginalSaveLink=
  typeof saveLink==='function'
    ? saveLink
    : null;

if(
  categoryAssignmentFixOriginalSaveLink
  && !window.__categoryAssignmentFixV2
){
  saveLink=async function(...args){
    const editId=
      typeof editingLinkId!=='undefined'
        ? editingLinkId
        : null;

    const beforeIds=new Set(
      (serviceLinks||[]).map(
        item=>item.id
      )
    );

    const selectedCategory=
      $('linkCategory')
        ? $('linkCategory').value
        : '';

    const code=
      $('linkCode')
        ? $('linkCode').value
        : '';

    const result=
      await categoryAssignmentFixOriginalSaveLink.apply(
        this,
        args
      );

    /*
     * Hat die eigentliche Linkverwaltung einen Fehler gemeldet,
     * keine Kategorie separat speichern.
     */
    if(
      $('linkMsg')
      && $('linkMsg').classList.contains('err')
    ){
      return result;
    }

    let savedId=null;

    if(
      editId
      && (serviceLinks||[]).some(
        item=>item.id===editId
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

    if(
      savedId
      && code.length>=6
    ){
      try{
        await saveLinkCategoryAssignment(
          savedId,
          selectedCategory,
          code
        );

        refreshCategoryAssignmentEditor(
          savedId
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
            'Webseite gespeichert, aber Kategorie-Zuordnung fehlgeschlagen: '
            + e.message;
          $('linkMsg').className='msg err';
        }
      }
    }

    return result;
  };

  window.__categoryAssignmentFixV2=true;
}

/*
 * Kategorien- und Linkdaten nach jedem Laden auch in den separaten
 * Zuordnungsbereich übernehmen.
 */
const categoryAssignmentFixOriginalLoadCategoryConfig=
  typeof loadCategoryConfig==='function'
    ? loadCategoryConfig
    : null;

if(categoryAssignmentFixOriginalLoadCategoryConfig){
  loadCategoryConfig=async function(...args){
    const result=
      await categoryAssignmentFixOriginalLoadCategoryConfig.apply(
        this,
        args
      );

    refreshCategoryAssignmentEditor();

    return result;
  };
}

const categoryAssignmentFixOriginalRenderLinkManagerList=
  typeof renderLinkManagerList==='function'
    ? renderLinkManagerList
    : null;

if(categoryAssignmentFixOriginalRenderLinkManagerList){
  renderLinkManagerList=function(...args){
    const result=
      categoryAssignmentFixOriginalRenderLinkManagerList.apply(
        this,
        args
      );

    refreshCategoryAssignmentEditor();

    /*
     * In der Übersicht direkt anzeigen, welcher Kategorie
     * der Link aktuell zugeordnet ist.
     */
    const rows=[
      ...document.querySelectorAll(
        '#settingsHubPanelLinks .linkRow'
      )
    ];

    rows.forEach((row,index)=>{
      const item=(serviceLinks||[])[index];

      if(!item)return;

      let badge=row.querySelector(
        '.categoryAssignmentBadge'
      );

      if(!badge){
        badge=document.createElement('span');
        badge.className='categoryAssignmentBadge';

        const name=row.querySelector(
          '.linkRowName'
        );

        if(name){
          name.appendChild(badge);
        }
      }

      badge.textContent=
        assignmentCategoryName(
          categoryConfig.assignments[item.id]
          || ''
        );
    });

    return result;
  };
}

/* Falls linkCode im alten Formular durch eine Zwischenversion versteckt wurde. */
setTimeout(()=>{
  const code=$('linkCode');

  if(code){
    const wrapper=code.closest('div');

    if(wrapper){
      wrapper.classList.remove(
        'menuFormHidden'
      );

      wrapper.style.removeProperty(
        'display'
      );
    }

    code.setAttribute(
      'autocomplete',
      'new-password'
    );
  }

  refreshCategoryAssignmentEditor();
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

required = (
    MARKER,
    'id="categoryAssignLink"',
    'id="categoryAssignCategory"',
    'id="categoryAssignCode"',
    "saveSelectedCategoryAssignment",
    "__categoryAssignmentFixV2",
)

for needle in required:
    if needle not in html:
        raise SystemExit(
            f"FEHLER: Prüfung fehlgeschlagen: {needle}"
        )

temp = path.with_suffix(
    ".html.category-assignment-v2"
)

temp.write_text(
    html,
    encoding="utf-8",
)

temp.replace(path)

print("[OK] Separate Kategorie-Zuordnung eingebaut.")
print("[OK] Fritz!Box / Router ist ebenfalls auswählbar.")
print("[OK] Kategorie-Zuordnung beim normalen Speichern korrigiert.")
print("[OK] Aktuelle Kategorie wird in der Linkliste angezeigt.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== JAVASCRIPT PRÜFEN ====="

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-category-assignment-v2.js <<'PY'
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

    node --check \
        /tmp/pve-category-assignment-v2.js

    rm -f \
        /tmp/pve-category-assignment-v2.js

    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht vorhanden; JS-Prüfung übersprungen."
fi

echo
echo "===== DIENSTE ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 3

systemctl is-active --quiet \
    pve-sensor-web.service

systemctl is-active --quiet \
    nginx

echo "[OK] pve-sensor-web.service"
echo "[OK] nginx"

echo
echo "===== API ====="

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

echo "[OK] /api/current"

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/categories \
    | python3 -m json.tool

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Browser:"
echo "  STRG + F5"
echo
echo "Dann:"
echo "  ☰ Menü -> ⚙ Einstellungen"
echo "  -> Webseitenverwaltung"
echo
echo "Dort gibt es jetzt zusätzlich:"
echo "  Kategorie zuordnen"
echo
echo "Ablauf:"
echo "  1. Webseite auswählen"
echo "  2. Kategorie auswählen"
echo "  3. Sicherheitscode eingeben"
echo "  4. Zuordnung speichern"
echo
echo "Das funktioniert auch mit:"
echo "  Fritz!Box / Router"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
