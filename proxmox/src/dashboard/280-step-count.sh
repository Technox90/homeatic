count_install_steps() {
    local total=1

    # Subscription-WebUI-Anpassung.
    # Zusätzlich zählt jede tatsächlich ausgewählte Hauptkomponente.
    (( INSTALL_DASHBOARD )) && total=$((total + 2))
    (( INSTALL_HA )) && total=$((total + 1))
    (( INSTALL_PAPERLESS )) && total=$((total + 1))
    (( INSTALL_PIHOLE )) && total=$((total + 1))
    (( INSTALL_NETALERTX )) && total=$((total + 1))
    (( INSTALL_UPTIME )) && total=$((total + 1))
    (( INSTALL_VAULTWARDEN )) && total=$((total + 1))
    (( INSTALL_CADDY )) && total=$((total + 1))
    (( INSTALL_STIRLING )) && total=$((total + 1))
    (( INSTALL_NTFY )) && total=$((total + 1))
    (( INSTALL_FORGEJO )) && total=$((total + 1))
    (( INSTALL_SYNCTHING )) && total=$((total + 1))
    (( INSTALL_SPEEDTEST )) && total=$((total + 1))
    (( INSTALL_SCRUTINY )) && total=$((total + 1))
    (( INSTALL_MEALIE )) && total=$((total + 1))
    (( ${INSTALL_KITCHENOWL:-0} )) && total=$((total + 1))
    (( INSTALL_PBS )) && total=$((total + 1))
    (( INSTALL_PULSE )) && total=$((total + 1))
    (( INSTALL_PVEUPS )) && total=$((total + 1))
    (( INSTALL_SEMAPHORE )) && total=$((total + 1))
    (( INSTALL_POCKETID )) && total=$((total + 1))
    (( INSTALL_PROMETHEUS )) && total=$((total + 1))
    (( INSTALL_PVE_EXPORTER )) && total=$((total + 1))
    (( INSTALL_GRAFANA )) && total=$((total + 1))
    (( INSTALL_CROWDSEC )) && total=$((total + 1))
    (( INSTALL_PANGOLIN )) && total=$((total + 1))
    (( INSTALL_NEWT )) && total=$((total + 1))
    (( INSTALL_GATUS )) && total=$((total + 1))
    (( INSTALL_HOMEPAGE )) && total=$((total + 1))
    (( INSTALL_NPM )) && total=$((total + 1))
    (( INSTALL_EMQX )) && total=$((total + 1))
    (( INSTALL_OS )) && total=$((total + 1))

    # V107: eigener Installationsschritt, wenn Monitoring-Komponenten
    # tatsächlich miteinander verbunden werden.
    if (( (INSTALL_PROMETHEUS && INSTALL_PVE_EXPORTER) ||
          (INSTALL_GRAFANA && INSTALL_PROMETHEUS) )); then
        total=$((total + 1))
    fi

    if (( INSTALL_PAPERLESS || INSTALL_PIHOLE || INSTALL_NETALERTX ||
          INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY || INSTALL_STIRLING ||
          INSTALL_NTFY || INSTALL_FORGEJO || INSTALL_SYNCTHING || INSTALL_SPEEDTEST ||
          INSTALL_SCRUTINY || INSTALL_MEALIE || ${INSTALL_KITCHENOWL:-0} )); then
        total=$((total + 1))
    fi

    printf '%s\n' "$total"
}