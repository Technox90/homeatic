#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-pve-ups-konfiguration-statusbericht-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-pve-ups-konfiguration-statusbericht-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-pve-ups-konfiguration-statusbericht-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

command -v pct >/dev/null 2>&1 || {
    echo "FEHLER: pct wurde nicht gefunden. Dieses Script muss auf Proxmox VE laufen."
    exit 1
}

CONFIGURE_PY="/tmp/pve-ups-configure-v58.py"
TEST_PY="/tmp/pve-ups-test-arm-v58.py"
REPORT_PY="/tmp/pve-ups-status-report-v58.py"
RUNNER="/tmp/pve-ups-python-runner-v58"
SERVICE="/tmp/pve-usv-status-report.service"
TIMER="/tmp/pve-usv-status-report.timer"

cleanup() {
    rm -f \
        "$CONFIGURE_PY" \
        "$TEST_PY" \
        "$REPORT_PY" \
        "$RUNNER" \
        "$SERVICE" \
        "$TIMER"
}
trap cleanup EXIT

detect_pveups_ct() {
    if [[ -n "${PVEUPS_CTID:-}" ]]; then
        printf '%s\n' "$PVEUPS_CTID"
        return 0
    fi

    local id=""

    id="$(
        pct list 2>/dev/null |
        awk '
            NR > 1 {
                name=tolower($3)
                if (
                    name == "pve-ups"
                    || name == "pve-usv"
                    || name ~ /^pve[-_]?ups/
                    || name ~ /^pve[-_]?usv/
                ) {
                    print $1
                    exit
                }
            }
        '
    )"

    if [[ -n "$id" ]]; then
        printf '%s\n' "$id"
        return 0
    fi

    # Fallback: CT mit der bekannten PVE-UPS-Adresse 192.168.178.111.
    while read -r candidate; do
        [[ "$candidate" =~ ^[0-9]+$ ]] || continue

        if pct config "$candidate" 2>/dev/null |
           grep -Eq 'ip=192\.168\.178\.111(/|,|$)'; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done < <(
        pct list 2>/dev/null |
        awk 'NR > 1 {print $1}'
    )

    return 1
}

CTID="$(detect_pveups_ct)" || {
    echo "FEHLER: PVE-UPS-LXC wurde nicht automatisch gefunden."
    echo "Alternativ:"
    echo "  PVEUPS_CTID=<CT-ID> $0"
    exit 1
}

NODE_NAME="$(hostname -s)"
PVE_IP="$(
    ip -4 route get 1.1.1.1 2>/dev/null |
    awk '{
        for(i=1;i<=NF;i++){
            if($i=="src"){
                print $(i+1)
                exit
            }
        }
    }'
)"

if [[ -z "$PVE_IP" ]]; then
    PVE_IP="$(
        hostname -I 2>/dev/null |
        tr ' ' '\n' |
        grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' |
        head -n 1
    )"
fi

[[ -n "$PVE_IP" ]] || {
    echo "FEHLER: IPv4-Adresse des Proxmox-Hosts konnte nicht ermittelt werden."
    exit 1
}

echo "============================================================"
echo " PVE-UPS KONFIGURATION + 12H STATUSBERICHT"
echo "============================================================"
echo
echo "PVE-UPS CT: $CTID"
echo "Proxmox:    $NODE_NAME / $PVE_IP"
echo
echo "USV:"
echo "  NAS -> NUT 192.168.178.20:3493 / ups"
echo
echo "Shutdown:"
echo "  600 s Akkubetrieb"
echo "  Restlaufzeit < 10 Min."
echo "  Ladestand < 30 %"
echo "  Battery low/depleted = sofort"
echo "  Poll Netz 30 s / Akku 8 s"
echo "  Nicht erreichbar nach 3 Polls"
echo "  Kommunikationsverlust bei Netzbetrieb = KEIN Shutdown"
echo "  laufender Batterie-Countdown bleibt bei Kommunikationsverlust aktiv"
echo "  Host-Shutdown-Timeout 60 s"
echo "  Wieder scharf nach 5 Min. stabilem Netz"
echo
echo "Statusbericht:"
echo "  08:00 + 20:00 (lokale Zeitzone)"
echo "  interner systemd-Timer im PVE-UPS-LXC"
echo "  kein externer Cronjob"
echo
echo "Log:"
echo "  $LOGFILE"
echo

if ! pct status "$CTID" 2>/dev/null | grep -q 'status: running'; then
    echo
    echo "PVE-UPS-LXC wird gestartet ..."
    pct start "$CTID"
    sleep 5
fi

pct exec "$CTID" -- test -f /etc/pve-usv/config.yaml || {
    echo "FEHLER: /etc/pve-usv/config.yaml fehlt in CT $CTID."
    exit 1
}

BACKUP_DIR="/home/backups/pve-ups-backup-$(date +%Y%m%d-%H%M%S)"
pct exec "$CTID" -- mkdir -p "$BACKUP_DIR"
pct exec "$CTID" -- cp -a /etc/pve-usv/config.yaml "$BACKUP_DIR/config.yaml"

echo
echo "Backup im PVE-UPS-LXC:"
echo "  $BACKUP_DIR/config.yaml"

# ---------------------------------------------------------------------------
# Dynamic app-Python runner.
# It uses exactly the Python interpreter + working directory of pve-usv.service.
# ---------------------------------------------------------------------------

cat > "$RUNNER" <<'RUNNER_EOF'
#!/bin/bash
set -Eeuo pipefail

SCRIPT="$1"
shift || true

PID="$(
    systemctl show \
        --property MainPID \
        --value \
        pve-usv.service
)"

if [[ ! "$PID" =~ ^[0-9]+$ ]] || [[ "$PID" -le 1 ]]; then
    echo "FEHLER: pve-usv.service läuft nicht." >&2
    exit 1
fi

PYTHON="$(
    readlink -f "/proc/${PID}/exe"
)"

WORKDIR="$(
    readlink -f "/proc/${PID}/cwd"
)"

[[ -x "$PYTHON" ]] || {
    echo "FEHLER: Python-Interpreter von PVE-UPS nicht gefunden." >&2
    exit 1
}

[[ -d "$WORKDIR" ]] || {
    echo "FEHLER: Arbeitsverzeichnis von PVE-UPS nicht gefunden." >&2
    exit 1
}

cd "$WORKDIR"
export PYTHONPATH="${WORKDIR}${PYTHONPATH:+:${PYTHONPATH}}"

exec "$PYTHON" "$SCRIPT" "$@"
RUNNER_EOF

chmod 755 "$RUNNER"

# ---------------------------------------------------------------------------
# Config merge script.
# ---------------------------------------------------------------------------

cat > "$CONFIGURE_PY" <<'PY_CONFIG'
from __future__ import annotations

import json
import os
from pathlib import Path
import sys

from app.config import (
    NutConfig,
    PveHostConfig,
    WebhookFormat,
    WebhookLevel,
    assign_ups_ids,
    load_config,
    save_config,
)

HOST_NAME = os.environ.get("PVE_HOST_NAME", "pve").strip() or "pve"
HOST_IP = os.environ.get("PVE_HOST_IP", "").strip()
TOKEN_ID = os.environ.get("PVE_TOKEN_ID", "").strip()
TOKEN_SECRET = os.environ.get("PVE_TOKEN_SECRET", "").strip()

cfg = load_config()

# Safety while settings are changed and tested.
cfg.dry_run = True

if hasattr(cfg, "timezone"):
    cfg.timezone = str(Path("/etc/localtime").resolve()).split("/zoneinfo/",1)[-1]
    if not Path("/usr/share/zoneinfo", cfg.timezone).is_file() or cfg.timezone.startswith("/"):
        raise ValueError("LXC-Zeitzone nicht ermittelbar")

if hasattr(cfg, "ntp_server"):
    cfg.ntp_server = ""

if hasattr(cfg, "selftest_enabled"):
    cfg.selftest_enabled = True

if hasattr(cfg, "selftest_hour"):
    cfg.selftest_hour = 9

if hasattr(cfg, "selftest_interval_min"):
    cfg.selftest_interval_min = 1440

if hasattr(cfg, "selftest_log_ok"):
    cfg.selftest_log_ok = True

# -----------------------------------------------------------------------
# UPS NAS / NUT
# Preserve id, credentials and per-UPS overrides when the entry exists.
# -----------------------------------------------------------------------

ups = None

for item in cfg.ups:
    if (
        getattr(item, "type", "") == "nut"
        and (
            getattr(item, "name", "") == "USV"
            or (
                getattr(item, "host", "") == "192.168.178.20"
                and int(getattr(item, "port", 3493)) == 3493
            )
        )
    ):
        ups = item
        break

if ups is None:
    ups = NutConfig(
        name="USV",
        host="192.168.178.20",
        port=3493,
        ups_name="ups",
        username="",
        password="",
        timeout_s=3.0,
    )
    cfg.ups.append(ups)
else:
    ups.name = "USV"
    ups.host = "192.168.178.20"
    ups.port = 3493
    ups.ups_name = "ups"
    ups.timeout_s = 3.0

assign_ups_ids(cfg.ups)

# No per-UPS trigger override: global settings below are authoritative.
# Existing explicit overrides are cleared only for the requested shutdown fields,
# so the requested global values really apply.
if hasattr(ups, "overrides"):
    overrides = ups.overrides

    for field in (
        "on_battery_seconds",
        "runtime_below_minutes",
        "charge_below_percent",
        "on_battery_low",
        "comm_loss_shutdown_after_min",
        "keep_shutdown_on_comm_loss",
    ):
        if hasattr(overrides, field):
            setattr(overrides, field, None)

# -----------------------------------------------------------------------
# Shutdown logic exactly as requested.
# -----------------------------------------------------------------------

th = cfg.thresholds

requested = {
    "on_battery_seconds": 600,
    "runtime_below_minutes": 10,
    "charge_below_percent": 30,
    "on_battery_low": True,
    "poll_interval_normal_s": 30,
    "poll_interval_battery_s": 8,
    "unreachable_alarm_after_polls": 3,
    "comm_loss_shutdown_after_min": None,
    "keep_shutdown_on_comm_loss": True,
    "host_shutdown_timeout_s": 60,
    "rearm_after_mains_min": 5,
}

applied = {}

for field, value in requested.items():
    if hasattr(th, field):
        setattr(th, field, value)
        applied[field] = value

# -----------------------------------------------------------------------
# Existing Proxmox target is preserved. Add it only if necessary.
# The token is only replaced when a new token was explicitly supplied.
# -----------------------------------------------------------------------

pve_host = None

for host in cfg.hosts:
    if getattr(host, "type", "pve") != "pve":
        continue

    api_url = str(getattr(host, "api_url", ""))

    if (
        getattr(host, "name", "") == HOST_NAME
        or (HOST_IP and HOST_IP in api_url)
    ):
        pve_host = host
        break

if pve_host is None and TOKEN_ID and TOKEN_SECRET:
    pve_host = PveHostConfig(
        name=HOST_NAME,
        api_url=f"https://{HOST_IP}:8006",
        token_id=TOKEN_ID,
        token_secret=TOKEN_SECRET,
        verify_tls=False,
        this_host=True,
        order=0,
        ups_ids=[ups.id],
        ups_policy="all",
    )
    cfg.hosts.append(pve_host)

elif pve_host is not None:
    pve_host.name = HOST_NAME
    pve_host.api_url = f"https://{HOST_IP}:8006"
    pve_host.verify_tls = False
    pve_host.this_host = True
    pve_host.order = 0
    pve_host.enabled = True

    if hasattr(pve_host, "ups_ids"):
        pve_host.ups_ids = [ups.id]

    if hasattr(pve_host, "ups_policy"):
        pve_host.ups_policy = "all"

    if TOKEN_ID and TOKEN_SECRET:
        pve_host.token_id = TOKEN_ID
        pve_host.token_secret = TOKEN_SECRET

def secret_text(value):
    if hasattr(value, "get_secret_value"):
        return value.get_secret_value()
    return str(value or "")

EXPECTED_TOKEN_ID = "pve-ups@pve!pve-ups"
needs_token = True

if pve_host is not None:
    needs_token = not (
        str(getattr(pve_host, "token_id", "")).strip() == EXPECTED_TOKEN_ID
        and secret_text(getattr(pve_host, "token_secret", "")).strip()
    )

# -----------------------------------------------------------------------
# Notifications:
# Preserve URL/auth. Only enforce JSON + all events on the Pushover target.
# -----------------------------------------------------------------------

hooks = []

if hasattr(cfg.notifications, "webhooks"):
    hooks = list(cfg.notifications.webhooks or [])
elif hasattr(cfg.notifications, "webhook"):
    legacy = cfg.notifications.webhook
    if legacy is not None:
        hooks = [legacy]

def hook_label(hook):
    return " ".join([
        str(getattr(hook, "name", "") or ""),
        str(getattr(hook, "id", "") or ""),
        str(getattr(hook, "label", "") or ""),
    ]).lower()

pushover_hook = next(
    (
        hook
        for hook in hooks
        if "pushover" in hook_label(hook)
    ),
    None,
)

if pushover_hook is None:
    enabled = [
        hook
        for hook in hooks
        if bool(getattr(hook, "enabled", False))
        and str(getattr(hook, "url", "") or "").strip()
    ]

    if len(enabled) == 1:
        pushover_hook = enabled[0]

if pushover_hook is not None:
    pushover_hook.enabled = True
    pushover_hook.format = WebhookFormat.json
    pushover_hook.min_severity = WebhookLevel.info

cfg.configured = bool(cfg.ups and cfg.hosts)

save_config(cfg)

print(json.dumps({
    "ok": True,
    "ups_id": ups.id,
    "needs_token": needs_token,
    "host_present": pve_host is not None,
    "pushover_webhook_found": pushover_hook is not None,
    "thresholds_applied": applied,
}, ensure_ascii=False))
PY_CONFIG

# ---------------------------------------------------------------------------
# Test + arm script.
# ---------------------------------------------------------------------------

cat > "$TEST_PY" <<'PY_TEST'
from __future__ import annotations

import asyncio
import json

from app.config import load_config, save_config
from app.sources import poll
from app import targets

async def main():
    cfg = load_config()

    ups_results = []

    for ups in cfg.ups:
        if (
            getattr(ups, "type", "") != "nut"
            or getattr(ups, "name", "") != "USV"
        ):
            continue

        try:
            state = await poll(ups)

            reachable = bool(
                getattr(state, "reachable", False)
            )

            ups_results.append({
                "name": getattr(ups, "name", "USV"),
                "reachable": reachable,
                "power_source": getattr(state, "power_source", None),
                "battery_status": getattr(state, "battery_status", None),
                "charge": getattr(state, "battery_charge_pct", None),
                "runtime_min": getattr(state, "runtime_remaining_min", None),
                "error": getattr(state, "error", None),
            })

        except Exception as exc:
            ups_results.append({
                "name": getattr(ups, "name", "USV"),
                "reachable": False,
                "error": str(exc),
            })

    host_results = []

    for host in cfg.hosts:
        if (
            getattr(host, "type", "pve") != "pve"
            or not bool(getattr(host, "enabled", True))
        ):
            continue

        try:
            result = await targets.test_connection(host)

            host_results.append({
                "name": getattr(host, "name", ""),
                "ok": bool(getattr(result, "ok", False)),
                "power_mgmt": bool(getattr(result, "has_power_mgmt", False)),
                "message": getattr(result, "message", ""),
            })

        except Exception as exc:
            host_results.append({
                "name": getattr(host, "name", ""),
                "ok": False,
                "power_mgmt": False,
                "message": str(exc),
            })

    ups_ok = bool(ups_results) and all(
        item["reachable"]
        for item in ups_results
    )

    hosts_ok = bool(host_results) and all(
        item["ok"] and item["power_mgmt"]
        for item in host_results
    )

    armed = ups_ok and hosts_ok

    if armed:
        cfg.dry_run = False
        cfg.configured = True
        save_config(cfg)

    print(json.dumps({
        "ups": ups_results,
        "hosts": host_results,
        "ups_ok": ups_ok,
        "hosts_ok": hosts_ok,
        "armed": armed,
    }, ensure_ascii=False))

asyncio.run(main())
PY_TEST

# ---------------------------------------------------------------------------
# Periodic report implementation.
# Runs in a separate systemd oneshot, outside the shutdown polling loop.
# ---------------------------------------------------------------------------

cat > "$REPORT_PY" <<'PY_REPORT'
from __future__ import annotations

import asyncio
import fcntl
import json
import os
import socket
import sys
import urllib.request

from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from app import db, notify
from app.config import load_config

TITLE = "[PVE-UPS] USV-Statusbericht"
def report_timezone():
    with open("/etc/localtime", "rb") as fp:
        return ZoneInfo.from_file(fp)
TZ = report_timezone()

STATE_PATH = Path(
    "/var/lib/pve-usv/status-report-state.json"
)
LOCK_PATH = Path(
    "/var/lib/pve-usv/status-report.lock"
)

FORCE = "--force" in sys.argv


def clean_none(value):
    if isinstance(value, dict):
        return {
            key: clean_none(item)
            for key, item in value.items()
            if item is not None
        }

    if isinstance(value, list):
        return [
            clean_none(item)
            for item in value
            if item is not None
        ]

    return value


def translate_status_values(value):
    translations = {
        "mains": "Netzbetrieb",
        "battery": "Akkubetrieb",
        "bypass": "Bypass",
        "normal": "Normal",
        "low": "Niedrig",
        "depleted": "Leer",
        "ONLINE": "Netzbetrieb",
        "ON_BATTERY": "Akkubetrieb",
        "SHUTDOWN_PENDING": "Shutdown ausstehend",
        "SHUTTING_DOWN": "Shutdown läuft",
        "idle": "Bereit",
        "sent": "Gesendet",
        "failed": "Fehlgeschlagen",
    }

    if isinstance(value, dict):
        return {
            key: translate_status_values(item)
            for key, item in value.items()
        }

    if isinstance(value, list):
        return [
            translate_status_values(item)
            for item in value
        ]

    if isinstance(value, str):
        return translations.get(
            value,
            value,
        )

    return value


def scheduled_slot(now):
    today = now.replace(
        minute=0,
        second=0,
        microsecond=0,
    )

    if now.hour >= 20:
        return today.replace(hour=20)

    if now.hour >= 8:
        return today.replace(hour=8)

    return (
        today
        - timedelta(days=1)
    ).replace(hour=20)


def last_slot():
    try:
        data = json.loads(
            STATE_PATH.read_text(
                encoding="utf-8"
            )
        )

        return str(
            data.get("last_slot")
            or ""
        )

    except Exception:
        return ""


def save_slot(slot):
    STATE_PATH.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    temp = STATE_PATH.with_suffix(
        ".tmp"
    )

    temp.write_text(
        json.dumps({
            "last_slot": slot,
            "sent_at": datetime.now(TZ).isoformat(),
        }) + "\n",
        encoding="utf-8",
    )

    os.replace(
        temp,
        STATE_PATH,
    )


def local_status():
    with urllib.request.urlopen(
        "http://127.0.0.1:8080/api/status",
        timeout=5,
    ) as response:
        payload = json.loads(
            response.read(
                2 * 1024 * 1024
            ).decode(
                "utf-8",
                "replace",
            )
        )

    # Normal webhook payload uses engine.snapshot(), not the 48-hour event history.
    payload.pop(
        "events",
        None,
    )
    payload.pop(
        "events_summary",
        None,
    )

    return payload


def nut_unquote(value):
    value = value.strip()

    if (
        len(value) >= 2
        and value[0] == '"'
        and value[-1] == '"'
    ):
        value = value[1:-1]

    return (
        value
        .replace(r"\"", '"')
        .replace(r"\\", "\\")
    )


def nut_values(host, port, ups_name, timeout=3):
    values = {}

    with socket.create_connection(
        (host, int(port)),
        timeout=timeout,
    ) as sock:
        sock.settimeout(timeout)

        reader = sock.makefile(
            "r",
            encoding="utf-8",
            errors="replace",
        )

        writer = sock.makefile(
            "w",
            encoding="utf-8",
        )

        writer.write(
            f"LIST VAR {ups_name}\n"
        )
        writer.flush()

        first = reader.readline().strip()

        if not first.startswith(
            "BEGIN LIST VAR"
        ):
            return values

        prefix = f"VAR {ups_name} "

        while True:
            line = reader.readline()

            if not line:
                break

            line = line.strip()

            if line.startswith(
                "END LIST VAR"
            ):
                break

            if not line.startswith(
                prefix
            ):
                continue

            rest = line[len(prefix):]

            if " " not in rest:
                continue

            key, raw = rest.split(
                " ",
                1,
            )

            values[key] = nut_unquote(
                raw
            )

    return values


def as_float(value):
    try:
        return float(value)
    except Exception:
        return None


def choose_hook(cfg):
    notifications = cfg.notifications

    if hasattr(
        notifications,
        "webhooks",
    ):
        hooks = list(
            notifications.webhooks
            or []
        )
    elif hasattr(
        notifications,
        "webhook",
    ):
        hooks = [
            notifications.webhook
        ]
    else:
        hooks = []

    enabled = [
        hook
        for hook in hooks
        if bool(
            getattr(
                hook,
                "enabled",
                False,
            )
        )
        and str(
            getattr(
                hook,
                "url",
                "",
            )
            or ""
        ).strip()
    ]

    def label(hook):
        return " ".join([
            str(
                getattr(
                    hook,
                    "name",
                    "",
                )
                or ""
            ),
            str(
                getattr(
                    hook,
                    "id",
                    "",
                )
                or ""
            ),
            str(
                getattr(
                    hook,
                    "label",
                    "",
                )
                or ""
            ),
        ]).lower()

    pushover = next(
        (
            hook
            for hook in enabled
            if "pushover" in label(hook)
        ),
        None,
    )

    if pushover is not None:
        return pushover

    json_hooks = [
        hook
        for hook in enabled
        if str(
            getattr(
                getattr(hook, "format", ""),
                "value",
                getattr(hook, "format", ""),
            )
        ).lower() == "json"
    ]

    if len(json_hooks) == 1:
        return json_hooks[0]

    if len(enabled) == 1:
        return enabled[0]

    return None


def text_bool(value):
    if value is True:
        return "Ja"

    if value is False:
        return "Nein"

    return "-"


def power_source(value):
    return {
        "mains": "Netzbetrieb",
        "battery": "Akkubetrieb",
        "bypass": "Bypass",
    }.get(
        str(value or "").lower(),
        "-",
    )


def battery_state(value):
    return {
        "normal": "Normal",
        "low": "Niedrig",
        "depleted": "Leer",
    }.get(
        str(value or "").lower(),
        "-",
    )


def time_hms(value):
    if not value:
        return "-"

    try:
        dt = datetime.fromisoformat(
            str(value).replace(
                "Z",
                "+00:00",
            )
        )

        return dt.astimezone(
            TZ
        ).strftime(
            "%H:%M:%S"
        )

    except Exception:
        return str(value)


def add_line(lines, text, value, suffix=""):
    if value is None:
        return

    if value == "":
        return

    lines.append(
        f"{text}: {value}{suffix}"
    )


def build_report(status, cfg):
    ups_list = status.get(
        "ups",
        [],
    )

    ups = next(
        (
            item
            for item in ups_list
            if str(
                item.get("name")
                or ""
            ) == "NAS"
        ),
        ups_list[0] if ups_list else {},
    )

    # Enrich with raw NUT load where the REST snapshot does not expose it.
    nut_raw = {}

    for item in cfg.ups:
        if (
            getattr(
                item,
                "type",
                "",
            ) == "nut"
            and (
                getattr(
                    item,
                    "name",
                    "",
                ) == "NAS"
                or getattr(
                    item,
                    "host",
                    "",
                ) == "192.168.178.20"
            )
        ):
            try:
                nut_raw = nut_values(
                    getattr(
                        item,
                        "host",
                        "192.168.178.20",
                    ),
                    getattr(
                        item,
                        "port",
                        3493,
                    ),
                    getattr(
                        item,
                        "ups_name",
                        "ups",
                    ),
                    int(
                        getattr(
                            item,
                            "timeout_s",
                            3,
                        )
                    ),
                )
            except Exception:
                nut_raw = {}

            break

    load_pct = ups.get(
        "load_pct"
    )

    if load_pct is None:
        load_pct = as_float(
            nut_raw.get(
                "ups.load"
            )
        )

    host_list = [
        item
        for item in status.get(
            "hosts",
            [],
        )
        if str(
            item.get("type")
            or "pve"
        ) == "pve"
    ]

    host = next(
        (
            item
            for item in host_list
            if str(
                item.get("name")
                or ""
            ) == "pve"
        ),
        host_list[0] if host_list else {},
    )

    appliance = status.get(
        "appliance",
        {},
    )

    shutdown = status.get(
        "shutdown",
        {},
    )

    lines = []

    add_line(
        lines,
        "⚡ Versorgung",
        power_source(
            ups.get(
                "power_source"
            )
        ),
    )

    charge = ups.get(
        "battery_charge_pct"
    )

    if charge is not None:
        add_line(
            lines,
            "🔋 Akkuladung",
            f"{round(float(charge))} %",
        )

    runtime = ups.get(
        "runtime_remaining_min"
    )

    if runtime is not None:
        add_line(
            lines,
            "⏱ Restlaufzeit",
            f"{round(float(runtime))} Min.",
        )

    if load_pct is not None:
        add_line(
            lines,
            "📊 USV-Auslastung",
            f"{round(float(load_pct))} %",
        )

    add_line(
        lines,
        "🪫 Akkuzustand",
        battery_state(
            ups.get(
                "battery_status"
            )
        ),
    )

    add_line(
        lines,
        "🔌 USV-Verbindung",
        (
            "OK"
            if ups.get("reachable") is True
            else "Gestört"
        ),
    )

    lines.append("")

    add_line(
        lines,
        "🏭 Hersteller",
        ups.get(
            "manufacturer"
        ),
    )

    add_line(
        lines,
        "📦 Modell",
        ups.get(
            "model"
        ),
    )

    lines.append("")

    add_line(
        lines,
        "🖥 Proxmox-Host",
        host.get(
            "name"
        )
        or "pve",
    )

    host_reachable = host.get(
        "reachable"
    )

    if host_reachable is None:
        host_reachable = host.get(
            "credentials_ok"
        )

    add_line(
        lines,
        "✅ Host erreichbar",
        text_bool(
            host_reachable
        ),
    )

    power_ok = host.get(
        "power_mgmt_ok"
    )

    add_line(
        lines,
        "🔐 Shutdown-Berechtigung",
        (
            "OK"
            if power_ok is True
            else (
                "Fehlt"
                if power_ok is False
                else "-"
            )
        ),
    )

    lines.append("")

    add_line(
        lines,
        "🛡 PVE-UPS",
        (
            "TESTMODUS"
            if appliance.get(
                "dry_run"
            ) is True
            else "SCHARF"
        ),
    )

    add_line(
        lines,
        "🚨 Shutdown ausgelöst",
        text_bool(
            shutdown.get(
                "triggered",
                False,
            )
        ),
    )

    reason = shutdown.get(
        "reason"
    )

    add_line(
        lines,
        "📋 Shutdown-Grund",
        reason if reason else "-",
    )

    countdown = shutdown.get(
        "countdown_remaining_s"
    )

    add_line(
        lines,
        "⏳ Countdown",
        (
            f"{int(countdown)} Sek."
            if countdown is not None
            else "-"
        ),
    )

    lines.append("")

    add_line(
        lines,
        "🕒 Letzte USV-Abfrage",
        time_hms(
            ups.get(
                "last_poll"
            )
        ),
    )

    add_line(
        lines,
        "🕒 Bericht erstellt",
        datetime.now(
            TZ
        ).strftime(
            "%d.%m.%Y %H:%M"
        ),
    )

    german_status = translate_status_values(
        clean_none(
            status
        )
    )

    german_status["statusbericht"] = clean_none({
        "versorgung": power_source(
            ups.get(
                "power_source"
            )
        ),
        "akkuladung_prozent": charge,
        "restlaufzeit_minuten": runtime,
        "auslastung_prozent": load_pct,
        "akkuzustand": battery_state(
            ups.get(
                "battery_status"
            )
        ),
        "usv_verbindung": (
            "OK"
            if ups.get("reachable") is True
            else "Gestört"
        ),
        "proxmox_host": (
            host.get("name")
            or "pve"
        ),
        "host_erreichbar": host_reachable,
        "shutdown_berechtigung": (
            "OK"
            if power_ok is True
            else (
                "Fehlt"
                if power_ok is False
                else "-"
            )
        ),
        "pve_ups_modus": (
            "TESTMODUS"
            if appliance.get(
                "dry_run"
            ) is True
            else "SCHARF"
        ),
        "shutdown_ausgeloest": shutdown.get(
            "triggered",
            False,
        ),
        "shutdown_grund": reason or "-",
        "countdown_sekunden": countdown,
        "bericht_erstellt": datetime.now(
            TZ
        ).isoformat(
            timespec="seconds"
        ),
    })

    return "\n".join(
        lines
    ), german_status


async def main():
    LOCK_PATH.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    with LOCK_PATH.open(
        "a+",
        encoding="utf-8",
    ) as lock:
        fcntl.flock(
            lock,
            fcntl.LOCK_EX,
        )

        now = datetime.now(
            TZ
        )

        slot = scheduled_slot(
            now
        ).isoformat(
            timespec="minutes"
        )

        if (
            not FORCE
            and last_slot() == slot
        ):
            print(
                f"Statusbericht für Slot {slot} wurde bereits gesendet."
            )
            return

        try:
            cfg = load_config()
            hook = choose_hook(
                cfg
            )

            if hook is None:
                try:
                    db.log_event(
                        "USV-Statusbericht: kein Webhook",
                        "Kein eindeutiger aktivierter Pushover/JSON-Webhook gefunden.",
                        db.WARNING,
                    )
                except Exception:
                    pass

                print(
                    "Kein eindeutiger Pushover/JSON-Webhook gefunden."
                )
                return

            status = local_status()

            body, payload = build_report(
                status,
                cfg,
            )

            result = await notify.send_webhook(
                hook,
                TITLE,
                body,
                db.INFO,
                payload,
            )

            if not FORCE:
                save_slot(
                    slot
                )

            try:
                db.log_event(
                    "USV-Statusbericht",
                    (
                        "12-Stunden-Statusbericht erfolgreich gesendet "
                        f"({result})."
                    ),
                    db.INFO,
                )
            except Exception:
                pass

            print(
                f"{TITLE}: gesendet ({result})"
            )

        except Exception as exc:
            # Never raise into PVE-UPS: this is a separate oneshot process and
            # notification trouble must not become shutdown trouble.
            try:
                db.log_event(
                    "USV-Statusbericht: Versand fehlgeschlagen",
                    str(exc) or exc.__class__.__name__,
                    db.WARNING,
                )
            except Exception:
                pass

            print(
                "Statusbericht konnte nicht gesendet werden: "
                f"{exc}",
                file=sys.stderr,
            )

            return


asyncio.run(
    main()
)
PY_REPORT

# ---------------------------------------------------------------------------
# Internal wrapper.
# ---------------------------------------------------------------------------

cat > "$RUNNER" <<'RUNNER_EOF'
#!/bin/bash
set -Eeuo pipefail

SCRIPT="$1"
shift || true

PID="$(
    systemctl show \
        --property MainPID \
        --value \
        pve-usv.service
)"

if [[ ! "$PID" =~ ^[0-9]+$ ]] || [[ "$PID" -le 1 ]]; then
    echo "PVE-UPS läuft nicht; Statusbericht wird übersprungen." >&2
    exit 0
fi

PYTHON="$(
    readlink -f "/proc/${PID}/exe"
)"

WORKDIR="$(
    readlink -f "/proc/${PID}/cwd"
)"

[[ -x "$PYTHON" ]] || exit 0
[[ -d "$WORKDIR" ]] || exit 0

cd "$WORKDIR"
export PYTHONPATH="${WORKDIR}${PYTHONPATH:+:${PYTHONPATH}}"

exec "$PYTHON" "$SCRIPT" "$@"
RUNNER_EOF

chmod 755 "$RUNNER"

cat > "$SERVICE" <<'SERVICE_EOF'
[Unit]
Description=PVE-UPS 12-Stunden Statusbericht
After=network-online.target pve-usv.service
Wants=network-online.target
Requires=pve-usv.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/pve-usv-python-runner /usr/local/lib/pve-usv-status-report.py
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=35
SERVICE_EOF

cat > "$TIMER" <<'TIMER_EOF'
[Unit]
Description=PVE-UPS Statusbericht 08:00 und 20:00 (lokale Zeitzone)

[Timer]
OnCalendar=*-*-* 08:00:00
OnCalendar=*-*-* 20:00:00
Persistent=true
AccuracySec=1min
RandomizedDelaySec=0
Unit=pve-usv-status-report.service

[Install]
WantedBy=timers.target
TIMER_EOF

# ---------------------------------------------------------------------------
# Push helper files.
# ---------------------------------------------------------------------------

pct push "$CTID" "$CONFIGURE_PY" /root/pve-ups-configure-v58.py -perms 0700 >/dev/null
pct push "$CTID" "$TEST_PY" /root/pve-ups-test-arm-v58.py -perms 0700 >/dev/null
pct push "$CTID" "$REPORT_PY" /usr/local/lib/pve-usv-status-report.py -perms 0755 >/dev/null
pct push "$CTID" "$RUNNER" /usr/local/sbin/pve-usv-python-runner -perms 0755 >/dev/null
pct push "$CTID" "$SERVICE" /etc/systemd/system/pve-usv-status-report.service -perms 0644 >/dev/null
pct push "$CTID" "$TIMER" /etc/systemd/system/pve-usv-status-report.timer -perms 0644 >/dev/null

# ---------------------------------------------------------------------------
# First config pass: preserve existing host token.
pct exec "$CTID" -- timedatectl set-timezone "$(timedatectl show -p Timezone --value)"
# ---------------------------------------------------------------------------

echo
echo "===== KONFIGURATION ====="

CONFIG_RESULT="$(
    pct exec "$CTID" -- \
        env \
        "PVE_HOST_NAME=$NODE_NAME" \
        "PVE_HOST_IP=$PVE_IP" \
        /usr/local/sbin/pve-usv-python-runner \
        /root/pve-ups-configure-v58.py
)"

echo "$CONFIG_RESULT" |
python3 -m json.tool 2>/dev/null || echo "$CONFIG_RESULT"

NEEDS_TOKEN="$(
    printf '%s' "$CONFIG_RESULT" |
    python3 -c '
import json,sys
try:
    print("1" if json.load(sys.stdin).get("needs_token") else "0")
except Exception:
    print("1")
'
)"

PUSHOVER_FOUND="$(
    printf '%s' "$CONFIG_RESULT" |
    python3 -c '
import json,sys
try:
    print("1" if json.load(sys.stdin).get("pushover_webhook_found") else "0")
except Exception:
    print("0")
'
)"

# ---------------------------------------------------------------------------
# Create a PVE token ONLY when PVE-UPS has no usable token stored.
# ---------------------------------------------------------------------------

PVEUPS_USER_ID="pve-ups@pve"
PVEUPS_TOKEN_NAME="pve-ups"
PVEUPS_ROLE_NAME="UPSPower"
PVEUPS_NODE_PATH="/nodes/${NODE_NAME}"
PVEUPS_TOKEN_ID="${PVEUPS_USER_ID}!${PVEUPS_TOKEN_NAME}"

echo
echo "===== PVE-UPS PROXMOX API-BERECHTIGUNGEN ====="

if pveum role list 2>/dev/null | awk '{print $1}' | grep -Fxq "$PVEUPS_ROLE_NAME"; then
    pveum role modify "$PVEUPS_ROLE_NAME" \
        -privs "Sys.Audit Sys.PowerMgmt"
else
    pveum role add "$PVEUPS_ROLE_NAME" \
        -privs "Sys.Audit Sys.PowerMgmt"
fi

if pveum user list 2>/dev/null | awk '{print $1}' | grep -Fxq "$PVEUPS_USER_ID"; then
    pveum user modify "$PVEUPS_USER_ID" \
        -comment "UPS Shutdown API | Token-ID: ${PVEUPS_TOKEN_ID}" >/dev/null
else
    pveum user add "$PVEUPS_USER_ID" \
        -comment "UPS Shutdown API | Token-ID: ${PVEUPS_TOKEN_ID}" >/dev/null
fi

pveum acl modify "$PVEUPS_NODE_PATH" \
    -user "$PVEUPS_USER_ID" \
    -role "$PVEUPS_ROLE_NAME"

# Bei Privilege Separation braucht auch der Token eine eigene ACL.
pveum acl modify "$PVEUPS_NODE_PATH" \
    -token "$PVEUPS_TOKEN_ID" \
    -role "$PVEUPS_ROLE_NAME" \
    2>/dev/null || true

if [[ "$NEEDS_TOKEN" == "1" ]]; then
    echo
    echo "PVE-UPS benötigt den Standard-Token ${PVEUPS_TOKEN_ID}."
    echo "Der Token wird neu erzeugt, damit das Secret sicher übernommen werden kann."

    # Ein vorhandenes Secret kann Proxmox nicht erneut anzeigen.
    pveum user token remove "$PVEUPS_USER_ID" "$PVEUPS_TOKEN_NAME" >/dev/null 2>&1 || true

    TOKEN_JSON="$(
        pveum user token add \
            "$PVEUPS_USER_ID" \
            "$PVEUPS_TOKEN_NAME" \
            -privsep 1 \
            --output-format json
    )"

    TOKEN_SECRET="$(
        printf '%s' "$TOKEN_JSON" |
        python3 -c '
import json,sys
data=json.load(sys.stdin)
print(data.get("value") or data.get("token") or "")
'
    )"

    [[ -n "$TOKEN_SECRET" ]] || {
        echo "FEHLER: PVE-Token wurde erstellt, Secret konnte aber nicht gelesen werden."
        exit 1
    }

    TOKEN_ID="$PVEUPS_TOKEN_ID"

    # Token-ACL nach der Erzeugung nochmals verbindlich setzen.
    pveum acl modify "$PVEUPS_NODE_PATH" \
        -token "$TOKEN_ID" \
        -role "$PVEUPS_ROLE_NAME"

    CONFIG_RESULT="$(
        pct exec "$CTID" -- \
            env \
            "PVE_HOST_NAME=$NODE_NAME" \
            "PVE_HOST_IP=$PVE_IP" \
            "PVE_TOKEN_ID=$TOKEN_ID" \
            "PVE_TOKEN_SECRET=$TOKEN_SECRET" \
            /usr/local/sbin/pve-usv-python-runner \
            /root/pve-ups-configure-v58.py
    )"

    # Secret root-only ablegen; der Proxmox-Kommentar enthält bewusst nur
    # Token-ID + Dateipfad und NICHT das Secret im Klartext.
    install -d -m 0700 -o root -g root /root/passwort
    TOKEN_STAMP="${INSTALL_SECRET_STAMP_V107:-$(date +%Y%m%d-%H%M%S)}"
    TOKEN_FILE="/root/passwort/pve-ups-proxmox-api-token-pw-${TOKEN_STAMP}.txt"
    umask 077
    {
        echo "Komponente: PVE-UPS Proxmox API Token"
        echo "Benutzer:   ${PVEUPS_USER_ID}"
        echo "Rolle:      ${PVEUPS_ROLE_NAME}"
        echo "Rechte:     Sys.Audit Sys.PowerMgmt"
        echo "Pfad:       ${PVEUPS_NODE_PATH}"
        echo "Token-ID:   ${TOKEN_ID}"
        echo "Erstellt:   $(date '+%d.%m.%Y %H:%M:%S')"
        echo
        echo "Secret:"
        printf '%s\n' "$TOKEN_SECRET"
    } > "$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
    chown root:root "$TOKEN_FILE"

    pveum user modify "$PVEUPS_USER_ID" \
        -comment "UPS Shutdown API | Token-ID: ${TOKEN_ID} | Secret: ${TOKEN_FILE}" \
        >/dev/null

    unset TOKEN_SECRET TOKEN_JSON

    echo "[OK] Proxmox-Shutdown-Token eingerichtet."
    echo "[OK] Token-ID: ${TOKEN_ID}"
    echo "[OK] Token-Secret gespeichert: $TOKEN_FILE"
fi

# Root-Pfad nur lesend, ohne Vererbung; PowerMgmt bleibt am Knoten.
if ! pveum role add UPSAudit --privs Sys.Audit; then
    pveum role modify UPSAudit --privs Sys.Audit
fi
pveum acl modify / --users "$PVEUPS_USER_ID" --roles UPSAudit --propagate 0
pveum acl modify / --tokens "$PVEUPS_TOKEN_ID" --roles UPSAudit --propagate 0

echo
echo "Token-Berechtigungen:"
pveum user token permissions "$PVEUPS_USER_ID" "$PVEUPS_TOKEN_NAME" || true

# ---------------------------------------------------------------------------
# Apply timezone at OS level as well. This does not alter shutdown thresholds.
# ---------------------------------------------------------------------------

# Zeitzone bereits vor dem ersten Konfigurationslauf übernommen.

# Reload the deliberately-safe dry-run config before the test.
pct exec "$CTID" -- systemctl restart pve-usv.service
sleep 4

echo
echo "===== USV + HOST TEST ====="

TEST_RESULT="$(
    pct exec "$CTID" -- \
        /usr/local/sbin/pve-usv-python-runner \
        /root/pve-ups-test-arm-v58.py
)"

echo "$TEST_RESULT" |
python3 -m json.tool 2>/dev/null || echo "$TEST_RESULT"

ARMED="$(
    printf '%s' "$TEST_RESULT" |
    python3 -c '
import json,sys
try:
    print("1" if json.load(sys.stdin).get("armed") else "0")
except Exception:
    print("0")
'
)"

if [[ "$ARMED" == "1" ]]; then
    pct exec "$CTID" -- systemctl restart pve-usv.service
    sleep 3
    echo
    echo "[OK] USV erreichbar + Shutdown-Berechtigung OK."
    echo "[OK] PVE-UPS wurde auf SCHARF gestellt."
else
    echo
    echo "[WARNUNG] Test nicht vollständig erfolgreich."
    echo "[WARNUNG] PVE-UPS bleibt aus Sicherheitsgründen im TESTMODUS / Dry-Run."
fi

# ---------------------------------------------------------------------------
# Internal report timer
# ---------------------------------------------------------------------------

echo
echo "===== 12-STUNDEN STATUSBERICHT ====="

pct exec "$CTID" -- systemctl daemon-reload
pct exec "$CTID" -- systemctl enable --now pve-usv-status-report.timer >/dev/null

pct exec "$CTID" -- systemctl status \
    pve-usv-status-report.timer \
    --no-pager \
    -l || true

echo
echo "Nächste Termine:"
pct exec "$CTID" -- systemctl list-timers \
    pve-usv-status-report.timer \
    --no-pager || true

if [[ "$PUSHOVER_FOUND" != "1" ]]; then
    echo
    echo "[HINWEIS] Kein eindeutiger bereits eingerichteter Pushover/JSON-Webhook erkannt."
    echo "Der Timer ist installiert, sendet aber erst, sobald ein geeigneter Webhook"
    echo "in PVE-UPS aktiviert ist."
else
    echo
    echo "[OK] Bestehender Pushover/JSON-Webhook:"
    echo "  Format = JSON"
    echo "  Mindeststufe = INFO / alle Ereignisse"
fi

# ---------------------------------------------------------------------------
# Final config/status verification
# ---------------------------------------------------------------------------

echo
echo "===== AKTUELLER PVE-UPS STATUS ====="

# V185: Status erst lesen, dann per Umgebungsvariable übergeben. Vorher wurde
# die Pipe vom Heredoc überschrieben und json.load() bekam keine Daten
# (ShellCheck SC2259).
PVE_UPS_STATUS="$(
    pct exec "$CTID" -- \
        curl -fsS \
        --connect-timeout 3 \
        --max-time 8 \
        http://127.0.0.1:8080/api/status
)"
PVE_UPS_STATUS="$PVE_UPS_STATUS" python3 - <<'PY'
import json
import os

data = json.loads(os.environ["PVE_UPS_STATUS"])

appliance = data.get("appliance") or {}
ups = (data.get("ups") or [{}])[0]
shutdown = data.get("shutdown") or {}
hosts = data.get("hosts") or []

print("PVE-UPS:")
print("  Modus:", "TESTMODUS" if appliance.get("dry_run") else "SCHARF")
print("  Engine:", appliance.get("engine_state", "-"))

print("USV:")
print("  Name:", ups.get("name", "-"))
print("  Quelle:", ups.get("power_source", "-"))
print("  Akku:", ups.get("battery_charge_pct", "-"))
print("  Restlaufzeit:", ups.get("runtime_remaining_min", "-"))
print("  Erreichbar:", ups.get("reachable", "-"))

print("Shutdown:")
print("  ausgelöst:", shutdown.get("triggered", False))
print("  Grund:", shutdown.get("reason") or "-")

for host in hosts:
    if (host.get("type") or "pve") == "pve":
        print("Host:")
        print("  Name:", host.get("name", "-"))
        print("  Credentials:", host.get("credentials_ok", "-"))
        print("  Sys.PowerMgmt:", host.get("power_mgmt_ok", "-"))
PY

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "PVE-UPS-LXC:"
echo "  CT $CTID"
echo
echo "Statusbericht intern:"
echo "  08:00 + 20:00 (lokale Zeitzone)"
echo "  /etc/systemd/system/pve-usv-status-report.timer"
echo "  /usr/local/lib/pve-usv-status-report.py"
echo
echo "Manueller Berichtstest:"
echo "  pct exec $CTID -- /usr/local/sbin/pve-usv-python-runner \\"
echo "    /usr/local/lib/pve-usv-status-report.py --force"
echo
echo "Backup:"
echo "  CT $CTID:$BACKUP_DIR/config.yaml"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
