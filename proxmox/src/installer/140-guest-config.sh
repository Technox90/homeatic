# =============================================================================
# BETRIEBSSYSTEM-VM KONFIGURATION V61
# =============================================================================

validate_vm_name_v61() {
    local value="$1"

    [[ "$value" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$ ]] || \
        die "VM-Name darf nur Buchstaben, Zahlen, Punkt, Minus und Unterstrich enthalten."
}

select_iso_from_cache_v61() {
    local purpose="$1"
    local exclude_virtio="${2:-0}"
    local files=()
    local file selected=""
    local source_path=""

    mkdir -p "$ISO_CACHE_DIR"

    while IFS= read -r file; do
        [[ -n "$file" ]] || continue

        if (( exclude_virtio )) && [[ "${file,,}" == *virtio-win* ]]; then
            continue
        fi

        files+=("$file")
    done < <(
        find "$ISO_CACHE_DIR" -maxdepth 1 -type f -iname '*.iso' -printf '%f\n' 2>/dev/null |
        sort -V
    )

    if (( ${#files[@]} == 0 )); then
        if (( TUI_AVAILABLE )); then
            source_path="$(
                tui_input \
                    "$purpose" \
                    "Keine ISO in ${ISO_CACHE_DIR} gefunden.

Du kannst jetzt einen lokalen ISO-Pfad eingeben; die Datei wird in den permanenten Cache kopiert.
Leer lassen = abbrechen." \
                    ""
            )" || return 1
        else
            read -rp "Lokaler ISO-Pfad für ${purpose} (leer = abbrechen): " source_path
        fi

        [[ -n "$source_path" ]] || return 1
        [[ -f "$source_path" ]] || die "ISO '$source_path' existiert nicht."

        local basename
        basename="$(basename "$source_path")"

        cp --reflink=auto --sparse=always \
            "$source_path" \
            "$ISO_CACHE_DIR/$basename"

        files=("$basename")
    fi

    if (( ${#files[@]} == 1 )); then
        selected="${files[0]}"
    elif (( TUI_AVAILABLE )); then
        local args=()

        for file in "${files[@]}"; do
            args+=("$file" "$file")
        done

        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "$purpose" \
                --ok-button "Auswählen" \
                --cancel-button "Abbrechen" \
                --menu "ISO aus /home/img auswählen:" \
                22 92 12 \
                "${args[@]}" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        echo
        echo "ISO-Dateien:"

        local i=1

        for file in "${files[@]}"; do
            echo "  $i) $file"
            i=$((i + 1))
        done

        read -rp "Nummer: " i
        [[ "$i" =~ ^[0-9]+$ ]] || return 1
        (( i >= 1 && i <= ${#files[@]} )) || return 1

        selected="${files[i-1]}"
    fi

    OS_ISO_FILE="$selected"
    OS_ISO_VOLUME="${IMAGE_CACHE_STORAGE}:iso/${selected}"
}

configure_operating_system_v61() {
    (( INSTALL_OS )) || return 0

    header "BETRIEBSSYSTEM · ${OS_LABEL}"

    allocate_id
    OS_ID="$(get_value "VM-ID für ${OS_LABEL}" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$OS_ID"
    resolve_guest_id "$OS_ID" "$OS_LABEL"
    OS_ID="$RESOLVED_ID"
    RESERVED_IDS["$OS_ID"]="$OS_LABEL"

    local default_name=""
    local default_cores=""
    local default_ram=""
    local default_disk=""
    local disk_recommendation=""

    case "$OS_DISTRO:$OS_MODE" in
        win11:*)
            default_name="windows11-${OS_ID}"
            default_cores="4"
            default_ram="8"
            default_disk="128"
            disk_recommendation="64"
            ;;
        win10:*)
            default_name="windows10-${OS_ID}"
            default_cores="4"
            default_ram="8"
            default_disk="128"
            disk_recommendation="64"
            ;;
        debian:desktop)
            default_name="debian-desktop-${OS_ID}"
            default_cores="4"
            default_ram="4"
            default_disk="64"
            disk_recommendation="32"
            ;;
        debian:headless)
            default_name="debian-server-${OS_ID}"
            default_cores="2"
            default_ram="2"
            default_disk="32"
            disk_recommendation="16"
            ;;
        ubuntu:desktop)
            default_name="ubuntu-desktop-${OS_ID}"
            default_cores="4"
            default_ram="6"
            default_disk="64"
            disk_recommendation="32"
            ;;
        ubuntu:headless)
            default_name="ubuntu-server-${OS_ID}"
            default_cores="2"
            default_ram="2"
            default_disk="32"
            disk_recommendation="16"
            ;;
        mint:desktop)
            default_name="linuxmint-${OS_ID}"
            default_cores="4"
            default_ram="6"
            default_disk="64"
            disk_recommendation="32"
            ;;
        mint:headless)
            default_name="linuxmint-console-${OS_ID}"
            default_cores="2"
            default_ram="2"
            default_disk="32"
            disk_recommendation="16"
            ;;
        *)
            die "Unbekanntes Betriebssystemprofil: ${OS_DISTRO}:${OS_MODE}"
            ;;
    esac

    OS_NAME="$(get_value "VM-Name" "$default_name")"
    validate_vm_name_v61 "$OS_NAME"

    OS_CORES="$(get_cpu_cores "CPU-Kerne für ${OS_LABEL}" "$default_cores")"
    OS_MEMORY="$(get_ram_mb "RAM für ${OS_LABEL} in GB" "$default_ram")"
    OS_DISK="$(
        get_disk_gb \
            "System-Disk für ${OS_LABEL} in GB" \
            "$default_disk" \
            "$disk_recommendation"
    )"

    if [[ "$OS_DISTRO" == "debian" || "$OS_DISTRO" == "ubuntu" ]]; then
        local ip_default
        ip_default="$(suggest_ip_from_guest_id "$OS_ID" || true)"

        if [[ -n "$ip_default" ]]; then
            OS_CIDR="$(get_value "${OS_LABEL} IP/CIDR" "$ip_default")"
        else
            OS_CIDR="$(get_value "${OS_LABEL} IP/CIDR" "")"
        fi

        [[ -n "$OS_CIDR" ]] || die "Für ${OS_LABEL} muss eine IP/CIDR angegeben werden."

        OS_IP="${OS_CIDR%%/*}"
        OS_USER="$(get_value "Linux-Benutzer" "admin")"

        [[ "$OS_USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || \
            die "Linux-Benutzername ist ungültig."

        OS_PASS="$(openssl rand -hex 8)"
    fi

    if [[ "$OS_DISTRO" == "win11" || "$OS_DISTRO" == "win10" ]]; then
        select_iso_from_cache_v61 "${OS_LABEL} ISO" 1 || \
            die "Windows-ISO fehlt. Lege sie unter ${ISO_CACHE_DIR} ab."
    elif [[ "$OS_DISTRO" == "mint" ]]; then
        select_iso_from_cache_v61 "Linux Mint ISO" 1 || \
            die "Linux-Mint-ISO fehlt. Lege sie unter ${ISO_CACHE_DIR} ab."
    fi
}

configure_operating_system_v61

# -----------------------------------------------------------------------------
# Home Assistant Einstellungen
# -----------------------------------------------------------------------------

HA_ID=""
HA_CORES=""
HA_MEMORY=""
HA_DISK=""
HA_CIDR=""
HA_IP=""
HA_DNS=""

if (( INSTALL_HA )); then
    header "HOME ASSISTANT EINSTELLUNGEN"

    allocate_id
    HA_ID="$(get_value "VM-ID Home Assistant" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$HA_ID"
    resolve_guest_id "$HA_ID" "Home Assistant"
    HA_ID="$RESOLVED_ID"
    RESERVED_IDS["$HA_ID"]="Home Assistant"

    HA_IP_DEFAULT="$(suggest_ip_from_guest_id "$HA_ID" || true)"

    if [[ -n "$HA_IP_DEFAULT" ]]; then
        HA_CIDR="$(get_value "Home Assistant IP/CIDR" "$HA_IP_DEFAULT")"
    else
        warn "VM-ID $HA_ID kann nicht direkt als IPv4-Endung verwendet werden."
        HA_CIDR="$(get_value "Home Assistant IP/CIDR" "")"
        [[ -n "$HA_CIDR" ]] || die "Für Home Assistant muss eine IP/CIDR angegeben werden."
    fi
    HA_IP="${HA_CIDR%%/*}"
    HA_DNS="$(get_value "DNS-Server für Home Assistant" "$GATEWAY")"

    if ping -c 1 -W 1 "$HA_IP" >/dev/null 2>&1; then
        warn "Die gewünschte Home-Assistant-IP $HA_IP antwortet bereits auf Ping."
        yn "IP trotzdem verwenden? [j/N]" "N" || die "Andere Home-Assistant-IP wählen."
    fi

    HA_CORES="$(get_cpu_cores "CPU-Kerne für Home Assistant" "8")"
    HA_MEMORY="$(get_ram_mb "RAM für Home Assistant in GB" "8")"
    HA_DISK="$(get_disk_gb "System-Disk für Home Assistant in GB" "64" "64")"
fi

# -----------------------------------------------------------------------------
# Paperless Einstellungen
# -----------------------------------------------------------------------------

PL_ID=""
PAPERLESS_CIDR=""
PAPERLESS_IP=""
PL_CORES=""
PL_MEMORY=""
PL_DISK=""
OLLAMA_MODEL=""
OLLAMA_EMBED_MODEL=""

# V89 · optionaler externer Paperless-Datenspeicher (z. B. Synology NAS via NFS)
PAPERLESS_EXTERNAL_STORAGE=0
PAPERLESS_NAS_IP="192.168.178.20"
PAPERLESS_NAS_PATH="/volume1/Rechnungen"
PAPERLESS_NAS_MOUNT="/mnt/paperless-storage"
PAPERLESS_DATA_SUBDIR="data"
PAPERLESS_MEDIA_SUBDIR="media"
PAPERLESS_EXPORT_SUBDIR="export"
PAPERLESS_CONSUME_SUBDIR="inbox"

PAPERLESS_USER="admin"
PAPERLESS_PASS=""
DB_PASS=""
SECRET_KEY=""

if (( INSTALL_PAPERLESS )); then
    header "PAPERLESS + OLLAMA EINSTELLUNGEN"

    allocate_id
    PL_ID="$(get_value "CT-ID Paperless" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$PL_ID"
    resolve_guest_id "$PL_ID" "Paperless"
    PL_ID="$RESOLVED_ID"
    RESERVED_IDS["$PL_ID"]="Paperless"

    PAPERLESS_IP_DEFAULT="$(suggest_ip_from_guest_id "$PL_ID" || true)"

    if [[ -n "$PAPERLESS_IP_DEFAULT" ]]; then
        PAPERLESS_CIDR="$(get_value "Paperless IP/CIDR" "$PAPERLESS_IP_DEFAULT")"
    else
        warn "CT-ID $PL_ID kann nicht direkt als IPv4-Endung verwendet werden."
        PAPERLESS_CIDR="$(get_value "Paperless IP/CIDR" "")"
        [[ -n "$PAPERLESS_CIDR" ]] || die "Für Paperless muss eine IP/CIDR angegeben werden."
    fi
    PAPERLESS_IP="${PAPERLESS_CIDR%%/*}"

    PL_CORES="$(get_cpu_cores "CPU-Kerne für Paperless/Ollama" "8")"
    PL_MEMORY="$(get_ram_mb "RAM für Paperless/Ollama in GB" "16")"
    PL_DISK="$(get_disk_gb "Root-Disk für Paperless in GB" "64" "64")"

    OLLAMA_MODEL="$(get_value "Ollama LLM-Modell" "qwen2.5:7b")"
    OLLAMA_EMBED_MODEL="$(get_value "Ollama Embedding-Modell" "embeddinggemma")"

    if yn_interactive "Paperless-Daten extern auf einem NAS speichern? [J/n]" "J"; then
        PAPERLESS_EXTERNAL_STORAGE=1
        PAPERLESS_NAS_IP="$(get_value_interactive "Paperless NAS · IP/Hostname" "192.168.178.20")"
        PAPERLESS_NAS_PATH="$(get_value_interactive "Paperless NAS · NFS-Pfad" "/volume1/Rechnungen")"
        PAPERLESS_NAS_MOUNT="/mnt/paperless-storage"
        info "Paperless NAS · Mountpunkt im CT: $PAPERLESS_NAS_MOUNT"
        PAPERLESS_DATA_SUBDIR="$(get_value_interactive "Paperless NAS · Unterordner Daten" "data")"
        PAPERLESS_MEDIA_SUBDIR="$(get_value_interactive "Paperless NAS · Unterordner Media" "media")"
        PAPERLESS_EXPORT_SUBDIR="$(get_value_interactive "Paperless NAS · Unterordner Export" "export")"
        PAPERLESS_CONSUME_SUBDIR="$(get_value_interactive "Paperless NAS · Unterordner Eingang/Inbox" "inbox")"

        [[ -n "$PAPERLESS_NAS_IP" ]] || die "Paperless NAS: IP/Hostname darf nicht leer sein."
        [[ "$PAPERLESS_NAS_PATH" == /* ]] || die "Paperless NAS: NFS-Pfad muss absolut sein (z. B. /volume1/Rechnungen)."
        [[ "$PAPERLESS_NAS_MOUNT" == /* ]] || die "Paperless NAS: Mountpunkt im CT muss absolut sein."
        [[ "$PAPERLESS_NAS_PATH" != *[[:space:]]* ]] || die "Paperless NAS: NFS-Pfad darf in dieser Version keine Leerzeichen enthalten."
        [[ "$PAPERLESS_NAS_MOUNT" != *[[:space:]]* ]] || die "Paperless NAS: lokaler Mountpunkt darf keine Leerzeichen enthalten."

        for _pl_subdir in \
            "$PAPERLESS_DATA_SUBDIR" \
            "$PAPERLESS_MEDIA_SUBDIR" \
            "$PAPERLESS_EXPORT_SUBDIR" \
            "$PAPERLESS_CONSUME_SUBDIR"
        do
            [[ -n "$_pl_subdir" ]] || die "Paperless NAS: Unterordner darf nicht leer sein."
            [[ "$_pl_subdir" != /* && "$_pl_subdir" != *".."* ]] || \
                die "Paperless NAS: Unterordner muss relativ und ohne '..' angegeben werden: $_pl_subdir"
        done
    fi

    PAPERLESS_PASS="$(openssl rand -hex 10)"
    DB_PASS="$(openssl rand -hex 24)"
    SECRET_KEY="$(openssl rand -hex 32)"
fi

# -----------------------------------------------------------------------------
# Pi-hole Einstellungen
# -----------------------------------------------------------------------------

PH_ID=""
PIHOLE_CIDR=""
PIHOLE_IP=""
PIHOLE_PASS=""
PIHOLE_APP_PASS=""
PIHOLE_LANG="DE"
PH_CORES=""
PH_MEMORY=""
PH_DISK=""

if (( INSTALL_PIHOLE )); then
    header "PI-HOLE + UNBOUND EINSTELLUNGEN"

    allocate_id
    PH_ID="$(get_value "CT-ID Pi-hole" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$PH_ID"
    resolve_guest_id "$PH_ID" "Pi-hole"
    PH_ID="$RESOLVED_ID"
    RESERVED_IDS["$PH_ID"]="Pi-hole"

    PIHOLE_IP_DEFAULT="$(suggest_ip_from_guest_id "$PH_ID" || true)"

    if [[ -n "$PIHOLE_IP_DEFAULT" ]]; then
        PIHOLE_CIDR="$(get_value "Pi-hole IP/CIDR" "$PIHOLE_IP_DEFAULT")"
    else
        warn "CT-ID $PH_ID kann nicht direkt als IPv4-Endung verwendet werden."
        PIHOLE_CIDR="$(get_value "Pi-hole IP/CIDR" "")"
        [[ -n "$PIHOLE_CIDR" ]] || die "Für Pi-hole muss eine IP/CIDR angegeben werden."
    fi
    PIHOLE_IP="${PIHOLE_CIDR%%/*}"

    PH_CORES="$(get_cpu_cores "CPU-Kerne für Pi-hole" "4")"
    PH_MEMORY="$(get_ram_mb "RAM für Pi-hole in GB" "1")"
    PH_DISK="$(get_disk_gb "Root-Disk für Pi-hole in GB" "8" "8")"

    echo
    echo "Pi-hole Weboberfläche:"
    echo "  EN = englisches Pi-hole Original"
    echo "  DE = deutsche Community-Übersetzung pimanDE/translate2german"
    echo "       (Repository-Stand derzeit für Pi-hole Web v6.6)"
    echo

    while true; do
        PIHOLE_LANG="$(
            get_value \
                "Sprache für Pi-hole [EN/DE]" \
                "DE"
        )"

        PIHOLE_LANG="${PIHOLE_LANG^^}"

        case "$PIHOLE_LANG" in
            EN|DE) break ;;
            *) warn "Bitte EN oder DE eingeben." ;;
        esac
    done

    # V83: Pi-hole wird absichtlich MIT Web/API-Passwort installiert.
    # Home Assistant Pi-hole v6 benötigt eine authentifizierbare API-Session.
    # Zusätzlich wird nach dem Start ein eigenes App-Passwort für HA erzeugt.
    PIHOLE_PASS="PiHole"
    PIHOLE_APP_PASS=""
fi

# -----------------------------------------------------------------------------
# NetAlertX Einstellungen
# -----------------------------------------------------------------------------

NAX_ID=""
NETALERTX_CIDR=""
NETALERTX_IP=""
NETALERTX_SUBNET=""
NETALERTX_CORES=""
NETALERTX_MEMORY=""
NETALERTX_DISK=""

if (( INSTALL_NETALERTX )); then
    header "NETALERTX EINSTELLUNGEN"

    allocate_id
    NAX_ID="$(get_value "CT-ID NetAlertX" "$ALLOCATED_ID")"
    reject_reserved_guest_id "$NAX_ID"
    resolve_guest_id "$NAX_ID" "NetAlertX"
    NAX_ID="$RESOLVED_ID"
    RESERVED_IDS["$NAX_ID"]="NetAlertX"

    NETALERTX_IP_DEFAULT="$(suggest_ip_from_guest_id "$NAX_ID" || true)"

    if [[ -n "$NETALERTX_IP_DEFAULT" ]]; then
        NETALERTX_CIDR="$(get_value "NetAlertX IP/CIDR" "$NETALERTX_IP_DEFAULT")"
    else
        warn "CT-ID $NAX_ID kann nicht direkt als IPv4-Endung verwendet werden."
        NETALERTX_CIDR="$(get_value "NetAlertX IP/CIDR" "")"
        [[ -n "$NETALERTX_CIDR" ]] || die "Für NetAlertX muss eine IP/CIDR angegeben werden."
    fi
    NETALERTX_IP="${NETALERTX_CIDR%%/*}"

    NETALERTX_SUBNET="$(get_value "Zu scannendes Netzwerk" "${NETWORK_PREFIX}.0/24")"
    NETALERTX_CORES="$(get_cpu_cores "CPU-Kerne für NetAlertX" "4")"
    NETALERTX_MEMORY="$(get_ram_mb "RAM für NetAlertX in GB" "4")"
    NETALERTX_DISK="$(get_disk_gb "Root-Disk für NetAlertX in GB" "12" "12")"
fi

# -----------------------------------------------------------------------------
# Zusatzanwendungen Einstellungen
# -----------------------------------------------------------------------------

UPTIME_ID=""; UPTIME_CIDR=""; UPTIME_IP=""; UPTIME_CORES=""; UPTIME_MEMORY=""; UPTIME_DISK=""
VAULTWARDEN_ID=""; VAULTWARDEN_CIDR=""; VAULTWARDEN_IP=""; VAULTWARDEN_CORES=""; VAULTWARDEN_MEMORY=""; VAULTWARDEN_DISK=""
CADDY_ID=""; CADDY_CIDR=""; CADDY_IP=""; CADDY_CORES=""; CADDY_MEMORY=""; CADDY_DISK=""
STIRLING_ID=""; STIRLING_CIDR=""; STIRLING_IP=""; STIRLING_CORES=""; STIRLING_MEMORY=""; STIRLING_DISK=""
NTFY_ID=""; NTFY_CIDR=""; NTFY_IP=""; NTFY_CORES=""; NTFY_MEMORY=""; NTFY_DISK=""
FORGEJO_ID=""; FORGEJO_CIDR=""; FORGEJO_IP=""; FORGEJO_CORES=""; FORGEJO_MEMORY=""; FORGEJO_DISK=""
SYNCTHING_ID=""; SYNCTHING_CIDR=""; SYNCTHING_IP=""; SYNCTHING_CORES=""; SYNCTHING_MEMORY=""; SYNCTHING_DISK=""
SPEEDTEST_ID=""; SPEEDTEST_CIDR=""; SPEEDTEST_IP=""; SPEEDTEST_CORES=""; SPEEDTEST_MEMORY=""; SPEEDTEST_DISK=""
SCRUTINY_ID=""; SCRUTINY_CIDR=""; SCRUTINY_IP=""; SCRUTINY_CORES=""; SCRUTINY_MEMORY=""; SCRUTINY_DISK=""
MEALIE_ID=""; MEALIE_CIDR=""; MEALIE_IP=""; MEALIE_CORES=""; MEALIE_MEMORY=""; MEALIE_DISK=""
KITCHENOWL_ID=""; KITCHENOWL_CIDR=""; KITCHENOWL_IP=""; KITCHENOWL_CORES=""; KITCHENOWL_MEMORY=""; KITCHENOWL_DISK=""

# Community-Scripts Erweiterungen
PBS_ID=""; PBS_CIDR=""; PBS_IP=""; PBS_CORES=""; PBS_MEMORY=""; PBS_DISK=""
PULSE_ID=""; PULSE_CIDR=""; PULSE_IP=""; PULSE_CORES=""; PULSE_MEMORY=""; PULSE_DISK=""
PVEUPS_ID=""; PVEUPS_CIDR=""; PVEUPS_IP=""; PVEUPS_CORES=""; PVEUPS_MEMORY=""; PVEUPS_DISK=""
SEMAPHORE_ID=""; SEMAPHORE_CIDR=""; SEMAPHORE_IP=""; SEMAPHORE_CORES=""; SEMAPHORE_MEMORY=""; SEMAPHORE_DISK=""
POCKETID_ID=""; POCKETID_CIDR=""; POCKETID_IP=""; POCKETID_CORES=""; POCKETID_MEMORY=""; POCKETID_DISK=""
PROMETHEUS_ID=""; PROMETHEUS_CIDR=""; PROMETHEUS_IP=""; PROMETHEUS_CORES=""; PROMETHEUS_MEMORY=""; PROMETHEUS_DISK=""
PVE_EXPORTER_ID=""; PVE_EXPORTER_CIDR=""; PVE_EXPORTER_IP=""; PVE_EXPORTER_CORES=""; PVE_EXPORTER_MEMORY=""; PVE_EXPORTER_DISK=""
GRAFANA_ID=""; GRAFANA_CIDR=""; GRAFANA_IP=""; GRAFANA_CORES=""; GRAFANA_MEMORY=""; GRAFANA_DISK=""
PANGOLIN_ID=""; PANGOLIN_CIDR=""; PANGOLIN_IP=""; PANGOLIN_CORES=""; PANGOLIN_MEMORY=""; PANGOLIN_DISK=""
NEWT_ID=""; NEWT_CIDR=""; NEWT_IP=""; NEWT_CORES=""; NEWT_MEMORY=""; NEWT_DISK=""
GATUS_ID=""; GATUS_CIDR=""; GATUS_IP=""; GATUS_CORES=""; GATUS_MEMORY=""; GATUS_DISK=""
HOMEPAGE_ID=""; HOMEPAGE_CIDR=""; HOMEPAGE_IP=""; HOMEPAGE_CORES=""; HOMEPAGE_MEMORY=""; HOMEPAGE_DISK=""
NPM_ID=""; NPM_CIDR=""; NPM_IP=""; NPM_CORES=""; NPM_MEMORY=""; NPM_DISK=""
EMQX_ID=""; EMQX_CIDR=""; EMQX_IP=""; EMQX_CORES=""; EMQX_MEMORY=""; EMQX_DISK=""
PBS_ROOT_PASS=""
PULSE_ROOT_PASS=""
PULSE_ADMIN_USER="admin"
PULSE_ADMIN_PASS=""
PULSE_API_TOKEN=""
PULSE_PVE_REGISTERED=0
PULSE_PBS_REGISTERED=0
PULSE_API_TOKEN_VALID=0
PULSE_INSTALL_FAILED=0
PULSE_INSTALL_ERROR=""
PVEUPS_ROOT_PASS=""
PVEUPS_SKIPPED=0
PVEUPS_INSTALLED=0

SEMAPHORE_ROOT_PASS=""
SEMAPHORE_ADMIN_PASS=""
SEMAPHORE_COOKIE_HASH=""
SEMAPHORE_COOKIE_ENCRYPTION=""
SEMAPHORE_ACCESS_KEY_ENCRYPTION=""
POCKETID_ROOT_PASS=""
POCKETID_PUBLIC_URL=""
POCKETID_ENCRYPTION_KEY=""
PROMETHEUS_ROOT_PASS=""
PVE_EXPORTER_ROOT_PASS=""
PVE_EXPORTER_TOKEN_SECRET=""
PVE_EXPORTER_TOKEN_ID="prometheus@pve!exporter"
PVE_EXPORTER_TARGET_IP=""
GRAFANA_ROOT_PASS=""
GRAFANA_ADMIN_PASS=""
PANGOLIN_ROOT_PASS=""
NEWT_ROOT_PASS=""
GATUS_ROOT_PASS=""
HOMEPAGE_ROOT_PASS=""
NPM_ROOT_PASS=""
EMQX_ROOT_PASS=""
EMQX_ADMIN_PASS=""

PANGOLIN_URL=""
PANGOLIN_EMAIL=""
NEWT_SITE_ID=""
NEWT_SITE_SECRET=""
NEWT_ENDPOINT=""
CROWDSEC_TARGETS=""

VAULTWARDEN_ADMIN_TOKEN=""
VAULTWARDEN_BACKUP_ENABLED=0
VAULTWARDEN_BACKUP_TARGETS=""
VAULTWARDEN_BACKUP_GUIDE="https://github.com/Technox90/homeatic/blob/main/proxmox/VAULTWARDEN-BACKUP.md"
STIRLING_ADMIN_USER="admin"
STIRLING_ADMIN_PASS=""
SPEEDTEST_ADMIN_EMAIL="admin@local.invalid"
SPEEDTEST_ADMIN_PASS=""
SPEEDTEST_APP_KEY=""
MEALIE_DEFAULT_USER="changeme@example.com"
MEALIE_DEFAULT_PASS="MyPassword"

if (( INSTALL_UPTIME )); then
    header "UPTIME KUMA EINSTELLUNGEN"
    configure_optional_lxc_app UPTIME "Uptime Kuma" 4 2 12 12
fi

if (( INSTALL_VAULTWARDEN )); then
    header "VAULTWARDEN EINSTELLUNGEN"
    # Backup-Auswahl vor den normalen LXC-Einstellungen; im unattended Optimalmodus aus.
    if (( ! ${OPTIMAL_INSTALL:-0} )); then
        local_vw_backup_choice=""
        if (( TUI_AVAILABLE )); then
            if whiptail --backtitle "$TUI_BACKTITLE" --title "VAULTWARDEN BACKUP" \
                --yesno "Verschluesselte Offsite-Backups auf Root-Server einrichten?\n\nAnleitung: $VAULTWARDEN_BACKUP_GUIDE\n\nDanach folgen wie gewohnt die Installations-Einstellungen." \
                16 90; then
                VAULTWARDEN_BACKUP_ENABLED=1
            fi
        else
            echo "Optionale Vaultwarden-Backups auf Root-Server?"
            echo "Anleitung: $VAULTWARDEN_BACKUP_GUIDE"
            read -r -p "Backup einrichten? [j/N]: " local_vw_backup_choice || true
            [[ "$local_vw_backup_choice" =~ ^[jJyY]$ ]] && VAULTWARDEN_BACKUP_ENABLED=1
        fi
    fi
    if (( VAULTWARDEN_BACKUP_ENABLED )); then
        echo
        echo "Backup-Anleitung (Root-Server vorbereiten):"
        echo "  $VAULTWARDEN_BACKUP_GUIDE"
        echo "Nach dem Vorbereiten folgen die Vaultwarden-Installationsparameter."
        read -r -p "ENTER = Einstellungen fortsetzen (Vorbereitung kann spaeter beendet werden) ..." _vw_continue || true
        while :; do
            read -r -p "Backup-Ziele (user@host:/absoluter/pfad; mehrere mit Komma): " VAULTWARDEN_BACKUP_TARGETS || true
            if [[ "$VAULTWARDEN_BACKUP_TARGETS" =~ ^[a-z_][a-z0-9_-]*@[A-Za-z0-9.-]+:/[A-Za-z0-9_./-]+(,[a-z_][a-z0-9_-]*@[A-Za-z0-9.-]+:/[A-Za-z0-9_./-]+)*$ ]]; then
                break
            fi
            warn "Ungueltiges Ziel. Beispiel: vwbackup@backup.example.net:/srv/vaultwarden-backups"
        done
    fi
    configure_optional_lxc_app VAULTWARDEN "Vaultwarden" 2 1 8 8
    VAULTWARDEN_ADMIN_TOKEN="$(openssl rand -hex 32)"
fi

if (( INSTALL_CADDY )); then
    header "CADDY REVERSE PROXY EINSTELLUNGEN"
    configure_optional_lxc_app CADDY "Caddy Reverse Proxy" 2 2 8 8
fi

if (( INSTALL_STIRLING )); then
    header "STIRLING PDF EINSTELLUNGEN"
    configure_optional_lxc_app STIRLING "Stirling PDF" 8 4 16 16
    STIRLING_ADMIN_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_NTFY )); then
    header "NTFY EINSTELLUNGEN"
    configure_optional_lxc_app NTFY "ntfy" 2 1 8 8
fi

if (( INSTALL_FORGEJO )); then
    header "FORGEJO EINSTELLUNGEN"
    configure_optional_lxc_app FORGEJO "Forgejo" 2 1 12 12
fi

if (( INSTALL_SYNCTHING )); then
    header "SYNCTHING EINSTELLUNGEN"
    configure_optional_lxc_app SYNCTHING "Syncthing" 2 1 8 8
fi

if (( INSTALL_SPEEDTEST )); then
    header "SPEEDTEST TRACKER EINSTELLUNGEN"
    configure_optional_lxc_app SPEEDTEST "Speedtest Tracker" 2 1 8 8
    SPEEDTEST_ADMIN_PASS="$(openssl rand -hex 12)"
    SPEEDTEST_APP_KEY="base64:$(openssl rand -base64 32 | tr -d '\n')"
fi

if (( INSTALL_SCRUTINY )); then
    header "SCRUTINY EINSTELLUNGEN"
    configure_optional_lxc_app SCRUTINY "Scrutiny" 2 2 12 12
fi

if (( INSTALL_KITCHENOWL )); then
    header "KITCHENOWL EINSTELLUNGEN"
    allocate_id
    KITCHENOWL_ID="$(get_value "CT-ID KitchenOwl" "$ALLOCATED_ID")"
    [[ "$KITCHENOWL_ID" =~ ^[0-9]+$ ]] || die "KitchenOwl: ungültige CT-ID."
    reject_reserved_guest_id "$KITCHENOWL_ID"
    free_id_check "$KITCHENOWL_ID" || die "KitchenOwl: CT-/VM-ID belegt; vorhandene Gäste bleiben unverändert."
    RESERVED_IDS["$KITCHENOWL_ID"]="KitchenOwl"
    KITCHENOWL_CIDR="$(get_value "KitchenOwl IP/CIDR" "$(suggest_ip_from_guest_id "$KITCHENOWL_ID" || true)")"
    KITCHENOWL_IP="${KITCHENOWL_CIDR%%/*}"
    [[ -n "$KITCHENOWL_IP" ]] || die "KitchenOwl: IP fehlt."
    KITCHENOWL_CORES="$(get_cpu_cores "CPU-Kerne für KitchenOwl" 4 4)"
    # V199: alte Profilantworten trotz aktualisierter Prompt-Beschriftung erhalten.
    if [[ -n "${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 4)]+set}" && -z "${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 2)]+set}" ]]; then
        SETUP_PROFILE_VALUES["RAM für KitchenOwl in GB (mind. 2)"]="${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 4)]}"
    fi
    while true; do
        KITCHENOWL_MEMORY="$(get_ram_mb "RAM für KitchenOwl in GB (mind. 2)" 2)"
        (( KITCHENOWL_MEMORY >= 2048 )) && break
        warn "KitchenOwl benötigt mindestens 2 GB RAM."
    done
    while true; do
        KITCHENOWL_DISK="$(get_disk_gb "Root-Disk für KitchenOwl in GB (mind. 16)" 16 16)"
        (( KITCHENOWL_DISK >= 16 )) && break
        warn "KitchenOwl benötigt mindestens 16 GB Root-Disk."
    done
fi

if (( INSTALL_MEALIE )); then
    header "MEALIE EINSTELLUNGEN"
    configure_optional_lxc_app MEALIE "Mealie" 2 1 8 8
    # Mealie v3 dokumentiert diesen Erstlogin weiterhin offiziell. Das Script
    # speichert ihn separat und weist im Abschluss darauf hin, ihn sofort zu ändern.
    MEALIE_DEFAULT_USER="changeme@example.com"
    MEALIE_DEFAULT_PASS="MyPassword"
fi

if (( INSTALL_PBS )); then
    header "PROXMOX BACKUP SERVER EINSTELLUNGEN"
    configure_optional_lxc_app PBS "Proxmox Backup Server" 2 2 128 32
    PBS_ROOT_PASS="$(openssl rand -hex 12)"
    echo
    echo "PBS-LXC Standardgröße: 128 GB."
    echo "PBS-Datastore: nach Installation separat konfigurieren, z. B. auf dem NAS."
fi

if (( INSTALL_PULSE )); then
    header "PULSE EINSTELLUNGEN"
    ui_section "Empfohlener Standard"
    ui_kv "CPU" "2 Kerne"
    ui_kv "RAM" "4 GB"
    ui_kv "Disk" "12 GB"
    ui_section_end
    configure_optional_lxc_app PULSE "Pulse" 2 4 12 12

    # Getrennte Zugangsdaten:
    # - LXC-root nur für Containerwartung
    # - Pulse-Admin für die Weboberfläche
    # - API-Token für die automatische Proxmox/PBS-Einrichtung
    PULSE_ROOT_PASS="$(openssl rand -hex 12)"
    PULSE_ADMIN_PASS="$(openssl rand -hex 16)"
    PULSE_API_TOKEN="$(openssl rand -hex 32)"

    ui_section "Automatische Pulse-Einrichtung"
    ui_kv "Admin" "$PULSE_ADMIN_USER"
    ui_kv "Web" "https://${PULSE_IP}/"
    ui_kv "Zeitzone" "$(pve_host_timezone)"
    ui_kv "Discovery-Netz" "${NETWORK_PREFIX}.0/24"
    ui_note "Der First-Run-/Bootstrap-Assistent wird automatisch übersprungen."
    ui_note "Der Proxmox-Host wird mit einem eigenen eingeschränkten Monitoring-Token registriert."
    if (( INSTALL_PBS )); then
        ui_note "Der in diesem Lauf installierte PBS wird ebenfalls automatisch registriert."
    fi
    ui_note "Passwörter/API-Token werden nur in der geschützten Passwortdatei gespeichert."
    ui_section_end
fi

if (( INSTALL_PVEUPS )); then
    header "PVE-UPS EINSTELLUNGEN"
    if community_pve_ups_available; then
        ui_section "Empfohlener Standard"
        ui_kv "CPU" "2 Kerne"
        ui_kv "RAM" "512 MiB"
        ui_kv "Disk" "8 GB"
        ui_kv "Disk-Richtwert" "8 GB · V107 Sicherheitsreserve"
        ui_section_end
        configure_optional_lxc_app PVEUPS "PVE-UPS" 2 512M 8 8 2 512
        PVEUPS_ROOT_PASS="$(openssl rand -hex 12)"
    else
        if (( OPTIMAL_INSTALL )); then
            die "PVE-UPS ist nicht verfügbar; der feste Optimal-Stack wird nicht unvollständig installiert."
        fi
        warn "PVE-UPS ist bei Community-Scripts derzeit nicht freigegeben oder der Status ist nicht erreichbar."
        echo "Die Komponente wird in diesem Lauf sicher übersprungen."
        INSTALL_PVEUPS=0
        PVEUPS_SKIPPED=1
    fi
fi


if (( INSTALL_SEMAPHORE )); then
    header "SEMAPHORE EINSTELLUNGEN"
    configure_optional_lxc_app SEMAPHORE "Semaphore" 4 4 10 10
    SEMAPHORE_ROOT_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_POCKETID )); then
    header "POCKET ID EINSTELLUNGEN"
    configure_optional_lxc_app POCKETID "Pocket ID" 2 2 8 8
    POCKETID_ROOT_PASS="$(openssl rand -hex 12)"
    POCKETID_PUBLIC_URL="$(get_value "Pocket ID öffentliche Domain (ohne https://)" "pocketid.example.invalid")"
    POCKETID_PUBLIC_URL="${POCKETID_PUBLIC_URL#https://}"
    POCKETID_PUBLIC_URL="${POCKETID_PUBLIC_URL#http://}"
    POCKETID_PUBLIC_URL="${POCKETID_PUBLIC_URL%/}"
    [[ -n "$POCKETID_PUBLIC_URL" ]] || die "Pocket ID: öffentliche Domain darf nicht leer sein."
    [[ "$POCKETID_PUBLIC_URL" != *[[:space:]]* ]] || die "Pocket ID: öffentliche Domain darf keine Leerzeichen enthalten."
fi

if (( INSTALL_PROMETHEUS )); then
    header "PROMETHEUS EINSTELLUNGEN"
    configure_optional_lxc_app PROMETHEUS "Prometheus" 4 4 24 24
    PROMETHEUS_ROOT_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_PVE_EXPORTER )); then
    header "PROMETHEUS PVE EXPORTER EINSTELLUNGEN"
    configure_optional_lxc_app PVE_EXPORTER "Prometheus PVE Exporter" 1 1 6 6 1
    PVE_EXPORTER_ROOT_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_GRAFANA )); then
    header "GRAFANA EINSTELLUNGEN"
    configure_optional_lxc_app GRAFANA "Grafana" 4 4 12 12
    GRAFANA_ROOT_PASS="$(openssl rand -hex 12)"
    GRAFANA_ADMIN_PASS="$(openssl rand -hex 16)"
fi

if (( INSTALL_PANGOLIN )); then
    header "PANGOLIN EINSTELLUNGEN"
    configure_optional_lxc_app PANGOLIN "Pangolin" 2 4 16 16
    PANGOLIN_ROOT_PASS="$(openssl rand -hex 12)"

    PANGOLIN_URL="$(get_value "Pangolin öffentliche Domain" "pangolin.example.invalid")"
    PANGOLIN_EMAIL="$(get_value "Pangolin Admin-E-Mail" "admin@example.invalid")"
fi

if (( INSTALL_NEWT )); then
    header "NEWT EINSTELLUNGEN"
    configure_optional_lxc_app NEWT "Newt" 2 1 8 8
    NEWT_ROOT_PASS="$(openssl rand -hex 12)"
    NEWT_SITE_ID="$(get_value "Newt ID" "")"

    if (( TUI_AVAILABLE )); then
        NEWT_SITE_SECRET="$(
            tui_password "NEWT SECRET" "Newt Secret aus dem Pangolin-Dashboard"
        )" || die "Newt Secret fehlt."
    else
        read -rsp "Newt Secret: " NEWT_SITE_SECRET
        echo
    fi

    newt_default="https://"
    if [[ -n "$PANGOLIN_URL" && "$PANGOLIN_URL" != "pangolin.example.invalid" ]]; then
        newt_default="https://${PANGOLIN_URL}"
    fi

    NEWT_ENDPOINT="$(get_value "Pangolin Endpoint für Newt" "$newt_default")"

    [[ -n "$NEWT_SITE_ID" ]] || die "Newt ID fehlt."
    [[ -n "$NEWT_SITE_SECRET" ]] || die "Newt Secret fehlt."
fi

if (( INSTALL_GATUS )); then
    header "GATUS EINSTELLUNGEN"
    configure_optional_lxc_app GATUS "Gatus" 2 2 8 8
    GATUS_ROOT_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_HOMEPAGE )); then
    header "HOMEPAGE EINSTELLUNGEN"
    configure_optional_lxc_app HOMEPAGE "Homepage" 2 4 10 10
    HOMEPAGE_ROOT_PASS="$(openssl rand -hex 12)"
fi

if (( INSTALL_NPM )); then
    header "NGINX PROXY MANAGER EINSTELLUNGEN"
    configure_optional_lxc_app NPM "Nginx Proxy Manager" 2 2 12 12
    NPM_ROOT_PASS="$(openssl rand -hex 12)"
    ui_note "NPM nutzt Port 80/443 selbst. Die Admin-Oberfläche bleibt technisch bedingt auf Port 81."
fi

if (( INSTALL_EMQX )); then
    header "EMQX MQTT EINSTELLUNGEN"
    configure_optional_lxc_app EMQX "EMQX MQTT Broker" 2 4 10 10
    EMQX_ROOT_PASS="$(openssl rand -hex 12)"
    EMQX_ADMIN_PASS="$(openssl rand -hex 12)"
    ui_note "MQTT 1883 · MQTTS 8883 · WebSocket 8083 · WSS 8084"
    ui_note "EMQX Dashboard intern 18083 -> extern HTTP 80 + HTTPS 443."
fi

if (( INSTALL_CROWDSEC )); then
    header "CROWDSEC ADD-ON"

    crowdsec_default_targets=()
    (( INSTALL_CADDY )) && crowdsec_default_targets+=("$CADDY_ID")
    (( INSTALL_POCKETID )) && crowdsec_default_targets+=("$POCKETID_ID")
    (( INSTALL_PANGOLIN )) && crowdsec_default_targets+=("$PANGOLIN_ID")
    (( INSTALL_NPM )) && crowdsec_default_targets+=("$NPM_ID")

    crowdsec_default="$(IFS=,; printf '%s' "${crowdsec_default_targets[*]}")"

    CROWDSEC_TARGETS="$(
        get_value \
            "CrowdSec Ziel-CT-IDs (Komma getrennt)" \
            "$crowdsec_default"
    )"
fi

# IP-Konflikte zwischen ausgewählten Diensten verhindern.
declare -A SERVICE_IPS=()

register_service_ip() {
    local name="$1"
    local ip="$2"

    [[ -n "$ip" ]] || return 0

    if [[ -n "${SERVICE_IPS[$ip]:-}" ]]; then
        die "IP-Konflikt: $name und ${SERVICE_IPS[$ip]} verwenden beide $ip."
    fi

    SERVICE_IPS["$ip"]="$name"
}

(( INSTALL_HA )) && register_service_ip "Home Assistant" "$HA_IP"
(( INSTALL_PAPERLESS )) && register_service_ip "Paperless" "$PAPERLESS_IP"
(( INSTALL_PIHOLE )) && register_service_ip "Pi-hole" "$PIHOLE_IP"
(( INSTALL_NETALERTX )) && register_service_ip "NetAlertX" "$NETALERTX_IP"
(( INSTALL_UPTIME )) && register_service_ip "Uptime Kuma" "$UPTIME_IP"
(( INSTALL_VAULTWARDEN )) && register_service_ip "Vaultwarden" "$VAULTWARDEN_IP"
(( INSTALL_CADDY )) && register_service_ip "Caddy" "$CADDY_IP"
(( INSTALL_STIRLING )) && register_service_ip "Stirling PDF" "$STIRLING_IP"
(( INSTALL_NTFY )) && register_service_ip "ntfy" "$NTFY_IP"
(( INSTALL_FORGEJO )) && register_service_ip "Forgejo" "$FORGEJO_IP"
(( INSTALL_SYNCTHING )) && register_service_ip "Syncthing" "$SYNCTHING_IP"
(( INSTALL_SPEEDTEST )) && register_service_ip "Speedtest Tracker" "$SPEEDTEST_IP"
(( INSTALL_SCRUTINY )) && register_service_ip "Scrutiny" "$SCRUTINY_IP"
(( INSTALL_MEALIE )) && register_service_ip "Mealie" "$MEALIE_IP"
(( INSTALL_KITCHENOWL )) && register_service_ip "KitchenOwl" "$KITCHENOWL_IP"
(( INSTALL_PBS )) && register_service_ip "Proxmox Backup Server" "$PBS_IP"
(( INSTALL_PULSE )) && register_service_ip "Pulse" "$PULSE_IP"
(( INSTALL_PVEUPS )) && register_service_ip "PVE-UPS" "$PVEUPS_IP"
(( INSTALL_SEMAPHORE )) && register_service_ip "Semaphore" "$SEMAPHORE_IP"
(( INSTALL_POCKETID )) && register_service_ip "Pocket ID" "$POCKETID_IP"
(( INSTALL_PROMETHEUS )) && register_service_ip "Prometheus" "$PROMETHEUS_IP"
(( INSTALL_PVE_EXPORTER )) && register_service_ip "Prometheus PVE Exporter" "$PVE_EXPORTER_IP"
(( INSTALL_GRAFANA )) && register_service_ip "Grafana" "$GRAFANA_IP"
(( INSTALL_PANGOLIN )) && register_service_ip "Pangolin" "$PANGOLIN_IP"
(( INSTALL_NEWT )) && register_service_ip "Newt" "$NEWT_IP"
(( INSTALL_GATUS )) && register_service_ip "Gatus" "$GATUS_IP"
(( INSTALL_HOMEPAGE )) && register_service_ip "Homepage" "$HOMEPAGE_IP"
(( INSTALL_NPM )) && register_service_ip "Nginx Proxy Manager" "$NPM_IP"
(( INSTALL_EMQX )) && register_service_ip "EMQX MQTT Broker" "$EMQX_IP"

# -----------------------------------------------------------------------------
# Zusammenfassung
# -----------------------------------------------------------------------------

# V183: opt-in at installation time, after all guest IDs are allocated.
# Never reuse a profile's old network prefix or resume a paused configuration.
IPV6_NEW_PREFIX=""
IPV6_NEW_HOST_ID=""
IPV6_CONF_PATH="/root/.config/proxmox-auto-updater/local-ipv6.json"
if (( NEED_GUESTS )); then
    header "IPv6 · LOKALES DUAL STACK"
    if [[ -f "$IPV6_CONF_PATH" ]]; then
        ipv6_existing_host_id="$(jq -er '.host_id | numbers' "$IPV6_CONF_PATH")" ||
            die "Vorhandene IPv6-Konfiguration ungültig; Wartungsmenü prüfen."
        [[ "$ipv6_existing_host_id" =~ ^[1-9][0-9]{0,8}$ ]] ||
            die "Vorhandene IPv6-Host-ID ungültig."
        [[ -z "${RESERVED_IDS[$ipv6_existing_host_id]:-}" ]] ||
            die "Geplante Gast-ID kollidiert mit der IPv6-Host-ID $ipv6_existing_host_id."
        ipv6_existing_bridge="$(jq -er '.bridge | strings' "$IPV6_CONF_PATH")" ||
            die "Vorhandene IPv6-Bridge ungültig."
        if [[ "$ipv6_existing_bridge" == "$BRIDGE" ]]; then
            info "Vorhandene IPv6-Konfiguration wird für neue Gäste übernommen."
        else
            warn "IPv6-Automatik gilt nur für die bereits konfigurierte Bridge $ipv6_existing_bridge."
        fi
    elif [[ -f "${IPV6_CONF_PATH}.paused" ]]; then
        info "IPv6-Synchronisierung ist pausiert und bleibt pausiert."
    elif (( ${OPTIMAL_INSTALL:-0} )); then
        info "Optimalmodus: kein neues IPv6-Opt-in ohne vorherige Konfiguration im Wartungsmenü."
    elif yn "Feste lokale IPv6-Adressen zusätzlich zu IPv4 einrichten? [j/N]" "N"; then
        echo "Verwende das dauerhafte ULA-Präfix /64 des eigenen Routers."
        echo "Beispiel: fd12:3456:789a::/64 (nicht ungeprüft übernehmen)."
        read -r -p "ULA-Präfix: " IPV6_NEW_PREFIX || die "IPv6-Eingabe abgebrochen."
        read -r -p "Freie Host-ID [100]: " IPV6_NEW_HOST_ID || die "IPv6-Eingabe abgebrochen."
        IPV6_NEW_HOST_ID="${IPV6_NEW_HOST_ID:-100}"
        [[ "$IPV6_NEW_HOST_ID" =~ ^[1-9][0-9]{0,8}$ ]] || die "IPv6-Host-ID ungültig."
        [[ -z "${RESERVED_IDS[$IPV6_NEW_HOST_ID]:-}" ]] ||
            die "IPv6-Host-ID kollidiert mit einer geplanten Gast-ID."
        /usr/local/sbin/proxmox-managed-updates --ipv6-plan \
            "$IPV6_NEW_PREFIX" "$BRIDGE" "$IPV6_NEW_HOST_ID" ||
            die "IPv6-Plan ungültig. Es wurde keine neue IPv6-Konfiguration gespeichert."
    fi
fi

header "ZUSAMMENFASSUNG"
ui_note "Host-RAM-Empfehlung: mindestens 32 GB, mit zusätzlicher Windows-VM mindestens 42 GB; mehr bei hoher KI-/VM-Last."

echo "${BOLD}Die folgenden Komponenten werden mit diesen Einstellungen installiert:${RESET}"
echo

if [[ -n "$IPV6_NEW_PREFIX" ]]; then
    ui_card "IPv6 · Dual Stack" "ULA-Präfix" "$IPV6_NEW_PREFIX" "Bridge" "$BRIDGE" "Host-ID" "$IPV6_NEW_HOST_ID"
elif [[ -f "$IPV6_CONF_PATH" ]]; then
    ui_note "IPv6: bestehende Opt-in-Konfiguration bleibt aktiv."
fi

(( INSTALL_DASHBOARD )) && ui_card \
    "Dashboard" \
    "URL" "https://${DASHBOARD_IP}/" \
    "Historie" "1h · 6h · 12h · 24h · 7 Tage · 1 Monat" \
    "Power" "Neustart/Shutdown mit Steuer-Code"

if (( INSTALL_OS )); then
    ui_card \
        "Betriebssystem · ${OS_LABEL}" \
        "VM-ID" "$OS_ID" \
        "Name" "$OS_NAME" \
        "Profil" "$([[ "$OS_MODE" == "desktop" ]] && echo "mit Grafik" || echo "ohne Grafik")" \
        "CPU / RAM" "${OS_CORES} / $((OS_MEMORY / 1024)) GB" \
        "Disk" "${OS_DISK} GB" \
        "Netzwerk" "$([[ -n "$OS_CIDR" ]] && echo "$OS_CIDR" || echo "DHCP / im Gast")" \
        "Methode" "$([[ "$OS_DISTRO" == "debian" || "$OS_DISTRO" == "ubuntu" ]] && echo "Cloud-Image · automatisch" || echo "ISO · VM vorbereitet")"
fi

(( INSTALL_HA )) && ui_card \
    "Home Assistant" \
    "VM-ID" "$HA_ID" \
    "IP" "$HA_IP" \
    "CPU / RAM" "${HA_CORES} / $((HA_MEMORY / 1024)) GB" \
    "Disk" "${HA_DISK} GB" \
    "Web (HAOS nativ)" "http://${HA_IP}:8123/"

if (( INSTALL_PAPERLESS )); then
    if (( PAPERLESS_EXTERNAL_STORAGE )); then
        ui_card \
            "Paperless + Ollama" \
            "CT-ID" "$PL_ID" \
            "IP" "$PAPERLESS_IP" \
            "CPU / RAM" "${PL_CORES} / $((PL_MEMORY / 1024)) GB" \
            "Disk" "${PL_DISK} GB" \
            "LLM" "$OLLAMA_MODEL" \
            "NAS" "${PAPERLESS_NAS_IP}:${PAPERLESS_NAS_PATH}" \
            "Ordner" "data=${PAPERLESS_DATA_SUBDIR} · media=${PAPERLESS_MEDIA_SUBDIR} · export=${PAPERLESS_EXPORT_SUBDIR} · inbox=${PAPERLESS_CONSUME_SUBDIR}"
    else
        ui_card \
            "Paperless + Ollama" \
            "CT-ID" "$PL_ID" \
            "IP" "$PAPERLESS_IP" \
            "CPU / RAM" "${PL_CORES} / $((PL_MEMORY / 1024)) GB" \
            "Disk" "${PL_DISK} GB" \
            "LLM" "$OLLAMA_MODEL" \
            "Daten" "lokal im LXC"
    fi
fi

(( INSTALL_PIHOLE )) && ui_card \
    "Pi-hole + Unbound" \
    "CT-ID" "$PH_ID" \
    "IP / DNS" "${PIHOLE_IP} / Port 53" \
    "CPU / RAM" "${PH_CORES} / $((PH_MEMORY / 1024)) GB" \
    "Disk" "${PH_DISK} GB" \
    "Sprache" "$PIHOLE_LANG"

(( INSTALL_NETALERTX )) && ui_card \
    "NetAlertX" \
    "CT-ID" "$NAX_ID" \
    "Web" "https://${NETALERTX_IP}/" \
    "Scan-Netz" "$NETALERTX_SUBNET" \
    "CPU / RAM" "${NETALERTX_CORES} / $((NETALERTX_MEMORY / 1024)) GB" \
    "Disk" "${NETALERTX_DISK} GB"

(( INSTALL_UPTIME )) && ui_card \
    "Uptime Kuma" \
    "CT-ID" "$UPTIME_ID" \
    "Web" "https://${UPTIME_IP}/" \
    "CPU / RAM" "${UPTIME_CORES} / $((UPTIME_MEMORY / 1024)) GB" \
    "Disk" "${UPTIME_DISK} GB" \
    "Daten" "/home/Data/uptime-kuma"

(( INSTALL_VAULTWARDEN )) && ui_card \
    "Vaultwarden" \
    "CT-ID" "$VAULTWARDEN_ID" \
    "Web" "https://${VAULTWARDEN_IP}/" \
    "CPU / RAM" "${VAULTWARDEN_CORES} / $((VAULTWARDEN_MEMORY / 1024)) GB" \
    "Disk" "${VAULTWARDEN_DISK} GB" \
    "Hinweis" "HTTPS für Web-Vault erforderlich"

(( INSTALL_CADDY )) && ui_card \
    "Caddy Reverse Proxy" \
    "CT-ID" "$CADDY_ID" \
    "Web" "http://${CADDY_IP}/" \
    "CPU / RAM" "${CADDY_CORES} / $((CADDY_MEMORY / 1024)) GB" \
    "Disk" "${CADDY_DISK} GB"

(( INSTALL_STIRLING )) && ui_card \
    "Stirling PDF" \
    "CT-ID" "$STIRLING_ID" \
    "Web" "https://${STIRLING_IP}/" \
    "CPU / RAM" "${STIRLING_CORES} / $((STIRLING_MEMORY / 1024)) GB" \
    "Disk" "${STIRLING_DISK} GB"

(( INSTALL_NTFY )) && ui_card \
    "ntfy" \
    "CT-ID" "$NTFY_ID" \
    "Web" "https://${NTFY_IP}/" \
    "CPU / RAM" "${NTFY_CORES} / $((NTFY_MEMORY / 1024)) GB" \
    "Disk" "${NTFY_DISK} GB"

(( INSTALL_FORGEJO )) && ui_card \
    "Forgejo" \
    "CT-ID" "$FORGEJO_ID" \
    "Web" "https://${FORGEJO_IP}/" \
    "Git SSH" "${FORGEJO_IP}:222" \
    "CPU / RAM" "${FORGEJO_CORES} / $((FORGEJO_MEMORY / 1024)) GB"

(( INSTALL_SYNCTHING )) && ui_card \
    "Syncthing" \
    "CT-ID" "$SYNCTHING_ID" \
    "Web" "https://${SYNCTHING_IP}/" \
    "CPU / RAM" "${SYNCTHING_CORES} / $((SYNCTHING_MEMORY / 1024)) GB" \
    "Disk" "${SYNCTHING_DISK} GB"

(( INSTALL_SPEEDTEST )) && ui_card \
    "Speedtest Tracker" \
    "CT-ID" "$SPEEDTEST_ID" \
    "Web" "https://${SPEEDTEST_IP}/" \
    "CPU / RAM" "${SPEEDTEST_CORES} / $((SPEEDTEST_MEMORY / 1024)) GB" \
    "Disk" "${SPEEDTEST_DISK} GB"

(( INSTALL_SCRUTINY )) && ui_card \
    "Scrutiny" \
    "CT-ID" "$SCRUTINY_ID" \
    "Web" "https://${SCRUTINY_IP}/" \
    "CPU / RAM" "${SCRUTINY_CORES} / $((SCRUTINY_MEMORY / 1024)) GB" \
    "Disk" "${SCRUTINY_DISK} GB" \
    "Collector" "Proxmox-Host · alle 15 Minuten"

(( INSTALL_KITCHENOWL )) && ui_card \
    "KitchenOwl" \
    "CT-ID" "$KITCHENOWL_ID" \
    "Web" "https://${KITCHENOWL_IP}/" \
    "CPU / RAM" "${KITCHENOWL_CORES} / $((KITCHENOWL_MEMORY / 1024)) GB" \
    "Disk" "${KITCHENOWL_DISK} GB"

(( INSTALL_MEALIE )) && ui_card \
    "Mealie" \
    "CT-ID" "$MEALIE_ID" \
    "Web" "https://${MEALIE_IP}/" \
    "CPU / RAM" "${MEALIE_CORES} / $((MEALIE_MEMORY / 1024)) GB" \
    "Disk" "${MEALIE_DISK} GB"

(( INSTALL_PBS )) && ui_card \
    "Proxmox Backup Server" \
    "CT-ID" "$PBS_ID" \
    "Web" "https://${PBS_IP}:8007/" \
    "CPU / RAM" "${PBS_CORES} / $((PBS_MEMORY / 1024)) GB" \
    "Disk" "${PBS_DISK} GB" \
    "Kategorie" "Basics" \
    "Datastore" "nach Installation separat konfigurieren"

(( INSTALL_PULSE )) && ui_card \
    "Pulse" \
    "CT-ID" "$PULSE_ID" \
    "Web" "https://${PULSE_IP}/" \
    "Admin" "$PULSE_ADMIN_USER" \
    "CPU / RAM" "${PULSE_CORES} / $((PULSE_MEMORY / 1024)) GB" \
    "Disk" "${PULSE_DISK} GB" \
    "PVE Setup" "automatisch · API-only · Backup-Sichtbarkeit" \
    "PBS Setup" "$([[ "$INSTALL_PBS" -eq 1 ]] && echo automatisch || echo nicht ausgewählt)" \
    "Kategorie" "Extras"

(( INSTALL_PVEUPS )) && ui_card \
    "PVE-UPS" \
    "CT-ID" "$PVEUPS_ID" \
    "Web" "https://${PVEUPS_IP}/" \
    "CPU / RAM" "${PVEUPS_CORES} / ${PVEUPS_MEMORY} MiB" \
    "Disk" "${PVEUPS_DISK} GB" \
    "Kategorie" "Extras" \
    "Setup" "NAS-NUT + Proxmox API-Token"

echo "${BOLD}${GREEN}┌─ BEREIT ZUR INSTALLATION${RESET}"
echo "│  ${GREEN}✓${RESET} Konfiguration vollständig"
echo "│  ${BLUE}●${RESET} ENTER bzw. J startet die Installation"
echo "│  ${YELLOW}!${RESET} N bricht ohne Änderungen an den noch nicht installierten Komponenten ab"
echo "${GREEN}${BOLD}└─────────────────────────────────────────────────────────────────────${RESET}"
echo

yn "Installation jetzt starten? [J/n]" "J" || exit 0

if [[ -n "$IPV6_NEW_PREFIX" ]]; then
    /usr/local/sbin/proxmox-managed-updates --ipv6-save         "$IPV6_NEW_PREFIX" "$BRIDGE" "$IPV6_NEW_HOST_ID" ||
        die "IPv6-Konfiguration konnte nicht gespeichert werden."
fi

