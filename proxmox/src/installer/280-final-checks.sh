# =============================================================================
# INSTALLATIONSFORTSCHRITT V48
# =============================================================================



# =============================================================================
# V107 · FINALER FUNKTIONSTEST
# =============================================================================

final_http_check_v107() {
    local label="$1"
    local url="$2"
    local attempts="${3:-12}"
    local code="" i

    for i in $(seq 1 "$attempts"); do
        code="$(curl -k -sS --connect-timeout 3 --max-time 6 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || true)"
        if [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]; then
            ok "FINALTEST: ${label} erreichbar (${code}) · ${url}"
            return 0
        fi
        sleep 2
    done

    warn "FINALTEST: ${label} nicht erreichbar · ${url} · HTTP ${code:-000}"
    return 1
}

final_lxc_check_v107() {
    local label="$1"
    local ctid="$2"

    pct config "$ctid" >/dev/null 2>&1 || {
        warn "FINALTEST: ${label} CT ${ctid} fehlt."
        return 1
    }

    pct status "$ctid" 2>/dev/null | grep -q 'status: running' || {
        warn "FINALTEST: ${label} CT ${ctid} läuft nicht."
        return 1
    }

    ok "FINALTEST: ${label} CT ${ctid} läuft."
}

final_vm_check_v107() {
    local label="$1"
    local vmid="$2"

    qm config "$vmid" >/dev/null 2>&1 || {
        warn "FINALTEST: ${label} VM ${vmid} fehlt."
        return 1
    }

    qm status "$vmid" 2>/dev/null | grep -q 'status: running' || {
        warn "FINALTEST: ${label} VM ${vmid} läuft nicht."
        return 1
    }

    ok "FINALTEST: ${label} VM ${vmid} läuft."
}

final_secret_file_check_v107() {
    local slug="$1"
    local value="${2:-}"
    local file="${INSTALL_SECRET_DIR_V107}/${slug}-pw-${INSTALL_SECRET_STAMP_V107}.txt"

    [[ -n "$value" ]] || return 0

    if [[ ! -s "$file" ]]; then
        warn "FINALTEST: Secret-Datei fehlt/leer: $file"
        return 1
    fi

    [[ "$(stat -c '%a' "$file" 2>/dev/null || true)" == "600" ]] || {
        warn "FINALTEST: Secret-Datei hat nicht 0600: $file"
        return 1
    }

    # Der Secret-Wert muss exakt irgendwo als eigene Zeile enthalten sein.
    grep -Fqx -- "$value" "$file" || {
        warn "FINALTEST: Secret-Datei enthält nicht den erwarteten Wert: $file"
        return 1
    }

    return 0
}

final_install_validation_v107() {
    header "FINALER FUNKTIONSTEST V107"
    local failures=0
    local ct=""

    if (( INSTALL_DASHBOARD )); then
        systemctl is-active --quiet pve-sensor-web.service || { warn "FINALTEST: pve-sensor-web.service ist nicht aktiv."; failures=$((failures+1)); }
        systemctl is-active --quiet pve-sensor-collector.timer || { warn "FINALTEST: pve-sensor-collector.timer ist nicht aktiv."; failures=$((failures+1)); }
        systemctl is-active --quiet nginx || { warn "FINALTEST: nginx ist nicht aktiv."; failures=$((failures+1)); }
        final_http_check_v107 "Dashboard" "https://${DASHBOARD_IP}/" 10 || failures=$((failures+1))
    fi

    if (( INSTALL_OS )); then
        final_vm_check_v107 "${OS_LABEL}" "$OS_ID" || failures=$((failures+1))
    fi

    if (( INSTALL_HA )); then
        final_vm_check_v107 "Home Assistant" "$HA_ID" || failures=$((failures+1))
        final_http_check_v107 "Home Assistant" "http://${HA_IP}:8123/" 150 || failures=$((failures+1))
    fi

    if (( INSTALL_PAPERLESS )); then
        final_lxc_check_v107 "Paperless" "$PL_ID" || failures=$((failures+1))
        final_http_check_v107 "Paperless" "https://${PAPERLESS_IP}/" 20 || failures=$((failures+1))
    fi

    if (( INSTALL_PIHOLE )); then
        final_lxc_check_v107 "Pi-hole" "$PH_ID" || failures=$((failures+1))
        if ! pct exec "$PH_ID" -- dig @127.0.0.1 -p 5335 google.de +short +time=5 2>/dev/null | grep -q .; then
            warn "FINALTEST: Unbound 127.0.0.1:5335 liefert keine DNS-Antwort."
            failures=$((failures+1))
        else
            ok "FINALTEST: Unbound antwortet auf 5335."
        fi
        if ! pct exec "$PH_ID" -- dig @127.0.0.1 google.de +short +time=5 2>/dev/null | grep -q .; then
            warn "FINALTEST: Pi-hole Port 53 liefert keine DNS-Antwort."
            failures=$((failures+1))
        else
            ok "FINALTEST: Pi-hole DNS antwortet auf Port 53."
        fi
        if ! pct exec "$PH_ID" -- sqlite3 -readonly /opt/pihole/etc-pihole/pihole-FTL.db \
            "SELECT name FROM sqlite_master WHERE name='queries';" 2>/dev/null | grep -qx queries; then
            warn "FINALTEST: Pi-hole FTL-Datenbank/queries-View fehlt."
            failures=$((failures+1))
        else
            ok "FINALTEST: Pi-hole FTL-Datenbank ist initialisiert."
        fi
        final_http_check_v107 "Pi-hole" "http://${PIHOLE_IP}/admin/" 10 || failures=$((failures+1))
        if ! curl -fsS --max-time 8 "http://${PIHOLE_IP}:9617/metrics" 2>/dev/null | grep -q '^pihole_'; then
            warn "FINALTEST: Pi-hole Exporter liefert keine Pi-hole-Metriken auf Port 9617."
            failures=$((failures+1))
        else
            ok "FINALTEST: Pi-hole Exporter liefert echte Pi-hole-Metriken."
        fi
    fi

    if (( INSTALL_NETALERTX )); then
        final_lxc_check_v107 "NetAlertX" "$NAX_ID" || failures=$((failures+1))
        final_http_check_v107 "NetAlertX" "https://${NETALERTX_IP}/" 15 || failures=$((failures+1))
    fi

    (( INSTALL_UPTIME )) && { final_lxc_check_v107 "Uptime Kuma" "$UPTIME_ID" || failures=$((failures+1)); final_http_check_v107 "Uptime Kuma" "https://${UPTIME_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_VAULTWARDEN )) && { final_lxc_check_v107 "Vaultwarden" "$VAULTWARDEN_ID" || failures=$((failures+1)); final_http_check_v107 "Vaultwarden" "https://${VAULTWARDEN_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_CADDY )) && { final_lxc_check_v107 "Caddy" "$CADDY_ID" || failures=$((failures+1)); final_http_check_v107 "Caddy" "http://${CADDY_IP}/" 10 || failures=$((failures+1)); }
    (( INSTALL_STIRLING )) && { final_lxc_check_v107 "Stirling PDF" "$STIRLING_ID" || failures=$((failures+1)); final_http_check_v107 "Stirling PDF" "https://${STIRLING_IP}/" 20 || failures=$((failures+1)); }
    (( INSTALL_NTFY )) && { final_lxc_check_v107 "ntfy" "$NTFY_ID" || failures=$((failures+1)); final_http_check_v107 "ntfy" "https://${NTFY_IP}/" 10 || failures=$((failures+1)); }
    (( INSTALL_FORGEJO )) && { final_lxc_check_v107 "Forgejo" "$FORGEJO_ID" || failures=$((failures+1)); final_http_check_v107 "Forgejo" "https://${FORGEJO_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_SYNCTHING )) && { final_lxc_check_v107 "Syncthing" "$SYNCTHING_ID" || failures=$((failures+1)); final_http_check_v107 "Syncthing" "https://${SYNCTHING_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_SPEEDTEST )) && { final_lxc_check_v107 "Speedtest Tracker" "$SPEEDTEST_ID" || failures=$((failures+1)); final_http_check_v107 "Speedtest Tracker" "https://${SPEEDTEST_IP}/api/healthcheck" 20 || failures=$((failures+1)); }
    (( INSTALL_SCRUTINY )) && { final_lxc_check_v107 "Scrutiny" "$SCRUTINY_ID" || failures=$((failures+1)); final_http_check_v107 "Scrutiny" "https://${SCRUTINY_IP}/" 20 || failures=$((failures+1)); systemctl is-enabled --quiet scrutiny-collector.timer || { warn "FINALTEST: Scrutiny Collector Timer nicht aktiviert."; failures=$((failures+1)); }; }
    (( INSTALL_MEALIE )) && { final_lxc_check_v107 "Mealie" "$MEALIE_ID" || failures=$((failures+1)); final_http_check_v107 "Mealie" "https://${MEALIE_IP}/" 20 || failures=$((failures+1)); }
    (( INSTALL_KITCHENOWL )) && { final_lxc_check_v107 "KitchenOwl" "$KITCHENOWL_ID" || failures=$((failures+1)); final_http_check_v107 "KitchenOwl" "https://${KITCHENOWL_IP}/" 20 || failures=$((failures+1)); }

    (( INSTALL_PBS )) && { final_lxc_check_v107 "PBS" "$PBS_ID" || failures=$((failures+1)); final_http_check_v107 "PBS" "https://${PBS_IP}:8007/" 20 || failures=$((failures+1)); }
    (( INSTALL_PULSE )) && { final_lxc_check_v107 "Pulse" "$PULSE_ID" || failures=$((failures+1)); final_http_check_v107 "Pulse" "https://${PULSE_IP}/" 15 || failures=$((failures+1)); }
    (( PVEUPS_INSTALLED )) && { final_lxc_check_v107 "PVE-UPS" "$PVEUPS_ID" || failures=$((failures+1)); final_http_check_v107 "PVE-UPS" "https://${PVEUPS_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_SEMAPHORE )) && { final_lxc_check_v107 "Semaphore" "$SEMAPHORE_ID" || failures=$((failures+1)); final_http_check_v107 "Semaphore" "https://${SEMAPHORE_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_POCKETID )) && { final_lxc_check_v107 "Pocket ID" "$POCKETID_ID" || failures=$((failures+1)); final_http_check_v107 "Pocket ID" "https://${POCKETID_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_PROMETHEUS )) && { final_lxc_check_v107 "Prometheus" "$PROMETHEUS_ID" || failures=$((failures+1)); final_http_check_v107 "Prometheus" "https://${PROMETHEUS_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_PVE_EXPORTER )) && { final_lxc_check_v107 "PVE Exporter" "$PVE_EXPORTER_ID" || failures=$((failures+1)); final_http_check_v107 "PVE Exporter" "https://${PVE_EXPORTER_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_GRAFANA )) && { final_lxc_check_v107 "Grafana" "$GRAFANA_ID" || failures=$((failures+1)); final_http_check_v107 "Grafana" "https://${GRAFANA_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_PANGOLIN )) && { final_lxc_check_v107 "Pangolin" "$PANGOLIN_ID" || failures=$((failures+1)); final_http_check_v107 "Pangolin" "http://${PANGOLIN_IP}:3002/" 15 || failures=$((failures+1)); }
    if (( INSTALL_NEWT )); then
        final_lxc_check_v107 "Newt" "$NEWT_ID" || failures=$((failures+1))
        pct exec "$NEWT_ID" -- systemctl is-active --quiet newt || { warn "FINALTEST: Newt-Service nicht aktiv."; failures=$((failures+1)); }
    fi
    (( INSTALL_GATUS )) && { final_lxc_check_v107 "Gatus" "$GATUS_ID" || failures=$((failures+1)); final_http_check_v107 "Gatus" "https://${GATUS_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_HOMEPAGE )) && { final_lxc_check_v107 "Homepage" "$HOMEPAGE_ID" || failures=$((failures+1)); final_http_check_v107 "Homepage" "https://${HOMEPAGE_IP}/" 15 || failures=$((failures+1)); }
    (( INSTALL_NPM )) && { final_lxc_check_v107 "NPM" "$NPM_ID" || failures=$((failures+1)); final_http_check_v107 "NPM Admin" "http://${NPM_IP}:81/" 15 || failures=$((failures+1)); }
    if (( INSTALL_EMQX )); then
        final_lxc_check_v107 "EMQX" "$EMQX_ID" || failures=$((failures+1))
        final_http_check_v107 "EMQX Dashboard" "https://${EMQX_IP}/" 15 || failures=$((failures+1))
        if ! timeout 5 bash -c "</dev/tcp/${EMQX_IP}/1883" 2>/dev/null; then
            warn "FINALTEST: EMQX MQTT-Port 1883 ist nicht erreichbar."
            failures=$((failures+1))
        else
            ok "FINALTEST: EMQX MQTT-Port 1883 erreichbar."
        fi
    fi

    # Monitoring wird funktional geprüft, nicht nur per offenem HTTP-Port.
    if (( INSTALL_PVE_EXPORTER )); then
        if ! pct exec "$PVE_EXPORTER_ID" -- curl -fsS --max-time 8 \
            "http://127.0.0.1:9221/pve?target=${PVE_EXPORTER_TARGET_IP}" 2>/dev/null | grep -q '^pve_'; then
            warn "FINALTEST: PVE Exporter liefert keine echten Proxmox-Metriken."
            failures=$((failures+1))
        else
            ok "FINALTEST: PVE Exporter liefert echte Proxmox-Metriken."
        fi
    fi

    if (( INSTALL_PROMETHEUS && INSTALL_PVE_EXPORTER )); then
        if ! curl -fsS --max-time 8 "http://${PROMETHEUS_IP}:9090/api/v1/targets" 2>/dev/null |
            python3 -c 'import json,sys; d=json.load(sys.stdin); a=d.get("data",{}).get("activeTargets",[]); raise SystemExit(0 if any(t.get("labels",{}).get("job")=="proxmox" and t.get("health")=="up" for t in a) else 1)'; then
            warn "FINALTEST: Prometheus-Proxmox-Target ist nicht UP."
            failures=$((failures+1))
        else
            ok "FINALTEST: Prometheus sieht den Proxmox-Target als UP."
        fi
    fi

    if (( INSTALL_PROMETHEUS && INSTALL_PIHOLE )); then
        if ! curl -fsS --max-time 8 "http://${PROMETHEUS_IP}:9090/api/v1/targets" 2>/dev/null |
            python3 -c 'import json,sys; d=json.load(sys.stdin); a=d.get("data",{}).get("activeTargets",[]); raise SystemExit(0 if any(t.get("labels",{}).get("job")=="pihole" and t.get("health")=="up" for t in a) else 1)'; then
            warn "FINALTEST: Prometheus-Pi-hole-Target ist nicht UP."
            failures=$((failures+1))
        else
            ok "FINALTEST: Prometheus sieht den Pi-hole-Target als UP."
        fi
    fi

    if (( INSTALL_GRAFANA && INSTALL_PROMETHEUS )); then
        if ! curl -fsS --max-time 8 -u "admin:${GRAFANA_ADMIN_PASS}" \
            "http://${GRAFANA_IP}:3000/api/datasources/uid/prometheus-v107" 2>/dev/null |
            grep -q '"type":"prometheus"'; then
            warn "FINALTEST: Grafana Prometheus-Datasource fehlt oder ist nicht abrufbar."
            failures=$((failures+1))
        else
            ok "FINALTEST: Grafana Prometheus-Datasource vorhanden."
        fi
    fi

    # Sobald mindestens ein verwalteter TLS-Endpunkt registriert ist, müssen
    # Service und wöchentlicher Renewal-Timer tatsächlich vorhanden/aktiv sein.
    if [[ -s "${LOCAL_CA_ROOT}/managed-services.tsv" ]]; then
        systemctl is-enabled --quiet proxmox-master-tls-renew.timer || {
            warn "FINALTEST: TLS-Renewal-Timer ist nicht aktiviert."
            failures=$((failures+1))
        }
        systemctl is-active --quiet proxmox-master-tls-renew.timer || {
            warn "FINALTEST: TLS-Renewal-Timer ist nicht aktiv."
            failures=$((failures+1))
        }
        [[ -s "${LOCAL_CA_ROOT}/proxmox-local-ca.crt" && -s "${LOCAL_CA_ROOT}/proxmox-local-ca.key" ]] || {
            warn "FINALTEST: lokale Proxmox-CA ist unvollständig."
            failures=$((failures+1))
        }
    fi

    if (( NEED_GUESTS )); then
        local avail_kib avail_pct
        avail_kib="$(storage_kib_value_v107 "$DISK_STORAGE" avail)"
        avail_pct="$(pvesm status 2>/dev/null | awk -v s="$DISK_STORAGE" 'NR>1 && $1==s {print $7; exit}')"
        info "FINALTEST Storage: ${DISK_STORAGE} · frei $(kib_to_gib_ceil_v107 "${avail_kib:-0}") GB · Belegung ${avail_pct:-unbekannt}"
    fi

    persist_install_secrets_v107 || { warn "FINALTEST: Secret-Dateien konnten nicht aktualisiert werden."; failures=$((failures+1)); }

    # Explizit prüfen, dass jedes in diesem Lauf erzeugte Secret in seiner
    # eigenen Datei angekommen ist. Leere/nicht erzeugte optionale Werte werden
    # absichtlich übersprungen.
    final_secret_file_check_v107 "dashboard-control" "${DASHBOARD_CODE_FOR_FILE:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "os-${OS_NAME:-vm}-login" "${OS_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "paperless-admin" "${PAPERLESS_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "paperless-postgresql" "${DB_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "paperless-secret-key" "${SECRET_KEY:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pihole-web-api" "${PIHOLE_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pihole-home-assistant-app" "${PIHOLE_APP_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "vaultwarden-admin-token" "${VAULTWARDEN_ADMIN_TOKEN:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "stirling-admin" "${STIRLING_ADMIN_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "speedtest-admin" "${SPEEDTEST_ADMIN_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "speedtest-app-key" "${SPEEDTEST_APP_KEY:-}" || failures=$((failures+1))
    if (( INSTALL_MEALIE )); then
        final_secret_file_check_v107 "mealie-default-login" "${MEALIE_DEFAULT_PASS:-}" || failures=$((failures+1))
    fi
    final_secret_file_check_v107 "pbs-lxc-root" "${PBS_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pulse-lxc-root" "${PULSE_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pulse-admin" "${PULSE_ADMIN_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pulse-api-token" "${PULSE_API_TOKEN:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pve-ups-lxc-root" "${PVEUPS_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "semaphore-lxc-root" "${SEMAPHORE_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "semaphore-admin" "${SEMAPHORE_ADMIN_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "semaphore-cookie-hash" "${SEMAPHORE_COOKIE_HASH:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "semaphore-cookie-encryption" "${SEMAPHORE_COOKIE_ENCRYPTION:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "semaphore-access-key-encryption" "${SEMAPHORE_ACCESS_KEY_ENCRYPTION:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pocketid-lxc-root" "${POCKETID_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pocketid-encryption-key" "${POCKETID_ENCRYPTION_KEY:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "prometheus-lxc-root" "${PROMETHEUS_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pve-exporter-lxc-root" "${PVE_EXPORTER_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pve-exporter-api-token" "${PVE_EXPORTER_TOKEN_SECRET:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "grafana-lxc-root" "${GRAFANA_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "grafana-admin" "${GRAFANA_ADMIN_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "pangolin-lxc-root" "${PANGOLIN_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "newt-lxc-root" "${NEWT_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "newt-site-secret" "${NEWT_SITE_SECRET:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "gatus-lxc-root" "${GATUS_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "homepage-lxc-root" "${HOMEPAGE_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "npm-lxc-root" "${NPM_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "emqx-lxc-root" "${EMQX_ROOT_PASS:-}" || failures=$((failures+1))
    final_secret_file_check_v107 "emqx-admin" "${EMQX_ADMIN_PASS:-}" || failures=$((failures+1))

    if [[ -d "$INSTALL_SECRET_DIR_V107" ]]; then
        local bad_secret_perm=0 f mode
        while IFS= read -r f; do
            mode="$(stat -c '%a' "$f" 2>/dev/null || true)"
            [[ "$mode" == "600" ]] || { warn "FINALTEST: falsche Rechte ${mode:-?} auf $f"; bad_secret_perm=1; }
        done < <(find "$INSTALL_SECRET_DIR_V107" -maxdepth 1 -type f -name "*${INSTALL_SECRET_STAMP_V107}*.txt" -print)
        (( bad_secret_perm == 0 )) || failures=$((failures+1))
    fi

    if (( failures > 0 )); then
        warn "FINALTEST: ${failures} Prüfung(en) fehlgeschlagen."
        return 1
    fi

    ok "FINALTEST: alle ausgewählten Komponenten haben die Abschlussprüfung bestanden."
    return 0
}

# =============================================================================
# V107 · FINALER STORAGE-PREFLIGHT NACH ALLEN RESSOURCEN-EINGABEN
# =============================================================================

PLANNED_GUEST_DISK_GB_V107=0
if (( NEED_GUESTS )); then
    PLANNED_GUEST_DISK_GB_V107="$(selected_guest_disk_sum_v107)"

    if (( PLANNED_GUEST_DISK_GB_V107 > 0 )); then
        storage_capacity_preflight_v107             "$DISK_STORAGE"             "$PLANNED_GUEST_DISK_GB_V107"             "ausgewählte Installation"

        storage_available_preflight_v107             "$DISK_STORAGE"             "$PLANNED_GUEST_DISK_GB_V107"             "ausgewählte Installation"
    fi
fi

# Zugangsdaten sind bereits VOR den eigentlichen Installationsschritten
# persistent. Ein späterer Download-/Runtime-Fehler verliert daher keine
# zuvor erzeugten Passwörter.
persist_install_secrets_v107

# Falls ein späterer Installationsschritt abbricht, werden bis dahin neu
# entstandene Secrets (z. B. Semaphore-Admin oder PVE-UPS-Token) trotzdem
# nochmals extern gesichert. Der ursprüngliche Exit-Code bleibt erhalten.
persist_install_secrets_on_exit_v107() {
    local rc=$?
    trap - EXIT
    set +e
    persist_install_secrets_v107 >/dev/null 2>&1
    exit "$rc"
}
trap persist_install_secrets_on_exit_v107 EXIT

