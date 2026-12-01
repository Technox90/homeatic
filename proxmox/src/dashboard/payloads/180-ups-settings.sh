#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-usv-einstellungen-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-usv-einstellungen-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-usv-einstellungen-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
WEB_DIR="/var/lib/pve-sensor-dashboard-web"
UPS_CONFIG="${WEB_DIR}/ups-source.json"
OLD_UPS_CONFIG="/etc/pve-sensor-dashboard/ups-source.json"

BACKUP="/home/backups/pve-dashboard-usv-einstellungen-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP fehlt."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX fehlt."
    exit 1
}

grep -Fq "PVE_DASHBOARD_UPS_CARD_V1" "$APP" || {
    echo "FEHLER: Die USV-Karte ist noch nicht installiert."
    exit 1
}

echo "============================================================"
echo " DASHBOARD - USV EINSTELLUNGEN + EINMALIGE ENTSPERRUNG"
echo "============================================================"
echo
echo "Neu:"
echo "  - Einstellungen erst nach Sicherheitscode sichtbar"
echo "  - Code nur einmal pro geöffnetem Einstellungsfenster"
echo "  - danach Links/Kategorien/Dashboard/USV ohne erneute Code-Eingabe"
echo "  - USV-Reiter mit PVE-UPS API oder direkter NUT-Abfrage"
echo "  - V63: re/shlex/socket Runtime-Imports werden immer geprüft"
echo "  - aktuelle Werte bereits vorausgefüllt"
echo "  - USV testen und verfügbare Messwerte anzeigen"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP" "$WEB_DIR"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
[[ -f "$UPS_CONFIG" ]] && cp -a "$UPS_CONFIG" "$BACKUP/ups-source.json"
[[ -f "$OLD_UPS_CONFIG" ]] && cp -a "$OLD_UPS_CONFIG" "$BACKUP/ups-source-old.json"

rollback() {
    echo
    echo "============================================================"
    echo " AUTOMATISCHES ROLLBACK"
    echo "============================================================"

    cp -a "$BACKUP/app.py" "$APP"
    cp -a "$BACKUP/index.html" "$INDEX"

    if [[ -f "$BACKUP/ups-source.json" ]]; then
        cp -a "$BACKUP/ups-source.json" "$UPS_CONFIG"
    else
        rm -f "$UPS_CONFIG"
    fi

    chown root:root "$APP" "$INDEX"
    chmod 644 "$APP" "$INDEX"

    [[ -f "$UPS_CONFIG" ]] && {
        chown pve-monitor:pve-monitor "$UPS_CONFIG" 2>/dev/null || true
        chmod 600 "$UPS_CONFIG"
    }

    systemctl restart pve-sensor-web.service || true
    systemctl restart nginx || true

    echo "Vorheriger Stand wiederhergestellt."
    echo "Backup: $BACKUP"
}

trap 'echo "FEHLER in Zeile $LINENO"; rollback' ERR

echo
echo "===== 1. USV-KONFIGURATION MIGRIEREN ====="

# Web-Verzeichnis gehört bereits dem Dashboard-Benutzer. Sicherstellen, dass
# atomare Konfigurationswrites aus app.py möglich bleiben.
chown pve-monitor:pve-monitor "$WEB_DIR" 2>/dev/null || true
chmod 700 "$WEB_DIR"

python3 - "$UPS_CONFIG" "$OLD_UPS_CONFIG" <<'PY'
from pathlib import Path
from urllib.parse import urlparse
import json
import sys

new_path = Path(sys.argv[1])
old_path = Path(sys.argv[2])

default = {
    "version": 2,
    "mode": "pveups",
    "display_name": "NAS",
    "status_url": "http://192.168.178.111/api/status",
    "pveups": {
        "scheme": "http",
        "host": "192.168.178.111",
        "port": 80,
        "path": "/api/status",
        "timeout": 4,
    },
    "nut": {
        "host": "192.168.178.20",
        "port": 3493,
        "ups_name": "ups",
        "username": "",
        "password": "",
        "timeout": 3,
    },
}

def merge(dst, src):
    if not isinstance(src, dict):
        return

    for key, value in src.items():
        if (
            key in dst
            and isinstance(dst[key], dict)
            and isinstance(value, dict)
        ):
            merge(dst[key], value)
        else:
            dst[key] = value

existing = None

for candidate in (new_path, old_path):
    try:
        data = json.loads(
            candidate.read_text(encoding="utf-8")
        )
    except Exception:
        continue

    if isinstance(data, dict):
        existing = data
        break

if existing:
    # Alte V1-Datei hatte vor allem status_url/display_name.
    status_url = str(
        existing.get("status_url") or ""
    ).strip()

    merge(default, existing)

    if status_url.startswith(("http://", "https://")):
        parsed = urlparse(status_url)

        if parsed.hostname:
            default["pveups"]["scheme"] = parsed.scheme
            default["pveups"]["host"] = parsed.hostname
            default["pveups"]["port"] = (
                parsed.port
                or (443 if parsed.scheme == "https" else 80)
            )
            default["pveups"]["path"] = parsed.path or "/api/status"

            if parsed.query:
                default["pveups"]["path"] += "?" + parsed.query

def build_status_url(cfg):
    p = cfg["pveups"]
    scheme = str(p.get("scheme") or "http")
    host = str(p.get("host") or "192.168.178.111")
    port = int(p.get("port") or (443 if scheme == "https" else 80))
    path = str(p.get("path") or "/api/status")

    if not path.startswith("/"):
        path = "/" + path

    default_port = 443 if scheme == "https" else 80
    port_text = "" if port == default_port else f":{port}"

    return f"{scheme}://{host}{port_text}{path}"

default["status_url"] = build_status_url(default)
default["version"] = 2

new_path.parent.mkdir(
    parents=True,
    exist_ok=True,
)

tmp = new_path.with_suffix(".tmp")

tmp.write_text(
    json.dumps(
        default,
        ensure_ascii=False,
        indent=2,
    ) + "\n",
    encoding="utf-8",
)

tmp.chmod(0o600)
tmp.replace(new_path)

print("Aktive USV-Konfiguration:")
print(json.dumps({
    "mode": default["mode"],
    "display_name": default["display_name"],
    "pveups": default["pveups"],
    "nut": {
        **default["nut"],
        "password": "***" if default["nut"].get("password") else "",
    },
}, ensure_ascii=False, indent=2))
PY

chown pve-monitor:pve-monitor "$UPS_CONFIG"
chmod 600 "$UPS_CONFIG"

echo
echo "===== 2. BACKEND ERWEITERN ====="

python3 - "$APP" <<'PY'
from pathlib import Path
import py_compile
import re
import sys

path = Path(sys.argv[1])
app = path.read_text(encoding="utf-8")

MARKER = "# PVE_UPS_SETTINGS_V2"

# V63:
# Diese Imports müssen auch bei bereits gepatchten Dashboards vorhanden sein.
# Frühere Versionen haben den Importblock nur ausgeführt, solange der
# PVE_UPS_SETTINGS_V2-Marker noch fehlte. Dadurch konnte bei späteren Läufen
# re.fullmatch() mit "name 're' is not defined" abbrechen.
required_runtime_imports = (
    "re",
    "shlex",
    "socket",
)

missing_runtime_imports = [
    module
    for module in required_runtime_imports
    if f"import {module}\n" not in app
]

if missing_runtime_imports:
    import_block = "".join(
        f"import {module}\n"
        for module in missing_runtime_imports
    )

    for anchor in (
        "import sqlite3\n",
        "import json\n",
        "from pathlib import Path\n",
    ):
        if anchor in app:
            app = app.replace(
                anchor,
                anchor + import_block,
                1,
            )
            break
    else:
        app = import_block + app

if MARKER not in app:
    # Direkt vor dem bestehenden /api/ups-Endpoint. So überschreiben die
    # V2-Funktionen die alten V1-Helfer ohne die stabile Karte zu ersetzen.
    route_anchor = '@app.get("/api/ups")\ndef ups_status():\n'

    if route_anchor not in app:
        raise SystemExit(
            "FEHLER: /api/ups wurde nicht gefunden."
        )

    code = r'''
# PVE_UPS_SETTINGS_V2
UPS_SETTINGS_FILE_V2 = Path(
    "/var/lib/pve-sensor-dashboard-web/ups-source.json"
)

# Auch die alten V1-Helfer sollen ab jetzt dieselbe Datei sehen.
UPS_SOURCE_FILE = UPS_SETTINGS_FILE_V2


def _ups_settings_default_v2():
    return {
        "version": 2,
        "mode": "pveups",
        "display_name": "NAS",
        "status_url": "http://192.168.178.111/api/status",
        "pveups": {
            "scheme": "http",
            "host": "192.168.178.111",
            "port": 80,
            "path": "/api/status",
            "timeout": 4,
        },
        "nut": {
            "host": "192.168.178.20",
            "port": 3493,
            "ups_name": "ups",
            "username": "",
            "password": "",
            "timeout": 3,
        },
    }


def _ups_settings_merge_v2(dst, src):
    if not isinstance(src, dict):
        return dst

    for key, value in src.items():
        if (
            key in dst
            and isinstance(dst[key], dict)
            and isinstance(value, dict)
        ):
            _ups_settings_merge_v2(
                dst[key],
                value,
            )
        else:
            dst[key] = value

    return dst


def _ups_build_status_url_v2(settings):
    p = settings["pveups"]
    scheme = str(
        p.get("scheme")
        or "http"
    ).lower()

    host = str(
        p.get("host")
        or "192.168.178.111"
    ).strip()

    port = int(
        p.get("port")
        or (443 if scheme == "https" else 80)
    )

    path = str(
        p.get("path")
        or "/api/status"
    ).strip()

    if not path.startswith("/"):
        path = "/" + path

    default_port = 443 if scheme == "https" else 80
    port_text = "" if port == default_port else f":{port}"

    return (
        f"{scheme}://{host}{port_text}{path}"
    )


def _ups_settings_read_v2():
    data = _ups_settings_default_v2()

    try:
        stored = json.loads(
            UPS_SETTINGS_FILE_V2.read_text(
                encoding="utf-8"
            )
        )

        if isinstance(stored, dict):
            _ups_settings_merge_v2(
                data,
                stored,
            )
    except Exception:
        pass

    data["mode"] = (
        "nut"
        if str(data.get("mode")).lower() == "nut"
        else "pveups"
    )

    data["status_url"] = _ups_build_status_url_v2(
        data
    )

    return data


def ups_source_config():
    # Rückwärtskompatibilität für die V1-Normalisierung.
    cfg = _ups_settings_read_v2()

    return {
        "status_url": cfg["status_url"],
        "display_name": cfg["display_name"],
    }


def _ups_public_settings_v2(settings):
    data = json.loads(
        json.dumps(settings)
    )

    password = str(
        data.get("nut", {}).get("password")
        or ""
    )

    data["nut"]["password"] = ""
    data["nut"]["has_password"] = bool(password)

    return data


def _ups_validate_host_v2(value, label):
    value = str(
        value or ""
    ).strip()

    if (
        not value
        or len(value) > 253
        or any(ch.isspace() for ch in value)
        or "/" in value
    ):
        raise ValueError(
            f"{label}: ungültiger Host/IP-Wert."
        )

    return value


def _ups_validate_port_v2(value, label):
    try:
        value = int(value)
    except Exception:
        raise ValueError(
            f"{label}: Port muss eine Zahl sein."
        )

    if not 1 <= value <= 65535:
        raise ValueError(
            f"{label}: Port muss zwischen 1 und 65535 liegen."
        )

    return value


def _ups_validate_timeout_v2(value):
    try:
        value = int(value)
    except Exception:
        raise ValueError(
            "Zeitlimit muss eine Zahl sein."
        )

    if not 1 <= value <= 15:
        raise ValueError(
            "Zeitlimit muss zwischen 1 und 15 Sekunden liegen."
        )

    return value


def _ups_settings_from_payload_v2(payload, current=None):
    current = current or _ups_settings_read_v2()

    mode = str(
        payload.get("mode")
        or current.get("mode")
        or "pveups"
    ).strip().lower()

    if mode not in ("pveups", "nut"):
        raise ValueError(
            "Abrufart muss PVE-UPS API oder NUT direkt sein."
        )

    display_name = str(
        payload.get("display_name")
        or current.get("display_name")
        or "NAS"
    ).strip()

    if not display_name or len(display_name) > 40:
        raise ValueError(
            "Anzeigename muss 1 bis 40 Zeichen haben."
        )

    pve_current = current.get("pveups") or {}
    nut_current = current.get("nut") or {}

    scheme = str(
        payload.get("pveups_scheme")
        or pve_current.get("scheme")
        or "http"
    ).strip().lower()

    if scheme not in ("http", "https"):
        raise ValueError(
            "PVE-UPS Protokoll muss HTTP oder HTTPS sein."
        )

    pve_host = _ups_validate_host_v2(
        payload.get("pveups_host")
        or pve_current.get("host"),
        "PVE-UPS Host/IP",
    )

    pve_port = _ups_validate_port_v2(
        payload.get("pveups_port")
        or pve_current.get("port")
        or (443 if scheme == "https" else 80),
        "PVE-UPS",
    )

    pve_path = str(
        payload.get("pveups_path")
        or pve_current.get("path")
        or "/api/status"
    ).strip()

    if not pve_path.startswith("/"):
        pve_path = "/" + pve_path

    if (
        len(pve_path) > 200
        or "\n" in pve_path
        or "\r" in pve_path
    ):
        raise ValueError(
            "PVE-UPS API-Pfad ist ungültig."
        )

    pve_timeout = _ups_validate_timeout_v2(
        payload.get("pveups_timeout")
        or pve_current.get("timeout")
        or 4
    )

    nut_host = _ups_validate_host_v2(
        payload.get("nut_host")
        or nut_current.get("host"),
        "NUT Host/IP",
    )

    nut_port = _ups_validate_port_v2(
        payload.get("nut_port")
        or nut_current.get("port")
        or 3493,
        "NUT",
    )

    ups_name = str(
        payload.get("nut_ups_name")
        or nut_current.get("ups_name")
        or "ups"
    ).strip()

    if not re.fullmatch(
        r"[A-Za-z0-9_.:-]{1,64}",
        ups_name,
    ):
        raise ValueError(
            "NUT USV-Name enthält ungültige Zeichen."
        )

    username = str(
        payload.get("nut_username")
        if "nut_username" in payload
        else nut_current.get("username", "")
    ).strip()

    if (
        len(username) > 64
        or "\n" in username
        or "\r" in username
    ):
        raise ValueError(
            "NUT Benutzer ist ungültig."
        )

    new_password = payload.get("nut_password")

    if new_password is None:
        password = str(
            nut_current.get("password")
            or ""
        )
    else:
        new_password = str(new_password)

        if new_password:
            password = new_password
        elif bool(payload.get("nut_clear_password")):
            password = ""
        else:
            password = str(
                nut_current.get("password")
                or ""
            )

    if (
        len(password) > 128
        or "\n" in password
        or "\r" in password
    ):
        raise ValueError(
            "NUT Passwort ist ungültig."
        )

    nut_timeout = _ups_validate_timeout_v2(
        payload.get("nut_timeout")
        or nut_current.get("timeout")
        or 3
    )

    result = {
        "version": 2,
        "mode": mode,
        "display_name": display_name,
        "pveups": {
            "scheme": scheme,
            "host": pve_host,
            "port": pve_port,
            "path": pve_path,
            "timeout": pve_timeout,
        },
        "nut": {
            "host": nut_host,
            "port": nut_port,
            "ups_name": ups_name,
            "username": username,
            "password": password,
            "timeout": nut_timeout,
        },
    }

    result["status_url"] = _ups_build_status_url_v2(
        result
    )

    return result


def _dashboard_code_check_v2(payload):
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

    code = str(
        payload.get("code")
        or ""
    )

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
                    "Sicherheitscode ist falsch. "
                    f"Fehlversuch {fails}/{MAX_FAILS}."
                )
            }),
            403,
        )

    clear_failures(ip)

    return True, None


def _nut_unquote_v2(value):
    try:
        parts = shlex.split(
            value,
            posix=True,
        )

        return parts[0] if parts else ""
    except Exception:
        return value.strip().strip('"')


def _nut_query_v2(settings):
    cfg = settings["nut"]

    host = cfg["host"]
    port = int(cfg["port"])
    ups_name = cfg["ups_name"]
    username = cfg.get("username") or ""
    password = cfg.get("password") or ""
    timeout = int(cfg.get("timeout") or 3)

    values = {}

    with socket.create_connection(
        (host, port),
        timeout=timeout,
    ) as sock:
        sock.settimeout(timeout)

        reader = sock.makefile(
            "r",
            encoding="utf-8",
            errors="replace",
            newline="\n",
        )

        writer = sock.makefile(
            "w",
            encoding="utf-8",
            newline="\n",
        )

        def command(line):
            writer.write(line + "\n")
            writer.flush()
            return reader.readline().strip()

        if username:
            reply = command(
                f"USERNAME {username}"
            )

            if reply.startswith("ERR"):
                raise RuntimeError(
                    f"NUT USERNAME: {reply}"
                )

        if password:
            reply = command(
                f"PASSWORD {password}"
            )

            if reply.startswith("ERR"):
                raise RuntimeError(
                    f"NUT PASSWORD: {reply}"
                )

        writer.write(
            f"LIST VAR {ups_name}\n"
        )
        writer.flush()

        first = reader.readline().strip()

        if first.startswith("ERR"):
            raise RuntimeError(
                f"NUT LIST VAR: {first}"
            )

        if not first.startswith("BEGIN LIST VAR"):
            raise RuntimeError(
                f"Unerwartete NUT-Antwort: {first}"
            )

        while True:
            line = reader.readline()

            if not line:
                raise RuntimeError(
                    "NUT-Verbindung wurde während LIST VAR beendet."
                )

            line = line.strip()

            if line.startswith("END LIST VAR"):
                break

            prefix = f"VAR {ups_name} "

            if not line.startswith(prefix):
                continue

            rest = line[len(prefix):]

            if " " not in rest:
                continue

            key, raw_value = rest.split(
                " ",
                1,
            )

            values[key] = _nut_unquote_v2(
                raw_value
            )

    return values


def _nut_float_v2(values, *keys):
    for key in keys:
        value = values.get(key)

        if value in (None, ""):
            continue

        try:
            return float(value)
        except Exception:
            continue

    return None


def _nut_text_v2(values, *keys):
    for key in keys:
        value = str(
            values.get(key)
            or ""
        ).strip()

        if value:
            return value

    return None


def _nut_status_normalized_v2(settings):
    values = _nut_query_v2(
        settings
    )

    status = str(
        values.get("ups.status")
        or ""
    ).upper().split()

    power_source = "unknown"

    if "OB" in status:
        power_source = "battery"
    elif "BYPASS" in status:
        power_source = "bypass"
    elif "OL" in status:
        power_source = "mains"

    battery_status = (
        "low"
        if "LB" in status
        else "normal"
    )

    runtime_seconds = _nut_float_v2(
        values,
        "battery.runtime",
    )

    runtime_min = (
        runtime_seconds / 60.0
        if runtime_seconds is not None
        else None
    )

    manufacturer = _nut_text_v2(
        values,
        "device.mfr",
        "ups.mfr",
    )

    model = _nut_text_v2(
        values,
        "device.model",
        "ups.model",
    )

    temperature = _nut_float_v2(
        values,
        "ups.temperature",
        "battery.temperature",
    )

    normalized = {
        "ok": True,
        "configured": True,
        "reachable": True,
        "source_mode": "nut",
        "source_url": (
            f"nut://{settings['nut']['host']}:"
            f"{settings['nut']['port']}/"
            f"{settings['nut']['ups_name']}"
        ),
        "display_name": settings["display_name"],
        "name": settings["display_name"],
        "type": "nut",
        "manufacturer": manufacturer,
        "model": model,
        "last_poll": time.strftime(
            "%Y-%m-%dT%H:%M:%S%z"
        ),
        "power_source": power_source,
        "battery_status": battery_status,
        "runtime_remaining_min": runtime_min,
        "battery_charge_pct": _nut_float_v2(
            values,
            "battery.charge",
        ),
        "load_pct": _nut_float_v2(
            values,
            "ups.load",
        ),
        "input_voltage_v": _nut_float_v2(
            values,
            "input.voltage",
        ),
        "output_voltage_v": _nut_float_v2(
            values,
            "output.voltage",
        ),
        "battery_voltage_v": _nut_float_v2(
            values,
            "battery.voltage",
        ),
        "power_w": _nut_float_v2(
            values,
            "ups.realpower",
        ),
        "power_va": _nut_float_v2(
            values,
            "ups.power",
        ),
        "frequency_hz": _nut_float_v2(
            values,
            "input.frequency",
            "output.frequency",
        ),
        "temperature_c": temperature,
        "alarm": bool(
            set(status)
            & {"FSD", "LB", "RB", "OVER", "OFF"}
        ),
        "triggered": False,
        "error": None,
        "raw_values": {
            key: values[key]
            for key in sorted(values)
        },
    }

    return normalized


def _pveups_status_v2(settings):
    url = settings["status_url"]

    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "PVE-Hardware-Monitor/UPS-V2",
            "Accept": "application/json",
        },
    )

    timeout = int(
        settings["pveups"].get("timeout")
        or 4
    )

    with urllib.request.urlopen(
        req,
        timeout=timeout,
    ) as response:
        raw = response.read(
            1024 * 1024
        )

    payload = json.loads(
        raw.decode(
            "utf-8",
            "replace",
        )
    )

    if not isinstance(payload, dict):
        raise ValueError(
            "PVE-UPS Antwort ist kein JSON-Objekt."
        )

    normalized = _normalize_ups_snapshot(
        payload,
        {
            "status_url": url,
            "display_name": settings["display_name"],
        },
    )

    normalized["source_mode"] = "pveups"

    # Zusätzliche Werte finden, sofern die jeweilige PVE-UPS-Version
    # sie im normalisierten oder Raw-Status mitliefert.
    lookup = (
        ("input_voltage_v", (
            "input_voltage",
            "input.voltage",
            "input_voltage_v",
        )),
        ("output_voltage_v", (
            "output_voltage",
            "output.voltage",
            "output_voltage_v",
        )),
        ("battery_voltage_v", (
            "battery_voltage",
            "battery.voltage",
            "battery_voltage_v",
        )),
        ("power_w", (
            "realpower",
            "ups.realpower",
            "power_w",
        )),
        ("power_va", (
            "ups.power",
            "power_va",
        )),
        ("frequency_hz", (
            "input.frequency",
            "output.frequency",
            "frequency_hz",
        )),
        ("temperature_c", (
            "ups.temperature",
            "battery.temperature",
            "temperature_c",
        )),
    )

    for out_key, aliases in lookup:
        raw_value = _ups_recursive_value(
            payload,
            aliases,
        )

        normalized[out_key] = _ups_num(
            raw_value,
            -1000,
            1000000,
        )

    return normalized


def read_ups_status():
    settings = _ups_settings_read_v2()
    now = time.time()

    with _ups_cache_lock:
        cached = _ups_cache.get("data")
        fetched_at = float(
            _ups_cache.get("fetched_at")
            or 0
        )

        # Cache ist nur gültig, wenn die Quelle nicht zwischenzeitlich
        # in den Einstellungen gewechselt wurde.
        cache_key = _ups_cache.get("config_key")
        config_key = (
            settings["mode"],
            settings["status_url"],
            settings["nut"]["host"],
            settings["nut"]["port"],
            settings["nut"]["ups_name"],
        )

        if (
            cached is not None
            and cache_key == config_key
            and now - fetched_at < UPS_CACHE_SECONDS
        ):
            return dict(cached)

    try:
        if settings["mode"] == "nut":
            result = _nut_status_normalized_v2(
                settings
            )
        else:
            result = _pveups_status_v2(
                settings
            )

        result["stale"] = False
        result["dashboard_query_at"] = int(now)

        with _ups_cache_lock:
            _ups_cache["fetched_at"] = now
            _ups_cache["data"] = dict(result)
            _ups_cache["config_key"] = config_key

        return result

    except Exception as exc:
        with _ups_cache_lock:
            cached = _ups_cache.get("data")
            fetched_at = float(
                _ups_cache.get("fetched_at")
                or 0
            )
            cache_key = _ups_cache.get("config_key")

        if (
            cached is not None
            and cache_key == config_key
            and now - fetched_at <= UPS_STALE_SECONDS
        ):
            result = dict(cached)
            result["stale"] = True
            result["fetch_error"] = str(exc)
            return result

        return {
            "ok": False,
            "configured": True,
            "reachable": False,
            "source_mode": settings["mode"],
            "source_url": (
                settings["status_url"]
                if settings["mode"] == "pveups"
                else (
                    f"nut://{settings['nut']['host']}:"
                    f"{settings['nut']['port']}/"
                    f"{settings['nut']['ups_name']}"
                )
            ),
            "display_name": settings["display_name"],
            "stale": False,
            "error": str(exc),
        }


@app.post("/api/settings/unlock")
def dashboard_settings_unlock_v2():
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
    })


@app.post("/api/ups/settings/read")
def ups_settings_read_api_v2():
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
        "settings": _ups_public_settings_v2(
            _ups_settings_read_v2()
        ),
    })


@app.post("/api/ups/settings/test")
def ups_settings_test_api_v2():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = _dashboard_code_check_v2(
        payload
    )

    if not allowed:
        return error

    try:
        settings = _ups_settings_from_payload_v2(
            payload,
            _ups_settings_read_v2(),
        )

        if settings["mode"] == "nut":
            result = _nut_status_normalized_v2(
                settings
            )
        else:
            result = _pveups_status_v2(
                settings
            )

        result["stale"] = False

        return jsonify({
            "ok": True,
            "result": result,
        })

    except Exception as exc:
        return jsonify({
            "ok": False,
            "error": str(exc),
        }), 400


@app.post("/api/ups/settings/save")
def ups_settings_save_api_v2():
    payload = request.get_json(
        silent=True
    ) or {}

    allowed, error = _dashboard_code_check_v2(
        payload
    )

    if not allowed:
        return error

    try:
        current = _ups_settings_read_v2()

        settings = _ups_settings_from_payload_v2(
            payload,
            current,
        )

        UPS_SETTINGS_FILE_V2.parent.mkdir(
            parents=True,
            exist_ok=True,
        )

        temp = UPS_SETTINGS_FILE_V2.with_suffix(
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

        temp.chmod(0o600)
        temp.replace(
            UPS_SETTINGS_FILE_V2
        )

        with _ups_cache_lock:
            _ups_cache["fetched_at"] = 0.0
            _ups_cache["data"] = None
            _ups_cache["config_key"] = None

        return jsonify({
            "ok": True,
            "settings": _ups_public_settings_v2(
                settings
            ),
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

temp = path.with_suffix(
    ".py.ups-settings-v2"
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

print("[OK] Sicherheitscode-Unlock-API")
print("[OK] USV-Einstellungen lesen/testen/speichern")
print("[OK] PVE-UPS API + direkte NUT-Abfrage")
PY

chmod 644 "$APP"
chown root:root "$APP"

echo
echo "===== 3. FRONTEND ERWEITERN ====="

python3 - "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")

MARKER = "PVE_UPS_SETTINGS_UI_V2"

if MARKER not in html:
    # ---------------------------------------------------------------------
    # USV-Reiter vor Dashboard einfügen
    # ---------------------------------------------------------------------

    dashboard_tab = re.search(
        r'<button\b'
        r'(?=[^>]*id=["\']settingsHubTabDashboard["\'])'
        r'.*?</button>',
        html,
        re.S | re.I,
    )

    if not dashboard_tab:
        raise SystemExit(
            "FEHLER: Dashboard-Reiter wurde nicht gefunden."
        )

    ups_tab = r'''
      <button
        id="settingsHubTabUps"
        class="settingsHubTab"
        type="button"
        role="tab"
        aria-selected="false"
        onclick="switchUnifiedSettingsTab('ups')"
      >USV</button>
'''

    html = (
        html[:dashboard_tab.start()]
        + ups_tab
        + dashboard_tab.group(0)
        + html[dashboard_tab.end():]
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

    ups_panel = r'''
    <div
      id="settingsHubPanelUps"
      class="settingsHubPanel"
      role="tabpanel"
    >
      <div class="upsSettingsPanel">
        <div class="settingsSectionTitle">
          USV-Datenquelle
        </div>

        <p class="settingsNote upsSettingsIntro">
          Das Dashboard kann die USV über die PVE-UPS-API oder direkt
          vom NUT-Server lesen. NUT direkt ist nützlich, wenn du zusätzliche
          Rohwerte wie Last, Spannung oder Leistung abrufen möchtest.
        </p>

        <div class="formGrid">
          <div>
            <label for="upsDisplayName">Anzeigename</label>
            <input
              id="upsDisplayName"
              type="text"
              maxlength="40"
              value="NAS"
            >
          </div>

          <div>
            <label for="upsMode">Abrufart</label>
            <select id="upsMode" onchange="updateUpsSettingsMode()">
              <option value="pveups">PVE-UPS API</option>
              <option value="nut">NUT direkt</option>
            </select>
          </div>
        </div>

        <div id="upsPveSettings" class="upsSourceBox">
          <div class="settingsSectionTitle">
            PVE-UPS API
          </div>

          <div class="formGrid">
            <div>
              <label for="upsPveScheme">Protokoll</label>
              <select id="upsPveScheme">
                <option value="http">HTTP</option>
                <option value="https">HTTPS</option>
              </select>
            </div>

            <div>
              <label for="upsPveHost">Host / IP</label>
              <input
                id="upsPveHost"
                type="text"
                value="192.168.178.111"
                placeholder="192.168.178.111"
              >
            </div>

            <div>
              <label for="upsPvePort">Port</label>
              <input
                id="upsPvePort"
                type="number"
                min="1"
                max="65535"
                value="80"
              >
            </div>

            <div>
              <label for="upsPvePath">API-Pfad</label>
              <input
                id="upsPvePath"
                type="text"
                value="/api/status"
              >
            </div>

            <div>
              <label for="upsPveTimeout">Zeitlimit (s)</label>
              <input
                id="upsPveTimeout"
                type="number"
                min="1"
                max="15"
                value="4"
              >
            </div>
          </div>
        </div>

        <div id="upsNutSettings" class="upsSourceBox menuFormHidden">
          <div class="settingsSectionTitle">
            NUT direkt
          </div>

          <div class="formGrid">
            <div>
              <label for="upsNutHost">Host / IP</label>
              <input
                id="upsNutHost"
                type="text"
                value="192.168.178.20"
                placeholder="192.168.178.20"
              >
            </div>

            <div>
              <label for="upsNutPort">Port</label>
              <input
                id="upsNutPort"
                type="number"
                min="1"
                max="65535"
                value="3493"
              >
            </div>

            <div>
              <label for="upsNutName">USV-Name</label>
              <input
                id="upsNutName"
                type="text"
                value="ups"
                placeholder="ups"
              >
            </div>

            <div>
              <label for="upsNutUser">Benutzer</label>
              <input
                id="upsNutUser"
                type="text"
                autocomplete="off"
                placeholder="optional"
              >
            </div>

            <div>
              <label for="upsNutPassword">Passwort</label>
              <input
                id="upsNutPassword"
                type="password"
                autocomplete="new-password"
                placeholder="optional / bestehendes Passwort bleibt erhalten"
              >
            </div>

            <div>
              <label for="upsNutTimeout">Zeitlimit (s)</label>
              <input
                id="upsNutTimeout"
                type="number"
                min="1"
                max="15"
                value="3"
              >
            </div>

            <div class="full">
              <div class="checkRow">
                <input
                  id="upsNutClearPassword"
                  type="checkbox"
                >
                <label for="upsNutClearPassword">
                  gespeichertes NUT-Passwort löschen
                </label>
              </div>
            </div>
          </div>
        </div>

        <div class="upsCurrentValues">
          <div class="settingsSectionTitle">
            Aktuelle / getestete Werte
          </div>

          <div id="upsSettingsValues" class="upsValueGrid">
            <div class="upsSettingsEmpty">
              Noch keine Abfrage durchgeführt.
            </div>
          </div>
        </div>

        <div id="upsSettingsMsg" class="msg"></div>

        <div class="modalButtons upsSettingsButtons">
          <button
            type="button"
            onclick="testUpsSettings()"
          >
            USV testen / Werte anzeigen
          </button>

          <button
            id="upsSettingsSave"
            type="button"
            onclick="saveUpsSettings()"
          >
            Speichern & anwenden
          </button>
        </div>
      </div>
    </div>
'''

    html = (
        html[:dashboard_panel.start()]
        + ups_panel
        + "\n"
        + html[dashboard_panel.start():]
    )

    # ---------------------------------------------------------------------
    # Entsperrfenster
    # ---------------------------------------------------------------------

    unlock_modal = r'''
<div class="modal" id="settingsUnlockModal">
  <div class="dialog settingsUnlockDialog">
    <h2>⚙ Einstellungen entsperren</h2>

    <p class="settingsNote">
      Die Einstellungen werden erst nach Eingabe des
      Dashboard-Sicherheitscodes angezeigt. Der Code gilt anschließend
      für dieses geöffnete Einstellungsfenster und muss beim Speichern
      nicht erneut eingegeben werden.
    </p>

    <div>
      <label for="settingsUnlockCode">Sicherheitscode</label>
      <input
        id="settingsUnlockCode"
        type="password"
        autocomplete="current-password"
        placeholder="Dashboard-Steuer-Code"
      >
    </div>

    <div id="settingsUnlockMsg" class="msg"></div>

    <div class="modalButtons">
      <button type="button" onclick="closeSettingsUnlock()">
        Schließen
      </button>

      <button
        id="settingsUnlockButton"
        type="button"
        onclick="unlockUnifiedSettings()"
      >
        Entsperren
      </button>
    </div>
  </div>
</div>
'''

    modal_anchor = '<div class="modal" id="settingsHubModal">'

    if modal_anchor not in html:
        raise SystemExit(
            "FEHLER: Einstellungs-Hub wurde nicht gefunden."
        )

    html = html.replace(
        modal_anchor,
        unlock_modal + "\n" + modal_anchor,
        1,
    )

    # ---------------------------------------------------------------------
    # CSS
    # ---------------------------------------------------------------------

    css = r'''
/* PVE_UPS_SETTINGS_UI_V2 */
.settingsUnlockDialog{
  width:min(470px,calc(100vw - 28px));
}
.upsSettingsPanel{
  width:100%;
}
.settingsSectionTitle{
  margin:3px 0 10px;
  color:#eef5ff;
  font-size:12px;
  font-weight:800;
  letter-spacing:.02em;
}
.upsSettingsIntro{
  margin:0 0 14px;
}
.upsSourceBox{
  margin-top:14px;
  padding:12px;
  border:1px solid var(--line);
  border-radius:10px;
  background:#0a1320;
}
.upsCurrentValues{
  margin-top:14px;
  padding-top:12px;
  border-top:1px solid var(--line);
}
.upsValueGrid{
  display:grid;
  grid-template-columns:repeat(3,minmax(0,1fr));
  gap:7px;
}
.upsValueItem{
  min-width:0;
  padding:8px 9px;
  border:1px solid #273a51;
  border-radius:8px;
  background:#0a1320;
}
.upsValueLabel{
  color:#7f98b7;
  font-size:9px;
  text-transform:uppercase;
  letter-spacing:.05em;
}
.upsValueValue{
  margin-top:3px;
  color:#eef5ff;
  font-size:12px;
  font-weight:750;
  overflow-wrap:anywhere;
}
.upsSettingsEmpty{
  grid-column:1/-1;
  color:var(--muted);
  font-size:12px;
}
.upsSettingsButtons{
  margin-top:12px;
  border-top:1px solid var(--line);
  padding-top:12px;
}
.settingsCodeSessionHidden{
  display:none!important;
}
@media(max-width:720px){
  .upsValueGrid{
    grid-template-columns:1fr 1fr;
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

    # ---------------------------------------------------------------------
    # JavaScript
    # ---------------------------------------------------------------------

    js = r'''
/* PVE_UPS_SETTINGS_UI_V2 */

let settingsSessionCode='';
let settingsPendingTab='links';
let upsSettingsLoaded=null;

function syncSettingsSessionCodeFields(){
  if(!settingsSessionCode)return;

  [
    'linkCode',
    'categoryCode',
    'categoryAssignCode',
    'settingsCode'
  ].forEach(id=>{
    const input=$(id);

    if(input){
      input.value=settingsSessionCode;
    }
  });
}

function hideRepeatedSecurityCodeFields(){
  [
    'linkCode',
    'categoryCode',
    'categoryAssignCode',
    'settingsCode'
  ].forEach(id=>{
    const input=$(id);

    if(!input)return;

    const wrapper=input.closest('div');

    if(wrapper){
      wrapper.classList.add(
        'settingsCodeSessionHidden'
      );
    }
  });

  const notes=[
    ...document.querySelectorAll(
      '#settingsHubModal .smallHint'
    )
  ];

  notes.forEach(note=>{
    if(
      /sicherheitscode|steuer-code/i.test(
        note.textContent||''
      )
    ){
      note.classList.add(
        'settingsCodeSessionHidden'
      );
    }
  });
}

function clearSettingsSession(){
  settingsSessionCode='';

  [
    'linkCode',
    'categoryCode',
    'categoryAssignCode',
    'settingsCode',
    'settingsUnlockCode'
  ].forEach(id=>{
    const input=$(id);

    if(input){
      input.value='';
    }
  });
}

function requestSettingsUnlock(tab='links'){
  closeNav();

  settingsPendingTab=
    ['links','categories','ups','dashboard'].includes(tab)
      ? tab
      : 'links';

  if(settingsSessionCode){
    return openUnlockedUnifiedSettings(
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
}

function closeSettingsUnlock(){
  $('settingsUnlockModal').classList.remove(
    'show'
  );

  $('settingsUnlockCode').value='';
  $('settingsUnlockMsg').textContent='';
}

async function unlockUnifiedSettings(){
  const code=$('settingsUnlockCode').value;
  const button=$('settingsUnlockButton');

  if(code.length<6){
    $('settingsUnlockMsg').textContent=
      'Bitte den Dashboard-Sicherheitscode eingeben.';
    $('settingsUnlockMsg').className='msg err';
    return;
  }

  button.disabled=true;

  try{
    await getJSON(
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

    settingsSessionCode=code;

    closeSettingsUnlock();
    syncSettingsSessionCodeFields();
    hideRepeatedSecurityCodeFields();

    await openUnlockedUnifiedSettings(
      settingsPendingTab
    );

  }catch(e){
    $('settingsUnlockMsg').textContent=e.message;
    $('settingsUnlockMsg').className='msg err';

    $('settingsUnlockCode').select();
  }finally{
    button.disabled=false;
  }
}

const upsSettingsLegacyOpenUnifiedSettings=
  typeof openUnifiedSettings==='function'
    ? openUnifiedSettings
    : null;

const upsSettingsLegacyCloseUnifiedSettings=
  typeof closeUnifiedSettings==='function'
    ? closeUnifiedSettings
    : null;

const upsSettingsLegacyPrepareUnifiedSettingsTab=
  typeof prepareUnifiedSettingsTab==='function'
    ? prepareUnifiedSettingsTab
    : null;

async function openUnlockedUnifiedSettings(tab='links'){
  if(!settingsSessionCode){
    return requestSettingsUnlock(tab);
  }

  syncSettingsSessionCodeFields();
  hideRepeatedSecurityCodeFields();

  if(upsSettingsLegacyOpenUnifiedSettings){
    /*
     * Der alte Hub kennt den USV-Reiter noch nicht.
     * Bei USV zunächst Links öffnen, danach auf USV umschalten.
     */
    await upsSettingsLegacyOpenUnifiedSettings(
      tab==='ups' ? 'links' : tab
    );
  }

  if(tab==='ups'){
    await prepareUnifiedSettingsTab('ups');
    setUnifiedSettingsTab('ups');
  }

  syncSettingsSessionCodeFields();
  hideRepeatedSecurityCodeFields();
}

openUnifiedSettings=async function(tab='links'){
  if(!settingsSessionCode){
    return requestSettingsUnlock(tab);
  }

  return await openUnlockedUnifiedSettings(tab);
};

closeUnifiedSettings=function(){
  if(upsSettingsLegacyCloseUnifiedSettings){
    upsSettingsLegacyCloseUnifiedSettings();
  }else if($('settingsHubModal')){
    $('settingsHubModal').classList.remove('show');
  }

  clearSettingsSession();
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

function setUnifiedSettingsTab(tab){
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

  Object.entries(mapping).forEach(
    ([name,[tabId,panelId]])=>{
      const active=name===wanted;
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
      }
    }
  );
}

prepareUnifiedSettingsTab=async function(tab){
  if(tab==='ups'){
    await loadUpsSettings();
    syncSettingsSessionCodeFields();
    return;
  }

  if(upsSettingsLegacyPrepareUnifiedSettingsTab){
    const result=
      await upsSettingsLegacyPrepareUnifiedSettingsTab(
        tab
      );

    syncSettingsSessionCodeFields();
    hideRepeatedSecurityCodeFields();

    return result;
  }
};

switchUnifiedSettingsTab=async function(tab){
  if(!settingsSessionCode){
    return requestSettingsUnlock(tab);
  }

  const wanted=
    ['links','categories','ups','dashboard'].includes(tab)
      ? tab
      : 'links';

  await prepareUnifiedSettingsTab(
    wanted
  );

  setUnifiedSettingsTab(
    wanted
  );

  syncSettingsSessionCodeFields();
  hideRepeatedSecurityCodeFields();
};

function updateUpsSettingsMode(){
  const mode=$('upsMode').value;

  $('upsPveSettings').classList.toggle(
    'menuFormHidden',
    mode!=='pveups'
  );

  $('upsNutSettings').classList.toggle(
    'menuFormHidden',
    mode!=='nut'
  );
}

function upsSettingsPayload(){
  return {
    code:settingsSessionCode,
    mode:$('upsMode').value,
    display_name:$('upsDisplayName').value.trim(),

    pveups_scheme:$('upsPveScheme').value,
    pveups_host:$('upsPveHost').value.trim(),
    pveups_port:Number($('upsPvePort').value),
    pveups_path:$('upsPvePath').value.trim(),
    pveups_timeout:Number($('upsPveTimeout').value),

    nut_host:$('upsNutHost').value.trim(),
    nut_port:Number($('upsNutPort').value),
    nut_ups_name:$('upsNutName').value.trim(),
    nut_username:$('upsNutUser').value.trim(),
    nut_password:$('upsNutPassword').value,
    nut_clear_password:$('upsNutClearPassword').checked,
    nut_timeout:Number($('upsNutTimeout').value)
  };
}

function fillUpsSettings(settings){
  upsSettingsLoaded=settings||{};

  const p=settings?.pveups||{};
  const n=settings?.nut||{};

  $('upsDisplayName').value=
    settings?.display_name||'NAS';

  $('upsMode').value=
    settings?.mode==='nut'
      ? 'nut'
      : 'pveups';

  $('upsPveScheme').value=
    p.scheme==='https'
      ? 'https'
      : 'http';

  $('upsPveHost').value=
    p.host||'192.168.178.111';

  $('upsPvePort').value=
    p.port||80;

  $('upsPvePath').value=
    p.path||'/api/status';

  $('upsPveTimeout').value=
    p.timeout||4;

  $('upsNutHost').value=
    n.host||'192.168.178.20';

  $('upsNutPort').value=
    n.port||3493;

  $('upsNutName').value=
    n.ups_name||'ups';

  $('upsNutUser').value=
    n.username||'';

  $('upsNutPassword').value='';
  $('upsNutClearPassword').checked=false;

  $('upsNutPassword').placeholder=
    n.has_password
      ? 'Passwort gespeichert – leer lassen zum Beibehalten'
      : 'optional';

  $('upsNutTimeout').value=
    n.timeout||3;

  updateUpsSettingsMode();
}

async function loadUpsSettings(){
  if(!settingsSessionCode){
    return;
  }

  $('upsSettingsMsg').textContent=
    'USV-Einstellungen werden geladen ...';

  $('upsSettingsMsg').className='msg';

  try{
    const data=await getJSON(
      '/api/ups/settings/read',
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

    fillUpsSettings(
      data.settings||{}
    );

    $('upsSettingsMsg').textContent='';
    $('upsSettingsMsg').className='msg';

    try{
      const current=await getJSON('/api/ups');
      renderUpsSettingsValues(current);
    }catch{
      renderUpsSettingsValues(null);
    }

  }catch(e){
    $('upsSettingsMsg').textContent=e.message;
    $('upsSettingsMsg').className='msg err';
  }
}

function upsValueDisplay(value,unit=''){
  if(value===null||value===undefined||value===''){
    return null;
  }

  if(typeof value==='number'){
    return `${n(value,1)}${unit}`;
  }

  return `${value}${unit}`;
}

function renderUpsSettingsValues(data){
  const box=$('upsSettingsValues');

  if(!box)return;

  box.innerHTML='';

  if(!data||!data.ok){
    const empty=document.createElement('div');
    empty.className='upsSettingsEmpty';
    empty.textContent=
      data?.error
      ||'Keine USV-Werte verfügbar.';
    box.appendChild(empty);
    return;
  }

  const rows=[
    ['Abrufart',
      data.source_mode==='nut'
        ? 'NUT direkt'
        : 'PVE-UPS API'],
    ['Quelle',upsSourceText(data.power_source)],
    ['Ladestand',upsValueDisplay(data.battery_charge_pct,' %')],
    ['Restlaufzeit',upsValueDisplay(data.runtime_remaining_min,' min')],
    ['Auslastung',upsValueDisplay(data.load_pct,' %')],
    ['Akku',upsBatteryText(data.battery_status)],
    ['Hersteller',data.manufacturer],
    ['Modell',data.model],
    ['Eingang',upsValueDisplay(data.input_voltage_v,' V')],
    ['Ausgang',upsValueDisplay(data.output_voltage_v,' V')],
    ['Akkuspannung',upsValueDisplay(data.battery_voltage_v,' V')],
    ['Wirkleistung',upsValueDisplay(data.power_w,' W')],
    ['Scheinleistung',upsValueDisplay(data.power_va,' VA')],
    ['Frequenz',upsValueDisplay(data.frequency_hz,' Hz')],
    ['Temperatur',upsValueDisplay(data.temperature_c,' °C')],
    ['Letzte Abfrage',upsPollTime(data.last_poll)]
  ].filter(
    row=>row[1]!==null
      &&row[1]!==undefined
      &&row[1]!==''
      &&row[1]!=='Unbekannt'
  );

  rows.forEach(([label,value])=>{
    const item=document.createElement('div');
    item.className='upsValueItem';

    const key=document.createElement('div');
    key.className='upsValueLabel';
    key.textContent=label;

    const val=document.createElement('div');
    val.className='upsValueValue';
    val.textContent=value;

    item.append(key,val);
    box.appendChild(item);
  });

  if(
    data.raw_values
    &&typeof data.raw_values==='object'
  ){
    const count=Object.keys(
      data.raw_values
    ).length;

    if(count){
      const item=document.createElement('div');
      item.className='upsValueItem';

      const key=document.createElement('div');
      key.className='upsValueLabel';
      key.textContent='NUT Rohwerte';

      const val=document.createElement('div');
      val.className='upsValueValue';
      val.textContent=`${count} Werte verfügbar`;

      item.title=Object.entries(
        data.raw_values
      ).map(
        ([k,v])=>`${k} = ${v}`
      ).join('\n');

      item.append(key,val);
      box.appendChild(item);
    }
  }
}

async function testUpsSettings(){
  if(!settingsSessionCode){
    return requestSettingsUnlock('ups');
  }

  $('upsSettingsMsg').textContent=
    'USV-Verbindung wird getestet ...';
  $('upsSettingsMsg').className='msg';

  try{
    const data=await getJSON(
      '/api/ups/settings/test',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify(
          upsSettingsPayload()
        )
      }
    );

    renderUpsSettingsValues(
      data.result
    );

    $('upsSettingsMsg').textContent=
      'Verbindung erfolgreich. Die angezeigten Werte werden von dieser Quelle geliefert.';

    $('upsSettingsMsg').className='msg ok';

  }catch(e){
    renderUpsSettingsValues({
      ok:false,
      error:e.message
    });

    $('upsSettingsMsg').textContent=e.message;
    $('upsSettingsMsg').className='msg err';
  }
}

async function saveUpsSettings(){
  if(!settingsSessionCode){
    return requestSettingsUnlock('ups');
  }

  const button=$('upsSettingsSave');
  button.disabled=true;

  $('upsSettingsMsg').textContent=
    'USV-Einstellungen werden gespeichert ...';

  $('upsSettingsMsg').className='msg';

  try{
    const data=await getJSON(
      '/api/ups/settings/save',
      {
        method:'POST',
        headers:{
          'Content-Type':'application/json'
        },
        body:JSON.stringify(
          upsSettingsPayload()
        )
      }
    );

    fillUpsSettings(
      data.settings||{}
    );

    const current=await getJSON('/api/ups');

    renderUpsSettingsValues(
      current
    );

    renderUps(current);

    $('upsSettingsMsg').textContent=
      'Gespeichert und sofort angewendet.';

    $('upsSettingsMsg').className='msg ok';

  }catch(e){
    $('upsSettingsMsg').textContent=e.message;
    $('upsSettingsMsg').className='msg err';
  }finally{
    button.disabled=false;
  }
}

/*
 * Vor jedem Button-Klick im geöffneten Einstellungsfenster den einmal
 * eingegebenen Code automatisch in die alten, jetzt versteckten
 * Code-Felder einsetzen. Damit funktionieren alle vorhandenen
 * Link-/Kategorie-/Dashboard-Save-Routen unverändert weiter.
 */
document.addEventListener(
  'click',
  event=>{
    if(
      settingsSessionCode
      &&$('settingsHubModal')?.classList.contains('show')
    ){
      syncSettingsSessionCodeFields();
    }
  },
  true
);

$('settingsUnlockCode')?.addEventListener(
  'keydown',
  event=>{
    if(event.key==='Enter'){
      event.preventDefault();
      unlockUnifiedSettings();
    }
  }
);

document.addEventListener(
  'keydown',
  event=>{
    if(
      event.key==='Escape'
      &&$('settingsUnlockModal')?.classList.contains('show')
    ){
      closeSettingsUnlock();
    }
  }
);

setTimeout(()=>{
  hideRepeatedSecurityCodeFields();
},0);

'''

    init = re.search(
        r'\(async\(\)=>\{',
        html,
    )

    if not init:
        raise SystemExit(
            "FEHLER: JavaScript-Hauptinitialisierung fehlt."
        )

    html = (
        html[:init.start()]
        + js
        + "\n"
        + html[init.start():]
    )

required = [
    MARKER,
    'id="settingsHubTabUps"',
    'id="settingsHubPanelUps"',
    'id="settingsUnlockModal"',
    'id="upsPveHost"',
    'value="192.168.178.111"',
    'id="upsNutHost"',
    'value="192.168.178.20"',
    'value="3493"',
    'value="ups"',
    "settingsSessionCode",
    "unlockUnifiedSettings",
    "saveUpsSettings",
    "testUpsSettings",
]

for needle in required:
    if needle not in html:
        raise SystemExit(
            f"FEHLER: Frontend-Prüfung fehlgeschlagen: {needle}"
        )

temp = path.with_suffix(
    ".html.ups-settings-v2"
)

temp.write_text(
    html,
    encoding="utf-8",
)

temp.replace(path)

print("[OK] Einstellungen sind jetzt codegeschützt.")
print("[OK] USV-Reiter mit PVE-UPS und NUT direkt.")
print("[OK] Wiederholte Sicherheitscode-Felder ausgeblendet.")
PY

chmod 644 "$INDEX"
chown root:root "$INDEX"

echo
echo "===== 4. SYNTAXPRÜFUNG ====="

python3 -m py_compile "$APP"
echo "[OK] app.py"

if command -v node >/dev/null 2>&1; then
    python3 - "$INDEX" /tmp/pve-ups-settings-v2.js <<'PY'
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

    node --check /tmp/pve-ups-settings-v2.js
    rm -f /tmp/pve-ups-settings-v2.js

    echo "[OK] JavaScript"
else
    echo "[INFO] Node nicht vorhanden; JavaScript-Prüfung übersprungen."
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
echo "===== 6. ÖFFENTLICHE APIS ====="

curl -m 5 -fsS \
    http://127.0.0.1:9105/api/current \
    >/dev/null

echo "[OK] /api/current"

curl -m 8 -fsS \
    http://127.0.0.1:9105/api/ups \
    | python3 -m json.tool

echo
echo "[OK] /api/ups"

trap - ERR

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Browser:"
echo "  STRG + F5"
echo
echo "Danach:"
echo "  ☰ Menü -> ⚙ Einstellungen"
echo "  -> zuerst Sicherheitscode"
echo "  -> dann [Webseitenverwaltung] [Kategorien] [USV] [Dashboard]"
echo
echo "USV-Defaults:"
echo "  PVE-UPS: 192.168.178.111:80 /api/status"
echo "  NUT:     192.168.178.20:3493 / USV-Name ups"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
