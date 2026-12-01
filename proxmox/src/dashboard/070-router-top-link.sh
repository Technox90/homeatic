# =============================================================================
# FRITZ!BOX / ROUTER FEST GANZ OBEN IM SERVER-MENÜ
# =============================================================================

install_dashboard_router_top_link() {
    header "FRITZ!BOX / ROUTER GANZ OBEN"

    local patch="/tmp/pve-dashboard-router-top.$$"

    cat > "$patch" <<'__PVE_ROUTER_TOP__'
#@embed dashboard/payloads/070-router-top-link.sh
__PVE_ROUTER_TOP__

    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"

    ok "Fritz!Box / Router ist fest als erster Menüpunkt eingetragen."
}



