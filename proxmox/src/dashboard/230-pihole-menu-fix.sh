# =============================================================================
# V80 · PI-HOLE SETTINGS-TAB SAUBER VOM WEBSEITEN-TAB TRENNEN
# =============================================================================

install_dashboard_pihole_menu_fix_v80() {
    header "DASHBOARD · PI-HOLE MENÜ-TRENNUNG V80"

    local patch="/tmp/pve-dashboard-pihole-menu-v80.$$"

    cat > "$patch" <<'__PVE_DASHBOARD_PIHOLE_MENU_V80__'
#@embed dashboard/payloads/230-pihole-menu-fix.sh
__PVE_DASHBOARD_PIHOLE_MENU_V80__

    chmod +x "$patch"
    "$patch"
    rm -f "$patch"
}


