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

