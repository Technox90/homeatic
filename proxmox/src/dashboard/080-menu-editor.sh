# =============================================================================
# FLEXIBLER DASHBOARD MENÜ-EDITOR V4
# =============================================================================

install_dashboard_menu_editor_v4() {
    header "DASHBOARD MENÜ-EDITOR V4"

    local patch="/tmp/pve-dashboard-menu-editor-v4.$$"

    cat > "$patch" <<'__PVE_MENU_EDITOR_V4__'
#@embed dashboard/payloads/080-menu-editor.sh
__PVE_MENU_EDITOR_V4__

    chmod 700 "$patch"
    bash "$patch"
    rm -f "$patch"

    ok "Flexibler Menü-Editor V4 ist installiert."
}


