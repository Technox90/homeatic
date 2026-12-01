# =============================================================================
# PI-HOLE + UNBOUND
# =============================================================================

install_pihole_standard_lists_v82() {
    local ct_id="${1:-$PH_ID}"
    local host_script="/tmp/pihole-standardlisten-v82-${ct_id}.sh"
    local ct_script="/root/pihole-standardlisten-v82.sh"

    cat > "$host_script" <<'__PIHOLE_STANDARDLISTEN_V82__'
#@embed installer/payloads/190-pihole-standard-lists.sh
__PIHOLE_STANDARDLISTEN_V82__

    chmod +x "$host_script"

    pct push \
        "$ct_id" \
        "$host_script" \
        "$ct_script"

    rm -f "$host_script"

    if pct exec "$ct_id" -- bash "$ct_script"; then
        pct exec "$ct_id" -- rm -f "$ct_script" 2>/dev/null || true
        ok "Pi-hole Block- und Allowlisten V115 eingetragen."
    else
        warn "Pi-hole Standardlisten konnten nicht vollständig eingerichtet werden."
        warn "CT-Skript bleibt zur Diagnose erhalten: $ct_script"
        return 1
    fi
}

install_pihole_local_dns_v131() {
    local ct_id="${1:-$PH_ID}"
    local host_script="/tmp/pihole-local-dns-v131-${ct_id}.sh"
    local ct_script="/root/pihole-local-dns-v131.sh"

    cat > "$host_script" <<'__PIHOLE_LOCAL_DNS_V131__'
#!/usr/bin/env bash
set -Eeuo pipefail

DNS_URL="https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/pihole/dns/custom.list"
CNAME_URL="https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/pihole/cname/cname.txt"

DNS_TMP="/tmp/pihole-dns-hosts.txt"
CNAME_TMP="/tmp/pihole-cname.txt"

echo "============================================================"
echo " PI-HOLE V6 LOKALE DNS-/CNAME-EINTRÄGE V131"
echo "============================================================"
echo

docker ps --format '{{.Names}}' | grep -qx pihole || {
    echo "FEHLER: Docker-Container 'pihole' läuft nicht."
    exit 1
}

curl -fsSL --retry 3 --connect-timeout 10 "$DNS_URL" -o "$DNS_TMP"
curl -fsSL --retry 3 --connect-timeout 10 "$CNAME_URL" -o "$CNAME_TMP"

declare -a DNS_ITEMS=()
DNS_FIRST_IP=""
DNS_FIRST_HOST=""

while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ -n "${line//[[:space:]]/}" ]] || continue

    read -r ip host extra <<< "$line"

    [[ -n "${ip:-}" && -n "${host:-}" && -z "${extra:-}" ]] || {
        echo "FEHLER: Ungültige DNS-Zeile: $line"
        exit 1
    }

    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || {
        echo "FEHLER: Ungültige IPv4-Adresse: $ip"
        exit 1
    }

    [[ "$host" =~ ^[A-Za-z0-9._-]+$ ]] || {
        echo "FEHLER: Ungültiger DNS-Hostname: $host"
        exit 1
    }

    DNS_ITEMS+=("\"${ip} ${host}\"")

    if [[ -z "$DNS_FIRST_IP" ]]; then
        DNS_FIRST_IP="$ip"
        DNS_FIRST_HOST="$host"
    fi
done < "$DNS_TMP"

(( ${#DNS_ITEMS[@]} > 0 )) || {
    echo "FEHLER: Keine lokalen DNS-Einträge aus $DNS_URL geladen."
    exit 1
}

DNS_JSON="[$(IFS=,; echo "${DNS_ITEMS[*]}")]"

echo "Setze Pi-hole-v6 dns.hosts ..."
docker exec pihole pihole-FTL --config dns.hosts "$DNS_JSON"

declare -a CNAME_ITEMS=()
CNAME_ALIAS=""
CNAME_TARGET=""

while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ -n "${line//[[:space:]]/}" ]] || continue

    read -r alias target extra <<< "$line"

    [[ -n "${alias:-}" && -n "${target:-}" && -z "${extra:-}" ]] || {
        echo "FEHLER: Ungültige CNAME-Zeile: $line"
        exit 1
    }

    [[ "$alias" =~ ^[A-Za-z0-9._-]+$ && "$target" =~ ^[A-Za-z0-9._-]+$ ]] || {
        echo "FEHLER: Ungültiger CNAME: $alias -> $target"
        exit 1
    }

    CNAME_ITEMS+=("\"${alias},${target}\"")

    if [[ -z "$CNAME_ALIAS" ]]; then
        CNAME_ALIAS="$alias"
        CNAME_TARGET="$target"
    fi
done < "$CNAME_TMP"

(( ${#CNAME_ITEMS[@]} > 0 )) || {
    echo "FEHLER: Keine CNAME-Einträge aus $CNAME_URL geladen."
    exit 1
}

CNAME_JSON="[$(IFS=,; echo "${CNAME_ITEMS[*]}")]"
docker exec pihole pihole-FTL --config dns.cnameRecords "$CNAME_JSON"

rm -f "$DNS_TMP" "$CNAME_TMP"

docker restart pihole >/dev/null

READY=0
for _ in $(seq 1 30); do
    if dig +short @127.0.0.1 "$DNS_FIRST_HOST" A +time=2 2>/dev/null | grep -Fxq "$DNS_FIRST_IP"; then
        READY=1
        break
    fi
    sleep 2
done

(( READY == 1 )) || {
    echo "FEHLER: Lokaler DNS-Eintrag $DNS_FIRST_HOST -> $DNS_FIRST_IP ist nicht auflösbar."
    docker logs --tail 80 pihole 2>/dev/null || true
    exit 1
}

CNAME_RESULT="$(
    dig +short @127.0.0.1 "$CNAME_ALIAS" CNAME +time=2 2>/dev/null |
    head -n1 |
    sed 's/[.]$//'
)"

[[ "$CNAME_RESULT" == "$CNAME_TARGET" ]] || {
    echo "FEHLER: CNAME $CNAME_ALIAS -> $CNAME_TARGET wurde nicht korrekt aktiviert."
    echo "Antwort: ${CNAME_RESULT:-<leer>}"
    exit 1
}

echo "Lokale DNS-Einträge (dns.hosts): ${#DNS_ITEMS[@]}"
echo "CNAME-Einträge: ${#CNAME_ITEMS[@]}"
echo "DNS-Test: $DNS_FIRST_HOST -> $DNS_FIRST_IP [OK]"
echo "CNAME-Test: $CNAME_ALIAS -> $CNAME_TARGET [OK]"
__PIHOLE_LOCAL_DNS_V131__

    chmod +x "$host_script"

    pct push \
        "$ct_id" \
        "$host_script" \
        "$ct_script"

    rm -f "$host_script"

    if pct exec "$ct_id" -- bash "$ct_script"; then
        pct exec "$ct_id" -- rm -f "$ct_script" 2>/dev/null || true
        ok "Pi-hole-v6 lokale DNS- und CNAME-Einträge eingerichtet."
    else
        warn "Pi-hole lokale DNS-/CNAME-Einträge konnten nicht vollständig eingerichtet werden."
        warn "CT-Skript bleibt zur Diagnose erhalten: $ct_script"
        return 1
    fi
}

install_pihole_dns_sync_v131() {
    local ct_id="${1:-$PH_ID}"
    local sync_dir="/etc/pve-pihole-dns-sync"
    local helper="/usr/local/sbin/pve-pihole-dns-sync"
    local base_file="${sync_dir}/custom.list.base"
    local base_url="https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/pihole/dns/custom.list"

    header "PI-HOLE V6 DNS-SYNC · PROXMOX + DASHBOARD"

    mkdir -p "$sync_dir" /var/lib/pve-sensor-dashboard-web /var/lib/pve-pihole-dns-sync
    chmod 755 "$sync_dir" /var/lib/pve-pihole-dns-sync

    if ! curl -fsSL --retry 3 --connect-timeout 10 "$base_url" -o "${base_file}.tmp"; then
        warn "GitHub-DNS-Basis konnte nicht geladen werden."
        : > "${base_file}.tmp"
    fi

    mv -f "${base_file}.tmp" "$base_file"
    chmod 644 "$base_file"

    cat > "$helper" <<'PY_SYNC'
#@embed installer/payloads/190-pihole-dns-sync.py
PY_SYNC

    chmod 755 "$helper"

    cat > /etc/systemd/system/pve-pihole-dns-sync.service <<EOF
[Unit]
Description=Synchronize Proxmox and Dashboard IPs to Pi-hole v6 local DNS
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${helper}
EOF

    cat > /etc/systemd/system/pve-pihole-dns-sync.path <<'EOF'
[Unit]
Description=Watch Dashboard links for Pi-hole DNS synchronization

[Path]
PathChanged=/var/lib/pve-sensor-dashboard-web/links.json
Unit=pve-pihole-dns-sync.service

[Install]
WantedBy=multi-user.target
EOF

    cat > /etc/systemd/system/pve-pihole-dns-sync.timer <<'EOF'
[Unit]
Description=Periodic Pi-hole DNS synchronization

[Timer]
OnBootSec=2min
OnUnitActiveSec=10min
RandomizedDelaySec=20s
Persistent=true
Unit=pve-pihole-dns-sync.service

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload
    systemctl enable --now pve-pihole-dns-sync.path
    systemctl enable --now pve-pihole-dns-sync.timer

    if systemctl start pve-pihole-dns-sync.service; then
        ok "Pi-hole-v6 DNS-Sync eingerichtet und initial ausgeführt."
    else
        systemctl status pve-pihole-dns-sync.service --no-pager -l || true
        journalctl -u pve-pihole-dns-sync.service -n 80 --no-pager || true
        if (( OPTIMAL_INSTALL )); then
            die "Pi-hole DNS-Sync konnte im Optimalmodus nicht initialisiert werden."
        fi
        warn "Pi-hole DNS-Sync konnte nicht initialisiert werden."
        return 1
    fi

    echo "  Quelle: Proxmox-Gäste > Dashboard > GitHub-Fallback"
    echo "  Pi-hole-v6 Ziel: dns.hosts"
    echo "  Dashboard-Watcher: aktiv"
    echo "  Fallback-Timer: alle 10 Minuten"
}

generate_pihole_app_password_v83() {
    local ip="$1"
    local admin_password="$2"

    PIHOLE_URL="http://${ip}" \
    PIHOLE_ADMIN_PASS="$admin_password" \
    python3 <<'PY'
#@embed installer/payloads/190-pihole-app-password.py
PY
}

install_pihole() {
    header "PI-HOLE + UNBOUND INSTALLIEREN"

    prepare_ct_cache_dirs "pihole"

    local root_hints_cache="${PIHOLE_DOWNLOAD_CACHE}/named.root"

    cache_download \
        "https://www.internic.net/domain/named.root" \
        "$root_hints_cache" \
        "Unbound Root-Hints"

    pct create "$PH_ID" "$TEMPLATE_VOL" \
        --hostname pihole \
        --ostype debian \
        --unprivileged 1 \
        --features nesting=1,keyctl=1 \
        --cores "$PH_CORES" \
        --memory "$PH_MEMORY" \
        --swap 512 \
        --rootfs "${DISK_STORAGE}:${PH_DISK}" \
        --mp0 "${DOCKER_IMAGE_CACHE_DIR},mp=/mnt/docker-image-cache" \
        --mp1 "${CT_APT_ARCHIVES},mp=/var/cache/apt/archives" \
        --mp2 "${CT_APT_LISTS},mp=/var/lib/apt/lists" \
        --net0 "name=eth0,bridge=${BRIDGE},ip=${PIHOLE_CIDR},gw=${GATEWAY},type=veth" \
        --nameserver "$GATEWAY" \
        --onboot 1 \
        --start 1

    sleep 5

    install_docker_in_ct "$PH_ID"

    pct exec "$PH_ID" -- bash -lc '
        set -Eeuo pipefail
        export DEBIAN_FRONTEND=noninteractive

        apt-get update
        apt-get install -y unbound unbound-anchor dnsutils curl sqlite3

        systemctl disable --now systemd-resolved 2>/dev/null || true

        mkdir -p /var/lib/unbound

        cat > /etc/unbound/unbound.conf.d/pi-hole.conf <<EOF
server:
    verbosity: 0
    interface: 127.0.0.1
    port: 5335

    do-ip4: yes
    do-udp: yes
    do-tcp: yes

    do-ip6: no
    prefer-ip6: no

    root-hints: "/var/lib/unbound/root.hints"

    harden-glue: yes
    harden-dnssec-stripped: yes
    qname-minimisation: yes
    aggressive-nsec: yes
    prefetch: yes

    edns-buffer-size: 1232

    hide-identity: yes
    hide-version: yes

    private-address: 10.0.0.0/8
    private-address: 172.16.0.0/12
    private-address: 192.168.0.0/16
    private-address: 169.254.0.0/16
    private-address: fd00::/8
    private-address: fe80::/10
EOF

        mkdir -p /opt/pihole/etc-pihole
    '

    pct push \
        "$PH_ID" \
        "$root_hints_cache" \
        /var/lib/unbound/root.hints

    pct exec "$PH_ID" -- bash -lc '
        set -Eeuo pipefail
        chown unbound:unbound /var/lib/unbound/root.hints
        chmod 644 /var/lib/unbound/root.hints
        unbound-checkconf
        systemctl enable unbound
        systemctl restart unbound
        sleep 2
        ss -lntup | grep -qE "127\.0\.0\.1:5335" || {
            echo "FEHLER: Unbound lauscht nach Neustart nicht auf 127.0.0.1:5335." >&2
            systemctl status unbound --no-pager >&2 || true
            exit 1
        }
    '

    cat > /tmp/pihole-compose.yml <<EOF
services:

  pihole:
    image: pihole/pihole:latest
    container_name: pihole
    network_mode: host
    restart: unless-stopped

    environment:
      TZ: "$(pve_host_timezone)"

      # V83: Web/API-Passwort ist aktiv.
      # Dadurch liefert Pi-hole v6 echte API-Sessions (SID) und ist
      # mit der offiziellen Home-Assistant-Pi-hole-Integration kompatibel.
      FTLCONF_webserver_api_password: "${PIHOLE_PASS}"
      FTLCONF_webserver_api_app_sudo: "false"

      FTLCONF_dns_upstreams: "127.0.0.1#5335"
      FTLCONF_dns_listeningMode: "LOCAL"
      FTLCONF_dns_queryLogging: "true"

    volumes:
      - /opt/pihole/etc-pihole:/etc/pihole

  # V113: Pi-hole Prometheus Exporter direkt im vorhandenen Pi-hole-LXC.
  # Kein zusätzlicher LXC nötig. Der Exporter nutzt intern die lokale Pi-hole-API
  # und bindet seinen Metrik-Endpunkt gezielt an die Pi-hole-IP auf Port 9617.
  pihole-exporter:
    image: ekofr/pihole-exporter:v1.2.0
    container_name: pihole-exporter
    network_mode: host
    restart: unless-stopped
    depends_on:
      - pihole
    environment:
      PIHOLE_PROTOCOL: "http"
      PIHOLE_HOSTNAME: "127.0.0.1"
      PIHOLE_PORT: "80"
      PIHOLE_PASSWORD: "${PIHOLE_PASS}"
      BIND_ADDR: "${PIHOLE_IP}"
      PORT: "9617"
EOF

    pct push \
        "$PH_ID" \
        /tmp/pihole-compose.yml \
        /opt/pihole/docker-compose.yml

    rm -f /tmp/pihole-compose.yml

    pct exec "$PH_ID" -- bash -lc '
        set -Eeuo pipefail
        cd /opt/pihole

        # V105 migration guard: ältere Dashboard-Versionen konnten beim frühen
        # Statistik-Test eine leere pihole-FTL.db erzeugen. Eine 0-Byte-Datei
        # vor dem ersten FTL-Start ist wertlos und wird sicher entfernt.
        if [[ -f /opt/pihole/etc-pihole/pihole-FTL.db && ! -s /opt/pihole/etc-pihole/pihole-FTL.db ]]; then
            rm -f /opt/pihole/etc-pihole/pihole-FTL.db
        fi

        docker compose config -q
        /usr/local/sbin/docker-cache-pull .
        docker compose up -d
        docker compose ps
    '

    sleep 12

    # V105: FTL muss eine echte Langzeitdatenbank mit dem queries-View erzeugt
    # haben, bevor die Dashboard-Statistik darauf zugreift.
    if ! pct exec "$PH_ID" -- bash -lc '
        set -Eeuo pipefail
        DB=/opt/pihole/etc-pihole/pihole-FTL.db
        for i in $(seq 1 30); do
            if [[ -s "$DB" ]] && sqlite3 -readonly "$DB" ".tables queries" 2>/dev/null | grep -qw queries; then
                exit 0
            fi
            sleep 2
        done
        exit 1
    '; then
        die "Pi-hole FTL-Datenbank wurde nicht korrekt initialisiert."
    fi

    # V113: Nicht nur den offenen Port, sondern echte Pi-hole-Metriken prüfen.
    local pihole_exporter_ok=0
    for _ in $(seq 1 30); do
        if curl -fsS --max-time 5 "http://${PIHOLE_IP}:9617/metrics" 2>/dev/null | grep -q '^pihole_'; then
            pihole_exporter_ok=1
            break
        fi
        sleep 2
    done

    if (( pihole_exporter_ok == 1 )); then
        ok "Pi-hole Exporter liefert Metriken auf ${PIHOLE_IP}:9617."
    elif (( OPTIMAL_INSTALL )); then
        pct exec "$PH_ID" -- docker logs --tail 100 pihole-exporter 2>/dev/null || true
        die "Pi-hole Exporter liefert im Optimalmodus keine Metriken."
    else
        warn "Pi-hole Exporter liefert noch keine Metriken auf Port 9617."
        pct exec "$PH_ID" -- docker logs --tail 50 pihole-exporter 2>/dev/null || true
    fi

    echo
    echo "Pi-hole Authentifizierung:"
    echo "  Web/API-Passwort: aktiv"
    echo "  Home-Assistant App-Passwort: wird erzeugt"

    if PIHOLE_APP_PASS="$(
        generate_pihole_app_password_v83             "$PIHOLE_IP"             "$PIHOLE_PASS"
    )"; then
        ok "Pi-hole App-Passwort für Home Assistant erzeugt und verifiziert."
    else
        PIHOLE_APP_PASS=""
        if (( OPTIMAL_INSTALL )); then
            die "Pi-hole App-Passwort für Home Assistant konnte im Optimalmodus nicht erzeugt werden."
        fi
        warn "Pi-hole App-Passwort konnte nicht automatisch erzeugt werden."
        warn "Später ausführen: pihole-ha-app-password"
    fi

    echo
    echo "Pi-hole Standardlisten:"
    echo "  BLOCK · HaGeZi Pro"
    echo "  BLOCK · HaGeZi TIF"
    echo "  ALLOW · Technox90 Homeatic Allowlist"
    echo "  ALLOW · HaGeZi Referral Native"
    echo

    if ! install_pihole_standard_lists_v82 "$PH_ID"; then
        if (( OPTIMAL_INSTALL )); then
            die "Pi-hole Standardlisten konnten im Optimalmodus nicht eingerichtet werden."
        fi
        warn "Pi-hole läuft weiter; die Listen können später erneut importiert werden."
    fi

    echo
    echo "Pi-hole lokale DNS-/CNAME-Einträge:"
    echo "  Quelle DNS:   Technox90/homeatic · pihole/dns/custom.list"
    echo "  Quelle CNAME: Technox90/homeatic · pihole/cname/cname.txt"

    if ! install_pihole_local_dns_v131 "$PH_ID"; then
        if (( OPTIMAL_INSTALL )); then
            die "Pi-hole lokale DNS-/CNAME-Einträge konnten im Optimalmodus nicht eingerichtet werden."
        fi
        warn "Pi-hole läuft weiter; lokale DNS-/CNAME-Einträge können später erneut importiert werden."
    fi

    if ! install_pihole_dns_sync_v131 "$PH_ID"; then
        warn "Automatischer Pi-hole DNS-Sync ist derzeit nicht aktiv."
    fi

    if pct exec "$PH_ID" -- \
        dig pi-hole.net @127.0.0.1 -p 5335 +short +time=5 \
        >/dev/null 2>&1; then
        ok "Unbound funktioniert."
    else
        warn "Unbound-Test fehlgeschlagen. Bitte Logs prüfen."
    fi

    if pct exec "$PH_ID" -- \
        dig pi-hole.net @"$PIHOLE_IP" +short +time=5 \
        >/dev/null 2>&1; then
        ok "Pi-hole DNS funktioniert."
    else
        warn "Pi-hole-DNS-Test fehlgeschlagen. Container-Logs prüfen."
    fi

    echo
    echo "Pi-hole Sprache: $PIHOLE_LANG"

    if [[ "$PIHOLE_LANG" == "DE" ]]; then
        if /usr/local/sbin/pihole-language DE; then
            ok "Deutsche Pi-hole-Weboberfläche aktiviert."
        else
            warn "Deutsche Übersetzung konnte nicht vollständig angewendet werden."
            warn "Pi-hole selbst bleibt installiert und funktionsfähig."
            warn "Später erneut versuchen mit: pihole-language DE"
        fi
    else
        pct exec "$PH_ID" --             sh -c 'printf "EN\n" > /opt/pihole/.web-language'
    fi

    ok "Pi-hole + Unbound installiert."
    echo "Web:"
    echo "  http://${PIHOLE_IP}/admin"
    echo
    echo "Pi-hole WebUI / API:"
    echo "  Passwortschutz: AKTIV"
    echo
    echo "Home Assistant:"
    if [[ -n "$PIHOLE_APP_PASS" ]]; then
        echo "  separates App-Passwort wurde erzeugt"
    else
        echo "  App-Passwort noch erzeugen mit: pihole-ha-app-password"
    fi
    echo "  Host: $PIHOLE_IP"
    echo "  Port: 80"
    echo "  Location: /admin"
    echo "  SSL: AUS"
    echo
    echo "Pi-hole Authentifizierung später verwalten:"
    echo "  pihole-auth-manager"
    echo "  pihole-reset-password"
    echo "  pihole-ha-app-password"
    echo
    echo "Pi-hole Exporter / Prometheus:"
    echo "  http://${PIHOLE_IP}:9617/metrics"
    echo "  Docker-Service: pihole-exporter"
    echo
    echo "Pi-hole Sprache später umstellen:"
    echo "  pihole-language"
    echo "  pihole-language DE"
    echo "  pihole-language EN"
    echo
    echo "Standardlisten V115:"
    echo "  BLOCK · HaGeZi Pro"
    echo "  BLOCK · HaGeZi TIF"
    echo "  ALLOW · Technox90 Homeatic Allowlist"
    echo "  ALLOW · HaGeZi Referral Native"
}

