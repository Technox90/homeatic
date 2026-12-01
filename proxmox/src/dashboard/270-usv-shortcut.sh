# =============================================================================
# V95 · DASHBOARD-KURZPFAD /usv
# =============================================================================
# PVE-UPS bleibt als eigenständige Webanwendung auf seiner eigenen IP/443.
# /usv wird absichtlich NICHT als Subpath-Reverse-Proxy betrieben, weil
# absolute Asset-/API-Pfade und spätere App-Updates dadurch brechen können.
# Stattdessen liefert das Dashboard einen robusten Redirect auf PVE-UPS.

install_dashboard_usv_shortcut_v95() {
    (( PVEUPS_INSTALLED )) || return 0

    local site="/etc/nginx/sites-available/pve-sensor-dashboard"
    local target="https://${PVEUPS_IP}/"

    [[ -f "$site" ]] || {
        warn "Dashboard nginx-Konfiguration fehlt; /usv-Kurzpfad wird übersprungen."
        return 0
    }

    python3 - "$site" "$target" <<'PYUSVSHORTCUT'
#@embed dashboard/payloads/270-usv-shortcut.py
PYUSVSHORTCUT

    nginx -t || die "Dashboard /usv nginx-Konfiguration ist ungültig."
    systemctl reload nginx

    ok "Dashboard-Kurzpfad aktiv: https://${DASHBOARD_IP}/usv -> ${target}"
}

