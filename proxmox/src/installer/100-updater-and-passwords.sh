# -----------------------------------------------------------------------------
# Auto-Updater mit änderbarer Tageszeit + getrennte Pushover-Konfiguration
# -----------------------------------------------------------------------------

install_proxmox_auto_updater() {
    local installer="/tmp/proxmox-auto-updater-install.$$"

    cat > "$installer" <<'__AUTO_UPDATER_INSTALLER__'
#@embed installer/payloads/100-auto-updater-installer.sh
__AUTO_UPDATER_INSTALLER__

    chmod 700 "$installer"
    bash "$installer"
    rm -f "$installer"
}

# V116:
# Der Auto-Updater darf hier NICHT gestartet werden. Auf einem frischen
# Proxmox-Host sind standardmäßig noch Enterprise-Repositories aktiv und der
# eingebettete Installer benötigt ggf. Pakete (z. B. jq). Sein apt-get update
# würde sonst vor dem No-Subscription-Preflight mit HTTP 401 abbrechen.
# Der Aufruf erfolgt deshalb erst im Startup-Preflight weiter unten.


# -----------------------------------------------------------------------------
# Installations-Passwörter anzeigen
# -----------------------------------------------------------------------------

install_password_viewer_tool() {
    local tool="/usr/local/sbin/proxmox-passwoerter"

    cat > "$tool" <<'__PROXMOX_PASSWORD_VIEWER__'
#@embed installer/payloads/100-password-viewer.sh
__PROXMOX_PASSWORD_VIEWER__

    chmod 700 "$tool"
    chown root:root "$tool"
}

install_password_viewer_tool

# -----------------------------------------------------------------------------
# V187 · Statusbericht (nur lesend, ohne Passwörter/Tokens)
# -----------------------------------------------------------------------------
install_status_report_tool_v187() {
    local tool="/usr/local/sbin/proxmox-status-report"
    local tmp="${tool}.tmp"

    cat > "$tmp" <<'__PROXMOX_STATUS_REPORT_V187__'
#@embed installer/payloads/100-status-report.py
__PROXMOX_STATUS_REPORT_V187__

    if ! python3 -m py_compile "$tmp" 2>/dev/null; then
        rm -f -- "$tmp"
        warn "Statusbericht-Tool konnte nicht geprüft werden; bestehende Version bleibt."
        return 0
    fi
    chmod 700 "$tmp"
    chown root:root "$tmp"
    mv -f -- "$tmp" "$tool"
    rm -rf -- "/usr/local/sbin/__pycache__"
}

install_status_report_tool_v187

# -----------------------------------------------------------------------------
# V189 · Backup sofort (selbstbeendende Anzeige) + nächtliches Host-Backup
# -----------------------------------------------------------------------------
install_backup_tools_v189() {
    local name tmp changed=0
    for name in proxmox-host-backup proxmox-backup-jetzt; do
        tmp="/usr/local/sbin/${name}.tmp"
        case "$name" in
            proxmox-host-backup)
                cat > "$tmp" <<'__PROXMOX_HOST_BACKUP_V189__'
#@embed installer/payloads/100-host-backup.sh
__PROXMOX_HOST_BACKUP_V189__
                ;;
            proxmox-backup-jetzt)
                cat > "$tmp" <<'__PROXMOX_BACKUP_NOW_V189__'
#@embed installer/payloads/100-backup-now.sh
__PROXMOX_BACKUP_NOW_V189__
                ;;
        esac
        if ! bash -n "$tmp" 2>/dev/null; then
            rm -f -- "$tmp"
            warn "${name}: Syntaxprüfung fehlgeschlagen; bestehende Version bleibt."
            continue
        fi
        chmod 700 "$tmp"
        chown root:root "$tmp"
        mv -f -- "$tmp" "/usr/local/sbin/${name}"
    done

    local unit_dir=/etc/systemd/system
    local service_text timer_text
    service_text='[Unit]
Description=Proxmox Host-Backup (Konfiguration, /home/Data, Passwortdateien)
After=network-online.target remote-fs.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/proxmox-host-backup
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=2h
'
    timer_text='[Unit]
Description=Proxmox Host-Backup täglich vor dem Gäste-Backup

[Timer]
OnCalendar=*-*-* 01:15:00
Persistent=true

[Install]
WantedBy=timers.target
'
    if [[ "$(cat "$unit_dir/proxmox-host-backup.service" 2>/dev/null)" != "${service_text%$'\n'}" ]]; then
        printf '%s' "$service_text" > "$unit_dir/proxmox-host-backup.service"; changed=1
    fi
    if [[ "$(cat "$unit_dir/proxmox-host-backup.timer" 2>/dev/null)" != "${timer_text%$'\n'}" ]]; then
        printf '%s' "$timer_text" > "$unit_dir/proxmox-host-backup.timer"; changed=1
    fi
    if (( changed )); then
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    systemctl enable --now proxmox-host-backup.timer >/dev/null 2>&1 ||
        warn "Host-Backup-Timer konnte nicht aktiviert werden."
}

install_backup_tools_v189
