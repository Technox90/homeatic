#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-settings-login-usv-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-settings-login-usv-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-settings-login-usv-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
SESSION_KEY="/etc/pve-sensor-dashboard/settings-session.key"
BACKUP="/home/backups/pve-dashboard-settings-login-usv-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP fehlt."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

grep -Fq "PVE_UPS_SETTINGS_V2" "$APP" || {
    echo "FEHLER: USV-Einstellungsbackend V2 fehlt."
    exit 1
}

grep -Fq 'id="settingsHubTabUps"' "$INDEX" || {
    echo "FEHLER: USV-Reiter fehlt."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - SETTINGS LOGIN + USV FIX V4"
echo "============================================================"
echo
echo "Korrekturen:"
echo "  - USV-Reiter wird direkt und unabhängig vom alten Tab-Code geöffnet"
echo "  - Anmeldung kann 30 Tage in diesem Browser gemerkt werden"
echo "  - Passwort selbst wird NICHT im Browser gespeichert"
echo "  - Browser speichert nur einen signierten Sitzungsschlüssel"
echo "  - Abmelden-Button in den Einstellungen"
echo "  - NUT-Wirkleistung in Watt anzeigen, wenn vorhanden"
echo "  - bei fehlender Wirkleistung Schätzung aus Last% + Nennleistung"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP" "$(dirname "$SESSION_KEY")"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$SESSION_KEY" ]] && cp -a "$SESSION_KEY" "$BACKUP/settings-session.key"

rollback() {
    echo
    echo "============================================================"
    echo " AUTOMATISCHES ROLLBACK"
    echo "============================================================"

    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/settings-session.key" ]]; then
        cp -a "$BACKUP/settings-session.key" "$SESSION_KEY"
    fi

    chown root:root "$APP" "$INDEX"
    chmod 644 "$APP" "$INDEX"

    systemctl restart pve-sensor-web.service || true
    systemctl restart nginx || true

    echo "Vorheriger Stand wiederhergestellt."
    echo "Backup: $BACKUP"
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo
echo "===== 1. SESSION-SCHLÜSSEL ====="

if [[ ! -s "$SESSION_KEY" ]]; then
    umask 0077
    openssl rand -hex 32 > "$SESSION_KEY"
fi

chown root:pve-monitor "$SESSION_KEY"
chmod 640 "$SESSION_KEY"

echo "[OK] $SESSION_KEY"

echo
echo "===== 2. BACKEND ====="

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import re
import sys

path = Path(sys.argv[1])
app = path.read_text(encoding="utf-8")

MARKER = "# PVE_SETTINGS_REMEMBER_V4"

if MARKER not in app:
    # ------------------------------------------------------------------
    # Imports
    # ------------------------------------------------------------------
    import_anchor = "import os\n"

    imports = (
        "import base64\n"
        "import hashlib\n"
        "import hmac\n"
    )

    if "import hmac\n" not in app:
        if import_anchor not in app:
            raise SystemExit(
                "FEHLER: Import-Anker in app.py fehlt."
            )

        app = app.replace(
            import_anchor,
            imports + import_anchor,
            1,
        )

    # ------------------------------------------------------------------
    # Session helpers directly after verify_code()
    # ------------------------------------------------------------------
    verify_anchor = re.search(
        r'def verify_code\(code\):\n'
        r'.*?'
        r'\n\n(?=def rate_state\(ip\):)',
        app,
        re.S,
    )

    if not verify_anchor:
        raise SystemExit(
            "FEHLER: verify_code()-Block nicht gefunden."
        )

    helpers = r'''

# PVE_SETTINGS_REMEMBER_V4
SETTINGS_SESSION_SECRET_FILE = Path(
    "/etc/pve-sensor-dashboard/settings-session.key"
)
SETTINGS_SESSION_TTL = 30 * 86400


def _settings_session_secret_v4():
    try:
        value = SETTINGS_SESSION_SECRET_FILE.read_text(
            encoding="utf-8"
        ).strip()

        if value:
            return value.encode("utf-8")
    except Exception:
        pass

    raise RuntimeError(
        "Settings-Session-Schlüssel fehlt."
    )


def _settings_control_fingerprint_v4():
    try:
        stored = CONTROL_HASH_FILE.read_text(
            encoding="utf-8"
        ).strip()
    except Exception:
        stored = ""

    return hashlib.sha256(
        stored.encode("utf-8")
    ).hexdigest()[:20]


def _settings_user_agent_hash_v4():
    user_agent = str(
        request.headers.get("User-Agent")
        or ""
    )

    return hashlib.sha256(
        user_agent.encode("utf-8")
    ).hexdigest()[:20]


def _settings_b64e_v4(value):
    return base64.urlsafe_b64encode(
        value
    ).decode("ascii").rstrip("=")


def _settings_b64d_v4(value):
    padding = "=" * (
        (-len(value)) % 4
    )

    return base64.urlsafe_b64decode(
        value + padding
    )


def issue_settings_session_v4():
    expires = int(
        time.time()
        + SETTINGS_SESSION_TTL
    )

    payload = "|".join([
        "v1",
        str(expires),
        _settings_user_agent_hash_v4(),
        _settings_control_fingerprint_v4(),
    ]).encode("utf-8")

    signature = hmac.new(
        _settings_session_secret_v4(),
        payload,
        hashlib.sha256,
    ).digest()

    token = (
        "sess."
        + _settings_b64e_v4(payload)
        + "."
        + _settings_b64e_v4(signature)
    )

    return token, expires


def verify_settings_session_v4(token):
    token = str(
        token or ""
    ).strip()

    if not token.startswith("sess."):
        return False

    try:
        _prefix, payload_text, signature_text = token.split(
            ".",
            2,
        )

        payload = _settings_b64d_v4(
            payload_text
        )

        supplied_signature = _settings_b64d_v4(
            signature_text
        )

        expected_signature = hmac.new(
            _settings_session_secret_v4(),
            payload,
            hashlib.sha256,
        ).digest()

        if not hmac.compare_digest(
            supplied_signature,
            expected_signature,
        ):
            return False

        decoded = payload.decode(
            "utf-8"
        )

        version, expires, ua_hash, control_hash = decoded.split(
            "|",
            3,
        )

        if version != "v1":
            return False

        if int(expires) < int(time.time()):
            return False

        if not hmac.compare_digest(
            ua_hash,
            _settings_user_agent_hash_v4(),
        ):
            return False

        if not hmac.compare_digest(
            control_hash,
            _settings_control_fingerprint_v4(),
        ):
            return False

        return True

    except Exception:
        return False
'''

    app = (
        app[:verify_anchor.end()]
        + helpers
        + app[verify_anchor.end():]
    )

    # ------------------------------------------------------------------
    # Generic protected routes accept signed session token in "code".
    # ------------------------------------------------------------------
    verify_request = re.search(
        r'def verify_control_request\(payload\):\n'
        r'.*?'
        r'\n\n(?=@app\.get\("/api/links"\))',
        app,
        re.S,
    )

    if not verify_request:
        raise SystemExit(
            "FEHLER: verify_control_request() nicht gefunden."
        )

    verify_request_new = r'''def verify_control_request(payload):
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

    credential = str(
        (payload or {}).get("session_token")
        or (payload or {}).get("code")
        or ""
    )

    # Ein signierter Browser-Session-Key ersetzt die erneute Passworteingabe.
    if verify_settings_session_v4(
        credential
    ):
        clear_failures(ip)
        return True, None

    if not verify_code(
        credential
    ):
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
                    "Steuer-Code ist falsch oder "
                    "die gespeicherte Anmeldung ist abgelaufen. "
                    f"Fehlversuch {fails}/{MAX_FAILS}."
                )
            }),
            403,
        )

    clear_failures(ip)
    return True, None
'''

    app = (
        app[:verify_request.start()]
        + verify_request_new
        + app[verify_request.end():]
    )

    # ------------------------------------------------------------------
    # UPS-specific auth helper delegates to generic session-aware verifier.
    # ------------------------------------------------------------------
    ups_auth = re.search(
        r'def _dashboard_code_check_v2\(payload\):\n'
        r'.*?'
        r'\n\n(?=def _nut_unquote_v2\(value\):)',
        app,
        re.S,
    )

    if not ups_auth:
        raise SystemExit(
            "FEHLER: _dashboard_code_check_v2() nicht gefunden."
        )

    ups_auth_new = r'''def _dashboard_code_check_v2(payload):
    return verify_control_request(
        payload
    )
'''

    app = (
        app[:ups_auth.start()]
        + ups_auth_new
        + app[ups_auth.end():]
    )

    # ------------------------------------------------------------------
    # Unlock endpoint returns a signed session key.
    # ------------------------------------------------------------------
    unlock_route = re.search(
        r'@app\.post\("/api/settings/unlock"\)\n'
        r'def dashboard_settings_unlock_v2\(\):\n'
        r'.*?'
        r'\n\n(?=@app\.post\("/api/ups/settings/read"\))',
        app,
        re.S,
    )

    if not unlock_route:
        raise SystemExit(
            "FEHLER: /api/settings/unlock nicht gefunden."
        )

    unlock_new = r'''@app.post("/api/settings/unlock")
def dashboard_settings_unlock_v2():
    payload = request.get_json(
        silent=True
    ) or {}

    # Bereits vorhandenen Session-Key ebenfalls akzeptieren.
    existing = str(
        payload.get("session_token")
        or payload.get("code")
        or ""
    )

    if verify_settings_session_v4(
        existing
    ):
        return jsonify({
            "ok": True,
            "session_token": existing,
            "expires_in": SETTINGS_SESSION_TTL,
        })

    allowed, error = verify_control_request(
        payload
    )

    if not allowed:
        return error

    token, expires = issue_settings_session_v4()

    return jsonify({
        "ok": True,
        "session_token": token,
        "expires_at": expires,
        "expires_in": SETTINGS_SESSION_TTL,
    })


@app.post("/api/settings/session/check")
def dashboard_settings_session_check_v4():
    payload = request.get_json(
        silent=True
    ) or {}

    token = str(
        payload.get("session_token")
        or payload.get("code")
        or ""
    )

    if not verify_settings_session_v4(
        token
    ):
        return jsonify({
            "ok": False,
            "error": "Gespeicherte Anmeldung ist abgelaufen.",
        }), 401

    return jsonify({
        "ok": True,
        "expires_in": SETTINGS_SESSION_TTL,
    })
'''

    app = (
        app[:unlock_route.start()]
        + unlock_new
        + app[unlock_route.end():]
    )

    # ------------------------------------------------------------------
    # NUT power enrichment:
    # ups.realpower = true output/load watts.
    # If unavailable: estimate from load % and ups.realpower.nominal.
    # This is NOT UPS self-consumption.
    # ------------------------------------------------------------------
    nut_wrapper_anchor = '\ndef _pveups_status_v2(settings):\n'

    if nut_wrapper_anchor not in app:
        raise SystemExit(
            "FEHLER: _pveups_status_v2()-Anker fehlt."
        )

    nut_wrapper = r'''

_nut_status_normalized_v2_base = _nut_status_normalized_v2


def _nut_status_normalized_v2(settings):
    result = _nut_status_normalized_v2_base(
        settings
    )

    raw = result.get("raw_values") or {}

    nominal_realpower = _nut_float_v2(
        raw,
        "ups.realpower.nominal",
    )

    nominal_va = _nut_float_v2(
        raw,
        "ups.power.nominal",
    )

    result["nominal_power_w"] = nominal_realpower
    result["nominal_power_va"] = nominal_va
    result["power_estimated"] = False

    power_w = result.get("power_w")
    load_pct = result.get("load_pct")

    if (
        power_w is None
        and nominal_realpower is not None
        and load_pct is not None
    ):
        result["power_w"] = (
            nominal_realpower
            * float(load_pct)
            / 100.0
        )

        result["power_estimated"] = True

    return result
'''

    app = app.replace(
        nut_wrapper_anchor,
        nut_wrapper + nut_wrapper_anchor,
        1,
    )

temp = path.with_suffix(
    ".py.settings-remember-v4"
)

temp.write_text(
    app,
    encoding="utf-8",
)

py_compile.compile(
    str(temp),
    doraise=True,
)

temp.replace(path)

print("[OK] 30-Tage Browser-Session backendseitig eingebaut.")
print("[OK] bestehende geschützte APIs akzeptieren Session-Key.")
print("[OK] NUT-Wirkleistung / Schätzung ergänzt.")
PY

chmod 644 "$APP"
chown root:root "$APP"

echo
echo "===== 3. FRONTEND ====="

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_SETTINGS_REMEMBER_UI_V4"

if MARKER not in html:
    # ------------------------------------------------------------------
    # Remember checkbox into unlock dialog.
    # ------------------------------------------------------------------
    unlock_msg = '<div id="settingsUnlockMsg" class="msg"></div>'

    remember_html = r'''
    <div class="settingsRememberRow">
      <input
        id="settingsRememberLogin"
        type="checkbox"
        checked
      >
      <label for="settingsRememberLogin">
        Anmeldung auf diesem Browser 30 Tage merken
      </label>
    </div>
'''

    if unlock_msg not in html:
        raise SystemExit(
            "FEHLER: Unlock-Dialog wurde nicht gefunden."
        )

    html = html.replace(
        unlock_msg,
        remember_html + "\n" + unlock_msg,
        1,
    )

    css = r'''
/* PVE_SETTINGS_REMEMBER_UI_V4 */
.settingsRememberRow{
  display:flex;
  align-items:center;
  gap:8px;
  margin:11px 0 5px;
  color:#a9bed8;
  font-size:11px;
}
.settingsRememberRow input{
  width:auto;
  margin:0;
}
.settingsLoginState{
  display:flex;
  align-items:center;
  gap:8px;
  margin-left:auto;
}
.settingsLoginBadge{
  color:#9cb4cf;
  font-size:10px;
  white-space:nowrap;
}
.settingsLogoutButton{
  min-height:29px!important;
  padding:5px 9px!important;
  font-size:10px!important;
}

/* USV-Panel wird beim Aktivieren explizit sichtbar gemacht. */
#settingsHubPanelUps.upsPanelForced{
  display:block!important;
  visibility:visible!important;
  opacity:1!important;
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
/* PVE_SETTINGS_REMEMBER_UI_V4 */

const SETTINGS_REMEMBER_KEY=
  'pveDashboardSettingsSessionV1';

let settingsSessionValidated=false;

function storedSettingsSession(){
  try{
    const token=localStorage.getItem(
      SETTINGS_REMEMBER_KEY
    );

    return token&&token.startsWith('sess.')
      ? token
      : '';
  }catch{
    return '';
  }
}

function rememberSettingsSession(token){
  try{
    localStorage.setItem(
      SETTINGS_REMEMBER_KEY,
      token
    );
  }catch{}
}

function forgetSettingsSession(){
  try{
    localStorage.removeItem(
      SETTINGS_REMEMBER_KEY
    );
  }catch{}
}

function ensureSettingsLoginState(){
  const tabs=document.querySelector(
    '#settingsHubModal .settingsHubTabs'
  );

  if(!tabs){
    return;
  }

  let state=$('settingsLoginState');

  if(!state){
    state=document.createElement('div');
    state.id='settingsLoginState';
    state.className='settingsLoginState';

    const badge=document.createElement('span');
    badge.id='settingsLoginBadge';
    badge.className='settingsLoginBadge';
    badge.textContent='Einstellungen entsperrt';

    const logout=document.createElement('button');
    logout.type='button';
    logout.className='settingsLogoutButton';
    logout.textContent='Abmelden';
    logout.addEventListener(
      'click',
      logoutRememberedSettings
    );

    state.append(
      badge,
      logout
    );

    tabs.appendChild(state);
  }
}

function logoutRememberedSettings(){
  forgetSettingsSession();

  settingsSessionCode='';
  settingsSessionValidated=false;

  [
    'linkCode',
    'categoryCode',
    'categoryAssignCode',
    'settingsCode'
  ].forEach(id=>{
    const input=$(id);

    if(input){
      input.value='';
    }
  });

  $('settingsHubModal')?.classList.remove(
    'show'
  );

  requestSettingsUnlock('links');
}

async function validateStoredSettingsSession(){
  const token=
    settingsSessionCode
    ||storedSettingsSession();

  if(!token){
    return false;
  }

  try{
    await getJSON(
      '/api/settings/session/check',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          session_token:token
        })
      }
    );

    settingsSessionCode=token;
    settingsSessionValidated=true;

    syncSettingsSessionCodeFields();
    hideRepeatedSecurityCodeFields();

    return true;

  }catch{
    forgetSettingsSession();
    settingsSessionCode='';
    settingsSessionValidated=false;
    return false;
  }
}

/*
 * Passwort-Login überschreiben:
 * Passwort geht einmal an den Server.
 * Im Browser bleibt danach nur der signierte Session-Key.
 */
unlockUnifiedSettings=async function(){
  const code=$('settingsUnlockCode').value;
  const button=$('settingsUnlockButton');

  if(code.length<6){
    $('settingsUnlockMsg').textContent=
      'Bitte den Dashboard-Sicherheitscode eingeben.';

    $('settingsUnlockMsg').className=
      'msg err';

    return;
  }

  button.disabled=true;

  try{
    const data=await getJSON(
      '/api/settings/unlock',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify({
          code
        })
      }
    );

    const token=String(
      data.session_token||''
    );

    if(!token.startsWith('sess.')){
      throw new Error(
        'Der Server hat keinen gültigen Sitzungsschlüssel geliefert.'
      );
    }

    settingsSessionCode=token;
    settingsSessionValidated=true;

    if(
      $('settingsRememberLogin')?.checked
    ){
      rememberSettingsSession(
        token
      );
    }else{
      forgetSettingsSession();
    }

    $('settingsUnlockCode').value='';

    closeSettingsUnlock();

    syncSettingsSessionCodeFields();
    hideRepeatedSecurityCodeFields();

    await openSettingsPanelV4(
      settingsPendingTab||'links'
    );

  }catch(e){
    $('settingsUnlockMsg').textContent=
      e.message;

    $('settingsUnlockMsg').className=
      'msg err';

    $('settingsUnlockCode').select();

  }finally{
    button.disabled=false;
  }
};

/*
 * Panel-Umschaltung bewusst ohne die historisch gewachsenen Wrapper.
 * Dadurch kann USV nicht mehr von einem alten Tab-Handler zurückgesetzt werden.
 */
function activateSettingsPanelV4(tab){
  const wanted=
    ['links','categories','ups','dashboard'].includes(tab)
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
    ups:[
      'settingsHubTabUps',
      'settingsHubPanelUps'
    ],
    dashboard:[
      'settingsHubTabDashboard',
      'settingsHubPanelDashboard'
    ]
  };

  Object.entries(
    mapping
  ).forEach(
    ([name,[tabId,panelId]])=>{
      const active=
        name===wanted;

      const tabEl=$(tabId);
      const panelEl=$(panelId);

      if(tabEl){
        tabEl.classList.toggle(
          'active',
          active
        );

        tabEl.setAttribute(
          'aria-selected',
          String(active)
        );
      }

      if(panelEl){
        panelEl.classList.toggle(
          'active',
          active
        );

        panelEl.classList.toggle(
          'upsPanelForced',
          active&&name==='ups'
        );

        /*
         * display explizit setzen:
         * ältere CSS-/JS-Versionen können das USV-Panel so nicht verstecken.
         */
        panelEl.style.display=
          active
            ? 'block'
            : 'none';

        panelEl.style.visibility=
          active
            ? 'visible'
            : 'hidden';
      }
    }
  );
}

async function prepareSettingsPanelV4(tab){
  if(tab==='ups'){
    if(
      typeof loadUpsSettings==='function'
    ){
      await loadUpsSettings();
    }

    return;
  }

  /*
   * Für die drei bestehenden Bereiche den letzten funktionierenden
   * Prepare-Handler weiterverwenden, aber die Sichtbarkeit danach selbst setzen.
   */
  try{
    if(
      typeof upsSettingsLegacyPrepareUnifiedSettingsTab==='function'
    ){
      await upsSettingsLegacyPrepareUnifiedSettingsTab(
        tab
      );
    }
  }catch(e){
    console.warn(
      'Settings prepare:',
      e
    );
  }
}

async function openSettingsPanelV4(tab='links'){
  const wanted=
    ['links','categories','ups','dashboard'].includes(tab)
      ? tab
      : 'links';

  closeNav();

  if(
    typeof initializeUnifiedSettings==='function'
  ){
    initializeUnifiedSettings();
  }

  $('settingsHubModal')?.classList.add(
    'show'
  );

  activateSettingsPanelV4(
    wanted
  );

  syncSettingsSessionCodeFields();
  hideRepeatedSecurityCodeFields();
  ensureSettingsLoginState();

  try{
    await prepareSettingsPanelV4(
      wanted
    );
  }finally{
    /*
     * Nach async-Aufrufen nochmals erzwingen.
     * Falls alter Code auf Links zurückgestellt hat, wird das hier korrigiert.
     */
    activateSettingsPanelV4(
      wanted
    );
  }
}

requestSettingsUnlock=async function(tab='links'){
  closeNav();

  settingsPendingTab=
    ['links','categories','ups','dashboard'].includes(tab)
      ? tab
      : 'links';

  if(
    await validateStoredSettingsSession()
  ){
    return await openSettingsPanelV4(
      settingsPendingTab
    );
  }

  $('settingsUnlockMsg').textContent='';
  $('settingsUnlockMsg').className='msg';
  $('settingsUnlockCode').value='';

  $('settingsUnlockModal').classList.add(
    'show'
  );

  setTimeout(
    ()=>$('settingsUnlockCode').focus(),
    80
  );
};

openUnifiedSettings=async function(tab='links'){
  if(
    !await validateStoredSettingsSession()
  ){
    return requestSettingsUnlock(
      tab
    );
  }

  return openSettingsPanelV4(
    tab
  );
};

switchUnifiedSettingsTab=async function(tab){
  if(
    !await validateStoredSettingsSession()
  ){
    return requestSettingsUnlock(
      tab
    );
  }

  return openSettingsPanelV4(
    tab
  );
};

/* Schließen meldet NICHT mehr ab. */
closeUnifiedSettings=function(){
  $('settingsHubModal')?.classList.remove(
    'show'
  );

  $('linksModal')?.classList.remove(
    'show'
  );

  $('settingsModal')?.classList.remove(
    'show'
  );
};

openLinkManager=function(){
  return openUnifiedSettings('links');
};

openDashboardSettings=function(){
  return openUnifiedSettings('dashboard');
};

closeLinkManager=function(){
  closeUnifiedSettings();
};

closeDashboardSettings=function(){
  closeUnifiedSettings();
};

/*
 * Alten USV-Button vollständig ersetzen.
 * cloneNode entfernt auch Listener, die ältere Fixes hinzugefügt hatten.
 */
function rebuildUpsTabV4(){
  const oldTab=$('settingsHubTabUps');

  if(!oldTab){
    return;
  }

  const tab=oldTab.cloneNode(
    true
  );

  tab.removeAttribute(
    'onclick'
  );

  oldTab.replaceWith(
    tab
  );

  tab.addEventListener(
    'click',
    async event=>{
      event.preventDefault();
      event.stopImmediatePropagation();

      if(
        !await validateStoredSettingsSession()
      ){
        return requestSettingsUnlock(
          'ups'
        );
      }

      await openSettingsPanelV4(
        'ups'
      );
    },
    true
  );
}

/* Leistungsanzeige im USV-Kärtchen ergänzen. */
const renderUpsV4Previous=
  typeof renderUps==='function'
    ? renderUps
    : null;

if(renderUpsV4Previous){
  renderUps=function(u){
    renderUpsV4Previous(u);

    if(!u||!u.ok){
      return;
    }

    const sub=$('upsSub');

    if(!sub){
      return;
    }

    const power=
      u.power_w==null
        ? null
        : Number(u.power_w);

    if(!Number.isFinite(power)){
      return;
    }

    const powerText=
      u.power_estimated
        ? `≈ ${Math.round(power)} W`
        : `${Math.round(power)} W`;

    const parts=String(
      sub.textContent||''
    ).split(' · ').filter(Boolean);

    /*
     * Vor "Akku ..." einsetzen.
     */
    const batteryIndex=parts.findIndex(
      value=>/^Akku\s/i.test(value)
    );

    if(
      !parts.includes(powerText)
    ){
      if(batteryIndex>=0){
        parts.splice(
          batteryIndex,
          0,
          powerText
        );
      }else{
        parts.push(
          powerText
        );
      }
    }

    sub.textContent=
      parts.join(' · ');
  };
}

const renderUpsSettingsValuesV4Previous=
  typeof renderUpsSettingsValues==='function'
    ? renderUpsSettingsValues
    : null;

if(renderUpsSettingsValuesV4Previous){
  renderUpsSettingsValues=function(data){
    renderUpsSettingsValuesV4Previous(
      data
    );

    if(
      data?.power_estimated
    ){
      document.querySelectorAll(
        '#upsSettingsValues .upsValueItem'
      ).forEach(item=>{
        const label=item.querySelector(
          '.upsValueLabel'
        );

        if(
          label
          &&label.textContent==='Wirkleistung'
        ){
          label.textContent=
            'Leistung geschätzt';
        }
      });
    }
  };
}

setTimeout(async()=>{
  rebuildUpsTabV4();

  const token=storedSettingsSession();

  if(token){
    settingsSessionCode=token;
  }
},0);

'''

    init = re.search(
        r'\(async\(\)=>\{',
        html,
    )

    if not init:
        raise SystemExit(
            "FEHLER: JS-Hauptinitialisierung fehlt."
        )

    html = (
        html[:init.start()]
        + js
        + "\n"
        + html[init.start():]
    )

required = [
    MARKER,
    'id="settingsRememberLogin"',
    "SETTINGS_REMEMBER_KEY",
    "validateStoredSettingsSession",
    "activateSettingsPanelV4",
    "rebuildUpsTabV4",
    "Abmelden",
    "30 Tage",
    "≈ ${Math.round(power)} W",
]

for needle in required:
    if needle not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Prüfung fehlgeschlagen: {needle}"
        )

temp = path.with_suffix(
    ".html.settings-remember-v4"
)

temp.write_text(
    html,
    encoding="utf-8",
)

temp.replace(path)

print("[OK] USV-Reiter hart auf eigenes Panel verdrahtet.")
print("[OK] Browser-Login 30 Tage / Abmelden.")
print("[OK] Watt-Anzeige im USV-Kärtchen ergänzt.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== 4. SYNTAX ====="

python3 -m py_compile "$APP"
echo "[OK] app.py"

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-settings-v4.js <<'PY'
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

    node --check /tmp/pve-settings-v4.js
    rm -f /tmp/pve-settings-v4.js

    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht vorhanden; JS-Prüfung übersprungen."
fi

echo
echo "===== 5. DIENSTE ====="

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 4

systemctl is-active --quiet pve-sensor-web.service
systemctl is-active --quiet nginx

echo "[OK] pve-sensor-web.service"
echo "[OK] nginx"

echo
echo "===== 6. API ====="

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

UPS="$(
    curl -m 8 -fsS \
        http://127.0.0.1:9105/api/ups
)"

echo "[OK] /api/current"
echo "[OK] /api/ups"

# V185: Daten per Umgebungsvariable; eine Pipe vor "python3 - <<'PY'" kommt
# nie im Skript an, weil der Heredoc stdin ersetzt (ShellCheck SC2259).
PVE_UPS_JSON="$UPS" python3 - <<'PY'
import json
import os

try:
    data = json.loads(os.environ["PVE_UPS_JSON"])
except Exception:
    raise SystemExit

print()
print("USV-Leistungsdaten:")

for key in (
    "load_pct",
    "power_w",
    "power_estimated",
    "nominal_power_w",
    "power_va",
    "nominal_power_va",
):
    if key in data and data.get(key) is not None:
        print(f"  {key}: {data.get(key)}")
PY

trap - ERR

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "WICHTIG:"
echo "  Browser einmal STRG + F5."
echo
echo "Danach:"
echo "  1. ⚙ Einstellungen öffnen"
echo "  2. Sicherheitscode EINMAL eingeben"
echo "  3. '30 Tage merken' aktiviert lassen"
echo "  4. danach USV anklicken"
echo
echo "Der Browser speichert NICHT das Passwort,"
echo "sondern nur einen signierten Sitzungsschlüssel."
echo
echo "USV-Leistung:"
echo "  - ups.realpower vorhanden -> echte Ausgangs-/Lastleistung in W"
echo "  - nur Last% + Nenn-W vorhanden -> ≈ geschätzte Leistung"
echo "  - das ist die Last der angeschlossenen Geräte,"
echo "    nicht zwingend der Eigenverbrauch der USV."
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
