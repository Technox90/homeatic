# =============================================================================
# DASHBOARD FESTE MENÜPUNKTE ENTFERNEN
# =============================================================================
install_dashboard_menu_cleanup_v42() {
    header "DASHBOARD FESTE MENÜPUNKTE ENTFERNEN"
    local patch="/tmp/install_dashboard_menu_cleanup_v42.$$"
    cat > "$patch" <<'__PVE_V42_INSTALL_DASHBOARD_MENU_CLEANUP_V42__'
#@embed dashboard/payloads/150-menu-cleanup.sh
__PVE_V42_INSTALL_DASHBOARD_MENU_CLEANUP_V42__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}

