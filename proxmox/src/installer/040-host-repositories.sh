# -----------------------------------------------------------------------------
# V97 · APT-/CEPH-ROBUSTHEIT AUF DEM PROXMOX-HOST
# -----------------------------------------------------------------------------
# Ein unbenutztes oder veraltetes Ceph-Repository darf normale Host-Updates
# (z. B. Installation von nfs-common für Paperless) nicht blockieren.
# Aktive Ceph-Installationen werden ausdrücklich NICHT verändert.

pve_ceph_is_configured_v97() {
    [[ -s /etc/pve/ceph.conf ]] && return 0

    if [[ -f /etc/pve/storage.cfg ]] \
       && grep -Eq '^[[:space:]]*(rbd|cephfs):' /etc/pve/storage.cfg; then
        return 0
    fi

    return 1
}

# -----------------------------------------------------------------------------
# V109 · PROXMOX-REPOSITORIES BEIM SCRIPTSTART AUF NO-SUBSCRIPTION NORMALISIEREN
# -----------------------------------------------------------------------------
# Ziel:
#   - pve-enterprise und pve-test werden als aktive Paketquellen abgeschaltet.
#   - genau die offizielle PVE-No-Subscription-Quelle wird aktiviert.
#   - ein tatsächlich genutztes Ceph-Enterprise-Repo wird auf die entsprechende
#     No-Subscription-Quelle umgestellt; ungenutzte Ceph-Repos werden danach
#     von disable_unused_ceph_repositories_v97() abgeschaltet.
#   - erst nach erfolgreichem apt-get update geht der Installer ins Menü.
#
# Debian-Basis-Repositories und fremde Drittanbieter-Repositories werden nicht
# verändert.

cleanup_invalid_apt_source_files_v112() {
    local src_dir="/etc/apt/sources.list.d"
    local backup_dir=""
    local stamp=""
    local file=""
    local base=""
    local moved=0

    [[ -d "$src_dir" ]] || return 0

    stamp="$(date +%Y%m%d-%H%M%S)"
    backup_dir="${BACKUP_ROOT}/apt-invalid-sources-${stamp}"

    # APT wertet hier nur *.list und *.sources als Quellendateien aus.
    # Andere Dateien (z. B. proxmox.sh, *.bak, *.proxmox-disabled) erzeugen
    # Warnungen und gehören nicht in dieses Verzeichnis. Wir sichern sie zuerst.
    while IFS= read -r -d '' file; do
        base="$(basename -- "$file")"
        case "$base" in
            *.list|*.sources)
                continue
                ;;
        esac

        if (( moved == 0 )); then
            mkdir -p "$backup_dir"
            chmod 700 "$backup_dir"
        fi

        cp -a -- "$file" "$backup_dir/$base"
        rm -f -- "$file"
        moved=1
        warn "Ungültige Datei aus APT-Quellverzeichnis entfernt: $file"
    done < <(find "$src_dir" -maxdepth 1 -type f -print0 2>/dev/null)

    if (( moved )); then
        ok "Ungültige Dateien aus /etc/apt/sources.list.d wurden gesichert und entfernt."
        info "Backup: $backup_dir"
    fi
}

ensure_pve_no_subscription_repositories_v109() {
    local suite=""
    local stamp=""
    local backup_dir=""
    local apt_log=""
    local ceph_active=0

    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        suite="${VERSION_CODENAME:-}"
    fi

    [[ -n "$suite" ]] || suite="trixie"

    if pve_ceph_is_configured_v97; then
        ceph_active=1
    fi

    stamp="$(date +%Y%m%d-%H%M%S)"
    backup_dir="${BACKUP_ROOT}/apt-before-no-subscription-${stamp}"
    apt_log="${DIAGNOSE_ROOT}/apt-no-subscription-${stamp}.log"

    mkdir -p "$backup_dir"
    chmod 700 "$backup_dir"

    # V186: Jeder Installer-Start erzeugt ein Log und ein APT-Backup; nur die
    # 10 neuesten behalten (das aktuelle Log entsteht erst danach).
    prune_keep_newest_v186 "$BACKUP_ROOT" "apt-before-no-subscription-" 10
    prune_keep_newest_v186 "$DIAGNOSE_ROOT" "apt-no-subscription-" 9

    # Vor jeder Normalisierung eine vollständige Kopie der APT-Quellen sichern.
    [[ -e /etc/apt/sources.list ]] && cp -a /etc/apt/sources.list "$backup_dir/"
    [[ -d /etc/apt/sources.list.d ]] && cp -a /etc/apt/sources.list.d "$backup_dir/"

    # V112: Nach dem vollständigen APT-Backup alle Dateien entfernen, die
    # von APT ohnehin nicht als *.list / *.sources verwendet werden. Dadurch
    # verschwinden auch Warnungen durch versehentlich hier abgelegte proxmox.sh.
    cleanup_invalid_apt_source_files_v112

    command -v python3 >/dev/null 2>&1 || \
        die "python3 fehlt; Proxmox-Repository-Konfiguration kann nicht sicher normalisiert werden."

    PROXMOX_PVE_SUITE="$suite" \
    PROXMOX_CEPH_ACTIVE="$ceph_active" \
    python3 <<'PY_NOSUB_V109'
#@embed installer/payloads/040-no-subscription-repos.py
PY_NOSUB_V109

    chmod 644 /etc/apt/sources.list.d/proxmox.sources
    chown root:root /etc/apt/sources.list.d/proxmox.sources

    echo
    info "Proxmox APT-Kanal wird auf pve-no-subscription geprüft ..."

    if ! apt-get update 2>&1 | tee "$apt_log"; then
        die "apt-get update ist nach der No-Subscription-Umstellung fehlgeschlagen. Backup: $backup_dir"
    fi

    # Wenn APT trotzdem versucht, enterprise.proxmox.com zu erreichen, ist noch
    # eine aktive Enterprise-Quelle vorhanden. In diesem Fall NICHT still
    # weiterinstallieren.
    if grep -Fqi 'enterprise.proxmox.com' "$apt_log"; then
        die "Es ist weiterhin ein aktives Proxmox-Enterprise-Repository vorhanden. Siehe $apt_log"
    fi

    if ! grep -Fq 'Components: pve-no-subscription' /etc/apt/sources.list.d/proxmox.sources; then
        die "pve-no-subscription konnte nicht aktiviert werden."
    fi

    ok "PVE Enterprise/PVE-Test deaktiviert; pve-no-subscription ist aktiv."
    if (( ceph_active )); then
        ok "Aktive Ceph-Proxmox-Quellen wurden auf No-Subscription umgestellt, sofern Enterprise konfiguriert war."
    else
        info "Ceph ist nicht aktiv konfiguriert; unbenutzte Ceph-Repositories werden deaktiviert."
    fi
    info "APT-Backup: $backup_dir"
}

disable_unused_ceph_repositories_v97() {
    pve_ceph_is_configured_v97 && return 0

    local file=""
    local stamp=""
    local backup_dir=""
    local changed=0

    stamp="$(date +%Y%m%d-%H%M%S)"
    backup_dir="${BACKUP_ROOT}/apt-ceph-disabled-${stamp}"

    for file in \
        /etc/apt/sources.list.d/ceph.sources \
        /etc/apt/sources.list.d/ceph.list
    do
        [[ -f "$file" ]] || continue

        # Nur echte Proxmox-Ceph-Quellen anfassen.
        grep -Eiq '(download|enterprise)\.proxmox\.com/debian/ceph-' "$file" || continue

        if (( changed == 0 )); then
            mkdir -p "$backup_dir"
            chmod 700 "$backup_dir"
        fi

        cp -a "$file" "$backup_dir/"
        # V110: Nicht mit einer Fantasie-Endung in sources.list.d liegen
        # lassen, weil APT sonst bei jedem Lauf eine Warnung ausgibt. Die
        # vollständige Originaldatei liegt bereits im Backup-Verzeichnis.
        rm -f -- "$file"
        changed=1

        warn "Unbenutztes Ceph-Repository deaktiviert und gesichert: $file"
    done

    # Legacy-Einträge in *.list-Dateien ebenfalls entschärfen, ohne gemischte
    # Deb822-.sources-Dateien automatisch umzuschreiben.
    while IFS= read -r -d '' file; do
        [[ "$file" == "/etc/apt/sources.list.d/ceph.list" ]] && continue
        grep -Eiq '^[[:space:]]*deb .*proxmox\.com/debian/ceph-' "$file" || continue

        if (( changed == 0 )); then
            mkdir -p "$backup_dir"
            chmod 700 "$backup_dir"
        fi

        cp -a "$file" "$backup_dir/$(basename "$file")"
        sed -Ei \
            '/^[[:space:]]*deb .*proxmox\.com\/debian\/ceph-/ s|^|# PROXMOX V97: unbenutztes Ceph-Repo deaktiviert: |' \
            "$file"
        changed=1
        warn "Unbenutzter Ceph-Eintrag deaktiviert: $file"
    done < <(find /etc/apt -maxdepth 2 -type f -name '*.list' -print0 2>/dev/null)

    if (( changed )); then
        ok "Ceph wird auf diesem Host nicht verwendet; störende Ceph-APT-Quellen wurden gesichert und deaktiviert."
        info "Backup: $backup_dir"
    fi
}

yn_interactive() {
    local prompt="$1"
    local default="${2:-J}"

    if (( TUI_AVAILABLE )); then
        if [[ "$default" =~ ^[JjYy]$ ]]; then
            tui_yesno "BESTÄTIGUNG" "$prompt" "Ja" "Nein"
            return $?
        fi
    fi

    local ans
    printf >&2 "  ${BLUE}›${RESET} %s " "$prompt"
    read -r ans

    ans="${ans:-$default}"
    [[ "$ans" =~ ^[JjYy]$ ]]
}

yn() {
    local prompt="$1"
    local default="${2:-J}"

    if (( ${OPTIMAL_INSTALL:-0} )); then
        # V101: keine Rückfragen im Optimalmodus. Der jeweilige Default gilt.
        [[ "$default" =~ ^[JjYy]$ ]]
        return $?
    fi

    yn_interactive "$prompt" "$default"
}

INSTALL_PROGRESS_CURRENT=0
INSTALL_PROGRESS_TOTAL=0

ui_progress_init() {
    INSTALL_PROGRESS_CURRENT=0
    INSTALL_PROGRESS_TOTAL="$1"
}

ui_progress_step() {
    local label="$*"

    INSTALL_PROGRESS_CURRENT=$((INSTALL_PROGRESS_CURRENT + 1))

    echo
    echo "${BOLD}${BLUE}┌─ INSTALLATIONSFORTSCHRITT${RESET}"
    printf "│  ${GREEN}[%02d/%02d]${RESET} %s\n" \
        "$INSTALL_PROGRESS_CURRENT" \
        "$INSTALL_PROGRESS_TOTAL" \
        "$label"
    echo "${BLUE}└─────────────────────────────────────────────────────────────────────${RESET}"
}

run_install_step() {
    local label="$1"
    shift

    ui_progress_step "$label"
    "$@"

    if declare -F persist_install_secrets_v107 >/dev/null 2>&1; then
        persist_install_secrets_v107 || true
    fi
}


