# =============================================================================
# NETALERTX
# =============================================================================

install_netalertx() {
    header "NETALERTX INSTALLIEREN"

    prepare_ct_cache_dirs "netalertx"

    # NetAlertX benötigt für ARP/Nmap Layer-2-Zugriff. Der LXC bleibt
    # unprivilegiert, Docker erhält nur die benötigten Netzwerk-Capabilities.
    # Der Webserver läuft direkt auf Port 80. NET_BIND_SERVICE erlaubt
    # dem nicht-root Prozess das Binden an einen Port <1024.
    pct create "$NAX_ID" "$TEMPLATE_VOL" \
        --hostname netalertx \
        --ostype debian \
        --unprivileged 1 \
        --features nesting=1,keyctl=1 \
        --cores "$NETALERTX_CORES" \
        --memory "$NETALERTX_MEMORY" \
        --swap 512 \
        --rootfs "${DISK_STORAGE}:${NETALERTX_DISK}" \
        --mp0 "${DOCKER_IMAGE_CACHE_DIR},mp=/mnt/docker-image-cache" \
        --mp1 "${CT_APT_ARCHIVES},mp=/var/cache/apt/archives" \
        --mp2 "${CT_APT_LISTS},mp=/var/lib/apt/lists" \
        --net0 "name=eth0,bridge=${BRIDGE},ip=${NETALERTX_CIDR},gw=${GATEWAY},type=veth" \
        --nameserver "$GATEWAY" \
        --onboot 1 \
        --start 1

    sleep 5

    install_docker_in_ct "$NAX_ID"

    pct exec "$NAX_ID" -- bash -lc '
        set -Eeuo pipefail
        mkdir -p /opt/netalertx/data
        chown -R 20211:20211 /opt/netalertx/data
        chmod 750 /opt/netalertx/data
    '

    cat > /tmp/netalertx-compose.yml <<EOF
services:
  netalertx:
    image: ghcr.io/netalertx/netalertx:latest
    container_name: netalertx
    network_mode: host
    read_only: true

    cap_drop:
      - ALL

    cap_add:
      - NET_ADMIN
      - NET_RAW
      - NET_BIND_SERVICE
      - CHOWN
      - SETUID
      - SETGID

    environment:
      PUID: "20211"
      PGID: "20211"
      LISTEN_ADDR: "0.0.0.0"
      PORT: "20211"
      GRAPHQL_PORT: "20212"
      APP_CONF_OVERRIDE: "{\"SCAN_SUBNETS\":\"['${NETALERTX_SUBNET} --interface=eth0']\",\"GRAPHQL_PORT\":\"20212\"}"

    volumes:
      - /opt/netalertx/data:/data
      - /etc/localtime:/etc/localtime:ro

    tmpfs:
      - "/tmp:uid=20211,gid=20211,mode=1700,rw,noexec,nosuid,nodev,async,noatime,nodiratime"

    # RAM wird ausschließlich durch das Proxmox-LXC-Limit begrenzt.
    # Kein zusätzliches Docker-Limit, damit der konfigurierte LXC-RAM
    # vollständig für NetAlertX nutzbar bleibt.
    cpu_shares: 512
    pids_limit: 512

    logging:
      options:
        max-size: "10m"
        max-file: "3"

    restart: unless-stopped
EOF

    pct push \
        "$NAX_ID" \
        /tmp/netalertx-compose.yml \
        /opt/netalertx/docker-compose.yml

    rm -f /tmp/netalertx-compose.yml

    docker_compose_deploy_in_ct_v107 "$NAX_ID" "/opt/netalertx"

    echo "Warte auf NetAlertX internen Webserver 20211 ..."

    local internal_ready=0
    for _ in $(seq 1 90); do
        if pct exec "$NAX_ID" --             curl -fsS --max-time 3 http://127.0.0.1:20211/             >/dev/null 2>&1; then
            internal_ready=1
            break
        fi
        sleep 2
    done

    if (( internal_ready == 0 )); then
        warn "NetAlertX interner Webserver 20211 ist noch nicht erreichbar."
        pct exec "$NAX_ID" -- docker logs netalertx --tail 100 || true
    fi

    configure_lxc_web_standard_ports_v65 \
        "$NAX_ID" \
        "NetAlertX" \
        "http" \
        "20211"

    echo "Warte auf NetAlertX HTTPS-Webinterface ..."

    local ready=0
    for _ in $(seq 1 90); do
        if pct exec "$NAX_ID" -- \
            curl -kfsS --max-time 3 https://127.0.0.1/ \
            >/dev/null 2>&1; then
            ready=1
            break
        fi
        sleep 2
    done

    if (( ready == 1 )); then
        ok "NetAlertX Webinterface ist erreichbar."
    else
        echo "Logs:"
        echo "  pct exec $NAX_ID -- docker logs netalertx --tail 100"
        if (( OPTIMAL_INSTALL )); then
            die "NetAlertX ist im Optimalmodus nach der Wartezeit nicht erreichbar."
        fi
        warn "NetAlertX ist noch nicht erreichbar. Der erste Start kann einige Minuten dauern."
    fi

    ok "NetAlertX installiert."
    echo "Web:"
    echo "  https://${NETALERTX_IP}/"
    echo "Scan-Netz:"
    echo "  ${NETALERTX_SUBNET}"
    echo
    echo "Der erste Geräte-Scan kann mehrere Minuten dauern."
}


