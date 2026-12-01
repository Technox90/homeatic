#!/usr/bin/env bash
set -Eeuo pipefail

BACKUP_ROOT="/home/backups"
DIAGNOSE_ROOT="/home/diagnose"

OPENRGB_BIN="/usr/bin/openrgb"
OPENRGB_SERVER_SERVICE="openrgb-proxmox-server.service"
OPENRGB_STATUS_SERVICE="openrgb-proxmox-status.service"
OPENRGB_BOOT_SERVICE="openrgb-proxmox-boot.service"

OPENRGB_CONFIG="/etc/openrgb-proxmox.conf"
OPENRGB_STATUS_CONFIG="/etc/openrgb-proxmox-status.conf"
OPENRGB_STATUS_SCRIPT="/usr/local/lib/openrgb-proxmox-status.py"
OPENRGB_STATE="/run/openrgb-proxmox-status.json"

OPENRGB_RELEASES_URL="https://openrgb.org/releases.html"
OPENRGB_SDK_HOST="127.0.0.1"
OPENRGB_SDK_PORT="6742"

mkdir -p "$BACKUP_ROOT" "$DIAGNOSE_ROOT"

have_tui() {
    command -v whiptail >/dev/null 2>&1 \
        && [[ -t 0 ]] \
        && [[ -t 1 ]]
}

msg() {
    local title="$1"
    shift

    if have_tui; then
        whiptail \
            --title "$title" \
            --msgbox "$*" \
            20 86
    else
        echo
        echo "=== $title ==="
        printf '%s\n' "$*"
        echo
    fi
}

ask() {
    local title="$1"
    local prompt="$2"
    local default="${3:-}"
    local value=""

    if have_tui; then
        value="$(
            whiptail \
                --title "$title" \
                --inputbox "$prompt" \
                12 86 \
                "$default" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        read -rp "$prompt [$default]: " value
        value="${value:-$default}"
    fi

    printf '%s' "$value"
}

choose() {
    local title="$1"
    local prompt="$2"
    shift 2

    if have_tui; then
        whiptail \
            --title "$title" \
            --menu "$prompt" \
            24 92 14 \
            "$@" \
            3>&1 1>&2 2>&3
    else
        local args=("$@")
        local i=0

        # V76 · REGRESSIONSSCHUTZ:
        # choose() läuft in selected="$(choose ...)". Deshalb dürfen Menütext
        # und Optionen NIEMALS auf STDOUT gehen. Sonst landet der komplette
        # Menütext zusammen mit "1", "2", ... in der Variable "selected" und
        # kein case-Zweig wird getroffen.
        #
        # UI-Ausgabe -> STDERR
        # Rückgabewert -> ausschließlich STDOUT
        {
            echo
            echo "$title"
            echo "$prompt"

            while (( i < ${#args[@]} )); do
                printf '  %s) %s\n' \
                    "${args[$i]}" \
                    "${args[$((i + 1))]}"
                i=$((i + 2))
            done
        } >&2

        read -rp "Auswahl: " REPLY
        printf '%s' "$REPLY"
    fi
}

need_openrgb() {
    if [[ ! -x "$OPENRGB_BIN" ]]; then
        msg \
            "OPENRGB" \
            "OpenRGB ist noch nicht installiert.

Bitte zuerst 'Installieren / Aktualisieren' wählen."
        return 1
    fi

    return 0
}

default_main_config() {
    if [[ ! -f "$OPENRGB_CONFIG" ]]; then
        cat > "$OPENRGB_CONFIG" <<'EOF'
BOOT_MODE="unchanged"
STATIC_COLOR="FFFFFF"
STATIC_BRIGHTNESS="25"
EOF
        chmod 644 "$OPENRGB_CONFIG"
    fi
}

default_status_config() {
    if [[ ! -f "$OPENRGB_STATUS_CONFIG" ]]; then
        cat > "$OPENRGB_STATUS_CONFIG" <<'EOF'
INTERVAL="5"
BRIGHTNESS="25"

CPU_GREEN_MAX="40"
CPU_YELLOW_MAX="70"

TEMP_WARN="75"
TEMP_CRIT="85"

DISK_WARN="85"
DISK_CRIT="95"

CHECK_FAILED_UNITS="1"
CHECK_PVE_STORAGE="1"
CHECK_CLUSTER_QUORUM="1"

COLOR_LOW="00FF00"
COLOR_MEDIUM="FFFF00"
COLOR_HIGH="FF8000"
COLOR_WARNING="FF5500"
COLOR_CRITICAL="FF0000"
EOF
        chmod 644 "$OPENRGB_STATUS_CONFIG"
    fi
}

source_main_config() {
    default_main_config
    # shellcheck disable=SC1090
    source "$OPENRGB_CONFIG"
}

source_status_config() {
    default_status_config
    # shellcheck disable=SC1090
    source "$OPENRGB_STATUS_CONFIG"
}

validate_hex() {
    [[ "${1^^}" =~ ^[0-9A-F]{6}$ ]]
}

validate_int_range() {
    local value="$1"
    local min="$2"
    local max="$3"

    [[ "$value" =~ ^[0-9]+$ ]] || return 1
    (( value >= min && value <= max ))
}

find_latest_openrgb_appimage() {
    local deb_arch=""
    local app_arch=""
    local html=""
    local url=""

    deb_arch="$(dpkg --print-architecture)"

    case "$deb_arch" in
        amd64) app_arch="x86_64" ;;
        arm64) app_arch="arm64" ;;
        i386)  app_arch="i386" ;;
        armhf) app_arch="armhf" ;;
        *)
            echo "Nicht unterstützte Architektur für automatischen OpenRGB-Download: $deb_arch" >&2
            return 1
            ;;
    esac

    html="$(
        curl \
            -fsSL \
            --retry 3 \
            --retry-delay 1 \
            --connect-timeout 15 \
            --max-time 60 \
            "$OPENRGB_RELEASES_URL"
    )"

    url="$(
        python3 -c '
import html as html_mod
import re
import sys

arch = sys.argv[1]
page = html_mod.unescape(sys.stdin.read())

# Die Release-Seite ist absteigend sortiert. Der erste Treffer ist deshalb
# das aktuelle stabile AppImage für die gewünschte Architektur.
pattern = (
    r"https://codeberg\.org/OpenRGB/OpenRGB/releases/download/"
    r"[^\\\"\x27<> ]+/"
    r"OpenRGB_[^\\\"\x27<> ]+_"
    + re.escape(arch)
    + r"_[^\\\"\x27<> ]+\.AppImage"
)

match = re.search(pattern, page, re.I)
if match:
    print(match.group(0))
' "$app_arch" <<<"$html"
    )"

    [[ -n "$url" ]] || {
        echo "Aktuelles OpenRGB-AppImage konnte auf openrgb.org nicht gefunden werden." >&2
        return 1
    }

    printf '%s\n' "$url"
}

write_openrgb_units() {
    cat > "/etc/systemd/system/${OPENRGB_SERVER_SERVICE}" <<EOF
[Unit]
Description=OpenRGB SDK Server for Proxmox host RGB
After=local-fs.target
ConditionPathExists=${OPENRGB_BIN}

[Service]
Type=simple
# OpenRGB/Qt läuft auf dem Proxmox-Host ohne grafische Sitzung.
Environment=QT_QPA_PLATFORM=offscreen
ExecStart=${OPENRGB_BIN} --server --server-host ${OPENRGB_SDK_HOST} --server-port ${OPENRGB_SDK_PORT}
Restart=on-failure
RestartSec=3
User=root
Group=root

[Install]
WantedBy=multi-user.target
EOF

    cat > "/etc/systemd/system/${OPENRGB_STATUS_SERVICE}" <<EOF
[Unit]
Description=OpenRGB Proxmox health and load indicator
After=${OPENRGB_SERVER_SERVICE}
Requires=${OPENRGB_SERVER_SERVICE}

[Service]
Type=simple
ExecStart=/usr/bin/python3 ${OPENRGB_STATUS_SCRIPT}
Restart=on-failure
RestartSec=5
User=root
Group=root

[Install]
WantedBy=multi-user.target
EOF

    cat > "/etc/systemd/system/${OPENRGB_BOOT_SERVICE}" <<EOF
[Unit]
Description=Apply configured OpenRGB boot state
After=${OPENRGB_SERVER_SERVICE}
Requires=${OPENRGB_SERVER_SERVICE}

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/proxmox-openrgb --apply-boot
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
}

write_status_script() {
    cat > "$OPENRGB_STATUS_SCRIPT" <<'PYOPENRGB'
#!/usr/bin/env python3

import json
import os
from pathlib import Path
import re
import subprocess
import time

CONFIG = Path(
    "/etc/openrgb-proxmox-status.conf"
)

STATE = Path(
    "/run/openrgb-proxmox-status.json"
)

OPENRGB = "/usr/bin/openrgb"
SDK = "127.0.0.1:6742"


def read_shell_config(path):
    result = {}

    try:
        lines = path.read_text(
            encoding="utf-8"
        ).splitlines()
    except Exception:
        return result

    for line in lines:
        line = line.strip()

        if (
            not line
            or line.startswith("#")
            or "=" not in line
        ):
            continue

        key, value = line.split(
            "=",
            1,
        )

        key = key.strip()
        value = value.strip().strip(
            "\"'"
        )

        if re.fullmatch(
            r"[A-Z0-9_]+",
            key,
        ):
            result[key] = value

    return result


def cfg_int(cfg, key, default, low, high):
    try:
        value = int(
            cfg.get(
                key,
                default,
            )
        )
    except Exception:
        value = default

    return max(
        low,
        min(
            high,
            value,
        ),
    )


def cfg_bool(cfg, key, default=True):
    raw = str(
        cfg.get(
            key,
            "1" if default else "0",
        )
    ).lower()

    return raw in {
        "1",
        "true",
        "yes",
        "ja",
        "on",
    }


def cfg_color(cfg, key, default):
    value = str(
        cfg.get(
            key,
            default,
        )
    ).strip().upper()

    if not re.fullmatch(
        r"[0-9A-F]{6}",
        value,
    ):
        return default

    return value


def command(
    args,
    timeout=10,
):
    try:
        return subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except Exception:
        return None


def cpu_snapshot():
    try:
        fields = (
            Path("/proc/stat")
            .read_text(
                encoding="utf-8"
            )
            .splitlines()[0]
            .split()[1:]
        )

        values = [
            int(item)
            for item in fields
        ]

        idle = (
            values[3]
            + (
                values[4]
                if len(values) > 4
                else 0
            )
        )

        total = sum(values)

        return total, idle
    except Exception:
        return None


def cpu_percent(previous):
    current = cpu_snapshot()

    if (
        previous is None
        or current is None
    ):
        return current, 0.0

    total_delta = (
        current[0]
        - previous[0]
    )

    idle_delta = (
        current[1]
        - previous[1]
    )

    if total_delta <= 0:
        return current, 0.0

    busy = (
        total_delta
        - idle_delta
    )

    pct = (
        busy
        * 100.0
        / total_delta
    )

    return (
        current,
        max(
            0.0,
            min(
                100.0,
                pct,
            ),
        ),
    )


def max_temperature():
    values = []

    candidates = []

    candidates.extend(
        Path("/sys/class/thermal").glob(
            "thermal_zone*/temp"
        )
    )

    candidates.extend(
        Path("/sys/class/hwmon").glob(
            "hwmon*/temp*_input"
        )
    )

    for path in candidates:
        try:
            raw = float(
                path.read_text(
                    encoding="utf-8"
                ).strip()
            )

            value = (
                raw / 1000.0
                if raw > 200
                else raw
            )

            if 0.0 < value < 130.0:
                values.append(value)
        except Exception:
            continue

    if not values:
        return None

    return max(values)


def root_disk_percent():
    try:
        stat = os.statvfs("/")

        total = (
            stat.f_blocks
            * stat.f_frsize
        )

        available = (
            stat.f_bavail
            * stat.f_frsize
        )

        if total <= 0:
            return 0.0

        used = (
            total
            - available
        )

        return (
            used
            * 100.0
            / total
        )
    except Exception:
        return 0.0


def failed_units():
    result = command(
        [
            "systemctl",
            "--failed",
            "--no-legend",
            "--plain",
        ],
        timeout=8,
    )

    if result is None:
        return 0

    lines = [
        line
        for line in result.stdout.splitlines()
        if line.strip()
    ]

    return len(lines)


def inactive_pve_storage():
    if not Path(
        "/usr/sbin/pvesm"
    ).exists():
        return []

    result = command(
        [
            "/usr/sbin/pvesm",
            "status",
        ],
        timeout=10,
    )

    if (
        result is None
        or result.returncode != 0
    ):
        return []

    bad = []

    for line in result.stdout.splitlines()[1:]:
        parts = line.split()

        if len(parts) < 3:
            continue

        name = parts[0]
        status = parts[2].lower()

        if status != "active":
            bad.append(name)

    return bad


def cluster_quorate():
    if not Path(
        "/etc/pve/corosync.conf"
    ).exists():
        return True

    result = command(
        [
            "/usr/bin/pvecm",
            "status",
        ],
        timeout=10,
    )

    if (
        result is None
        or result.returncode != 0
    ):
        return False

    text = (
        result.stdout
        + "\n"
        + result.stderr
    )

    match = re.search(
        r"Quorate:\s+(Yes|No)",
        text,
        re.I,
    )

    if not match:
        return False

    return (
        match.group(1).lower()
        == "yes"
    )


def openrgb_device_indices():
    result = command(
        [
            OPENRGB,
            "--client",
            SDK,
            "--list-devices",
        ],
        timeout=15,
    )

    if result is None:
        return []

    text = (
        result.stdout
        + "\n"
        + result.stderr
    )

    devices = []

    for line in text.splitlines():
        match = re.match(
            r"^\s*(\d+):",
            line,
        )

        if not match:
            continue

        device = int(
            match.group(1)
        )

        if device not in devices:
            devices.append(device)

    return sorted(devices)


def apply_color_device(
    device,
    color,
    brightness,
):
    attempts = [
        [
            OPENRGB,
            "--client",
            SDK,
            "--device",
            str(device),
            "--mode",
            "Direct",
            "--color",
            color,
            "--brightness",
            str(brightness),
        ],
        [
            OPENRGB,
            "--client",
            SDK,
            "--device",
            str(device),
            "--mode",
            "Static",
            "--color",
            color,
            "--brightness",
            str(brightness),
        ],
        [
            OPENRGB,
            "--client",
            SDK,
            "--device",
            str(device),
            "--color",
            color,
            "--brightness",
            str(brightness),
        ],
        [
            OPENRGB,
            "--client",
            SDK,
            "--device",
            str(device),
            "--color",
            color,
        ],
    ]

    for args in attempts:
        result = command(
            args,
            timeout=15,
        )

        if (
            result is not None
            and result.returncode == 0
        ):
            return True

    return False


def apply_color(
    color,
    brightness,
):
    devices = openrgb_device_indices()

    if not devices:
        return False

    success = True

    for device in devices:
        if not apply_color_device(
            device,
            color,
            brightness,
        ):
            success = False

    return success


def write_state(payload):
    try:
        STATE.write_text(
            json.dumps(
                payload,
                ensure_ascii=False,
                indent=2,
            ) + "\n",
            encoding="utf-8",
        )
    except Exception:
        pass


def main():
    previous_cpu = cpu_snapshot()
    previous_color = None
    previous_brightness = None

    while True:
        cfg = read_shell_config(
            CONFIG
        )

        interval = cfg_int(
            cfg,
            "INTERVAL",
            5,
            2,
            60,
        )

        brightness = cfg_int(
            cfg,
            "BRIGHTNESS",
            25,
            1,
            100,
        )

        cpu_green = cfg_int(
            cfg,
            "CPU_GREEN_MAX",
            40,
            1,
            95,
        )

        cpu_yellow = cfg_int(
            cfg,
            "CPU_YELLOW_MAX",
            70,
            cpu_green + 1,
            99,
        )

        temp_warn = cfg_int(
            cfg,
            "TEMP_WARN",
            75,
            40,
            110,
        )

        temp_crit = cfg_int(
            cfg,
            "TEMP_CRIT",
            85,
            temp_warn + 1,
            120,
        )

        disk_warn = cfg_int(
            cfg,
            "DISK_WARN",
            85,
            50,
            99,
        )

        disk_crit = cfg_int(
            cfg,
            "DISK_CRIT",
            95,
            disk_warn + 1,
            100,
        )

        previous_cpu, cpu = cpu_percent(
            previous_cpu
        )

        temperature = max_temperature()
        disk = root_disk_percent()

        failed = (
            failed_units()
            if cfg_bool(
                cfg,
                "CHECK_FAILED_UNITS",
                True,
            )
            else 0
        )

        inactive_storage = (
            inactive_pve_storage()
            if cfg_bool(
                cfg,
                "CHECK_PVE_STORAGE",
                True,
            )
            else []
        )

        quorum_ok = (
            cluster_quorate()
            if cfg_bool(
                cfg,
                "CHECK_CLUSTER_QUORUM",
                True,
            )
            else True
        )

        critical_reasons = []
        warning_reasons = []

        if failed > 0:
            critical_reasons.append(
                f"{failed} fehlerhafte systemd-Unit(s)"
            )

        if inactive_storage:
            critical_reasons.append(
                "PVE-Storage inaktiv: "
                + ", ".join(
                    inactive_storage
                )
            )

        if not quorum_ok:
            critical_reasons.append(
                "Cluster nicht quorate"
            )

        if (
            temperature is not None
            and temperature >= temp_crit
        ):
            critical_reasons.append(
                f"Temperatur {temperature:.1f} C"
            )
        elif (
            temperature is not None
            and temperature >= temp_warn
        ):
            warning_reasons.append(
                f"Temperatur {temperature:.1f} C"
            )

        if disk >= disk_crit:
            critical_reasons.append(
                f"Root-Disk {disk:.1f}%"
            )
        elif disk >= disk_warn:
            warning_reasons.append(
                f"Root-Disk {disk:.1f}%"
            )

        if critical_reasons:
            state = "kritisch"
            color = cfg_color(
                cfg,
                "COLOR_CRITICAL",
                "FF0000",
            )
            reasons = critical_reasons
        elif warning_reasons:
            state = "warnung"
            color = cfg_color(
                cfg,
                "COLOR_WARNING",
                "FF5500",
            )
            reasons = warning_reasons
        elif cpu <= cpu_green:
            state = "normal"
            color = cfg_color(
                cfg,
                "COLOR_LOW",
                "00FF00",
            )
            reasons = [
                f"CPU {cpu:.1f}%"
            ]
        elif cpu <= cpu_yellow:
            state = "last_mittel"
            color = cfg_color(
                cfg,
                "COLOR_MEDIUM",
                "FFFF00",
            )
            reasons = [
                f"CPU {cpu:.1f}%"
            ]
        else:
            state = "last_hoch"
            color = cfg_color(
                cfg,
                "COLOR_HIGH",
                "FF8000",
            )
            reasons = [
                f"CPU {cpu:.1f}%"
            ]

        changed = (
            color != previous_color
            or brightness != previous_brightness
        )

        applied = True

        if changed:
            applied = apply_color(
                color,
                brightness,
            )

            if applied:
                previous_color = color
                previous_brightness = brightness

        payload = {
            "state": state,
            "color": color,
            "brightness": brightness,
            "cpu_pct": round(cpu, 1),
            "temperature_c": (
                round(
                    temperature,
                    1,
                )
                if temperature is not None
                else None
            ),
            "root_disk_pct": round(
                disk,
                1,
            ),
            "failed_units": failed,
            "inactive_storage": inactive_storage,
            "cluster_quorate": quorum_ok,
            "reasons": reasons,
            "openrgb_applied": applied,
            "updated": time.strftime(
                "%Y-%m-%d %H:%M:%S"
            ),
        }

        write_state(
            payload
        )

        time.sleep(
            interval
        )


if __name__ == "__main__":
    main()
PYOPENRGB

    chmod 755 "$OPENRGB_STATUS_SCRIPT"
    python3 -m py_compile "$OPENRGB_STATUS_SCRIPT"
}

install_update_openrgb() {
    local url=""
    local tmp=""
    local install_dir="/opt/openrgb-proxmox"
    local appimage="${install_dir}/OpenRGB.AppImage"
    local wrapper="/usr/bin/openrgb"

    echo
    echo "OpenRGB wird als offizielles AppImage von der OpenRGB-Release-Seite installiert."
    echo "Damit vermeiden wir die OpenRGB-1.0-DEB-Abhängigkeit auf hidapi-hotplug 0.15,"
    echo "die in Debian 13/Trixie nicht als reguläres Paket vorhanden ist."
    echo

    apt-get update

    apt-get install -y \
        ca-certificates \
        curl \
        python3 \
        whiptail \
        i2c-tools \
        lm-sensors \
        pciutils \
        usbutils \
        libegl1 \
        libgl1 \
        libopengl0

    # Das offizielle OpenRGB-AppImage enthält absichtlich nicht jede
    # Grafik-/Treiber-Laufzeitbibliothek des Hosts. Auf einem schlanken
    # Proxmox/Debian-13-System fehlt insbesondere libEGL.so.1 ohne libegl1.
    # Der SDK-Server benötigt die Bibliothek auch im Qt-Offscreen-Betrieb.
    ldconfig

    if ! ldconfig -p 2>/dev/null | grep -qE 'libEGL\.so\.1([[:space:]]|$)'; then
        echo "FEHLER: libEGL.so.1 fehlt trotz installiertem Paket libegl1." >&2
        return 1
    fi

    url="$(find_latest_openrgb_appimage)"

    echo "Download:"
    echo "  $url"

    tmp="$(mktemp /tmp/OpenRGB-latest.XXXXXX.AppImage)"
    trap 'rm -f -- "${tmp:-}"' RETURN

    curl \
        -fL \
        --retry 3 \
        --retry-delay 2 \
        --connect-timeout 15 \
        --max-time 300 \
        "$url" \
        -o "$tmp"

    [[ -s "$tmp" ]] || {
        echo "FEHLER: Das heruntergeladene OpenRGB-AppImage ist leer." >&2
        return 1
    }
    chmod 755 "$tmp"

    # Ein früher fehlgeschlagener .deb-Installationsversuch darf keinen
    # /usr/bin/openrgb-Pfad oder halb konfigurierten Paketstatus hinterlassen.
    systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true
    systemctl disable --now "$OPENRGB_BOOT_SERVICE" 2>/dev/null || true
    systemctl disable --now "$OPENRGB_SERVER_SERVICE" 2>/dev/null || true

    if dpkg-query -W -f='${Status}' openrgb 2>/dev/null | grep -qE 'install ok (installed|unpacked|half-configured)'; then
        apt-get purge -y openrgb 2>/dev/null || \
            dpkg --remove --force-remove-reinstreq openrgb 2>/dev/null || true
        apt-get -f install -y || true
    fi

    mkdir -p "$install_dir"
    install -m 0755 "$tmp" "$appimage"

    cat > "$wrapper" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
# PROXMOX_OPENRGB_APPIMAGE_WRAPPER
APPIMAGE="/opt/openrgb-proxmox/OpenRGB.AppImage"
[[ -x "$APPIMAGE" ]] || {
    echo "OpenRGB AppImage fehlt: $APPIMAGE" >&2
    exit 127
}
# --appimage-extract-and-run benötigt kein FUSE-Paket und ist deshalb auch auf
# einem schlanken/headless Proxmox-Host zuverlässig nutzbar.
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}"
exec "$APPIMAGE" --appimage-extract-and-run "$@"
EOF
    chmod 755 "$wrapper"
    chown root:root "$wrapper" "$appimage"

    command -v openrgb >/dev/null 2>&1 || {
        echo "FEHLER: OpenRGB-Wrapper wurde nicht installiert." >&2
        return 1
    }

    # V111 · RUNTIME-PREFLIGHT:
    # Nicht erst systemd in eine Restart-Schleife laufen lassen. Das AppImage
    # wird einmal direkt gestartet. So fallen fehlende Host-Bibliotheken wie
    # libEGL.so.1 bereits hier mit einer verständlichen Diagnose auf.
    local runtime_log="/tmp/openrgb-runtime-check.$$"
    if ! timeout 45 openrgb --version >"$runtime_log" 2>&1; then
        echo "FEHLER: OpenRGB-AppImage kann auf diesem Proxmox-Host nicht gestartet werden." >&2
        echo >&2
        cat "$runtime_log" >&2 || true
        echo >&2

        if grep -q 'libEGL.so.1' "$runtime_log" 2>/dev/null; then
            echo "Hinweis: libEGL.so.1 wird durch das Debian-Paket libegl1 bereitgestellt." >&2
        fi

        rm -f "$runtime_log"
        return 1
    fi
    rm -f "$runtime_log"

    modprobe i2c-dev 2>/dev/null || true

    cat > /etc/modules-load.d/openrgb-proxmox.conf <<'EOF'
i2c-dev
EOF

    default_main_config
    default_status_config
    write_status_script
    write_openrgb_units

    systemctl daemon-reload
    systemctl enable --now "$OPENRGB_SERVER_SERVICE"

    sleep 4

    if ! systemctl is-active --quiet "$OPENRGB_SERVER_SERVICE"; then
        echo "FEHLER: OpenRGB SDK-Server konnte nicht gestartet werden." >&2
        journalctl -u "$OPENRGB_SERVER_SERVICE" -n 80 --no-pager || true
        return 1
    fi

    echo
    echo "Installierte Version:"
    openrgb --version || true

    echo
    echo "Erkannte RGB-Geräte:"
    openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --list-devices \
        || true

    echo
    echo "Hinweis:"
    echo "Nicht jedes Mainboard/RAM-Modul wird von OpenRGB unterstützt."
    echo "Es wird nur das generische i2c-dev-Modul geladen; experimentelle"
    echo "Mainboard-spezifische Kernel-Treiber werden nicht automatisch aktiviert."

    rm -f -- "$tmp"
    trap - RETURN

    read -rp "ENTER zum Fortfahren ..."
}

ensure_server() {
    need_openrgb || return 1

    write_status_script
    write_openrgb_units

    systemctl enable --now "$OPENRGB_SERVER_SERVICE"

    sleep 2
}

show_devices() {
    need_openrgb || return 1
    ensure_server

    clear 2>/dev/null || true

    echo "============================================================"
    echo " OPENRGB · ERKANNTE GERÄTE"
    echo "============================================================"
    echo

    openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --list-detailed \
        || true

    echo
    read -rp "ENTER zum Fortfahren ..."
}

openrgb_device_indices_v77() {
    openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --list-devices \
        2>&1 \
    | sed -nE 's/^[[:space:]]*([0-9]+):.*/\1/p' \
    | sort -n -u
}

openrgb_apply_device_v77() {
    local device="$1"
    local color="${2^^}"
    local brightness="${3:-25}"
    local purpose="${4:-static}"
    local log="${DIAGNOSE_ROOT}/openrgb-device-${device}-last.log"

    : > "$log"

    # V77: OpenRGB-Modi sind gerätespezifisch.
    # Für "AUS" zuerst echten Off-Modus versuchen.
    if [[ "$purpose" == "off" ]]; then
        if openrgb \
            --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
            --device "$device" \
            --mode Off \
            >>"$log" 2>&1
        then
            echo "  Gerät $device: Off"
            return 0
        fi
    fi

    # Direct ist besonders bei RGB-RAM oft verfügbar, auch wenn Static fehlt.
    if openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --device "$device" \
        --mode Direct \
        --color "$color" \
        --brightness "$brightness" \
        >>"$log" 2>&1
    then
        echo "  Gerät $device: Direct #$color"
        return 0
    fi

    # Manche Controller können dagegen nur Static.
    if openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --device "$device" \
        --mode Static \
        --color "$color" \
        --brightness "$brightness" \
        >>"$log" 2>&1
    then
        echo "  Gerät $device: Static #$color"
        return 0
    fi

    # Letzter Fallback: Farbe im aktuellen Modus setzen.
    if openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --device "$device" \
        --color "$color" \
        --brightness "$brightness" \
        >>"$log" 2>&1
    then
        echo "  Gerät $device: Farbe #$color im vorhandenen Modus"
        return 0
    fi

    if openrgb \
        --client "${OPENRGB_SDK_HOST}:${OPENRGB_SDK_PORT}" \
        --device "$device" \
        --color "$color" \
        >>"$log" 2>&1
    then
        echo "  Gerät $device: Farbe #$color"
        return 0
    fi

    echo "  Gerät $device: FEHLER"
    echo "    Diagnose: $log"
    return 1
}

set_color_client() {
    local color="${1^^}"
    local brightness="${2:-25}"
    local purpose="${3:-static}"
    local device=""
    local found=0
    local failed=0

    need_openrgb || return 1
    ensure_server

    validate_hex "$color" || {
        msg "OPENRGB" "Ungültige Farbe: $color"
        return 1
    }

    validate_int_range "$brightness" 0 100 || {
        msg "OPENRGB" "Ungültige Helligkeit: $brightness"
        return 1
    }

    echo
    echo "OpenRGB: Geräte werden einzeln gesetzt ..."

    while IFS= read -r device; do
        [[ "$device" =~ ^[0-9]+$ ]] || continue
        found=1

        openrgb_apply_device_v77 \
            "$device" \
            "$color" \
            "$brightness" \
            "$purpose" \
        || failed=$((failed + 1))
    done < <(openrgb_device_indices_v77)

    if (( found == 0 )); then
        msg \
            "OPENRGB" \
            "OpenRGB meldet aktuell keine RGB-Geräte.

Bitte über Punkt 2 die Geräteerkennung prüfen."
        return 1
    fi

    if (( failed > 0 )); then
        echo
        echo "WARNUNG: $failed Gerät(e) konnten nicht gesetzt werden."
        echo "Diagnosen:"
        echo "  ${DIAGNOSE_ROOT}/openrgb-device-*-last.log"
        return 1
    fi

    return 0
}

rgb_off() {
    systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true

    set_color_client \
        "000000" \
        "0" \
        "off"

    source_main_config

    cat > "$OPENRGB_CONFIG" <<EOF
BOOT_MODE="off"
STATIC_COLOR="${STATIC_COLOR:-FFFFFF}"
STATIC_BRIGHTNESS="${STATIC_BRIGHTNESS:-25}"
EOF

    chmod 644 "$OPENRGB_CONFIG"

    write_openrgb_units

    systemctl enable "$OPENRGB_BOOT_SERVICE" >/dev/null 2>&1 || true

    msg \
        "OPENRGB" \
        "RGB wurde ausgeschaltet.

Startverhalten wurde auf 'Aus' gesetzt."
}

static_color_menu() {
    local color=""
    local brightness=""

    color="$(
        ask \
            "OPENRGB · FARBE" \
            "RGB-Farbe als 6-stelligen HEX-Wert ohne # eingeben." \
            "FFFFFF"
    )" || return 0

    color="${color^^}"

    validate_hex "$color" || {
        msg "OPENRGB" "Ungültiger HEX-Wert."
        return 0
    }

    brightness="$(
        ask \
            "OPENRGB · HELLIGKEIT" \
            "Helligkeit in Prozent (1-100)." \
            "25"
    )" || return 0

    validate_int_range "$brightness" 1 100 || {
        msg "OPENRGB" "Ungültige Helligkeit."
        return 0
    }

    systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true

    set_color_client \
        "$color" \
        "$brightness"

    cat > "$OPENRGB_CONFIG" <<EOF
BOOT_MODE="static"
STATIC_COLOR="$color"
STATIC_BRIGHTNESS="$brightness"
EOF

    chmod 644 "$OPENRGB_CONFIG"

    # Boot-Service verwendet denselben geräteweisen V77-Fallback.
    write_openrgb_units
    systemctl daemon-reload
    systemctl enable "$OPENRGB_BOOT_SERVICE" >/dev/null

    msg \
        "OPENRGB" \
        "Statische Farbe gesetzt:

#$color
Helligkeit: ${brightness} %

Die Einstellung wird beim Start erneut angewendet."
}

configure_status() {
    default_status_config
    source_status_config

    local interval=""
    local brightness=""
    local cpu_green=""
    local cpu_yellow=""
    local temp_warn=""
    local temp_crit=""
    local disk_warn=""
    local disk_crit=""

    interval="$(
        ask \
            "OPENRGB STATUS" \
            "Prüfintervall in Sekunden (2-60)." \
            "$INTERVAL"
    )" || return 0

    brightness="$(
        ask \
            "OPENRGB STATUS" \
            "Status-Helligkeit in Prozent (1-100)." \
            "$BRIGHTNESS"
    )" || return 0

    cpu_green="$(
        ask \
            "OPENRGB STATUS" \
            "CPU bis wieviel % = GRÜN?" \
            "$CPU_GREEN_MAX"
    )" || return 0

    cpu_yellow="$(
        ask \
            "OPENRGB STATUS" \
            "CPU bis wieviel % = GELB? Darüber = ORANGE." \
            "$CPU_YELLOW_MAX"
    )" || return 0

    temp_warn="$(
        ask \
            "OPENRGB STATUS" \
            "Temperatur-Warnschwelle in °C." \
            "$TEMP_WARN"
    )" || return 0

    temp_crit="$(
        ask \
            "OPENRGB STATUS" \
            "Temperatur-Kritisch in °C." \
            "$TEMP_CRIT"
    )" || return 0

    disk_warn="$(
        ask \
            "OPENRGB STATUS" \
            "Root-Disk Warnung ab %." \
            "$DISK_WARN"
    )" || return 0

    disk_crit="$(
        ask \
            "OPENRGB STATUS" \
            "Root-Disk Kritisch ab %." \
            "$DISK_CRIT"
    )" || return 0

    validate_int_range "$interval" 2 60 || {
        msg "OPENRGB STATUS" "Intervall ungültig."
        return 0
    }

    validate_int_range "$brightness" 1 100 || {
        msg "OPENRGB STATUS" "Helligkeit ungültig."
        return 0
    }

    validate_int_range "$cpu_green" 1 90 || {
        msg "OPENRGB STATUS" "CPU Grün-Wert ungültig."
        return 0
    }

    validate_int_range "$cpu_yellow" 2 99 || {
        msg "OPENRGB STATUS" "CPU Gelb-Wert ungültig."
        return 0
    }

    (( cpu_yellow > cpu_green )) || {
        msg "OPENRGB STATUS" "CPU Gelb muss größer als CPU Grün sein."
        return 0
    }

    validate_int_range "$temp_warn" 40 105 || {
        msg "OPENRGB STATUS" "Temperatur-Warnwert ungültig."
        return 0
    }

    validate_int_range "$temp_crit" 41 120 || {
        msg "OPENRGB STATUS" "Temperatur-Kritisch ungültig."
        return 0
    }

    (( temp_crit > temp_warn )) || {
        msg "OPENRGB STATUS" "Temperatur Kritisch muss größer als Warnung sein."
        return 0
    }

    validate_int_range "$disk_warn" 50 98 || {
        msg "OPENRGB STATUS" "Disk-Warnwert ungültig."
        return 0
    }

    validate_int_range "$disk_crit" 51 100 || {
        msg "OPENRGB STATUS" "Disk-Kritisch ungültig."
        return 0
    }

    (( disk_crit > disk_warn )) || {
        msg "OPENRGB STATUS" "Disk Kritisch muss größer als Warnung sein."
        return 0
    }

    cat > "$OPENRGB_STATUS_CONFIG" <<EOF
INTERVAL="$interval"
BRIGHTNESS="$brightness"

CPU_GREEN_MAX="$cpu_green"
CPU_YELLOW_MAX="$cpu_yellow"

TEMP_WARN="$temp_warn"
TEMP_CRIT="$temp_crit"

DISK_WARN="$disk_warn"
DISK_CRIT="$disk_crit"

CHECK_FAILED_UNITS="1"
CHECK_PVE_STORAGE="1"
CHECK_CLUSTER_QUORUM="1"

COLOR_LOW="00FF00"
COLOR_MEDIUM="FFFF00"
COLOR_HIGH="FF8000"
COLOR_WARNING="FF5500"
COLOR_CRITICAL="FF0000"
EOF

    chmod 644 "$OPENRGB_STATUS_CONFIG"

    msg \
        "OPENRGB STATUS" \
        "Statuswerte gespeichert.

GRÜN  = geringe CPU-Last
GELB  = mittlere CPU-Last
ORANGE= hohe CPU-Last / Warnung
ROT   = kritischer Fehler"
}

enable_status() {
    need_openrgb || return 1

    default_status_config
    write_status_script
    write_openrgb_units
    ensure_server

    systemctl disable --now "$OPENRGB_BOOT_SERVICE" 2>/dev/null || true

    systemctl enable --now "$OPENRGB_STATUS_SERVICE"

    source_main_config

    cat > "$OPENRGB_CONFIG" <<EOF
BOOT_MODE="status"
STATIC_COLOR="${STATIC_COLOR:-FFFFFF}"
STATIC_BRIGHTNESS="${STATIC_BRIGHTNESS:-25}"
EOF

    chmod 644 "$OPENRGB_CONFIG"

    sleep 3

    msg \
        "OPENRGB STATUS" \
        "Fehler-/Auslastungsanzeige ist aktiv.

Priorität:
1. Kritischer Fehler = ROT
2. Warnung = ORANGE/ROT
3. sonst CPU-Auslastung:
   GRÜN / GELB / ORANGE

Der Dienst schreibt nur dann eine neue RGB-Farbe,
wenn sich Farbe oder Helligkeit tatsächlich ändern."
}

disable_status() {
    systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true

    msg \
        "OPENRGB STATUS" \
        "Automatische Fehler-/Auslastungsanzeige wurde deaktiviert.

Die zuletzt gesetzte RGB-Farbe bleibt erhalten."
}

show_status() {
    clear 2>/dev/null || true

    echo "============================================================"
    echo " OPENRGB / PROXMOX STATUS"
    echo "============================================================"
    echo

    if [[ -x "$OPENRGB_BIN" ]]; then
        echo "OpenRGB:"
        "$OPENRGB_BIN" --version 2>/dev/null || true
    else
        echo "OpenRGB: nicht installiert"
    fi

    echo
    echo "SDK Server:"
    systemctl --no-pager --full status "$OPENRGB_SERVER_SERVICE" 2>/dev/null \
        | sed -n '1,12p' || true

    echo
    echo "Statusanzeige:"
    systemctl --no-pager --full status "$OPENRGB_STATUS_SERVICE" 2>/dev/null \
        | sed -n '1,12p' || true

    if [[ -f "$OPENRGB_STATE" ]]; then
        echo
        echo "Letzte Auswertung:"
        python3 -m json.tool "$OPENRGB_STATE" 2>/dev/null || cat "$OPENRGB_STATE"
    fi

    echo
    read -rp "ENTER zum Fortfahren ..."
}

boot_behavior() {
    need_openrgb || return 1
    source_main_config

    local selected=""

    selected="$(
        choose \
            "OPENRGB · STARTVERHALTEN" \
            "Was soll nach einem Host-Neustart passieren?" \
            "1" "RGB unverändert lassen" \
            "2" "RGB ausschalten" \
            "3" "Statische Farbe" \
            "4" "Fehler-/Auslastungsanzeige starten" \
            "0" "Abbrechen"
    )" || return 0

    case "$selected" in
        1)
            systemctl disable --now "$OPENRGB_BOOT_SERVICE" 2>/dev/null || true
            systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true

            cat > "$OPENRGB_CONFIG" <<EOF
BOOT_MODE="unchanged"
STATIC_COLOR="${STATIC_COLOR:-FFFFFF}"
STATIC_BRIGHTNESS="${STATIC_BRIGHTNESS:-25}"
EOF
            ;;
        2)
            rgb_off
            ;;
        3)
            static_color_menu
            ;;
        4)
            enable_status
            ;;
        0)
            return 0
            ;;
    esac
}

uninstall_openrgb() {
    local confirm=""

    if have_tui; then
        if ! whiptail \
            --title "OPENRGB DEINSTALLIEREN" \
            --yesno "OpenRGB und die Proxmox-RGB-Steuerung wirklich vom Host entfernen?" \
            12 80
        then
            return 0
        fi
    else
        read -rp "OpenRGB wirklich deinstallieren? [j/N]: " confirm

        case "${confirm,,}" in
            j|ja|y|yes)
                ;;
            *)
                return 0
                ;;
        esac
    fi

    systemctl disable --now "$OPENRGB_STATUS_SERVICE" 2>/dev/null || true
    systemctl disable --now "$OPENRGB_BOOT_SERVICE" 2>/dev/null || true
    systemctl disable --now "$OPENRGB_SERVER_SERVICE" 2>/dev/null || true

    rm -f \
        "/etc/systemd/system/${OPENRGB_STATUS_SERVICE}" \
        "/etc/systemd/system/${OPENRGB_BOOT_SERVICE}" \
        "/etc/systemd/system/${OPENRGB_SERVER_SERVICE}" \
        "$OPENRGB_STATUS_SCRIPT" \
        "$OPENRGB_CONFIG" \
        "$OPENRGB_STATUS_CONFIG" \
        /etc/modules-load.d/openrgb-proxmox.conf

    systemctl daemon-reload

    # V110: Von Proxmox installierte AppImage-Variante entfernen. Den Wrapper
    # nur löschen, wenn er eindeutig von diesem Installer stammt.
    if [[ -f /usr/bin/openrgb ]] \
       && grep -Fq 'PROXMOX_OPENRGB_APPIMAGE_WRAPPER' /usr/bin/openrgb 2>/dev/null; then
        rm -f /usr/bin/openrgb
    fi
    rm -rf /opt/openrgb-proxmox

    if dpkg-query -W -f='${Status}' openrgb 2>/dev/null \
        | grep -q 'install ok installed'
    then
        apt-get purge -y openrgb || true
    fi

    msg \
        "OPENRGB" \
        "OpenRGB wurde vom Proxmox-Host entfernt."
}

apply_boot() {
    need_openrgb || exit 0
    source_main_config

    case "${BOOT_MODE:-unchanged}" in
        off)
            ensure_server
            set_color_client "000000" "0" "off"
            ;;
        static)
            ensure_server
            set_color_client \
                "${STATIC_COLOR:-FFFFFF}" \
                "${STATIC_BRIGHTNESS:-25}"
            ;;
        status)
            write_status_script
            write_openrgb_units
            systemctl enable --now "$OPENRGB_STATUS_SERVICE"
            ;;
        *)
            ;;
    esac
}

main_menu() {
    while true; do
        local version="nicht installiert"

        if [[ -x "$OPENRGB_BIN" ]]; then
            version="$(
                "$OPENRGB_BIN" --version 2>/dev/null \
                | head -n1 \
                || true
            )"

            version="${version:-installiert}"
        fi

        local selected=""

        selected="$(
            choose \
                "OPENRGB · PROXMOX RGB-STEUERUNG" \
                "OpenRGB: ${version}

Mainboard/RAM-Erkennung hängt von der OpenRGB-Geräteunterstützung ab." \
                "1" "Installieren / auf aktuellsten offiziellen Release aktualisieren" \
                "2" "Erkannte RGB-Geräte / Zonen / Modi anzeigen" \
                "3" "RGB komplett AUS · auch nach Neustart" \
                "4" "Statische Farbe + Helligkeit setzen" \
                "5" "Fehler-/Auslastungsanzeige konfigurieren" \
                "6" "Fehler-/Auslastungsanzeige AKTIVIEREN" \
                "7" "Fehler-/Auslastungsanzeige DEAKTIVIEREN" \
                "8" "OpenRGB / Statusdienst anzeigen" \
                "9" "Startverhalten festlegen" \
                "10" "OpenRGB deinstallieren" \
                "0" "Zurück zum Proxmox Master-Installer"
        )" || return 0

        case "$selected" in
            1) install_update_openrgb ;;
            2) show_devices ;;
            3) rgb_off ;;
            4) static_color_menu ;;
            5) configure_status ;;
            6) enable_status ;;
            7) disable_status ;;
            8) show_status ;;
            9) boot_behavior ;;
            10) uninstall_openrgb ;;
            0) return 0 ;;
        esac
    done
}

if [[ "${1:-}" == "--apply-boot" ]]; then
    apply_boot
    exit 0
fi

main_menu
