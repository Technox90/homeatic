# -----------------------------------------------------------------------------
# Auswahl
# -----------------------------------------------------------------------------

RESET_DASHBOARD_DATA=0
RESET_DASHBOARD_APP_ONLY=0

# V101 · One-shot Optimalmodus. In diesem Modus werden alle normalen
# Konfigurationsfragen automatisch mit den definierten Standardwerten beantwortet.
# Ausschließlich die Paperless-NAS-Konfiguration bleibt interaktiv.
OPTIMAL_INSTALL=0
OPTIMAL_RESET_PENDING=0


# V107 · Jede Zugangsinformation bekommt eine eigene, root-only Datei.
# Der Zeitstempel gilt für den gesamten Installationslauf.
INSTALL_SECRET_STAMP_V107="$(date +%Y%m%d-%H%M%S)"
INSTALL_SECRET_DIR_V107="/root/passwort"
PASSWORD_FILE="${INSTALL_SECRET_DIR_V107}/install-index-${INSTALL_SECRET_STAMP_V107}.txt"

secret_slug_v107() {
    printf '%s' "$1" |
        tr '[:upper:]' '[:lower:]' |
        sed -E 's/[^a-z0-9._-]+/-/g; s/^-+//; s/-+$//'
}

secret_write_v107() {
    local slug="$1"
    local label="$2"
    local value="$3"
    local user="${4:-}"
    local url="${5:-}"
    local file old_umask

    [[ -n "$value" ]] || return 0

    slug="$(secret_slug_v107 "$slug")"
    [[ -n "$slug" ]] || return 0

    mkdir -p "$INSTALL_SECRET_DIR_V107"
    chmod 700 "$INSTALL_SECRET_DIR_V107"
    chown root:root "$INSTALL_SECRET_DIR_V107"

    file="${INSTALL_SECRET_DIR_V107}/${slug}-pw-${INSTALL_SECRET_STAMP_V107}.txt"
    old_umask="$(umask)"
    umask 077

    {
        echo "Komponente: ${label}"
        echo "Erstellt:   $(date '+%d.%m.%Y %H:%M:%S')"
        [[ -n "$user" ]] && echo "Benutzer:   ${user}"
        [[ -n "$url" ]] && echo "URL:        ${url}"
        echo
        echo "Secret:"
        printf '%s\n' "$value"
    } > "$file"

    chmod 600 "$file"
    chown root:root "$file"
    umask "$old_umask"
}

refresh_secret_index_v107() {
    local old_umask
    mkdir -p "$INSTALL_SECRET_DIR_V107"
    chmod 700 "$INSTALL_SECRET_DIR_V107"
    chown root:root "$INSTALL_SECRET_DIR_V107"

    old_umask="$(umask)"
    umask 077
    {
        echo "============================================================"
        echo " PROXMOX INSTALLER @INSTALLER_VERSION@ · SECRET-INDEX"
        echo "============================================================"
        echo "Erstellt: $(date '+%d.%m.%Y %H:%M:%S')"
        echo "Host:     $(hostname)"
        echo
        echo "Jedes Passwort/Token liegt absichtlich in einer eigenen Datei:"
        find "$INSTALL_SECRET_DIR_V107" -maxdepth 1 -type f \
            -name "*-pw-${INSTALL_SECRET_STAMP_V107}.txt" \
            -printf '  %p\n' 2>/dev/null | sort
    } > "$PASSWORD_FILE"
    chmod 600 "$PASSWORD_FILE"
    chown root:root "$PASSWORD_FILE"
    umask "$old_umask"
}

persist_install_secrets_v107() {
    # Alle Variablen werden mit ${VAR:-} gelesen, damit diese Funktion auch
    # während eines teilweise abgeschlossenen Installationslaufs sicher ist.
    secret_write_v107 "dashboard-control" "Dashboard Steuer-Code" "${DASHBOARD_CODE_FOR_FILE:-}" "" "${DASHBOARD_IP:+https://${DASHBOARD_IP}/}"

    if [[ -n "${OS_PASS:-}" ]]; then
        secret_write_v107 "os-${OS_NAME:-vm}-login" "Betriebssystem ${OS_LABEL:-VM}" "$OS_PASS" "${OS_USER:-}" "${OS_IP:-}"
    fi

    secret_write_v107 "paperless-admin" "Paperless Admin" "${PAPERLESS_PASS:-}" "${PAPERLESS_USER:-admin}" "${PAPERLESS_IP:+https://${PAPERLESS_IP}/}"
    secret_write_v107 "paperless-postgresql" "Paperless PostgreSQL" "${DB_PASS:-}" "paperless" ""
    secret_write_v107 "paperless-secret-key" "Paperless Secret Key" "${SECRET_KEY:-}" "" ""

    secret_write_v107 "pihole-web-api" "Pi-hole Web/API" "${PIHOLE_PASS:-}" "" "${PIHOLE_IP:+http://${PIHOLE_IP}/admin}"
    secret_write_v107 "pihole-home-assistant-app" "Pi-hole Home Assistant App-Passwort" "${PIHOLE_APP_PASS:-}" "" ""

    secret_write_v107 "vaultwarden-admin-token" "Vaultwarden Admin Token" "${VAULTWARDEN_ADMIN_TOKEN:-}" "" "${VAULTWARDEN_IP:+https://${VAULTWARDEN_IP}/admin/}"
    secret_write_v107 "stirling-admin" "Stirling PDF Admin" "${STIRLING_ADMIN_PASS:-}" "${STIRLING_ADMIN_USER:-admin}" "${STIRLING_IP:+https://${STIRLING_IP}/}"
    secret_write_v107 "speedtest-admin" "Speedtest Tracker Admin" "${SPEEDTEST_ADMIN_PASS:-}" "${SPEEDTEST_ADMIN_EMAIL:-}" "${SPEEDTEST_IP:+https://${SPEEDTEST_IP}/}"
    secret_write_v107 "speedtest-app-key" "Speedtest Tracker APP_KEY" "${SPEEDTEST_APP_KEY:-}" "" ""
    if (( ${INSTALL_MEALIE:-0} )); then
        secret_write_v107 "mealie-default-login" "Mealie Erstlogin" "${MEALIE_DEFAULT_PASS:-}" "${MEALIE_DEFAULT_USER:-}" "${MEALIE_IP:+https://${MEALIE_IP}/}"
    fi

    secret_write_v107 "pbs-lxc-root" "Proxmox Backup Server LXC root" "${PBS_ROOT_PASS:-}" "root" "${PBS_IP:+https://${PBS_IP}:8007/}"
    secret_write_v107 "pulse-lxc-root" "Pulse LXC root" "${PULSE_ROOT_PASS:-}" "root" ""
    secret_write_v107 "pulse-admin" "Pulse Admin" "${PULSE_ADMIN_PASS:-}" "${PULSE_ADMIN_USER:-admin}" "${PULSE_IP:+https://${PULSE_IP}/}"
    secret_write_v107 "pulse-api-token" "Pulse API Token" "${PULSE_API_TOKEN:-}" "" ""
    secret_write_v107 "pve-ups-lxc-root" "PVE-UPS LXC root" "${PVEUPS_ROOT_PASS:-}" "root" "${PVEUPS_IP:+https://${PVEUPS_IP}/}"

    secret_write_v107 "semaphore-lxc-root" "Semaphore LXC root" "${SEMAPHORE_ROOT_PASS:-}" "root" ""
    secret_write_v107 "semaphore-admin" "Semaphore Admin" "${SEMAPHORE_ADMIN_PASS:-}" "admin" "${SEMAPHORE_IP:+https://${SEMAPHORE_IP}/}"
    secret_write_v107 "semaphore-cookie-hash" "Semaphore Cookie Hash" "${SEMAPHORE_COOKIE_HASH:-}" "" ""
    secret_write_v107 "semaphore-cookie-encryption" "Semaphore Cookie Encryption" "${SEMAPHORE_COOKIE_ENCRYPTION:-}" "" ""
    secret_write_v107 "semaphore-access-key-encryption" "Semaphore Access-Key Encryption" "${SEMAPHORE_ACCESS_KEY_ENCRYPTION:-}" "" ""
    secret_write_v107 "pocketid-lxc-root" "Pocket ID LXC root" "${POCKETID_ROOT_PASS:-}" "root" ""
    secret_write_v107 "pocketid-encryption-key" "Pocket ID Encryption Key" "${POCKETID_ENCRYPTION_KEY:-}" "" ""
    secret_write_v107 "prometheus-lxc-root" "Prometheus LXC root" "${PROMETHEUS_ROOT_PASS:-}" "root" ""
    secret_write_v107 "pve-exporter-lxc-root" "PVE Exporter LXC root" "${PVE_EXPORTER_ROOT_PASS:-}" "root" ""
    secret_write_v107 "pve-exporter-api-token" "PVE Exporter Proxmox API Token" "${PVE_EXPORTER_TOKEN_SECRET:-}" "${PVE_EXPORTER_TOKEN_ID:-prometheus@pve!exporter}" ""
    secret_write_v107 "grafana-lxc-root" "Grafana LXC root" "${GRAFANA_ROOT_PASS:-}" "root" ""
    secret_write_v107 "grafana-admin" "Grafana Admin" "${GRAFANA_ADMIN_PASS:-}" "admin" "${GRAFANA_IP:+https://${GRAFANA_IP}/}"
    secret_write_v107 "pangolin-lxc-root" "Pangolin LXC root" "${PANGOLIN_ROOT_PASS:-}" "root" ""
    secret_write_v107 "newt-lxc-root" "Newt LXC root" "${NEWT_ROOT_PASS:-}" "root" ""
    secret_write_v107 "newt-site-secret" "Newt Site Secret" "${NEWT_SITE_SECRET:-}" "" ""
    secret_write_v107 "gatus-lxc-root" "Gatus LXC root" "${GATUS_ROOT_PASS:-}" "root" ""
    secret_write_v107 "homepage-lxc-root" "Homepage LXC root" "${HOMEPAGE_ROOT_PASS:-}" "root" ""
    secret_write_v107 "npm-lxc-root" "Nginx Proxy Manager LXC root" "${NPM_ROOT_PASS:-}" "root" ""
    secret_write_v107 "emqx-lxc-root" "EMQX LXC root" "${EMQX_ROOT_PASS:-}" "root" ""
    secret_write_v107 "emqx-admin" "EMQX Dashboard Admin" "${EMQX_ADMIN_PASS:-}" "admin" "${EMQX_IP:+https://${EMQX_IP}/}"

    refresh_secret_index_v107
    proxmox_backup_secrets_v139
}

# V110: Noch VOR dem ersten apt-get update / Menü die Proxmox-Paketquellen
# deterministisch auf No-Subscription setzen. Dadurch kann weder eine fehlende
# Enterprise-Lizenz noch ein versehentlich aktiver pve-test-Kanal den weiteren
# Installationslauf beeinflussen.
header "PROXMOX REPOSITORIES · NO-SUBSCRIPTION"
ensure_pve_no_subscription_repositories_v109

# V186: Root-Disk beim Start prüfen. Image-Cache (/home/img), Proxmox-"local"
# (/var/lib/vz), Backups und Downloads liegen oft auf derselben Root-Disk wie
# Proxmox selbst. Läuft sie voll, sind Host und Weboberfläche betroffen.
# Nur Hinweis, nie Abbruch und keine automatische Löschung.
ROOT_DISK_WARN_PCT_V186=80
ROOT_DISK_CRIT_PCT_V186=90

root_disk_health_v186() {
    local line="" size_kb=0 avail_kb=0 use=0 dir="" size=""
    line="$(df -Pk / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $2, $4, $5}')" || return 0
    read -r size_kb avail_kb use <<<"$line" || return 0
    [[ "$size_kb" =~ ^[0-9]+$ && "$avail_kb" =~ ^[0-9]+$ && "$use" =~ ^[0-9]+$ ]] || return 0

    local free_gb=$(( avail_kb / 1024 / 1024 ))
    local total_gb=$(( size_kb / 1024 / 1024 ))

    if (( use < ROOT_DISK_WARN_PCT_V186 )); then
        ok "Root-Disk: ${use}% belegt, ${free_gb} von ${total_gb} GB frei."
        return 0
    fi

    if (( use >= ROOT_DISK_CRIT_PCT_V186 )); then
        warn "Root-Disk KRITISCH: ${use}% belegt, nur ${free_gb} von ${total_gb} GB frei."
    else
        warn "Root-Disk: ${use}% belegt, ${free_gb} von ${total_gb} GB frei."
    fi

    echo "    Größte Verbraucher auf der Root-Disk:"
    for dir in /home/img /var/lib/vz /home/backups /home/downloads /home/diagnose /var/log; do
        [[ -d "$dir" ]] || continue
        # Nur Ordner auf derselben Partition wie / zählen (z. B. kein NAS-Mount).
        [[ "$(stat -c %d "$dir" 2>/dev/null)" == "$(stat -c %d / 2>/dev/null)" ]] || continue
        size="$(timeout 20 du -xsh "$dir" 2>/dev/null | awk '{print $1}' || true)"
        printf '      %-18s %s\n' "$dir" "${size:-?}"
    done
    echo "    Tipp: alte ISOs/Images unter /home/img und alte Backups unter /home/backups prüfen."
    echo "          Für viel Cache einen größeren Storage verwenden (Wartung & Einstellungen)."
    return 0
}

# Nicht verwendete Ceph-Quellen anschließend komplett deaktivieren. Bei einer
# realen Ceph-Konfiguration bleiben die zuvor auf No-Subscription umgestellten
# Ceph-Quellen aktiv.
disable_unused_ceph_repositories_v97

# V186: Speicherplatz der Root-Disk anzeigen bzw. rechtzeitig warnen.
root_disk_health_v186

# V187: alte Diagnose-Dateien je Typ auf die 10 neuesten begrenzen.
prune_diagnose_groups_v187 "$DIAGNOSE_ROOT" 10

# Subscription-Popup/Nag-Removal ebenfalls sofort beim Scriptstart aktivieren
# und updatefest über den vorhandenen DPkg-Hook halten.
ensure_no_subscription_after_zero_v72

# V116: Erst jetzt darf der Auto-Updater installiert/aktualisiert werden.
# Zu diesem Zeitpunkt sind Enterprise/PVE-Test deaktiviert, pve-no-subscription
# ist aktiv und ein apt-get update wurde bereits erfolgreich durchgeführt.
install_installer_update_monitor_v155() (
    set -Eeuo pipefail
    local state=/var/lib/proxmox-installer-monitor
    install -d -m 0700 "$state"
    printf '%s\n' "$PROXMOX_SELF_PATH" > "$state/installer-path"
    chmod 600 "$state/installer-path"
    cat > /usr/local/sbin/proxmox-installer-monitor <<'MONITOR_V155'
#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
state=/var/lib/proxmox-installer-monitor
exec 9>"$state/lock"
flock -n 9 || exit 0
python3 - "$state" <<'PY_MONITOR'
import datetime, json, os, pathlib, re, subprocess, sys, tempfile, urllib.parse, urllib.request, hashlib
state = pathlib.Path(sys.argv[1])
# V184: nur das neueste geprüfte Release zählt, nicht der aktuelle main-Stand.
repo = "https://github.com/Technox90/homeatic"
def latest_release_url():
    req = urllib.request.Request(repo + "/releases/latest", method="HEAD", headers={"User-Agent":"Proxmox-Installer-Monitor"})
    with urllib.request.urlopen(req, timeout=30) as response:
        final = response.geturl()
    match = re.fullmatch(re.escape(repo) + r"/releases/tag/(V[0-9]+)", final)
    if not match: raise ValueError("Kein gültiges Release")
    return match.group(1), "https://raw.githubusercontent.com/Technox90/homeatic/" + match.group(1) + "/proxmox/proxmox.sh"
def atomic(path, content, mode=0o600):
    fd, tmp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w") as f:
            f.write(content)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)
def version(data):
    match = re.search(rb"(?m)^# PROXMOX MODULARER KOMPLETT-INSTALLER V([0-9]+)$", data)
    if not match or not data.startswith(b"#!/usr/bin/env bash\n"):
        raise ValueError("Ungültiger Installer")
    return int(match.group(1))
def publish(result):
    atomic(state/"status.json", json.dumps(result))
    for directory in (pathlib.Path("/opt/dashboard/static"), pathlib.Path("/opt/pve-sensor-dashboard/static")):
        if (directory/"index.html").is_file():
            atomic(directory/"installer-update-status.json", json.dumps(result), 0o644)
result = {"checked":datetime.datetime.now(datetime.timezone.utc).isoformat(),"status":"error","local":None,"remote":None}
try:
    local = pathlib.Path((state/"installer-path").read_text().strip()).read_bytes()
    result["local"] = version(local)
    tag, url = latest_release_url()
    with urllib.request.urlopen(url, timeout=30) as response:
        remote = response.read(4*1024*1024+1)
    if len(remote)>4*1024*1024: raise ValueError("Installer zu groß")
    result["remote"] = version(remote)
    if "V%d" % result["remote"] != tag: raise ValueError("Release-Tag passt nicht zur Installer-Version")
    subprocess.run(["bash","-n"], input=remote, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True, timeout=15)
    result["status"] = "available" if result["remote"]>result["local"] else "current" if result["remote"]==result["local"] else "local_newer"
except Exception as exc:
    print("Installer-Prüfung fehlgeschlagen:", type(exc).__name__)
publish(result)
if result["status"] != "available":
    sys.exit(0)
# Read the existing root-owned Pushover config via bash; never publish secrets.
conf = pathlib.Path("/root/.config/proxmox-auto-updater/pushover.env")
if not conf.is_file(): sys.exit(0)
if conf.stat().st_uid != 0 or conf.stat().st_mode & 0o022: sys.exit(0)
keys = ["PUSHOVER_ENABLED","PUSHOVER_APP_TOKEN","PUSHOVER_USER_KEY","PUSHOVER_DEVICE"] + [f"PUSHOVER_{field}_{i}" for i in (1,2) for field in ("USER_KEY","DEVICE")]
command = 'source "$1" >/dev/null; shift; for k; do printf "%s\\0" "$k"; printf "%s\\0" "${!k-}"; done'
raw = subprocess.check_output(["bash","-c",command,"bash",str(conf),*keys], timeout=10).decode().split("\0")
cfg = dict(zip(raw[0::2],raw[1::2]))
if cfg.get("PUSHOVER_ENABLED")!="1" or not cfg.get("PUSHOVER_APP_TOKEN"): sys.exit(0)
for i in (1,2):
    user = cfg.get(f"PUSHOVER_USER_KEY_{i}") or (cfg.get("PUSHOVER_USER_KEY") if i==1 else "")
    device = cfg.get(f"PUSHOVER_DEVICE_{i}") or (cfg.get("PUSHOVER_DEVICE") if i==1 else "")
    if not user: continue
    key = hashlib.sha256((user+"\0"+(device or "")).encode()).hexdigest()
    marker = state/f"sent-{key}"
    if marker.exists() and marker.read_text().strip()==str(result["remote"]): continue
    data = {"token":cfg["PUSHOVER_APP_TOKEN"],"user":user,"title":f"Installer-Update V{result['remote']} verfügbar","message":f"Proxmox Master-Installer V{result['remote']} ist als geprüftes GitHub-Release verfügbar. Lokal: V{result['local']}. Installation über den Installer oder den aktivierten Auto-Updater.","url":"https://github.com/Technox90/homeatic/blob/main/proxmox/HISTORY.md","url_title":"Versionshistorie"}
    if device: data["device"]=device
    try:
        with urllib.request.urlopen("https://api.pushover.net/1/messages.json",data=urllib.parse.urlencode(data).encode(),timeout=20) as response:
            if json.load(response).get("status")!=1: raise ValueError("Pushover rejected")
        atomic(marker,str(result["remote"]))
        print("Installer-Update-Benachrichtigung zugestellt.")
    except Exception:
        print("Pushover fehlgeschlagen; erneuter Versuch beim nächsten Lauf.")
PY_MONITOR
MONITOR_V155
    chmod 700 /usr/local/sbin/proxmox-installer-monitor
    cat > /etc/systemd/system/proxmox-installer-monitor.service <<'MONITOR_SERVICE'
[Unit]
Description=Proxmox Installer Versionsprüfung
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/proxmox-installer-monitor
TimeoutStartSec=120
UMask=0077
MONITOR_SERVICE
    cat > /etc/systemd/system/proxmox-installer-monitor.timer <<'MONITOR_TIMER'
[Unit]
Description=Proxmox Installer Versionsprüfung alle 5 Minuten
[Timer]
OnCalendar=*:00/5
AccuracySec=1s
RandomizedDelaySec=0
Persistent=true
[Install]
WantedBy=timers.target
MONITOR_TIMER
    bash -n /usr/local/sbin/proxmox-installer-monitor
    systemctl daemon-reload
    systemctl enable --now proxmox-installer-monitor.timer
)

install_installer_update_dashboard_v155() (
    local dir=/opt/dashboard/static
    [[ -f "$dir/index.html" ]] || return 0
    python3 - "$dir" <<'PY_MONITOR_DASH'
#@embed installer/payloads/120-monitor-dashboard-status.py
PY_MONITOR_DASH
)

install_proxmox_auto_updater
install_installer_update_monitor_v155 || warn "Installer-Monitor konnte nicht eingerichtet werden."
install_installer_update_dashboard_v155 || warn "Installer-Monitor Dashboard-Anzeige konnte nicht eingerichtet werden."

ensure_tui

while true; do
    if ! INSTALL_SELECTION="$(tui_main_menu)"; then
        clear 2>/dev/null || true
        echo "Installer beendet."
        exit 0
    fi

    INSTALL_SELECTION="${INSTALL_SELECTION:-6}"

    if [[ "${INSTALL_SELECTION^^}" == "I" ]]; then
        show_installer_info
        # V187: Statusbericht direkt aus Info/Diagnose anbieten.
        if [[ -x /usr/local/sbin/proxmox-status-report ]] &&
           tui_yesno "STATUSBERICHT" "Jetzt einen Statusbericht des Servers erstellen?\n\nNur lesend; ohne Passwörter oder Tokens.\nGespeichert unter /home/diagnose/proxmox-status-*.txt" "Erstellen" "Zurück"
        then
            clear 2>/dev/null || true
            /usr/local/sbin/proxmox-status-report || true
            echo
            read -rp "Weiter mit Enter ..." _ || true
        fi
        continue
    fi

    if [[ "${INSTALL_SELECTION^^}" == "DV" ]]; then
        if [[ ! -s /opt/dashboard/static/index.html ]]; then
            warn "Dashboard noch nicht installiert. Bitte zuerst Server-Dashboard installieren."
        elif install_proxmox_dashboard_view_manager_v1; then
            /usr/local/sbin/proxmox-dashboard-views --menu ||
                warn "Dashboard-Ansicht konnte nicht gewechselt werden."
        else
            warn "Dashboard-Ansichtsauswahl konnte nicht installiert werden."
        fi
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "0" ]]; then
        manage_guests
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "8" ]]; then
        /usr/local/sbin/pihole-auth-manager
        exit 0
    fi

    if [[ "$INSTALL_SELECTION" == "10" ]]; then
        /usr/local/sbin/pihole-language
        exit 0
    fi

    if [[ "$INSTALL_SELECTION" == "11" ]]; then
        if ! /usr/local/sbin/proxmox-auto-updater-config; then
            warn "Auto-Updater-Konfiguration wurde mit einem Fehler beendet."
        fi
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "20" ]]; then
        if ! /usr/local/sbin/proxmox-pushover-config; then
            warn "Pushover-Konfiguration wurde mit einem Fehler beendet."
        fi
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "IP6" ]]; then
        header "LOKALES IPv6 · DUAL STACK"
        echo "Ergänzt dauerhafte lokale IPv6-Adressen auf einer Bridge."
        echo "Vorhandene IPv4-Adressen, Router Advertisements, DNS und Portfreigaben bleiben unverändert."
        echo "Ein dauerhaftes ULA-Präfix /64 des eigenen Routers eingeben."
        read -r -p "ULA-Präfix (z. B. fd12:3456:789a::/64; leer = zurück): " IPV6_PREFIX || continue
        [[ -n "$IPV6_PREFIX" ]] || continue
        read -r -p "Bridge [vmbr0]: " IPV6_BRIDGE || continue
        read -r -p "Freie Host-ID [100]: " IPV6_HOST_ID || continue
        IPV6_BRIDGE="${IPV6_BRIDGE:-vmbr0}"
        IPV6_HOST_ID="${IPV6_HOST_ID:-100}"
        if ! /usr/local/sbin/proxmox-managed-updates --ipv6-plan "$IPV6_PREFIX" "$IPV6_BRIDGE" "$IPV6_HOST_ID"; then
            warn "IPv6-Plan konnte nicht erstellt werden."
            continue
        fi
        read -r -p "Adressen dauerhaft anwenden und zukünftige Gäste synchronisieren? (JA/Nein): " IPV6_CONFIRM || continue
        if [[ "$IPV6_CONFIRM" == "JA" ]]; then
            /usr/local/sbin/proxmox-managed-updates --ipv6-apply "$IPV6_PREFIX" "$IPV6_BRIDGE" "$IPV6_HOST_ID" ||
                warn "IPv6 nicht vollständig angewendet; Ausgabe prüfen."
        fi
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "21" ]]; then
        if ! /usr/local/sbin/proxmox-external-urls; then
            warn "Externe URL-Konfiguration wurde nicht vollständig angewendet. DNS/Portfreigabe und Diagnose-Log prüfen."
        fi
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "12" ]]; then
        /usr/local/sbin/proxmox-passwoerter
        exit 0
    fi

    if [[ "$INSTALL_SELECTION" == "15" ]]; then
        header "PVE STORAGE-SHARE-HELPER"
        echo "Starte den aktuellen offiziellen Community-Scripts Storage-Share-Helper ..."
        echo
        rc=0
        run_remote_script_v184 https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/tools/pve/storage-share-helper.sh || rc=$?
        exit "$rc"
    fi

    if [[ "$INSTALL_SELECTION" == "17" ]]; then
        SETUP_PROFILE_SELECTION_READY=0

        if setup_profile_manager_v64; then
            if (( SETUP_PROFILE_SELECTION_READY )); then
                break
            fi
        fi

        continue
    fi

    if [[ "$INSTALL_SELECTION" == "18" ]]; then
        if proxmox_zero_v72; then
            echo
            ok "PROXMOX AUF NULL abgeschlossen."
            exit 0
        fi

        continue
    fi

    if [[ "$INSTALL_SELECTION" == "23" ]]; then
        install_upper_public_status_v163 || warn "UPPER konnte nicht installiert werden."
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "22" ]]; then
        run_stress_test_v155 || warn "Stresstest beendet; Diagnosebericht prüfen."
        continue
    fi

    if [[ "$INSTALL_SELECTION" == "19" ]]; then
        openrgb_menu_v74
        continue
    fi

    reset_install_flags

    # V106 · kompakte thematische Kategorien. Die Funktionen setzen nur die
    # bekannten Installations-Flags; der gesamte bestehende Installationspfad
    # darunter bleibt unverändert.
    case "${INSTALL_SELECTION^^}" in
        APPS_REC)
            INSTALL_UPTIME=1
            INSTALL_CADDY=1
            INSTALL_STIRLING=1
            INSTALL_SPEEDTEST=1
            INSTALL_SCRUTINY=1
            break
            ;;
        APPS_ALL)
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
            break
            ;;
        APPS)
            if select_apps_compact_v106; then
                break
            fi
            continue
            ;;
        MON_REC)
            INSTALL_PULSE=1
            INSTALL_PVEUPS=1
            INSTALL_PROMETHEUS=1
            INSTALL_PVE_EXPORTER=1
            INSTALL_GRAFANA=1
            INSTALL_EMQX=1
            break
            ;;
        MON_ALL)
            INSTALL_PBS=1
            INSTALL_PULSE=1
            INSTALL_PVEUPS=1
            INSTALL_PROMETHEUS=1
            INSTALL_PVE_EXPORTER=1
            INSTALL_GRAFANA=1
            INSTALL_GATUS=1
            INSTALL_HOMEPAGE=1
            INSTALL_NPM=1
            INSTALL_EMQX=1
            break
            ;;
        MON)
            if select_monitoring_compact_v106; then
                break
            fi
            continue
            ;;
        AUTOSEC)
            if select_automation_security_compact_v106; then
                break
            fi
            continue
            ;;
        SEMAPHORE)
            INSTALL_SEMAPHORE=1
            break
            ;;
        REMOTE)
            INSTALL_PANGOLIN=1
            INSTALL_NEWT=1
            break
            ;;
    esac

    if [[ "${INSTALL_SELECTION^^}" == "O" ]]; then
        OPTIMAL_INSTALL=1

        # V101 · fester Optimal-Stack. Keine optionalen Betriebssystem-VMs und
        # keine nicht aufgeführten Zusatzdienste.
        INSTALL_DASHBOARD=1
        INSTALL_HA=1
        INSTALL_PAPERLESS=1
        INSTALL_PIHOLE=1
        INSTALL_NETALERTX=1

        INSTALL_UPTIME=1
        INSTALL_CADDY=1
        INSTALL_STIRLING=1
        INSTALL_SPEEDTEST=1
        INSTALL_SCRUTINY=1

        INSTALL_PULSE=1
        INSTALL_PVEUPS=1
        INSTALL_SEMAPHORE=1
        INSTALL_PROMETHEUS=1
        INSTALL_PVE_EXPORTER=1
        INSTALL_GRAFANA=1
        INSTALL_EMQX=1

        # V107: Der destruktive Reset erfolgt absichtlich erst NACH der
        # Storage-/Netzwerk-Vorprüfung. So wird kein bestehender Gast gelöscht,
        # wenn der gewählte Datenträger den Optimal-Stack nicht tragen kann.
        OPTIMAL_RESET_PENDING=1
        break
    fi

    if [[ "$INSTALL_SELECTION" == "16" ]]; then
        select_operating_system || continue
        break
    fi

    if [[ "$INSTALL_SELECTION" == "14" ]]; then
        select_community_extensions
        break
    fi

    if [[ "$INSTALL_SELECTION" == "13" ]]; then
        # V94: Basis-Stack zuerst festlegen. Vor dem destruktiven Schritt werden
        # zusätzliche Anwendungen, Community-/Custom-Scripts und optional eine
        # Betriebssystem-VM abgefragt.
        INSTALL_DASHBOARD=1
        INSTALL_HA=1
        INSTALL_PAPERLESS=1
        INSTALL_PIHOLE=1
        INSTALL_NETALERTX=1

        select_optional_complete_new_components_v94
        select_optional_operating_system_v62

        delete_all_lxc_and_managed_ha_no_confirm
        break
    fi

    if [[ "$INSTALL_SELECTION" == "7" ]]; then
        # V94: Beim kompletten Neuaufbau werden vor der Löschbestätigung alle
        # optionalen Bestandteile abgefragt. Dadurch kann der gesamte Stack in
        # einem einzigen Installationslauf geplant und anschließend aufgebaut werden.
        INSTALL_DASHBOARD=1
        INSTALL_HA=1
        INSTALL_PAPERLESS=1
        INSTALL_PIHOLE=1
        INSTALL_NETALERTX=1

        select_optional_complete_new_components_v94
        select_optional_operating_system_v62

        if delete_all_lxc_and_managed_ha; then
            break
        else
            continue
        fi
    fi

    if [[ "$INSTALL_SELECTION" == "6" ]]; then
        INSTALL_DASHBOARD=1
        INSTALL_HA=1
        INSTALL_PAPERLESS=1
        INSTALL_PIHOLE=1
        INSTALL_NETALERTX=1
        # V96: USV-Server gehört fest zum Basis-Stack.
        INSTALL_PVEUPS=1

        # Auch das Basis-Paket kann in demselben Lauf optional eine
        # Betriebssystem-VM mit einrichten.
        select_optional_operating_system_v62
        break
    fi

    if [[ "$INSTALL_SELECTION" == "9" ]]; then
        select_extended_components
        # V96: USV-Server wird bei "Alles installieren" immer ergänzt.
        INSTALL_PVEUPS=1
        break
    fi

    IFS=', ' read -r -a choices <<< "$INSTALL_SELECTION"

    for choice in "${choices[@]}"; do
        case "$choice" in
            1) INSTALL_DASHBOARD=1 ;;
            2) INSTALL_HA=1 ;;
            3) INSTALL_PAPERLESS=1 ;;
            4) INSTALL_PIHOLE=1 ;;
            5) INSTALL_NETALERTX=1 ;;
            *) die "Ungültige Auswahl: $choice" ;;
        esac
    done

    (( INSTALL_DASHBOARD || INSTALL_HA || INSTALL_PAPERLESS ||
       INSTALL_PIHOLE || INSTALL_NETALERTX )) || \
        die "Es wurde nichts ausgewählt."

    break
done

# -----------------------------------------------------------------------------
# Auswahl vor der Konfiguration bestätigen
# -----------------------------------------------------------------------------

if (( TUI_AVAILABLE && ! OPTIMAL_INSTALL )); then
    SELECTED_OVERVIEW=""

    if [[ -n "$SETUP_PROFILE_ACTIVE" ]]; then
        SELECTED_OVERVIEW+="Setup-Profil: $(basename "$SETUP_PROFILE_ACTIVE")\n\n"
    fi

    (( INSTALL_DASHBOARD )) && SELECTED_OVERVIEW+="[X] Server-Dashboard\n"
    (( INSTALL_HA )) && SELECTED_OVERVIEW+="[X] Home Assistant OS\n"
    (( INSTALL_PAPERLESS )) && SELECTED_OVERVIEW+="[X] Paperless-ngx + Ollama\n"
    (( INSTALL_PIHOLE )) && SELECTED_OVERVIEW+="[X] Pi-hole + Unbound\n"
    (( INSTALL_NETALERTX )) && SELECTED_OVERVIEW+="[X] NetAlertX\n"
    (( INSTALL_OS )) && SELECTED_OVERVIEW+="[X] ${OS_LABEL} · $([[ "$OS_MODE" == "desktop" ]] && echo "mit Grafik" || echo "ohne Grafik")\n"
    (( INSTALL_UPTIME )) && SELECTED_OVERVIEW+="[X] Uptime Kuma\n"
    (( INSTALL_VAULTWARDEN )) && SELECTED_OVERVIEW+="[X] Vaultwarden\n"
    (( INSTALL_CADDY )) && SELECTED_OVERVIEW+="[X] Caddy Reverse Proxy\n"
    (( INSTALL_STIRLING )) && SELECTED_OVERVIEW+="[X] Stirling PDF\n"
    (( INSTALL_NTFY )) && SELECTED_OVERVIEW+="[X] ntfy\n"
    (( INSTALL_FORGEJO )) && SELECTED_OVERVIEW+="[X] Forgejo\n"
    (( INSTALL_SYNCTHING )) && SELECTED_OVERVIEW+="[X] Syncthing\n"
    (( INSTALL_SPEEDTEST )) && SELECTED_OVERVIEW+="[X] Speedtest Tracker\n"
    (( INSTALL_SCRUTINY )) && SELECTED_OVERVIEW+="[X] Scrutiny\n"
    (( INSTALL_MEALIE )) && SELECTED_OVERVIEW+="[X] Mealie\n"
    (( INSTALL_KITCHENOWL )) && SELECTED_OVERVIEW+="[X] KitchenOwl\n"
    (( INSTALL_PBS )) && SELECTED_OVERVIEW+="[X] Proxmox Backup Server\n"
    (( INSTALL_PULSE )) && SELECTED_OVERVIEW+="[X] Pulse\n"
    (( INSTALL_PVEUPS )) && SELECTED_OVERVIEW+="[X] PVE-UPS\n"
    (( INSTALL_SEMAPHORE )) && SELECTED_OVERVIEW+="[X] Semaphore\n"
    (( INSTALL_POCKETID )) && SELECTED_OVERVIEW+="[X] Pocket ID\n"
    (( INSTALL_PROMETHEUS )) && SELECTED_OVERVIEW+="[X] Prometheus\n"
    (( INSTALL_PVE_EXPORTER )) && SELECTED_OVERVIEW+="[X] Prometheus PVE Exporter\n"
    (( INSTALL_GRAFANA )) && SELECTED_OVERVIEW+="[X] Grafana\n"
    (( INSTALL_CROWDSEC )) && SELECTED_OVERVIEW+="[X] CrowdSec Add-on\n"
    (( INSTALL_PANGOLIN )) && SELECTED_OVERVIEW+="[X] Pangolin\n"
    (( INSTALL_NEWT )) && SELECTED_OVERVIEW+="[X] Newt\n"
    (( INSTALL_GATUS )) && SELECTED_OVERVIEW+="[X] Gatus\n"
    (( INSTALL_HOMEPAGE )) && SELECTED_OVERVIEW+="[X] Homepage\n"
    (( INSTALL_NPM )) && SELECTED_OVERVIEW+="[X] Nginx Proxy Manager\n"
    (( INSTALL_EMQX )) && SELECTED_OVERVIEW+="[X] EMQX MQTT Broker\n"

    if ! whiptail \
        --backtitle "$TUI_BACKTITLE" \
        --title "AUSWAHL PRÜFEN" \
        --yes-button "Weiter" \
        --no-button "Abbrechen" \
        --yesno "$(printf '%b\nMit dieser Auswahl zur Konfiguration weitergehen?' "$SELECTED_OVERVIEW")" \
        24 78; then
        exit 0
    fi
fi

