# =============================================================================
# V78 · DASHBOARD PI-HOLE EINSTELLUNGEN
# =============================================================================

install_dashboard_pihole_settings_v78() {
    header "DASHBOARD · PI-HOLE EINSTELLUNGEN"

    local patch="/tmp/pve-dashboard-pihole-settings-v78.$$"

    cat > "$patch" <<'__PVE_DASHBOARD_PIHOLE_V78__'
#@embed dashboard/payloads/220-pihole-settings.sh
__PVE_DASHBOARD_PIHOLE_V78__

    chmod +x "$patch"
    "$patch"
    rm -f "$patch"
}


