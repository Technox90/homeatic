# =============================================================================
# DASHBOARD KATEGORIEN
# =============================================================================
install_dashboard_categories_v42() {
    header "DASHBOARD KATEGORIEN"
    local patch="/tmp/install_dashboard_categories_v42.$$"
    cat > "$patch" <<'__PVE_V42_INSTALL_DASHBOARD_CATEGORIES_V42__'
#@embed dashboard/payloads/130-categories.sh
__PVE_V42_INSTALL_DASHBOARD_CATEGORIES_V42__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}

