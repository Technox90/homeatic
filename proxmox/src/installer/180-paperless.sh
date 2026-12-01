# =============================================================================
# PAPERLESS + OLLAMA
# =============================================================================

cleanup_legacy_paperless_host_mount_v143() {
    (( PAPERLESS_EXTERNAL_STORAGE )) || return 0

    local legacy_mount="/mnt/paperless-nas"
    local nfs_source="${PAPERLESS_NAS_IP}:${PAPERLESS_NAS_PATH}"
    local fstab_tmp=""
    local fstab_backup=""
    local mount_unit=""
    local automount_unit=""

    # V143: Alte Installer-Versionen haben das NAS auf dem PVE-Host gemountet
    # und per mp4 in den Paperless-LXC gereicht. Neue Installationen mounten
    # NFS direkt im privilegierten Paperless-CT. Legacy nur entfernen, wenn
    # kein anderer LXC den alten Host-Pfad noch verwendet.
    if grep -RqsF "${legacy_mount},mp=" /etc/pve/lxc 2>/dev/null; then
        warn "Legacy-Paperless-Mount ${legacy_mount} wird noch von einer LXC-Konfiguration verwendet und bleibt auf dem PVE-Host bestehen."
        return 0
    fi

    if ! awk -v src="$nfs_source" -v mp="$legacy_mount" '
        NF >= 2 && $1 == src && $2 == mp { found=1 }
        END { exit(found ? 0 : 1) }
    ' /etc/fstab; then
        return 0
    fi

    header "PAPERLESS LEGACY-HOST-MOUNT ENTFERNEN"

    fstab_backup="${BACKUP_ROOT}/fstab-before-paperless-direct-nfs-$(date +%Y%m%d-%H%M%S)"
    fstab_tmp="/tmp/fstab.paperless-v143.$$"
    cp -a /etc/fstab "$fstab_backup"

    awk -v src="$nfs_source" -v mp="$legacy_mount" '
        !(NF >= 2 && $1 == src && $2 == mp) { print }
    ' /etc/fstab > "$fstab_tmp"

    install -m 0644 "$fstab_tmp" /etc/fstab
    rm -f "$fstab_tmp"

    mount_unit="$(systemd-escape --path --suffix=mount "$legacy_mount" 2>/dev/null || true)"
    automount_unit="$(systemd-escape --path --suffix=automount "$legacy_mount" 2>/dev/null || true)"

    [[ -n "$automount_unit" ]] && systemctl stop "$automount_unit" >/dev/null 2>&1 || true
    [[ -n "$mount_unit" ]] && systemctl stop "$mount_unit" >/dev/null 2>&1 || true
    umount "$legacy_mount" >/dev/null 2>&1 || true
    systemctl daemon-reload
    rmdir "$legacy_mount" >/dev/null 2>&1 || true

    ok "Alter Paperless-NFS-Mount auf dem PVE-Host entfernt."
}

prepare_paperless_external_storage_v143() {
    (( PAPERLESS_EXTERNAL_STORAGE )) || return 0

    local ctid="${1:-}"
    local nfs_source="${PAPERLESS_NAS_IP}:${PAPERLESS_NAS_PATH}"
    local setup_script="/tmp/paperless-direct-nfs-${ctid}.sh"

    [[ "$ctid" =~ ^[0-9]+$ ]] || die "Paperless V143: ungültige CT-ID für NFS-Setup: $ctid"

    header "PAPERLESS NAS DIREKT IM CT EINBINDEN"

    cat > "$setup_script" <<'CTV143'
#!/usr/bin/env bash
set -Eeuo pipefail

nfs_source="$1"
ct_mount="$2"
data_subdir="$3"
media_subdir="$4"
export_subdir="$5"
consume_subdir="$6"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq nfs-common util-linux >/dev/null

install -d -m 0755 "$ct_mount"

fstab_tmp="$(mktemp)"
awk -v src="$nfs_source" -v mp="$ct_mount" '
    /^[[:space:]]*#/ { print; next }
    NF >= 2 && ($1 == src || $2 == mp) { next }
    { print }
' /etc/fstab > "$fstab_tmp"

printf '%s %s nfs4 rw,vers=4.1,_netdev,nofail,x-systemd.automount,x-systemd.device-timeout=15s,x-systemd.mount-timeout=30s,hard,timeo=600,retrans=2 0 0\n' \
    "$nfs_source" "$ct_mount" >> "$fstab_tmp"

install -m 0644 "$fstab_tmp" /etc/fstab
rm -f "$fstab_tmp"

# Docker darf nach einem CT-Neustart erst loslaufen, wenn der NAS-Pfad
# als Mount-Abhängigkeit bekannt ist. Der erste Zugriff triggert automount.
install -d -m 0755 /etc/systemd/system/docker.service.d
cat > /etc/systemd/system/docker.service.d/20-paperless-nfs.conf <<EOF
[Unit]
RequiresMountsFor=$ct_mount
After=network-online.target remote-fs.target
EOF

systemctl daemon-reload

# Automount auslösen und maximal 30 Sekunden auf die Synology warten.
if ! timeout 30 ls -la "$ct_mount" >/dev/null 2>&1; then
    echo "FEHLER: NFS-Zugriff auf $nfs_source über $ct_mount fehlgeschlagen." >&2
    exit 20
fi

actual_source="$(findmnt -rn -T "$ct_mount" -o SOURCE | tail -n1)"
fstype="$(findmnt -rn -T "$ct_mount" -o FSTYPE | tail -n1)"

[[ "$actual_source" == "$nfs_source" ]] || {
    echo "FEHLER: Falsche NFS-Quelle: $actual_source (erwartet $nfs_source)." >&2
    exit 21
}

[[ "$fstype" == "nfs4" || "$fstype" == "nfs" ]] || {
    echo "FEHLER: $ct_mount ist kein NFS-Dateisystem (FSTYPE=$fstype)." >&2
    exit 22
}

mkdir -p \
    "$ct_mount/$data_subdir" \
    "$ct_mount/$media_subdir" \
    "$ct_mount/$export_subdir" \
    "$ct_mount/$consume_subdir"

testfile="$ct_mount/$consume_subdir/.paperless-direct-nfs-write-test.$$"
if ! setpriv --reuid=1000 --regid=1000 --clear-groups \
    sh -c 'touch "$1" && rm -f "$1"' _ "$testfile"; then
    echo "FEHLER: UID/GID 1000 kann im direkten NFS-Mount nicht schreiben." >&2
    exit 23
fi

echo "NFS_SOURCE=$actual_source"
echo "NFS_FSTYPE=$fstype"
echo "NFS_TARGET=$ct_mount"
CTV143

    chmod 0755 "$setup_script"
    pct push "$ctid" "$setup_script" /root/paperless-direct-nfs-setup.sh

    if ! pct exec "$ctid" -- bash /root/paperless-direct-nfs-setup.sh \
        "$nfs_source" \
        "$PAPERLESS_NAS_MOUNT" \
        "$PAPERLESS_DATA_SUBDIR" \
        "$PAPERLESS_MEDIA_SUBDIR" \
        "$PAPERLESS_EXPORT_SUBDIR" \
        "$PAPERLESS_CONSUME_SUBDIR"; then
        rm -f "$setup_script"
        pct exec "$ctid" -- rm -f /root/paperless-direct-nfs-setup.sh >/dev/null 2>&1 || true
        warn "Synology NFS muss die Paperless-CT-IP ${PAPERLESS_IP} als Client mit Schreibzugriff erlauben."
        die "Paperless NAS konnte nicht direkt im CT ${ctid} gemountet werden: ${nfs_source} -> ${PAPERLESS_NAS_MOUNT}"
    fi

    rm -f "$setup_script"
    pct exec "$ctid" -- rm -f /root/paperless-direct-nfs-setup.sh >/dev/null 2>&1 || true

    pct exec "$ctid" -- findmnt -T "$PAPERLESS_NAS_MOUNT" || \
        die "Paperless V143: direkter NFS-Mount im CT ist nach dem Setup nicht vorhanden."

    cleanup_legacy_paperless_host_mount_v143

    ok "Paperless NAS direkt im CT ${ctid} eingebunden: ${nfs_source}"
    info "CT-Mount: ${PAPERLESS_NAS_MOUNT}"
    info "Daten:    ${PAPERLESS_NAS_MOUNT}/${PAPERLESS_DATA_SUBDIR}"
    info "Media:    ${PAPERLESS_NAS_MOUNT}/${PAPERLESS_MEDIA_SUBDIR}"
    info "Export:   ${PAPERLESS_NAS_MOUNT}/${PAPERLESS_EXPORT_SUBDIR}"
    info "Inbox:    ${PAPERLESS_NAS_MOUNT}/${PAPERLESS_CONSUME_SUBDIR}"
}

install_paperless() {
    header "PAPERLESS-NGX + OLLAMA INSTALLIEREN"

    local existing_id
    for existing_id in $(pct list | awk 'NR>1 {print $1}'); do
        if [[ "$(pct config "$existing_id" | awk '/^hostname: / {print tolower($2)}')" == "paperless" ]]; then
            warn "Paperless bereits in CT ${existing_id} vorhanden; bestehende Installation bleibt unverändert."
            return 0
        fi
    done

    prepare_ct_cache_dirs "paperless"

    local paperless_unprivileged=1
    local paperless_features="nesting=1,keyctl=1"

    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        # V143: Ein direkter NFS-Mount benötigt einen privilegierten LXC.
        # keyctl ist laut Proxmox nur für unprivilegierte Container vorgesehen.
        paperless_unprivileged=0
        paperless_features="nesting=1,mount=nfs;nfs4"
    fi

    pct create "$PL_ID" "$TEMPLATE_VOL" \
        --hostname paperless \
        --ostype debian \
        --unprivileged "$paperless_unprivileged" \
        --features "$paperless_features" \
        --cores "$PL_CORES" \
        --memory "$PL_MEMORY" \
        --swap 2048 \
        --rootfs "${DISK_STORAGE}:${PL_DISK}" \
        --mp0 "${OLLAMA_CACHE_DIR},mp=/mnt/ollama-cache" \
        --mp1 "${DOCKER_IMAGE_CACHE_DIR},mp=/mnt/docker-image-cache" \
        --mp2 "${CT_APT_ARCHIVES},mp=/var/cache/apt/archives" \
        --mp3 "${CT_APT_LISTS},mp=/var/lib/apt/lists" \
        --net0 "name=eth0,bridge=${BRIDGE},ip=${PAPERLESS_CIDR},gw=${GATEWAY},type=veth" \
        --nameserver "$GATEWAY" \
        --onboot 1 \
        --start 1

    sleep 5

    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        prepare_paperless_external_storage_v143 "$PL_ID"
    fi

    install_docker_in_ct "$PL_ID"

    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        pct exec "$PL_ID" -- systemctl daemon-reload
        pct exec "$PL_ID" -- systemctl restart docker
    fi

    # V102: Der Compose-Arbeitsordner muss unabhängig davon existieren,
    # ob Paperless seine Daten lokal oder auf dem NAS speichert.
    # pct push erzeugt fehlende Elternverzeichnisse nicht automatisch.
    pct exec "$PL_ID" -- bash -lc '
        set -Eeuo pipefail
        install -d -m 0755 /opt/paperless
    ' || die "Paperless Arbeitsverzeichnis /opt/paperless konnte nicht angelegt werden."

    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        pct exec "$PL_ID" -- bash -lc '
            set -Eeuo pipefail
            findmnt -rn -T "'"$PAPERLESS_NAS_MOUNT"'" -t nfs,nfs4 >/dev/null
            command -v setpriv >/dev/null 2>&1
            testfile="'"$PAPERLESS_NAS_MOUNT"'/'"$PAPERLESS_CONSUME_SUBDIR"'/.paperless-lxc-write-test.$$"
            setpriv --reuid=1000 --regid=1000 --clear-groups sh -c '"'"'touch "$1" && rm -f "$1"'"'"' _ "$testfile"
        ' || die "Paperless NAS ist im privilegierten LXC nicht direkt als NFS gemountet oder für UID/GID 1000 nicht beschreibbar."
    fi

    local paperless_data_path="/opt/paperless/data"
    local paperless_media_path="/opt/paperless/media"
    local paperless_export_path="/opt/paperless/export"
    local paperless_consume_path="/opt/paperless/consume"
    local paperless_consumer_polling_interval="0"

    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        paperless_data_path="${PAPERLESS_NAS_MOUNT}/${PAPERLESS_DATA_SUBDIR}"
        paperless_media_path="${PAPERLESS_NAS_MOUNT}/${PAPERLESS_MEDIA_SUBDIR}"
        paperless_export_path="${PAPERLESS_NAS_MOUNT}/${PAPERLESS_EXPORT_SUBDIR}"
        paperless_consume_path="${PAPERLESS_NAS_MOUNT}/${PAPERLESS_CONSUME_SUBDIR}"

        # NFS/SMB liefern Dateisystem-Ereignisse nicht zuverlässig an inotify.
        # Paperless soll die NAS-Inbox deshalb aktiv abfragen.
        paperless_consumer_polling_interval="10"
    else
        pct exec "$PL_ID" -- \
            mkdir -p \
            /opt/paperless/data \
            /opt/paperless/media \
            /opt/paperless/export \
            /opt/paperless/consume
    fi

    cat > /tmp/paperless-compose.yml <<EOF
services:

  broker:
    image: redis:7
    restart: unless-stopped
    volumes:
      - redisdata:/data

  database:
    image: postgres:17
    restart: unless-stopped
    volumes:
      - pgdata:/var/lib/postgresql/data
    environment:
      POSTGRES_DB: paperless
      POSTGRES_USER: paperless
      POSTGRES_PASSWORD: "${DB_PASS}"

  ollama:
    image: ollama/ollama:latest
    container_name: paperless-ollama
    restart: unless-stopped
    volumes:
      - /mnt/ollama-cache:/root/.ollama
    environment:
      OLLAMA_KEEP_ALIVE: "10m"
      OLLAMA_MAX_LOADED_MODELS: "1"
      OLLAMA_NUM_PARALLEL: "1"

  webserver:
    image: ghcr.io/paperless-ngx/paperless-ngx:latest
    restart: unless-stopped

    depends_on:
      - broker
      - database
      - ollama

    ports:
      - "127.0.0.1:8000:8000"

    volumes:
      - ${paperless_data_path}:/usr/src/paperless/data
      - ${paperless_media_path}:/usr/src/paperless/media
      - ${paperless_export_path}:/usr/src/paperless/export
      - ${paperless_consume_path}:/usr/src/paperless/consume

    environment:
      PAPERLESS_REDIS: redis://broker:6379

      PAPERLESS_DBHOST: database
      PAPERLESS_DBNAME: paperless
      PAPERLESS_DBUSER: paperless
      PAPERLESS_DBPASS: "${DB_PASS}"

      PAPERLESS_TIME_ZONE: "$(pve_host_timezone)"
      PAPERLESS_OCR_LANGUAGE: deu
      PAPERLESS_OCR_LANGUAGES: "deu eng"

      # V138: Bei NAS/NFS/SMB positive Polling-Zeit, lokal weiterhin 0/inotify.
      PAPERLESS_CONSUMER_POLLING_INTERVAL: "${paperless_consumer_polling_interval}"

      PAPERLESS_ADMIN_USER: "${PAPERLESS_USER}"
      PAPERLESS_ADMIN_PASSWORD: "${PAPERLESS_PASS}"
      PAPERLESS_ADMIN_MAIL: admin@localhost
      PAPERLESS_SECRET_KEY: "${SECRET_KEY}"

      # V137: vollständige Paperless-HTTPS-/CSRF-/allauth-Konfiguration hinter nginx.
      PAPERLESS_URL: "https://${PAPERLESS_IP}"
      PAPERLESS_PROXY_SSL_HEADER: '["HTTP_X_FORWARDED_PROTO", "https"]'
      PAPERLESS_TRUSTED_PROXIES: "127.0.0.1"
      PAPERLESS_ALLAUTH_TRUSTED_CLIENT_IP_HEADER: "X-Real-IP"

      USERMAP_UID: 1000
      USERMAP_GID: 1000

      # Native Paperless-ngx AI
      PAPERLESS_AI_ENABLED: "true"
      PAPERLESS_AI_LLM_BACKEND: "ollama"
      PAPERLESS_AI_LLM_ENDPOINT: "http://ollama:11434"
      PAPERLESS_AI_LLM_MODEL: "${OLLAMA_MODEL}"
      PAPERLESS_AI_LLM_ALLOW_INTERNAL_ENDPOINTS: "true"
      PAPERLESS_AI_LLM_OUTPUT_LANGUAGE: "de"
      PAPERLESS_AI_LLM_CONTEXT_SIZE: "8192"
      PAPERLESS_AI_LLM_REQUEST_TIMEOUT: "600"

      # RAG / Similar Documents / Document Chat
      PAPERLESS_AI_LLM_EMBEDDING_BACKEND: "ollama"
      PAPERLESS_AI_LLM_EMBEDDING_ENDPOINT: "http://ollama:11434"
      PAPERLESS_AI_LLM_EMBEDDING_MODEL: "${OLLAMA_EMBED_MODEL}"

volumes:
  redisdata:
  pgdata:
EOF

    pct push \
        "$PL_ID" \
        /tmp/paperless-compose.yml \
        /opt/paperless/docker-compose.yml

    # V102: Nicht erst beim docker-compose-Aufruf merken, dass Push/Ziel fehlt.
    pct exec "$PL_ID" -- bash -lc '
        set -Eeuo pipefail
        test -s /opt/paperless/docker-compose.yml
        cd /opt/paperless
        docker compose config >/dev/null
    ' || die "Paperless docker-compose.yml fehlt oder ist ungültig."

    rm -f /tmp/paperless-compose.yml

    docker_compose_deploy_in_ct_v107 "$PL_ID" "/opt/paperless" "ollama"

    echo "Warte auf Ollama ..."

    local ready=0
    for _ in $(seq 1 60); do
        if pct exec "$PL_ID" -- \
            docker exec paperless-ollama ollama list >/dev/null 2>&1; then
            ready=1
            break
        fi
        sleep 2
    done

    (( ready == 1 )) || die "Ollama ist nicht gestartet."

    echo
    echo "Persistenter Ollama-Modell-Cache:"
    echo "  $OLLAMA_CACHE_DIR"
    echo

    echo "Prüfe LLM-Modell auf Aktualität:"
    echo "  $OLLAMA_MODEL"
    echo "Vorhandene Layer werden aus /home/img/ollama wiederverwendet."

    pct exec "$PL_ID" -- \
        docker exec paperless-ollama ollama pull "$OLLAMA_MODEL"

    echo
    echo "Prüfe Embedding-Modell auf Aktualität:"
    echo "  $OLLAMA_EMBED_MODEL"

    pct exec "$PL_ID" -- \
        docker exec paperless-ollama ollama pull "$OLLAMA_EMBED_MODEL"

    docker_compose_up_in_ct_v107 "$PL_ID" "/opt/paperless"

    configure_lxc_web_standard_ports_v65 "$PL_ID" "Paperless-ngx" "http" "8000"
    verify_web_v107 "Paperless-ngx" "https://${PAPERLESS_IP}/" 120

    # V138: Neuinstallation gilt erst als erfolgreich, wenn der laufende
    # Container, Django und nginx die erwartete Proxy-Konfiguration verwenden.
    verify_paperless_proxy_v138 "$PL_ID" "$PAPERLESS_IP" "$paperless_consumer_polling_interval" || \
        die "Paperless Reverse-Proxy-/Login-/Inbox-Konfiguration ist unvollständig."

    ok "Paperless + Ollama installiert."
    echo "Paperless: https://${PAPERLESS_IP}/"
    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        echo "NAS: ${PAPERLESS_NAS_IP}:${PAPERLESS_NAS_PATH}"
        echo "  Daten:   ${PAPERLESS_DATA_SUBDIR}"
        echo "  Media:   ${PAPERLESS_MEDIA_SUBDIR}"
        echo "  Export:  ${PAPERLESS_EXPORT_SUBDIR}"
        echo "  Inbox:   ${PAPERLESS_CONSUME_SUBDIR}"
    fi
}

# =============================================================================
# V138 · PAPERLESS HTTPS / CSRF / ALLAUTH / NAS-INBOX
# =============================================================================

verify_paperless_proxy_v138() {
    local ctid="$1"
    local ip="$2"
    local expected_polling="${3:-}"
    local env_out=""
    local django_out=""

    [[ "$ctid" =~ ^[0-9]+$ ]] || {
        warn "Paperless V138: ungültige CT-ID: $ctid"
        return 1
    }

    [[ -n "$ip" ]] || {
        warn "Paperless V138: erwartete IP fehlt."
        return 1
    }

    pct exec "$ctid" -- bash -lc '
        set -Eeuo pipefail
        cd /opt/paperless
        docker compose config -q
    ' || {
        warn "Paperless V138: docker compose config ist ungültig."
        return 1
    }

    if ! pct exec "$ctid" -- bash -lc '
        set -Eeuo pipefail
        cd /opt/paperless

        for _ in $(seq 1 60); do
            cid="$(docker compose ps -q webserver)"

            if [[ -n "$cid" ]]; then
                state="$(
                    docker inspect \
                        --format "{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}" \
                        "$cid" 2>/dev/null || true
                )"

                if [[ "$state" == "healthy" || "$state" == "running" ]]; then
                    exit 0
                fi
            fi

            sleep 2
        done

        docker compose ps
        exit 1
    '; then
        warn "Paperless V138: Webserver wurde nicht healthy."
        return 1
    fi

    env_out="$(
        pct exec "$ctid" -- bash -lc '
            set -Eeuo pipefail
            cd /opt/paperless
            docker compose exec -T webserver env
        '
    )" || {
        warn "Paperless V138: Webserver-Environment konnte nicht gelesen werden."
        return 1
    }

    grep -Eq '^PAPERLESS_URL=https://[^[:space:]]+$' <<<"$env_out" || {
        warn "Paperless V138: PAPERLESS_URL fehlt/falsch."
        return 1
    }

    grep -Fxq 'PAPERLESS_PROXY_SSL_HEADER=["HTTP_X_FORWARDED_PROTO", "https"]' <<<"$env_out" || {
        warn "Paperless V138: PAPERLESS_PROXY_SSL_HEADER fehlt/falsch."
        return 1
    }

    grep -Fxq 'PAPERLESS_TRUSTED_PROXIES=127.0.0.1' <<<"$env_out" || {
        warn "Paperless V138: PAPERLESS_TRUSTED_PROXIES fehlt/falsch."
        return 1
    }

    grep -Fxq 'PAPERLESS_ALLAUTH_TRUSTED_CLIENT_IP_HEADER=X-Real-IP' <<<"$env_out" || {
        warn "Paperless V138: allauth Client-IP-Header fehlt/falsch."
        return 1
    }

    if [[ -n "$expected_polling" ]]; then
        grep -Fxq "PAPERLESS_CONSUMER_POLLING_INTERVAL=${expected_polling}" <<<"$env_out" || {
            warn "Paperless V138: Consumer-Polling-Intervall fehlt/falsch."
            return 1
        }
    fi

    if [[ "$expected_polling" == "10" ]]; then
        pct exec "$ctid" -- bash -lc '
            set -Eeuo pipefail
            cd /opt/paperless
            docker compose exec -T webserver sh -lc "
                test -d /usr/src/paperless/consume
                test -r /usr/src/paperless/consume
                test -w /usr/src/paperless/consume
            "
        ' || {
            warn "Paperless V138: NAS-Inbox ist im laufenden Container nicht les-/schreibbar."
            return 1
        }
    fi

    django_out="$(
        pct exec "$ctid" -- bash -lc '
            set -Eeuo pipefail
            cd /opt/paperless
            docker compose exec -T webserver \
                python manage.py shell -c '\''
from django.conf import settings
print("CSRF=" + "|".join(settings.CSRF_TRUSTED_ORIGINS))
print("PROXY=" + repr(settings.SECURE_PROXY_SSL_HEADER))
'\''
        '
    )" || {
        warn "Paperless V138: Django-Einstellungen konnten nicht geprüft werden."
        return 1
    }

    local configured_url
    configured_url="$(sed -n 's/^PAPERLESS_URL=//p' <<<"$env_out")"
    grep -Fq "$configured_url" <<<"$django_out" || {
        warn "Paperless V138: externe HTTPS-Adresse fehlt in CSRF_TRUSTED_ORIGINS."
        printf '%s\n' "$django_out" >&2
        return 1
    }

    grep -Fq "HTTP_X_FORWARDED_PROTO" <<<"$django_out" || {
        warn "Paperless V138: SECURE_PROXY_SSL_HEADER nicht aktiv."
        printf '%s\n' "$django_out" >&2
        return 1
    }

    pct exec "$ctid" -- \
        grep -Fq 'proxy_set_header X-Real-IP $remote_addr;' \
        /etc/nginx/conf.d/pve-master-standard-web.conf || {
        warn "Paperless V138: nginx setzt X-Real-IP nicht."
        return 1
    }

    pct exec "$ctid" -- \
        grep -Fq 'proxy_set_header X-Forwarded-Proto https;' \
        /etc/nginx/conf.d/pve-master-standard-web.conf || {
        warn "Paperless V138: nginx setzt X-Forwarded-Proto=https nicht."
        return 1
    }

    ok "Paperless V138: HTTPS, CSRF, allauth Client-IP und Inbox-Polling geprüft."
}


repair_existing_paperless_proxy_v138() {
    command -v pct >/dev/null 2>&1 || return 0

    local ctid=""
    local ip=""
    local fix_script=""
    local expected_polling="0"

    while read -r candidate; do
        [[ "$candidate" =~ ^[0-9]+$ ]] || continue

        if [[ "$(
            pct config "$candidate" 2>/dev/null |
            awk -F': ' '/^hostname:/ {print tolower($2); exit}'
        )" == "paperless" ]]; then
            ctid="$candidate"
            break
        fi
    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')

    [[ -n "$ctid" ]] || {
        info "Paperless V138: kein vorhandener Paperless-LXC gefunden."
        return 0
    }

    if ! pct status "$ctid" 2>/dev/null | grep -q 'status: running'; then
        pct start "$ctid"
        sleep 4
    fi

    ip="$(
        pct exec "$ctid" -- hostname -I 2>/dev/null |
        tr ' ' '\n' |
        grep -E '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' |
        head -n1 || true
    )"

    [[ -n "$ip" ]] || {
        warn "Paperless V138: IP von CT ${ctid} konnte nicht ermittelt werden."
        return 1
    }

    pct exec "$ctid" -- test -s /opt/paperless/docker-compose.yml || {
        warn "Paperless V138: /opt/paperless/docker-compose.yml fehlt in CT ${ctid}."
        return 1
    }

    if pct exec "$ctid" --         grep -Fq '/mnt/paperless-storage/' /opt/paperless/docker-compose.yml; then
        expected_polling="10"
    fi

    fix_script="/tmp/paperless-v138-${ctid}.py"

    cat > "$fix_script" <<'PYV138'
#@embed installer/payloads/180-paperless-proxy-fix.py
PYV138

    pct push \
        "$ctid" \
        "$fix_script" \
        /root/paperless-v138.py \
        -perms 0700 \
        >/dev/null

    rm -f "$fix_script"

    if ! pct exec "$ctid" -- \
        env PAPERLESS_PUBLIC_IP="$ip" \
        python3 /root/paperless-v138.py; then
        warn "Paperless V138: Compose-Migration fehlgeschlagen."
        return 1
    fi

    pct exec "$ctid" -- rm -f /root/paperless-v138.py >/dev/null 2>&1 || true

    if ! pct exec "$ctid" -- bash -lc '
        set -Eeuo pipefail
        cd /opt/paperless
        docker compose config -q
        docker compose up -d --no-deps --pull never webserver
    '; then
        warn "Paperless V138: Webserver-Recreate fehlgeschlagen."
        return 1
    fi

    verify_paperless_proxy_v138 "$ctid" "$ip" "$expected_polling"
}


