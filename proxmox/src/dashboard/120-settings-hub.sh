# =============================================================================
# DASHBOARD EINSTELLUNGEN - GEMEINSAMES FENSTER
# =============================================================================
install_dashboard_settings_hub_v42() {
    header "DASHBOARD EINSTELLUNGEN - GEMEINSAMES FENSTER"
    local patch="/tmp/install_dashboard_settings_hub_v42.$$"
    cat > "$patch" <<'__PVE_V42_INSTALL_DASHBOARD_SETTINGS_HUB_V42__'
#@embed dashboard/payloads/120-settings-hub.sh
__PVE_V42_INSTALL_DASHBOARD_SETTINGS_HUB_V42__
    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"
}

