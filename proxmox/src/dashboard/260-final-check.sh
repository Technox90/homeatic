# =============================================================================
# V69 · DASHBOARD FINALEN UI-STAND PRÜFEN
# =============================================================================

validate_dashboard_final_state_v69() {
    local index="/opt/dashboard/static/index.html"
    local app="/opt/dashboard/app.py"
    local marker=""
    local failed=0

    [[ -f "$index" ]] || {
        warn "Dashboard Finalprüfung: index.html fehlt."
        return 1
    }

    [[ -f "$app" ]] || {
        warn "Dashboard Finalprüfung: app.py fehlt."
        return 1
    }

    local index_markers=(
        'id="dashboardSettingsHubButton"'
        'id="dashboardGithubLink"'
        'PVE_SETTINGS_MENU_VISIBILITY_V133'
        'id="themeBg"'
        'PVE_CATEGORY_UI_TEST_V1'
        'PVE_CATEGORY_ASSIGNMENT_FIX_V2'
        'id="settingsHubTabCategories"'
        'id="settingsHubTabUps"'
        'PVE_UPS_UI_FIX_V3'
        'SETTINGS_REMEMBER_KEY'
        'PVE_DASHBOARD_LAYOUT_UI_V71'
        'id="settingsHubTabLayout"'
        'PVE_PIHOLE_SETTINGS_UI_V78'
        'id="settingsHubTabPihole"'
        'PVE_PIHOLE_MENU_ISOLATION_V80'
        'PVE_SETTINGS_PANELS_HOST_V81'
        'PVE_DASHBOARD_BRANDING_V154'
    )

    for marker in "${index_markers[@]}"; do
        if ! grep -Fq "$marker" "$index"; then
            warn "Dashboard Finalprüfung fehlt: $marker"
            failed=1
        fi
    done

    grep -Fq '"theme_bg"' "$app" || {
        warn "Dashboard Finalprüfung: Theme-API theme_bg fehlt."
        failed=1
    }

    grep -Fq 'PVE_UPS_SETTINGS_V2' "$app" || {
        warn "Dashboard Finalprüfung: PVE_UPS_SETTINGS_V2 fehlt."
        failed=1
    }

    grep -Fq 'PVE_DASHBOARD_LAYOUT_API_V71' "$app" || {
        warn "Dashboard Finalprüfung: Layout API V71 fehlt."
        failed=1
    }

    grep -Fq 'PVE_PIHOLE_SETTINGS_API_V78' "$app" || {
        warn "Dashboard Finalprüfung: Pi-hole Settings API V78 fehlt."
        failed=1
    }

    grep -Fq 'PVE_PIHOLE_COLLECTOR_SETTINGS_V78' /opt/dashboard/collector.py || {
        warn "Dashboard Finalprüfung: Pi-hole Collector V78 fehlt."
        failed=1
    }

    (( failed == 0 )) || return 1

    ok "Dashboard UI vollständig: Einstellungen · Kategorien · USV · Pi-hole · Layout · Login-Session"
    return 0
}

