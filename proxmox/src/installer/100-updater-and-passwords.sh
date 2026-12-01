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

