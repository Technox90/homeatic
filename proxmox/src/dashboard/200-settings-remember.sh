# =============================================================================
# DASHBOARD SETTINGS LOGIN / USV FIX V4
# =============================================================================
install_dashboard_settings_remember_v57() {
    header "DASHBOARD · SETTINGS LOGIN / USV"
    local patch="/tmp/pve-dashboard-settings-v57.$$"
    cat > "$patch" <<'__PVE_V57_SETTINGS_REMEMBER_USV_V4__'
#@embed dashboard/payloads/200-settings-remember.sh
__PVE_V57_SETTINGS_REMEMBER_USV_V4__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}

