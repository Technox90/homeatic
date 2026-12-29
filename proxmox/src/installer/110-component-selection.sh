# -----------------------------------------------------------------------------
# Erweiterte Komponentenauswahl
# -----------------------------------------------------------------------------

# =============================================================================
# BETRIEBSSYSTEME V61
# =============================================================================

OS_DISTRO=""
OS_MODE=""
OS_LABEL=""
OS_ID=""
OS_NAME=""
OS_CORES=""
OS_MEMORY=""
OS_DISK=""
OS_CIDR=""
OS_IP=""
OS_USER=""
OS_PASS=""
OS_ISO_FILE=""
OS_ISO_VOLUME=""
OS_WINDOWS_VIRTIO_VOLUME=""

select_operating_system() {
    local selected=""
    local mode_answer=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "BETRIEBSSYSTEM" \
                --ok-button "Weiter" \
                --cancel-button "Abbrechen" \
                --menu "Welches Betriebssystem möchtest du installieren?" \
                20 88 8 \
                "win11"  "Windows 11 · UEFI + Secure Boot + TPM 2.0" \
                "win10"  "Windows 10 · Legacy / Testsystem" \
                "debian" "Debian 13 · Cloud-Image" \
                "ubuntu" "Ubuntu 24.04 LTS · Cloud-Image" \
                "mint"   "Linux Mint · ISO-Installation" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        header "BETRIEBSSYSTEM"
        echo "1) Windows 11"
        echo "2) Windows 10"
        echo "3) Debian 13"
        echo "4) Ubuntu 24.04 LTS"
        echo "5) Linux Mint"
        echo
        read -rp "Auswahl: " selected

        case "$selected" in
            1) selected="win11" ;;
            2) selected="win10" ;;
            3) selected="debian" ;;
            4) selected="ubuntu" ;;
            5) selected="mint" ;;
            *) return 1 ;;
        esac
    fi

    OS_DISTRO="$selected"

    case "$OS_DISTRO" in
        win11)
            OS_MODE="desktop"
            OS_LABEL="Windows 11"
            ;;
        win10)
            OS_MODE="desktop"
            OS_LABEL="Windows 10"

            if (( TUI_AVAILABLE )); then
                tui_msgbox \
                    "WINDOWS 10" \
                    "Windows 10 ist in V61 bewusst nur als Legacy-/Testprofil enthalten.

Für neue produktive Windows-VMs ist Windows 11 die empfohlene Auswahl."
            else
                warn "Windows 10 ist nur als Legacy-/Testprofil vorgesehen."
            fi
            ;;
        debian|ubuntu|mint)
            if (( TUI_AVAILABLE )); then
                OS_MODE="$(
                    whiptail \
                        --backtitle "$TUI_BACKTITLE" \
                        --title "LINUX PROFIL" \
                        --ok-button "Weiter" \
                        --cancel-button "Abbrechen" \
                        --menu "Wie soll Linux eingerichtet werden?" \
                        16 84 4 \
                        "desktop"  "Mit Grafik / Desktop" \
                        "headless" "Ohne Grafik / Server / Konsole" \
                        3>&1 1>&2 2>&3
                )" || return 1
            else
                read -rp "Mit Grafik? [J/n]: " mode_answer
                if [[ "${mode_answer:-J}" =~ ^[Nn]$ ]]; then
                    OS_MODE="headless"
                else
                    OS_MODE="desktop"
                fi
            fi

            case "$OS_DISTRO" in
                debian) OS_LABEL="Debian 13" ;;
                ubuntu) OS_LABEL="Ubuntu 24.04 LTS" ;;
                mint)
                    OS_LABEL="Linux Mint"

                    if [[ "$OS_MODE" == "headless" ]]; then
                        if (( TUI_AVAILABLE )); then
                            tui_msgbox \
                                "LINUX MINT · KONSOLENPROFIL" \
                                "Linux Mint ist eine Desktop-Distribution und besitzt kein offizielles Server-/Cloud-Image.

V61 kann dafür eine kleinere ISO-basierte VM anlegen. Die Installation selbst bleibt Mint-typisch grafisch; anschließend kann auf das Konsolen-Ziel umgestellt werden.

Für einen echten Headless-Server sind Debian oder Ubuntu technisch sinnvoller."
                        else
                            warn "Mint hat kein offizielles Headless-/Server-Image; für Server besser Debian/Ubuntu."
                        fi
                    fi
                    ;;
            esac
            ;;
        *)
            return 1
            ;;
    esac

    INSTALL_OS=1
    return 0
}

select_optional_operating_system_v62() {
    local answer=1

    if (( TUI_AVAILABLE )); then
        if whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "BETRIEBSSYSTEM-VM" \
            --yes-button "Ja" \
            --no-button "Nein" \
            --yesno "Soll in diesem Installationslauf zusätzlich eine Windows- oder Linux-VM eingerichtet werden?

Die Betriebssystem-VM ist optional und gehört nicht zwingend zum Proxmox-Basis-Stack.

Wenn du Ja wählst, folgt direkt die Auswahl Windows 11 / Windows 10 / Debian / Ubuntu / Linux Mint." \
            18 86; then
            answer=0
        else
            answer=$?
        fi
    else
        if yn "Zusätzlich eine Betriebssystem-VM installieren? [j/N]" "N"; then
            answer=0
        else
            answer=1
        fi
    fi

    if (( answer == 0 )); then
        select_operating_system || {
            INSTALL_OS=0
            warn "Betriebssystem-Auswahl abgebrochen; der übrige Installationslauf wird fortgesetzt."
        }
    else
        INSTALL_OS=0
    fi
}

# -----------------------------------------------------------------------------
# V94 · Zusatzanwendungen für "KOMPLETT NEU"
# -----------------------------------------------------------------------------

reset_addon_flags_v94() {
    INSTALL_UPTIME=0
    INSTALL_VAULTWARDEN=0
    INSTALL_CADDY=0
    INSTALL_STIRLING=0
    INSTALL_NTFY=0
    INSTALL_FORGEJO=0
    INSTALL_SYNCTHING=0
    INSTALL_SPEEDTEST=0
    INSTALL_SCRUTINY=0
    INSTALL_MEALIE=0
    INSTALL_KITCHENOWL=0
}

reset_community_flags_v94() {
    INSTALL_PBS=0
    INSTALL_PULSE=0
    INSTALL_PVEUPS=0
    INSTALL_SEMAPHORE=0
    INSTALL_POCKETID=0
    INSTALL_PROMETHEUS=0
    INSTALL_PVE_EXPORTER=0
    INSTALL_GRAFANA=0
    INSTALL_CROWDSEC=0
    INSTALL_PANGOLIN=0
    INSTALL_NEWT=0
    INSTALL_GATUS=0
    INSTALL_HOMEPAGE=0
    INSTALL_NPM=0
    INSTALL_EMQX=0
}

select_addon_components_v94() {
    reset_addon_flags_v94

    local selected=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "ZUSATZANWENDUNGEN" \
                --ok-button "Übernehmen" \
                --cancel-button "Keine Zusätze" \
                --separate-output \
                --checklist "Gewünschte Zusatzanwendungen auswählen" \
                27 94 14 \
                "1"  "Uptime Kuma" OFF \
                "2"  "Vaultwarden" OFF \
                "3"  "Caddy Reverse Proxy" OFF \
                "4"  "Stirling PDF" OFF \
                "5"  "ntfy" OFF \
                "6"  "Forgejo" OFF \
                "7"  "Syncthing" OFF \
                "8"  "Speedtest Tracker" OFF \
                "9"  "Scrutiny" OFF \
                "10" "Mealie" OFF \
                "11" "KitchenOwl" OFF \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        header "ZUSATZANWENDUNGEN"
        echo " 1) Uptime Kuma"
        echo " 2) Vaultwarden"
        echo " 3) Caddy Reverse Proxy"
        echo " 4) Stirling PDF"
        echo " 5) ntfy"
        echo " 6) Forgejo"
        echo " 7) Syncthing"
        echo " 8) Speedtest Tracker"
        echo " 9) Scrutiny"
        echo "10) Mealie"
        echo "11) KitchenOwl"
        echo
        read -rp "Zusatzanwendungen auswählen (z.B. 1,4,10; ENTER = keine): " selected
        [[ -n "$selected" ]] || return 1
        selected="$(tr ', ' '\n\n' <<<"$selected" | sed '/^$/d')"
    fi

    local choice=""
    while IFS= read -r choice; do
        [[ -n "$choice" ]] || continue
        case "$choice" in
            1)  INSTALL_UPTIME=1 ;;
            2)  INSTALL_VAULTWARDEN=1 ;;
            3)  INSTALL_CADDY=1 ;;
            4)  INSTALL_STIRLING=1 ;;
            5)  INSTALL_NTFY=1 ;;
            6)  INSTALL_FORGEJO=1 ;;
            7)  INSTALL_SYNCTHING=1 ;;
            8)  INSTALL_SPEEDTEST=1 ;;
            9)  INSTALL_SCRUTINY=1 ;;
            10) INSTALL_MEALIE=1 ;;
            11) INSTALL_KITCHENOWL=1 ;;
            *)
                warn "Ungültige Zusatzanwendungs-Auswahl: $choice"
                ;;
        esac
    done <<<"$selected"

    (( INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY ||
       INSTALL_STIRLING || INSTALL_NTFY || INSTALL_FORGEJO ||
       INSTALL_SYNCTHING || INSTALL_SPEEDTEST || INSTALL_SCRUTINY ||
       INSTALL_MEALIE || INSTALL_KITCHENOWL )) || return 1

    return 0
}

select_optional_complete_new_components_v94() {
    # Die Basis-Komponenten sind beim kompletten Neuaufbau bereits gesetzt.
    # Hier werden nur optionale Zusatzanwendungen und Community-Scripts ergänzt.
    reset_addon_flags_v94
    reset_community_flags_v94

    if (( TUI_AVAILABLE )); then
        if whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "KOMPLETT NEU · ZUSATZANWENDUNGEN" \
            --yes-button "Ja, auswählen" \
            --no-button "Nein" \
            --yesno "Sollen beim kompletten Neuaufbau auch Zusatzanwendungen installiert werden?\n\nDanach kannst du Uptime Kuma, Vaultwarden, Caddy, Stirling PDF, ntfy, Forgejo, Syncthing, Speedtest Tracker, Scrutiny und Mealie einzeln auswählen." \
            18 90; then
            select_addon_components_v94 || {
                reset_addon_flags_v94
                warn "Keine Zusatzanwendung ausgewählt. Der Basis-Stack wird trotzdem installiert."
            }
        fi
    else
        if yn "Beim kompletten Neuaufbau auch Zusatzanwendungen installieren? [j/N]" "N"; then
            select_addon_components_v94 || {
                reset_addon_flags_v94
                warn "Keine Zusatzanwendung ausgewählt."
            }
        fi
    fi

    if (( TUI_AVAILABLE )); then
        if whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "KOMPLETT NEU · COMMUNITY-/CUSTOM-SCRIPTS" \
            --yes-button "Ja, auswählen" \
            --no-button "Nein" \
            --yesno "Sollen beim kompletten Neuaufbau auch weitere Community-/Custom-Scripts installiert werden?\n\nPVE-UPS wird bei KOMPLETT NEU immer installiert. Hier wählst du zusätzlich PBS, Pulse, Semaphore, Pocket ID, Prometheus, PVE Exporter, Grafana, CrowdSec, Pangolin, Newt, Gatus, Homepage, Nginx Proxy Manager und EMQX aus." \
            21 92; then
            select_community_extensions || {
                reset_community_flags_v94
                warn "Keine Community-/Custom-Script-Erweiterung ausgewählt."
            }
        fi
    else
        if yn "Beim kompletten Neuaufbau weitere Community-/Custom-Scripts installieren? PVE-UPS ist immer dabei. [j/N]" "N"; then
            select_community_extensions || {
                reset_community_flags_v94
                warn "Keine zusätzliche Community-/Custom-Script-Erweiterung ausgewählt."
            }
        fi
    fi

    # V95: PVE-UPS gehört beim kompletten Neuaufbau fest zum Basis-Stack.
    # Eine vorherige Community-Auswahl darf diese Pflichtkomponente nicht
    # deaktivieren. Falls das Upstream-Script tatsächlich nicht erreichbar
    # ist, bricht die PVE-UPS-Verfügbarkeitsprüfung kontrolliert ab/überspringt
    # nur diese Komponente mit deutlicher Warnung.
    INSTALL_PVEUPS=1
}

reset_install_flags() {
    INSTALL_DASHBOARD=0
    INSTALL_HA=0
    INSTALL_PAPERLESS=0
    INSTALL_PIHOLE=0
    INSTALL_NETALERTX=0
    INSTALL_OS=0

    INSTALL_UPTIME=0
    INSTALL_VAULTWARDEN=0
    INSTALL_CADDY=0
    INSTALL_STIRLING=0
    INSTALL_NTFY=0
    INSTALL_FORGEJO=0
    INSTALL_SYNCTHING=0
    INSTALL_SPEEDTEST=0
    INSTALL_SCRUTINY=0
    INSTALL_MEALIE=0
    INSTALL_KITCHENOWL=0

    # Community-Scripts Erweiterungen
    INSTALL_PBS=0
    INSTALL_PULSE=0
    INSTALL_PVEUPS=0
    INSTALL_SEMAPHORE=0
    INSTALL_POCKETID=0
    INSTALL_PROMETHEUS=0
    INSTALL_PVE_EXPORTER=0
    INSTALL_GRAFANA=0
    INSTALL_CROWDSEC=0
    INSTALL_PANGOLIN=0
    INSTALL_NEWT=0
    INSTALL_GATUS=0
    INSTALL_HOMEPAGE=0
    INSTALL_NPM=0
    INSTALL_EMQX=0
}


# -----------------------------------------------------------------------------
# V106 · Kompakte Kategorien / empfohlene Pakete
# -----------------------------------------------------------------------------

select_apps_compact_v106() {
    local selected="" choice=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "APPS & DIENSTE AUSWÄHLEN" \
                --ok-button "Weiter" \
                --cancel-button "Zurück" \
                --separate-output \
                --checklist "Leertaste = auswählen/abwählen" \
                25 88 12 \
                "1"  "Uptime Kuma" ON \
                "2"  "Vaultwarden" OFF \
                "3"  "Caddy Reverse Proxy" ON \
                "4"  "Stirling PDF" ON \
                "5"  "ntfy" OFF \
                "6"  "Forgejo" OFF \
                "7"  "Syncthing" OFF \
                "8"  "Speedtest Tracker" ON \
                "9"  "Scrutiny" ON \
                "10" "Mealie" OFF \
                "11" "KitchenOwl" OFF \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        header "APPS & DIENSTE AUSWÄHLEN"
        echo "1 Uptime · 2 Vaultwarden · 3 Caddy · 4 Stirling · 5 ntfy"
        echo "6 Forgejo · 7 Syncthing · 8 Speedtest · 9 Scrutiny · 10 Mealie · 11 KitchenOwl"
        read -rp "Auswahl kommasepariert [1,3,4,8,9]: " selected
        selected="${selected:-1,3,4,8,9}"
        selected="$(printf '%s' "$selected" | tr ',' '\n')"
    fi

    while IFS= read -r choice; do
        choice="${choice//[[:space:]]/}"
        [[ -n "$choice" ]] || continue
        case "$choice" in
            1)  INSTALL_UPTIME=1 ;;
            2)  INSTALL_VAULTWARDEN=1 ;;
            3)  INSTALL_CADDY=1 ;;
            4)  INSTALL_STIRLING=1 ;;
            5)  INSTALL_NTFY=1 ;;
            6)  INSTALL_FORGEJO=1 ;;
            7)  INSTALL_SYNCTHING=1 ;;
            8)  INSTALL_SPEEDTEST=1 ;;
            9)  INSTALL_SCRUTINY=1 ;;
            10) INSTALL_MEALIE=1 ;;
            11) INSTALL_KITCHENOWL=1 ;;
            *) warn "Unbekannte App-Auswahl ignoriert: $choice" ;;
        esac
    done <<<"$selected"

    (( INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY || INSTALL_STIRLING ||
       INSTALL_NTFY || INSTALL_FORGEJO || INSTALL_SYNCTHING || INSTALL_SPEEDTEST ||
       INSTALL_SCRUTINY || INSTALL_MEALIE || INSTALL_KITCHENOWL )) || return 1

    return 0
}

select_monitoring_compact_v106() {
    local selected="" choice=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "MONITORING & INFRASTRUKTUR" \
                --ok-button "Weiter" \
                --cancel-button "Zurück" \
                --separate-output \
                --checklist "Leertaste = auswählen/abwählen" \
                26 94 12 \
                "1"  "Proxmox Backup Server" OFF \
                "2"  "Pulse" ON \
                "3"  "PVE-UPS" ON \
                "4"  "Prometheus" ON \
                "5"  "Prometheus PVE Exporter" ON \
                "6"  "Grafana" ON \
                "7"  "Gatus" OFF \
                "8"  "Homepage" OFF \
                "9"  "Nginx Proxy Manager" OFF \
                "10" "EMQX MQTT Broker" ON \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        header "MONITORING & INFRASTRUKTUR"
        echo "1 PBS · 2 Pulse · 3 PVE-UPS · 4 Prometheus · 5 PVE Exporter"
        echo "6 Grafana · 7 Gatus · 8 Homepage · 9 NPM · 10 EMQX"
        read -rp "Auswahl kommasepariert [2,3,4,5,6,10]: " selected
        selected="${selected:-2,3,4,5,6,10}"
        selected="$(printf '%s' "$selected" | tr ',' '\n')"
    fi

    while IFS= read -r choice; do
        choice="${choice//[[:space:]]/}"
        [[ -n "$choice" ]] || continue
        case "$choice" in
            1)  INSTALL_PBS=1 ;;
            2)  INSTALL_PULSE=1 ;;
            3)  INSTALL_PVEUPS=1 ;;
            4)  INSTALL_PROMETHEUS=1 ;;
            5)  INSTALL_PVE_EXPORTER=1 ;;
            6)  INSTALL_GRAFANA=1 ;;
            7)  INSTALL_GATUS=1 ;;
            8)  INSTALL_HOMEPAGE=1 ;;
            9)  INSTALL_NPM=1 ;;
            10) INSTALL_EMQX=1 ;;
            *) warn "Unbekannte Monitoring-Auswahl ignoriert: $choice" ;;
        esac
    done <<<"$selected"

    (( INSTALL_PBS || INSTALL_PULSE || INSTALL_PVEUPS || INSTALL_PROMETHEUS ||
       INSTALL_PVE_EXPORTER || INSTALL_GRAFANA || INSTALL_GATUS || INSTALL_HOMEPAGE ||
       INSTALL_NPM || INSTALL_EMQX )) || return 1

    return 0
}

select_automation_security_compact_v106() {
    local selected="" choice=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "AUTOMATION & SECURITY" \
                --ok-button "Weiter" \
                --cancel-button "Zurück" \
                --separate-output \
                --checklist "Leertaste = auswählen/abwählen" \
                20 90 8 \
                "1" "Semaphore" ON \
                "2" "Pocket ID" OFF \
                "3" "CrowdSec Add-on" OFF \
                "4" "Pangolin" OFF \
                "5" "Newt" OFF \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        header "AUTOMATION & SECURITY"
        echo "1 Semaphore · 2 Pocket ID · 3 CrowdSec · 4 Pangolin · 5 Newt"
        read -rp "Auswahl kommasepariert [1]: " selected
        selected="${selected:-1}"
        selected="$(printf '%s' "$selected" | tr ',' '\n')"
    fi

    while IFS= read -r choice; do
        choice="${choice//[[:space:]]/}"
        [[ -n "$choice" ]] || continue
        case "$choice" in
            1) INSTALL_SEMAPHORE=1 ;;
            2) INSTALL_POCKETID=1 ;;
            3) INSTALL_CROWDSEC=1 ;;
            4) INSTALL_PANGOLIN=1 ;;
            5) INSTALL_NEWT=1 ;;
            *) warn "Unbekannte Automation-/Security-Auswahl ignoriert: $choice" ;;
        esac
    done <<<"$selected"

    (( INSTALL_SEMAPHORE || INSTALL_POCKETID || INSTALL_CROWDSEC || INSTALL_PANGOLIN || INSTALL_NEWT )) || return 1
    return 0
}

setup_profile_validate_v64() {
    local file="$1"

    python3 - "$file" <<'PY'
#@embed installer/payloads/110-setup-profile-validate.py
PY
}

setup_profile_description_v64() {
    local file="$1"

    python3 - "$file" <<'PY'
#@embed installer/payloads/110-setup-profile-description.py
PY
}

setup_profile_import_file_v64() {
    local source="$1"
    local origin_label="$2"

    setup_profile_prepare_dirs_v64

    [[ -f "$source" ]] || {
        warn "Setup-Profil-Datei fehlt: $source"
        return 1
    }

    local bytes="0"
    bytes="$(
        stat -c '%s' "$source" 2>/dev/null || echo 0
    )"

    [[ "$bytes" =~ ^[0-9]+$ ]] || bytes=0

    if (( bytes <= 0 || bytes > 1048576 )); then
        warn "Setup-Profil muss zwischen 1 Byte und 1 MiB groß sein."
        return 1
    fi

    setup_profile_validate_v64 \
        "$source" \
        >/dev/null || return 1

    local stamp=""
    local target=""

    stamp="$(date +%Y-%m-%d_%H-%M-%S)"
    target="${SETUP_PROFILE_IMPORT_DIR}/${stamp}-${origin_label}.json"

    cp -- "$source" "$target"
    chmod 600 "$target"

    printf '%s\n' "$target"
}

setup_profile_download_web_v64() {
    local url="$1"

    case "$url" in
        http://*|https://*)
            ;;
        *)
            warn "Nur HTTP- oder HTTPS-Adressen sind erlaubt."
            return 1
            ;;
    esac

    local tmp=""
    tmp="$(mktemp /tmp/proxmox-setup-profile-web.XXXXXX.json)"

    if ! curl \
        -fL \
        --proto '=http,https' \
        --proto-redir '=http,https' \
        --connect-timeout 10 \
        --max-time 45 \
        --max-filesize 1048576 \
        -A "Proxmox-Modular-Installer-V64" \
        "$url" \
        -o "$tmp"
    then
        rm -f "$tmp"
        warn "Setup-Profil konnte nicht aus dem Web geladen werden."
        return 1
    fi

    local imported=""

    imported="$(
        setup_profile_import_file_v64 \
            "$tmp" \
            "web"
    )" || {
        rm -f "$tmp"
        return 1
    }

    rm -f "$tmp"

    printf '%s\n' "$imported"
}

setup_profile_apply_selection_v64() {
    local file="$1"

    reset_install_flags

    while IFS=$'\t' read -r key value; do
        case "$key" in
            INSTALL_DASHBOARD) INSTALL_DASHBOARD="$value" ;;
            INSTALL_HA) INSTALL_HA="$value" ;;
            INSTALL_PAPERLESS) INSTALL_PAPERLESS="$value" ;;
            INSTALL_PIHOLE) INSTALL_PIHOLE="$value" ;;
            INSTALL_NETALERTX) INSTALL_NETALERTX="$value" ;;
            INSTALL_OS) INSTALL_OS="$value" ;;
            INSTALL_UPTIME) INSTALL_UPTIME="$value" ;;
            INSTALL_VAULTWARDEN) INSTALL_VAULTWARDEN="$value" ;;
            INSTALL_CADDY) INSTALL_CADDY="$value" ;;
            INSTALL_STIRLING) INSTALL_STIRLING="$value" ;;
            INSTALL_NTFY) INSTALL_NTFY="$value" ;;
            INSTALL_FORGEJO) INSTALL_FORGEJO="$value" ;;
            INSTALL_SYNCTHING) INSTALL_SYNCTHING="$value" ;;
            INSTALL_SPEEDTEST) INSTALL_SPEEDTEST="$value" ;;
            INSTALL_SCRUTINY) INSTALL_SCRUTINY="$value" ;;
            INSTALL_MEALIE) INSTALL_MEALIE="$value" ;;
            INSTALL_KITCHENOWL) INSTALL_KITCHENOWL="$value" ;;
            INSTALL_PBS) INSTALL_PBS="$value" ;;
            INSTALL_PULSE) INSTALL_PULSE="$value" ;;
            INSTALL_PVEUPS) INSTALL_PVEUPS="$value" ;;
            INSTALL_SEMAPHORE) INSTALL_SEMAPHORE="$value" ;;
            INSTALL_POCKETID) INSTALL_POCKETID="$value" ;;
            INSTALL_PROMETHEUS) INSTALL_PROMETHEUS="$value" ;;
            INSTALL_PVE_EXPORTER) INSTALL_PVE_EXPORTER="$value" ;;
            INSTALL_GRAFANA) INSTALL_GRAFANA="$value" ;;
            INSTALL_CROWDSEC) INSTALL_CROWDSEC="$value" ;;
            INSTALL_PANGOLIN) INSTALL_PANGOLIN="$value" ;;
            INSTALL_NEWT) INSTALL_NEWT="$value" ;;
            INSTALL_GATUS) INSTALL_GATUS="$value" ;;
            INSTALL_HOMEPAGE) INSTALL_HOMEPAGE="$value" ;;
            INSTALL_NPM) INSTALL_NPM="$value" ;;
            INSTALL_EMQX) INSTALL_EMQX="$value" ;;
            OS_DISTRO)
                case "$value" in
                    win11|win10|debian|ubuntu|mint)
                        OS_DISTRO="$value"
                        ;;
                esac
                ;;
            OS_MODE)
                case "$value" in
                    desktop|headless)
                        OS_MODE="$value"
                        ;;
                esac
                ;;
        esac
    done < <(
        python3 - "$file" <<'PY'
#@embed installer/payloads/110-setup-profile-apply-selection.py
PY
    )

    if (( INSTALL_OS )); then
        case "$OS_DISTRO" in
            win11)
                OS_MODE="desktop"
                OS_LABEL="Windows 11"
                ;;
            win10)
                OS_MODE="desktop"
                OS_LABEL="Windows 10"
                ;;
            debian)
                OS_LABEL="Debian 13"
                ;;
            ubuntu)
                OS_LABEL="Ubuntu 24.04 LTS"
                ;;
            mint)
                OS_LABEL="Linux Mint"
                ;;
            *)
                warn "Profil enthält keine gültige Betriebssystemauswahl; OS-VM wird deaktiviert."
                INSTALL_OS=0
                ;;
        esac
    fi
}

setup_profile_load_answers_v64() {
    local file="$1"

    SETUP_PROFILE_VALUES=()

    while IFS=$'\t' read -r key_b64 value_b64; do
        local key=""
        local value=""

        key="$(
            printf '%s' "$key_b64" |
            base64 -d 2>/dev/null || true
        )"

        value="$(
            printf '%s' "$value_b64" |
            base64 -d 2>/dev/null || true
        )"

        [[ -n "$key" ]] || continue

        # Sicherheitsfilter auch beim Import.
        setup_profile_prompt_is_secret_v64 "$key" && continue

        SETUP_PROFILE_VALUES["$key"]="$value"
    done < <(
        python3 - "$file" <<'PY'
import base64
import json
import sys
from pathlib import Path

data = json.loads(
    Path(sys.argv[1]).read_text(
        encoding="utf-8"
    )
)

answers = data.get(
    "answers"
) or {}

for key, value in answers.items():
    def enc(item):
        return base64.b64encode(
            str(item).encode("utf-8")
        ).decode("ascii")

    print(
        enc(key),
        enc(value),
        sep="\t",
    )
PY
    )

    SETUP_PROFILE_ACTIVE="$file"
}

setup_profile_load_mode_v64() {
    local file="$1"
    local mode=""

    setup_profile_validate_v64 \
        "$file" \
        >/dev/null || return 1

    if (( TUI_AVAILABLE )); then
        if whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "SETUP-PROFIL VERWENDEN" \
            --yes-button "Werte + Auswahl" \
            --no-button "Nur Werte" \
            --yesno "Profil:
$(basename "$file")

$(setup_profile_description_v64 "$file")

Werte + Auswahl:
Die damalige Komponentenauswahl wird ebenfalls übernommen.

Nur Werte:
IDs, IPs, CPU/RAM/Disk usw. werden als alte Vorgaben geladen. Danach wählst du im Hauptmenü selbst, was installiert werden soll.

Passwörter, Tokens und Sicherheitscodes werden nie aus Setup-Profilen geladen." \
            23 94
        then
            mode="selection"
        else
            mode="values"
        fi
    else
        echo
        setup_profile_description_v64 "$file"
        echo
        if yn "Komponentenauswahl ebenfalls übernehmen? [J/n]" "J"; then
            mode="selection"
        else
            mode="values"
        fi
    fi

    setup_profile_load_answers_v64 \
        "$file" || return 1

    if [[ "$mode" == "selection" ]]; then
        setup_profile_apply_selection_v64 \
            "$file"

        SETUP_PROFILE_SELECTION_READY=1

        tui_msgbox \
            "SETUP-PROFIL GELADEN" \
            "Alte Werte und damalige Komponentenauswahl wurden geladen.

Alle normalen Eingabemasken bleiben aktiv. Die alten Werte stehen dort als Vorgabe und können vor der Installation geändert werden."

        return 0
    fi

    SETUP_PROFILE_SELECTION_READY=0

    tui_msgbox \
        "SETUP-WERTE GELADEN" \
        "Die alten Setup-Werte sind jetzt als Vorgaben aktiv.

Wähle anschließend im Hauptmenü z. B.:
- KOMPLETT NEU
- BASIS-PAKET
- ALLES INSTALLIEREN
- Betriebssysteme
- einzelne Komponenten

Die alten Werte erscheinen automatisch in den jeweiligen Eingabefeldern."

    return 0
}

setup_profile_pick_saved_v64() {
    setup_profile_prepare_dirs_v64

    local files=()
    local labels=()
    local file=""
    local chosen=""
    local i=""

    if [[ -f "$SETUP_PROFILE_LAST_SUCCESS" ]]; then
        files+=(
            "$SETUP_PROFILE_LAST_SUCCESS"
        )
        labels+=(
            "Letzte erfolgreiche Installation"
        )
    fi

    if [[ -f "$SETUP_PROFILE_LAST_SETUP" ]]; then
        files+=(
            "$SETUP_PROFILE_LAST_SETUP"
        )
        labels+=(
            "Letztes ausgefülltes Setup"
        )
    fi

    while IFS= read -r file; do
        [[ -n "$file" ]] || continue

        files+=("$file")
        labels+=(
            "$(basename "$file" .json)"
        )
    done < <(
        find "$SETUP_PROFILE_HISTORY_DIR" \
            -maxdepth 1 \
            -type f \
            -name '*.json' \
            -printf '%T@\t%p\n' 2>/dev/null |
        sort -rn |
        head -n 10 |
        cut -f2-
    )

    if (( ${#files[@]} == 0 )); then
        tui_msgbox \
            "SETUP-PROFILE" \
            "Es gibt noch kein gespeichertes Setup-Profil.

V64 speichert ab dem nächsten Installationslauf automatisch unter:

${SETUP_PROFILE_ROOT}"
        return 1
    fi

    if (( TUI_AVAILABLE )); then
        local args=()

        for (( i=0; i<${#files[@]}; i++ )); do
            args+=(
                "$((i + 1))"
                "${labels[$i]} · $(setup_profile_description_v64 "${files[$i]}")"
            )
        done

        chosen="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "GESPEICHERTES SETUP-PROFIL" \
                --ok-button "Laden" \
                --cancel-button "Abbrechen" \
                --menu "Profil auswählen:" \
                25 104 13 \
                "${args[@]}" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        echo
        for (( i=0; i<${#files[@]}; i++ )); do
            echo "  $((i + 1))) ${labels[$i]}"
        done

        read -rp "Profilnummer: " chosen
    fi

    [[ "$chosen" =~ ^[0-9]+$ ]] || return 1
    (( chosen >= 1 && chosen <= ${#files[@]} )) || return 1

    printf '%s\n' \
        "${files[chosen-1]}"
}

setup_profile_manager_v64() {
    setup_profile_prepare_dirs_v64

    local source_mode=""
    local file=""
    local path=""
    local url=""

    if (( TUI_AVAILABLE )); then
        source_mode="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "SETUP-PROFIL LADEN" \
                --ok-button "Weiter" \
                --cancel-button "Abbrechen" \
                --menu "Woher soll das Setup-Profil geladen werden?" \
                21 94 7 \
                "saved" "Gespeicherte Profile aus /home/Data" \
                "file"  "Festplatten-/Dateipfad · z. B. /mnt/usb/setup.json" \
                "web"   "Web-Adresse · HTTP oder HTTPS" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        echo
        echo "Setup-Profil laden:"
        echo "  1) Gespeichert unter /home/Data"
        echo "  2) Festplatten-/Dateipfad"
        echo "  3) Web-Adresse (HTTP/HTTPS)"
        read -rp "Auswahl: " source_mode

        case "$source_mode" in
            1) source_mode="saved" ;;
            2) source_mode="file" ;;
            3) source_mode="web" ;;
            *) return 1 ;;
        esac
    fi

    case "$source_mode" in
        saved)
            file="$(
                setup_profile_pick_saved_v64
            )" || return 1
            ;;
        file)
            if (( TUI_AVAILABLE )); then
                path="$(
                    tui_input \
                        "SETUP-PROFIL · DATEIPFAD" \
                        "Vollständigen Pfad zum JSON-Profil eingeben.

Beispiele:
/mnt/usb/proxmox-setup.json
/home/backups/setup.json
/home/Data/proxmox-installer/profiles/mein-profil.json" \
                        ""
                )" || return 1
            else
                read -rp "Vollständiger Profilpfad: " path
            fi

            [[ -n "$path" ]] || return 1

            file="$(
                setup_profile_import_file_v64 \
                    "$path" \
                    "datei"
            )" || return 1
            ;;
        web)
            if (( TUI_AVAILABLE )); then
                url="$(
                    tui_input \
                        "SETUP-PROFIL · WEB" \
                        "HTTP- oder HTTPS-Adresse des JSON-Profils eingeben.

Beispiel:
https://example.de/proxmox/setup.json

Maximal 1 MiB. Das Profil wird validiert und danach lokal unter /home/Data importiert." \
                        "https://"
                )" || return 1
            else
                read -rp "HTTP/HTTPS URL: " url
            fi

            [[ -n "$url" ]] || return 1

            file="$(
                setup_profile_download_web_v64 \
                    "$url"
            )" || return 1
            ;;
        *)
            return 1
            ;;
    esac

    setup_profile_load_mode_v64 \
        "$file"
}

setup_profile_save_v64() {
    local state="${1:-setup}"
    local target=""
    local history=""

    setup_profile_prepare_dirs_v64

    case "$state" in
        setup)
            target="$SETUP_PROFILE_LAST_SETUP"
            ;;
        success)
            target="$SETUP_PROFILE_LAST_SUCCESS"
            history="${SETUP_PROFILE_HISTORY_DIR}/$(date +%Y-%m-%d_%H-%M-%S).json"
            ;;
        *)
            return 1
            ;;
    esac

    env \
        INSTALL_DASHBOARD="${INSTALL_DASHBOARD:-0}" \
        INSTALL_HA="${INSTALL_HA:-0}" \
        INSTALL_PAPERLESS="${INSTALL_PAPERLESS:-0}" \
        INSTALL_PIHOLE="${INSTALL_PIHOLE:-0}" \
        INSTALL_NETALERTX="${INSTALL_NETALERTX:-0}" \
        INSTALL_OS="${INSTALL_OS:-0}" \
        INSTALL_UPTIME="${INSTALL_UPTIME:-0}" \
        INSTALL_VAULTWARDEN="${INSTALL_VAULTWARDEN:-0}" \
        INSTALL_CADDY="${INSTALL_CADDY:-0}" \
        INSTALL_STIRLING="${INSTALL_STIRLING:-0}" \
        INSTALL_NTFY="${INSTALL_NTFY:-0}" \
        INSTALL_FORGEJO="${INSTALL_FORGEJO:-0}" \
        INSTALL_SYNCTHING="${INSTALL_SYNCTHING:-0}" \
        INSTALL_SPEEDTEST="${INSTALL_SPEEDTEST:-0}" \
        INSTALL_SCRUTINY="${INSTALL_SCRUTINY:-0}" \
        INSTALL_MEALIE="${INSTALL_MEALIE:-0}" \
        INSTALL_KITCHENOWL="${INSTALL_KITCHENOWL:-0}" \
        INSTALL_PBS="${INSTALL_PBS:-0}" \
        INSTALL_PULSE="${INSTALL_PULSE:-0}" \
        INSTALL_PVEUPS="${INSTALL_PVEUPS:-0}" \
        INSTALL_SEMAPHORE="${INSTALL_SEMAPHORE:-0}" \
        INSTALL_POCKETID="${INSTALL_POCKETID:-0}" \
        INSTALL_PROMETHEUS="${INSTALL_PROMETHEUS:-0}" \
        INSTALL_PVE_EXPORTER="${INSTALL_PVE_EXPORTER:-0}" \
        INSTALL_GRAFANA="${INSTALL_GRAFANA:-0}" \
        INSTALL_CROWDSEC="${INSTALL_CROWDSEC:-0}" \
        INSTALL_PANGOLIN="${INSTALL_PANGOLIN:-0}" \
        INSTALL_NEWT="${INSTALL_NEWT:-0}" \
        INSTALL_GATUS="${INSTALL_GATUS:-0}" \
        INSTALL_HOMEPAGE="${INSTALL_HOMEPAGE:-0}" \
        INSTALL_NPM="${INSTALL_NPM:-0}" \
        INSTALL_EMQX="${INSTALL_EMQX:-0}" \
        OS_DISTRO="${OS_DISTRO:-}" \
        OS_MODE="${OS_MODE:-}" \
        ACTIVE_PROFILE="${SETUP_PROFILE_ACTIVE:-}" \
        python3 - \
            "$SETUP_PROFILE_CAPTURE_FILE" \
            "$target" \
            "$history" <<'PY'
#@embed installer/payloads/110-setup-profile-save.py
PY

    chmod 600 "$target"

    if [[ -n "$history" ]]; then
        chmod 600 "$history"

        mapfile -t old_profiles < <(
            find "$SETUP_PROFILE_HISTORY_DIR" \
                -maxdepth 1 \
                -type f \
                -name '*.json' \
                -printf '%T@\t%p\n' |
            sort -rn |
            cut -f2-
        )

        if (( ${#old_profiles[@]} > 10 )); then
            local i

            for (( i=10; i<${#old_profiles[@]}; i++ )); do
                rm -f -- "${old_profiles[$i]}"
            done
        fi
    fi

    return 0
}

select_extended_components() {
    while true; do
        if (( TUI_AVAILABLE )); then
            if ! tui_extended_checklist; then
                return 1
            fi

            if (( INSTALL_OS )); then
                if ! select_operating_system; then
                    INSTALL_OS=0
                    tui_msgbox \
                        "BETRIEBSSYSTEM" \
                        "Die Betriebssystem-Auswahl wurde abgebrochen.

Die übrige Komponentenauswahl bleibt erhalten."
                fi
            fi

            (( INSTALL_DASHBOARD || INSTALL_HA || INSTALL_PAPERLESS || INSTALL_PIHOLE ||
               INSTALL_NETALERTX || INSTALL_UPTIME || INSTALL_VAULTWARDEN ||
               INSTALL_CADDY || INSTALL_STIRLING || INSTALL_NTFY || INSTALL_FORGEJO ||
               INSTALL_SYNCTHING || INSTALL_SPEEDTEST || INSTALL_SCRUTINY ||
               INSTALL_MEALIE || INSTALL_KITCHENOWL || INSTALL_OS )) || {
                tui_msgbox \
                    "KEINE AUSWAHL" \
                    "Es wurde keine Komponente ausgewählt."
                continue
            }

            if tui_review_extended_selection; then
                break
            fi

            # "Ändern" führt zurück zur Checkliste.
            continue
        fi

        header "ALLES INSTALLIEREN - KOMPONENTEN AUSWÄHLEN"
        echo "Terminal-Fallback:"
        echo "1-5 = Basics · 6-15,17 = Extras · 16 = Betriebssystem-VM"
        echo "A = alle inkl. Betriebssystem · B = Basics · Z = Extras"
        echo

        local extended_selection
        read -rp "Komponenten auswählen [B]: " extended_selection
        extended_selection="${extended_selection:-B}"

        reset_install_flags

        case "${extended_selection^^}" in
            A)
                INSTALL_DASHBOARD=1
                INSTALL_HA=1
                INSTALL_PAPERLESS=1
                INSTALL_PIHOLE=1
                INSTALL_NETALERTX=1
                INSTALL_UPTIME=1
                INSTALL_VAULTWARDEN=1
                INSTALL_CADDY=1
                INSTALL_STIRLING=1
                INSTALL_NTFY=1
                INSTALL_FORGEJO=1
                INSTALL_SYNCTHING=1
                INSTALL_SPEEDTEST=1
                INSTALL_SCRUTINY=1
                INSTALL_MEALIE=1
                INSTALL_KITCHENOWL=1
                INSTALL_OS=1
                ;;
            B)
                INSTALL_DASHBOARD=1
                INSTALL_HA=1
                INSTALL_PAPERLESS=1
                INSTALL_PIHOLE=1
                INSTALL_NETALERTX=1
                ;;
            Z)
                INSTALL_UPTIME=1
                INSTALL_VAULTWARDEN=1
                INSTALL_CADDY=1
                INSTALL_STIRLING=1
                INSTALL_NTFY=1
                INSTALL_FORGEJO=1
                INSTALL_SYNCTHING=1
                INSTALL_SPEEDTEST=1
                INSTALL_SCRUTINY=1
                INSTALL_MEALIE=1
                INSTALL_KITCHENOWL=1
                ;;
            *)
                local choices choice
                IFS=', ' read -r -a choices <<<"$extended_selection"

                for choice in "${choices[@]}"; do
                    case "$choice" in
                        1) INSTALL_DASHBOARD=1 ;;
                        2) INSTALL_HA=1 ;;
                        3) INSTALL_PAPERLESS=1 ;;
                        4) INSTALL_PIHOLE=1 ;;
                        5) INSTALL_NETALERTX=1 ;;
                        6) INSTALL_UPTIME=1 ;;
                        7) INSTALL_VAULTWARDEN=1 ;;
                        8) INSTALL_CADDY=1 ;;
                        9) INSTALL_STIRLING=1 ;;
                        10) INSTALL_NTFY=1 ;;
                        11) INSTALL_FORGEJO=1 ;;
                        12) INSTALL_SYNCTHING=1 ;;
                        13) INSTALL_SPEEDTEST=1 ;;
                        14) INSTALL_SCRUTINY=1 ;;
                        15) INSTALL_MEALIE=1 ;;
                        16) INSTALL_OS=1 ;;
                17) INSTALL_KITCHENOWL=1 ;;
                        *) die "Ungültige Komponentenauswahl: $choice" ;;
                    esac
                done
                ;;
        esac

        if (( INSTALL_OS )); then
            if ! select_operating_system; then
                INSTALL_OS=0
                warn "Betriebssystem-Auswahl abgebrochen; übrige Komponenten bleiben ausgewählt."
            fi
        fi

        break
    done

    if (( INSTALL_VAULTWARDEN )); then
        warn "Vaultwarden benötigt für Web-Vault/Clients HTTPS."
    fi
}

# -----------------------------------------------------------------------------
# Community-Scripts Erweiterungen
# -----------------------------------------------------------------------------

select_community_extensions() {
    if (( TUI_AVAILABLE )); then
        while true; do
            tui_community_checklist || return 1

            (( INSTALL_PBS || INSTALL_PULSE || INSTALL_PVEUPS ||
               INSTALL_SEMAPHORE || INSTALL_POCKETID || INSTALL_PROMETHEUS ||
               INSTALL_PVE_EXPORTER || INSTALL_GRAFANA || INSTALL_CROWDSEC ||
               INSTALL_PANGOLIN || INSTALL_NEWT || INSTALL_GATUS ||
               INSTALL_HOMEPAGE || INSTALL_NPM || INSTALL_EMQX )) || {
                tui_msgbox \
                    "KEINE AUSWAHL" \
                    "Es wurde keine Community-Erweiterung ausgewählt."
                continue
            }

            local summary=""
            summary+="[$([[ "$INSTALL_PBS" -eq 1 ]] && echo X || echo ' ')] Proxmox Backup Server
"
            summary+="[$([[ "$INSTALL_PULSE" -eq 1 ]] && echo X || echo ' ')] Pulse
"
            summary+="[$([[ "$INSTALL_PVEUPS" -eq 1 ]] && echo X || echo ' ')] PVE-UPS
"
            summary+="[$([[ "$INSTALL_SEMAPHORE" -eq 1 ]] && echo X || echo ' ')] Semaphore
"
            summary+="[$([[ "$INSTALL_POCKETID" -eq 1 ]] && echo X || echo ' ')] Pocket ID
"
            summary+="[$([[ "$INSTALL_PROMETHEUS" -eq 1 ]] && echo X || echo ' ')] Prometheus
"
            summary+="[$([[ "$INSTALL_PVE_EXPORTER" -eq 1 ]] && echo X || echo ' ')] Prometheus PVE Exporter
"
            summary+="[$([[ "$INSTALL_GRAFANA" -eq 1 ]] && echo X || echo ' ')] Grafana
"
            summary+="[$([[ "$INSTALL_CROWDSEC" -eq 1 ]] && echo X || echo ' ')] CrowdSec Add-on
"
            summary+="[$([[ "$INSTALL_PANGOLIN" -eq 1 ]] && echo X || echo ' ')] Pangolin
"
            summary+="[$([[ "$INSTALL_NEWT" -eq 1 ]] && echo X || echo ' ')] Newt
"
            summary+="[$([[ "$INSTALL_GATUS" -eq 1 ]] && echo X || echo ' ')] Gatus
"
            summary+="[$([[ "$INSTALL_HOMEPAGE" -eq 1 ]] && echo X || echo ' ')] Homepage
"
            summary+="[$([[ "$INSTALL_NPM" -eq 1 ]] && echo X || echo ' ')] Nginx Proxy Manager
"
            summary+="[$([[ "$INSTALL_EMQX" -eq 1 ]] && echo X || echo ' ')] EMQX MQTT Broker
"
            summary+=$'
Mit dieser Auswahl weitermachen?'

            if whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "AUSWAHL PRÜFEN" \
                --yes-button "Weiter" \
                --no-button "Ändern" \
                --yesno "$(printf '%b' "$summary")" \
                29 90; then
                return 0
            fi
        done
    fi

    header "COMMUNITY-SCRIPTS ERWEITERUNGEN"
    echo " 1) PBS"
    echo " 2) Pulse"
    echo " 3) PVE-UPS"
    echo " 4) Semaphore"
    echo " 5) Pocket ID"
    echo " 6) Prometheus"
    echo " 7) Prometheus PVE Exporter"
    echo " 8) Grafana"
    echo " 9) CrowdSec Add-on"
    echo "10) Pangolin"
    echo "11) Newt"
    echo "12) Gatus"
    echo "13) Homepage"
    echo "14) Nginx Proxy Manager"
    echo "15) EMQX MQTT Broker + Weboberfläche"
    echo

    local selection choices choice
    read -rp "Community-Erweiterungen auswählen [1,2,6,7,8,15]: " selection
    selection="${selection:-1,2,6,7,8,15}"

    IFS=', ' read -r -a choices <<<"$selection"

    for choice in "${choices[@]}"; do
        case "$choice" in
            1)  INSTALL_PBS=1 ;;
            2)  INSTALL_PULSE=1 ;;
            3)  INSTALL_PVEUPS=1 ;;
            4)  INSTALL_SEMAPHORE=1 ;;
            5)  INSTALL_POCKETID=1 ;;
            6)  INSTALL_PROMETHEUS=1 ;;
            7)  INSTALL_PVE_EXPORTER=1 ;;
            8)  INSTALL_GRAFANA=1 ;;
            9)  INSTALL_CROWDSEC=1 ;;
            10) INSTALL_PANGOLIN=1 ;;
            11) INSTALL_NEWT=1 ;;
            12) INSTALL_GATUS=1 ;;
            13) INSTALL_HOMEPAGE=1 ;;
            14) INSTALL_NPM=1 ;;
            15) INSTALL_EMQX=1 ;;
            *) die "Ungültige Community-Auswahl: $choice" ;;
        esac
    done
}

# -----------------------------------------------------------------------------
# Installer-Informationen
# -----------------------------------------------------------------------------

show_installer_info() {
    local info_text=""
    local network_prefix="${NETWORK_PREFIX:-192.168.178}"

    info_text+="INSTALLATIONSEMPFEHLUNG (HOST-RAM)\n"
    info_text+="  Ohne Windows-VM: mindestens 32 GB RAM\n"
    info_text+="  Mit zusätzlicher Windows-VM: mindestens 42 GB RAM\n"
    info_text+="  Bei weiteren VMs / hoher KI-Last: 64 GB oder mehr empfohlen\n"
    info_text+="  LXC-Limits sind keine RAM-Reservierungen; Last und Host-Reserve beachten.\n\n"
    info_text+="MINDEST-RESSOURCEN PRO GAST\n"
    info_text+="  CPU: Standard mindestens 2 Kerne; PVE Exporter darf 1 Kern verwenden\n"
    info_text+="  RAM: mindestens 1 GB; PVE-UPS ab 512 MiB\n"
    info_text+="  Disk: absolute Untergrenze 2 GB; Docker-Dienste werden deutlich größer geplant\n"
    info_text+="  Docker: vor Installation >= 4 GB frei, vor Image-Pull >= 3 GB frei\n"
    info_text+="  Home Assistant: 8 GB RAM · 64 GB Disk\n"
    info_text+="  Paperless/Ollama: 16 GB RAM · 64 GB Disk\n"
    info_text+="  PBS Standard: 128 GB\n\n"

    info_text+="PERMANENTER DOWNLOAD-CACHE\n"
    info_text+="  /home/img\n"
    info_text+="  LXC-Templates, HAOS, Docker-Images, Ollama-Modelle\n"
    info_text+="  APT-Pakete/Paketlisten, Pi-hole Daten, Scrutiny Collector\n"
    info_text+="  Docker-Images werden nur gespeichert, wenn dort >= 10 GB frei sind\n"
    info_text+="  KOMPLETT NEU löscht /home/img NICHT\n\n"

    info_text+="PERSISTENTE ANWENDUNGSDATEN\n"
    info_text+="  Uptime Kuma: /home/Data/uptime-kuma\n"
    info_text+="  Setup-Profile: /home/Data/proxmox-installer\n"
    info_text+="  Zugangsdaten: jeweils eigene Datei unter /root/passwort (0600)\n"
    info_text+="  last-setup.json: zuletzt ausgefüllte Konfiguration\n"
    info_text+="  last-success.json: letzte erfolgreiche Installation\n"
    info_text+="  Historie: maximal 10 erfolgreiche Profile\n"
    info_text+="  Laden: /home/Data · beliebiger Dateipfad · HTTP/HTTPS\n"
    info_text+="  Keine Passwörter/API-Tokens/Sicherheitscodes im Setup-Profil\n"
    info_text+="  KOMPLETT NEU löscht /home/Data und /root/passwort NICHT\n\n"

    info_text+="ID-/IP-AUTOMATIK\n"
    info_text+="  ID 100 bleibt reserviert\n"
    info_text+="  automatische Vergabe startet bei 101\n"
    info_text+="  CT 101 -> ${network_prefix}.101\n\n"

    info_text+="SPEICHERPROFILE (ROOT-DISK)\n"
    info_text+="  Home Assistant 64 · Paperless/Ollama 64 · PBS 128 GB\n"
    info_text+="  Pi-hole 8 · NetAlertX 12 · Uptime 12 · Caddy 8 GB\n"
    info_text+="  Stirling 16 · Speedtest 8 · Scrutiny 12 · Mealie 8 GB\n"
    info_text+="  Vaultwarden 8 · ntfy 8 · Forgejo 12 · Syncthing 8 GB\n"
    info_text+="  Pulse 12 · PVE-UPS 8 · Semaphore 10 · Pocket ID 8 GB\n"
    info_text+="  Prometheus 24 · PVE Exporter 6 · Grafana 12 · EMQX 10 GB\n"
    info_text+="  Pangolin 16 · Newt 8 · Gatus 8 · Homepage 10 · NPM 12 GB\n"
    info_text+="  Optimal-Stack: 286 GB virtuell; Preflight verlangt +10 % = 315 GB\n\n"

    info_text+="BETRIEBSSYSTEME\n"
    info_text+="  Windows 11: ISO · UEFI/Secure Boot/TPM 2.0 · VirtIO\n"
    info_text+="  Windows 10: ISO · Legacy/Testprofil · VirtIO\n"
    info_text+="  Debian 13: Cloud-Image · Desktop oder Headless\n"
    info_text+="  Ubuntu 24.04 LTS: Cloud-Image · Desktop oder Headless\n"
    info_text+="  Linux Mint: ISO · Desktop empfohlen\n"
    info_text+="  ISO-Cache: /home/img/template/iso\n"
    info_text+="  Cloud-Images: /home/img/os\n"
    info_text+="  Cloud-Init: /home/img/snippets\n"
    info_text+="  Betriebssystem-VM ist auch in ALLES INSTALLIEREN/AUSWAHL wählbar\n"
    info_text+="  KOMPLETT NEU und Basis-Paket fragen optional nach einer OS-VM\n"
    info_text+="  O = Optimale Installation: ALLE VMs/LXC löschen, Optimal-Stack unattended installieren; nur NAS bleibt interaktiv\n"
    info_text+="  maximal eine neue Betriebssystem-VM pro Installationslauf\n\n"

    info_text+="WEB / TLS\n"
    info_text+="  verwaltete App-UIs werden soweit geeignet über HTTP 80 -> HTTPS 443 geführt\n"
    info_text+="  Proxmox bleibt nativ HTTPS 8006 · Home Assistant nativ 8123\n"
    info_text+="  PBS bleibt nativ HTTPS 8007 · NPM nutzt nativ 80/443 + Admin 81\n"
    info_text+="  Caddy bleibt als eigener Reverse-Proxy-Dienst auf seinem vorgesehenen Listener\n"
    info_text+="  Pulse/PVE-UPS/Semaphore/Pocket ID/Prometheus/PVE Exporter/Grafana/Gatus/Homepage: HTTPS 443\n"
    info_text+="  Pocket ID intern 1411 · Semaphore/Grafana intern 3000 · Prometheus 9090 · Exporter 9221\n"
    info_text+="  EMQX: MQTT 1883 · MQTTS 8883 · WS 8083 · WSS 8084 · Dashboard intern 18083\n"
    info_text+="  Newt/CrowdSec: keine normale Weboberfläche\n"
    info_text+="  Local CA: /home/Data/proxmox-installer/tls/proxmox-local-ca.crt\n"

    tui_msgbox \
        "INSTALLER · INFO" \
        "$(printf '%b' "$info_text")"
}

