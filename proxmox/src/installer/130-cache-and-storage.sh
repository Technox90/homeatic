# -----------------------------------------------------------------------------
# Dashboard-Konfiguration
# -----------------------------------------------------------------------------

DASHBOARD_IP=""
DASHBOARD_PORT=""
CONTROL_CODE=""
DASHBOARD_CODE_FOR_FILE=""

if (( INSTALL_DASHBOARD )); then
    header "DASHBOARD INSTALLIEREN / AKTUALISIEREN"

    DASHBOARD_EXISTS=0
    if [[ -f /opt/dashboard/app.py &&
          -f /opt/dashboard/static/index.html ]]; then
        DASHBOARD_EXISTS=1
    fi

    if (( DASHBOARD_EXISTS )) && (( ! RESET_DASHBOARD_DATA )); then
        if (( TUI_AVAILABLE )); then
            DASHBOARD_ACTION="$(
                whiptail \
                    --backtitle "$TUI_BACKTITLE" \
                    --title "DASHBOARD VORHANDEN" \
                    --ok-button "Weiter" \
                    --cancel-button "Abbrechen" \
                    --menu "Wie soll mit dem vorhandenen Dashboard verfahren werden?" \
                    18 84 6 \
                    "1" "Aktualisieren · empfohlen · Daten/Links/Code behalten" \
                    "2" "Programmdateien neu aufbauen · Daten/Links/Code behalten" \
                    "3" "KOMPLETT ZURÜCKSETZEN · Historie/Links/Code löschen" \
                    "4" "Dashboard in diesem Lauf überspringen" \
                    3>&1 1>&2 2>&3
            )" || DASHBOARD_ACTION="4"
        else
            printf "  ${BLUE}›${RESET} Auswahl ${BOLD}[1]${RESET}: "
            read -r DASHBOARD_ACTION
        fi
        DASHBOARD_ACTION="${DASHBOARD_ACTION:-1}"

        case "$DASHBOARD_ACTION" in
            1)
                echo
                ok "Dashboard wird aktualisiert; Daten bleiben erhalten."
                ;;
            2)
                RESET_DASHBOARD_APP_ONLY=1
                echo
                warn "Dashboard-Programmdateien werden neu aufgebaut."
                echo "Historie, Links und Steuer-Code bleiben erhalten."
                ;;
            3)
                echo
                echo "${RED}ACHTUNG:${RESET} Dashboard-Historie, Links und Steuer-Code werden gelöscht."
                read -rp "Zur Bestätigung exakt 'DASHBOARD RESET' eingeben: " DASH_RESET_CONFIRM

                if [[ "$DASH_RESET_CONFIRM" != "DASHBOARD RESET" ]]; then
                    warn "Dashboard-Reset abgebrochen. Es wird stattdessen normal aktualisiert."
                else
                    RESET_DASHBOARD_DATA=1
                    warn "Dashboard wird vollständig zurückgesetzt."
                fi
                ;;
            4)
                INSTALL_DASHBOARD=0
                warn "Dashboard wird übersprungen."
                ;;
            *)
                die "Ungültige Dashboard-Auswahl."
                ;;
        esac
    elif (( RESET_DASHBOARD_DATA )); then
        warn "Komplett-Neu-Modus: Dashboard wird vollständig neu installiert."
    else
        ok "Noch kein Dashboard vorhanden: vollständige Neuinstallation."
    fi
fi

if (( INSTALL_DASHBOARD )); then
    header "DASHBOARD EINSTELLUNGEN"

    HOST_IP_DEFAULT="$(
        ip -4 route get 1.1.1.1 2>/dev/null |
        awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}'
    )"
    HOST_IP_DEFAULT="${HOST_IP_DEFAULT:-192.168.178.100}"

    DASHBOARD_IP="$(get_value "IP des Proxmox-Hosts für das Dashboard" "$HOST_IP_DEFAULT")"
    DASHBOARD_PORT="80"
    echo "Dashboard HTTP-Port: 80 (fest)"

    NEED_NEW_CONTROL_CODE=0

    if (( RESET_DASHBOARD_DATA )); then
        NEED_NEW_CONTROL_CODE=1
    elif [[ -f /etc/pve-sensor-dashboard/control.hash ]]; then
        echo
        if yn "Bestehenden Steuer-Code für Neustart/Herunterfahren behalten? [J/n]" "J"; then
            NEED_NEW_CONTROL_CODE=0
        else
            NEED_NEW_CONTROL_CODE=1
        fi
    else
        NEED_NEW_CONTROL_CODE=1
    fi

    if (( NEED_NEW_CONTROL_CODE )); then
        if (( OPTIMAL_INSTALL )); then
            CONTROL_CODE="$(openssl rand -hex 8)"
            DASHBOARD_CODE_FOR_FILE="$CONTROL_CODE"
            ok "Optimalmodus: Dashboard-Steuer-Code wurde automatisch erzeugt."
        else
        while true; do
            CONTROL_CODE="$(
                tui_password                     "DASHBOARD · SICHERHEITSCODE"                     "Neuen Steuer-Code festlegen (mindestens 6 Zeichen)"
            )" || die "Eingabe abgebrochen."
            [[ ${#CONTROL_CODE} -ge 6 ]] || {
                echo "Der Code muss mindestens 6 Zeichen lang sein."
                continue
            }

            CONTROL_CODE_2="$(
                tui_password                     "DASHBOARD · SICHERHEITSCODE"                     "Steuer-Code wiederholen"
            )" || die "Eingabe abgebrochen."
            [[ "$CONTROL_CODE" == "$CONTROL_CODE_2" ]] || {
                echo "Die Eingaben stimmen nicht überein."
                continue
            }

            unset CONTROL_CODE_2
            DASHBOARD_CODE_FOR_FILE="$CONTROL_CODE"
            break
        done
        fi
    fi
fi

# -----------------------------------------------------------------------------
# Permanenter Image-Cache
# -----------------------------------------------------------------------------

IMAGE_CACHE_DIR="/home/img"
IMAGE_CACHE_STORAGE="image-cache"

HAOS_CACHE_DIR="${IMAGE_CACHE_DIR}/haos"
LXC_CACHE_DIR="${IMAGE_CACHE_DIR}/template/cache"
ISO_CACHE_DIR="${IMAGE_CACHE_DIR}/template/iso"
SNIPPET_CACHE_DIR="${IMAGE_CACHE_DIR}/snippets"
OS_CACHE_DIR="${IMAGE_CACHE_DIR}/os"
OLLAMA_CACHE_DIR="${IMAGE_CACHE_DIR}/ollama"

DOCKER_IMAGE_CACHE_DIR="${IMAGE_CACHE_DIR}/docker"
APT_CACHE_DIR="${IMAGE_CACHE_DIR}/apt"
DOWNLOAD_CACHE_DIR="/home/downloads"

HOST_APT_ARCHIVES="${APT_CACHE_DIR}/host/archives"
DOCKER_GPG_CACHE="${DOCKER_IMAGE_CACHE_DIR}/docker.asc"
PIHOLE_DOWNLOAD_CACHE="${DOWNLOAD_CACHE_DIR}/pihole"
SCRUTINY_DOWNLOAD_CACHE="${DOWNLOAD_CACHE_DIR}/scrutiny"

# -----------------------------------------------------------------------------
# Persistente Anwendungsdaten
# -----------------------------------------------------------------------------

DATA_ROOT="/home/Data"
UPTIME_DATA_DIR="${DATA_ROOT}/uptime-kuma"

prepare_persistent_data_base() {
    mkdir -p "$DATA_ROOT"
    # Initialize only a new directory; never reset database ownership.
    if [[ ! -e "$UPTIME_DATA_DIR" ]]; then
        install -d -m 0755 -o 100000 -g 100000 "$UPTIME_DATA_DIR"
    fi
}

prepare_image_cache_base() {
    mkdir -p \
        "$IMAGE_CACHE_DIR" \
        "$HAOS_CACHE_DIR" \
        "$ISO_CACHE_DIR" \
        "$SNIPPET_CACHE_DIR" \
        "$OS_CACHE_DIR" \
        "$LXC_CACHE_DIR" \
        "$ISO_CACHE_DIR" \
        "$SNIPPET_CACHE_DIR" \
        "$OS_CACHE_DIR" \
        "$OLLAMA_CACHE_DIR" \
        "$DOCKER_IMAGE_CACHE_DIR" \
        "$APT_CACHE_DIR" \
        "$HOST_APT_ARCHIVES/partial" \
        "$DOWNLOAD_CACHE_DIR" \
        "$PIHOLE_DOWNLOAD_CACHE" \
        "$SCRUTINY_DOWNLOAD_CACHE"

    chmod 755 \
        "$IMAGE_CACHE_DIR" \
        "$HAOS_CACHE_DIR" \
        "$LXC_CACHE_DIR" \
        "$OLLAMA_CACHE_DIR" \
        "$DOCKER_IMAGE_CACHE_DIR" \
        "$APT_CACHE_DIR" \
        "$HOST_APT_ARCHIVES" \
        "$HOST_APT_ARCHIVES/partial" \
        "$DOWNLOAD_CACHE_DIR" \
        "$PIHOLE_DOWNLOAD_CACHE" \
        "$SCRUTINY_DOWNLOAD_CACHE"

    chown -R 100000:100000 \
        "$OLLAMA_CACHE_DIR" \
        "$DOCKER_IMAGE_CACHE_DIR" 2>/dev/null || true

    mkdir -p /etc/apt/apt.conf.d

    cat > /etc/apt/apt.conf.d/90-proxmox-installer-image-cache <<EOF
Dir::Cache::archives "${HOST_APT_ARCHIVES}/";
APT::Keep-Downloaded-Packages "true";
Binary::apt::APT::Keep-Downloaded-Packages "true";
EOF
}

# V107 · /home/img liegt auf dem Host-Dateisystem. Docker-Image-Caches
# dürfen dieses Dateisystem niemals bis auf wenige GB füllen. Für den
# Optimal-Stack verlangen wir vor dem destruktiven Reset zusätzlich 15 GB
# freien Host-Speicher. Beim späteren Cache-Speichern bleiben mindestens 10 GB.
IMAGE_CACHE_SAVE_MIN_FREE_MB_V107=10240
OPTIMAL_HOST_CACHE_MIN_FREE_GB_V107=15

host_image_cache_free_mb_v107() {
    local free_kb
    free_kb="$(df -Pk "$IMAGE_CACHE_DIR" 2>/dev/null | awk 'NR==2 {print $4}')"
    [[ "$free_kb" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' $(( free_kb / 1024 ))
}

host_image_cache_preflight_v107() {
    local min_gb="${1:-10}"
    local context="${2:-Image-Cache}"
    local free_mb free_gb

    prepare_image_cache_base
    free_mb="$(host_image_cache_free_mb_v107)" || \
        die "${context}: freier Speicher unter $IMAGE_CACHE_DIR konnte nicht ermittelt werden."
    free_gb=$(( free_mb / 1024 ))

    echo
    echo "Host-Cache-Preflight · ${context}"
    echo "  Pfad:             ${IMAGE_CACHE_DIR}"
    echo "  aktuell frei:     ${free_gb} GB"
    echo "  Mindestfreiraum:  ${min_gb} GB"

    (( free_gb >= min_gb )) || die \
        "${context}: Host-Dateisystem für ${IMAGE_CACHE_DIR} hat nur ${free_gb} GB frei; mindestens ${min_gb} GB erforderlich."
}

cache_download() {
    local url="$1"
    local dest="$2"
    local label="${3:-Download}"
    local tmp="${dest}.part"

    mkdir -p "$(dirname "$dest")"

    if [[ -s "$dest" ]]; then
        echo "${label}: Cache vorhanden."
        echo "  $dest"
        echo "Prüfe auf neuere Version ..."

        rm -f "$tmp"

        if curl -fL --retry 3 --connect-timeout 15 \
            -R -z "$dest" \
            "$url" \
            -o "$tmp"; then
            if [[ -s "$tmp" ]]; then
                mv -f "$tmp" "$dest"
                echo "[OK] Cache aktualisiert."
            else
                rm -f "$tmp"
                echo "[OK] Cache bereits aktuell."
            fi
        else
            rm -f "$tmp"
            warn "${label}: Online-Prüfung fehlgeschlagen – vorhandener Cache wird benutzt."
        fi
    else
        echo "${label}: noch nicht im Cache."
        echo "Lade einmalig nach:"
        echo "  $dest"

        curl -fL --retry 3 --connect-timeout 15 \
            -R \
            "$url" \
            -o "$tmp"

        mv -f "$tmp" "$dest"
    fi

    [[ -s "$dest" ]] || die "${label}: Cache-Datei fehlt: $dest"
}

prepare_ct_cache_dirs() {
    local hostname="$1"
    local safe

    safe="$(
        printf '%s' "$hostname" |
        tr '[:upper:]' '[:lower:]' |
        sed 's/[^a-z0-9._-]/_/g'
    )"

    CT_APT_ARCHIVES="${APT_CACHE_DIR}/${safe}/archives"
    CT_APT_LISTS="${APT_CACHE_DIR}/${safe}/lists"

    mkdir -p \
        "$CT_APT_ARCHIVES/partial" \
        "$CT_APT_LISTS/partial"

    chown -R 100000:100000 \
        "${APT_CACHE_DIR}/${safe}" \
        "$DOCKER_IMAGE_CACHE_DIR"

    chmod 755 \
        "${APT_CACHE_DIR}/${safe}" \
        "$CT_APT_ARCHIVES" \
        "$CT_APT_ARCHIVES/partial" \
        "$CT_APT_LISTS" \
        "$CT_APT_LISTS/partial" \
        "$DOCKER_IMAGE_CACHE_DIR"
}

prepare_reusable_downloads() {
    prepare_image_cache_base

    cache_download \
        "https://download.docker.com/linux/debian/gpg" \
        "$DOCKER_GPG_CACHE" \
        "Docker Repository-Key"

    chmod 644 "$DOCKER_GPG_CACHE"
    chown 100000:100000 "$DOCKER_GPG_CACHE" 2>/dev/null || true
}

# Nur Docker-Komponenten benötigen den Docker-Repository-Key. Ein reines
# Dashboard/VM-Setup soll nicht unnötig von download.docker.com abhängen.
prepare_image_cache_base
prepare_persistent_data_base
if (( ${INSTALL_PAPERLESS:-0} || ${INSTALL_PIHOLE:-0} || ${INSTALL_NETALERTX:-0} ||
      ${INSTALL_UPTIME:-0} || ${INSTALL_VAULTWARDEN:-0} || ${INSTALL_CADDY:-0} ||
      ${INSTALL_STIRLING:-0} || ${INSTALL_NTFY:-0} || ${INSTALL_FORGEJO:-0} ||
      ${INSTALL_SYNCTHING:-0} || ${INSTALL_SPEEDTEST:-0} || ${INSTALL_SCRUTINY:-0} ||
      ${INSTALL_MEALIE:-0} || ${INSTALL_KITCHENOWL:-0} )); then
    prepare_reusable_downloads
fi

storage_cfg_type() {
    local wanted="$1"

    awk -v wanted="$wanted" '
        $1 ~ /:$/ && $2 == wanted {
            gsub(/:$/, "", $1)
            print $1
            exit
        }
    ' /etc/pve/storage.cfg 2>/dev/null
}

storage_cfg_path() {
    local wanted="$1"

    awk -v wanted="$wanted" '
        $1 ~ /:$/ {
            inblock = ($2 == wanted)
            next
        }

        inblock && $1 == "path" {
            print $2
            exit
        }
    ' /etc/pve/storage.cfg 2>/dev/null
}

prepare_image_cache_storage() {
    prepare_image_cache_base

    local existing_type existing_path
    existing_type="$(storage_cfg_type "$IMAGE_CACHE_STORAGE")"

    if [[ -z "$existing_type" ]]; then
        echo "Lege Proxmox Image-Cache-Storage an:"
        echo "  $IMAGE_CACHE_STORAGE -> $IMAGE_CACHE_DIR"

        pvesm add dir "$IMAGE_CACHE_STORAGE" \
            --path "$IMAGE_CACHE_DIR" \
            --content vztmpl,iso,snippets
    else
        [[ "$existing_type" == "dir" ]] || \
            die "Storage '$IMAGE_CACHE_STORAGE' existiert bereits, ist aber kein Directory-Storage."

        existing_path="$(storage_cfg_path "$IMAGE_CACHE_STORAGE")"

        if [[ "$existing_path" == "/home/Images" &&
              -L /home/Images &&
              "$(readlink -f /home/Images)" == "$IMAGE_CACHE_DIR" ]]; then
            # Bestehende V138-Storage-Definition möglichst direkt auf den
            # neuen V139-Pfad umstellen. Der Legacy-Symlink hält den Cache
            # auch dann funktionsfähig, falls die Pfadänderung abgelehnt wird.
            pvesm set "$IMAGE_CACHE_STORAGE" --path "$IMAGE_CACHE_DIR" >/dev/null 2>&1 || true
            existing_path="$(storage_cfg_path "$IMAGE_CACHE_STORAGE")"
        fi

        if [[ "$existing_path" != "$IMAGE_CACHE_DIR" ]]; then
            if [[ "$existing_path" == "/home/Images" &&
                  -L /home/Images &&
                  "$(readlink -f /home/Images)" == "$IMAGE_CACHE_DIR" ]]; then
                :
            else
                die "Storage '$IMAGE_CACHE_STORAGE' zeigt auf '$existing_path' statt '$IMAGE_CACHE_DIR'."
            fi
        fi

        # Permanenter Cache für LXC-Templates, Installations-ISOs
        # und Cloud-Init-Snippets.
        pvesm set "$IMAGE_CACHE_STORAGE" --content vztmpl,iso,snippets >/dev/null
    fi

    mkdir -p         "$LXC_CACHE_DIR"         "$ISO_CACHE_DIR"         "$SNIPPET_CACHE_DIR"         "$OS_CACHE_DIR"

    chmod 755         "$LXC_CACHE_DIR"         "$ISO_CACHE_DIR"         "$SNIPPET_CACHE_DIR"         "$OS_CACHE_DIR"

    ok "Permanenter Image-Cache: $IMAGE_CACHE_DIR"
}

find_cached_debian_template() {
    local cached=""

    # Debian 13 bevorzugen.
    cached="$(
        find "$LXC_CACHE_DIR" -maxdepth 1 -type f \
            \( -name 'debian-13-standard_*amd64.tar.zst' \
               -o -name 'debian-13-standard_*amd64.tar.xz' \
               -o -name 'debian-13-standard_*amd64.tar.gz' \) \
            -printf '%f\n' 2>/dev/null |
        sort -V |
        tail -1
    )"

    # Fallback Debian 12.
    if [[ -z "$cached" ]]; then
        cached="$(
            find "$LXC_CACHE_DIR" -maxdepth 1 -type f \
                \( -name 'debian-12-standard_*amd64.tar.zst' \
                   -o -name 'debian-12-standard_*amd64.tar.xz' \
                   -o -name 'debian-12-standard_*amd64.tar.gz' \) \
                -printf '%f\n' 2>/dev/null |
            sort -V |
            tail -1
        )"
    fi

    printf '%s\n' "$cached"
}

copy_existing_template_into_cache() {
    local template="$1"
    local storage volume source

    [[ -f "$LXC_CACHE_DIR/$template" ]] && return 0

    while read -r storage; do
        [[ -n "$storage" ]] || continue
        [[ "$storage" == "$IMAGE_CACHE_STORAGE" ]] && continue

        if pvesm list "$storage" 2>/dev/null |
           awk '{print $1}' |
           grep -Fxq "${storage}:vztmpl/${template}"; then

            volume="${storage}:vztmpl/${template}"
            source="$(pvesm path "$volume" 2>/dev/null || true)"

            if [[ -f "$source" ]]; then
                echo "Vorhandenes LXC-Template gefunden:"
                echo "  $source"
                echo "Kopiere einmalig nach:"
                echo "  $LXC_CACHE_DIR/$template"

                cp --reflink=auto --sparse=always \
                    "$source" \
                    "$LXC_CACHE_DIR/$template"

                return 0
            fi
        fi
    done < <(pvesm status 2>/dev/null | awk 'NR>1 {print $1}')

    return 1
}

find_cached_haos_version() {
    local versions

    versions="$(
        {
            find "$HAOS_CACHE_DIR" -maxdepth 1 -type f \
                -name 'haos_ova-*.qcow2' -printf '%f\n' 2>/dev/null
            find "$HAOS_CACHE_DIR" -maxdepth 1 -type f \
                -name 'haos_ova-*.qcow2.xz' -printf '%f\n' 2>/dev/null
        } |
        sed -E 's/^haos_ova-(.*)\.qcow2(\.xz)?$/\1/' |
        sort -Vu
    )"

    printf '%s\n' "$versions" | tail -1
}

# -----------------------------------------------------------------------------
# V107 · Storage-Auswahl / Preflight
# -----------------------------------------------------------------------------

STORAGE_RESERVE_PERCENT_V107=10
# Fester O-Stack: HA 64 + Paperless 64 + Pi-hole 8 + NetAlertX 12 +
# Uptime 12 + Caddy 8 + Stirling 16 + Speedtest 8 + Scrutiny 12 +
# Pulse 12 + PVE-UPS 8 + Semaphore 10 + Prometheus 24 + Exporter 6 +
# Grafana 12 + EMQX 10 = 286 GB. Mit 10 % Reserve werden 315 GB verlangt.
OPTIMAL_STACK_DISK_GB_V107=$((
    64 + 64 + 8 + 12 + 12 + 8 + 16 + 8 +
    12 + 12 + 8 + 10 + 24 + 6 + 12 + 10
))

best_guest_storage_v107() {
    local st avail best="" best_avail=-1
    local -A rootdir_ok=()

    # Für den Optimal-Stack muss der Storage sowohl VM-Images als auch
    # LXC-rootdir unterstützen. Bei aktuellen Proxmox-Versionen kann pvesm
    # danach filtern. Falls das nicht möglich ist, greifen wir unten sauber
    # auf local-lvm bzw. den ersten aktiven Storage zurück.
    while read -r st _ _ _ _ avail _; do
        [[ -n "$st" && "$st" != "Name" ]] || continue
        rootdir_ok["$st"]=1
    done < <(pvesm status --content rootdir 2>/dev/null || true)

    while read -r st _ status _ _ avail _; do
        [[ -n "$st" && "$st" != "Name" ]] || continue
        [[ "$status" == "active" ]] || continue
        [[ -n "${rootdir_ok[$st]:-}" ]] || continue
        [[ "$avail" =~ ^[0-9]+$ ]] || continue

        if (( avail > best_avail )); then
            best="$st"
            best_avail="$avail"
        fi
    done < <(pvesm status --content images 2>/dev/null || true)

    if [[ -n "$best" ]]; then
        printf '%s\n' "$best"
        return 0
    fi

    if pvesm status 2>/dev/null | awk 'NR>1 && $1=="local-lvm" && $3=="active"{found=1} END{exit !found}'; then
        printf '%s\n' "local-lvm"
        return 0
    fi

    # V112: Niemals irgendeinen beliebigen aktiven Storage als Fallback nehmen.
    # Ein reines ISO/Backup-"local" würde sonst ausgewählt und erst später
    # scheitern. Ohne geeigneten Gast-Storage soll der Preflight klar abbrechen.
    return 1
}

validate_selected_storage_v107() {
    local storage="$1"
    local need_images=0 need_rootdir=0

    pvesm status 2>/dev/null |
        awk -v s="$storage" 'NR>1 && $1==s && $3=="active" {found=1} END {exit !found}' ||
        die "Storage '$storage' existiert nicht oder ist nicht aktiv."

    (( ${INSTALL_HA:-0} || ${INSTALL_OS:-0} )) && need_images=1

    if (( ${INSTALL_PAPERLESS:-0} || ${INSTALL_PIHOLE:-0} || ${INSTALL_NETALERTX:-0} ||
          ${INSTALL_UPTIME:-0} || ${INSTALL_VAULTWARDEN:-0} || ${INSTALL_CADDY:-0} ||
          ${INSTALL_STIRLING:-0} || ${INSTALL_NTFY:-0} || ${INSTALL_FORGEJO:-0} ||
          ${INSTALL_SYNCTHING:-0} || ${INSTALL_SPEEDTEST:-0} || ${INSTALL_SCRUTINY:-0} ||
          ${INSTALL_MEALIE:-0} || ${INSTALL_KITCHENOWL:-0} || ${INSTALL_PBS:-0} || ${INSTALL_PULSE:-0} ||
          ${INSTALL_PVEUPS:-0} || ${INSTALL_SEMAPHORE:-0} || ${INSTALL_POCKETID:-0} ||
          ${INSTALL_PROMETHEUS:-0} || ${INSTALL_PVE_EXPORTER:-0} || ${INSTALL_GRAFANA:-0} ||
          ${INSTALL_PANGOLIN:-0} || ${INSTALL_NEWT:-0} || ${INSTALL_GATUS:-0} ||
          ${INSTALL_HOMEPAGE:-0} || ${INSTALL_NPM:-0} || ${INSTALL_EMQX:-0} )); then
        need_rootdir=1
    fi

    if (( need_images )); then
        pvesm status --content images 2>/dev/null |
            awk -v s="$storage" 'NR>1 && $1==s && $3=="active" {found=1} END {exit !found}' ||
            die "Storage '$storage' unterstützt keine VM-Images (content=images)."
    fi

    if (( need_rootdir )); then
        pvesm status --content rootdir 2>/dev/null |
            awk -v s="$storage" 'NR>1 && $1==s && $3=="active" {found=1} END {exit !found}' ||
            die "Storage '$storage' unterstützt keine LXC-rootdir-Datenträger."
    fi

    ok "Storage '$storage' ist aktiv und unterstützt die benötigten Gast-Typen."
}

storage_kib_value_v107() {
    local storage="$1"
    local field="$2"

    pvesm status 2>/dev/null |
        awk -v s="$storage" -v f="$field" '
            NR>1 && $1==s {
                if (f=="total") print $4;
                else if (f=="used") print $5;
                else if (f=="avail") print $6;
                exit
            }
        '
}

kib_to_gib_ceil_v107() {
    local kib="${1:-0}"
    [[ "$kib" =~ ^[0-9]+$ ]] || kib=0
    printf '%s\n' $(( (kib + 1048575) / 1048576 ))
}

required_with_reserve_gb_v107() {
    local requested="$1"
    printf '%s\n' $(( (requested * (100 + STORAGE_RESERVE_PERCENT_V107) + 99) / 100 ))
}

storage_capacity_preflight_v107() {
    local storage="$1"
    local requested_gb="$2"
    local context="${3:-Installation}"
    local total_kib total_gb required_gb

    total_kib="$(storage_kib_value_v107 "$storage" total)"
    [[ "$total_kib" =~ ^[0-9]+$ ]] || die "Storage '$storage': Gesamtkapazität konnte nicht ermittelt werden."

    total_gb="$(kib_to_gib_ceil_v107 "$total_kib")"
    required_gb="$(required_with_reserve_gb_v107 "$requested_gb")"

    echo
    echo "Storage-Preflight · ${context}"
    echo "  Storage:              ${storage}"
    echo "  geplante Gast-Disks:  ${requested_gb} GB"
    echo "  + Reserve:            ${STORAGE_RESERVE_PERCENT_V107}%"
    echo "  Mindestkapazität:     ${required_gb} GB"
    echo "  Storage gesamt:       ${total_gb} GB"

    (( total_gb >= required_gb )) || die \
        "Storage '$storage' ist für ${context} zu klein: benötigt mindestens ${required_gb} GB Gesamtkapazität."
}

storage_available_preflight_v107() {
    local storage="$1"
    local requested_gb="$2"
    local context="${3:-Installation}"
    local avail_kib avail_gb required_gb

    avail_kib="$(storage_kib_value_v107 "$storage" avail)"
    [[ "$avail_kib" =~ ^[0-9]+$ ]] || die "Storage '$storage': freier Speicher konnte nicht ermittelt werden."

    # Verfügbare KiB werden absichtlich ABGERUNDET, damit die Prüfung nicht
    # optimistischer als der echte Storage ist.
    avail_gb=$(( avail_kib / 1048576 ))
    required_gb="$(required_with_reserve_gb_v107 "$requested_gb")"

    echo
    echo "Storage-Freiplatzprüfung · ${context}"
    echo "  Storage:              ${storage}"
    echo "  geplant:              ${requested_gb} GB"
    echo "  inkl. ${STORAGE_RESERVE_PERCENT_V107}% Reserve: ${required_gb} GB"
    echo "  aktuell frei:         ${avail_gb} GB"

    (( avail_gb >= required_gb )) || die \
        "Storage '$storage' hat zu wenig freien physischen Speicher: ${avail_gb} GB frei, ${required_gb} GB erforderlich."
}

selected_guest_disk_sum_v107() {
    local total=0

    (( INSTALL_OS )) && total=$((total + OS_DISK))
    (( INSTALL_HA )) && total=$((total + HA_DISK))
    (( INSTALL_PAPERLESS )) && total=$((total + PL_DISK))
    (( INSTALL_PIHOLE )) && total=$((total + PH_DISK))
    (( INSTALL_NETALERTX )) && total=$((total + NETALERTX_DISK))
    (( INSTALL_UPTIME )) && total=$((total + UPTIME_DISK))
    (( INSTALL_VAULTWARDEN )) && total=$((total + VAULTWARDEN_DISK))
    (( INSTALL_CADDY )) && total=$((total + CADDY_DISK))
    (( INSTALL_STIRLING )) && total=$((total + STIRLING_DISK))
    (( INSTALL_NTFY )) && total=$((total + NTFY_DISK))
    (( INSTALL_FORGEJO )) && total=$((total + FORGEJO_DISK))
    (( INSTALL_SYNCTHING )) && total=$((total + SYNCTHING_DISK))
    (( INSTALL_SPEEDTEST )) && total=$((total + SPEEDTEST_DISK))
    (( INSTALL_SCRUTINY )) && total=$((total + SCRUTINY_DISK))
    (( INSTALL_MEALIE )) && total=$((total + MEALIE_DISK))
    (( INSTALL_KITCHENOWL )) && total=$((total + KITCHENOWL_DISK))
    (( INSTALL_PBS )) && total=$((total + PBS_DISK))
    (( INSTALL_PULSE )) && total=$((total + PULSE_DISK))
    (( INSTALL_PVEUPS )) && total=$((total + PVEUPS_DISK))
    (( INSTALL_SEMAPHORE )) && total=$((total + SEMAPHORE_DISK))
    (( INSTALL_POCKETID )) && total=$((total + POCKETID_DISK))
    (( INSTALL_PROMETHEUS )) && total=$((total + PROMETHEUS_DISK))
    (( INSTALL_PVE_EXPORTER )) && total=$((total + PVE_EXPORTER_DISK))
    (( INSTALL_GRAFANA )) && total=$((total + GRAFANA_DISK))
    (( INSTALL_PANGOLIN )) && total=$((total + PANGOLIN_DISK))
    (( INSTALL_NEWT )) && total=$((total + NEWT_DISK))
    (( INSTALL_GATUS )) && total=$((total + GATUS_DISK))
    (( INSTALL_HOMEPAGE )) && total=$((total + HOMEPAGE_DISK))
    (( INSTALL_NPM )) && total=$((total + NPM_DISK))
    (( INSTALL_EMQX )) && total=$((total + EMQX_DISK))

    printf '%s\n' "$total"
}

# -----------------------------------------------------------------------------
# V117 · Community-Scripts Status / Verfügbarkeit
# Muss VOR optimal_network_preflight_v107 definiert sein, weil Bash
# Funktionsnamen beim tatsächlichen Aufruf bereits kennen muss.
# -----------------------------------------------------------------------------

community_pve_ups_available() {
    local page=""
    local page_url="https://community-scripts.org/scripts/pve-ups"
    local script_url="https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pve-ups.sh"

    page="$(curl -fsSL --connect-timeout 10 --max-time 20 "$page_url" 2>/dev/null || true)"

    if [[ -n "$page" ]] && grep -Eqi \
        'currently not available|being checked by the maintainers' <<<"$page"; then
        return 1
    fi

    # V95: Die Status-Webseite ist nur ein zusätzlicher Schutz.
    # Ist sie temporär nicht erreichbar, entscheidet die tatsächliche
    # Erreichbarkeit des offiziellen Community-Scripts. So wird PVE-UPS
    # bei einem Komplett-Neu-Lauf nicht nur wegen eines Website-Fehlers
    # unnötig übersprungen.
    curl -fsSL --connect-timeout 10 --max-time 20 \
        "$script_url" -o /dev/null 2>/dev/null
}

optimal_network_preflight_v107() {
    header "OPTIMALE INSTALLATION · NETZWERK-/HOST-PREFLIGHT"

    host_image_cache_preflight_v107 "$OPTIMAL_HOST_CACHE_MIN_FREE_GB_V107" "Optimal-Stack Host-Cache"

    local -a wrappers=(
        "pulse.sh"
        "pve-ups.sh"
        "semaphore.sh"
        "prometheus.sh"
        "prometheus-pve-exporter.sh"
        "grafana.sh"
        "emqx.sh"
    )
    local wrapper tmp

    for wrapper in "${wrappers[@]}"; do
        tmp="$(mktemp)"
        if ! curl -fsSL --connect-timeout 10 --max-time 25 \
            "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/${wrapper}" \
            -o "$tmp"; then
            rm -f "$tmp"
            die "Community-Script ${wrapper} ist nicht erreichbar. Vor dem Löschen wird abgebrochen."
        fi
        if ! bash -n "$tmp"; then
            rm -f "$tmp"
            die "Community-Script ${wrapper} ist syntaktisch ungültig. Vor dem Löschen wird abgebrochen."
        fi
        rm -f "$tmp"
    done

    curl -fsSL --connect-timeout 10 --max-time 25 \
        https://download.docker.com/linux/debian/gpg \
        -o /dev/null || die "Docker-Repository ist nicht erreichbar. Vor dem Löschen wird abgebrochen."

    curl -fsSL --connect-timeout 10 --max-time 25 \
        https://www.internic.net/domain/named.root \
        -o /dev/null || die "Unbound Root-Hints sind nicht erreichbar. Vor dem Löschen wird abgebrochen."

    community_pve_ups_available || die \
        "PVE-UPS ist nicht verfügbar. Der feste Optimal-Stack wird deshalb VOR dem Löschen abgebrochen."

    ok "Netzwerk-/Community-Preflight erfolgreich: alle O-Stack-Wrapper und Pflichtquellen erreichbar."
}

# -----------------------------------------------------------------------------
# Gemeinsame Proxmox-/Netzwerk-Konfiguration nur wenn VM/LXC gewählt
# -----------------------------------------------------------------------------

NEED_GUESTS=0
(( INSTALL_HA || INSTALL_PAPERLESS || INSTALL_PIHOLE || INSTALL_NETALERTX || INSTALL_OS ||
   INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY || INSTALL_STIRLING ||
   INSTALL_NTFY || INSTALL_FORGEJO || INSTALL_SYNCTHING || INSTALL_SPEEDTEST ||
   INSTALL_SCRUTINY || INSTALL_MEALIE || INSTALL_KITCHENOWL || INSTALL_PBS || INSTALL_PULSE ||
   INSTALL_PVEUPS || INSTALL_SEMAPHORE || INSTALL_POCKETID ||
   INSTALL_PROMETHEUS || INSTALL_PVE_EXPORTER || INSTALL_GRAFANA ||
   INSTALL_PANGOLIN || INSTALL_NEWT || INSTALL_GATUS ||
   INSTALL_HOMEPAGE || INSTALL_NPM || INSTALL_EMQX )) && NEED_GUESTS=1

DISK_STORAGE=""
TEMPLATE_STORAGE=""
BRIDGE=""
GATEWAY=""
NETWORK_PREFIX="192.168.178"

if (( NEED_GUESTS )); then
    header "PROXMOX STORAGE / NETZWERK"

    apt-get update
    apt-get install -y curl jq xz-utils ca-certificates openssl

    echo
    pvesm status
    echo

    # V107: Standardmäßig den aktiven Gast-Storage mit dem meisten freien
    # Platz verwenden. Das ist besonders wichtig, wenn eine neue SSD als
    # eigener Proxmox-Storage hinzugefügt wurde.
    DISK_DEFAULT="$(best_guest_storage_v107 || true)"
    [[ -n "$DISK_DEFAULT" ]] || die "Kein aktiver Storage gefunden, der VM-Images UND LXC-rootdir unterstützt. Neue SSD zuerst in Proxmox als geeigneten Gast-Storage einrichten (z. B. LVM-Thin oder Directory mit content=images,rootdir)."

    DISK_STORAGE="$(get_value "Storage für VM/LXC-Datenträger" "$DISK_DEFAULT")"
    validate_selected_storage_v107 "$DISK_STORAGE"

    prepare_image_cache_base

    if (( INSTALL_PAPERLESS || INSTALL_PIHOLE || INSTALL_NETALERTX || INSTALL_OS ||
          INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY || INSTALL_STIRLING ||
          INSTALL_NTFY || INSTALL_FORGEJO || INSTALL_SYNCTHING || INSTALL_SPEEDTEST ||
          INSTALL_SCRUTINY || INSTALL_MEALIE || INSTALL_KITCHENOWL || INSTALL_PBS || INSTALL_PULSE ||
          INSTALL_PVEUPS || INSTALL_SEMAPHORE || INSTALL_POCKETID ||
          INSTALL_PROMETHEUS || INSTALL_PVE_EXPORTER || INSTALL_GRAFANA ||
          INSTALL_PANGOLIN || INSTALL_NEWT || INSTALL_GATUS ||
          INSTALL_HOMEPAGE || INSTALL_NPM || INSTALL_EMQX )); then

        # LXC-Templates liegen immer persistent unter /home/img.
        prepare_image_cache_storage
        TEMPLATE_STORAGE="$IMAGE_CACHE_STORAGE"

        echo
        echo "LXC-Template-Cache:"
        echo "  $LXC_CACHE_DIR"
        echo
    fi

    BRIDGE_DEFAULT="vmbr0"
    ip link show "$BRIDGE_DEFAULT" >/dev/null 2>&1 || \
        BRIDGE_DEFAULT="$(ip -br link | awk '$1~/^vmbr/{print $1;exit}')"
    [[ -n "$BRIDGE_DEFAULT" ]] || die "Keine Proxmox-Bridge gefunden."

    BRIDGE="$(get_value "Netzwerk-Bridge" "$BRIDGE_DEFAULT")"
    ip link show "$BRIDGE" >/dev/null 2>&1 || die "Bridge '$BRIDGE' existiert nicht."

    GATEWAY_DEFAULT="$(ip -4 route show default | awk '{print $3;exit}')"
    GATEWAY_DEFAULT="${GATEWAY_DEFAULT:-192.168.178.1}"
    GATEWAY="$(get_value "Gateway" "$GATEWAY_DEFAULT")"

    if [[ "$GATEWAY" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+$ ]]; then
        NETWORK_PREFIX="${BASH_REMATCH[1]}"
    fi
fi

# V107: Erst Storage und Internet prüfen, DANACH destruktiv löschen. Dadurch
# bleibt ein bestehender Host unangetastet, wenn die neue SSD noch nicht als
# geeigneter Proxmox-Storage eingerichtet ist oder Internet/Community-Scripts
# nicht erreichbar sind.
if (( OPTIMAL_RESET_PENDING )); then
    [[ "$OPTIMAL_STACK_DISK_GB_V107" -eq 286 ]] || die "Interner Fehler: Optimal-Stack-Disk-Summe ist nicht 286 GB."

    storage_capacity_preflight_v107         "$DISK_STORAGE"         "$OPTIMAL_STACK_DISK_GB_V107"         "Optimal-Stack vor Guest-Reset"

    optimal_network_preflight_v107
    optimal_install_reset_v100
    OPTIMAL_RESET_PENDING=0

    # Nach dem Reset muss der Storage tatsächlich genügend freien PHYSISCHEN
    # Platz für den kompletten Stack plus 10 % Reserve besitzen.
    storage_available_preflight_v107         "$DISK_STORAGE"         "$OPTIMAL_STACK_DISK_GB_V107"         "Optimal-Stack nach Guest-Reset"
fi

# -----------------------------------------------------------------------------
# Ressourcen-Eingaben / Mindestwerte
# -----------------------------------------------------------------------------

MIN_CPU_CORES=2
MIN_RAM_MB=1024
MIN_DISK_GB=4
ABS_MIN_DISK_GB=2

# V65 · persistente lokale CA für interne HTTPS-Dienste.
LOCAL_CA_ROOT="/home/Data/proxmox-installer/tls"
LOCAL_CA_CERT="${LOCAL_CA_ROOT}/proxmox-local-ca.crt"
LOCAL_CA_KEY="${LOCAL_CA_ROOT}/proxmox-local-ca.key"

TLS_CERT_COUNTRY="DE"
TLS_CERT_STATE="Deutschland"
TLS_CERT_LOCALITY="HomeLab"
TLS_CERT_ORG="Proxmox"
TLS_CERT_OU="Proxmox"
TLS_CERT_DAYS=397

get_cpu_cores() {
    local prompt="$1"
    local default="$2"
    local minimum="${3:-$MIN_CPU_CORES}"
    local value

    while true; do
        value="$(get_value "$prompt" "$default")"

        if [[ "$value" =~ ^[0-9]+$ ]] && (( value >= minimum )); then
            printf '%s\n' "$value"
            return 0
        fi

        warn "Mindestens ${minimum} CPU-Kerne erforderlich." >&2
    done
}

ram_to_mb() {
    local raw="$1"
    local value

    raw="${raw//[[:space:]]/}"
    raw="${raw^^}"

    if [[ "$raw" =~ ^([0-9]+)(GB|G)$ ]]; then
        value="${BASH_REMATCH[1]}"
        printf '%s\n' $(( value * 1024 ))
        return 0
    fi

    if [[ "$raw" =~ ^([0-9]+)(MB|M)$ ]]; then
        value="${BASH_REMATCH[1]}"
        printf '%s\n' "$value"
        return 0
    fi

    # Eine reine Zahl wird als GB interpretiert:
    # 1 = 1 GB, 4 = 4 GB, 12 = 12 GB.
    if [[ "$raw" =~ ^[0-9]+$ ]]; then
        printf '%s\n' $(( raw * 1024 ))
        return 0
    fi

    return 1
}

get_ram_mb() {
    local prompt="$1"
    local default_gb="$2"
    local minimum_mb="${3:-$MIN_RAM_MB}"
    local raw mb

    while true; do
        raw="$(get_value "$prompt" "$default_gb")"

        if mb="$(ram_to_mb "$raw")"; then
            if (( mb >= minimum_mb )); then
                printf '%s\n' "$mb"
                return 0
            fi
        fi

        warn "Ungültige RAM-Angabe. Mindestens ${minimum_mb} MiB erforderlich." >&2
        echo "Beispiele: 1 | 2 | 4 | 4G | 8GB | 2048M | 512M (falls zulässig)" >&2
    done
}

get_disk_gb() {
    local prompt="$1"
    local default="$2"
    local recommended_disk="${3:-$MIN_DISK_GB}"
    local value

    [[ "$recommended_disk" =~ ^[0-9]+$ ]] || \
        die "Ungültiger Richtwert für Disk: ${recommended_disk}"

    while true; do
        value="$(get_value "$prompt" "$default")"

        value="${value//[[:space:]]/}"
        value="${value^^}"
        value="${value%GB}"
        value="${value%G}"

        if [[ "$value" =~ ^[0-9]+$ ]] && (( value >= ABS_MIN_DISK_GB )); then
            if (( value < recommended_disk )); then
                warn "Gewählt: ${value} GB. Empfohlen sind mindestens ${recommended_disk} GB; der kleinere Wert wird trotzdem übernommen." >&2
            fi

            printf '%s\n' "$value"
            return 0
        fi

        warn "Disk muss mindestens ${ABS_MIN_DISK_GB} GB groß sein." >&2
    done
}

# -----------------------------------------------------------------------------
# IP-Vorschlag aus VM-/CT-ID
# -----------------------------------------------------------------------------

suggest_ip_from_guest_id() {
    local guest_id="$1"

    # Nur gültige Hostanteile 1..254 können direkt übernommen werden.
    if [[ "$guest_id" =~ ^[0-9]+$ ]] \
       && (( guest_id >= 1 && guest_id <= 254 )); then
        printf '%s.%s/24\n' "$NETWORK_PREFIX" "$guest_id"
        return 0
    fi

    return 1
}

reject_reserved_guest_id() {
    local guest_id="$1"

    if [[ "$guest_id" == "100" ]]; then
        die "VM-/CT-ID 100 ist reserviert und wird nicht vergeben. Bitte ID 101 oder höher verwenden."
    fi
}


# -----------------------------------------------------------------------------
# Generische Einstellungen für zusätzliche Docker-LXC
# -----------------------------------------------------------------------------

configure_optional_lxc_app() {
    local prefix="$1"
    local label="$2"
    local default_cores="$3"
    local default_memory="$4"
    local default_disk="$5"
    local recommended_disk="${6:-$MIN_DISK_GB}"
    local minimum_cores="${7:-$MIN_CPU_CORES}"
    local minimum_memory="${8:-$MIN_RAM_MB}"

    [[ "$recommended_disk" =~ ^[0-9]+$ ]] || \
        die "${label}: ungültiger Disk-Richtwert '${recommended_disk}'."

    local -n ref_id="${prefix}_ID"
    local -n ref_cidr="${prefix}_CIDR"
    local -n ref_ip="${prefix}_IP"
    local -n ref_cores="${prefix}_CORES"
    local -n ref_memory="${prefix}_MEMORY"
    local -n ref_disk="${prefix}_DISK"

    ui_section "Netzwerk & Ressourcen · ${label}"
    ui_note "ENTER übernimmt jeweils den vorgeschlagenen Wert."
    ui_note "Disk-Richtwert: mindestens ${recommended_disk} GB · kleinere Werte ab ${ABS_MIN_DISK_GB} GB möglich"
    ui_section_end

    allocate_id
    ref_id="$(get_value "CT-ID ${label}" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$ref_id"
    resolve_guest_id "$ref_id" "$label"
    ref_id="$RESOLVED_ID"
    RESERVED_IDS["$ref_id"]="$label"

    local ip_default
    ip_default="$(suggest_ip_from_guest_id "$ref_id" || true)"

    if [[ -n "$ip_default" ]]; then
        ref_cidr="$(get_value "${label} IP/CIDR" "$ip_default")"
    else
        warn "CT-ID $ref_id kann nicht direkt als IPv4-Endung verwendet werden."
        ref_cidr="$(get_value "${label} IP/CIDR" "")"
        [[ -n "$ref_cidr" ]] || die "Für ${label} muss eine IP/CIDR angegeben werden."
    fi

    ref_ip="${ref_cidr%%/*}"
    ref_cores="$(get_cpu_cores "CPU-Kerne für ${label}" "$default_cores" "$minimum_cores")"
    ref_memory="$(get_ram_mb "RAM für ${label} in GB" "$default_memory" "$minimum_memory")"
    ref_disk="$(
        get_disk_gb \
            "Root-Disk für ${label} in GB" \
            "$default_disk" \
            "$recommended_disk"
    )"
}


