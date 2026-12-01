# =============================================================================
# DASHBOARD EINSTELLUNGEN / FARBEN / HTTPS / FAVICON - V4
# =============================================================================

install_dashboard_settings_v4() {
    header "DASHBOARD EINSTELLUNGEN / FARBEN / HTTPS / FAVICON"

    local patch="/tmp/pve-dashboard-settings-v4.$$"

    cat > "$patch" <<'__PVE_DASHBOARD_SETTINGS_V4__'
#@embed dashboard/payloads/090-settings.sh
__PVE_DASHBOARD_SETTINGS_V4__

    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"

    ok "Dashboard-Einstellungen, HTTPS und Favicon sind eingerichtet."
}


