# =============================================================================
# DASHBOARD USV / NAS KARTE
# =============================================================================
install_dashboard_ups_card_v53() {
    header "DASHBOARD · USV / NAS KARTE"
    local patch="/tmp/pve-dashboard-ups-card-v53.$$"
    cat > "$patch" <<'__PVE_V53_DASHBOARD_UPS_CARD__'
#@embed dashboard/payloads/170-ups-card.sh
__PVE_V53_DASHBOARD_UPS_CARD__
    chmod 700 "$patch"

    if (( PVEUPS_INSTALLED )) && [[ -n "${PVEUPS_IP:-}" ]]; then
        PVE_DASHBOARD_UPS_STATUS_URL="http://${PVEUPS_IP}/api/status" \
            bash "$patch"
    else
        PVE_DASHBOARD_UPS_STATUS_URL="http://192.168.178.111/api/status" \
            bash "$patch"
    fi

    rm -f "$patch"
}


