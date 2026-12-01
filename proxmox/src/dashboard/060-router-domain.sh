# =============================================================================
# DASHBOARD ROUTER + DOMAIN-SPEICHER-FIX V3
# =============================================================================

install_dashboard_router_domain_fix() {
    header "DASHBOARD ROUTER + DOMAIN-SPEICHER-FIX"

    local patch="/tmp/pve-dashboard-router-domain-fix.$$"

    cat > "$patch" <<'__PVE_ROUTER_DOMAIN_FIX__'
#@embed dashboard/payloads/060-router-domain-fix.sh
__PVE_ROUTER_DOMAIN_FIX__

    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"

    ok "Router ist fest auf Position 1 und Domain-Speichern wurde aktualisiert."
}


