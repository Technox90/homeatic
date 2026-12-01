install_community_generated_lxc() {
    local label="$1"
    local script_url="$2"
    local ctid="$3"
    local hostname="$4"
    local cidr="$5"
    local cores="$6"
    local ram_mb="$7"
    local disk_gb="$8"
    local root_pw="$9"
    local tmp

    tmp="$(mktemp "/tmp/community-${hostname}.XXXXXX.sh")"

    echo "Lade offiziellen Community-Script-Installer:"
    echo "  $script_url"

    curl -fsSL --retry 3 --retry-delay 1 --connect-timeout 15 \
        "$script_url" -o "$tmp"
    chmod 700 "$tmp"
    bash -n "$tmp" || die "${label}: heruntergeladenes Community-Script hat ungültige Bash-Syntax."

    mode=generated \
    var_ctid="$ctid" \
    var_hostname="$hostname" \
    var_cpu="$cores" \
    var_ram="$ram_mb" \
    var_disk="$disk_gb" \
    var_brg="$BRIDGE" \
    var_net="$cidr" \
    var_gateway="$GATEWAY" \
    var_ipv6_method="none" \
    var_unprivileged="1" \
    var_pw="$root_pw" \
    var_container_storage="$DISK_STORAGE" \
    var_template_storage="$IMAGE_CACHE_STORAGE" \
    var_timezone="$(pve_host_timezone)" \
    var_tags="community-script;proxmox-master" \
        bash "$tmp"

    rm -f "$tmp"

    pct config "$ctid" >/dev/null 2>&1 || \
        die "${label}: CT ${ctid} wurde nicht angelegt."

    pct set "$ctid" -onboot 1 >/dev/null

    if ! pct status "$ctid" 2>/dev/null | grep -q 'status: running'; then
        pct start "$ctid"
        sleep 5
    fi
}


install_community_generated_lxc_v65() {
    local label="$1"
    local script_url="$2"
    local ctid="$3"
    local hostname="$4"
    local cidr="$5"
    local cores="$6"
    local ram_mb="$7"
    local disk_gb="$8"
    local root_pw="$9"

    shift 9
    local extra_env=("$@")
    local tmp=""

    tmp="$(mktemp "/tmp/community-v65-${hostname}.XXXXXX.sh")"

    curl -fsSL \
        --retry 3 \
        --retry-delay 1 \
        --connect-timeout 15 \
        "$script_url" \
        -o "$tmp"

    chmod 700 "$tmp"
    bash -n "$tmp" || die "${label}: heruntergeladenes Community-Script hat ungültige Bash-Syntax."

    local stdin_payload="${COMMUNITY_STDIN_V107:-}"
    local env_args=(
        "mode=generated"
        "var_ctid=${ctid}"
        "var_hostname=${hostname}"
        "var_cpu=${cores}"
        "var_ram=${ram_mb}"
        "var_disk=${disk_gb}"
        "var_brg=${BRIDGE}"
        "var_net=${cidr}"
        "var_gateway=${GATEWAY}"
        "var_ipv6_method=none"
        "var_unprivileged=1"
        "var_pw=${root_pw}"
        "var_container_storage=${DISK_STORAGE}"
        "var_template_storage=${IMAGE_CACHE_STORAGE}"
        "var_timezone=$(pve_host_timezone)"
        "var_os=debian"
        "var_version=13"
        "var_tags=community-script;proxmox-master;v107"
    )
    env_args+=("${extra_env[@]}")

    if [[ -n "$stdin_payload" ]]; then
        printf '%b' "$stdin_payload" | env "${env_args[@]}" bash "$tmp"
    else
        env "${env_args[@]}" bash "$tmp"
    fi

    rm -f "$tmp"

    pct config "$ctid" >/dev/null 2>&1 || \
        die "${label}: CT ${ctid} wurde nicht angelegt."

    pct set "$ctid" -onboot 1 >/dev/null

    if ! pct status "$ctid" 2>/dev/null | grep -q 'status: running'; then
        pct start "$ctid"
        sleep 5
    fi
}


install_semaphore_v65() {
    install_community_generated_lxc_v65 \
        "Semaphore" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/semaphore.sh" \
        "$SEMAPHORE_ID" "semaphore" "$SEMAPHORE_CIDR" \
        "$SEMAPHORE_CORES" "$SEMAPHORE_MEMORY" "$SEMAPHORE_DISK" "$SEMAPHORE_ROOT_PASS" \
        "var_os=ubuntu" \
        "var_version=24.04"

    SEMAPHORE_ADMIN_PASS="$(pct exec "$SEMAPHORE_ID" -- cat /root/semaphore.creds 2>/dev/null | tr -d '\r\n' || true)"
    [[ -n "$SEMAPHORE_ADMIN_PASS" ]] || die "Semaphore: automatisch erzeugtes Admin-Passwort konnte nicht gelesen werden."

    # Das aktuelle Community-Script erzeugt zusätzlich drei kryptographische
    # Schlüssel in /opt/semaphore/config.json. Auch diese werden getrennt und
    # mit 0600 außerhalb des Containers gesichert.
    local semaphore_cfg
    semaphore_cfg="$(pct exec "$SEMAPHORE_ID" -- cat /opt/semaphore/config.json 2>/dev/null || true)"
    [[ -n "$semaphore_cfg" ]] || die "Semaphore: config.json konnte für die Secret-Sicherung nicht gelesen werden."
    SEMAPHORE_COOKIE_HASH="$(printf '%s' "$semaphore_cfg" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("cookie_hash", ""))')"
    SEMAPHORE_COOKIE_ENCRYPTION="$(printf '%s' "$semaphore_cfg" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("cookie_encryption", ""))')"
    SEMAPHORE_ACCESS_KEY_ENCRYPTION="$(printf '%s' "$semaphore_cfg" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("access_key_encryption", ""))')"
    [[ -n "$SEMAPHORE_COOKIE_HASH" && -n "$SEMAPHORE_COOKIE_ENCRYPTION" && -n "$SEMAPHORE_ACCESS_KEY_ENCRYPTION" ]] || \
        die "Semaphore: interne Verschlüsselungs-Secrets konnten nicht vollständig gelesen werden."
    persist_install_secrets_v107

    configure_lxc_web_standard_ports_v65 "$SEMAPHORE_ID" "Semaphore" "http" "3000"
}

install_pocketid_v65() {
    COMMUNITY_STDIN_V107="${POCKETID_PUBLIC_URL}\n" \
    install_community_generated_lxc_v65 \
        "Pocket ID" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pocketid.sh" \
        "$POCKETID_ID" "pocketid" "$POCKETID_CIDR" \
        "$POCKETID_CORES" "$POCKETID_MEMORY" "$POCKETID_DISK" "$POCKETID_ROOT_PASS"

    # Pocket ID erzeugt bei der Erstinstallation einen ENCRYPTION_KEY in .env.
    # Er gehört zur Installation und wird deshalb wie jedes andere Secret
    # separat unter /root/passwort gesichert.
    POCKETID_ENCRYPTION_KEY="$(
        pct exec "$POCKETID_ID" -- bash -lc \
            "sed -n 's/^ENCRYPTION_KEY=//p' /opt/pocket-id/.env | head -n1" 2>/dev/null |
        tr -d '\r\n'
    )"
    [[ -n "$POCKETID_ENCRYPTION_KEY" ]] || die "Pocket ID: ENCRYPTION_KEY konnte nicht gelesen werden."
    persist_install_secrets_v107

    configure_lxc_web_standard_ports_v65 "$POCKETID_ID" "Pocket ID" "http" "1411"
}

install_prometheus_v65() {
    install_community_generated_lxc_v65 \
        "Prometheus" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/prometheus.sh" \
        "$PROMETHEUS_ID" "prometheus" "$PROMETHEUS_CIDR" \
        "$PROMETHEUS_CORES" "$PROMETHEUS_MEMORY" "$PROMETHEUS_DISK" "$PROMETHEUS_ROOT_PASS"

    configure_lxc_web_standard_ports_v65 "$PROMETHEUS_ID" "Prometheus" "http" "9090"
}

install_pve_exporter_v65() {
    install_community_generated_lxc_v65 \
        "Prometheus PVE Exporter" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/prometheus-pve-exporter.sh" \
        "$PVE_EXPORTER_ID" "pve-exporter" "$PVE_EXPORTER_CIDR" \
        "$PVE_EXPORTER_CORES" "$PVE_EXPORTER_MEMORY" "$PVE_EXPORTER_DISK" "$PVE_EXPORTER_ROOT_PASS"

    # Das Community-Script legt nur Beispiel-Zugangsdaten an. V107 erzeugt
    # deshalb einen eigenen, ausschließlich lesenden PVE-API-Benutzer samt
    # Token und ersetzt die Beispielkonfiguration vollständig.
    PVE_EXPORTER_TARGET_IP="$(
        ip -4 route get "${GATEWAY:-1.1.1.1}" 2>/dev/null |
        awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}'
    )"
    [[ -n "$PVE_EXPORTER_TARGET_IP" ]] || \
        PVE_EXPORTER_TARGET_IP="$(hostname -I | awk '{print $1}')"
    [[ -n "$PVE_EXPORTER_TARGET_IP" ]] || die "PVE Exporter: Proxmox-Host-IP konnte nicht ermittelt werden."

    pveum user add prometheus@pve --comment "Prometheus PVE Exporter (read-only)" >/dev/null 2>&1 || true
    pveum acl modify / -user prometheus@pve -role PVEAuditor
    pveum user token remove prometheus@pve exporter >/dev/null 2>&1 || true

    local token_json
    token_json="$(pveum user token add prometheus@pve exporter --privsep 0 --output-format json)"
    PVE_EXPORTER_TOKEN_SECRET="$(
        printf '%s' "$token_json" |
        python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("value") or d.get("token") or "")'
    )"
    [[ -n "$PVE_EXPORTER_TOKEN_SECRET" ]] || die "PVE Exporter: API-Token wurde erzeugt, Secret konnte aber nicht gelesen werden."

    pct exec "$PVE_EXPORTER_ID" -- \
        env PVE_EXPORTER_TOKEN_SECRET="$PVE_EXPORTER_TOKEN_SECRET" bash -lc '
            set -Eeuo pipefail
            install -d -m 0755 /opt/prometheus-pve-exporter
            umask 077
            cat > /opt/prometheus-pve-exporter/pve.yml <<EOF
default:
  user: prometheus@pve
  token_name: exporter
  token_value: "${PVE_EXPORTER_TOKEN_SECRET}"
  verify_ssl: false
EOF
            chmod 600 /opt/prometheus-pve-exporter/pve.yml
            systemctl restart prometheus-pve-exporter
            systemctl is-active --quiet prometheus-pve-exporter
        '

    # Nicht nur den HTTP-Port prüfen, sondern einen echten API-Scrape gegen
    # diesen Proxmox-Host erzwingen. Nur dann gilt der Exporter als funktionsfähig.
    local exporter_ok=0
    for _ in $(seq 1 30); do
        if pct exec "$PVE_EXPORTER_ID" -- \
            curl -fsS --max-time 8 \
            "http://127.0.0.1:9221/pve?target=${PVE_EXPORTER_TARGET_IP}" 2>/dev/null |
            grep -q '^pve_'; then
            exporter_ok=1
            break
        fi
        sleep 2
    done
    (( exporter_ok == 1 )) || die "PVE Exporter: echter Proxmox-Metrik-Scrape ist fehlgeschlagen."

    configure_lxc_web_standard_ports_v65 "$PVE_EXPORTER_ID" "PVE Exporter" "http" "9221"
    persist_install_secrets_v107 || true
}

install_grafana_v65() {
    install_community_generated_lxc_v65 \
        "Grafana" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/grafana.sh" \
        "$GRAFANA_ID" "grafana" "$GRAFANA_CIDR" \
        "$GRAFANA_CORES" "$GRAFANA_MEMORY" "$GRAFANA_DISK" "$GRAFANA_ROOT_PASS"

    pct exec "$GRAFANA_ID" -- env GRAFANA_NEW_PASS="$GRAFANA_ADMIN_PASS" bash -lc '
        set -Eeuo pipefail
        if command -v grafana >/dev/null 2>&1; then
            grafana cli --homepath /usr/share/grafana admin reset-admin-password "$GRAFANA_NEW_PASS"
        elif command -v grafana-cli >/dev/null 2>&1; then
            grafana-cli --homepath /usr/share/grafana admin reset-admin-password "$GRAFANA_NEW_PASS"
        else
            echo "FEHLER: Grafana CLI wurde nicht gefunden." >&2
            exit 1
        fi
    '

    configure_lxc_web_standard_ports_v65 "$GRAFANA_ID" "Grafana" "http" "3000"
}

install_pangolin_v65() {
    install_community_generated_lxc_v65 \
        "Pangolin" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pangolin.sh" \
        "$PANGOLIN_ID" "pangolin" "$PANGOLIN_CIDR" \
        "$PANGOLIN_CORES" "$PANGOLIN_MEMORY" "$PANGOLIN_DISK" "$PANGOLIN_ROOT_PASS" \
        "var_tun=1" \
        "var_pangolin_url=${PANGOLIN_URL}" \
        "var_pangolin_email=${PANGOLIN_EMAIL}"

    ok "Pangolin lokal: http://${PANGOLIN_IP}:3002/"
    ok "Pangolin produktiv: HTTPS Port 443."
}

install_newt_v65() {
    install_community_generated_lxc_v65 \
        "Newt" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/newt.sh" \
        "$NEWT_ID" "newt" "$NEWT_CIDR" \
        "$NEWT_CORES" "$NEWT_MEMORY" "$NEWT_DISK" "$NEWT_ROOT_PASS" \
        "NEWT_ID=${NEWT_SITE_ID}" \
        "NEWT_SECRET=${NEWT_SITE_SECRET}" \
        "PANGOLIN_ENDPOINT=${NEWT_ENDPOINT}"
}

install_gatus_v65() {
    install_community_generated_lxc_v65 \
        "Gatus" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/gatus.sh" \
        "$GATUS_ID" "gatus" "$GATUS_CIDR" \
        "$GATUS_CORES" "$GATUS_MEMORY" "$GATUS_DISK" "$GATUS_ROOT_PASS"

    configure_lxc_web_standard_ports_v65 "$GATUS_ID" "Gatus" "http" "8080"
}

install_homepage_v65() {
    install_community_generated_lxc_v65 \
        "Homepage" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/homepage.sh" \
        "$HOMEPAGE_ID" "homepage" "$HOMEPAGE_CIDR" \
        "$HOMEPAGE_CORES" "$HOMEPAGE_MEMORY" "$HOMEPAGE_DISK" "$HOMEPAGE_ROOT_PASS"

    configure_lxc_web_standard_ports_v65 "$HOMEPAGE_ID" "Homepage" "http" "3000"
}

install_npm_v65() {
    install_community_generated_lxc_v65 \
        "Nginx Proxy Manager" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/nginxproxymanager.sh" \
        "$NPM_ID" "nginx-proxy-manager" "$NPM_CIDR" \
        "$NPM_CORES" "$NPM_MEMORY" "$NPM_DISK" "$NPM_ROOT_PASS"

    ok "NPM Proxy: Port 80/443 nativ."
    ok "NPM Admin: http://${NPM_IP}:81/"
}

install_crowdsec_addon_v65() {
    [[ -n "$CROWDSEC_TARGETS" ]] || {
        warn "Keine CrowdSec-Zielcontainer angegeben."
        return 0
    }

    local raw=""
    local ctid=""

    IFS=',' read -r -a crowdsec_ids <<<"$CROWDSEC_TARGETS"

    for raw in "${crowdsec_ids[@]}"; do
        ctid="${raw//[[:space:]]/}"

        [[ "$ctid" =~ ^[0-9]+$ ]] || {
            warn "CrowdSec: ungültige CT-ID '$raw'."
            continue
        }

        pct config "$ctid" >/dev/null 2>&1 || {
            warn "CrowdSec: CT ${ctid} existiert nicht."
            continue
        }

        if ! pct status "$ctid" | grep -q 'status: running'; then
            pct start "$ctid"
            sleep 3
        fi

        if pct exec "$ctid" -- bash -lc \
            't="$(mktemp)" && curl -fsSL --retry 3 --connect-timeout 10 --max-time 60 https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/tools/addon/crowdsec.sh -o "$t" && [ -s "$t" ] && bash -n "$t" && { printf "y\n" | bash "$t"; rc=$?; rm -f "$t"; exit "$rc"; }; rm -f "$t"; exit 1'
        then
            ok "CrowdSec in CT ${ctid} installiert."
        else
            warn "CrowdSec in CT ${ctid} fehlgeschlagen."
        fi
    done
}

install_emqx_v66() {
    header "EMQX MQTT BROKER INSTALLIEREN"

    COMMUNITY_STDIN_V107="\n" \
    install_community_generated_lxc_v65 \
        "EMQX" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/emqx.sh" \
        "$EMQX_ID" "emqx" "$EMQX_CIDR" \
        "$EMQX_CORES" "$EMQX_MEMORY" "$EMQX_DISK" "$EMQX_ROOT_PASS"

    configure_lxc_web_standard_ports_v65 \
        "$EMQX_ID" \
        "EMQX Dashboard" \
        "http" \
        "18083"

    echo "Setze zufälliges EMQX Dashboard-Admin-Passwort ..."

    if pct exec "$EMQX_ID" -- bash -lc 'command -v emqx >/dev/null 2>&1'; then
        pct exec "$EMQX_ID" -- emqx ctl admins passwd admin "$EMQX_ADMIN_PASS"
    elif pct exec "$EMQX_ID" -- test -x /opt/emqx/bin/emqx; then
        pct exec "$EMQX_ID" -- /opt/emqx/bin/emqx ctl admins passwd admin "$EMQX_ADMIN_PASS"
    else
        die "EMQX CLI wurde nach der Installation nicht gefunden."
    fi

    pct exec "$EMQX_ID" -- bash -lc '
set -e
if command -v emqx >/dev/null 2>&1; then
    emqx ctl status
    emqx ctl listeners || true
elif [ -x /opt/emqx/bin/emqx ]; then
    /opt/emqx/bin/emqx ctl status
    /opt/emqx/bin/emqx ctl listeners || true
else
    exit 1
fi
ss -lnt | grep -q ":18083 "
ss -lnt | grep -q ":1883 "
'

    curl -fsS --connect-timeout 4 --max-time 10 "http://${EMQX_IP}/" >/dev/null
    curl -kfsS --connect-timeout 4 --max-time 10 "https://${EMQX_IP}/" >/dev/null

    ok "EMQX MQTT Broker aktiv."
    ok "Dashboard HTTP : http://${EMQX_IP}/"
    ok "Dashboard HTTPS: https://${EMQX_IP}/"
    ok "MQTT           : mqtt://${EMQX_IP}:1883"
    ok "MQTTS          : mqtts://${EMQX_IP}:8883"
}

