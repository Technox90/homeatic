# =============================================================================
# V81 · SETTINGS-PANELS ALS ECHTE GESCHWISTER NORMALISIEREN
# =============================================================================

install_dashboard_settings_panels_host_v81() {
    header "DASHBOARD · SETTINGS-PANEL-HOST V81"

    local patch="/tmp/pve-dashboard-settings-panels-v81.$$"

    cat > "$patch" <<'__PVE_DASHBOARD_SETTINGS_PANELS_V81__'
#@embed dashboard/payloads/240-settings-panels.sh
__PVE_DASHBOARD_SETTINGS_PANELS_V81__

    chmod +x "$patch"
    "$patch"
    rm -f "$patch"
}

