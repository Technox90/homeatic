# =============================================================================
# DASHBOARD MENÜ-SORTIERUNG
# =============================================================================

install_dashboard_menu_sorting() {
    header "DASHBOARD MENÜ-SORTIERUNG"

    local sort_tmp="/tmp/pve-dashboard-menu-sort-update.$$"

    cat > "$sort_tmp" <<'__PVE_DASHBOARD_SORT_PAYLOAD__'
#@embed dashboard/payloads/050-menu-sorting.sh
__PVE_DASHBOARD_SORT_PAYLOAD__

    chmod 700 "$sort_tmp"
    bash "$sort_tmp"
    rm -f "$sort_tmp"

    ok "Beliebige Service-Menü-Sortierung ist installiert."
}


