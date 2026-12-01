#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-pihole-settings-v78-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-pihole-settings-v78-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-pihole-settings-v78-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

COLLECTOR="/opt/dashboard/collector.py"
APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
WEB_DIR="/var/lib/pve-sensor-dashboard-web"
CONFIG="${WEB_DIR}/pihole-source.json"
HELPER="/usr/local/sbin/pve-dashboard-pihole-helper"
SUDOERS="/etc/sudoers.d/pve-sensor-dashboard-pihole"
BACKUP="/home/backups/pve-dashboard-pihole-v78-backup-$(date +%Y%m%d-%H%M%S)"

for f in "$COLLECTOR" "$APP" "$INDEX"; do
    [[ -f "$f" ]] || {
        echo "FEHLER: $f fehlt."
        exit 1
    }
done

grep -Fq 'id="settingsHubTabUps"' "$INDEX" || {
    echo "FEHLER: USV-Reiter fehlt."
    exit 1
}

grep -Fq 'id="settingsHubTabLayout"' "$INDEX" || {
    echo "FEHLER: Layout-Reiter fehlt."
    exit 1
}

mkdir -p "$BACKUP" "$WEB_DIR"

cp -a "$COLLECTOR" "$BACKUP/collector.py"
cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"

[[ -f "$CONFIG" ]] && cp -a "$CONFIG" "$BACKUP/pihole-source.json"
[[ -f "$HELPER" ]] && cp -a "$HELPER" "$BACKUP/pve-dashboard-pihole-helper"
[[ -f "$SUDOERS" ]] && cp -a "$SUDOERS" "$BACKUP/pve-sensor-dashboard-pihole.sudoers"

rollback() {
    echo
    echo "AUTOMATISCHES ROLLBACK"

    cp -a "$BACKUP/collector.py" "$COLLECTOR"
    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/pihole-source.json" ]]; then
        cp -a "$BACKUP/pihole-source.json" "$CONFIG"
    fi

    if [[ -f "$BACKUP/pve-dashboard-pihole-helper" ]]; then
        cp -a "$BACKUP/pve-dashboard-pihole-helper" "$HELPER"
    fi

    if [[ -f "$BACKUP/pve-sensor-dashboard-pihole.sudoers" ]]; then
        cp -a "$BACKUP/pve-sensor-dashboard-pihole.sudoers" "$SUDOERS"
    fi

    chown root:root "$COLLECTOR" "$APP" "$INDEX"
    chmod 644 "$COLLECTOR" "$APP" "$INDEX"

    systemctl restart pve-sensor-web.service 2>/dev/null || true
    systemctl start pve-sensor-collector.service 2>/dev/null || true
    systemctl reload nginx 2>/dev/null || true
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo "============================================================"
echo " DASHBOARD · PI-HOLE SETTINGS V78"
echo "============================================================"
echo
echo "Neu:"
echo "  Einstellungen -> Pi-hole"
echo "  - Datenquelle aktivieren/deaktivieren"
echo "  - automatische LXC-Erkennung oder feste CT-ID"
echo "  - Hostname"
echo "  - FTL-Datenbankpfad"
echo "  - Auswertungszeitraum 1-168 Stunden"
echo "  - direkte Verbindung / Statistik testen"
echo

# ---------------------------------------------------------------------------
# 1. Root helper
# ---------------------------------------------------------------------------

cat > "$HELPER" <<'PYHELPER'
#!/usr/bin/env python3

from pathlib import Path
import json
import re
import subprocess
import sys

CONFIG = Path(
    "/var/lib/pve-sensor-dashboard-web/pihole-source.json"
)

PCT = "/usr/sbin/pct"


def default_config():
    return {
        "version": 1,
        "enabled": True,
        "mode": "auto",
        "hostname": "pihole",
        "ctid": "",
        "db_path": "/opt/pihole/etc-pihole/pihole-FTL.db",
        "hours": 24,
    }


def merge_config(data):
    cfg = default_config()

    if isinstance(data, dict):
        cfg.update(data)

    cfg["enabled"] = bool(
        cfg.get("enabled", True)
    )

    mode = str(
        cfg.get("mode") or "auto"
    ).strip().lower()

    cfg["mode"] = (
        "ctid"
        if mode == "ctid"
        else "auto"
    )

    hostname = str(
        cfg.get("hostname") or "pihole"
    ).strip()

    if not re.fullmatch(
        r"[A-Za-z0-9_.-]{1,63}",
        hostname,
    ):
        raise ValueError(
            "Hostname enthält ungültige Zeichen."
        )

    cfg["hostname"] = hostname

    ctid = str(
        cfg.get("ctid") or ""
    ).strip()

    if ctid and not re.fullmatch(
        r"[0-9]{1,9}",
        ctid,
    ):
        raise ValueError(
            "CT-ID muss numerisch sein."
        )

    cfg["ctid"] = ctid

    db_path = str(
        cfg.get("db_path")
        or "/opt/pihole/etc-pihole/pihole-FTL.db"
    ).strip()

    if (
        not db_path.startswith("/")
        or ".." in Path(db_path).parts
        or len(db_path) > 220
        or "\n" in db_path
        or "\r" in db_path
    ):
        raise ValueError(
            "FTL-Datenbankpfad ist ungültig."
        )

    cfg["db_path"] = db_path

    try:
        hours = int(
            cfg.get("hours", 24)
        )
    except Exception as exc:
        raise ValueError(
            "Zeitraum muss eine Zahl sein."
        ) from exc

    if not 1 <= hours <= 168:
        raise ValueError(
            "Zeitraum muss zwischen 1 und 168 Stunden liegen."
        )

    cfg["hours"] = hours
    cfg["version"] = 1

    return cfg


def read_config():
    try:
        data = json.loads(
            CONFIG.read_text(
                encoding="utf-8"
            )
        )
    except Exception:
        data = {}

    return merge_config(
        data
    )


def run(args, timeout=10):
    try:
        return subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except Exception as exc:
        return subprocess.CompletedProcess(
            args=args,
            returncode=125,
            stdout="",
            stderr=str(exc),
        )


def detect_ct(cfg):
    if cfg["mode"] == "ctid":
        ctid = cfg["ctid"]

        if not ctid:
            raise RuntimeError(
                "Feste CT-ID ist ausgewählt, aber keine CT-ID eingetragen."
            )

        conf = Path(
            f"/etc/pve/lxc/{ctid}.conf"
        )

        if not conf.is_file():
            raise RuntimeError(
                f"LXC CT {ctid} wurde nicht gefunden."
            )

        return ctid

    lxc_dir = Path(
        "/etc/pve/lxc"
    )

    if not lxc_dir.is_dir():
        raise RuntimeError(
            "Proxmox LXC-Konfiguration wurde nicht gefunden."
        )

    wanted = cfg["hostname"].lower()

    for conf in sorted(
        lxc_dir.glob("*.conf")
    ):
        try:
            content = conf.read_text(
                encoding="utf-8",
                errors="ignore",
            )
        except Exception:
            continue

        match = re.search(
            r"(?m)^hostname:\s*(\S+)\s*$",
            content,
        )

        if (
            match
            and match.group(1).lower() == wanted
        ):
            return conf.stem

    raise RuntimeError(
        f"Kein LXC mit Hostname '{cfg['hostname']}' gefunden."
    )


def ct_ip(ctid):
    result = run(
        [
            PCT,
            "config",
            ctid,
        ],
        timeout=6,
    )

    if result.returncode != 0:
        return ""

    match = re.search(
        r"(?m)^net\d+:\s.*?\bip=([^,/\s]+)",
        result.stdout,
    )

    if not match:
        return ""

    value = match.group(1)

    if value in {
        "dhcp",
        "manual",
    }:
        return ""

    return value


def query_stats(cfg, ctid):
    status = run(
        [
            PCT,
            "status",
            ctid,
        ],
        timeout=5,
    )

    if (
        status.returncode != 0
        or "status: running" not in status.stdout.lower()
    ):
        raise RuntimeError(
            f"Pi-hole LXC CT {ctid} läuft nicht."
        )

    db_path = cfg["db_path"]

    ready = run(
        [
            PCT,
            "exec",
            ctid,
            "--",
            "sqlite3",
            "-readonly",
            db_path,
            "SELECT name FROM sqlite_master WHERE name='queries';",
        ],
        timeout=8,
    )

    if (
        ready.returncode != 0
        or ready.stdout.strip() != "queries"
    ):
        raise RuntimeError(
            "Pi-hole FTL-Datenbank ist noch nicht initialisiert. "
            "Bitte Pi-hole vollständig starten lassen und erneut testen."
        )

    seconds = (
        int(cfg["hours"])
        * 3600
    )

    sql = (
        "SELECT "
        "COUNT(*),"
        "COALESCE(SUM(CASE WHEN status IN "
        "(1,4,5,6,7,8,9,10,11,15,16,18) "
        "THEN 1 ELSE 0 END),0) "
        "FROM queries "
        f"WHERE timestamp >= strftime('%s','now') - {seconds};"
    )

    result = run(
        [
            PCT,
            "exec",
            ctid,
            "--",
            "sqlite3",
            "-readonly",
            "-separator",
            "|",
            db_path,
            sql,
        ],
        timeout=12,
    )

    if result.returncode != 0:
        detail = (
            result.stderr.strip()
            or result.stdout.strip()
            or "sqlite3-Abfrage fehlgeschlagen."
        )

        raise RuntimeError(
            detail
        )

    raw = ""

    for line in result.stdout.splitlines():
        if "|" in line:
            raw = line.strip()

    if not raw:
        raise RuntimeError(
            "Pi-hole FTL-Datenbank lieferte keine Statistik."
        )

    parts = raw.split("|")

    if len(parts) != 2:
        raise RuntimeError(
            "Unerwartetes Ergebnis der Pi-hole Statistik."
        )

    total = int(
        parts[0]
    )

    blocked = int(
        parts[1]
    )

    percent = (
        round(
            blocked * 100.0 / total,
            2,
        )
        if total > 0
        else 0.0
    )

    return {
        "queries_total": total,
        "queries_blocked": blocked,
        "blocked_percent": percent,
    }


def perform(cfg):
    result = {
        "ok": False,
        "enabled": cfg["enabled"],
        "mode": cfg["mode"],
        "hostname": cfg["hostname"],
        "configured_ctid": cfg["ctid"],
        "db_path": cfg["db_path"],
        "hours": cfg["hours"],
        "ctid": "",
        "ip": "",
        "running": False,
        "queries_total": None,
        "queries_blocked": None,
        "blocked_percent": None,
    }

    if not cfg["enabled"]:
        result["ok"] = True
        result["message"] = "Pi-hole Dashboard-Datenquelle ist deaktiviert."
        return result

    ctid = detect_ct(
        cfg
    )

    result["ctid"] = ctid
    result["ip"] = ct_ip(
        ctid
    )

    status = run(
        [
            PCT,
            "status",
            ctid,
        ],
        timeout=5,
    )

    result["running"] = (
        status.returncode == 0
        and "status: running" in status.stdout.lower()
    )

    stats = query_stats(
        cfg,
        ctid,
    )

    result.update(
        stats
    )

    result["ok"] = True
    result["message"] = "Pi-hole Statistik erfolgreich gelesen."

    return result


def main():
    command = (
        sys.argv[1]
        if len(sys.argv) > 1
        else "test"
    )

    try:
        if command == "test":
            cfg = read_config()

        elif command == "test-stdin":
            raw = sys.stdin.read()

            try:
                payload = json.loads(
                    raw or "{}"
                )
            except Exception as exc:
                raise ValueError(
                    "Ungültige JSON-Konfiguration."
                ) from exc

            cfg = merge_config(
                payload
            )

        else:
            raise ValueError(
                "Unbekannter Helper-Befehl."
            )

        result = perform(
            cfg
        )

        print(
            json.dumps(
                result,
                ensure_ascii=False,
            )
        )

        return 0 if result.get("ok") else 1

    except Exception as exc:
        print(
            json.dumps(
                {
                    "ok": False,
                    "error": str(exc),
                },
                ensure_ascii=False,
            )
        )

        return 1


if __name__ == "__main__":
    raise SystemExit(
        main()
    )
PYHELPER

chmod 755 "$HELPER"
chown root:root "$HELPER"

python3 -m py_compile "$HELPER"

# ---------------------------------------------------------------------------
# 2. Default config
# ---------------------------------------------------------------------------

if [[ ! -f "$CONFIG" ]]; then
    cat > "$CONFIG" <<'JSON'
{
  "version": 1,
  "enabled": true,
  "mode": "auto",
  "hostname": "pihole",
  "ctid": "",
  "db_path": "/opt/pihole/etc-pihole/pihole-FTL.db",
  "hours": 24
}
JSON
fi

chown pve-monitor:pve-monitor "$CONFIG"
chmod 640 "$CONFIG"

# ---------------------------------------------------------------------------
# 3. sudoers for protected dashboard test
# ---------------------------------------------------------------------------

cat > "$SUDOERS" <<EOF
pve-monitor ALL=(root) NOPASSWD: $HELPER
EOF

chmod 440 "$SUDOERS"
chown root:root "$SUDOERS"

visudo -cf "$SUDOERS"

# ---------------------------------------------------------------------------
# 4. Collector uses central Pi-hole config/helper
# ---------------------------------------------------------------------------

python3 - "$COLLECTOR" <<'PY'
from pathlib import Path
import py_compile
import re
import sys

path = Path(
    sys.argv[1]
)

src = path.read_text(
    encoding="utf-8"
)

MARKER = "PVE_PIHOLE_COLLECTOR_SETTINGS_V78"

if MARKER not in src:
    pattern = re.compile(
        r'def pihole_stats\(\):\n'
        r'.*?\n\n'
        r'(?=def main\(\):)',
        re.S,
    )

    match = pattern.search(
        src
    )

    if not match:
        raise SystemExit(
            "FEHLER: pihole_stats() wurde im Collector nicht gefunden."
        )

    replacement = r'''def pihole_stats():
    # PVE_PIHOLE_COLLECTOR_SETTINGS_V78
    # Quelle/Zeitfenster werden zentral über das Dashboard konfiguriert.
    try:
        config_path = Path(
            "/var/lib/pve-sensor-dashboard-web/pihole-source.json"
        )

        try:
            config = json.loads(
                config_path.read_text(
                    encoding="utf-8"
                )
            )
        except Exception:
            config = {}

        if (
            isinstance(config, dict)
            and config.get("enabled") is False
        ):
            return None, None, None

        raw = run_text(
            [
                "/usr/local/sbin/pve-dashboard-pihole-helper",
                "test",
            ],
            timeout=14,
        )

        if not raw:
            return None, None, None

        data = json.loads(
            raw.splitlines()[-1]
        )

        if not data.get("ok"):
            return None, None, None

        total = data.get(
            "queries_total"
        )

        blocked = data.get(
            "queries_blocked"
        )

        percent = data.get(
            "blocked_percent"
        )

        if total is None or blocked is None:
            return None, None, None

        return (
            int(total),
            int(blocked),
            float(percent or 0.0),
        )

    except Exception:
        return None, None, None


'''

    src = (
        src[:match.start()]
        + replacement
        + src[match.end():]
    )

tmp = path.with_suffix(
    ".py.pihole-v78"
)

tmp.write_text(
    src,
    encoding="utf-8",
)

py_compile.compile(
    str(tmp),
    doraise=True,
)

tmp.replace(
    path
)

print("[OK] Collector liest Pi-hole Konfiguration V78.")
PY

chown root:root "$COLLECTOR"
chmod 644 "$COLLECTOR"

# ---------------------------------------------------------------------------
# 5. Web backend
# ---------------------------------------------------------------------------

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import sys

path = Path(
    sys.argv[1]
)

app = path.read_text(
    encoding="utf-8"
)

MARKER = "# PVE_PIHOLE_SETTINGS_API_V78"

if MARKER not in app:
    route_anchor = '@app.post("/api/ups/settings/read")\n'

    if route_anchor not in app:
        raise SystemExit(
            "FEHLER: API-Einfügepunkt vor UPS-Settings fehlt."
        )

    code = r'''
# PVE_PIHOLE_SETTINGS_API_V78
PIHOLE_SETTINGS_FILE_V78 = Path(
    "/var/lib/pve-sensor-dashboard-web/pihole-source.json"
)

PIHOLE_HELPER_V78 = (
    "/usr/local/sbin/pve-dashboard-pihole-helper"
)


def _pihole_settings_default_v78():
    return {
        "version": 1,
        "enabled": True,
        "mode": "auto",
        "hostname": "pihole",
        "ctid": "",
        "db_path": "/opt/pihole/etc-pihole/pihole-FTL.db",
        "hours": 24,
    }


def _pihole_settings_read_v78():
    cfg = _pihole_settings_default_v78()

    try:
        stored = json.loads(
            PIHOLE_SETTINGS_FILE_V78.read_text(
                encoding="utf-8"
            )
        )

        if isinstance(stored, dict):
            cfg.update(
                stored
            )
    except Exception:
        pass

    return _pihole_settings_from_payload_v78(
        cfg,
        base=_pihole_settings_default_v78(),
    )


def _pihole_settings_from_payload_v78(
    payload,
    base=None,
):
    base = (
        dict(base)
        if isinstance(base, dict)
        else _pihole_settings_default_v78()
    )

    enabled_raw = payload.get(
        "enabled",
        base.get("enabled", True),
    )

    if isinstance(enabled_raw, str):
        enabled = (
            enabled_raw.strip().lower()
            in ("1", "true", "yes", "ja", "on")
        )
    else:
        enabled = bool(
            enabled_raw
        )

    mode = str(
        payload.get(
            "mode",
            base.get("mode", "auto"),
        )
        or "auto"
    ).strip().lower()

    if mode not in (
        "auto",
        "ctid",
    ):
        raise ValueError(
            "Pi-hole Quelle muss Auto oder feste CT-ID sein."
        )

    hostname = str(
        payload.get(
            "hostname",
            base.get("hostname", "pihole"),
        )
        or "pihole"
    ).strip()

    if not re.fullmatch(
        r"[A-Za-z0-9_.-]{1,63}",
        hostname,
    ):
        raise ValueError(
            "Pi-hole Hostname enthält ungültige Zeichen."
        )

    ctid = str(
        payload.get(
            "ctid",
            base.get("ctid", ""),
        )
        or ""
    ).strip()

    if ctid and not re.fullmatch(
        r"[0-9]{1,9}",
        ctid,
    ):
        raise ValueError(
            "Pi-hole CT-ID muss numerisch sein."
        )

    if (
        mode == "ctid"
        and not ctid
    ):
        raise ValueError(
            "Bei fester CT-ID muss eine CT-ID eingetragen sein."
        )

    db_path = str(
        payload.get(
            "db_path",
            base.get(
                "db_path",
                "/opt/pihole/etc-pihole/pihole-FTL.db",
            ),
        )
        or "/opt/pihole/etc-pihole/pihole-FTL.db"
    ).strip()

    if (
        not db_path.startswith("/")
        or ".." in Path(db_path).parts
        or len(db_path) > 220
        or "\n" in db_path
        or "\r" in db_path
    ):
        raise ValueError(
            "Pi-hole FTL-Datenbankpfad ist ungültig."
        )

    try:
        hours = int(
            payload.get(
                "hours",
                base.get("hours", 24),
            )
        )
    except Exception:
        raise ValueError(
            "Pi-hole Zeitraum muss eine Zahl sein."
        )

    if not 1 <= hours <= 168:
        raise ValueError(
            "Pi-hole Zeitraum muss zwischen 1 und 168 Stunden liegen."
        )

    return {
        "version": 1,
        "enabled": enabled,
        "mode": mode,
        "hostname": hostname,
        "ctid": ctid,
        "db_path": db_path,
        "hours": hours,
    }


def _pihole_helper_test_v78(settings):
    result = subprocess.run(
        [
            "sudo",
            "-n",
            PIHOLE_HELPER_V78,
            "test-stdin",
        ],
        input=json.dumps(
            settings,
            ensure_ascii=False,
        ),
        capture_output=True,
        text=True,
        timeout=16,
        check=False,
    )

    raw = (
        result.stdout.strip()
        or result.stderr.strip()
    )

    if not raw:
        raise RuntimeError(
            "Pi-hole Helper lieferte keine Antwort."
        )

    try:
        data = json.loads(
            raw.splitlines()[-1]
        )
    except Exception:
        raise RuntimeError(
            raw
        )

    if (
        result.returncode != 0
        or not data.get("ok")
    ):
        raise RuntimeError(
            data.get("error")
            or data.get("message")
            or "Pi-hole Test fehlgeschlagen."
        )

    return data


@app.post("/api/pihole/settings/read")
def pihole_settings_read_v78():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = _dashboard_code_check_v2(
        payload
    )

    if not allowed:
        return error

    return jsonify({
        "ok": True,
        "settings": _pihole_settings_read_v78(),
    })


@app.post("/api/pihole/settings/test")
def pihole_settings_test_v78():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = _dashboard_code_check_v2(
        payload
    )

    if not allowed:
        return error

    try:
        settings = _pihole_settings_from_payload_v78(
            payload,
            base=_pihole_settings_read_v78(),
        )

        result = _pihole_helper_test_v78(
            settings
        )

        return jsonify({
            "ok": True,
            "result": result,
        })

    except Exception as exc:
        return jsonify({
            "ok": False,
            "error": str(exc),
        }), 400


@app.post("/api/pihole/settings/save")
def pihole_settings_save_v78():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = _dashboard_code_check_v2(
        payload
    )

    if not allowed:
        return error

    try:
        settings = _pihole_settings_from_payload_v78(
            payload,
            base=_pihole_settings_read_v78(),
        )

        PIHOLE_SETTINGS_FILE_V78.parent.mkdir(
            parents=True,
            exist_ok=True,
        )

        temp = PIHOLE_SETTINGS_FILE_V78.with_suffix(
            ".tmp"
        )

        temp.write_text(
            json.dumps(
                settings,
                ensure_ascii=False,
                indent=2,
            ) + "\n",
            encoding="utf-8",
        )

        temp.chmod(
            0o640
        )

        temp.replace(
            PIHOLE_SETTINGS_FILE_V78
        )

        return jsonify({
            "ok": True,
            "settings": settings,
        })

    except Exception as exc:
        return jsonify({
            "ok": False,
            "error": str(exc),
        }), 400


'''

    app = app.replace(
        route_anchor,
        code + route_anchor,
        1,
    )

tmp = path.with_suffix(
    ".py.pihole-v78"
)

tmp.write_text(
    app,
    encoding="utf-8",
)

py_compile.compile(
    str(tmp),
    doraise=True,
)

tmp.replace(
    path
)

print("[OK] Pi-hole Settings API V78 eingebaut.")
PY

chown root:root "$APP"
chmod 644 "$APP"

# ---------------------------------------------------------------------------
# 6. Frontend
# ---------------------------------------------------------------------------

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(
    sys.argv[1]
)

html = path.read_text(
    encoding="utf-8"
)

MARKER = "PVE_PIHOLE_SETTINGS_UI_V78"

if MARKER not in html:
    # Tab between UPS and Layout.
    layout_tab = re.search(
        r'<button\b'
        r'(?=[^>]*id=["\']settingsHubTabLayout["\'])'
        r'.*?</button>',
        html,
        re.S | re.I,
    )

    if not layout_tab:
        raise SystemExit(
            "FEHLER: Layout-Reiter wurde nicht gefunden."
        )

    pihole_tab = r'''
      <button
        id="settingsHubTabPihole"
        class="settingsHubTab"
        type="button"
        role="tab"
        aria-selected="false"
        onclick="switchUnifiedSettingsTab('pihole')"
      >Pi-hole</button>
'''

    html = (
        html[:layout_tab.start()]
        + pihole_tab
        + html[layout_tab.start():]
    )

    layout_panel = re.search(
        r'<div\b'
        r'(?=[^>]*id=["\']settingsHubPanelLayout["\'])',
        html,
        re.I,
    )

    if not layout_panel:
        raise SystemExit(
            "FEHLER: Layout-Panel wurde nicht gefunden."
        )

    pihole_panel = r'''
    <div
      id="settingsHubPanelPihole"
      class="settingsHubPanel"
      role="tabpanel"
    >
      <div class="piholeSettingsV78">
        <p class="settingsNote">
          Hier wird nur die Pi-hole-Datenquelle der Dashboard-Kachel
          konfiguriert. Sichtbarkeit und Position der Kachel stellst du
          weiterhin unter <strong>Layout</strong> ein.
        </p>

        <div class="piholeToggleV78">
          <label>
            <input
              id="piholeEnabledV78"
              type="checkbox"
              checked
            >
            Pi-hole Statistik im Dashboard aktivieren
          </label>
        </div>

        <div class="formGrid">
          <div>
            <label for="piholeModeV78">Quelle</label>
            <select id="piholeModeV78">
              <option value="auto">
                LXC automatisch per Hostname erkennen
              </option>
              <option value="ctid">
                Feste LXC CT-ID
              </option>
            </select>
          </div>

          <div>
            <label for="piholeHoursV78">
              Zeitraum
            </label>
            <select id="piholeHoursV78">
              <option value="1">1 Stunde</option>
              <option value="6">6 Stunden</option>
              <option value="12">12 Stunden</option>
              <option value="24">24 Stunden</option>
              <option value="48">48 Stunden</option>
              <option value="72">72 Stunden</option>
              <option value="168">7 Tage</option>
            </select>
          </div>

          <div>
            <label for="piholeHostnameV78">
              LXC Hostname
            </label>
            <input
              id="piholeHostnameV78"
              type="text"
              maxlength="63"
              value="pihole"
            >
          </div>

          <div>
            <label for="piholeCtidV78">
              Feste CT-ID
            </label>
            <input
              id="piholeCtidV78"
              type="number"
              min="100"
              step="1"
              placeholder="z. B. 200"
            >
          </div>

          <div class="full">
            <label for="piholeDbPathV78">
              Pi-hole FTL-Datenbank im LXC
            </label>
            <input
              id="piholeDbPathV78"
              type="text"
              value="/opt/pihole/etc-pihole/pihole-FTL.db"
            >
          </div>
        </div>

        <div
          id="piholeTestResultV78"
          class="piholeStatusV78"
        >
          Noch nicht getestet.
        </div>

        <div
          id="piholeMessageV78"
          class="msg"
        ></div>

        <div class="modalButtons piholeButtonsV78">
          <button
            type="button"
            onclick="testPiholeSettingsV78()"
          >
            Verbindung testen
          </button>

          <button
            id="piholeSaveButtonV78"
            type="button"
            onclick="savePiholeSettingsV78()"
          >
            Speichern & anwenden
          </button>
        </div>
      </div>
    </div>
'''

    html = (
        html[:layout_panel.start()]
        + pihole_panel
        + "\n"
        + html[layout_panel.start():]
    )

    css = r'''
/* PVE_PIHOLE_SETTINGS_UI_V78 */
.piholeSettingsV78{
  width:100%;
}
.piholeToggleV78{
  margin:10px 0 14px;
  padding:10px 12px;
  border:1px solid var(--line);
  border-radius:10px;
  background:#0a1320;
}
.piholeToggleV78 label{
  display:flex;
  align-items:center;
  gap:8px;
  color:#eef5ff;
  font-size:12px;
  font-weight:750;
}
.piholeToggleV78 input{
  width:auto;
  margin:0;
}
.piholeStatusV78{
  margin-top:14px;
  padding:11px 12px;
  border:1px solid #2a405a;
  border-radius:10px;
  background:#09131f;
  color:#aebed3;
  font-size:12px;
  line-height:1.55;
  white-space:pre-line;
}
.piholeStatusV78.ok{
  border-color:#2e6244;
}
.piholeStatusV78.err{
  border-color:#7f3840;
}
.piholeButtonsV78{
  margin-top:12px;
  padding-top:12px;
  border-top:1px solid var(--line);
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
/* PVE_PIHOLE_SETTINGS_UI_V78 */

let piholeSettingsV78=null;

function piholeMessageV78(
  text,
  kind=''
){
  const el=$(
    'piholeMessageV78'
  );

  if(!el)return;

  el.textContent=text;
  el.className=
    `msg ${kind}`.trim();
}

function piholeResultV78(
  text,
  kind=''
){
  const el=$(
    'piholeTestResultV78'
  );

  if(!el)return;

  el.textContent=text;
  el.className=
    `piholeStatusV78 ${kind}`.trim();
}

function piholePayloadV78(){
  return {
    code:settingsSessionCode,
    enabled:
      $('piholeEnabledV78')?.checked
      ??true,
    mode:
      $('piholeModeV78')?.value
      ||'auto',
    hostname:
      $('piholeHostnameV78')?.value
      ||'pihole',
    ctid:
      $('piholeCtidV78')?.value
      ||'',
    db_path:
      $('piholeDbPathV78')?.value
      ||'/opt/pihole/etc-pihole/pihole-FTL.db',
    hours:Number(
      $('piholeHoursV78')?.value
      ||24
    )
  };
}

function applyPiholeSettingsV78(
  settings
){
  piholeSettingsV78=settings||{};

  $('piholeEnabledV78').checked=
    settings.enabled!==false;

  $('piholeModeV78').value=
    settings.mode||'auto';

  $('piholeHostnameV78').value=
    settings.hostname||'pihole';

  $('piholeCtidV78').value=
    settings.ctid||'';

  $('piholeDbPathV78').value=
    settings.db_path
    ||'/opt/pihole/etc-pihole/pihole-FTL.db';

  $('piholeHoursV78').value=
    String(
      settings.hours||24
    );

  updatePiholeModeV78();
}

function updatePiholeModeV78(){
  const fixed=
    $('piholeModeV78')?.value
    ==='ctid';

  if($('piholeCtidV78')){
    $('piholeCtidV78').disabled=
      !fixed;
  }

  if($('piholeHostnameV78')){
    $('piholeHostnameV78').disabled=
      fixed;
  }
}

async function loadPiholeSettingsV78(){
  if(!settingsSessionCode){
    return;
  }

  piholeMessageV78(
    'Pi-hole Einstellungen werden geladen ...'
  );

  try{
    const data=await getJSON(
      '/api/pihole/settings/read',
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

    applyPiholeSettingsV78(
      data.settings
    );

    piholeMessageV78(
      '',
      ''
    );

  }catch(e){
    piholeMessageV78(
      e.message,
      'err'
    );
  }
}

function renderPiholeTestV78(
  result
){
  if(result.enabled===false){
    piholeResultV78(
      'Pi-hole Dashboard-Datenquelle ist deaktiviert.',
      'ok'
    );
    return;
  }

  const total=
    result.queries_total==null
      ? '–'
      : Number(
          result.queries_total
        ).toLocaleString('de-DE');

  const blocked=
    result.queries_blocked==null
      ? '–'
      : Number(
          result.queries_blocked
        ).toLocaleString('de-DE');

  const pct=
    result.blocked_percent==null
      ? '–'
      : Number(
          result.blocked_percent
        ).toLocaleString(
          'de-DE',
          {
            minimumFractionDigits:1,
            maximumFractionDigits:2
          }
        )+' %';

  piholeResultV78(
    `Verbindung OK
CT: ${result.ctid||'–'} · IP: ${result.ip||'–'}
LXC: ${result.running?'läuft':'nicht aktiv'}
Zeitraum: ${result.hours||'–'} h
Anfragen: ${total}
Geblockt: ${blocked} (${pct})
DB: ${result.db_path||'–'}`,
    'ok'
  );
}

async function testPiholeSettingsV78(){
  if(!settingsSessionCode){
    return requestSettingsUnlock(
      'links'
    );
  }

  piholeMessageV78(
    'Pi-hole Verbindung wird getestet ...'
  );

  piholeResultV78(
    'Test läuft ...'
  );

  try{
    const data=await getJSON(
      '/api/pihole/settings/test',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify(
          piholePayloadV78()
        )
      }
    );

    renderPiholeTestV78(
      data.result
    );

    piholeMessageV78(
      'Test erfolgreich.',
      'ok'
    );

  }catch(e){
    piholeResultV78(
      e.message,
      'err'
    );

    piholeMessageV78(
      'Pi-hole Test fehlgeschlagen.',
      'err'
    );
  }
}

async function savePiholeSettingsV78(){
  if(!settingsSessionCode){
    return requestSettingsUnlock(
      'links'
    );
  }

  const button=$(
    'piholeSaveButtonV78'
  );

  if(button){
    button.disabled=true;
  }

  piholeMessageV78(
    'Pi-hole Einstellungen werden gespeichert ...'
  );

  try{
    const data=await getJSON(
      '/api/pihole/settings/save',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify(
          piholePayloadV78()
        )
      }
    );

    applyPiholeSettingsV78(
      data.settings
    );

    piholeMessageV78(
      'Gespeichert. Der Collector übernimmt die Einstellung beim nächsten Lauf.',
      'ok'
    );

    await testPiholeSettingsV78();

  }catch(e){
    piholeMessageV78(
      e.message,
      'err'
    );

  }finally{
    if(button){
      button.disabled=false;
    }
  }
}

$('piholeModeV78')?.addEventListener(
  'change',
  updatePiholeModeV78
);

const piholeLegacySwitchUnifiedSettingsTabV78=
  typeof switchUnifiedSettingsTab==='function'
    ? switchUnifiedSettingsTab
    : null;

switchUnifiedSettingsTab=async function(tab){
  if(tab==='pihole'){
    if(!settingsSessionCode){
      return requestSettingsUnlock(
        'links'
      );
    }

    [
      'settingsHubTabLinks',
      'settingsHubTabCategories',
      'settingsHubTabUps',
      'settingsHubTabLayout',
      'settingsHubTabDashboard'
    ].forEach(id=>{
      const el=$(id);

      if(!el)return;

      el.classList.remove(
        'active'
      );

      el.setAttribute(
        'aria-selected',
        'false'
      );
    });

    [
      'settingsHubPanelLinks',
      'settingsHubPanelCategories',
      'settingsHubPanelUps',
      'settingsHubPanelLayout',
      'settingsHubPanelDashboard'
    ].forEach(id=>{
      $(id)?.classList.remove(
        'active'
      );
    });

    $('settingsHubTabPihole')?.classList.add(
      'active'
    );

    $('settingsHubTabPihole')?.setAttribute(
      'aria-selected',
      'true'
    );

    $('settingsHubPanelPihole')?.classList.add(
      'active'
    );

    await loadPiholeSettingsV78();

    return;
  }

  $('settingsHubTabPihole')?.classList.remove(
    'active'
  );

  $('settingsHubTabPihole')?.setAttribute(
    'aria-selected',
    'false'
  );

  $('settingsHubPanelPihole')?.classList.remove(
    'active'
  );

  if(piholeLegacySwitchUnifiedSettingsTabV78){
    return await piholeLegacySwitchUnifiedSettingsTabV78(
      tab
    );
  }
};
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

required = [
    MARKER,
    'id="settingsHubTabPihole"',
    'id="settingsHubPanelPihole"',
    'id="piholeEnabledV78"',
    'id="piholeModeV78"',
    'id="piholeHoursV78"',
    'id="piholeHostnameV78"',
    'id="piholeCtidV78"',
    'id="piholeDbPathV78"',
    'loadPiholeSettingsV78',
    'testPiholeSettingsV78',
    'savePiholeSettingsV78',
]

for marker in required:
    if marker not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Marker fehlt: {marker}"
        )

print("[OK] Pi-hole Reiter und Oberfläche V78 eingebaut.")
PY

chown root:root "$INDEX"
chmod 644 "$INDEX"

# ---------------------------------------------------------------------------
# 7. Validate
# ---------------------------------------------------------------------------

python3 -m py_compile \
    "$COLLECTOR" \
    "$APP" \
    "$HELPER"

grep -Fq "PVE_PIHOLE_COLLECTOR_SETTINGS_V78" "$COLLECTOR"
grep -Fq "PVE_PIHOLE_SETTINGS_API_V78" "$APP"
grep -Fq "PVE_PIHOLE_SETTINGS_UI_V78" "$INDEX"
grep -Fq 'id="settingsHubTabPihole"' "$INDEX"

systemctl restart pve-sensor-web.service
systemctl start pve-sensor-collector.service 2>/dev/null || true

nginx -t
systemctl reload nginx

sleep 3

echo
echo "===== PI-HOLE TEST MIT AKTUELLER KONFIGURATION ====="

"$HELPER" test |
python3 -m json.tool || true

trap - ERR

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Dashboard:"
echo "  Einstellungen"
echo "  -> Webseitenverwaltung"
echo "  -> Kategorien"
echo "  -> USV"
echo "  -> Pi-hole"
echo "  -> Layout"
echo "  -> Dashboard"
echo
echo "Konfiguration:"
echo "  $CONFIG"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
