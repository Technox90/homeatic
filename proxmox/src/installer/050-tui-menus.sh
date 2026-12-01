# =============================================================================
# WHIPTAIL / NEWT INSTALLER-OBERFLÄCHE V52
# =============================================================================

TUI_AVAILABLE=0
TUI_TITLE="PROXMOX INSTALLER @INSTALLER_VERSION@"
TUI_BACKTITLE="Proxmox · Modularer Komplett-Installer @INSTALLER_VERSION@"

ensure_tui() {
    if command -v whiptail >/dev/null 2>&1; then
        TUI_AVAILABLE=1
        return 0
    fi

    echo
    echo "Installer-Oberfläche wird vorbereitet (whiptail) ..."

    if apt-get update -qq >/dev/null 2>&1 \
       && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq whiptail >/dev/null 2>&1; then
        TUI_AVAILABLE=1
        return 0
    fi

    TUI_AVAILABLE=0
    warn "whiptail konnte nicht installiert werden; Terminal-Fallback wird verwendet."
}

tui_msgbox() {
    local title="$1"
    local message="$2"

    if (( TUI_AVAILABLE )); then
        whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "$title" \
            --ok-button "Zurück" \
            --msgbox "$message" \
            22 82
    else
        header "$title"
        printf '%s\n' "$message"
        read -rp "ENTER zum Fortfahren ... " _
    fi
}

tui_yesno() {
    local title="$1"
    local message="$2"
    local yes_label="${3:-Ja}"
    local no_label="${4:-Nein}"

    if (( TUI_AVAILABLE )); then
        whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "$title" \
            --yes-button "$yes_label" \
            --no-button "$no_label" \
            --yesno "$message" \
            14 78
        return $?
    fi

    local answer
    read -rp "${message} [j/N]: " answer
    [[ "$answer" =~ ^[JjYy]$ ]]
}

tui_input() {
    local title="$1"
    local prompt="$2"
    local default="${3:-}"
    local result=""

    if (( TUI_AVAILABLE )); then
        if result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "$title" \
                --ok-button "Weiter" \
                --cancel-button "Abbrechen" \
                --inputbox "$prompt" \
                12 76 \
                "$default" \
                3>&1 1>&2 2>&3
        )"; then
            printf '%s' "$result"
            return 0
        fi

        return 1
    fi

    read -rp "$prompt [$default]: " result
    printf '%s' "${result:-$default}"
}

tui_password() {
    local title="$1"
    local prompt="$2"
    local result=""

    if (( TUI_AVAILABLE )); then
        if result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "$title" \
                --ok-button "Weiter" \
                --cancel-button "Abbrechen" \
                --passwordbox "$prompt" \
                12 76 \
                3>&1 1>&2 2>&3
        )"; then
            printf '%s' "$result"
            return 0
        fi

        return 1
    fi

    read -rsp "$prompt: " result
    echo >&2
    printf '%s' "$result"
}

tui_host_status_v106() {
    local host ip pve_version vm_count ct_count root_use

    host="$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo pve)"
    ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
    [[ -n "$ip" ]] || ip="-"

    pve_version="$(pveversion 2>/dev/null | sed -E 's#^[^/]+/([^ -]+).*#\1#' || true)"
    [[ -n "$pve_version" ]] || pve_version="-"

    vm_count="$(qm list 2>/dev/null | awk 'NR>1 {n++} END {print n+0}' || true)"
    ct_count="$(pct list 2>/dev/null | awk 'NR>1 {n++} END {print n+0}' || true)"
    root_use="$(df -P / 2>/dev/null | awk 'NR==2 {print $5}' || true)"

    [[ -n "$vm_count" ]] || vm_count="0"
    [[ -n "$ct_count" ]] || ct_count="0"
    [[ -n "$root_use" ]] || root_use="-"

    printf 'Host: %s  ·  IP: %s  ·  PVE: %s\nVMs: %s  ·  LXC: %s  ·  Root: %s' \
        "$host" "$ip" "$pve_version" "$vm_count" "$ct_count" "$root_use"
}

# V145 · Eigenständige Dashboard-Ansichten, ohne Neuinstallation des Stacks.
# Designpakete liegen unter /home/downloads/proxmox/dashboard-views/v1.
install_proxmox_dashboard_view_manager_v1() {
    local target="/usr/local/sbin/proxmox-dashboard-views"
    local cache="/home/downloads/proxmox/tools/proxmox-dashboard-views-v3"
    local tmp="${cache}.tmp"

    mkdir -p "$(dirname "$cache")"
    if [[ ! -s "$cache" ]]; then
        rm -f "$tmp"
        if ! curl --fail --silent --show-error --location \
            --retry 3 --retry-delay 2 --connect-timeout 15 \
            "https://raw.githubusercontent.com/Technox90/homeatic/ef337100a030663b477faeea7457a965933a5cdc/proxmox/tools/proxmox-dashboard-views" \
            -o "$tmp"; then
            rm -f "$tmp"
            warn "Proxmox-Ansichtsauswahl konnte nicht von GitHub geladen werden."
            return 1
        fi
        [[ -s "$tmp" ]] || { rm -f "$tmp"; return 1; }
        bash -n "$tmp" || { rm -f "$tmp"; return 1; }
        mv -f "$tmp" "$cache"
    fi

    bash -n "$cache" || return 1
    install -m 0755 -o root -g root "$cache" "$target"
    return 0
}

tui_basis_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "BASIS-SYSTEME" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "Basis-System oder Basis-Paket auswählen" \
                21 88 9 \
                "1" "★ Basis-Paket · Dashboard + HA + Paperless + Pi-hole + NetAlertX + PVE-UPS" \
                "2" "Server-Dashboard installieren / aktualisieren" \
                "3" "Dashboard-Ansicht wählen · 5 GitHub-Designs / Offline-Cache" \
                "4" "Home Assistant OS" \
                "5" "Paperless-ngx + Ollama" \
                "6" "Pi-hole + Unbound" \
                "7" "NetAlertX" \
                "8" "Freie Gesamtauswahl · Basis + Apps + Betriebssystem" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nBASIS-SYSTEME\n' >&2
        printf '%2d  %s\n' 1 "★ Basis-Paket · Dashboard + HA + Paperless + Pi-hole + NetAlertX + PVE-UPS" >&2
        printf '%2d  %s\n' 2 "Server-Dashboard installieren / aktualisieren" >&2
        printf '%2d  %s\n' 3 "Dashboard-Ansicht wählen · 5 GitHub-Designs / Offline-Cache" >&2
        printf '%2d  %s\n' 4 "Home Assistant OS" >&2
        printf '%2d  %s\n' 5 "Paperless-ngx + Ollama" >&2
        printf '%2d  %s\n' 6 "Pi-hole + Unbound" >&2
        printf '%2d  %s\n' 7 "NetAlertX" >&2
        printf '%2d  %s\n' 8 "Freie Gesamtauswahl · Basis + Apps + Betriebssystem" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' '6' ;;
        2) printf '%s' '1' ;;
        3) printf '%s' 'DV' ;;
        4) printf '%s' '2' ;;
        5) printf '%s' '3' ;;
        6) printf '%s' '4' ;;
        7) printf '%s' '5' ;;
        8) printf '%s' '9' ;;
        *) return 1 ;;
    esac
}

tui_apps_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "APPS & DIENSTE" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "Wie möchtest du Apps auswählen?" \
                17 86 5 \
                "1" "★ Empfohlene Apps · Uptime + Caddy + Stirling + Speedtest + Scrutiny" \
                "2" "Apps einzeln auswählen · Checkliste" \
                "3" "Alle Apps & Dienste auswählen" \
                "4" "Freie Gesamtauswahl · Basis + Apps + Betriebssystem" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nAPPS & DIENSTE\n' >&2
        printf '%2d  %s\n' 1 "★ Empfohlene Apps · Uptime + Caddy + Stirling + Speedtest + Scrutiny" >&2
        printf '%2d  %s\n' 2 "Apps einzeln auswählen · Checkliste" >&2
        printf '%2d  %s\n' 3 "Alle Apps & Dienste auswählen" >&2
        printf '%2d  %s\n' 4 "Freie Gesamtauswahl · Basis + Apps + Betriebssystem" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' 'APPS_REC' ;;
        2) printf '%s' 'APPS' ;;
        3) printf '%s' 'APPS_ALL' ;;
        4) printf '%s' '9' ;;
        *) return 1 ;;
    esac
}

tui_monitoring_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "MONITORING & INFRASTRUKTUR" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "Monitoring-/Infrastruktur-Paket auswählen" \
                17 92 5 \
                "1" "★ Empfohlen · Pulse + PVE-UPS + Prometheus + PVE Exporter + Grafana + EMQX" \
                "2" "Dienste einzeln auswählen · Checkliste" \
                "3" "Alle Monitoring-/Infrastruktur-Dienste auswählen" \
                "4" "Alte komplette Community-Auswahl öffnen" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nMONITORING & INFRASTRUKTUR\n' >&2
        printf '%2d  %s\n' 1 "★ Empfohlen · Pulse + PVE-UPS + Prometheus + PVE Exporter + Grafana + EMQX" >&2
        printf '%2d  %s\n' 2 "Dienste einzeln auswählen · Checkliste" >&2
        printf '%2d  %s\n' 3 "Alle Monitoring-/Infrastruktur-Dienste auswählen" >&2
        printf '%2d  %s\n' 4 "Alte komplette Community-Auswahl öffnen" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' 'MON_REC' ;;
        2) printf '%s' 'MON' ;;
        3) printf '%s' 'MON_ALL' ;;
        4) printf '%s' '14' ;;
        *) return 1 ;;
    esac
}

tui_automation_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "AUTOMATION & SECURITY" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "Automation-/Security-Dienste auswählen" \
                16 88 4 \
                "1" "Semaphore / Pocket ID / CrowdSec / Pangolin / Newt auswählen" \
                "2" "Nur Semaphore installieren" \
                "3" "Remote-Stack · Pangolin + Newt" \
                "4" "Alte komplette Community-Auswahl öffnen" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nAUTOMATION & SECURITY\n' >&2
        printf '%2d  %s\n' 1 "Semaphore / Pocket ID / CrowdSec / Pangolin / Newt auswählen" >&2
        printf '%2d  %s\n' 2 "Nur Semaphore installieren" >&2
        printf '%2d  %s\n' 3 "Remote-Stack · Pangolin + Newt" >&2
        printf '%2d  %s\n' 4 "Alte komplette Community-Auswahl öffnen" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' 'AUTOSEC' ;;
        2) printf '%s' 'SEMAPHORE' ;;
        3) printf '%s' 'REMOTE' ;;
        4) printf '%s' '14' ;;
        *) return 1 ;;
    esac
}

tui_vm_os_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "VMs / BETRIEBSSYSTEME" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "VM/LXC-Verwaltung oder Betriebssystem-Installation" \
                15 84 4 \
                "1" "VM / LXC verwalten" \
                "2" "Betriebssystem installieren · Windows / Debian / Ubuntu / Mint" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nVMs / BETRIEBSSYSTEME\n' >&2
        printf '%2d  %s\n' 1 "VM / LXC verwalten" >&2
        printf '%2d  %s\n' 2 "Betriebssystem installieren · Windows / Debian / Ubuntu / Mint" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' '0' ;;
        2) printf '%s' '16' ;;
        *) return 1 ;;
    esac
}

run_stress_test_v155() (
    local minutes="" answer="" workers="" logfile="" mode="" limit="" target=""
    while true; do
        if (( TUI_AVAILABLE )); then
            mode="$(whiptail --title "STRESSTEST" --cancel-button "Zurück" --menu "Testart auswählen" 15 76 4 1 "CPU · Prozessor" 2 "RAM · Arbeitsspeicher" 3 "Festplatte / SSD (Testdatei)" 3>&1 1>&2 2>&3)" || return 0
        else
            read -rp "Testart (1=CPU / 2=RAM / 3=Festplatte / Z=Zurück): " mode || return 0
            mode="$(printf "%s" "$mode" | tr "[:lower:]" "[:upper:]")"
        fi
        case "$mode" in 1|CPU) mode=CPU; break ;; 2|RAM) mode=RAM; break ;; 3|DISK) mode=DISK; break ;; Z) return 0 ;; *) warn "Ungültige Testart." ;; esac
    done
    if (( TUI_AVAILABLE )); then
        minutes="$(whiptail --title "$mode-STRESSTEST" --inputbox "Dauer in Minuten (1-120)" 10 65 10 3>&1 1>&2 2>&3)" || return 0
    else
        read -rp "Dauer in Minuten (1-120) [10]: " minutes || return 0
        [[ -n "$minutes" ]] || minutes=10
    fi
    if [[ ! "$minutes" =~ ^[0-9]{1,3}$ ]] || (( 10#$minutes < 1 || 10#$minutes > 120 )); then
        warn "Ungültige Dauer: 1 bis 120 Minuten."
        return 0
    fi
    minutes=$((10#$minutes))
    if (( TUI_AVAILABLE )); then
        limit="$(whiptail --title "TEMPERATURSCHUTZ" --inputbox "Testabbruch bei Temperatur (60-99 °C)" 10 70 95 3>&1 1>&2 2>&3)" || return 0
    else
        read -rp "Temperaturgrenze 60-99 °C [95]: " limit || return 0
        [[ -n "$limit" ]] || limit=95
    fi
    if [[ ! "$limit" =~ ^[0-9]{2}$ ]] || (( 10#$limit < 60 || 10#$limit > 99 )); then
        warn "Temperaturgrenze muss zwischen 60 und 99 °C liegen."
        return 0
    fi
    if [[ "$mode" == DISK ]]; then
        echo "Verfügbare Dateisysteme:"
        df -hT -x tmpfs -x devtmpfs
        read -rp "Vorhandenes lokales Zielverzeichnis [/home/diagnose/stresstest]: " target || return 0
        [[ -n "$target" ]] || target=/home/diagnose/stresstest
    fi
    workers="$(nproc)"
    if (( workers > 1 )); then workers=$((workers-1)); fi
    echo "$mode-Stresstest: $minutes Minuten, Temperaturgrenze $limit °C."
    echo "Nur der Test wird beim Erreichen der Grenze beendet, nicht der Proxmox-Host."
    if [[ "$mode" == RAM ]]; then echo "RAM: maximal 50 % des aktuell verfügbaren Speichers, höchstens 8 GiB."; fi
    if [[ "$mode" == DISK ]]; then echo "DISK: temporäre Datei bis 1 GiB, wiederholte Schreib-/Lesezugriffe; SSD-Verschleiß möglich."; fi
    echo "Produktive VMs und LXC können langsamer werden. Abbruch mit Strg+C."
    read -rp "Test starten? [j/N]: " answer || return 0
    [[ "$answer" =~ ^[jJyY]$ ]] || return 0
    local stress_lock_fd
    exec {stress_lock_fd}>/run/lock/proxmox-master-stresstest.lock || return 1
    if ! flock -n "$stress_lock_fd"; then
        exec {stress_lock_fd}>&-
        warn "Ein Stresstest läuft bereits."
        return 0
    fi
    if ! command -v stress-ng >/dev/null 2>&1; then
        echo "Installiere stress-ng (kein Systemupgrade)."
        apt-get install -y stress-ng || return 1
    fi
    install -d -m 0750 /home/diagnose/stresstest || return 1
    logfile="/home/diagnose/stresstest/test$(date +%Y%m%d-%H%M%S).txt"
    (umask 077; set -o noclobber; : > "$logfile") || return 1
    python3 - "$minutes" "$workers" "$logfile" "$mode" "$limit" "$target" <<'PY_STRESS_V155'
#@embed installer/payloads/050-stress-test.py
PY_STRESS_V155
)

# Central IANA timezone; no change to the host clock.
pve_host_timezone() {
    local zone
    zone="$(timedatectl show -p Timezone --value)"
    [[ "$zone" =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ && -f "/usr/share/zoneinfo/$zone" ]] || return 1
    printf '%s\n' "$zone"
}

install_upper_public_status_v163() (
    local id="" candidate="" count=0
    for candidate in $(pct list | awk 'NR>1 {print $1}'); do
        if [[ "$(pct config "$candidate" | awk '/^hostname: / {print tolower($2)}')" == uptime-kuma ]]; then
            id="$candidate"
            count=$((count+1))
        fi
    done
    if (( count != 1 )); then
        warn "Genau ein Uptime-Kuma-LXC erforderlich; gefunden: $count."
        return 1
    fi
    if ! pct status "$id" | grep -q 'status: running'; then
        warn "Uptime-Kuma-LXC ist nicht gestartet."
        return 1
    fi
    pct exec "$id" -- bash -s -- "$(pve_host_timezone)" <<'KUMA_STATUS_INSTALL'
#@embed installer/payloads/050-uptime-kuma-status.sh
KUMA_STATUS_INSTALL
    echo "Öffne auf deiner bisherigen Kuma-Domain: /upper/?slug=DEIN-STATUSSEITENNAME"
)

tui_maintenance_menu_v106() {
    local result=""
    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "WARTUNG & EINSTELLUNGEN" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "Werkzeug oder Einstellung auswählen" \
                25 96 12 \
                "1" "Pi-hole Authentifizierung / Home Assistant" \
                "2" "Pi-hole Sprache · DE / EN" \
                "3" "Auto-Updater · Zeitplan / Status / Sofortlauf" \
                "4" "Pushover · Empfänger / Test / Ein-Aus" \
                "5" "Externe URLs · Domain / Reverse Proxy / Let's Encrypt" \
                "6" "Installations-Passwörter anzeigen" \
                "7" "PVE Storage-Share-Helper" \
                "8" "Setup-Profile · laden / verwalten" \
                "9" "OpenRGB · Mainboard / RAM / USB-RGB" \
                "10" "Stresstest · CPU / RAM / Festplatte" \
                "11" "UPPER · öffentliche Statusseite mit Ping" \
                "12" "IPv6 · lokales Dual Stack (ULA)" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nWARTUNG & EINSTELLUNGEN\n' >&2
    printf '%2d  %s\n' 1 "Pi-hole Authentifizierung / Home Assistant" >&2
    printf '%2d  %s\n' 2 "Pi-hole Sprache · DE / EN" >&2
    printf '%2d  %s\n' 3 "Auto-Updater · Zeitplan / Status / Sofortlauf" >&2
    printf '%2d  %s\n' 4 "Pushover · Empfänger / Test / Ein-Aus" >&2
    printf '%2d  %s\n' 5 "Externe URLs · Domain / Reverse Proxy / Let's Encrypt" >&2
    printf '%2d  %s\n' 6 "Installations-Passwörter anzeigen" >&2
    printf '%2d  %s\n' 7 "PVE Storage-Share-Helper" >&2
    printf '%2d  %s\n' 8 "Setup-Profile · laden / verwalten" >&2
    printf '%2d  %s\n' 9 "OpenRGB · Mainboard / RAM / USB-RGB" >&2
    printf '%2d  %s\n' 10 "Stresstest · CPU / RAM / Festplatte" >&2
    printf '%2d  %s\n' 11 "UPPER · öffentliche Statusseite mit Ping" >&2
    printf '%2d  %s\n' 12 "IPv6 · lokales Dual Stack (ULA)" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    # Lokale Menüpositionen werden ausschließlich auf die stabilen internen IDs abgebildet.
    case "$result" in
        1) printf '%s' '8' ;;
        2) printf '%s' '10' ;;
        3) printf '%s' '11' ;;
        4) printf '%s' '20' ;;
        5) printf '%s' '21' ;;
        6) printf '%s' '12' ;;
        7) printf '%s' '15' ;;
        8) printf '%s' '17' ;;
        9) printf '%s' '19' ;;
        10) printf '%s' '22' ;;
        11) printf '%s' '23' ;;
        12) printf '%s' 'IP6' ;;
        *) return 1 ;;
    esac
}

tui_reset_menu_v106() {
    local result=""

    if (( TUI_AVAILABLE )); then
        result="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "RESET / NEUAUFBAU" \
                --ok-button "Auswählen" \
                --cancel-button "Zurück" \
                --menu "ACHTUNG: Diese Funktionen können Gäste und Daten löschen." \
                18 96 5 \
                "1" "KOMPLETT NEU · Auswahl + Löschbestätigung" \
                "2" "KOMPLETT NEU · SOFORT · 5-Sekunden-Countdown" \
                "3" "PROXMOX AUF NULL · VMs/LXC + lokale Images/Backups entfernen" \
                3>&1 1>&2 2>&3
        )" || return 1
    else
        printf '\nRESET / NEUAUFBAU\n' >&2
        printf '%2d  %s\n' 1 "KOMPLETT NEU · Auswahl + Löschbestätigung" >&2
        printf '%2d  %s\n' 2 "KOMPLETT NEU · SOFORT · 5-Sekunden-Countdown" >&2
        printf '%2d  %s\n' 3 "PROXMOX AUF NULL · VMs/LXC + lokale Images/Backups entfernen" >&2
        printf ' Z  Zurück\nAuswahl: ' >&2
        read -r result || return 1
    fi
    case "$result" in
        1) printf '%s' '7' ;;
        2) printf '%s' '13' ;;
        3) printf '%s' '18' ;;
        *) return 1 ;;
    esac
}

tui_main_menu() {
    local result="" sub="" status=""

    while true; do
        status="$(tui_host_status_v106)"

        if (( TUI_AVAILABLE )); then
            result="$(
                whiptail \
                    --backtitle "$TUI_BACKTITLE" \
                    --title "HAUPTMENÜ · @INSTALLER_VERSION@" \
                    --ok-button "Öffnen" \
                    --cancel-button "Beenden" \
                    --menu "${status}\n\nBereich auswählen" \
                    24 96 10 \
                    "O" "★ OPTIMALE INSTALLATION · kompletter Standard-Stack" \
                    "1" "Basis-Systeme" \
                    "2" "Apps & Dienste" \
                    "3" "Monitoring & Infrastruktur" \
                    "4" "Automation & Security" \
                    "5" "VMs / Betriebssysteme" \
                    "6" "Wartung & Einstellungen" \
                    "7" "Reset / Neuaufbau" \
                    "I" "Info / Diagnose" \
                    3>&1 1>&2 2>&3
            )" || return 1
        else
            printf >&2 '\n============================================================\n%s\n============================================================\n O  Optimale Installation\n 1  Basis-Systeme\n 2  Apps & Dienste\n 3  Monitoring & Infrastruktur\n 4  Automation & Security\n 5  VMs / Betriebssysteme\n 6  Wartung & Einstellungen\n 7  Reset / Neuaufbau\n I  Info / Diagnose\n Q  Beenden\nAuswahl [O]: ' "$status"
            read -r result
            result="${result:-O}"
            [[ "${result^^}" == "Q" ]] && return 1
        fi

        case "${result^^}" in
            O|I)
                printf '%s' "${result^^}"
                return 0
                ;;
            1)
                if sub="$(tui_basis_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            2)
                if sub="$(tui_apps_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            3)
                if sub="$(tui_monitoring_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            4)
                if sub="$(tui_automation_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            5)
                if sub="$(tui_vm_os_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            6)
                if sub="$(tui_maintenance_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            7)
                if sub="$(tui_reset_menu_v106)"; then
                    printf '%s' "$sub"
                    return 0
                fi
                ;;
            *)
                if (( TUI_AVAILABLE )); then
                    tui_msgbox "UNGÜLTIGE AUSWAHL" "Bitte einen Menüpunkt auswählen."
                else
                    echo "Ungültige Auswahl." >&2
                fi
                ;;
        esac
    done
}

tui_selected_extended_text() {
    local out=""

    out+="BASICS\n"
    out+="  [$([[ "$INSTALL_DASHBOARD" -eq 1 ]] && echo X || echo ' ')] Server-Dashboard   "
    out+="[$([[ "$INSTALL_HA" -eq 1 ]] && echo X || echo ' ')] Home Assistant OS\n"
    out+="  [$([[ "$INSTALL_PAPERLESS" -eq 1 ]] && echo X || echo ' ')] Paperless-ngx + Ollama   "
    out+="[$([[ "$INSTALL_PIHOLE" -eq 1 ]] && echo X || echo ' ')] Pi-hole + Unbound   "
    out+="[$([[ "$INSTALL_NETALERTX" -eq 1 ]] && echo X || echo ' ')] NetAlertX\n\n"

    out+="ZUSATZANWENDUNGEN\n"
    out+="  [$([[ "$INSTALL_UPTIME" -eq 1 ]] && echo X || echo ' ')] Uptime Kuma   "
    out+="[$([[ "$INSTALL_VAULTWARDEN" -eq 1 ]] && echo X || echo ' ')] Vaultwarden   "
    out+="[$([[ "$INSTALL_CADDY" -eq 1 ]] && echo X || echo ' ')] Caddy\n"
    out+="  [$([[ "$INSTALL_STIRLING" -eq 1 ]] && echo X || echo ' ')] Stirling PDF   "
    out+="[$([[ "$INSTALL_NTFY" -eq 1 ]] && echo X || echo ' ')] ntfy   "
    out+="[$([[ "$INSTALL_FORGEJO" -eq 1 ]] && echo X || echo ' ')] Forgejo\n"
    out+="  [$([[ "$INSTALL_SYNCTHING" -eq 1 ]] && echo X || echo ' ')] Syncthing   "
    out+="[$([[ "$INSTALL_SPEEDTEST" -eq 1 ]] && echo X || echo ' ')] Speedtest Tracker\n"
    out+="  [$([[ "$INSTALL_SCRUTINY" -eq 1 ]] && echo X || echo ' ')] Scrutiny   "
    out+="[$([[ "$INSTALL_MEALIE" -eq 1 ]] && echo X || echo ' ')] Mealie\n"
    out+="  [$([[ "$INSTALL_KITCHENOWL" -eq 1 ]] && echo X || echo ' ')] KitchenOwl\n\n"

    out+="BETRIEBSSYSTEM\n"
    if (( INSTALL_OS )); then
        if [[ -n "${OS_LABEL:-}" ]]; then
            out+="  [X] ${OS_LABEL} · $([[ "${OS_MODE:-headless}" == "desktop" ]] && echo "mit Grafik" || echo "ohne Grafik")\n"
        else
            out+="  [X] Betriebssystem-VM · Auswahl folgt\n"
        fi
    else
        out+="  [ ] keine zusätzliche Betriebssystem-VM\n"
    fi

    printf '%b' "$out"
}

tui_review_extended_selection() {
    local content
    content="$(tui_selected_extended_text)"
    content+=$'\n\nMit dieser Auswahl weitermachen?'

    if (( TUI_AVAILABLE )); then
        whiptail \
            --backtitle "$TUI_BACKTITLE" \
            --title "AUSWAHL PRÜFEN" \
            --yes-button "Weiter" \
            --no-button "Ändern" \
            --yesno "$content" \
            24 82
        return $?
    fi

    printf '%s\n' "$content"
    yn "Mit dieser Auswahl weitermachen? [J/n]" "J"
}

tui_extended_checklist() {
    local selected=""

    if (( TUI_AVAILABLE )); then
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "KOMPONENTEN AUSWÄHLEN" \
                --ok-button "Prüfen" \
                --cancel-button "Abbrechen" \
                --separate-output \
                --checklist "Leertaste = auswählen/abwählen · TAB = Button wechseln" \
                27 94 16 \
                "1"  "BASICS · Server-Dashboard" ON \
                "2"  "BASICS · Home Assistant OS" ON \
                "3"  "BASICS · Paperless-ngx + Ollama" ON \
                "4"  "BASICS · Pi-hole + Unbound" ON \
                "5"  "BASICS · NetAlertX" ON \
                "6"  "EXTRAS · Uptime Kuma" OFF \
                "7"  "EXTRAS · Vaultwarden" OFF \
                "8"  "EXTRAS · Caddy Reverse Proxy" OFF \
                "9"  "EXTRAS · Stirling PDF" OFF \
                "10" "EXTRAS · ntfy" OFF \
                "11" "EXTRAS · Forgejo" OFF \
                "12" "EXTRAS · Syncthing" OFF \
                "13" "EXTRAS · Speedtest Tracker" OFF \
                "14" "EXTRAS · Scrutiny" OFF \
                "15" "EXTRAS · Mealie" OFF \
                "16" "OPTIONAL · Betriebssystem-VM · Windows / Linux" OFF \
                "17" "EXTRAS · KitchenOwl" OFF \
                3>&1 1>&2 2>&3
        )" || return 1

        reset_install_flags

        local choice
        while IFS= read -r choice; do
            case "$choice" in
                1)  INSTALL_DASHBOARD=1 ;;
                2)  INSTALL_HA=1 ;;
                3)  INSTALL_PAPERLESS=1 ;;
                4)  INSTALL_PIHOLE=1 ;;
                5)  INSTALL_NETALERTX=1 ;;
                6)  INSTALL_UPTIME=1 ;;
                7)  INSTALL_VAULTWARDEN=1 ;;
                8)  INSTALL_CADDY=1 ;;
                9)  INSTALL_STIRLING=1 ;;
                10) INSTALL_NTFY=1 ;;
                11) INSTALL_FORGEJO=1 ;;
                12) INSTALL_SYNCTHING=1 ;;
                13) INSTALL_SPEEDTEST=1 ;;
                14) INSTALL_SCRUTINY=1 ;;
                15) INSTALL_MEALIE=1 ;;
                16) INSTALL_OS=1 ;;
                17) INSTALL_KITCHENOWL=1 ;;
            esac
        done <<<"$selected"

        return 0
    fi

    return 1
}

tui_community_checklist() {
    local selected=""

    if (( TUI_AVAILABLE )); then
        # V96: Kommentare dürfen nicht innerhalb der mit Backslash fortgesetzten
        # whiptail-Anweisung stehen. Das hat in V95 die Community-Checkliste
        # beendet, bevor die Einträge an whiptail übergeben wurden.
        # Grundauswahl: PBS + Pulse + Prometheus + PVE Exporter + Grafana + EMQX.
        selected="$(
            whiptail \
                --backtitle "$TUI_BACKTITLE" \
                --title "COMMUNITY-ERWEITERUNGEN" \
                --ok-button "Weiter" \
                --cancel-button "Abbrechen" \
                --separate-output \
                --checklist "Gewünschte Erweiterungen auswählen" \
                29 102 18 \
                "1"  "BASICS · Proxmox Backup Server · 128 GB" ON \
                "2"  "MONITORING · Pulse · automatisch vorkonfiguriert" ON \
                "3"  "USV · PVE-UPS · NUT/SNMP · Standard/Pflicht im Basis-Stack" ON \
                "4"  "AUTOMATION · Semaphore" OFF \
                "5"  "SECURITY · Pocket ID · OIDC / Passkeys · HTTPS" OFF \
                "6"  "MONITORING · Prometheus" ON \
                "7"  "MONITORING · Prometheus PVE Exporter" ON \
                "8"  "MONITORING · Grafana" ON \
                "9"  "SECURITY · CrowdSec Add-on · Ziel-CTs auswählbar" OFF \
                "10" "REMOTE · Pangolin" OFF \
                "11" "REMOTE · Newt · benötigt Pangolin-Zugangsdaten" OFF \
                "12" "MONITORING · Gatus" OFF \
                "13" "DASHBOARD · Homepage" OFF \
                "14" "PROXY · Nginx Proxy Manager · Admin Port 81" OFF \
                "15" "MQTT · EMQX Broker · Weboberfläche · MQTT/MQTTS" ON \
                3>&1 1>&2 2>&3
        )" || return 1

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

        local choice
        while IFS= read -r choice; do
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
            esac
        done <<<"$selected"

        return 0
    fi

    return 1
}

declare -A RESERVED_IDS=()

free_id_check() {
    local id="$1"
    [[ ! -e "/etc/pve/qemu-server/${id}.conf" &&
       ! -e "/etc/pve/lxc/${id}.conf" &&
       -z "${RESERVED_IDS[$id]:-}" ]]
}

NEXT_CANDIDATE="$(pvesh get /cluster/nextid)"
ALLOCATED_ID=""

allocate_id() {
    local candidate=101

    while true; do
        # ID 100 bleibt grundsätzlich reserviert und wird nie vergeben.
        if [[ "$candidate" -eq 100 ]]; then
            candidate=101
        fi

        if ! qm status "$candidate" >/dev/null 2>&1 \
           && ! pct status "$candidate" >/dev/null 2>&1 \
           && [[ -z "${RESERVED_IDS[$candidate]:-}" ]]; then
            ALLOCATED_ID="$candidate"
            return 0
        fi

        candidate=$((candidate + 1))
    done
}

