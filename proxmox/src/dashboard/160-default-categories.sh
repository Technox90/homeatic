# =============================================================================
# DASHBOARD STANDARDKATEGORIEN / TRENNER
# =============================================================================
install_dashboard_default_categories_v42() {
    header "DASHBOARD STANDARDKATEGORIEN / TRENNER"
    local patch="/tmp/install-dashboard-default-categories-v42.$$"
    cat > "$patch" <<'__PVE_V42_DEFAULT_CATEGORIES__'
#@embed dashboard/payloads/160-default-categories.sh
__PVE_V42_DEFAULT_CATEGORIES__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}


# =============================================================================

