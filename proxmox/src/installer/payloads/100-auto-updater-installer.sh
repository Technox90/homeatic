#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

echo "============================================================"
echo " PROXMOX AUTO-UPDATER INSTALLIEREN"
echo "============================================================"
echo

mkdir -p \
    /home/diagnose/proxmox-auto-updater \
    /var/lib/proxmox-auto-updater \
    /root/.config/proxmox-auto-updater

chmod 700 \
    /home/diagnose/proxmox-auto-updater \
    /var/lib/proxmox-auto-updater \
    /root/.config/proxmox-auto-updater

if ! command -v jq >/dev/null 2>&1 || \
   ! command -v curl >/dev/null 2>&1 || \
   ! command -v flock >/dev/null 2>&1; then

    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        curl \
        jq \
        util-linux \
        xz-utils
fi

# V146: Der Auto-Updater wird nicht mehr doppelt im Master-Installer gepflegt.
# Die kanonische, separat getestete Version wird unten aus proxmox/tools installiert.

TOOLS_REF="7bf33669d3504c7494920a2eb09f0f4023f0b97e"
TOOLS_RAW_BASE="https://raw.githubusercontent.com/Technox90/homeatic/${TOOLS_REF}/proxmox/tools"
TOOLS_CACHE="/home/downloads/proxmox/tools/${TOOLS_REF}"

install_proxmox_tool_v141() {
    local name="$1"
    local cached="${TOOLS_CACHE}/${name}"
    local target="/usr/local/sbin/${name}"
    local tmp="${cached}.tmp"

    install -d -m 0755 -o root -g root "$TOOLS_CACHE"

    if [[ ! -s "$cached" ]]; then
        rm -f "$tmp"
        curl --fail --silent --show-error --location \
            --retry 3 --retry-delay 2 --connect-timeout 15 \
            "${TOOLS_RAW_BASE}/${name}" -o "$tmp" ||
            {
                echo "FEHLER: Proxmox-Werkzeug konnte nicht geladen werden: ${name}" >&2
                exit 1
            }

        [[ -s "$tmp" ]] || {
            echo "FEHLER: Proxmox-Werkzeug ist leer: ${name}" >&2
            exit 1
        }

        mv -f "$tmp" "$cached"
        chmod 0755 "$cached"
    fi

    case "$(head -n1 "$cached" 2>/dev/null || true)" in
        *python*)
            python3 -m py_compile "$cached" || {
                echo "FEHLER: Python-Syntaxprüfung fehlgeschlagen: ${cached}" >&2
                exit 1
            }
            rm -rf "$(dirname "$cached")/__pycache__"
            ;;
        *)
            bash -n "$cached" || {
                echo "FEHLER: Bash-Syntaxprüfung fehlgeschlagen: ${cached}" >&2
                exit 1
            }
            ;;
    esac

    install -m 0755 -o root -g root "$cached" "$target"
}

install_proxmox_tool_v141 "proxmox-auto-updater"
install_proxmox_tool_v141 "proxmox-auto-updater-config"
install_proxmox_tool_v141 "proxmox-pushover-config"
install_proxmox_tool_v141 "proxmox-external-urls"
install_proxmox_tool_v141 "proxmox-managed-updates"
chmod 700 /usr/local/sbin/proxmox-managed-updates

chmod 700 \
    /usr/local/sbin/proxmox-auto-updater \
    /usr/local/sbin/proxmox-auto-updater-config \
    /usr/local/sbin/proxmox-pushover-config \
    /usr/local/sbin/proxmox-external-urls

chown root:root \
    /usr/local/sbin/proxmox-auto-updater \
    /usr/local/sbin/proxmox-auto-updater-config \
    /usr/local/sbin/proxmox-pushover-config \
    /usr/local/sbin/proxmox-external-urls

cat > /etc/systemd/system/proxmox-auto-updater.service <<'EOF'
[Unit]
Description=Proxmox täglicher Auto-Updater
After=network-online.target pve-cluster.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/proxmox-auto-updater
Nice=10
IOSchedulingClass=best-effort
IOSchedulingPriority=7
EOF

cat > /etc/systemd/system/proxmox-auto-updater.timer <<'EOF'
[Unit]
Description=Proxmox Auto-Updater · täglicher Zeitplan konfigurierbar

[Timer]
OnCalendar=*-*-* 05:00:00
Persistent=true
AccuracySec=1s
Unit=proxmox-auto-updater.service

[Install]
WantedBy=timers.target
EOF

# V141: Benutzerdefinierte Update-Uhrzeit bei Installer-Updates erhalten.
SCHEDULE_CONF="/root/.config/proxmox-auto-updater/schedule.env"
TIMER_DROPIN_DIR="/etc/systemd/system/proxmox-auto-updater.timer.d"
TIMER_DROPIN_FILE="${TIMER_DROPIN_DIR}/schedule.conf"

if [[ -f "$SCHEDULE_CONF" ]]; then
    # shellcheck disable=SC1090
    source "$SCHEDULE_CONF"

    if [[ "${AUTO_UPDATE_TIME:-}" =~ ^([0-9]{2}):([0-9]{2})$ ]] &&
       (( 10#${BASH_REMATCH[1]} <= 23 && 10#${BASH_REMATCH[2]} <= 59 )); then
        install -d -m 0755 -o root -g root "$TIMER_DROPIN_DIR"

        cat > "$TIMER_DROPIN_FILE" <<EOF_V141_TIMER
[Timer]
OnCalendar=
OnCalendar=*-*-* ${AUTO_UPDATE_TIME}:00
EOF_V141_TIMER

        chmod 644 "$TIMER_DROPIN_FILE"
    fi
fi

systemctl daemon-reload
systemctl enable --now proxmox-auto-updater.timer

echo
echo "[OK] Auto-Updater installiert."
echo
echo "Zeitplan:"
systemctl list-timers proxmox-auto-updater.timer --no-pager || true
echo
echo "Auto-Updater konfigurieren:"
echo "  proxmox-auto-updater-config"
echo
echo "Pushover konfigurieren:"
echo "  proxmox-pushover-config"
echo
echo "Manueller Lauf:"
echo "  proxmox-auto-updater"
echo
echo "Standard-Zeit: 05:00 Uhr. Die Uhrzeit kann im Auto-Updater-Menü geändert werden."
echo "Pushover ist optional und wird über ein eigenes Menü verwaltet."

