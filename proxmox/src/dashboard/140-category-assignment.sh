# =============================================================================
# DASHBOARD KATEGORIE-ZUORDNUNG
# =============================================================================
install_dashboard_category_assignment_v42() {
    header "DASHBOARD KATEGORIE-ZUORDNUNG"
    local patch="/tmp/install_dashboard_category_assignment_v42.$$"
    cat > "$patch" <<'__PVE_V42_INSTALL_DASHBOARD_CATEGORY_ASSIGNMENT_V42__'
#@embed dashboard/payloads/140-category-assignment.sh
__PVE_V42_INSTALL_DASHBOARD_CATEGORY_ASSIGNMENT_V42__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}

