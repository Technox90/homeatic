# =============================================================================
# V71 · DASHBOARD LAYOUT-EDITOR
# =============================================================================

install_dashboard_layout_editor_v71() {
    header "DASHBOARD · KACHEL-LAYOUT"

    local patch="/tmp/pve-dashboard-layout-v71.$$"

    cat > "$patch" <<'__PVE_DASHBOARD_LAYOUT_V71__'
#@embed dashboard/payloads/210-layout-editor.sh
__PVE_DASHBOARD_LAYOUT_V71__

    chmod +x "$patch"
    "$patch"
    rm -f "$patch"
}


