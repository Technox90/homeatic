# -----------------------------------------------------------------------------
# V70/V144 · geordnete Host-Ausgaben
# -----------------------------------------------------------------------------
# Backups, Diagnosen und Downloads liegen persistent unter /home.
BACKUP_ROOT="/home/backups"
DIAGNOSE_ROOT="/home/diagnose"

# V139/V144 · feste Proxmox-Dateistruktur
PROXMOX_SECRET_DIR="/root/passwort"
PROXMOX_SECRET_BACKUP_DIR="/home/passwort"
PROXMOX_DOWNLOAD_DIR="/home/downloads"
PROXMOX_IMAGE_DIR="/home/img"
PROXMOX_APP_ROOT="/opt"

# V186: Wiederkehrende Logs/Backups begrenzen. Behält die <anzahl> neuesten
# Einträge eines Musters (Zeitstempel im Namen, sortiert nach Name) und
# löscht ältere. Löscht nur direkt im angegebenen Ordner und nur Einträge,
# deren Name mit dem festen Präfix beginnt.
prune_keep_newest_v186() {
    local dir="$1" prefix="$2" keep="$3"
    local entries=() entry count=0

    [[ -d "$dir" && -n "$prefix" && "$keep" =~ ^[0-9]+$ ]] || return 0

    while IFS= read -r -d '' entry; do
        entries+=("$entry")
    done < <(find "$dir" -mindepth 1 -maxdepth 1 -name "${prefix}*" -print0 | sort -rz)

    for entry in "${entries[@]}"; do
        count=$((count + 1))
        (( count > keep )) || continue
        [[ "$(basename -- "$entry")" == "$prefix"* ]] || continue
        rm -rf -- "$entry"
    done
    return 0
}

# V187: Diagnose-Dateien der Form diagnose-<typ>-TT-MM-HH-MM[-N].txt (Dashboard-
# Patches, PVE-UPS usw.) entstehen bei jedem Lauf neu. Je Typ bleiben die
# <anzahl> neuesten (nach Änderungszeit); andere Dateien bleiben unberührt.
prune_diagnose_groups_v187() {
    local dir="${1:-$DIAGNOSE_ROOT}" keep="${2:-10}"
    [[ -d "$dir" && "$keep" =~ ^[0-9]+$ ]] || return 0
    command -v python3 >/dev/null 2>&1 || return 0
    python3 - "$dir" "$keep" <<'PY_PRUNE_DIAGNOSE_V187' || true
import collections, os, re, sys
directory, keep = sys.argv[1], int(sys.argv[2])
pattern = re.compile(r"^(diagnose-.+?)-\d{2}-\d{2}-\d{2}-\d{2}(?:-\d+)?\.txt$")
groups = collections.defaultdict(list)
for name in os.listdir(directory):
    path = os.path.join(directory, name)
    match = pattern.match(name)
    if match and os.path.isfile(path) and not os.path.islink(path):
        groups[match.group(1)].append((os.path.getmtime(path), path))
removed = 0
for entries in groups.values():
    entries.sort(reverse=True)
    for _, path in entries[keep:]:
        try:
            os.unlink(path)
            removed += 1
        except OSError:
            pass
if removed:
    print(f"  \u25cf Diagnose-Logs aufgeräumt: {removed} ältere Dateien entfernt (je Typ bleiben {keep}).")
PY_PRUNE_DIAGNOSE_V187
}

proxmox_backup_secrets_v139() {
    install -d -m 0700 -o root -g root "$PROXMOX_SECRET_DIR" "$PROXMOX_SECRET_BACKUP_DIR"

    local file=""
    while IFS= read -r -d '' file; do
        install -m 0600 -o root -g root "$file" \
            "$PROXMOX_SECRET_BACKUP_DIR/$(basename "$file")"
    done < <(find "$PROXMOX_SECRET_DIR" -maxdepth 1 -type f -print0 2>/dev/null)
}

migrate_proxmox_layout_v139() {
    install -d -m 0700 -o root -g root \
        "$BACKUP_ROOT" \
        "$DIAGNOSE_ROOT" \
        "$PROXMOX_SECRET_DIR" \
        "$PROXMOX_SECRET_BACKUP_DIR" \
        "$PROXMOX_DOWNLOAD_DIR"

    install -d -m 0755 -o root -g root \
        "$PROXMOX_IMAGE_DIR" \
        "$PROXMOX_APP_ROOT"

    # V144: alte Installer-Artefakte aus /root einmalig in die neue /home-Struktur
    # übernehmen. Nur echte Verzeichnisse werden migriert; vorhandene neuere
    # Dateien im Ziel bleiben durch cp -au erhalten.
    local _legacy_src=""
    local _legacy_dst=""
    local _legacy_pair=""
    for _legacy_pair in \
        "/root/backups:$BACKUP_ROOT" \
        "/root/diagnose:$DIAGNOSE_ROOT" \
        "/root/downloads:$PROXMOX_DOWNLOAD_DIR"
    do
        _legacy_src="${_legacy_pair%%:*}"
        _legacy_dst="${_legacy_pair#*:}"

        if [[ -d "$_legacy_src" && ! -L "$_legacy_src" ]]; then
            if cp -au "$_legacy_src"/. "$_legacy_dst"/ 2>/dev/null; then
                rm -rf -- "$_legacy_src"
                echo "  [V144] Migriert: $_legacy_src -> $_legacy_dst"
            else
                warn "V144: Migration von $_legacy_src nach $_legacy_dst unvollständig; Quelle bleibt erhalten."
            fi
        fi
    done

    # V146: V144 dokumentierte diese Migration bereits, der Pi-hole-Sprachhelper
    # schrieb jedoch weiterhin direkt nach /root. Alte Diagnose-Logs einmalig
    # in die zentrale /home-Struktur übernehmen.
    install -d -m 0700 -o root -g root \
        "$DIAGNOSE_ROOT/pihole-language" \
        "$DIAGNOSE_ROOT/proxmox-auto-updater"

    while IFS= read -r -d '' _legacy_log; do
        _legacy_name="$(basename -- "$_legacy_log")"
        if [[ ! -e "$DIAGNOSE_ROOT/pihole-language/$_legacy_name" ]]; then
            mv -- "$_legacy_log" "$DIAGNOSE_ROOT/pihole-language/$_legacy_name"
            echo "  [V146] Migriert: $_legacy_log -> $DIAGNOSE_ROOT/pihole-language/$_legacy_name"
        fi
    done < <(find /root -maxdepth 1 -type f -name 'pihole-sprache-*.txt' -print0 2>/dev/null)

    if [[ -d /var/log/proxmox-auto-updater && ! -L /var/log/proxmox-auto-updater ]]; then
        if cp -au /var/log/proxmox-auto-updater/. "$DIAGNOSE_ROOT/proxmox-auto-updater/" 2>/dev/null; then
            rm -rf /var/log/proxmox-auto-updater
            echo "  [V146] Migriert: /var/log/proxmox-auto-updater -> $DIAGNOSE_ROOT/proxmox-auto-updater"
        else
            warn "V146: alte Auto-Updater-Logs konnten nicht vollständig migriert werden."
        fi
    fi

    # Alter permanenter Image-Cache -> neuer Standardpfad.
    if [[ -d /home/Images && ! -L /home/Images ]]; then
        if [[ -z "$(find "$PROXMOX_IMAGE_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
            rmdir "$PROXMOX_IMAGE_DIR" 2>/dev/null || true
            mv /home/Images "$PROXMOX_IMAGE_DIR"
            ln -s "$PROXMOX_IMAGE_DIR" /home/Images
            echo "  [V139] Image-Cache nach $PROXMOX_IMAGE_DIR migriert."
        else
            echo "  [V139] Hinweis: /home/Images und $PROXMOX_IMAGE_DIR existieren beide; neuer Pfad bleibt maßgeblich."
        fi
    elif [[ ! -e /home/Images ]]; then
        ln -s "$PROXMOX_IMAGE_DIR" /home/Images
    fi

    # Alte Secret-Ablage übernehmen, ohne vorhandene neue Dateien zu überschreiben.
    if [[ -d /home/passwd && ! -L /home/passwd ]]; then
        cp -an /home/passwd/. "$PROXMOX_SECRET_DIR/" 2>/dev/null || true
        cp -an /home/passwd/. "$PROXMOX_SECRET_BACKUP_DIR/" 2>/dev/null || true
    fi

    # Bestehendes Dashboard in die neue /opt-Struktur verschieben.
    if [[ -d /opt/pve-sensor-dashboard && ! -L /opt/pve-sensor-dashboard &&
          ! -e "$PROXMOX_APP_ROOT/dashboard" ]]; then
        mv /opt/pve-sensor-dashboard "$PROXMOX_APP_ROOT/dashboard"
    fi
    if [[ ! -e /opt/pve-sensor-dashboard && -d "$PROXMOX_APP_ROOT/dashboard" ]]; then
        ln -s "$PROXMOX_APP_ROOT/dashboard" /opt/pve-sensor-dashboard
    fi

    proxmox_backup_secrets_v139
}

# Existing installations must migrate active paths together; do not partially rename.
if [[ -d /opt/nodezero/dashboard || -e /usr/local/sbin/nodezero-managed-updates || -e /usr/local/sbin/nodezero-installer-monitor || -e /usr/local/sbin/nodezero-external-urls || -e /home/Data/proxmox-installer/tls/nodezero-local-ca.crt || -e /home/Data/proxmox-installer/tls/nodezero-local-ca.key ]]; then
    echo "Einmalige Layout-Migration erforderlich (V164); keine Neuinstallation." >&2
    echo "Siehe proxmox/README.md im GitHub-Repository, Abschnitt V164." >&2
    exit 1
fi

migrate_proxmox_layout_v139


# -----------------------------------------------------------------------------
# Farben / Helfer
# -----------------------------------------------------------------------------

if [[ -t 1 ]]; then
    BOLD=$'\033[1m'
    GREEN=$'\033[32m'
    YELLOW=$'\033[33m'
    RED=$'\033[31m'
    BLUE=$'\033[36m'
    RESET=$'\033[0m'
else
    BOLD=""
    GREEN=""
    YELLOW=""
    RED=""
    BLUE=""
    RESET=""
fi

UI_WIDTH=70

ui_rule() {
    printf '%*s\n' "$UI_WIDTH" '' | tr ' ' '─'
}

ui_title_icon() {
    local title="${1^^}"

    case "$title" in
        *EINSTELLUNGEN*|*KONFIGURATION*)
            printf '⚙'
            ;;
        *INSTALLIEREN*|*INSTALLATION*)
            printf '▶'
            ;;
        *ZUSAMMENFASSUNG*|*ÜBERSICHT*)
            printf '▣'
            ;;
        *ABGESCHLOSSEN*|*FERTIG*)
            printf '✓'
            ;;
        *CACHE*|*DOWNLOAD*)
            printf '↓'
            ;;
        *UPDATE*|*AKTUALISIEREN*)
            printf '↻'
            ;;
        *LÖSCH*|*RESET*|*NEU*)
            printf '!'
            ;;
        *)
            printf '◆'
            ;;
    esac
}

ui_title_color() {
    local title="${1^^}"

    case "$title" in
        *LÖSCH*|*RESET*|*KOMPLETT\ NEU*)
            printf '%s' "$RED"
            ;;
        *EINSTELLUNGEN*|*KONFIGURATION*)
            printf '%s' "$BLUE"
            ;;
        *ABGESCHLOSSEN*|*FERTIG*)
            printf '%s' "$GREEN"
            ;;
        *WARN*|*HINWEIS*)
            printf '%s' "$YELLOW"
            ;;
        *)
            printf '%s' "$BLUE"
            ;;
    esac
}

header() {
    local title="$*"
    local icon color
    icon="$(ui_title_icon "$title")"
    color="$(ui_title_color "$title")"

    echo
    echo "${color}${BOLD}╔══════════════════════════════════════════════════════════════════════╗${RESET}"
    printf "${color}${BOLD}║  %-2s %-64s ║${RESET}\n" "$icon" "$title"
    echo "${color}${BOLD}╚══════════════════════════════════════════════════════════════════════╝${RESET}"
    echo
}

ui_section() {
    local title="$*"

    echo
    echo "${BOLD}┌─ ${title}${RESET}"
    echo "│"
}

ui_section_end() {
    echo "${BOLD}└─────────────────────────────────────────────────────────────────────${RESET}"
}

ui_kv() {
    local key="$1"
    shift
    printf "│  ${BLUE}%-16s${RESET} %s\n" "${key}:" "$*"
}

ui_note() {
    echo "│  ${BLUE}●${RESET} $*"
}

ui_warn_line() {
    echo "│  ${YELLOW}!${RESET} $*"
}

ui_card() {
    local title="$1"
    shift

    echo "${BOLD}┌─ ${title}${RESET}"

    while (( $# >= 2 )); do
        ui_kv "$1" "$2"
        shift 2
    done

    ui_section_end
    echo
}

ok() {
    echo "  ${GREEN}✓${RESET} $*"
}

warn() {
    echo "  ${YELLOW}!${RESET} $*"
}

die() {
    echo >&2
    echo "${RED}${BOLD}┌─ FEHLER${RESET}" >&2
    echo "${RED}│  ✗ $*${RESET}" >&2
    echo "${RED}${BOLD}└─────────────────────────────────────────────────────────────────────${RESET}" >&2
    exit 1
}

info() {
    echo "  ${BLUE}●${RESET} $*"
}


