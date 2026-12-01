# =============================================================================
# DASHBOARD SERVICE-MENÜ + LINK-MANAGER
# =============================================================================

install_dashboard_extras() {
    header "DASHBOARD SERVICE-MENÜ + LINK-MANAGER"

    local menu_tmp="/tmp/pve-dashboard-service-menu-update.$$"
    local link_tmp="/tmp/pve-dashboard-link-manager-install.$$"

    cat > "$menu_tmp" <<'__PVE_MENU_UPDATE_PAYLOAD__'
#@embed dashboard/payloads/040-service-menu.sh
__PVE_MENU_UPDATE_PAYLOAD__

    chmod 700 "$menu_tmp"
    bash "$menu_tmp"
    rm -f "$menu_tmp"

    cat > "$link_tmp" <<'__PVE_LINK_MANAGER_PAYLOAD__'
#@embed dashboard/payloads/040-link-manager.sh
__PVE_LINK_MANAGER_PAYLOAD__

    chmod 700 "$link_tmp"
    bash "$link_tmp"
    rm -f "$link_tmp"

    echo
    ok "Service-Menü und Link-Manager sind installiert."
    echo
    echo "Links anzeigen:"
    echo "  pve-dashboard-link list"
    echo
    echo "Link hinzufügen:"
    echo '  pve-dashboard-link add "NAS" "https://192.168.178.183:5001"'
    echo
    echo "Mehrere Links importieren:"
    echo "  pve-dashboard-link import /root/pve-dashboard-links-beispiel.txt"
}


