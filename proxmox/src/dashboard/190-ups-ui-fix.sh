# =============================================================================
# DASHBOARD USV UI FIX V3
# =============================================================================
install_dashboard_ups_ui_fix_v56() {
    header "DASHBOARD · USV UI"
    local patch="/tmp/pve-dashboard-ups-ui-v56.$$"
    cat > "$patch" <<'__PVE_V56_UPS_UI_FIX_V3__'
#@embed dashboard/payloads/190-ups-ui-fix.sh
__PVE_V56_UPS_UI_FIX_V3__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}


