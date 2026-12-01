# =============================================================================
# SETUP-PROFILE V64 · PERSISTENT / LOKAL / WEB
# =============================================================================

SETUP_PROFILE_ROOT="/home/Data/proxmox-installer"
SETUP_PROFILE_HISTORY_DIR="${SETUP_PROFILE_ROOT}/profiles"
SETUP_PROFILE_IMPORT_DIR="${SETUP_PROFILE_ROOT}/imported"
SETUP_PROFILE_LAST_SETUP="${SETUP_PROFILE_ROOT}/last-setup.json"
SETUP_PROFILE_LAST_SUCCESS="${SETUP_PROFILE_ROOT}/last-success.json"
SETUP_PROFILE_CAPTURE_FILE="/tmp/proxmox-installer-answers.$$"
SETUP_PROFILE_ACTIVE=""
SETUP_PROFILE_SELECTION_READY=0

declare -A SETUP_PROFILE_VALUES=()

: > "$SETUP_PROFILE_CAPTURE_FILE"
chmod 600 "$SETUP_PROFILE_CAPTURE_FILE"

setup_profile_prepare_dirs_v64() {
    mkdir -p \
        "$SETUP_PROFILE_ROOT" \
        "$SETUP_PROFILE_HISTORY_DIR" \
        "$SETUP_PROFILE_IMPORT_DIR"

    chmod 700 \
        "$SETUP_PROFILE_ROOT" \
        "$SETUP_PROFILE_HISTORY_DIR" \
        "$SETUP_PROFILE_IMPORT_DIR"
}

setup_profile_prompt_is_secret_v64() {
    local prompt="${1,,}"

    case "$prompt" in
        *passwort*|*password*|*kennwort*|*token*|*secret*|*sicherheitscode*|*steuer-code*|*webhook*|*api-key*|*apikey*|*private*key*|*credential*|*auth*)
            return 0
            ;;
    esac

    return 1
}

setup_profile_capture_value_v64() {
    local prompt="$1"
    local value="$2"

    setup_profile_prompt_is_secret_v64 "$prompt" && return 0

    local prompt_b64=""
    local value_b64=""

    prompt_b64="$(
        printf '%s' "$prompt" |
        base64 -w0
    )"

    value_b64="$(
        printf '%s' "$value" |
        base64 -w0
    )"

    printf '%s\t%s\n' \
        "$prompt_b64" \
        "$value_b64" \
        >> "$SETUP_PROFILE_CAPTURE_FILE"
}

get_value_interactive() {
    local prompt="$1"
    local default="$2"
    local var=""
    local result=""

    # Ein geladenes Profil ändert nur den vorgeschlagenen Standard.
    if [[ -n "${SETUP_PROFILE_VALUES[$prompt]+set}" ]]; then
        default="${SETUP_PROFILE_VALUES[$prompt]}"
    fi

    if (( TUI_AVAILABLE )); then
        var="$(
            tui_input                 "EINSTELLUNGEN"                 "$prompt"                 "$default"
        )" || return 1

        result="${var:-$default}"

        setup_profile_capture_value_v64             "$prompt"             "$result"

        printf '%s' "$result"
        return 0
    fi

    printf >&2 "  ${BLUE}›${RESET} %-38s ${BOLD}[%s]${RESET}: "         "$prompt" "$default"

    read -r var
    result="${var:-$default}"

    setup_profile_capture_value_v64         "$prompt"         "$result"

    printf '%s' "$result"
}

get_value() {
    local prompt="$1"
    local default="$2"

    if (( ${OPTIMAL_INSTALL:-0} )); then
        # V101: Profile und alte Antworten dürfen die feste Optimal-Konfiguration
        # nicht überschreiben. Der im Script definierte Standard wird übernommen.
        setup_profile_capture_value_v64 "$prompt" "$default"
        printf '%s' "$default"
        return 0
    fi

    get_value_interactive "$prompt" "$default"
}


guest_kind() {
    local id="$1"
    if [[ -e "/etc/pve/qemu-server/${id}.conf" ]]; then
        echo "VM"
    elif [[ -e "/etc/pve/lxc/${id}.conf" ]]; then
        echo "LXC"
    else
        echo ""
    fi
}

guest_name() {
    local id="$1"
    if [[ -e "/etc/pve/qemu-server/${id}.conf" ]]; then
        qm config "$id" 2>/dev/null | awk -F': ' '/^name:/{print $2;exit}'
    elif [[ -e "/etc/pve/lxc/${id}.conf" ]]; then
        pct config "$id" 2>/dev/null | awk -F': ' '/^hostname:/{print $2;exit}'
    fi
}

destroy_guest() {
    local id="$1"
    [[ "$id" =~ ^[0-9]+$ ]] || die "Ungültige VM/CT-ID: $id"

    if [[ -e "/etc/pve/qemu-server/${id}.conf" ]]; then
        local name
        name="$(guest_name "$id")"
        echo "Lösche VM $id${name:+ ($name)} ..."

        if qm status "$id" 2>/dev/null | grep -q "status: running"; then
            qm shutdown "$id" --timeout 30 2>/dev/null || true
            sleep 2
            qm status "$id" 2>/dev/null | grep -q "status: running" && \
                qm stop "$id" --skiplock 1 2>/dev/null || true
        fi

        qm destroy "$id" --purge 1 --destroy-unreferenced-disks 1 2>/dev/null || \
            qm destroy "$id" --purge 1

        ok "VM $id vollständig gelöscht."
        return
    fi

    if [[ -e "/etc/pve/lxc/${id}.conf" ]]; then
        local name
        name="$(guest_name "$id")"
        echo "Lösche LXC $id${name:+ ($name)} ..."

        if pct status "$id" 2>/dev/null | grep -q "status: running"; then
            pct shutdown "$id" --timeout 30 2>/dev/null || true
            sleep 2
            pct status "$id" 2>/dev/null | grep -q "status: running" && \
                pct stop "$id" --skiplock 1 2>/dev/null || pct stop "$id" 2>/dev/null || true
        fi

        pct destroy "$id" --purge 1 2>/dev/null || pct destroy "$id"
        ok "LXC $id vollständig gelöscht."
        return
    fi

    warn "VM/CT-ID $id existiert nicht mehr."
}

show_guests() {
    echo
    echo "------------------------------ VMs ------------------------------"
    qm list 2>/dev/null || true
    echo
    echo "------------------------------ LXC ------------------------------"
    pct list 2>/dev/null || true
    echo
}

manage_guests() {
    while true; do
        header "VM / LXC VERWALTEN"
        show_guests

        echo "Gib eine VM-/CT-ID ein, die vollständig gelöscht werden soll."
        echo "Mit ENTER kommst du zurück zum Installationsmenü."
        echo

        local id
        read -rp "VM/CT-ID: " id
        [[ -n "$id" ]] || return 0
        [[ "$id" =~ ^[0-9]+$ ]] || {
            warn "Bitte nur eine numerische VM-/CT-ID eingeben."
            continue
        }

        if free_id_check "$id"; then
            warn "ID $id ist nicht belegt."
            continue
        fi

        local kind name confirm
        kind="$(guest_kind "$id")"
        name="$(guest_name "$id")"

        echo
        echo "${RED}ACHTUNG:${RESET} $kind $id${name:+ ($name)} inklusive virtueller Datenträger wird gelöscht."
        read -rp "Zur Bestätigung exakt die ID '$id' eingeben: " confirm

        if [[ "$confirm" == "$id" ]]; then
            destroy_guest "$id"
        else
            warn "Nicht gelöscht."
        fi
    done
}

delete_all_lxc_and_managed_ha() {
    header "KOMPLETTER NEUAUFBAU"

    echo "${RED}${BOLD}ACHTUNG: DIESER MODUS IST DESTRUKTIV.${RESET}"
    echo
    echo "Folgendes wird gelöscht:"
    echo "  - ALLE LXC-Container auf diesem Proxmox-Host"
    echo "  - vorhandene VMs mit dem Namen 'homeassistant'"
    echo "  - das bestehende PVE-Dashboard inklusive Messhistorie und Steuer-Code"
    echo
    echo "Andere VMs mit anderen Namen bleiben bestehen."
    echo

    show_guests

    local confirm
    read -rp "Zur Bestätigung exakt 'NEU' eingeben: " confirm
    [[ "$confirm" == "NEU" ]] || {
        warn "Kompletter Neuaufbau abgebrochen."
        return 1
    }

    local ids=()
    mapfile -t ids < <(pct list 2>/dev/null | awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}')

    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    local vmids=()
    mapfile -t vmids < <(
        qm list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ && $2=="homeassistant" {print $1}'
    )

    for id in "${vmids[@]}"; do
        destroy_guest "$id"
    done

    # Dashboard-Daten erst beim Installationsschritt entfernen, damit
    # eventuell nötige Dienste kontrolliert gestoppt werden können.
    RESET_DASHBOARD_DATA=1

    ok "Bereinigung abgeschlossen. Danach wird alles frisch installiert."
    return 0
}


delete_all_lxc_and_managed_ha_no_confirm() {
    header "KOMPLETTER NEUAUFBAU - OHNE LÖSCHBESTÄTIGUNG"

    echo "${RED}${BOLD}ACHTUNG: SOFORTIGER DESTRUKTIVER MODUS.${RESET}"
    echo
    echo "Es wird KEINE Löschbestätigung abgefragt."
    echo
    echo "Folgendes wird automatisch gelöscht:"
    echo "  - ALLE LXC-Container auf diesem Proxmox-Host"
    echo "  - vorhandene VMs mit dem Namen 'homeassistant'"
    echo "  - das bestehende PVE-Dashboard inklusive Messhistorie und Steuer-Code"
    echo
    echo "Andere VMs mit anderen Namen bleiben bestehen."
    echo
    echo "NICHT gelöscht werden:"
    echo "  - /home/img"
    echo "  - /home/Data"
    echo "  - /root/passwort (V107) + alte /root/pw-*.txt"
    echo
    echo "Abbruch ist jetzt nur noch mit STRG+C möglich."
    echo

    for seconds in 5 4 3 2 1; do
        printf "\rStart der Löschung in %s Sekunden ... " "$seconds"
        sleep 1
    done

    printf "\rStarte Löschung jetzt.                  \n"
    echo

    show_guests

    local ids=()
    local id

    mapfile -t ids < <(
        pct list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}'
    )

    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    local vmids=()

    mapfile -t vmids < <(
        qm list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ && $2=="homeassistant" {print $1}'
    )

    for id in "${vmids[@]}"; do
        destroy_guest "$id"
    done

    # Dashboard-Daten werden im anschließenden Installationsschritt sauber
    # entfernt, nachdem die zugehörigen Dienste kontrolliert gestoppt wurden.
    RESET_DASHBOARD_DATA=1

    ok "Bereinigung ohne Rückfrage abgeschlossen."
    return 0
}


