# =============================================================================
# LXC TEMPLATE / DOCKER HELFER
# =============================================================================

TEMPLATE_VOL=""

prepare_lxc_template() {
    header "DEBIAN LXC TEMPLATE / DOWNLOAD-CACHE"

    prepare_image_cache_storage
    TEMPLATE_STORAGE="$IMAGE_CACHE_STORAGE"

    local template=""
    local cached=""
    local cache_file=""

    echo "Prüfe aktuelle Proxmox-LXC-Template-Liste ..."

    if pveam update; then
        template="$(
            pveam available --section system 2>/dev/null |
            awk '$2~/^debian-13-standard_.*amd64\.tar\.(zst|xz|gz)$/{print $2}' |
            sort -V |
            tail -1
        )"

        [[ -n "$template" ]] || template="$(
            pveam available --section system 2>/dev/null |
            awk '$2~/^debian-12-standard_.*amd64\.tar\.(zst|xz|gz)$/{print $2}' |
            sort -V |
            tail -1
        )"
    else
        warn "Template-Liste konnte nicht aktualisiert werden."
    fi

    cached="$(find_cached_debian_template)"
    [[ -n "$template" ]] || template="$cached"

    [[ -n "$template" ]] || \
        die "Kein Debian-LXC-Template verfügbar und kein Cache vorhanden."

    cache_file="$LXC_CACHE_DIR/$template"

    if [[ -s "$cache_file" ]]; then
        echo "Aktuelles LXC-Template bereits im Cache:"
        echo "  $cache_file"
    else
        copy_existing_template_into_cache "$template" || true

        if [[ ! -s "$cache_file" ]]; then
            echo "Neue LXC-Template-Version gefunden."
            echo "Lade einmalig nach:"
            echo "  $cache_file"

            pveam download "$IMAGE_CACHE_STORAGE" "$template"
        fi
    fi

    [[ -s "$cache_file" ]] || \
        die "LXC-Template fehlt nach Cache-Prüfung: $cache_file"

    TEMPLATE_VOL="${IMAGE_CACHE_STORAGE}:vztmpl/${template}"
    ok "LXC-Template bereit: $template"
    echo "Cache: $cache_file"
}

install_docker_in_ct() {
    local ctid="$1"

    # V119: Remote-Script als literal heredoc an bash -lc übergeben.
    # Dadurch können awk/sed/printf im Container normale einfache Quotes
    # enthalten, ohne den äußeren Installer-String vorzeitig zu beenden.
    pct exec "$ctid" -- timedatectl set-timezone "$(pve_host_timezone)" || warn "CT $ctid: Zeitzone konnte nicht übernommen werden."
    pct exec "$ctid" -- bash -lc "$(cat <<'PROXMOX_DOCKER_CT_V119'
#@embed installer/payloads/150-docker-ct-bootstrap.sh
PROXMOX_DOCKER_CT_V119
)"
}

create_docker_app_lxc() {
    local ctid="$1"
    local hostname="$2"
    local cidr="$3"
    local cores="$4"
    local memory="$5"
    local disk="$6"
    local persistent_source="${7:-}"
    local persistent_mount="${8:-}"

    prepare_ct_cache_dirs "$hostname"

    local extra_mount=()

    if [[ -n "$persistent_source" || -n "$persistent_mount" ]]; then
        [[ -n "$persistent_source" && -n "$persistent_mount" ]] || \
            die "${hostname}: persistenter Source/Mount muss vollständig angegeben werden."

        if [[ ! -e "$persistent_source" ]]; then
            install -d -m 0755 -o 100000 -g 100000 "$persistent_source"
        fi

        extra_mount=(
            --mp3
            "${persistent_source},mp=${persistent_mount}"
        )
    fi

    pct create "$ctid" "$TEMPLATE_VOL" \
        --hostname "$hostname" \
        --ostype debian \
        --unprivileged 1 \
        --features nesting=1,keyctl=1 \
        --cores "$cores" \
        --memory "$memory" \
        --swap 512 \
        --rootfs "${DISK_STORAGE}:${disk}" \
        --mp0 "${DOCKER_IMAGE_CACHE_DIR},mp=/mnt/docker-image-cache" \
        --mp1 "${CT_APT_ARCHIVES},mp=/var/cache/apt/archives" \
        --mp2 "${CT_APT_LISTS},mp=/var/lib/apt/lists" \
        "${extra_mount[@]}" \
        --net0 "name=eth0,bridge=${BRIDGE},ip=${cidr},gw=${GATEWAY},type=veth" \
        --nameserver "$GATEWAY" \
        --onboot 1 \
        --start 1

    sleep 4
    install_docker_in_ct "$ctid"
}

# V107: Einheitlicher, strikter Docker-Compose-Start. Dadurch kann ein
# fehlgeschlagener Pull/Compose-Parse nicht durch einen späteren Befehl
# verdeckt werden.
docker_compose_deploy_in_ct_v107() {
    local ctid="$1"
    local compose_dir="$2"
    shift 2

    local cmd service
    printf -v cmd 'set -Eeuo pipefail; cd %q; docker compose config -q; /usr/local/sbin/docker-cache-pull .; docker compose up -d' "$compose_dir"

    for service in "$@"; do
        printf -v service '%q' "$service"
        cmd+=" ${service}"
    done

    cmd+='; docker compose ps'
    pct exec "$ctid" -- bash -lc "$cmd"
}

docker_compose_up_in_ct_v107() {
    local ctid="$1"
    local compose_dir="$2"
    shift 2

    local cmd service
    printf -v cmd 'set -Eeuo pipefail; cd %q; docker compose config -q; docker compose up -d' "$compose_dir"

    for service in "$@"; do
        printf -v service '%q' "$service"
        cmd+=" ${service}"
    done

    cmd+='; docker compose ps'
    pct exec "$ctid" -- bash -lc "$cmd"
}

wait_for_web() {
    local label="$1"
    local url="$2"
    local attempts="${3:-90}"

    echo "Warte auf ${label} ..."

    local i
    for i in $(seq 1 "$attempts"); do
        if curl -fsS --max-time 3 "$url" >/dev/null 2>&1; then
            ok "${label} ist erreichbar: $url"
            return 0
        fi
        sleep 2
    done

    warn "${label} ist noch nicht erreichbar. Container-Logs prüfen."
    return 1
}

verify_web_v107() {
    local label="$1"
    local url="$2"
    local attempts="${3:-90}"

    if wait_for_web "$label" "$url" "$attempts"; then
        return 0
    fi

    if (( ${OPTIMAL_INSTALL:-0} )); then
        die "${label}: Web-Healthcheck im Optimalmodus fehlgeschlagen: ${url}"
    fi

    warn "${label}: Healthcheck fehlgeschlagen; manueller Installationslauf wird fortgesetzt."
    return 0
}

