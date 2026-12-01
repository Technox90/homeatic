# =============================================================================
# DASHBOARD USV-EINSTELLUNGEN / SETTINGS-SESSION
# =============================================================================
install_dashboard_ups_settings_v55() {
    header "DASHBOARD · USV-EINSTELLUNGEN"
    local patch="/tmp/pve-dashboard-ups-settings-v55.$$"
    cat > "$patch" <<'__PVE_V55_UPS_SETTINGS_SESSION__'
#@embed dashboard/payloads/180-ups-settings.sh
__PVE_V55_UPS_SETTINGS_SESSION__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}


